local Q = TalksmithQuests
local N = Q.Network
local rates = setmetatable({}, { __mode = "k" })

local function hasConsoleCommands(document)
    if not istable(document) or not istable(document.nodes) then
        return false
    end
    for _, node in pairs(document.nodes) do
        if istable(node) and istable(node.effects) then
            for _, effect in pairs(node.effects) do
                if istable(effect) and effect.id == "console_command" then
                    return true
                end
            end
        end
        if istable(node) then
            for _, effects in pairs(node.events or {}) do
                for _, effect in pairs(istable(effects) and effects or {}) do
                    if istable(effect) and effect.id == "console_command" then
                        return true
                    end
                end
            end
        end
    end
    return false
end

for _, name in ipairs({
    "tsq_state",
    "tsq_request",
    "tsq_input",
    "tsq_editor",
    "tsq_editor_data",
    "tsq_offer",
    "tsq_effect",
    "tsq_style",
}) do
    util.AddNetworkString(name)
end
util.AddNetworkString("tsq_chunk")
local transferSequence = 0

function N.Allow(ply, key, delay)
    rates[ply] = rates[ply] or {}
    if (rates[ply][key] or 0) > CurTime() then
        return false
    end
    rates[ply][key] = CurTime() + delay
    return true
end

-- Token bucket: a few quick actions in a row pass, a flood does not.
local bursts = setmetatable({}, { __mode = "k" })
function N.AllowBurst(ply, key, count, perSecond)
    bursts[ply] = bursts[ply] or {}
    local now = CurTime()
    local bucket = bursts[ply][key] or { tokens = count, at = now }
    bucket.tokens = math.min(count, bucket.tokens + (now - bucket.at) * perSecond)
    bucket.at = now
    bursts[ply][key] = bucket
    if bucket.tokens < 1 then
        return false
    end
    bucket.tokens = bucket.tokens - 1
    return true
end

