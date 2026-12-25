local Q = TalksmithQuests
local M = Q.Movement

-- In-game prototype check for the movement controller (stage 1).
-- Commands are for authors with the "placements" right; they spawn test NPCs,
-- send them to aimed points and report every state change in chat, together
-- with path size and any teleport-like jump (which must never happen).
util.AddNetworkString("tsq_nav_debug")

local tests = {} -- [player] = { npcs = {}, route = {} }

local function allowed(ply)
    return IsValid(ply) and (ply:IsSuperAdmin() or Q.CanEdit(ply, "placements"))
end

local function say(ply, text)
    if IsValid(ply) then
        Q.Tell(ply, "[TSQ nav] " .. text)
    end
    print("[TSQ nav] " .. text)
end

local function state(ply)
    tests[ply] = tests[ply] or { npcs = {}, route = {} }
    local t = tests[ply]
    for i = #t.npcs, 1, -1 do
        if not IsValid(t.npcs[i]) then
            table.remove(t.npcs, i)
        end
    end
    return t
end

local function aim(ply)
    local tr = ply:GetEyeTrace()
    return tr.HitPos + tr.HitNormal * 2
end

local function sendDebug(ply, npc, cmd)
    net.Start("tsq_nav_debug")
    net.WriteUInt(npc:EntIndex(), 16)
    local points = cmd and cmd.path or (cmd and { cmd.points[cmd.index].pos }) or {}
    net.WriteUInt(math.min(#points, 255), 8)
    for i = 1, math.min(#points, 255) do
        net.WriteVector(points[i])
    end
    net.WriteBool(cmd and cmd.issued ~= nil or false)
    net.WriteVector(cmd and cmd.issued or vector_origin)
    net.Send(ply)
end

local function describe(npc)
    return "#" .. npc:EntIndex() .. " " .. npc:GetClass()
end

local function start(ply, npc, opts)
    local started = CurTime()
    opts.onEvent = function(cmd, newState, reason)
        local extra = ""
        if newState == "moving" and cmd.adapter == "navmesh" and cmd.path then
            local length, previous = 0, npc:GetPos()
            for _, point in ipairs(cmd.path) do
                length = length + previous:Distance(point)
                previous = point
            end
            extra = string.format(Q.L(" · navmesh: %d areas, %d points, ~%d u"), #(cmd.areas or {}), #cmd.path, length)
        elseif newState == "moving" then
            extra = Q.L(" · AI Nodes (standard route)")
        end
        if cmd.fallback and newState == "planning" then
            extra = Q.L(" · the standard route did not work, switching to Navmesh")
        end
        if newState == "waiting" then
            extra = string.format(Q.L(" · point %d/%d reached in %.1f s"), cmd.index, #cmd.points, CurTime() - started)
        end
        say(ply, describe(npc) .. ": " .. newState .. (reason and (" (" .. reason .. ")") or "") .. extra)
        sendDebug(ply, npc, cmd)
    end
    local cmd, reason = M.Start(npc, opts)
    if not cmd then
        say(ply, Q.L("%s: refused — %s", describe(npc), tostring(reason)))
    end
end

local commands = {}

function commands.status(ply)
    local map = game.GetMap()
    local nodes = file.Exists("maps/graphs/" .. map .. ".ain", "GAME")
    local areas = navmesh.IsLoaded() and navmesh.GetNavAreaCount() or 0
    say(ply, string.format(Q.L("map %s · AI Nodes (.ain): %s · Navmesh: %s"), map, nodes and Q.L("yes") or Q.L("no"), areas > 0 and (Q.L("%s areas", areas)) or Q.L("no")))
    say(ply, Q.L(".ain is only a hint; the real check is how the NPC moves."))
end

function commands.spawn(ply, args)
    local npc = ents.Create(args[1] or "npc_citizen")
    if not IsValid(npc) or not npc:IsNPC() then
        return say(ply, Q.L("could not create the NPC"))
    end
    npc:SetPos(aim(ply))
    npc:SetAngles(Angle(0, ply:EyeAngles().y + 180, 0))
    npc:Spawn()
    npc:Activate()
    npc:SetHealth(10000)
    npc:AddEntityRelationship(ply, D_LI, 99)
    table.insert(state(ply).npcs, npc)
    say(ply, Q.L("created %s", describe(npc)))
end

local function navArg(value)
    return Q.InList(value, { "auto", "nodes", "navmesh" }) and value or "auto"
end

function commands.go(ply, args)
    local t = state(ply)
    if #t.npcs == 0 then
        return say(ply, Q.L("first run talksmith_quest_nav_spawn"))
    end
    local target = aim(ply)
    for _, npc in ipairs(t.npcs) do
        start(ply, npc, { target = target, nav = navArg(args[1]), mode = args[2] == "walk" and "walk" or "run" })
    end
end

function commands.point(ply)
    local route = state(ply).route
    if #route >= 32 then
        return say(ply, Q.L("the route already has 32 points"))
    end
    route[#route + 1] = { pos = aim(ply) }
    say(ply, Q.L("point %s added", #route))
end

function commands.route(ply, args)
    local t = state(ply)
    if #t.route == 0 or #t.npcs == 0 then
        return say(ply, Q.L("NPCs (spawn) and points (point) are needed"))
    end
    for _, npc in ipairs(t.npcs) do
        start(ply, npc, { points = t.route, nav = navArg(args[1]), mode = args[2] == "walk" and "walk" or "run", loop = args[3] == "loop" })
    end
end

function commands.pause(ply)
    for _, npc in ipairs(state(ply).npcs) do
        M.Pause(npc)
    end
end

function commands.resume(ply)
    for _, npc in ipairs(state(ply).npcs) do
        M.Resume(npc)
    end
end

function commands.stop(ply)
    for _, npc in ipairs(state(ply).npcs) do
        M.Stop(npc, "stopped")
    end
end

function commands.clear(ply)
    local t = state(ply)
    for _, npc in ipairs(t.npcs) do
        M.Stop(npc, "stopped")
        npc:Remove()
    end
    tests[ply] = nil
    say(ply, Q.L("test NPCs and the route were removed"))
end

for name, fn in pairs(commands) do
    concommand.Add("talksmith_quest_nav_" .. name, function(ply, _, args)
        if not allowed(ply) then
            return
        end
        fn(ply, args)
    end)
end

-- Teleport guard: a test NPC must only move by walking.
local last = {}
timer.Create("TalksmithQuests.NavTestWatch", 0.1, 0, function()
    for ply, t in pairs(tests) do
        if not IsValid(ply) then
            tests[ply] = nil
        else
            for _, npc in ipairs(t.npcs) do
                if IsValid(npc) then
                    local pos = npc:GetPos()
                    if last[npc] and last[npc]:Distance(pos) > 64 then
                        say(ply, Q.L("%s: jumped %s u in 0.1 s — that is a teleport, the prototype failed", describe(npc), math.floor(last[npc]:Distance(pos))))
                    end
                    last[npc] = pos
                    local cmd = M.Get(npc)
                    if cmd and cmd.issued ~= (t.sent and t.sent[npc]) then
                        t.sent = t.sent or {}
                        t.sent[npc] = cmd.issued
                        sendDebug(ply, npc, cmd)
                    end
                end
            end
        end
    end
end)
