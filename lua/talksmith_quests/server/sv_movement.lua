local Q = TalksmithQuests

-- Movement controller for Source NPCs (stage 1 of "living NPCs").
-- One command per NPC: walk or run to a point or along a route, optionally in
-- a loop. Two navigation adapters:
--  * nodes   - native Source routing over AI Nodes (SetLastPosition + forced go);
--  * navmesh - our own A* over CNavArea; the path is cut into short visible
--              segments that the NPC walks with the same native movement.
--  * auto    - native first; if the NPC does not actually progress, Navmesh.
-- The NPC is never teleported here: arrival is checked on its real position.
Q.Movement = Q.Movement or {}
local M = Q.Movement
M.Active = M.Active or {}
M.Defaults = { radius = 48, wait = 0, leg_timeout = 120, stuck_time = 3, replans = 2 }

-- Why a walk ended, for the quest author.
M.Reasons = {
    stuck = "it is stuck",
    timeout = "it has been walking too long",
    no_path = "there is no path (the map has no AI Nodes or Navmesh to this point)",
    no_navmesh = "the map has no Navmesh",
    target_lost = "the NPC died or was removed",
    unsupported_npc = "this NPC cannot walk",
    no_run_animation = "the NPC has no running animation",
    no_walk_animation = "the NPC has no walking animation",
    bad_route = "invalid route",
}

local TICK = 0.1
local BUDGET = 600 -- A* area expansions per tick, shared by all commands
local MAX_EXPANSIONS = 30000
local STEP = 18 -- Source NPC step height
local MAX_DROP = 64 -- deeper drops are treated as jumps
local SEGMENT = 512 -- longest straight segment handed to native movement
local WAYPOINT_RADIUS = 36
local NATIVE_GRACE = 1.5 -- seconds before a refused native route counts as failed
local PROGRESS = 8 -- units of progress that reset the stuck timer
local MOVED = 64 -- units actually walked that reset it too (a detour around a wall)
local MARGIN = 8 -- clearance kept around the NPC hull on straightened segments

local budget = BUDGET
local SF_GAG = SF_NPC_GAG or 2
local SF_NOT_COMMANDABLE = SF_CITIZEN_NOT_COMMANDABLE or 1048576

local function now()
    return CurTime()
end

local function flat(a, b)
    local dx, dy = a.x - b.x, a.y - b.y
    return math.sqrt(dx * dx + dy * dy)
end

-- Navmesh adapter -----------------------------------------------------------

local Nav = {}
M.Navmesh = Nav

function Nav.Available()
    return navmesh ~= nil and navmesh.IsLoaded ~= nil and navmesh.IsLoaded() == true
end

local function validArea(area)
    return area ~= nil and area ~= NULL and area:IsValid()
end

function Nav.Nearest(pos)
    local area = navmesh.GetNavArea(pos, 96)
    if not validArea(area) then
        area = navmesh.GetNearestNavArea(pos, false, 256, false, true)
    end
    return validArea(area) and area or nil
end

-- A step between two areas the NPC can walk: no jumps, crouch-only areas,
-- water, climbs above step height or deep drops.
function Nav.Passable(from, to)
    if to:HasAttributes(NAV_MESH_JUMP) or to:HasAttributes(NAV_MESH_CROUCH) or to:IsUnderwater() then
        return false
    end
    local rise
    if from.ComputeAdjacentConnectionHeightChange then
        rise = from:ComputeAdjacentConnectionHeightChange(to)
    end
    if not rise then
        rise = Nav.Crossing(from, to).z - from:GetClosestPointOnArea(to:GetCenter()).z
    end
    return rise <= STEP + 2 and rise >= -MAX_DROP
end

-- Point on the shared border of two adjacent areas.
function Nav.Crossing(from, to)
    local a = from:GetClosestPointOnArea(to:GetCenter())
    local b = to:GetClosestPointOnArea(from:GetCenter())
    return Vector((a.x + b.x) / 2, (a.y + b.y) / 2, math.max(a.z, b.z))
end

local function cost(from, to)
    local distance = from:GetCenter():Distance(to:GetCenter())
    if to:HasAttributes(NAV_MESH_AVOID) then
        distance = distance * 4
    end
    return distance
end