function N.Send(name, ply, value)
    local raw = util.TableToJSON(value)
    local zip = raw and util.Compress(raw)
    if not zip or #raw > Q.Config.max_progress_bytes or #zip > 1000000 then
        Q.Tell(ply, Q.L("TalkSmith Quests: the reply is larger than a network packet"))
        return false
    end
    if #zip > 60000 then
        transferSequence = (transferSequence + 1) % 4294967295
        local count = math.ceil(#zip / 50000)
        for i = 1, count do
            local part = string.sub(zip, (i - 1) * 50000 + 1, i * 50000)
            net.Start("tsq_chunk")
            net.WriteString(name)
            net.WriteUInt(transferSequence, 32)
            net.WriteUInt(i, 8)
            net.WriteUInt(count, 8)
            net.WriteUInt(#part, 16)
            net.WriteData(part, #part)
            net.Send(ply)
        end
        return true
    end
    net.Start(name)
    net.WriteUInt(#zip, 16)
    net.WriteData(zip, #zip)
    net.Send(ply)
    return true
end

local function read(len)
    if len < 16 or len > 480016 then
        return
    end
    local size = net.ReadUInt(16)
    if size < 1 or size > 60000 or size * 8 + 16 > len then
        return
    end
    local raw = util.Decompress(net.ReadData(size), Q.Config.max_doc_bytes + 4096)
    return raw and Q.Decode(raw)
end

-- Player-facing reward list for the journal and the offer screen.
local rewardLabels = {
    health = function(p) return Q.L("Health +%s", tostring(p.amount)) end,
    armor = function(p) return Q.L("Armor +%s", tostring(p.amount)) end,
    ammo = function(p) return Q.L("Ammo %s ×%s", Q.AmmoName(p.ammo), tostring(p.amount)) end,
    weapon = function(p) return Q.WeaponName(p.class) end,
    money = function(p) return Q.FormatMoney(p.amount or 0) end,
    reward_entity = function(p)
        local count = p.count or 1
        return Q.RewardEntityName(p) .. (count > 1 and " ×" .. tostring(count) or "")
    end,
    give_item = function(p) return Q.GameItemName(p.item) .. " ×" .. tostring(p.amount or 1) end,
}
-- Steps in the order a player meets them (every branch, breadth first).
local function orderedNodes(definition)
    local result, seen, queue = {}, {}, { definition.start }
    while #queue > 0 do
        local id = table.remove(queue, 1)
        local n = definition.nodes[id]
        if n and not seen[id] then
            seen[id] = true
            result[#result + 1] = n
            for _, port in ipairs(Q.Outputs(n)) do
                queue[#queue + 1] = n.edges[port]
            end
            local targets = Q.RouteTargets(n)
            table.sort(targets)
            table.Add(queue, targets)
        end
    end
    return result
end
-- What the player will be asked to do first: shown before accepting.
local function firstGoals(definition)
    local goals = {}
    for _, n in ipairs(orderedNodes(definition)) do
        if n.type == "Stage" then
            for _, o in ipairs(n.objectives or {}) do
                goals[#goals + 1] = { title = o.title or "", target = o.target, type = o.type }
            end
            break
        end
    end
    return goals
end
local function rewardText(definition)
    local result = {}
    for _, n in ipairs(orderedNodes(definition)) do
        if n.type == "Reward" then
            for _, e in ipairs(n.effects or {}) do
                local label = rewardLabels[e.id]
                if label then
                    local ok, text = pcall(label, e.params or {})
                    result[#result + 1] = ok and text or e.id
                end
            end
        end
    end
    -- Rewards without a player-facing label (console commands) add no line.
    return #result > 0 and result or nil
end

function N.SendState(ply, notice)
    local d, reason = Q.Progress.Load(ply)
    local state = {
        tracked = d and d.tracked or "",
        available = {},
        active = {},
        history = {},
        -- No Helix character chosen yet: nothing is broken, there is just no progress.
        error = reason ~= "character_required" and reason or nil,
        character = Q.Progress.PerCharacter() and ply.TSQCharacter and ply.TSQCharacter.id or nil,
        notice = notice and Q.ReasonText(notice) or nil,
        server_time = os.time(),
    }
    if d then
        for _, id in ipairs(Q.SortedKeys(Q.Store.Published)) do
            local def = Q.Store.Published[id]
            -- Closed quests are hidden from journals, boards and offer markers.
            if not Q.Runtime.Closed(def) then
                local allowed, why = Q.Runtime.Available(ply, def)
                state.available[#state.available + 1] = {
                    id = id,
                    title = def.meta.title,
                    description = def.meta.description,
                    allowed = allowed,
                    reason = Q.ReasonText(why),
                    rewards = rewardText(def),
                    goals = firstGoals(def),
                    offer = def.settings.offer,
                    offer_name = Q.Bridge and Q.Bridge.ActorName(def.settings.offer, def.settings.map) or nil,
                    turnin = def.settings.turnin,
                    category = def.settings.category or "",
                    repeatable = def.settings.repeatable,
                    time_limit = def.settings.time_limit,
                }
            end
        end
        for _, id in ipairs(Q.SortedKeys(d.runs)) do
            local r = d.runs[id]
            local n = r.definition.nodes[r.node]
            -- While a run is paused its clock stands still.
            local skipped = r.paused and math.max(0, os.time() - r.paused) or 0
            local entry = {
                id = r.id,
                quest = r.quest,
                title = r.definition.meta.title,
                description = r.definition.meta.description,
                status = r.status,
                node = r.node,
                stage = n.title,
                objectives = {},
                deadline = r.deadline and r.deadline + skipped or nil,
                paused = r.paused ~= nil or nil,
                warning = Q.Bridge and Q.Bridge.MissingDialogue and Q.Bridge.MissingDialogue(r.definition, r.status == "ready" and "ready" or r.node)
                    and Q.L("The dialogue for this step was deleted, so it cannot be finished. Please tell an administrator") or nil,
                choices = n.type == "Choice" and n.choices or nil,
                dialogue = n.type == "Dialogue",
                allow_abandon = r.definition.settings.allow_abandon,
                turnin = r.definition.settings.turnin,
                turnin_name = Q.Bridge and Q.Bridge.ActorName(r.definition.settings.turnin, r.definition.settings.map) or r.definition.settings.turnin,
                rewards = rewardText(r.definition),
                map = r.definition.settings.map,
                test = r.test,
                category = r.definition.settings.category or "",
            }
            if n.type == "Wait" or n.type == "Dialogue" then
                entry.node_deadline = r.entered + n.seconds + skipped
            end
            if n.type == "Stage" then
                entry.node_deadline = r.stage_deadline or (not r.stage_timer_override and n.timeout and n.timeout > 0 and r.entered + n.timeout or nil)
                entry.node_deadline = entry.node_deadline and entry.node_deadline + skipped
            end
            if n.type == "Dialogue" then
                local actor = Q.Runtime.FindActor(n.actor)
                entry.objectives = {
                    {
                        system = true,
                        title = Q.L("Talk to the NPC: %s", Q.Bridge.ActorName(n.actor, r.definition.settings.map)),
                        type = "talk",
                        current = 0,
                        target = 1,
                        placement = IsValid(actor) and Q.Placement(actor:GetPos() + Vector(0, 0, 60)) or nil,
                        entity = IsValid(actor) and actor:EntIndex() or nil,
                    },
                }
            end
            for _, o in ipairs(n.objectives or {}) do
                if o.type == "dialogue" and (r.progress[o.id] or 0) < o.target then
                    entry.dialogue = true
                end
                local target = Q.Copy(o.placement)
                local targetEntity
                if Q.Runtime.ObjectivePlacement then
                    local dynamicTarget, entityIndex = Q.Runtime.ObjectivePlacement(ply, r, o)
                    target = dynamicTarget or target
                    targetEntity = entityIndex
                end
                local actor = Q.Runtime.FindActor(o.actor)
                if IsValid(actor) then
                    target = Q.Placement(actor:GetPos() + Vector(0, 0, 60))
                    targetEntity = actor:EntIndex()
                end
                if o.type == "collect" and o.hidden then
                    target, targetEntity = nil, nil
                end
                local entities, scan
                if Q.Runtime.ObjectiveTargets and n.type == "Stage" then
                    entities, scan = Q.Runtime.ObjectiveTargets(r, o)
                end
                entry.objectives[#entry.objectives + 1] = {
                    id = o.id,
                    title = o.title or o.type,
                    type = o.type,
                    source = o.source,
                    actor = o.actor,
                    current = r.progress[o.id] or 0,
                    target = o.target,
                    placement = target,
                    entity = targetEntity,
                    entities = entities,
                    class = scan and o.class or nil,
                }
            end
            if r.status == "ready" then
                entry.dialogue = r.definition.settings.turnin_dialogue ~= nil and r.definition.settings.turnin_dialogue ~= ""
                local actor = Q.Runtime.FindActor(r.definition.settings.turnin)
                if IsValid(actor) then
                    entry.objectives = {
                        {
                            title = Q.L("Hand in quest"),
                            system = true,
                            turnin = true,
                            current = 0,
                            target = 1,
                            placement = Q.Placement(actor:GetPos() + Vector(0, 0, 60)),
                        },
                    }
                end
            end
            if r.test and Q.CanEdit(ply, "test") then
                entry.log = r.log
            end
            state.active[#state.active + 1] = entry
        end
        for i = #d.history, math.max(1, #d.history - 99), -1 do
            local h = d.history[i]
            state.history[#state.history + 1] = { id = h.id, title = h.title, status = h.status, time = h.time, reason = h.status ~= "completed" and h.reason ~= h.status and Q.ReasonText(h.reason) or nil, text = h.text, code = h.reason, test = h.test }
        end
    end
    return N.Send("tsq_state", ply, state)
end

function N.OpenOffer(ply, ent)
    if not Q.Runtime.Near(ply, ent) or not N.Allow(ply, "offer", 0.5) then
        return
    end
    N.SendState(ply)
    net.Start("tsq_offer")
    net.WriteEntity(ent)
    net.Send(ply)
end

net.Receive("tsq_request", function(len, ply)
    if len <= 8 and N.Allow(ply, "state", 0.5) then
        N.SendState(ply)
    end
end)
local lastInput = setmetatable({}, { __mode = "k" })
net.Receive("tsq_input", function(len, ply)
    if not N.AllowBurst(ply, "input", 5, 5) then
        if N.Allow(ply, "input_notice", 1) then
            N.SendState(ply, Q.L("Too many actions in a row, try again"))
        end
        return
    end
    local p = read(len)
    if not istable(p) or not isstring(p.op) or not isstring(p.id) or #p.id > 96 then
        return
    end
    -- A double click repeats the same action: only the first one counts.
    local signature = p.op .. ":" .. p.id .. ":" .. string.sub(tostring(p.arg), 1, 96)
    local last = lastInput[ply]
    if last and last.signature == signature and CurTime() - last.at < 0.2 then
        return
    end
    lastInput[ply] = { signature = signature, at = CurTime() }
    local ent = ents.GetByIndex(tonumber(p.entity) or -1)
    local ok, reason
    if p.op == "talk" or p.op == "deliver" then
        local identity = Q.Runtime.Identity(ent)
        if p.op == "talk" and Q.DialogueActorID(identity) then
            -- A TalkSmith Dialogue speaker answers with its real conversation.
            ok = Q.Bridge.Talk(ply, ent)
        elseif identity ~= "" and Q.Runtime.Near(ply, ent) then
            ok = Q.Runtime.Emit(ply, p.op, {
                run = p.id,
                actor = identity,
                key = Q.Runtime.BootID .. ":" .. p.op .. ":" .. ent:GetCreationID(),
            })
            if not ok and p.op == "deliver" then
                reason = Q.Runtime.DeliveryReason(ply, p.id, identity)
            end
        end
    else
        ok, reason = Q.Runtime.Input(ply, p.op, p.id, p.arg, ent)
    end
    if not ok then
        N.SendState(ply, reason or Q.L("There is no suitable goal"))
    end
end)

-- Placed quest NPCs and boards share one settings format.
local function placementKind(ent)
    if not IsValid(ent) then
        return nil
    end
    local class = ent:GetClass()
    return class == "talksmith_quest_giver" and "giver" or class == "talksmith_quest_board" and "board" or nil
end
local function placementDefaults(kind)
    return kind == "board" and Q.BoardDefaults or Q.NPCDefaults
end

local function editorData(ply, extra)
    extra = extra or {}
    extra.list = Q.Store.List()
    extra.load_issues = Q.Store.LoadIssues
    -- Published quests whose dialogue has been deleted since.
    extra.quest_warnings = {}
    for _, id in ipairs(Q.Bridge and Q.Bridge.MissingDialogue and Q.SortedKeys(Q.Store.Published) or {}) do
        local missing = Q.Bridge.MissingDialogue(Q.Store.Published[id])
        if missing then
            extra.quest_warnings[#extra.quest_warnings + 1] = { id = id, message = Q.L("The dialogue \"%s\" was deleted: players cannot complete this quest", missing) }
        end
    end
    extra.permissions = { edit = Q.CanEdit(ply, "edit"), publish = Q.CanEdit(ply, "publish"), test = Q.CanEdit(ply, "test") }
    -- Pickers in the quest editor: TalkSmith dialogues and Actors on this map,
    -- plus quest NPCs. Dialogue nodes are sent on request (op "dialogue_nodes").
    extra.references = { dialogues = {}, dialogue_titles = {}, actors = {}, givers = {}, dialogue = Q.Bridge and Q.Bridge.Available() or false }
    local TS = Talksmith
    if TS and TS.Dialogues then
        for id, doc in pairs(TS.Dialogues.Registry) do
            extra.references.dialogues[#extra.references.dialogues + 1] = id
            extra.references.dialogue_titles[id] = doc.meta and doc.meta.title or id
        end
        table.sort(extra.references.dialogues)
        -- Event IDs fired by dialogue actions, for the "Event" goal picker.
        extra.references.events = {}
        local seen = {}
        local function scan(value, dialogue, depth)
            if not istable(value) or depth > 12 then
                return
            end
            if (value.id == "core.emit_event" or value.id == "quest.emit_event") and istable(value.params) and isstring(value.params.event) then
                local key = dialogue .. ":" .. value.params.event
                if not seen[key] and #extra.references.events < 200 then
                    seen[key] = true
                    extra.references.events[#extra.references.events + 1] = { event = value.params.event, dialogue = dialogue }
                end
            end
            for _, child in pairs(value) do
                scan(child, dialogue, depth + 1)
            end
        end
        for id, doc in pairs(TS.Dialogues.Registry) do
            scan(doc.nodes, id, 0)
        end
    end
    if Q.Bridge and Q.Bridge.Available() then
        for _, actor in ipairs(Q.Bridge.Speakers()) do
            local ref = Q.Bridge.Identity(actor)
            if ref then
                extra.references.actors[#extra.references.actors + 1] = { id = ref, name = Q.Bridge.SpeakerName(actor), dialogue = Q.DialogueActorID(ref) }
            end
        end
        table.sort(extra.references.actors, function(a, b)
            return a.id < b.id
        end)
    end
    extra.references.boards = {}
    for _, giver in ipairs(ents.FindByClass("talksmith_quest_giver")) do
        local identity = giver:GetNWString("TSQIdentity")
        if identity ~= "" then
            extra.references.givers[#extra.references.givers + 1] = { id = identity, name = giver:GetNWString("TSQName") }
        end
    end
    for _, board in ipairs(ents.FindByClass("talksmith_quest_board")) do
        local identity = board:GetNWString("TSQIdentity")
        if identity ~= "" then
            extra.references.boards[#extra.references.boards + 1] = { id = identity, name = board:GetNWString("TSQName") }
        end
    end
    for _, key in ipairs({ "givers", "boards" }) do
        table.sort(extra.references[key], function(a, b)
            return a.id < b.id
        end)
    end
    extra.references.jobs = Q.JobList()
    extra.references.money = Q.MoneySupported()
    extra.references.money_take = Q.MoneyTakeSupported()
    extra.references.clock = Q.ClockSupported()
    if Q.Bridge and Q.Bridge.RefreshQuestOptions then
        Q.Bridge.RefreshQuestOptions()
    end
    if ply:IsSuperAdmin() then
        extra.access = { roles = Q.Access, disabled = Q.DisabledActions, max_active = Q.Config.max_active }
        extra.style = Q.Style
    end
    N.Send("tsq_editor_data", ply, extra)
end

-- Everyone who opened the Studio sees new, renamed and deleted quests at once.
local editors = setmetatable({}, { __mode = "k" })
local function refreshLists(author)
    local list
    for _, target in ipairs(player.GetHumans()) do
        if target ~= author and editors[target] and Q.CanEdit(target, "edit") then
            list = list or Q.Store.List()
            N.Send("tsq_editor_data", target, { catalog = list })
        end
    end
end

net.Receive("tsq_editor", function(len, ply)
    if not N.Allow(ply, "editor", 0.1) then
        return
    end
    if not Q.CanEdit(ply, "edit") and not ply:IsSuperAdmin() then
        N.Send("tsq_editor_data", ply, { code = "permission_denied" })
        return
    end
    local p = read(len)
    if not istable(p) then
        return
    end
    if p.op == "access" and ply:IsSuperAdmin() then
        local ok = Q.SaveAccess(ply, p.access or {})
        editorData(ply, { ok = ok, code = ok and "access_saved" or "access_invalid" })
        return
    end
    if p.op == "style" and ply:IsSuperAdmin() then
        local ok, reason = Q.SaveStyle(p.style)
        editorData(ply, { ok = ok, code = ok and "style_saved" or reason })
        return
    end
    if not Q.CanEdit(ply, "edit") then
        editorData(ply, { ok = false, code = "permission_denied" })
        return
    end
    editors[ply] = true
    if p.op == "open" then
        editorData(ply, { open = true })
    elseif p.op == "list" or p.op == "load" then
        editorData(ply, { document = Q.Store.Document(Q.SafeID(p.id) or ""), loaded = p.op == "load" })
    elseif p.op == "save" then
        if hasConsoleCommands(p.document) and not ply:IsSuperAdmin() then
            editorData(ply, {
                ok = false,
                code = Q.L("Only a superadmin can save server commands in quests"),
            })
            return
        end
        local ok, value, detail = Q.Store.Save(p.document, p.revision, ply:SteamID64())
        -- Another author deleted this quest while it was being edited.
        local missing = not ok and value == "revision_conflict" and not detail and p.document.id or nil
        editorData(ply, {
            ok = ok,
            code = ok and "saved" or missing and "quest_deleted" or value,
            missing = missing,
            document = ok and value or nil,
            conflict = not ok and value == "revision_conflict" and detail or nil,
            issues = not ok and value == "validation_failed" and detail or nil,
        })
        if ok then
            refreshLists(ply)
        end
    elseif p.op == "publish" and Q.CanEdit(ply, "publish") then
        if hasConsoleCommands(Q.Store.Drafts[Q.SafeID(p.id) or ""]) and not ply:IsSuperAdmin() then
            editorData(ply, {
                ok = false,
                code = Q.L("Only a superadmin can publish server commands in quests"),
            })
            return
        end
        local ok, value, issues = Q.Store.Publish(Q.SafeID(p.id), p.revision)
        -- Publishing may have moved the draft to a new revision number.
        local moved = ok and value.meta.revision ~= p.revision and Q.Store.Drafts[value.id] or nil
        -- Another author saved a newer version or deleted the quest.
        local stale = not ok and value == "revision_conflict"
        local newer = stale and Q.Store.Drafts[Q.SafeID(p.id) or ""] or nil
        local missing = stale and not newer and Q.SafeID(p.id) or nil
        editorData(ply, {
            ok = ok,
            code = ok and "published" or missing and "quest_deleted" or value,
            issues = issues,
            document = moved,
            conflict = newer,
            publishing = newer and true or nil,
            missing = missing,
        })
        if ok then
            refreshLists(ply)
            for _, target in ipairs(player.GetHumans()) do
                N.SendState(target)
            end
        end
    elseif p.op == "delete" then
        local id = Q.SafeID(p.id or "")
        local published = id and Q.Store.Published[id] ~= nil
        if published and not Q.CanEdit(ply, "publish") then
            editorData(ply, { ok = false, code = Q.L("Only someone who may publish can delete a published quest") })
            return
        end
        local ok, reason = Q.Store.Delete(id)
        editorData(ply, { ok = ok, code = ok and "deleted" or reason, deleted = ok and id or nil })
        if ok then
            refreshLists(ply)
        end
        if ok and published then
            for _, target in ipairs(player.GetHumans()) do
                N.SendState(target)
            end
        end
    elseif p.op == "validate" or p.op == "test" then
        if p.op == "test" and hasConsoleCommands(p.document) and not ply:IsSuperAdmin() then
            editorData(ply, {
                ok = false,
                code = Q.L("Only a superadmin can test console commands"),
            })
            return
        end
        local ok, issues = Q.Definitions.Validate(p.document, false, true)
        local code = ok and "valid" or "validation_failed"
        if ok and p.op == "test" then
            if not Q.CanEdit(ply, "test") then
                ok = false
                code = "permission_denied"
            else
                ok, code = Q.Runtime.Start(ply, p.document.id, nil, p.document)
                code = ok and "test_started" or code
            end
        end
        editorData(ply, { ok = ok, code = code, issues = issues })
    elseif p.op == "capture" then
        local tr = ply:GetEyeTrace()
        local pos = p.mode == "player" and ply:GetPos() or tr.HitPos
        local ent = tr.Entity
        local copied = p.mode == "entity" and IsValid(ent)
        if p.mode == "entity" and not copied then
            editorData(ply, { ok = false, code = Q.L("Point the crosshair at an object") })
            return
        end
        if copied then
            pos = ent:GetPos()
        end
        -- Aiming at a quest NPC or a TalkSmith Actor fills the goal's NPC.
        local identity = Q.Runtime.Identity(ent)
        local placement = Q.Placement(pos)
        if copied then
            placement.x = pos.x
            placement.y = pos.y
            placement.z = pos.z
        end
        local a = copied and ent:GetAngles()
        editorData(ply, {
            placement = placement,
            identity = identity,
            class = IsValid(ent) and ent:GetClass() or "",
            model = copied and ent:GetModel() or nil,
            angles = a and { p = a.p, y = a.y, r = a.r } or nil,
        })
    elseif p.op == "npc_read" and Q.CanEdit(ply, "placements") then
        local ent = ply:GetEyeTrace().Entity
        local kind = placementKind(ent)
        if kind then
            editorData(ply, { npc = { id = ent:GetNWString("TSQIdentity"), kind = kind, settings = ent.TSQAppearance or placementDefaults(kind)() } })
        else
            editorData(ply, { ok = false, code = Q.L("Point the crosshair at a quest NPC or a board") })
        end
    elseif p.op == "dialogue_nodes" and Q.CanEdit(ply, "edit") then
        -- Replies and answers of one TalkSmith dialogue for the node/answer pickers.
        local doc = Talksmith and Talksmith.Dialogues and Talksmith.Dialogues.Get(Q.SafeID(p.id or "") or "")
        local nodes = {}
        for id, node in pairs(doc and doc.nodes or {}) do
            local answers = {}
            for index, option in ipairs(node.options or {}) do
                answers[index] = string.sub(tostring(option.text or ""), 1, 80)
            end
            nodes[#nodes + 1] = { id = id, text = string.sub(tostring(node.text or ""), 1, 90), answers = answers }
            if #nodes >= 200 then
                break
            end
        end
        table.sort(nodes, function(a, b)
            return a.id < b.id
        end)
        editorData(ply, { dialogue_nodes = { id = p.id, start = doc and doc.start or "", nodes = nodes } })
    elseif p.op == "npc_get" and Q.CanEdit(ply, "placements") then
        -- The NPC tab asks for the quest's NPC by ID; no aiming required.
        local id = Q.SafeID(p.id or "")
        local actors, boards = {}, {}
        for _, giver in ipairs(ents.FindByClass("talksmith_quest_giver")) do
            local identity = giver:GetNWString("TSQIdentity")
            if identity ~= "" then
                actors[#actors + 1] = identity
            end
        end
        for _, board in ipairs(ents.FindByClass("talksmith_quest_board")) do
            local identity = board:GetNWString("TSQIdentity")
            if identity ~= "" then
                boards[#boards + 1] = identity
            end
        end
        table.sort(actors)
        table.sort(boards)
        local ent = id and Q.Runtime.FindActor(id)
        local kind = placementKind(ent)
        editorData(ply, {
            npc = { id = p.id or "", fetched = true, found = kind ~= nil, kind = kind, settings = kind and (ent.TSQAppearance or placementDefaults(kind)()) or nil },
            actors = actors,
            boards = boards,
        })
    elseif p.op == "npc_update" and Q.CanEdit(ply, "placements") then
        if Q.PlacementReadOnly then
            editorData(ply, { ok = false, code = "placement_file_requires_recovery" })
            return
        end
        local ent = Q.Runtime.FindActor(Q.SafeID(p.id))
        local kind = placementKind(ent)
        if not kind then
            editorData(ply, { ok = false, code = Q.L("The quest NPC or board was not found") })
            return
        end
        local settings, reason = Q.NormalizeNPC(p.settings, placementDefaults(kind))
        if not settings then
            editorData(ply, { ok = false, code = reason })
            return
        end
        local old = ent.TSQAppearance or placementDefaults(kind)()
        ent:ApplySettings(settings)
        local ok, err = Q.SavePlacements()
        if not ok then
            ent:ApplySettings(old)
        end
        editorData(ply, { ok = ok, code = ok and (kind == "board" and Q.L("Board settings saved") or Q.L("NPC settings saved")) or err })
    elseif p.op == "remove_placement" and Q.CanEdit(ply, "placements") then
        if Q.PlacementReadOnly then
            editorData(ply, { ok = false, code = "placement_file_requires_recovery" })
            return
        end
        local ent = ply:GetEyeTrace().Entity
        if IsValid(ent) and Q.InList(ent:GetClass(), { "talksmith_quest_board", "talksmith_quest_giver" }) then
            ent:Remove()
            local ok, reason = Q.SavePlacements()
            editorData(ply, { ok = ok, code = ok and "placement_removed" or reason })
        end
    elseif p.op == "place" and Q.CanEdit(ply, "placements") then
        if Q.PlacementReadOnly then
            editorData(ply, { ok = false, code = "placement_file_requires_recovery" })
            return
        end
        local id = Q.SafeID(p.id)
        if not id or Q.Runtime.FindActor(id) then
            editorData(ply, { ok = false, code = Q.L("This NPC ID already exists") })
            return
        end
        local defaults = placementDefaults(p.kind == "board" and "board" or "giver")
        local settings, reason = Q.NormalizeNPC(p.settings or defaults(), defaults)
        if not settings then
            editorData(ply, { ok = false, code = reason })
            return
        end
        local tr = ply:GetEyeTrace()
        local ent = ents.Create(p.kind == "board" and "talksmith_quest_board" or "talksmith_quest_giver")
        if IsValid(ent) then
            ent:SetPos(tr.HitPos)
            ent:SetAngles(Angle(0, ply:EyeAngles().y + 180, 0))
            ent:SetNWString("TSQIdentity", id)
            ent:Spawn()
            if ent.ApplySettings then
                ent:ApplySettings(settings)
            end
            local ok, reason = Q.SavePlacements()
            if not ok then
                ent:Remove()
            end
            editorData(ply, { ok = ok, code = ok and (p.kind == "board" and Q.L("The board was saved on the map") or Q.L("The NPC was saved on the map")) or reason })
        end
    end
end)

function Q.SavePlacements()
    if Q.PlacementReadOnly then
        return false, "placement_file_requires_recovery"
    end
    local placements = { schema = Q.Schema, entities = {} }
    for _, class in ipairs({ "talksmith_quest_board", "talksmith_quest_giver" }) do
        for _, e in ipairs(ents.FindByClass(class)) do
            local id = e:GetNWString("TSQIdentity")
            if id ~= "" then
                placements.entities[#placements.entities + 1] = {
                    id = id,
                    class = class,
                    pos = Q.Placement(e:GetPos()),
                    yaw = e:GetAngles().y,
                    settings = e.TSQAppearance,
                }
            end
        end
    end
    file.CreateDir(Q.Store.Root .. "/maps")
    return Q.Store.Write(Q.Store.Root .. "/maps/" .. game.GetMap() .. ".json", placements)
end

hook.Add("InitPostEntity", "TalksmithQuests.Placements", function()
    local d, reason = Q.Store.Read(Q.Store.Root .. "/maps/" .. game.GetMap() .. ".json")
    if not d and reason ~= "missing" then
        Q.PlacementReadOnly = true
        return
    end
    if d and not istable(d.entities) then
        Q.PlacementReadOnly = true
        return
    end
    for _, p in ipairs(d and d.entities or {}) do
        if Q.SafeID(p.id) and Q.InList(p.class, { "talksmith_quest_board", "talksmith_quest_giver" }) and not Q.Runtime.FindActor(p.id) then
            local e = ents.Create(p.class)
            if IsValid(e) then
                e:SetPos(Q.Position(p.pos))
                e:SetAngles(Angle(0, p.yaw, 0))
                e:SetNWString("TSQIdentity", p.id)
                e:Spawn()
                if e.ApplySettings then
                    local defaults = placementDefaults(placementKind(e))
                    e:ApplySettings(Q.NormalizeNPC(p.settings or defaults(), defaults) or defaults())
                end
            end
        end
    end
end)
