local Q = TalksmithQuests
local R = Q.Runtime
local players = player
R.FeatureHandlers = {}
local handlers = R.FeatureHandlers
R.Trackers = {}

local function send(player, run, kind, params)
    if IsValid(player) and Q.Network.Send then
        return Q.Network.Send("tsq_effect", player, { run = run.id, kind = kind, params = params or {} })
    end
end

local function angle(params, prefix)
    prefix = prefix or ""
    return Angle(params[prefix .. "pitch"] or 0, params[prefix .. "yaw"] or 0, params[prefix .. "roll"] or 0)
end

function R.InQuestVehicle(player, vehicle)
    local seat = player:GetVehicle()
    for _ = 1, 16 do
        if not IsValid(seat) then
            return false
        end
        if seat == vehicle then
            return true
        end
        seat = seat:GetParent()
    end
    return false
end

function R.Tagged(run, tag, kind)
    local found = {}
    local group = (run.tag_groups or {})[tag]
    for entity, owner in pairs(R.Owned) do
        if
            owner.run == run.id
            and owner.tag == tag
            and (not group or group.keys[owner.spawn])
            and IsValid(entity)
            and (not kind or kind == "npc" and entity:IsNPC() or kind == "vehicle" and owner.kind == "spawn_vehicle")
        then
            found[#found + 1] = entity
        end
    end
    return found
end

-- friendlyOnly: NPCs created hostile are enemies, not someone to protect,
-- even when the author left them on the same default tag. Decided at spawn
-- time: a ward that later turns hostile (a betrayal) is still the ward.
local function hostileRecord(spawn)
    return spawn ~= nil and spawn.hostile == true
end

function R.TagRecords(run, tag, kind, friendlyOnly)
    local count, missing = 0, false
    local group = (run.tag_groups or {})[tag]
    for key, spawn in pairs(run.spawns or {}) do
        if spawn.params.tag == tag and (not group or group.keys[key]) and (not kind or spawn.kind == kind) and not (friendlyOnly and hostileRecord(spawn)) then
            count = count + 1
            if spawn.removed then
                missing = true
            end
        end
    end
    return count, missing
end

local function setRelationship(entity, player, relationship)
    local disposition = relationship == "hostile" and D_HT or relationship == "friendly" and D_LI or D_NU
    local globalDisposition = entity.TSQOpenTarget == false and "D_NU"
        or relationship == "hostile" and "D_HT"
        or relationship == "friendly" and "D_LI"
        or "D_NU"
    entity:AddRelationship("player " .. globalDisposition .. " 90")
    entity:AddEntityRelationship(player, disposition, 99)
end

-- Several players can take one quest together: their NPCs and vehicles would
-- appear inside each other. Only a place taken by another run is avoided, so
-- one player always gets the exact positions from the editor.
local function flatRadius(entity)
    local mins, maxs = entity:OBBMins(), entity:OBBMaxs()
    return math.max(-mins.x, -mins.y, maxs.x, maxs.y, 8)
end

local function taken(entity, position, others)
    local radius, low, high = flatRadius(entity), entity:OBBMins().z, entity:OBBMaxs().z
    for _, other in ipairs(others) do
        local there = other:GetPos()
        local apart = Vector(there.x - position.x, there.y - position.y, 0):Length()
        if apart < (radius + flatRadius(other)) * 0.9
            and there.z + other:OBBMins().z < position.z + high
            and there.z + other:OBBMaxs().z > position.z + low then
            return true
        end
    end
    return false
end

R.RewardEntities = R.RewardEntities or {}

local function separate(entity, run)
    local strangers, solid = {}, {}
    for other in pairs(R.RewardEntities) do
        if other ~= entity and IsValid(other) then
            solid[#solid + 1] = other
            strangers[#strangers + 1] = other
        end
    end
    for other, owner in pairs(R.Owned) do
        if other ~= entity and IsValid(other) and not other.TSQDying and not other.TSQCleaning then
            solid[#solid + 1] = other
            if owner.run ~= run.id or other.TSQShifted then
                strangers[#strangers + 1] = other
            end
        end
    end
    local origin = entity:GetPos()
    if #strangers == 0 or not taken(entity, origin, strangers) then
        return
    end
    for _, player in ipairs(players.GetAll()) do
        solid[#solid + 1] = player
    end
    local mins, maxs = entity:OBBMins(), entity:OBBMaxs()
    local lift = Vector(0, 0, 12)
    local function sweep(from, to)
        return util.TraceHull({
            start = from,
            endpos = to,
            mins = mins,
            maxs = maxs,
            mask = MASK_SOLID,
            filter = function(hit)
                return not (hit:IsPlayer() or hit:IsNPC() or R.Owned[hit] or R.RewardEntities[hit])
            end,
        })
    end
    local grounded = sweep(origin + lift, origin - Vector(0, 0, 72)).Hit
    local step = flatRadius(entity) * 2 + 8
    for ring = 1, 5 do
        for turn = 0, ring * 8 - 1 do
            local direction = math.rad(turn * 45 / ring)
            local spot = origin + Vector(math.cos(direction), math.sin(direction), 0) * (step * ring)
            if not taken(entity, spot, solid) then
                local path = sweep(origin + lift, spot + lift)
                if not path.Hit and not path.StartSolid then
                    local floor = sweep(spot + lift, spot - Vector(0, 0, 72))
                    if not grounded or floor.Hit and not floor.StartSolid then
                        entity:SetPos(grounded and floor.HitPos + Vector(0, 0, 2) or spot)
                        entity.TSQShifted = true
                        return
                    end
                end
            end
        end
    end
end

local function followSpot(entity, player)
    local body = player
    if player:InVehicle() then
        body = player:GetVehicle()
        while IsValid(body:GetParent()) do
            body = body:GetParent()
        end
    end
    local gap = math.max(48, flatRadius(entity) + flatRadius(body) + 19)
    local origin, from = body:GetPos(), entity:GetPos()
    local lift, drop = Vector(0, 0, 18), Vector(0, 0, 72)
    local mins, maxs = entity:OBBMins(), entity:OBBMaxs()
    local function sweep(start, finish)
        return util.TraceHull({
            start = start,
            endpos = finish,
            mins = mins,
            maxs = maxs,
            mask = body == player and MASK_NPCSOLID or MASK_NPCSOLID_BRUSHONLY,
            filter = function(hit)
                return not (hit:IsPlayer() or hit:IsNPC())
            end,
        })
    end
    local side = math.atan2(from.y - origin.y, from.x - origin.x)
    for _, turn in ipairs({ 0, 45, -45, 90, -90, 135, -135, 180 }) do
        local direction = side + math.rad(turn)
        local spot = origin + Vector(math.cos(direction), math.sin(direction), 0) * gap
        local way = sweep(origin + lift, spot + lift)
        if not way.Hit and not way.StartSolid then
            local floor = sweep(spot + lift, spot - drop)
            if floor.Hit and not floor.StartSolid then
                return floor.HitPos, gap, origin
            end
        end
    end
    return origin, gap, origin
end

local function follow(entity, player, reach)
    if Q.Movement then
        Q.Movement.Release(entity)
    end
    local spot, gap, origin = followSpot(entity, player)
    if entity:GetPos():DistToSqr(origin) > math.max(reach, gap + 16) ^ 2 then
        entity:SetLastPosition(spot)
        entity:SetSchedule(SCHED_FORCED_GO_RUN)
    end
end

function R.ApplyLook(entity, params)
    entity:SetSkin(params.skin)
    local group = 0
    for value in params.bodygroups:gmatch("%d+") do
        entity:SetBodygroup(group, tonumber(value))
        group = group + 1
    end
    if params.material ~= "" then
        entity:SetMaterial(params.material)
    end
    entity:SetColor(Color(params.red, params.green, params.blue, params.alpha))
    if params.alpha < 255 then
        entity:SetRenderMode(RENDERMODE_TRANSCOLOR)
    end
end

R.Separate = separate

function R.LiftFromFloor(entity, reach)
    local origin = entity:GetPos()
    local low = entity:WorldSpaceAABB().z
    local function floorBelow(height)
        local trace = util.TraceLine({
            start = origin + Vector(0, 0, height),
            endpos = Vector(origin.x, origin.y, math.min(low, origin.z) - 1),
            mask = MASK_SOLID,
            filter = function(hit)
                return hit ~= entity and not (hit:IsPlayer() or hit:IsNPC() or R.Owned[hit] or R.RewardEntities[hit])
            end,
        })
        return trace.Hit and not trace.StartSolid and trace.HitPos.z or nil
    end
    reach = math.Clamp(reach or 8, 8, 128)
    local floor = floorBelow(8) or reach > 8 and floorBelow(reach)
    if floor and floor > low - 0.5 then
        entity:SetPos(origin + Vector(0, 0, floor - low + 2))
    end
end

function R.CreateFeatureSpawn(player, run, spawn, key)
    if spawn.removed or run.definition.settings.map ~= game.GetMap() or Q.DisabledActions and Q.DisabledActions[spawn.kind] then
        return false
    end
    for entity, owner in pairs(R.Owned) do
        if owner.run == run.id and owner.spawn == key and IsValid(entity) then
            return true
        end
    end
    if not Q.ValidateFeatureAction(spawn.kind, spawn.params) then
        return false
    end
    local params = Q.FeatureParams(spawn.kind, spawn.params)
    local class, entry = params.class, nil
    if spawn.kind == "spawn_vehicle" and params.source == "vehicle_list" then
        entry = (list.Get("Vehicles") or {})[class]
        if not entry then
            return false
        end
        class = entry.Class
    end
    local entity = ents.Create(class)
    if not IsValid(entity) then
        return false
    end
    -- Register before calling entity code so a failed spawn is still cleaned up.
    entity.TSQRun = run.id
    entity.TSQOwner = player
    entity.TSQTag = params.tag
    entity.TSQOpenTarget = params.open_target
    R.Owned[entity] = {
        run = run.id,
        node = spawn.node,
        spawn = key,
        tag = params.tag,
        kind = spawn.kind,
        cleanup = params.cleanup,
    }
    entity:SetPos(Vector(params.x, params.y, params.z))
    entity:SetAngles(angle(params))
    if entry then
        entity:SetModel(entry.Model)
        for name, value in pairs(entry.KeyValues or {}) do
            entity:SetKeyValue(name, value)
        end
        entity.ClassOverride = entry.Class
    end
    if params.model ~= "" then
        entity:SetModel(params.model)
    end
    if spawn.kind == "spawn_npc" and params.model ~= "" and class == "npc_citizen" then
        entity:SetKeyValue("citizentype", "4")
    end
    if spawn.kind == "spawn_npc" and params.weapon ~= "" then
        entity:SetKeyValue("additionalequipment", params.weapon)
    end
    entity:SetNWString("TSQRun", run.id)
    entity:SetNWString("TSQTag", params.tag)
    entity:Spawn()
    if not IsValid(entity) then
        R.Owned[entity] = nil
        return false
    end
    entity:Activate()
    if spawn.kind == "spawn_npc" and not entity:IsNPC() then
        entity.TSQCleaning = true
        entity:Remove()
        return false
    end
    if spawn.kind == "spawn_vehicle" and not entity:IsVehicle() and params.source ~= "scripted" then
        entity.TSQCleaning = true
        entity:Remove()
        return false
    end
    if spawn.kind == "spawn_npc" and params.model ~= "" and entity:GetModel():lower() ~= params.model:lower() then
        entity:SetModel(params.model)
    end
    if not params.frozen then
        R.LiftFromFloor(entity, spawn.reach)
        separate(entity, run)
    end
    R.ApplyLook(entity, params)
    if params.health and params.health > 0 then
        entity:SetHealth(params.health)
        entity:SetMaxHealth(params.health)
        if not entity:IsNPC() then
            entity.TSQDurability = params.health
        end
    end
    if entity:IsNPC() then
        setRelationship(entity, player, params.relationship or "neutral")
    end
    if params.frozen then
        local phys = entity:GetPhysicsObject()
        if IsValid(phys) then
            phys:EnableMotion(false)
        end
    end
    if entity.SetCreator then
        entity:SetCreator(player)
    end
    return true
end

local function spawnGroup(player, run, params, key, kind)
    local owned = 0
    for entity, owner in pairs(R.Owned) do
        if IsValid(entity) and owner.run == run.id then
            owned = owned + 1
        end
    end
    local count = params.count or 1
    if owned + count > 32 then
        return false
    end
    run.spawns = run.spawns or {}
    local created = {}
    if kind == "spawn_npc" and params.appearance == "offer" then
        -- Copy the quest offer NPC's look at spawn time, so a restored spawn
        -- keeps it. Without an offer NPC the "Model" field is used.
        local giver = R.FindActor(run.definition.settings.offer)
        if IsValid(giver) then
            params = Q.Copy(params)
            params.model = giver:GetModel() or params.model
            params.skin = giver:GetSkin() or params.skin
            local groups = {}
            for index = 0, giver:GetNumBodyGroups() - 1 do
                groups[#groups + 1] = giver:GetBodygroup(index)
            end
            params.bodygroups = table.concat(groups, " ")
        end
    end
    for i = 1, count do
        local id = key .. ":" .. i
        local params = Q.Copy(params)
        params.x = params.x + ((i - 1) % 4) * (params.spacing or 0)
        params.y = params.y + math.floor((i - 1) / 4) * (params.spacing or 0)
        run.spawns[id] = { kind = kind, params = params, node = run.node, reach = math.max((i - 1) % 4, math.floor((i - 1) / 4)) * (params.spacing or 0), hostile = kind == "spawn_npc" and params.relationship == "hostile" or nil }
        if not R.CreateFeatureSpawn(player, run, run.spawns[id], id) then
            run.spawns[id].removed = true
            for entity, owner in pairs(R.Owned) do
                if owner.run == run.id and created[owner.spawn] then
                    entity.TSQCleaning = true
                    entity:Remove()
                    R.Owned[entity] = nil
                end
            end
            for previous in pairs(created) do
                run.spawns[previous].removed = true
            end
            return false
        end
        created[id] = true
    end
    run.tag_groups = run.tag_groups or {}
    local visit = run.node .. ":" .. tostring(run.visits[run.node])
    local group = run.tag_groups[params.tag]
    if not group or group.visit ~= visit then
        group = { visit = visit, keys = {} }
        run.tag_groups[params.tag] = group
    end
    for id in pairs(created) do
        group.keys[id] = true
    end
    return true
end

for _, kind in ipairs({ "spawn_npc", "spawn_entity", "spawn_vehicle" }) do
    local spawnKind = kind
    handlers[kind] = function(player, run, params, key)
        return spawnGroup(player, run, params, key, spawnKind)
    end
end

local function removeTagged(player, run, params, key, vehicles)
    local targets = R.Tagged(run, params.tag, vehicles and "vehicle" or nil)
    if #targets == 0 then
        return true
    end
    -- Mark immediately so reconnect cannot resurrect a scheduled removal.
    for _, entity in ipairs(targets) do
        local owner = R.Owned[entity]
        if run.spawns[owner.spawn] then
            run.spawns[owner.spawn].removed = true
        end
    end
    local function remove()
        for _, entity in ipairs(targets) do
            if IsValid(entity) and entity.TSQRun == run.id then
                for _, passenger in ipairs(players.GetHumans()) do
                    if R.InQuestVehicle(passenger, entity) then
                        passenger:ExitVehicle()
                    end
                end
                R.RemoveOwned(entity)
            end
        end
    end
    if params.delay > 0 then
        timer.Simple(params.delay, remove)
    else
        remove()
    end
    return true
end

handlers.remove_entities = function(player, run, params, key)
    return removeTagged(player, run, params, key, false)
end
handlers.remove_vehicle = function(player, run, params, key)
    return removeTagged(player, run, params, key, true)
end

function R.RestoreLoadout(player, snapshot)
    if not player:Alive() then
        return false
    end
    player:StripWeapons()
    player:RemoveAllAmmo()
    for _, saved in ipairs(snapshot.weapons or {}) do
        local weapon = player:Give(saved.class, true)
        if not IsValid(weapon) then
            return false
        end
        weapon:SetClip1(saved.clip1)
        weapon:SetClip2(saved.clip2)
    end
    for ammo, value in pairs(snapshot.ammo or {}) do
        player:SetAmmo(value, tonumber(ammo))
    end
    if snapshot.active and snapshot.active ~= "" then
        player:SelectWeapon(snapshot.active)
    end
    return true
end

handlers.strip_weapons = function(player, run, params)
    if params.save then
        local progressData = Q.Progress.Load(player)
        if progressData.recovery then
            return false
        end
        for _, other in pairs(progressData.runs) do
            if other.saved_loadout then
                return false
            end
        end
        local snapshot = { weapons = {}, ammo = player:GetAmmo(), restore_on_finish = params.restore_on_finish }
        for _, weapon in ipairs(player:GetWeapons()) do
            snapshot.weapons[#snapshot.weapons + 1] = { class = weapon:GetClass(), clip1 = weapon:Clip1(), clip2 = weapon:Clip2() }
        end
        local active = player:GetActiveWeapon()
        snapshot.active = IsValid(active) and active:GetClass() or ""
        run.saved_loadout = snapshot
        if not Q.Progress.Commit(player, progressData) then
            return false
        end
    end
    player:StripWeapons()
    player:RemoveAllAmmo()
    return true
end
handlers.restore_weapons = function(player, run)
    if not run.saved_loadout then
        return true
    end
    if not R.RestoreLoadout(player, run.saved_loadout) then
        return false
    end
    run.saved_loadout = nil
    return true
end
handlers.set_health = function(player, run, params)
    player:SetHealth(params.full and player:GetMaxHealth() or params.amount)
    return true
end
handlers.set_armor = function(player, run, params)
    player:SetArmor(params.amount)
    return true
end
handlers.manage_time = function(player, run, params)
    local field = params.scope == "stage" and "stage_deadline" or "deadline"
    local original = params.scope == "stage" and run.definition.nodes[run.node].timeout or run.definition.settings.time_limit
    local now = os.time()
    if params.mode == "clear" then
        run[field] = nil
        if params.scope == "stage" then
            run.stage_timer_override = true
        end
    elseif params.mode == "reset" then
        run[field] = (original or 0) > 0 and now + original or nil
    elseif params.mode == "set" then
        run[field] = now + params.seconds
    else
        run[field] = (run[field] or now) + params.seconds
    end
    if params.scope == "stage" then
        run.stage_timer_override = true
    end
    return true
end

function R.SafeTeleport(player, params)
    local pos = Vector(params.x, params.y, params.z)
    if not util.IsInWorld(pos) then
        return false
    end
    local mins, maxs = player:GetHull()
    local trace = util.TraceHull({
        start = pos,
        endpos = pos,
        mins = mins,
        maxs = maxs,
        filter = player,
        mask = MASK_PLAYERSOLID,
    })
    if trace.StartSolid or trace.AllSolid or trace.Hit then
        return false
    end
    player:ExitVehicle()
    player:SetPos(pos)
    player:SetEyeAngles(angle(params))
    player:SetLocalVelocity(Vector(0, 0, 0))
    return true
end

handlers.teleport = function(player, run, params)
    return R.SafeTeleport(player, params)
end
handlers.respawn_point = function(player, run, params)
    run.respawn_point = params.enabled and Q.Copy(params) or nil
    return true
end
handlers.set_variable = function(player, run, params)
    run.variables = run.variables or {}
    local value = params.operation == "add" and (run.variables[params.name] or 0) + params.value or params.value
    if not Q.IsFinite(value) or math.abs(value) > 1000000 then
        return false
    end
    run.variables[params.name] = value
    return true
end
handlers.npc_relationship = function(player, run, params)
    local targets = R.Tagged(run, params.tag, "npc")
    if #targets == 0 then
        return false
    end
    for _, entity in ipairs(targets) do
        setRelationship(entity, player, params.relationship)
        local record = run.spawns[R.Owned[entity].spawn]
        if record then
            record.params.relationship = params.relationship
        end
    end
    return true
end
-- Orders every NPC of the tag; also repeated after a reconnect, when the
-- NPCs have been created again and stand where they first appeared.
local function moveNPCs(player, run, params, targets)
    for _, entity in ipairs(targets) do
        if params.follow then
            follow(entity, player, 128)
        elseif not Q.Movement then
            entity:SetLastPosition(Vector(params.x, params.y, params.z))
            entity:SetSchedule(SCHED_FORCED_GO_RUN)
        else
            -- Point moves go through the movement controller (AI Nodes / Navmesh).
            local function report(reason)
                R.Log(run, "npc " .. params.tag .. " movement failed: " .. tostring(reason))
                -- An NPC removed with its quest, or killed, needs no comment here.
                if IsValid(player) and reason ~= "target_lost" then
                    Q.Tell(player, Q.L("[Quest] The NPC \"%s\" did not reach the point: %s", params.tag, Q.Movement.Reasons[reason] or tostring(reason)))
                end
            end
            local cmd, reason = Q.Movement.Start(entity, {
                target = Vector(params.x, params.y, params.z),
                mode = params.mode,
                nav = params.nav,
                id = run.id .. ":" .. params.tag,
                owner = player,
                onEvent = function(_, state, why)
                    if state == "failed" then
                        report(why)
                    end
                end,
            })
            if not cmd then
                report(reason)
            end
        end
    end
end

handlers.move_npc = function(player, run, params)
    local targets = R.Tagged(run, params.tag, "npc")
    if #targets == 0 then
        return false
    end
    run.npc_moves = run.npc_moves or {}
    run.npc_moves[params.tag] = Q.Copy(params)
    moveNPCs(player, run, params, targets)
    return true
end
handlers.quest_event = function(player, run, params)
    -- Next tick: the lifecycle that runs this action may hold the progress lock.
    timer.Simple(0, function()
        if IsValid(player) and Q.Event then
            Q.Event(player, params.event, params.quest ~= "" and params.quest or nil)
        end
    end)
    return true
end
handlers.camera = function(player, run, params)
    run.camera_pvs = {
        x = params.x,
        y = params.y,
        z = params.z,
        end_x = params.end_x,
        end_y = params.end_y,
        end_z = params.end_z,
        expires = CurTime() + params.duration,
    }
    return send(player, run, "camera", params)
end
handlers.stop_camera = function(player, run)
    run.camera_pvs = nil
    return send(player, run, "stop_camera")
end
handlers.music = function(player, run, params)
    run.music = Q.Copy(params)
    return send(player, run, "music", params)
end
handlers.stop_music = function(player, run)
    run.music = nil
    return send(player, run, "stop_music")
end
handlers.track_player = function(player, run, params)
    run.tracking = Q.Copy(params)
    run.tracking.expires = params.duration > 0 and os.time() + params.duration or nil
    R.Trackers[run.id] = { player = player, run = run, seen = {} }
    return true
end

function R.Untrack(run)
    local tracker = R.Trackers[run.id]
    if tracker then
        for player in pairs(tracker.seen) do
            send(player, run, "untrack")
        end
    end
    R.Trackers[run.id] = nil
end

handlers.untrack_player = function(player, run)
    run.tracking = nil
    R.Untrack(run)
    return true
end

function R.FinishFeatures(player, progressData, run)
    R.Untrack(run)
    send(player, run, "clear")
    if run.saved_loadout and run.saved_loadout.restore_on_finish then
        if not R.RestoreLoadout(player, run.saved_loadout) then
            progressData.recovery = { loadout = Q.Copy(run.saved_loadout) }
        end
        run.saved_loadout = nil
    end
end

function R.PauseFeatures(player, run)
    R.Untrack(run)
    run.camera_pvs = nil
    send(player, run, "clear")
end

function R.ResumeFeatures(player, run)
    run.camera_pvs = nil
    if run.music then
        handlers.music(player, run, run.music)
    end
    if run.tracking and (not run.tracking.expires or os.time() < run.tracking.expires) then
        R.Trackers[run.id] = { player = player, run = run, seen = {} }
    end
    for tag, params in pairs(run.npc_moves or {}) do
        moveNPCs(player, run, params, R.Tagged(run, tag, "npc"))
    end
end

-- Weapons kept by a quest that ended while they could not be given back.
function R.RestoreRecovery(player, progressData)
    if progressData.recovery and progressData.recovery.loadout and R.RestoreLoadout(player, progressData.recovery.loadout) then
        progressData.recovery = nil
        Q.Progress.Save(player, progressData)
    end
end

hook.Add("PlayerSpawn", "TalksmithQuests.FeatureRespawn", function(player)
    timer.Simple(0.2, function()
        if not IsValid(player) or not player:Alive() then
            return
        end
        local progressData = Q.Progress.Load(player)
        if not progressData then
            return
        end
        R.RestoreRecovery(player, progressData)
        -- Newest authored point wins deterministically when quests overlap.
        local selected
        for _, run in pairs(progressData.runs) do
            if
                not run.paused
                and run.respawn_point
                and run.definition.settings.map == game.GetMap()
                and (not selected or run.started > selected.started or run.started == selected.started and run.id > selected.id)
            then
                selected = run
            end
        end
        if selected then
            R.SafeTeleport(player, selected.respawn_point)
        end
    end)
end)

hook.Add("SetupPlayerVisibility", "TalksmithQuests.CameraPVS", function(player)
    local progressData = Q.Progress.Load(player)
    if not progressData then
        return
    end
    for _, run in pairs(progressData.runs) do
        local params = run.camera_pvs
        if params and params.expires > CurTime() then
            AddOriginToPVS(Vector(params.x, params.y, params.z))
            AddOriginToPVS(Vector(params.end_x, params.end_y, params.end_z))
        end
    end
end)

hook.Add("PlayerDeath", "TalksmithQuests.PlayerKillObjective", function(victim, inflictor, attacker)
    if IsValid(attacker) and attacker:IsPlayer() and attacker ~= victim then
        R.Emit(attacker, "feature_kill_player", {
            team = victim:Team(),
            key = R.BootID .. ":playerkill:" .. victim:GetCreationID() .. ":" .. tostring(CurTime()),
        })
    end
end)

local function destroyed(entity, attacker)
    local owner = R.Owned[entity]
    if not owner or entity.TSQCleaning or entity.TSQDestroyCredited then
        return
    end
    entity.TSQDestroyCredited = true
    local credited = R.CreditTo(entity, attacker, owner)
    local player = entity.TSQOwner
    if IsValid(player) then
        local progressData = Q.Progress.Load(player)
        local run = progressData and progressData.runs[owner.run]
        if run and run.spawns[owner.spawn] then
            run.spawns[owner.spawn].removed = true
            Q.Progress.Save(player, progressData)
        end
    end
    R.EmitSafe(credited, "feature_destroy", { run = owner.run, tag = owner.tag, key = R.BootID .. ":destroy:" .. entity:GetCreationID() })
end

hook.Add("OnNPCKilled", "TalksmithQuests.FeatureDestroyed", function(npc, attacker)
    R.MarkDying(npc)
    destroyed(npc, attacker)
end)

hook.Add("EntityTakeDamage", "TalksmithQuests.FeatureDamage", function(entity, damage)
    if not R.Owned[entity] or entity.TSQCleaning then
        return
    end
    local attacker = damage:GetAttacker()
    if entity.TSQOpenTarget == false and attacker ~= entity.TSQOwner and IsValid(attacker) and attacker:IsPlayer() then
        return true
    end
    if entity.TSQDurability then
        entity.TSQDurability = entity.TSQDurability - math.max(0, damage:GetDamage())
        if entity.TSQDurability <= 0 then
            destroyed(entity, attacker)
            entity:Remove()
        end
        return true
    end
end)

-- A tag group with friendly or neutral NPCs: those are the wards, hostile
-- ones on the same tag are attackers. An all-hostile group stays whole.
local function mixedGroup(run, tag)
    local group = (run.tag_groups or {})[tag]
    local friendly, hostile = false, false
    for key, spawn in pairs(run.spawns or {}) do
        if spawn.kind == "spawn_npc" and spawn.params.tag == tag and (not group or group.keys[key]) then
            if hostileRecord(spawn) then
                hostile = true
            else
                friendly = true
            end
        end
    end
    return friendly and hostile
end

function R.FriendlyTargets(run, targets, tag)
    if not mixedGroup(run, tag) then
        return targets
    end
    local list = {}
    for _, entity in ipairs(targets) do
        local owner = R.Owned[entity]
        if not hostileRecord(owner and run.spawns and run.spawns[owner.spawn]) then
            list[#list + 1] = entity
        end
    end
    return list
end

local function objectiveGroup(run, objective, kind, friendlyOnly)
    local tag = (objective.params or {}).tag or "target"
    local targets = R.Tagged(run, tag, kind)
    friendlyOnly = friendlyOnly and mixedGroup(run, tag)
    if friendlyOnly then
        targets = R.FriendlyTargets(run, targets, tag)
    end
    local count, missing = R.TagRecords(run, tag, "spawn_" .. kind, friendlyOnly)
    if count == 0 or missing or #targets ~= count then
        return nil
    end
    return targets
end

local function livingObjectiveNPCs(run, objective)
    local targets = objectiveGroup(run, objective, "npc", true)
    for _, entity in ipairs(targets or {}) do
        if entity:Health() <= 0 then
            return nil
        end
    end
    return targets
end

local objectiveHandlers = {
    vehicle = function(player, run, objective, old)
        local targets = objectiveGroup(run, objective, "vehicle")
        if not targets then
            return old, "quest_vehicle_lost"
        end
        for _, entity in ipairs(targets) do
            if R.InQuestVehicle(player, entity) then
                return objective.target
            end
        end
        return old
    end,
    protect = function(player, run, objective, old)
        if not livingObjectiveNPCs(run, objective) then
            return old, "protected_target_lost"
        end
        return math.min(objective.target, os.time() - run.entered)
    end,
    escort = function(player, run, objective, old)
        local targets = livingObjectiveNPCs(run, objective)
        if not targets then
            return old, "protected_target_lost"
        end

        local arrived = true
        local destination = Q.Position(objective.placement)
        local radiusSquared = objective.placement.radius ^ 2
        for _, entity in ipairs(targets) do
            if entity:GetPos():DistToSqr(destination) > radiusSquared then
                arrived = false
                if (objective.params or {}).follow ~= false then
                    follow(entity, player, 0)
                end
            end
        end
        return arrived and objective.target or old
    end,
}

function R.FeatureObjective(player, run, objective, old)
    local evaluate = objectiveHandlers[objective.type]
    if not evaluate then
        return old
    end
    return evaluate(player, run, objective, old)
end

function R.RouteTarget(player, run, node, default)
    local route = node.routing
    if not route or route.mode == "next" then
        return default
    end
    if route.mode == "goto" or route.mode == "finish" then
        return route.target
    end
    if route.mode == "condition" then
        local provider = Q.Conditions[route.condition.id]
        local ok, result = pcall(provider.run, player, run, route.condition.params or {})
        if not ok then
            R.Log(run, "route condition failed")
            return nil
        end
        return result and route.yes or route.no
    end
    local total = 0
    for _, weight in pairs(route.targets) do
        total = total + weight
    end
    local roll = math.random(total)
    for _, id in ipairs(Q.SortedKeys(route.targets)) do
        roll = roll - route.targets[id]
        if roll <= 0 then
            return id
        end
    end
end

function R.FeatureVehicleAllowed(player, run, objective)
    if not objective.vehicle_tag or objective.vehicle_tag == "" then
        return true
    end
    local targets = R.Tagged(run, objective.vehicle_tag, "vehicle")
    local count, missing = R.TagRecords(run, objective.vehicle_tag, "spawn_vehicle")
    if count == 0 or missing or #targets ~= count then
        return false, "quest_vehicle_lost"
    end
    for _, entity in ipairs(targets) do
        if R.InQuestVehicle(player, entity) then
            return true
        end
    end
    return false
end

function R.ObjectivePlacement(player, run, objective)
    if objective.type == "collect" and istable(objective.points) and #objective.points > 0 then
        for entity, owner in pairs(R.Owned) do
            if owner.run == run.id and owner.objective == objective.id and owner.node == run.node and IsValid(entity) then
                return Q.Placement(entity:GetPos())
            end
        end
    end
    -- Authored destinations stay visible for escort and driving objectives.
    if objective.placement then
        return
    end
    local tag = (objective.params or {}).tag or objective.tag or objective.vehicle_tag
    if not tag then
        return
    end
    local nearest, dist
    for _, entity in ipairs(R.Tagged(run, tag)) do
        local distance = player:GetPos():DistToSqr(entity:GetPos())
        if not dist or distance < dist then
            nearest = entity
            dist = distance
        end
    end
    if nearest then
        return Q.Placement(nearest:WorldSpaceCenter()), nearest:EntIndex()
    end
end

-- Entities a goal is about: NPCs to kill, protect or escort, objects to
-- destroy, the quest vehicle. The client draws a marker above each of them.
-- scan = true: the goal counts any NPC of a class on the map, so the client
-- looks for nearby ones itself.
function R.ObjectiveTargets(run, objective)
    local found, scan = {}, false
    local params = objective.params or {}
    if objective.type == "kill" then
        local tag = objective.tag ~= "" and objective.tag or nil
        for entity, owner in pairs(R.Owned) do
            if
                owner.run == run.id
                and IsValid(entity)
                and entity:IsNPC()
                and (objective.class == "*" or entity:GetClass() == objective.class)
                and (not tag or owner.tag == tag)
            then
                found[#found + 1] = entity
            end
        end
        scan = not objective.owned and not tag
    elseif Q.InList(objective.type, { "protect", "escort" }) then
        found = R.FriendlyTargets(run, R.Tagged(run, params.tag or "target", "npc"), params.tag or "target")
    elseif objective.type == "destroy" then
        found = R.Tagged(run, params.tag or "target")
    elseif objective.type == "vehicle" then
        found = R.Tagged(run, params.tag or "target", "vehicle")
    elseif objective.type == "collect" and not objective.hidden then
        for entity, owner in pairs(R.Owned) do
            if owner.run == run.id and owner.objective == objective.id and owner.node == run.node and IsValid(entity) then
                found[#found + 1] = entity
            end
        end
        return {}, false, found
    end
    local indices = {}
    for index, entity in ipairs(found) do
        if index > 24 then
            break
        end
        indices[#indices + 1] = entity:EntIndex()
    end
    return indices, scan, found
end

-- Marked targets stay networked to their owner even when far away, so the
-- client always knows where they are. Rebuilt once per second.
R.TargetCache = setmetatable({}, { __mode = "k" })
local function updateTargets(player, progress)
    local list = {}
    for _, run in pairs(progress and progress.runs or {}) do
        local node = run.status == "active" and not run.paused and run.definition.nodes[run.node]
        for _, objective in ipairs(node and node.type == "Stage" and node.objectives or {}) do
            if (run.progress[objective.id] or 0) < objective.target then
                local _, _, entities = R.ObjectiveTargets(run, objective)
                for index, entity in ipairs(entities) do
                    if index > 32 then
                        break
                    end
                    list[#list + 1] = entity
                    -- NPC health is not networked by the engine.
                    if entity:IsNPC() then
                        entity:SetNWInt("TSQHealth", math.max(0, entity:Health()))
                        entity:SetNWInt("TSQMaxHealth", math.max(1, entity:GetMaxHealth()))
                    end
                end
            end
        end
    end
    R.TargetCache[player] = list
end

hook.Add("SetupPlayerVisibility", "TalksmithQuests.TargetPVS", function(player)
    for _, entity in ipairs(R.TargetCache[player] or {}) do
        if IsValid(entity) then
            AddOriginToPVS(entity:GetPos())
        end
    end
end)

hook.Add("PostEntityTakeDamage", "TalksmithQuests.TargetHealth", function(entity)
    if R.Owned[entity] and IsValid(entity) and entity:IsNPC() then
        entity:SetNWInt("TSQHealth", math.max(0, entity:Health()))
    end
end)

local function updateFollowingNPCs(player, run)
    if run.status ~= "active" or run.paused then
        return
    end
    for tag, params in pairs(run.npc_moves or {}) do
        if params.follow then
            for _, entity in ipairs(R.Tagged(run, tag, "npc")) do
                follow(entity, player, 128)
            end
        end
    end
end

local function updatePlayerTracker(tracker, onlinePlayers)
    local run, params = tracker.run, tracker.run.tracking
    if not IsValid(tracker.player) or not params or params.expires and os.time() >= params.expires then
        R.Untrack(run)
        return
    end

    local selectedTeams = {}
    for teamID in params.teams:gmatch("%d+") do
        selectedTeams[tonumber(teamID)] = true
    end
    local recipients = {}
    local marker = { position = Q.Placement(tracker.player:WorldSpaceCenter()), text = params.text, expires = CurTime() + 2.5 }
    for _, player in ipairs(onlinePlayers) do
        if player ~= tracker.player and selectedTeams[player:Team()] then
            recipients[player] = true
            send(player, run, "track", marker)
        end
    end
    for player in pairs(tracker.seen) do
        if not recipients[player] then
            send(player, run, "untrack")
        end
    end
    tracker.seen = recipients
end

local function featureTick()
    local onlinePlayers = players.GetHumans()
    for _, player in ipairs(onlinePlayers) do
        local progress = Q.Progress.Load(player)
        for _, run in pairs(progress and progress.runs or {}) do
            updateFollowingNPCs(player, run)
        end
        updateTargets(player, progress)
    end
    for _, tracker in pairs(R.Trackers) do
        updatePlayerTracker(tracker, onlinePlayers)
    end
end

timer.Create("TalksmithQuests.FeatureTick", 1, 0, featureTick)
