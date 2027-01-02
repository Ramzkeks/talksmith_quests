local Q = TalksmithQuests
local R = Q.Runtime
R.Owned = R.Owned or {}
R.Locks = setmetatable({}, { __mode = "k" })
R.BootID = tostring(os.time()) .. ":" .. tostring(SysTime())
R.UseLatch = setmetatable({}, { __mode = "k" })

local function active(r)
    return r.status == "active" or r.status == "ready"
end

-- The run belongs to another map: it waits, untouched, until the return.
function R.Away(r)
    return r.definition.settings.map ~= game.GetMap()
end

-- Continue after a pause: every clock moves by the time that was skipped.
function R.Unpause(r)
    if not r.paused then
        return
    end
    local delta = math.max(0, os.time() - r.paused)
    r.entered = r.entered + delta
    if r.deadline then
        r.deadline = r.deadline + delta
    end
    if r.stage_deadline then
        r.stage_deadline = r.stage_deadline + delta
    end
    if r.tracking and r.tracking.expires then
        r.tracking.expires = r.tracking.expires + delta
    end
    r.paused = nil
end

function R.Log(r, message)
    r.log = r.log or {}
    r.log[#r.log + 1] = { time = os.time(), node = r.node, message = message }
    if #r.log > 80 then
        table.remove(r.log, 1)
    end
end

function R.Sync(ply, notice)
    if Q.Network.SendState then
        Q.Network.SendState(ply, notice)
    end
end

-- A quest often ends inside the death of its last NPC. Removing the NPC right
-- there would take its body away too: the game makes the body a moment later.
function R.RemoveOwned(ent)
    ent.TSQCleaning = true
    if not ent.TSQDying then
        ent:Remove()
    end
end

function R.MarkDying(npc)
    if npc.TSQDying or not npc.TSQRun then
        return
    end
    npc.TSQDying = true
    -- Some NPCs stay in the world after death: they go away with the bodies.
    timer.Simple(Q.Config.corpse_time or 20, function()
        if IsValid(npc) then
            npc.TSQCleaning = true
            npc:Remove()
        end
    end)
end

-- "Keep corpses" is on: the body is a server object and would stay forever.
hook.Add("CreateEntityRagdoll", "TalksmithQuests.Corpse", function(owner, body)
    if not IsValid(owner) or not owner.TSQRun or not owner:IsNPC() or not IsValid(body) then
        return
    end
    -- A body falling onto living NPCs hurts them: it must not finish off others.
    body:SetCollisionGroup(COLLISION_GROUP_WEAPON)
    timer.Simple(Q.Config.corpse_time or 20, function()
        if not IsValid(body) then
            return
        end
        local alpha = 255
        body:SetRenderMode(RENDERMODE_TRANSCOLOR)
        timer.Create("TalksmithQuests.Corpse." .. body:GetCreationID(), 0.05, 20, function()
            if not IsValid(body) then
                return
            end
            alpha = alpha - 13
            if alpha <= 0 then
                body:Remove()
            else
                local color = body:GetColor()
                body:SetColor(Color(color.r, color.g, color.b, alpha))
            end
        end)
    end)
end)

function R.Cleanup(r, node, preserve)
    for ent, owner in pairs(R.Owned) do
        if owner.run == r.id and (not node or owner.node == node and (owner.cleanup or "exit") == "exit") then
            if not preserve and owner.spawn and r.spawns and r.spawns[owner.spawn] then
                r.spawns[owner.spawn].removed = true
            end
            if IsValid(ent) and ent.TSQRun == r.id then
                R.RemoveOwned(ent)
            end
            R.Owned[ent] = nil
        end
    end
end

function R.Effects(ply, d, r, list, key, reward)
    local queue, complete = {}, true
    for i, e in ipairs(list or {}) do
        local effectID = key .. ":" .. i
        if not r.effects[effectID] then
            local provider = (reward and Q.Rewards or Q.Actions)[e.id]
            local usable = provider and not (Q.DisabledActions and Q.DisabledActions[e.id])
            local valid, accepted = false, false
            if usable then
                valid, accepted = pcall(provider.validate, e.params or {})
            end
            if not valid or not accepted then
                complete = false
                break
            end
            queue[#queue + 1] = { id = effectID, run = provider.run, params = e.params or {} }
        elseif r.effects[effectID] ~= "done" then
            complete = false
            break
        end
    end
    if #queue == 0 then
        return complete
    end
    -- Persist intent BEFORE touching the game world. Pending effects are never
    -- replayed. The whole list is one write: a write per effect froze the game.
    for _, effect in ipairs(queue) do
        r.effects[effect.id] = "pending"
    end
    if not Q.Progress.Commit(ply, d) then
        return false
    end
    for index, effect in ipairs(queue) do
        local ok, result = true, true
        if not r.test or not reward then
            ok, result = pcall(effect.run, ply, r, effect.params, effect.id)
        end
        local failed = not ok or result == false
        r.effects[effect.id] = failed and "failed" or "done"
        R.Log(r, "effect " .. effect.id .. " " .. r.effects[effect.id])
        if failed then
            -- The rest of the list has not started.
            for rest = index + 1, #queue do
                r.effects[queue[rest].id] = nil
            end
            Q.Progress.Save(ply, d)
            return false
        end
    end
    return Q.Progress.Save(ply, d) and complete
end

local function lifecycle(ply, d, r, event)
    local n = r.definition.nodes[r.node]
    return R.Effects(
        ply,
        d,
        r,
        n and n.events and n.events[event],
        r.node .. ":" .. tostring(r.visits[r.node]) .. ":" .. event .. ":" .. (event == "progress" and tostring(r.event_sequence) or ""),
        false
    )
end

function R.Finish(ply, d, r, status, reason)
    if not active(r) or r.finishing then
        return false
    end
    r.finishing = true
    if Q.Bridge then
        Q.Bridge.Close(ply, r)
    end
    -- Quest actions belong to the quest's own map (teleports, spawns).
    if not R.Away(r) and not lifecycle(ply, d, r, status == "abandoned" and "cancel" or status == "completed" and "complete" or "fail") then
        status = "failed"
        reason = "effect_failed"
    end
    if status == "completed" then
        for _, entry in ipairs(r.rewards) do
            if not R.Effects(ply, d, r, entry.effects, "reward:" .. entry.node, true) then
                status = "failed"
                reason = "reward_requires_review"
                break
            end
        end
    end
    if R.FinishFeatures then
        R.FinishFeatures(ply, d, r)
    end
    R.Log(r, reason or status)
    r.status = status
    d.history[#d.history + 1] = {
        id = r.id,
        quest = r.quest,
        title = r.definition.meta.title,
        status = status,
        time = os.time(),
        cooldown = os.time() + (r.definition.settings.cooldown or 0),
        test = r.test,
        reason = reason,
        text = status == "failed" and r.fail_text or nil,
        log = Q.Copy(r.log),
        effects = Q.Copy(r.effects),
    }
    -- Keep completion history: prerequisites and non-repeatability depend on it.
    d.runs[r.id] = nil
    if d.tracked == r.id then
        d.tracked = ""
    end
    R.Cleanup(r)
    if not Q.Progress.Commit(ply, d) then
        return false
    end
    local title = Q.L("\"%s\"", r.definition.meta.title)
    R.Sync(ply, ({
        completed = Q.L("Quest completed: %s", title),
        failed = Q.L("Quest failed: %s", title),
        abandoned = Q.L("You abandoned the quest: %s", title),
        cancelled = Q.L("Quest cancelled: %s", title),
        expired = Q.L("Time is up: %s", title),
    })[status] or title)
    hook.Run("TalksmithQuests.Finished", ply, r.id, status)
    return true
end

-- A quest closed by its author cannot be taken by players; editor test runs
-- still start it. The saved draft wins over the published copy, so closing
-- or reopening takes effect on save, without publishing again.
function R.Closed(definition)
    local draft = Q.Store and Q.Store.Drafts and Q.Store.Drafts[definition.id]
    local settings = draft and draft.settings or definition.settings
    return settings.closed == true
end

function R.QuestTitle(id)
    local definition = Q.Store and (Q.Store.Published[id] or Q.Store.Drafts and Q.Store.Drafts[id])
    return definition and definition.meta.title or Q.L("a quest that no longer exists")
end

function R.Available(ply, definition, testing)
    local d, reason = Q.Progress.Load(ply)
    if not d then
        return false, reason
    end
    if not testing and R.Closed(definition) then
        return false, Q.L("Quest closed for players")
    end
    if not ply:Alive() then
        return false, Q.L("The player must be alive")
    end
    if definition.settings.map ~= game.GetMap() then
        return false, Q.L("This quest is for the map %s", definition.settings.map)
    end
    if Q.Count(d.runs) >= Q.Config.max_active then
        return false, Q.L("Active quest limit reached")
    end
    for _, r in pairs(d.runs) do
        if r.quest == definition.id then
            return false, Q.L("Already taken")
        end
    end
    for _, h in ipairs(d.history) do
        if not testing and h.quest == definition.id and not h.test then
            if h.status == "completed" and not definition.settings.repeatable then
                return false, Q.L("Already completed")
            end
            if h.cooldown > os.time() then
                return false, Q.L("Can be taken again in %s", Q.TimeText(h.cooldown - os.time()))
            end
        end
    end
    for _, quest in ipairs(definition.settings.prerequisites or {}) do
        local found = false
        for _, h in ipairs(d.history) do
            if h.quest == quest and h.status == "completed" and not h.test then
                found = true
            end
        end
        if not testing and not found then
            return false, Q.L("Complete first: %s", R.QuestTitle(quest))
        end
    end
    if not testing then
        for _, quest in ipairs(definition.settings.exclusive or {}) do
            for _, h in ipairs(d.history) do
                if h.quest == quest and h.status == "completed" and not h.test then
                    return false, Q.L("Unavailable: you have already completed \"%s\"", R.QuestTitle(quest))
                end
            end
        end
    end
    if definition.settings.team and ply:Team() ~= definition.settings.team then
        return false, Q.L("Not available to your team")
    end
    if not testing and not Q.JobAllowed(ply, definition.settings) then
        return false, Q.L("Not available to your job")
    end
    if not testing then
        local open, why = Q.HoursOpen(definition.settings)
        if not open then
            return false, why
        end
    end
    if Q.Bridge and Q.Bridge.MissingDialogue and Q.Bridge.MissingDialogue(definition) then
        return false, Q.L("The dialogue of this quest was deleted. Please tell an administrator")
    end
    return true, ""
end

function R.Near(ply, ent)
    if not IsValid(ply) or not ply:Alive() or not IsValid(ent) then
        return false
    end
    -- Dialogue already checks the distance and line of sight of a conversation.
    if Q.Bridge and Q.Bridge.Talking(ply, ent) then
        return true
    end
    local distance = ent.TSQAppearance and ent.TSQAppearance.distance or Q.Bridge and Q.Bridge.Distance(ent) or 192
    if ply:GetPos():DistToSqr(ent:GetPos()) > distance ^ 2 then
        return false
    end
    local tr = util.TraceLine({ start = ply:EyePos(), endpos = ent:WorldSpaceCenter(), filter = ply, mask = MASK_VISIBLE })
    return not tr.Hit or tr.Entity == ent
end

-- Identity used by quest references: a quest NPC's ID, or "dialogue:<id>"
-- for a TalkSmith Dialogue Actor (see Q.ActorRef).
function R.Identity(ent)
    if not IsValid(ent) then
        return ""
    end
    local identity = ent:GetNWString("TSQIdentity")
    if identity == "" and Q.Bridge then
        identity = Q.Bridge.Identity(ent) or ""
    end
    return identity
end

function R.Source(ply, id, ent)
    if id == nil or id == "" then
        return true
    end
    return R.Identity(ent) == id and R.Near(ply, ent)
end

function R.FindActor(id)
    if not id or id == "" then
        return
    end
    for _, ent in ipairs(ents.GetAll()) do
        if ent:GetNWString("TSQIdentity") == id then
            return ent
        end
    end
    if Q.Bridge then
        return Q.Bridge.FindActor(id)
    end
end

local function itemLayout(r, o)
    local spots = Q.ItemSpots(o)
    r.item_spots = r.item_spots or {}
    local order = r.item_spots[o.id]
    if not istable(order) or #order ~= #spots then
        order = {}
        for index = 1, #spots do
            order[index] = index
        end
        if o.random then
            for index = #order, 2, -1 do
                local other = math.random(index)
                order[index], order[other] = order[other], order[index]
            end
        end
        r.item_spots[o.id] = order
    end
    return spots, order
end

function R.SpawnItems(ply, r)
    local n = r.definition.nodes[r.node]
    if not n or n.type ~= "Stage" then
        return
    end
    for _, o in ipairs(n.objectives) do
        if o.type == "collect" and o.placement.map == game.GetMap() then
            local have = r.progress[o.id] or 0
            local existing, busy = 0, {}
            for ent, owner in pairs(R.Owned) do
                if IsValid(ent) and owner.run == r.id and owner.node == r.node and owner.objective == o.id then
                    existing = existing + 1
                    busy[owner.slot or 0] = true
                end
            end
            local need = math.min(32, o.target - have - existing)
            local spots, order = itemLayout(r, o)
            r.item_taken = r.item_taken or {}
            local free = 0
            for slot = 1, o.target do
                if not busy[slot] and not r.item_taken[o.id .. ":" .. slot] then
                    free = free + 1
                end
            end
            if free < need then
                for slot = 1, o.target do
                    r.item_taken[o.id .. ":" .. slot] = nil
                end
            end
            for slot = 1, o.target do
                if need <= 0 then
                    break
                end
                if not busy[slot] and not r.item_taken[o.id .. ":" .. slot] then
                    need = need - 1
                    local ent = ents.Create("talksmith_quest_item")
                    if IsValid(ent) then
                        local spot = spots[order[(slot - 1) % #order + 1]]
                        local offset = math.floor((slot - 1) / #order)
                        ent:SetPos(Q.Position(spot) + Vector((offset % 4) * 24, math.floor(offset / 4) * 24, 0))
                        local a = o.angles or {}
                        ent:SetAngles(Angle(a.p or 0, a.y or 0, a.r or 0))
                        ent.TSQNode = r.node
                        ent.TSQPickupDuration = o.pickup_time or 0
                        ent.TSQRun = r.id
                        ent.TSQOwner = ply
                        ent.TSQObjective = o.id
                        ent.TSQItem = o.item
                        ent.TSQSlot = slot
                        ent.TSQModel = Q.ItemModel(o)
                        ent:SetNWString("TSQRun", r.id)
                        ent:SetNWString("TSQTitle", Q.CutText(o.title or o.item, 190))
                        if o.hidden then
                            ent:SetNWBool("TSQHidden", true)
                        end
                        ent:Spawn()
                        R.Owned[ent] = { run = r.id, node = r.node, objective = o.id, slot = slot }
                    end
                end
            end
        end
    end
end

function R.Enter(ply, d, r, target)
    if Q.Bridge then
        Q.Bridge.Close(ply, r)
    end
    local old = r.node
    if old and r.definition.nodes[old] then
        if not lifecycle(ply, d, r, "exit") then
            return R.Finish(ply, d, r, "failed", "exit_effect_failed")
        end
        R.Cleanup(r, old)
    end
    r.node = target
    r.entered = os.time()
    r.progress = {}
    r.inside = {}
    r.seen = {}
    r.item_spots = nil
    r.item_taken = nil
    r.bridge = nil
    r.stage_deadline = nil
    r.stage_timer_override = nil
    r.visits[target] = (r.visits[target] or 0) + 1
    local n = r.definition.nodes[target]
    if not n or r.visits[target] > (n.max_visits or 1000) then
        return R.Finish(ply, d, r, "failed", "visit_limit")
    end
    if n.type == "Stage" then
        if n.timeout and n.timeout > 0 then
            r.stage_deadline = r.entered + n.timeout
        end
        for _, objective in ipairs(n.objectives or {}) do
            if objective.placement and Q.InList(objective.type, { "enter", "leave" }) then
                r.inside[objective.id] = ply:GetPos():DistToSqr(Q.Position(objective.placement)) <= objective.placement.radius ^ 2
            end
        end
    end
    R.Log(r, "enter " .. target)
    if not Q.Progress.Save(ply, d) or not lifecycle(ply, d, r, "enter") then
        return R.Finish(ply, d, r, "failed", "enter_effect_failed")
    end
    R.SpawnItems(ply, r)
    return true
end

function R.Advance(ply, d, r)
    for _ = 1, 256 do
        if not active(r) or d.runs[r.id] ~= r or r.status == "ready" then
            return
        end
        local n = r.definition.nodes[r.node]
        local port = "done"
        if n.type == "Stage" or n.type == "Wait" or n.type == "Choice" or n.type == "Dialogue" then
            return
        end
        if n.type == "Success" then
            if r.definition.settings.auto_complete then
                R.Finish(ply, d, r, "completed")
            else
                r.status = "ready"
                R.Log(r, "waiting for turn-in")
                Q.Progress.Save(ply, d)
                R.Sync(ply, Q.L("Ready to hand in: %s", r.definition.meta.title))
            end
            return
        elseif n.type == "Fail" then
            R.Finish(ply, d, r, "failed", "fail_node")
            return
        elseif n.type == "Condition" then
            local p = Q.Conditions[n.condition.id]
            if not p then
                R.Finish(ply, d, r, "failed", "condition_unavailable")
                return
            end
            local ok, result = pcall(p.run, ply, r, n.condition.params)
            if not ok then
                R.Finish(ply, d, r, "failed", "condition_error")
                return
            end
            port = result and "yes" or "no"
        elseif n.type == "Action" then
            if not R.Effects(ply, d, r, n.effects, r.node .. ":" .. r.visits[r.node] .. ":action", false) then
                R.Finish(ply, d, r, "failed", "action_failed")
                return
            end
        elseif n.type == "Reward" then
            local found = false
            for _, e in ipairs(r.rewards) do
                if e.node == r.node then
                    found = true
                end
            end
            if not found then
                r.rewards[#r.rewards + 1] = { node = r.node, effects = Q.Copy(n.effects) }
            end
        end
        if not n.edges[port] then
            R.Finish(ply, d, r, "failed", "missing_edge")
            return
        end
        R.Enter(ply, d, r, n.edges[port])
    end
    R.Finish(ply, d, r, "failed", "transition_budget")
end

function R.CompleteNode(ply, d, r, port)
    local n = r.definition.nodes[r.node]
    if not lifecycle(ply, d, r, "complete") then
        return R.Finish(ply, d, r, "failed", "complete_effect_failed")
    end
    local target = n.edges[port or "done"]
    if n.type == "Stage" and (not port or port == "done") and R.RouteTarget then
        target = R.RouteTarget(ply, r, n, target)
    end
    if not target then
        return R.Finish(ply, d, r, "failed", "missing_edge")
    end
    R.Enter(ply, d, r, target)
    R.Advance(ply, d, r)
end

function R.Interrupt(ply, d, r, port, status, reason)
    local n = r.definition.nodes[r.node]
    local target = r.status == "active" and n.edges[port]
    if target then
        if not lifecycle(ply, d, r, port == "cancel" and "cancel" or "fail") then
            return R.Finish(ply, d, r, "failed", "interrupt_effect_failed")
        end
        if port == "timeout" then
            r.deadline = nil
        end
        R.Log(r, reason or port)
        R.Enter(ply, d, r, target)
        R.Advance(ply, d, r)
        Q.Progress.Save(ply, d)
        R.Sync(ply, port == "timeout" and Q.ReasonText(reason or port) or nil)
        return true
    end
    return R.Finish(ply, d, r, status, reason)
end

-- fromDialogue: started by a TalkSmith dialogue action, whose author chose
-- this NPC explicitly, so the quest's offer NPC is not required.
function R.Start(ply, id, ent, testDefinition, fromDialogue)
    local definition = testDefinition or Q.Store.Published[id]
    if not definition then
        return false, "not_published"
    end
    if testDefinition and not Q.CanEdit(ply, "test") then
        return false, "permission_denied"
    end
    local ok, reason = R.Available(ply, definition, testDefinition ~= nil)
    if not ok then
        return false, reason
    end
    if not testDefinition and not fromDialogue and not R.Source(ply, definition.settings.offer, ent) then
        return false, Q.L("Go to the NPC who gives the quest")
    end
    local valid = Q.Definitions.Validate(definition)
    if not valid then
        return false, "definition_unavailable"
    end
    local d = Q.Progress.Load(ply)
    d.sequence = d.sequence + 1
    local runID = Q.Progress.Identity(ply) .. "_" .. d.sequence
    local now = os.time()
    local r = {
        id = runID,
        quest = id,
        definition = Q.Copy(definition),
        status = "active",
        started = now,
        entered = now,
        progress = {},
        visits = {},
        effects = {},
        inventory = {},
        rewards = {},
        log = {},
        event_sequence = 0,
        test = testDefinition ~= nil,
    }
    if (definition.settings.time_limit or 0) > 0 then
        r.deadline = now + definition.settings.time_limit
    end
    d.runs[runID] = r
    ply.TSQTeam = ply:Team()
    if not d.tracked or d.tracked == "" then
        d.tracked = runID
    end
    R.Enter(ply, d, r, definition.start)
    R.Advance(ply, d, r)
    Q.Progress.Save(ply, d)
    R.Sync(ply, Q.L("Taken: %s", definition.meta.title))
    return true
end

function R.Input(ply, op, id, arg, ent)
    local d = Q.Progress.Load(ply)
    if not d then
        return false, "progress_unavailable"
    end
    if op == "accept" then
        return R.Start(ply, id, ent)
    end
    local r = d.runs[id]
    if not r or not active(r) then
        return false, "run_unavailable"
    end
    if r.deadline and not r.paused and not R.Away(r) and os.time() >= r.deadline then
        return R.Interrupt(ply, d, r, "timeout", "expired", "timeout")
    end
    if op == "track" then
        d.tracked = d.tracked == id and "" or id
        Q.Progress.Save(ply, d)
        R.Sync(ply)
        return true
    end
    if op == "abandon" and r.definition.settings.allow_abandon then
        if R.Away(r) then
            return R.Finish(ply, d, r, "abandoned", "abandoned")
        end
        return R.Interrupt(ply, d, r, "cancel", "abandoned", "abandoned")
    end
    if r.paused or r.definition.settings.map ~= game.GetMap() or not ply:Alive() then
        return false, "run_paused"
    end
    local dialogueTurnin = r.definition.settings.turnin_dialogue
    if op == "turnin" and r.status == "ready" and (not dialogueTurnin or dialogueTurnin == "") and R.Source(ply, r.definition.settings.turnin, ent) then
        return R.Finish(ply, d, r, "completed")
    end
    if op == "choice" and r.status == "active" then
        local n = r.definition.nodes[r.node]
        if n.type == "Choice" and n.choices[arg] then
            R.CompleteNode(ply, d, r, arg)
            Q.Progress.Save(ply, d)
            R.Sync(ply)
            return true
        end
    end
    if op == "dialogue" and Q.Bridge then
        return Q.Bridge.Open(ply, r)
    end
    return false, Q.L("This action is not available now")
end

function R.Emit(ply, event, payload)
    if not IsValid(ply) or not ply:IsPlayer() or not isstring(event) or not istable(payload) then
        return false
    end
    if R.Locks[ply] then
        return false
    end
    local d = Q.Progress.Load(ply)
    if not d then
        return false
    end
    R.Locks[ply] = true
    local changed = false
    for _, r in pairs(d.runs) do
        local n = r.definition.nodes[r.node]
        if
            r.status == "active"
            and not r.paused
            and (not r.deadline or os.time() < r.deadline)
            and (not payload.run or payload.run == r.id)
            and r.definition.settings.map == game.GetMap()
            and n.type == "Stage"
        then
            local touched = false
            for _, o in ipairs(n.objectives) do
                local value = r.progress[o.id] or 0
                local match = false
                if value < o.target then
                    if event == "kill" and o.type == "kill" then
                        match = (o.class == "*" or payload.class == o.class)
                            and (not o.owned or payload.run == r.id)
                            and (not o.tag or o.tag == "" or payload.tag == o.tag)
                    elseif event == "use" and o.type == "use" then
                        match = payload.class == o.class and (not o.actor or payload.actor == o.actor)
                    elseif event == "talk" and o.type == "talk" then
                        -- A talk goal bound to a dialogue counts only that dialogue;
                        -- "confirm" goals wait for the dialogue's quest action.
                        match = payload.actor == o.actor
                            and (not o.dialogue or o.dialogue == "" or payload.dialogue == o.dialogue or payload.dialogues ~= nil and payload.dialogues[o.dialogue] == true)
                            and (not o.confirm or payload.confirmed == true)
                    elseif event == "confirm" then
                        -- Dialogue action "Quests: count a goal" completes the goal.
                        match = payload.run == r.id and payload.objective == o.id and o.type ~= "deliver"
                        if match then
                            value = o.target - 1
                        end
                    elseif event == "deliver" and o.type == "deliver" then
                        match = payload.actor == o.actor and Q.CanDeliver(ply, r, o)
                        if match then
                            value = o.target - 1
                        end
                    elseif event == "collect" and o.type == "collect" then
                        match = payload.run == r.id and payload.objective == o.id and payload.item == o.item
                    elseif event == "dialogue" and o.type == "dialogue" then
                        match = payload.run == r.id and payload.objective == o.id
                    elseif event == "custom" and o.type == "event" then
                        match = payload.run == r.id and payload.objective == o.id and payload.event == o.event
                    else
                        local provider = Q.Objectives.Registry[o.type]
                        if provider and provider.event == event and provider.match then
                            local ok, result = pcall(provider.match, o.params or {}, payload, ply, r.quest, r.id)
                            match = ok and result == true
                        end
                    end
                    local key = payload.key and o.id .. ":" .. payload.key
                    if match and key and r.seen[key] then
                        match = false
                    end
                    if match and event == "deliver" then
                        match = Q.TakeDelivery(ply, r, o)
                    end
                    if match then
                        if o.type == "collect" then
                            r.inventory[o.item] = (r.inventory[o.item] or 0) + 1
                            if payload.slot then
                                r.item_taken = r.item_taken or {}
                                r.item_taken[o.id .. ":" .. payload.slot] = true
                            end
                        end
                        if key then
                            r.seen[key] = true
                        end
                        r.progress[o.id] = math.min(o.target, value + 1)
                        touched = true
                        R.Log(r, o.id .. " " .. r.progress[o.id] .. "/" .. o.target)
                    end
                end
            end
            if touched then
                r.event_sequence = r.event_sequence + 1
                if lifecycle(ply, d, r, "progress") then
                    R.CheckStage(ply, d, r)
                else
                    R.Finish(ply, d, r, "failed", "progress_effect_failed")
                end
                changed = true
                if d.runs[r.id] then
                    R.SpawnItems(ply, r)
                end
            end
        end
    end
    R.Locks[ply] = nil
    if changed then
        Q.Progress.Save(ply, d)
        R.Sync(ply, Q.L("Quest progress updated"))
    end
    return changed
end

function R.CheckStage(ply, d, r)
    local n = r.definition.nodes[r.node]
    local count = 0
    for _, o in ipairs(n.objectives) do
        if (r.progress[o.id] or 0) >= o.target then
            count = count + 1
        end
    end
    local required = n.mode == "any" and 1 or n.mode == "n" and n.required or #n.objectives
    if count >= required then
        R.CompleteNode(ply, d, r)
    end
end

-- Someone the current step asks to protect: losing them is never a kill.
local function isWard(r, owner)
    local spawn = r.spawns and r.spawns[owner.spawn]
    local n = r.definition.nodes[r.node]
    if not spawn or spawn.hostile then
        return false
    end
    for _, o in ipairs(n and n.objectives or {}) do
        if Q.InList(o.type, { "protect", "escort" }) and ((o.params or {}).tag or "target") == owner.tag then
            return true
        end
    end
    return false
end

-- Who gets the credit for a destroyed NPC or object. Quest spawns are never
-- replaced, so one lost to a ragdoll, a trap, another NPC or another player
-- counts for the quest's owner: otherwise the goal could never be finished.
function R.CreditTo(ent, attacker, owner)
    local killer = IsValid(attacker) and attacker:IsPlayer() and attacker or nil
    local ply = ent.TSQOwner
    owner = owner or R.Owned[ent]
    if not owner or not owner.spawn or not IsValid(ply) or killer == ply then
        return killer
    end
    local d = Q.Progress.Load(ply)
    local r = d and d.runs[owner.run]
    if not r or isWard(r, owner) then
        return killer
    end
    return ply
end

-- Emit, or repeat on the next tick when a quest action caused the event while
-- the same player's progress is being updated.
function R.EmitSafe(ply, event, payload)
    if ply and R.Locks[ply] then
        timer.Simple(0, function()
            R.Emit(ply, event, payload)
        end)
    elseif ply then
        R.Emit(ply, event, payload)
    end
end

hook.Add("OnNPCKilled", "TalksmithQuests.Kill", function(npc, attacker)
    npc.TSQKillCredited = true
    R.MarkDying(npc)
    local owner = R.Owned[npc]
    if owner and owner.spawn and IsValid(npc.TSQOwner) then
        local d = Q.Progress.Load(npc.TSQOwner)
        local r = d and d.runs[owner.run]
        if r and r.spawns[owner.spawn] then
            r.spawns[owner.spawn].removed = true
            Q.Progress.Save(npc.TSQOwner, d)
        end
    end
    R.EmitSafe(R.CreditTo(npc, attacker), "kill", {
        class = npc:GetClass(),
        tag = npc.TSQTag,
        run = npc.TSQRun,
        key = R.BootID .. ":kill:" .. npc:GetCreationID(),
    })
end)

hook.Add("PlayerUse", "TalksmithQuests.Use", function(ply, ent)
    if R.UseLatch[ply] or not R.Near(ply, ent) then
        return
    end
    R.UseLatch[ply] = true
    R.Emit(ply, "use", {
        class = ent:GetClass(),
        actor = ent:GetNWString("TSQIdentity"),
        key = R.BootID .. ":use:" .. ent:GetCreationID() .. ":" .. tostring(CurTime()),
    })
end)

hook.Add("KeyRelease", "TalksmithQuests.UseRelease", function(ply, key)
    if key == IN_USE then
        R.UseLatch[ply] = nil
    end
end)

local function interrupt(ply, setting)
    local d = Q.Progress.Load(ply)
    if not d then
        return
    end
    for _, r in pairs(d.runs) do
        if r.definition.settings[setting] == "fail" and not r.paused and not R.Away(r) then
            R.Interrupt(ply, d, r, "fail", "failed", setting)
        end
    end
end

hook.Add("PlayerDeath", "TalksmithQuests.Death", function(ply)
    interrupt(ply, "death")
end)

-- Gamemodes report a team change with this hook, but a plain ply:SetTeam does
-- not: the tick below compares the team as well. Each change counts once.
hook.Add("OnPlayerChangedTeam", "TalksmithQuests.Team", function(ply, _, newTeam)
    ply.TSQTeam = isnumber(newTeam) and newTeam or ply:Team()
    interrupt(ply, "team_change")
end)

local function checkTeam(ply)
    local current = ply:Team()
    if ply.TSQTeam ~= nil and ply.TSQTeam ~= current then
        ply.TSQTeam = current
        interrupt(ply, "team_change")
    end
end

function R.Pause(ply)
    local d = Q.Progress.Load(ply)
    if not d then
        return
    end
    for _, r in pairs(d.runs) do
        if R.PauseFeatures then
            R.PauseFeatures(ply, r)
        end
        if r.definition.settings.disconnect == "cancel" then
            R.Finish(ply, d, r, "abandoned", "disconnect")
        else
            if r.definition.settings.disconnect == "pause" then
                -- Already paused (on another map): the first moment counts.
                r.paused = r.paused or os.time()
            end
            r.bridge = nil
            R.Cleanup(r, nil, true)
        end
    end
    Q.Progress.Commit(ply, d)
end

hook.Add("PlayerDisconnected", "TalksmithQuests.Disconnect", R.Pause)

hook.Add("ShutDown", "TalksmithQuests.Shutdown", function()
    for _, ply in ipairs(player.GetHumans()) do
        R.Pause(ply)
    end
end)

-- Continue the saved quests: after joining, or for a chosen Helix character.
function R.Restore(ply)
    ply.TSQTeam = ply:Team()
    local d = Q.Progress.Load(ply)
    if not d then
        return
    end
    local home = {}
    for _, r in pairs(d.runs) do
        r.finishing = nil
        if R.Away(r) then
            -- Nothing is restored or counted here, only on the quest's map.
            r.paused = r.paused or os.time()
        else
            home[#home + 1] = r
        end
    end
    for _, r in ipairs(home) do
        R.Unpause(r)
        r.bridge = nil
        -- Resume only well-formed snapshots; provider availability may change
        -- independently and must not rewrite the player's definition.
        R.SpawnItems(ply, r)
        local restoreFailed = false
        for key, spawn in pairs(r.spawns or {}) do
            if not spawn.removed then
                local ok, restored = pcall(R.SpawnOwned, ply, r, spawn, key)
                if not ok or not restored then
                    if not ok then
                        R.Log(r, "spawn restore error: " .. tostring(restored))
                    end
                    restoreFailed = true
                    break
                end
            end
        end
        local pending = false
        for _, state in pairs(r.effects) do
            if state == "pending" or state == "failed" then
                pending = true
            end
        end
        if pending then
            R.Finish(ply, d, r, "failed", "effect_requires_review")
        elseif restoreFailed then
            R.Finish(ply, d, r, "failed", "spawn_restore_failed")
        end
        if d.runs[r.id] and R.ResumeFeatures then
            R.ResumeFeatures(ply, r)
        end
        if r.status == "active" and r.definition.settings.map == game.GetMap() then
            R.Advance(ply, d, r)
        end
    end
    Q.Progress.Save(ply, d)
    R.Sync(ply)
end

hook.Add("PlayerInitialSpawn", "TalksmithQuests.Restore", function(ply)
    timer.Simple(2, function()
        if IsValid(ply) then
            R.Restore(ply)
        end
    end)
end)

timer.Create("TalksmithQuests.Tick", 1, 0, function()
    for _, ply in ipairs(player.GetHumans()) do
        if Q.Helix then
            Q.Helix.Check(ply)
        end
        local d = Q.Progress.Load(ply)
        checkTeam(ply)
        if d then
            local changed = false
            for _, r in pairs(d.runs) do
                if active(r) and not r.paused and r.definition.settings.map == game.GetMap() then
                    local n = r.definition.nodes[r.node]
                    if r.deadline and os.time() >= r.deadline then
                        R.Interrupt(ply, d, r, "timeout", "expired", "timeout")
                        changed = true
                    elseif r.status == "active" then
                        if n.type == "Wait" and os.time() - r.entered >= n.seconds then
                            R.CompleteNode(ply, d, r)
                            changed = true
                        elseif n.type == "Dialogue" and os.time() - r.entered >= n.seconds then
                            R.CompleteNode(ply, d, r, "timeout")
                            changed = true
                        elseif n.type == "Stage" then
                            local stageDeadline = r.stage_deadline or (not r.stage_timer_override and n.timeout and n.timeout > 0 and r.entered + n.timeout)
                            if stageDeadline and os.time() >= stageDeadline then
                                R.Interrupt(ply, d, r, "timeout", "expired", "stage_timeout")
                                changed = true
                            else
                                for _, o in ipairs(n.objectives) do
                                    local old = r.progress[o.id] or 0
                                    if old < o.target then
                                        local v = old
                                        local failure
                                        if R.FeatureObjective and Q.Objectives.Registry[o.type] then
                                            v, failure = R.FeatureObjective(ply, r, o, old)
                                        end
                                        if failure then
                                            R.Interrupt(ply, d, r, "fail", "failed", failure)
                                            changed = true
                                            break
                                        end
                                        if o.type == "timer" then
                                            v = math.min(o.target, os.time() - r.entered)
                                        elseif o.placement and Q.InList(o.type, { "reach", "enter", "leave", "stay" }) then
                                            local inside = ply:Alive() and ply:GetPos():DistToSqr(Q.Position(o.placement)) <= o.placement.radius ^ 2
                                            local previous = r.inside[o.id]
                                            local allowed, vehicleFailure = true, nil
                                            if R.FeatureVehicleAllowed then
                                                allowed, vehicleFailure = R.FeatureVehicleAllowed(ply, r, o)
                                            end
                                            if vehicleFailure then
                                                R.Interrupt(ply, d, r, "fail", "failed", vehicleFailure)
                                                changed = true
                                                break
                                            end
                                            if o.type == "reach" then
                                                if inside and allowed then
                                                    v = o.target
                                                end
                                            elseif o.type == "enter" then
                                                if inside and previous == false and allowed then
                                                    v = o.target
                                                end
                                            elseif o.type == "leave" then
                                                if r.inside[o.id] and not inside and allowed then
                                                    v = o.target
                                                end
                                            elseif o.type == "stay" then
                                                if o.outside == "fail" and previous and not inside then
                                                    R.Interrupt(ply, d, r, "fail", "failed", "left_required_area")
                                                    changed = true
                                                    break
                                                end
                                                v = inside and allowed and math.min(o.target, old + 1) or o.outside == "pause" and old or 0
                                            end
                                            r.inside[o.id] = inside
                                        end
                                        if v ~= old then
                                            r.progress[o.id] = v
                                            changed = true
                                            r.event_sequence = r.event_sequence + 1
                                            if not lifecycle(ply, d, r, "progress") then
                                                R.Finish(ply, d, r, "failed", "progress_effect_failed")
                                                break
                                            end
                                        end
                                    end
                                end
                                if d.runs[r.id] == r and r.definition.nodes[r.node] == n then
                                    R.CheckStage(ply, d, r)
                                end
                            end
                        else
                            R.Advance(ply, d, r)
                        end
                    end
                end
            end
            if changed then
                Q.Progress.Save(ply, d)
                R.Sync(ply)
            end
        end
    end
end)

function R.SpawnOwned(ply, r, spawn, key)
    if spawn.kind and R.CreateFeatureSpawn then
        return R.CreateFeatureSpawn(ply, r, spawn, key)
    end
    if r.definition.settings.map ~= game.GetMap() then
        return false
    end
    if Q.DisabledActions and Q.DisabledActions.spawn then
        return false
    end
    for ent, owner in pairs(R.Owned) do
        if IsValid(ent) and owner.run == r.id and owner.spawn == key then
            return true
        end
    end
    local p = spawn.params
    if not Q.Actions.spawn.validate(p) then
        return false
    end
    local ent = ents.Create(p.class)
    if not IsValid(ent) then
        return false
    end
    ent:SetPos(Vector(p.x, p.y, p.z))
    if p.class == "prop_physics" then
        ent:SetModel(p.model)
    end
    ent.TSQRun = r.id
    ent.TSQOwner = ply
    ent:SetNWString("TSQRun", r.id)
    ent:Spawn()
    R.Owned[ent] = { run = r.id, node = spawn.node, spawn = key, cleanup = p.cleanup or "finish" }
    return true
end

hook.Add("EntityRemoved", "TalksmithQuests.OwnedRemoved", function(ent)
    local owner = R.Owned[ent]
    if not owner then
        return
    end
    R.Owned[ent] = nil
    if ent.TSQCleaning or not owner.spawn or not IsValid(ent.TSQOwner) then
        return
    end
    local d = Q.Progress.Load(ent.TSQOwner)
    local r = d and d.runs[owner.run]
    if r and r.spawns and r.spawns[owner.spawn] then
        r.spawns[owner.spawn].removed = true
        Q.Progress.Save(ent.TSQOwner, d)
        -- Removed without a death event: map cleanup, a remover, a pit. Nothing
        -- brings it back, so goals to kill or destroy it count it as well.
        local ply = R.CreditTo(ent, nil, owner)
        local npc, class, tag, id = ent:IsNPC() and not ent.TSQKillCredited, ent:GetClass(), ent.TSQTag, ent:GetCreationID()
        local object = not ent.TSQDestroyCredited
        if ply and (npc or object) then
            timer.Simple(0, function()
                if npc then
                    R.EmitSafe(ply, "kill", { class = class, tag = tag, run = owner.run, key = R.BootID .. ":kill:" .. id })
                end
                if object then
                    R.EmitSafe(ply, "feature_destroy", { run = owner.run, tag = owner.tag, key = R.BootID .. ":destroy:" .. id })
                end
            end)
        end
    end
end)