-- Binary heap of { f, area } for the open set.
local function push(heap, f, area)
    heap[#heap + 1] = { f, area }
    local i = #heap
    while i > 1 do
        local parent = math.floor(i / 2)
        if heap[parent][1] <= heap[i][1] then
            break
        end
        heap[parent], heap[i] = heap[i], heap[parent]
        i = parent
    end
end

local function pop(heap)
    local top = heap[1]
    local last = table.remove(heap)
    if #heap > 0 then
        heap[1] = last
        local i = 1
        while true do
            local left, right, smallest = i * 2, i * 2 + 1, i
            if heap[left] and heap[left][1] < heap[smallest][1] then
                smallest = left
            end
            if heap[right] and heap[right][1] < heap[smallest][1] then
                smallest = right
            end
            if smallest == i then
                break
            end
            heap[i], heap[smallest] = heap[smallest], heap[i]
            i = smallest
        end
    end
    return top and top[2]
end

-- Spend one unit of the shared per-tick budget; yield when it runs out.
local function spend()
    budget = budget - 1
    local thread, main = coroutine.running() -- LuaJIT: nil on the main thread
    if budget <= 0 and thread and not main then
        coroutine.yield()
    end
end

-- A* over areas. Returns waypoints (area border crossings, then the goal) or
-- nil and a reason. Runs inside a coroutine and yields to stay within budget.
function Nav.Plan(from, to)
    if not Nav.Available() then
        return nil, "no_navmesh"
    end
    local start, goal = Nav.Nearest(from), Nav.Nearest(to)
    if not start or not goal then
        return nil, "no_path"
    end
    if start == goal then
        return { to }, { start }
    end
    local goalCenter = goal:GetCenter()
    local open, came, score, closed = {}, {}, {}, {}
    score[start:GetID()] = 0
    push(open, start:GetCenter():Distance(goalCenter), start)
    local expansions = 0
    while #open > 0 do
        local area = pop(open)
        local id = area:GetID()
        if not closed[id] then
            if area == goal then
                local areas = { area }
                while came[areas[1]:GetID()] do
                    table.insert(areas, 1, came[areas[1]:GetID()])
                end
                -- Border crossing, then the next area's centre: keeps the NPC off
                -- wall corners; Nav.Pull later straightens what is clear.
                local points = {}
                for i = 1, #areas - 1 do
                    points[#points + 1] = Nav.Crossing(areas[i], areas[i + 1])
                    if i + 1 < #areas then
                        points[#points + 1] = areas[i + 1]:GetCenter()
                    end
                end
                points[#points + 1] = to
                return points, areas
            end
            closed[id] = true
            expansions = expansions + 1
            if expansions > MAX_EXPANSIONS then
                return nil, "no_path"
            end
            for _, next in ipairs(area:GetAdjacentAreas()) do
                local nextID = next:GetID()
                if not closed[nextID] and Nav.Passable(area, next) then
                    local g = score[id] + cost(area, next)
                    if not score[nextID] or g < score[nextID] then
                        score[nextID] = g
                        came[nextID] = area
                        push(open, g + next:GetCenter():Distance(goalCenter), next)
                    end
                end
            end
            spend()
        end
    end
    return nil, "no_path"
end

-- Can the NPC walk straight from a to b? Hull trace lifted by the step height
-- and widened by MARGIN so shortcuts do not scrape wall corners; characters
-- are ignored (they move out of the way or block only briefly).
function Nav.Clear(npc, a, b)
    local mins, maxs = npc:OBBMins(), npc:OBBMaxs()
    local lift = Vector(0, 0, STEP)
    local result = util.TraceHull({
        start = a + lift,
        endpos = b + lift,
        mins = Vector(mins.x - MARGIN, mins.y - MARGIN, 0),
        maxs = Vector(maxs.x + MARGIN, maxs.y + MARGIN, math.max(maxs.z - STEP, 8)),
        mask = MASK_NPCSOLID,
        filter = function(ent)
            return ent ~= npc and not ent:IsPlayer() and not ent:IsNPC()
        end,
    })
    return not result.Hit
end

-- Does the straight line a -> b stay on the Navmesh at the expected height?
-- Rejects shortcuts over ledges, holes and the sides of ramps or stairs.
function Nav.OnMesh(a, b)
    local length = flat(a, b)
    local steps = math.max(1, math.ceil(length / 32))
    for i = 1, steps do
        local t = i / steps
        local point = Vector(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t, a.z + (b.z - a.z) * t)
        local area = navmesh.GetNavArea(point + Vector(0, 0, 24), 72)
        if not validArea(area) or math.abs(area:GetClosestPointOnArea(point).z - point.z) > 20 then
            return false
        end
    end
    return true
end

-- Farthest waypoint reachable by one straight segment: within SEGMENT, clear
-- for the NPC's hull and on the Navmesh all the way.
function Nav.Pull(npc, from, points, index)
    local best = index
    for j = index + 1, #points do
        local target = points[j]
        if flat(from, target) > SEGMENT or not Nav.OnMesh(from, target) or not Nav.Clear(npc, from, target) then
            break
        end
        best = j
    end
    return best
end

-- Controller ------------------------------------------------------------------

local function emit(cmd, state, reason)
    cmd.state = state
    cmd.reason = reason
    if cmd.onEvent then
        local ok, err = pcall(cmd.onEvent, cmd, state, reason)
        if not ok then
            ErrorNoHalt("[TalkSmith Quests] movement callback: " .. tostring(err) .. "\n")
        end
    end
end

-- Quest-driven NPCs keep quiet and cannot be ordered around by players
-- (citizens otherwise chat and offer to follow on E).
function M.Calm(npc)
    if npc.TSQCalm then
        return
    end
    npc.TSQCalm = true
    npc:SetKeyValue("spawnflags", tostring(bit.bor(npc:GetSpawnFlags(), SF_GAG, SF_NOT_COMMANDABLE)))
end

-- While a controlled NPC stands still it has no ground movement, so it does
-- not step aside when a player walks into it. Movement returns per command.
local function anchor(npc, anchored)
    if not IsValid(npc) or (npc.TSQAnchored == true) == anchored then
        return
    end
    npc.TSQAnchored = anchored
    if anchored then
        npc:CapabilitiesRemove(CAP_MOVE_GROUND)
    else
        npc:CapabilitiesAdd(CAP_MOVE_GROUND)
    end
end

-- Hand an NPC back to other code (follow, escort): stop and allow movement.
function M.Release(npc)
    local cmd = M.Active[npc]
    if cmd then
        M.Active[npc] = nil
        emit(cmd, "cancelled", "released")
    end
    anchor(npc, false)
end

hook.Add("EntityEmitSound", "TalksmithQuests.CalmNPCs", function(data)
    local ent = data.Entity
    if IsValid(ent) and ent.TSQCalm and data.Channel == CHAN_VOICE then
        return false
    end
end)


local function schedule(cmd)
    local point = cmd.points[cmd.index]
    return (point.mode or cmd.mode) == "run" and SCHED_FORCED_GO_RUN or SCHED_FORCED_GO
end

-- Hand one target to native movement; never re-issued for the same target.
local function issue(cmd, target)
    local npc = cmd.npc
    anchor(npc, false)
    cmd.issued = target
    cmd.issuedAt = now()
    npc:SetLastPosition(target)
    npc:SetSchedule(schedule(cmd))
end

local function nativeActive(cmd)
    local npc = cmd.npc
    return npc:IsCurrentSchedule(SCHED_FORCED_GO) or npc:IsCurrentSchedule(SCHED_FORCED_GO_RUN)
end

local function finish(cmd, state, reason)
    M.Active[cmd.npc] = nil
    if IsValid(cmd.npc) then
        cmd.npc:SetSchedule(SCHED_IDLE_STAND)
        anchor(cmd.npc, true)
    end
    emit(cmd, state, reason)
end

local function plan(cmd)
    cmd.path = nil
    cmd.adapter = "navmesh"
    cmd.job = coroutine.create(Nav.Plan)
    cmd.jobArgs = { cmd.npc:GetPos(), cmd.points[cmd.index].pos }
    emit(cmd, "planning")
end

local function startLeg(cmd)
    local point = cmd.points[cmd.index]
    cmd.legTime = 0
    cmd.best = math.huge
    cmd.from = nil
    cmd.lastProgress = 0
    cmd.replans = 0
    cmd.careful = nil
    cmd.issued = nil
    cmd.path = nil
    cmd.job = nil
    if cmd.nav == "navmesh" then
        if not Nav.Available() then
            return finish(cmd, "failed", "no_path")
        end
        return plan(cmd)
    end
    cmd.adapter = "nodes"
    issue(cmd, point.pos)
    emit(cmd, "moving")
end

local function arrived(cmd)
    local point = cmd.points[cmd.index]
    local pos = cmd.npc:GetPos()
    return flat(pos, point.pos) <= (point.radius or M.Defaults.radius) and math.abs(pos.z - point.pos.z) <= 72
end

-- Next straight segment of the Navmesh path, handed to native movement.
local function followPath(cmd)
    local pos = cmd.npc:GetPos()
    while cmd.step <= #cmd.path and flat(pos, cmd.path[cmd.step]) <= WAYPOINT_RADIUS
        and math.abs(pos.z - cmd.path[cmd.step].z) <= 48 do
        cmd.step = cmd.step + 1
    end
    -- Path done but the point is not reached yet (radius or height): go direct.
    local target = cmd.points[cmd.index].pos
    if cmd.step <= #cmd.path then
        -- Commit to the farthest clear waypoint; the skipped ones count as passed.
        -- After getting stuck the NPC takes every waypoint, without shortcuts.
        if not cmd.careful then
            cmd.step = Nav.Pull(cmd.npc, pos, cmd.path, cmd.step)
        end
        target = cmd.path[cmd.step]
    end
    if cmd.issued ~= target or not nativeActive(cmd) and now() - (cmd.issuedAt or 0) > 1 then
        issue(cmd, target)
    end
end

local function stuck(cmd)
    cmd.replans = cmd.replans + 1
    if cmd.replans > (cmd.max_replans or M.Defaults.replans) then
        return finish(cmd, "failed", "stuck")
    end
    cmd.best = math.huge
    cmd.from = nil
    cmd.careful = true
    cmd.lastProgress = cmd.legTime
    if cmd.adapter == "nodes" and cmd.nav == "auto" and Nav.Available() then
        cmd.fallback = true
        return plan(cmd)
    end
    if cmd.adapter == "navmesh" then
        return plan(cmd)
    end
    issue(cmd, cmd.points[cmd.index].pos)
end

local function update(cmd, dt)
    local npc = cmd.npc
    if not IsValid(npc) or (npc.Health and npc:Health() <= 0) then
        return finish(cmd, "failed", "target_lost")
    end
    if cmd.state == "paused" then
        return
    end
    if cmd.state == "waiting" then
        if now() >= cmd.waitUntil then
            cmd.index = cmd.index + 1
            if cmd.index > #cmd.points then
                if not cmd.loop then
                    return finish(cmd, "done")
                end
                cmd.index = 1
            end
            startLeg(cmd)
        end
        return
    end
    if cmd.state == "planning" then
        if coroutine.status(cmd.job) == "dead" then
            return
        end
        local ok, path, reason = coroutine.resume(cmd.job, unpack(cmd.jobArgs))
        if not ok then
            return finish(cmd, "failed", "no_path")
        end
        if coroutine.status(cmd.job) ~= "dead" then
            return
        end
        if not path then
            return finish(cmd, "failed", reason or "no_path")
        end
        cmd.path, cmd.step, cmd.issued = path, 1, nil
        cmd.areas = reason
        emit(cmd, "moving")
    end

    cmd.legTime = cmd.legTime + dt
    if arrived(cmd) then
        local point = cmd.points[cmd.index]
        npc:SetSchedule(SCHED_IDLE_STAND)
        anchor(npc, true)
        cmd.waitUntil = now() + (point.wait or M.Defaults.wait)
        emit(cmd, "waiting")
        return
    end
    if cmd.legTime > (cmd.leg_timeout or M.Defaults.leg_timeout) then
        return finish(cmd, "failed", "timeout")
    end
    if cmd.adapter == "navmesh" then
        followPath(cmd)
    elseif not nativeActive(cmd) and now() - cmd.issuedAt > NATIVE_GRACE then
        -- Native routing refused the goal (no node graph or no route).
        if cmd.nav == "auto" and Nav.Available() then
            cmd.fallback = true
            return plan(cmd)
        end
        return finish(cmd, "failed", "no_path")
    end
    -- Stuck: for stuck_time seconds the NPC neither came closer to the point nor
    -- walked anywhere. A route around an obstacle may lead away from the point
    -- for a while; leg_timeout still ends a walk that never arrives.
    local pos = cmd.npc:GetPos()
    local distance = pos:Distance(cmd.points[cmd.index].pos)
    cmd.from = cmd.from or pos
    if distance < cmd.best - PROGRESS or flat(pos, cmd.from) > MOVED then
        cmd.best = math.min(cmd.best, distance)
        cmd.from = pos
        cmd.lastProgress = cmd.legTime
    elseif cmd.legTime - cmd.lastProgress > (cmd.stuck_time or M.Defaults.stuck_time) then
        stuck(cmd)
    end
end

-- Checks whether an entity can be driven; returns nil or a reason.
function M.Supports(npc, mode)
    if not IsValid(npc) or not npc:IsNPC() then
        return "unsupported_npc"
    end
    if bit.band(npc:CapabilitiesGet(), CAP_MOVE_GROUND) == 0 then
        return "unsupported_npc"
    end
    local activity = mode == "run" and ACT_RUN or ACT_WALK
    if npc:SelectWeightedSequence(activity) < 0 then
        return mode == "run" and "no_run_animation" or "no_walk_animation"
    end
end

-- An NPC placed too close to a wall is embedded in it and never takes a step.
-- Move it to the nearest free spot, at most 40 units away.
function M.Unstick(npc)
    if not util.TraceEntity or not npc.GetPos then
        return
    end
    local origin = npc:GetPos()
    local filter = function(ent)
        return ent ~= npc and not ent:IsPlayer() and not ent:IsNPC()
    end
    local function free(pos)
        local trace = util.TraceEntity({ start = pos, endpos = pos, filter = filter, mask = MASK_NPCSOLID }, npc)
        return not trace.StartSolid and not trace.Hit
    end
    if free(origin + Vector(0, 0, 2)) then
        return
    end
    for _, distance in ipairs({ 0, 8, 16, 24, 32, 40 }) do
        for step = 0, distance == 0 and 0 or 7 do
            local side = Angle(0, step * 45, 0):Forward() * distance
            for _, lift in ipairs({ 2, 10, 18 }) do
                local pos = origin + side + Vector(0, 0, lift)
                -- Same side of the wall: the way from its centre must be clear.
                local way = util.TraceLine({ start = origin + Vector(0, 0, 40), endpos = pos + Vector(0, 0, 40), filter = filter, mask = MASK_NPCSOLID })
                if util.IsInWorld(pos) and not way.Hit and free(pos) then
                    npc:SetPos(pos)
                    return true
                end
            end
        end
    end
end

-- opts: target (Vector) or points ({ pos, mode, radius, wait }), mode
-- "walk"/"run", nav "auto"/"nodes"/"navmesh", loop, id, onEvent(cmd, state, reason).
-- A new command for the same NPC replaces the previous one.
function M.Start(npc, opts)
    opts = opts or {}
    local points = {}
    for _, point in ipairs(opts.points or { { pos = opts.target } }) do
        if point.pos then
            points[#points + 1] = {
                pos = point.pos,
                mode = point.mode,
                radius = point.radius or opts.radius,
                wait = point.wait or opts.wait,
            }
        end
    end
    if #points == 0 or #points > 32 then
        return nil, "bad_route"
    end
    local mode = opts.mode == "walk" and "walk" or "run"
    if IsValid(npc) and npc.TSQAnchored then
        anchor(npc, false)
    end
    for _, point in ipairs(points) do
        local unsupported = M.Supports(npc, point.mode or mode)
        if unsupported then
            return nil, unsupported
        end
    end
    local previous = M.Active[npc]
    if previous then
        finish(previous, "cancelled", "replaced")
    end
    local cmd = {
        npc = npc,
        id = opts.id,
        owner = opts.owner,
        points = points,
        mode = mode,
        nav = Q.InList(opts.nav, { "nodes", "navmesh" }) and opts.nav or "auto",
        loop = opts.loop == true,
        index = 1,
        onEvent = opts.onEvent,
        leg_timeout = opts.leg_timeout,
        stuck_time = opts.stuck_time,
        max_replans = opts.replans,
    }
    M.Active[npc] = cmd
    M.Calm(npc)
    M.Unstick(npc)
    startLeg(cmd)
    return cmd
end

function M.Stop(npc, reason)
    local cmd = M.Active[npc]
    if cmd then
        finish(cmd, "cancelled", reason or "stopped")
    end
end

-- Pause (conversation): stand still; paused time is not counted.
function M.Pause(npc)
    local cmd = M.Active[npc]
    if cmd and cmd.state ~= "paused" then
        cmd.resumeState = cmd.state
        emit(cmd, "paused")
        npc:SetSchedule(SCHED_IDLE_STAND)
        anchor(npc, true)
    end
end

function M.Resume(npc)
    local cmd = M.Active[npc]
    if cmd and cmd.state == "paused" then
        cmd.state = cmd.resumeState
        cmd.issued = nil
        cmd.best = math.huge
        cmd.from = nil
        cmd.lastProgress = cmd.legTime or 0
        if cmd.state == "moving" and cmd.adapter == "nodes" then
            issue(cmd, cmd.points[cmd.index].pos)
        end
        emit(cmd, cmd.state)
    end
end

function M.Get(npc)
    return M.Active[npc]
end

function M.Think()
    budget = BUDGET
    local commands = {}
    for _, cmd in pairs(M.Active) do
        commands[#commands + 1] = cmd
    end
    for _, cmd in ipairs(commands) do
        if M.Active[cmd.npc] == cmd then
            update(cmd, TICK)
        end
    end
end

timer.Create("TalksmithQuests.Movement", TICK, 0, function()
    M.Think()
end)
