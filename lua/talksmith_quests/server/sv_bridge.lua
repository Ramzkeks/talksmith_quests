local Q = TalksmithQuests
local R = Q.Runtime

-- TalkSmith Quests <-> TalkSmith Dialogue.
-- Built only on Dialogue's public hooks and integration registry, so the
-- Dialogue addon needs no changes:
--  * quest NPC references may point at a Dialogue speaker: "dialogue:<id>",
--    where <id> is the ID of the dialogue it normally runs. A speaker is an
--    Actor or, in newer Dialogue versions, an NPC bound to a dialogue;
--  * while a goal (or the turn-in) needs that Actor, pressing E on it opens the
--    quest's own dialogue instead of the Actor's usual one;
--  * talk goals count when the conversation ends normally, answer goals when
--    the chosen answer matches, event goals on Dialogue's "Emit event" action;
--  * dialogue authors get "Quests: ..." actions and conditions with a quest list.
Q.Bridge = Q.Bridge or {}
local B = Q.Bridge
B.Conversations = B.Conversations or {}
local redirecting = {}
local switched = setmetatable({}, { __mode = "k" })

local function dialogueReady()
    local TS = Talksmith
    return TS ~= nil and TS.Runtime ~= nil and isfunction(TS.Runtime.Start) and TS.Actors ~= nil and TS.Dialogues ~= nil
end

function B.Available()
    return dialogueReady()
end

-- Dialogue 2.1 talks through TS.Speakers (Actors and bound NPCs); older
-- versions know Actors only.
local function speakerAPI()
    local TS = Talksmith
    local speakers = TS and TS.Speakers
    if speakers and speakers.IsSpeaker and speakers.GetDialogue then
        return speakers, speakers.IsSpeaker
    end
    return TS and TS.Actors, TS and TS.Actors and TS.Actors.IsActor
end

function B.Speakers()
    local api = speakerAPI()
    return api and api.GetAll and api.GetAll() or {}
end

function B.SpeakerName(ent)
    local api = speakerAPI()
    local name = api and api.GetName and api.GetName(ent)
    return isstring(name) and name or ""
end

function B.Identity(ent)
    local api, isSpeaker = speakerAPI()
    if IsValid(ent) and isSpeaker and isSpeaker(ent) then
        local dialogue = api.GetDialogue(ent)
        if isstring(dialogue) and dialogue ~= "" then
            return Q.DialogueActorPrefix .. dialogue
        end
    end
end

-- Several speakers may share a dialogue: with a player, the nearest one.
function B.FindActor(ref, player)
    if not Q.DialogueActorID(ref) then
        return
    end
    local found, best
    for _, ent in ipairs(B.Speakers()) do
        if B.Identity(ent) == ref then
            local distance = IsValid(player) and player:GetPos():DistToSqr(ent:GetPos()) or 0
            if not found or distance < best then
                found, best = ent, distance
            end
        end
    end
    return found
end

function B.Talking(player, ent)
    local session = dialogueReady() and Talksmith.Runtime.Sessions and Talksmith.Runtime.Sessions[player]
    return session ~= nil and session ~= false and session.actor == ent
end

-- How far away this speaker can be used, as set in its dialogue.
function B.Distance(ent)
    local dialogue = dialogueReady() and Q.DialogueActorID(B.Identity(ent))
    local doc = dialogue and Talksmith.Dialogues.Get(dialogue)
    if doc then
        local distance = doc.settings and tonumber(doc.settings.interact_distance) or Talksmith.Config and tonumber(Talksmith.Config.interact_distance)
        return math.Clamp(distance or 192, 192, 512)
    end
end

-- Names of the NPCs placed on other maps, read once per map.
local placedNames = {}
local function placedName(map, id)
    if not map or map == game.GetMap() then
        return ""
    end
    if not placedNames[map] then
        placedNames[map] = {}
        local saved = Q.Store.Read(Q.Store.Root .. "/maps/" .. map .. ".json")
        for _, entry in ipairs(saved and istable(saved.entities) and saved.entities or {}) do
            local name = istable(entry.settings) and entry.settings.name
            placedNames[map][entry.id or ""] = isstring(name) and name or ""
        end
    end
    return placedNames[map][id] or ""
end

-- Player-facing name for an NPC reference: never its technical ID.
function B.ActorName(ref, map)
    if not ref or ref == "" then
        return ""
    end
    local name
    local dialogue = Q.DialogueActorID(ref)
    if dialogue then
        local actor = B.FindActor(ref)
        name = IsValid(actor) and B.SpeakerName(actor) or ""
        if name == "" and dialogueReady() then
            local doc = Talksmith.Dialogues.Get(dialogue)
            name = doc and doc.meta and doc.meta.title or ""
        end
    else
        local actor = R.FindActor(ref)
        name = IsValid(actor) and actor:GetNWString("TSQName") or ""
        if name == "" then
            name = placedName(map, ref)
        end
    end
    return isstring(name) and name ~= "" and name or Q.L("the quest NPC")
end

-- A quest dialogue that no longer exists: its goal cannot be finished.
function B.Exists(dialogue)
    return not dialogueReady() or Talksmith.Dialogues.Get(dialogue) ~= nil
end

-- First deleted dialogue the quest depends on. onlyNode: just that step.
function B.MissingDialogue(definition, onlyNode)
    local function missing(id)
        return isstring(id) and id ~= "" and not B.Exists(id)
    end
    local settings = definition.settings
    if (onlyNode == nil or onlyNode == "ready") and missing(settings.turnin_dialogue) then
        return settings.turnin_dialogue
    end
    for id, node in pairs(definition.nodes) do
        if onlyNode == nil or onlyNode == id then
            if node.type == "Dialogue" and missing(node.dialogue) then
                return node.dialogue
            end
            for _, objective in ipairs(node.type == "Stage" and node.objectives or {}) do
                if Q.InList(objective.type, { "talk", "dialogue" }) and missing(objective.dialogue) then
                    return objective.dialogue
                end
            end
        end
    end
end

-- Runs never keep Dialogue state; kept for R.Finish.
function B.Close() end

local function usableRun(run)
    if not run or not istable(run.definition) or run.paused or not Q.InList(run.status, { "active", "ready" }) then
        return false
    end
    local now = os.time()
    return run.definition.settings.map == game.GetMap()
        and (not run.deadline or now < run.deadline)
        and (not run.stage_deadline or now < run.stage_deadline)
end

local function sortedRuns(player)
    local progress = Q.Progress.Load(player)
    local runs = {}
    for _, id in ipairs(Q.SortedKeys(progress and progress.runs or {})) do
        local run = progress.runs[id]
        if usableRun(run) then
            runs[#runs + 1] = run
        end
    end
    return runs, progress
end

local function findRun(player, quest)
    for _, run in ipairs((sortedRuns(player))) do
        if run.quest == quest then
            return run
        end
    end
end

local function openObjectives(run)
    local node = run.definition.nodes[run.node]
    local list = {}
    if run.status == "active" and node and node.type == "Stage" then
        for _, objective in ipairs(node.objectives or {}) do
            if (run.progress[objective.id] or 0) < objective.target then
                list[#list + 1] = objective
            end
        end
    end
    return list
end

-- A "Dialogue" step waits for one conversation, or one answer in it.
local function dialogueNode(run)
    local node = run.definition.nodes[run.node]
    return run.status == "active" and node and node.type == "Dialogue" and node or nil
end

local function finishDialogueNode(player, progress, run, port)
    R.CompleteNode(player, progress, run, port)
    Q.Progress.Save(player, progress)
    R.Sync(player)
end

-- The quest dialogue this Actor should run for the player right now.
function B.QuestDialogue(player, actor)
    local identity = B.Identity(actor)
    if not identity then
        return nil
    end
    for _, run in ipairs((sortedRuns(player))) do
        local settings = run.definition.settings
        if run.status == "ready" and settings.turnin == identity and (settings.turnin_dialogue or "") ~= "" then
            return settings.turnin_dialogue, run
        end
        local node = dialogueNode(run)
        if node and node.actor == identity then
            return node.dialogue, run
        end
        for _, objective in ipairs(openObjectives(run)) do
            if objective.actor == identity and Q.InList(objective.type, { "talk", "dialogue" }) and (objective.dialogue or "") ~= "" then
                return objective.dialogue, run, objective
            end
        end
    end
end

local function startDialogue(player, actor, dialogue)
    redirecting[player] = true
    local ok = Talksmith.Runtime.Start(player, actor, dialogue)
    redirecting[player] = nil
    return ok
end

-- Journal button "Talk about the quest": the same as pressing E, with the
-- quest's own dialogue when it has one.
function B.Talk(player, actor)
    local dialogue = Q.DialogueActorID(B.Identity(actor))
    if not dialogue or not R.Near(player, actor) then
        return false
    end
    local target = B.QuestDialogue(player, actor)
    if target and Talksmith.Dialogues.Get(target) then
        dialogue = target
    end
    return startDialogue(player, actor, dialogue)
end

-- Journal button "Start dialogue": start the run's quest dialogue nearby.
function B.Open(player, run)
    if not dialogueReady() or not usableRun(run) then
        return false, Q.L("TalkSmith dialogues are not available")
    end
    local settings = run.definition.settings
    local dialogue, ref
    if run.status == "ready" then
        dialogue, ref = settings.turnin_dialogue, settings.turnin
    elseif dialogueNode(run) then
        dialogue, ref = dialogueNode(run).dialogue, dialogueNode(run).actor
    else
        for _, objective in ipairs(openObjectives(run)) do
            if Q.DialogueActorID(objective.actor) and (objective.dialogue or "") ~= "" then
                dialogue, ref = objective.dialogue, objective.actor
                break
            end
        end
    end
    local actor = B.FindActor(ref, player)
    if not dialogue or dialogue == "" or not IsValid(actor) then
        return false, Q.L("This step has no dialogue")
    end
    if not B.Exists(dialogue) then
        return false, Q.L("The dialogue of this step was deleted. Please tell an administrator")
    end
    if not R.Near(player, actor) then
        return false, Q.L("Go to the NPC: %s", B.ActorName(ref))
    end
    local ok = startDialogue(player, actor, dialogue)
    return ok, ok and "" or Q.L("Could not start the dialogue")
end

-- Completed conversation with an Actor: talk goals and dialogue turn-ins.
-- seen: every dialogue of this conversation, when one opened another.
function B.Finished(player, actor, dialogue, seen)
    local identity = B.Identity(actor)
    if not identity then
        return
    end
    -- Only quests that were ready before this conversation are handed in, so
    -- the talk that finishes the last goal does not also skip the turn-in.
    local runs, progress = sortedRuns(player)
    local handIn = {}
    for _, run in ipairs(runs) do
        local settings = run.definition.settings
        local wanted = settings.turnin_dialogue or ""
        if
            run.status == "ready"
            and settings.turnin == identity
            and (settings.turnin_node or "") == ""
            and (wanted == "" or wanted == dialogue or seen ~= nil and seen[wanted] == true)
        then
            handIn[#handIn + 1] = run
        end
    end
    -- Collected first: finishing a step may lead straight into another one.
    local waiting = {}
    for _, run in ipairs(runs) do
        local node = dialogueNode(run)
        if node and node.actor == identity and (node.node or "") == "" and (node.dialogue == dialogue or seen ~= nil and seen[node.dialogue] == true) then
            waiting[#waiting + 1] = run
        end
    end
    R.Emit(player, "talk", { actor = identity, dialogue = dialogue, dialogues = seen })
    for _, run in ipairs(waiting) do
        finishDialogueNode(player, progress, run)
    end
    -- Dialogue has just validated the distance for this conversation.
    for _, run in ipairs(handIn) do
        if player:Alive() then
            R.Finish(player, progress, run, "completed")
        end
    end
end

-- Chosen answer: answer goals and answer-specific turn-ins.
function B.Answered(player, actor, dialogue, node, choice)
    local identity = B.Identity(actor)
    if not identity then
        return
    end
    local function matches(ref)
        local wanted = tonumber(ref.choice) or 0
        return (ref.actor == nil or ref.actor == "" or ref.actor == identity)
            and ref.dialogue == dialogue
            and ref.node == node
            and (wanted == 0 or wanted == choice)
    end
    local runs, progress = sortedRuns(player)
    for _, run in ipairs(runs) do
        local waiting = dialogueNode(run)
        if waiting and (waiting.node or "") ~= "" and waiting.actor == identity and waiting.dialogue == dialogue and waiting.node == node then
            -- The expected reply was answered: rightly, or with another option.
            finishDialogueNode(player, progress, run, matches(waiting) and "done" or "fail")
        end
        for _, objective in ipairs(waiting and {} or openObjectives(run)) do
            if objective.type == "dialogue" and matches(objective) then
                R.Emit(player, "dialogue", { run = run.id, objective = objective.id })
            end
        end
        local settings = run.definition.settings
        if run.status == "ready" and settings.turnin == identity and (settings.turnin_node or "") ~= "" then
            local ref = { actor = settings.turnin, dialogue = settings.turnin_dialogue, node = settings.turnin_node, choice = settings.turnin_choice }
            if matches(ref) then
                R.Finish(player, progress, run, "completed")
            end
        end
    end
end

-- Event goals: Dialogue's "Emit event" action or "Quests: event".
function B.Signal(player, event, quest)
    if not isstring(event) or event == "" then
        return false
    end
    -- IDs are compared without case and surrounding spaces: "Door_Opened "
    -- typed in a dialogue still matches the goal "door_opened".
    local wanted = Q.Lower(string.Trim(event))
    local any = false
    for _, run in ipairs((sortedRuns(player))) do
        if not quest or quest == "" or run.quest == quest then
            for _, objective in ipairs(openObjectives(run)) do
                if objective.type == "event" and isstring(objective.event) and Q.Lower(string.Trim(objective.event)) == wanted then
                    any = R.Emit(player, "custom", { run = run.id, objective = objective.id, event = objective.event }) or any
                end
            end
        end
    end
    return any
end

-- Event goals from anywhere, not only from dialogues:
--   Lua:      TalksmithQuests.Event(ply, "door_opened"[, questID])
--   hook:     hook.Run("TalksmithQuests.TriggerEvent", ply, "door_opened")
--   console:  talksmith_quest_event door_opened   (editors, for tests)
function Q.Event(player, event, quest)
    if not IsValid(player) or not player:IsPlayer() then
        return false
    end
    return B.Signal(player, event, quest)
end

hook.Add("TalksmithQuests.TriggerEvent", "TalksmithQuests.Event", function(player, event, quest)
    Q.Event(player, event, quest)
end)

concommand.Add("talksmith_quest_event", function(caller, _, args)
    local event, target = args[1], caller
    if IsValid(caller) and not Q.CanEdit(caller, "test") then
        Q.Tell(caller, Q.L("[Quests] This command is for quest editors"))
        return
    end
    -- From the server console: talksmith_quest_event <id> <SteamID64 or name>.
    if not IsValid(caller) and args[2] then
        for _, candidate in ipairs(player.GetHumans()) do
            if candidate:SteamID64() == args[2] or string.find(Q.Lower(candidate:Nick()), Q.Lower(args[2]), 1, true) then
                target = candidate
                break
            end
        end
    end
    if not isstring(event) or event == "" or not IsValid(target) then
        print(Q.L("talksmith_quest_event <event ID> [player]"))
        return
    end
    local counted = Q.Event(target, event)
    local message = counted and (Q.L("The event \"%s\" was counted", event)) or (Q.L("There is no active \"Event\" goal with the ID \"%s\"", event))
    if IsValid(caller) then
        Q.Tell(caller, Q.L("[Quests] %s", message))
    else
        print(message)
    end
end)

hook.Add("Talksmith.CanStartDialogue", "TalksmithQuests.QuestDialogue", function(player, actor, dialogue)
    -- "Open dialogue" ends one session and starts the next in the same tick:
    -- the author chose that dialogue, so it must not be replaced.
    if redirecting[player] or switched[player] and switched[player].actor == actor and switched[player].at == CurTime() then
        return
    end
    local target = B.QuestDialogue(player, actor)
    if not target or target == dialogue or not Talksmith.Dialogues.Get(target) then
        return
    end
    -- Replace the Actor's usual dialogue with the quest's one on the next tick.
    timer.Simple(0, function()
        if IsValid(player) and IsValid(actor) and not Talksmith.Runtime.Sessions[player] then
            startDialogue(player, actor, target)
        end
    end)
    return false
end)

hook.Add("Talksmith.DialogueStarted", "TalksmithQuests.Conversation", function(player, actor, dialogue)
    local previous = switched[player]
    switched[player] = nil
    local seen = previous and previous.actor == actor and previous.at == CurTime() and previous.seen or {}
    seen[dialogue] = true
    B.Conversations[player] = { actor = actor, dialogue = dialogue, seen = seen }
end)

-- Older Dialogue versions switch documents inside one session.
hook.Add("Talksmith.NodeEntered", "TalksmithQuests.Conversation", function(player, actor, dialogue)
    local conversation = B.Conversations[player]
    if conversation and conversation.actor == actor then
        conversation.dialogue = dialogue
        conversation.seen[dialogue] = true
    end
end)

hook.Add("Talksmith.OptionSelected", "TalksmithQuests.Answer", function(player, actor, index)
    local session = Talksmith and Talksmith.Runtime.Sessions[player]
    if not session or session.actor ~= actor or not istable(session.doc) then
        return
    end
    local node = session.doc.nodes[session.node]
    local visible = session.visible and session.visible[index]
    local choice = node and visible and table.KeyFromValue(node.options or {}, visible.option)
    if choice then
        B.Answered(player, actor, session.doc.id, session.node, choice)
    end
end)

hook.Add("Talksmith.DialogueEnded", "TalksmithQuests.Conversation", function(player, actor, reason)
    local conversation = B.Conversations[player]
    B.Conversations[player] = nil
    if reason == "switched" and conversation then
        switched[player] = { actor = conversation.actor, seen = conversation.seen, at = CurTime() }
        return
    end
    if reason == "completed" and conversation and IsValid(actor) and conversation.actor == actor then
        B.Finished(player, actor, conversation.dialogue, conversation.seen)
    end
end)

hook.Add("Talksmith.Event", "TalksmithQuests.Event", function(event, player)
    if IsValid(player) and player:IsPlayer() then
        B.Signal(player, event)
    end
end)

-- Quest list shown as a dropdown in Dialogue's action editor. The table is
-- updated in place, so editors opened later see new or renamed quests.
local questOptions = {}
function B.RefreshQuestOptions()
    local store = Q.Store or {}
    local ids = {}
    for id in pairs(store.Drafts or {}) do
        ids[id] = true
    end
    for id in pairs(store.Published or {}) do
        ids[id] = true
    end
    -- Dialogue checks its documents before quests are loaded (and rejects one
    -- with an unlisted quest), so saved quests are listed by file name too.
    for _, kind in ipairs({ "drafts", "published" }) do
        for _, name in ipairs(store.Root and file.Find(store.Root .. "/" .. kind .. "/*.json", "DATA") or {}) do
            local id = Q.SafeID(string.sub(name, 1, -6))
            if id then
                ids[id] = true
            end
        end
    end
    -- Deleted quests stay in the list: Dialogue drops a whole dialogue at the
    -- next start when one of its answers names an unlisted quest.
    local deleted = {}
    for _, name in ipairs(store.Root and file.Find(store.Root .. "/deleted/*.json", "DATA") or {}) do
        local id = Q.SafeID(string.match(name, "^(.+)_%d+%.json$") or "")
        if id and not ids[id] then
            deleted[id] = true
        end
    end
    for index = #questOptions, 1, -1 do
        questOptions[index] = nil
    end
    for _, id in ipairs(Q.SortedKeys(ids)) do
        local definition = store.Published and store.Published[id] or store.Drafts and store.Drafts[id]
        local title = definition and definition.meta and definition.meta.title or id
        local published = store.Published and store.Published[id]
        questOptions[#questOptions + 1] = { label = published and title .. " (" .. id .. ")" or Q.L("%s (%s · not published)", title, id), value = id }
    end
    for _, id in ipairs(Q.SortedKeys(deleted)) do
        questOptions[#questOptions + 1] = { label = Q.L("%s · deleted", id), value = id }
    end
end

local quest = { type = "string", required = true, max = 64, label = "Quest", options = questOptions }
local optionalQuest = { type = "string", max = 64, label = "Quest", options = questOptions }
local objective = { type = "string", max = 64, label = "Goal ID" }

local function questCheck(context, params)
    local run = findRun(context.player, params.quest)
    return run ~= nil, run
end

function B.Refuse(player, reason)
    if isstring(reason) and reason ~= "" then
        R.Sync(player, reason)
    end
    return false
end

local actions = {
    offers = {
        name = "Quests: open the quest journal",
        description = "Closes the conversation and shows the quests of this NPC.",
        safe = true,
        params = {},
        run = function(context)
            Q.Network.OpenOffer(context.player, context.actor)
            context.close = true
            return true
        end,
    },
    start = {
        name = "Quests: give a quest",
        description = "The player takes the quest if it is available to them now.",
        params = { quest = quest },
        preflight = function(context, params)
            local definition = Q.Store.Published[params.quest]
            local available, reason = false, Q.L("The quest is not published")
            if definition then
                available, reason = R.Available(context.player, definition)
            end
            return available or B.Refuse(context.player, reason), reason
        end,
        run = function(context, params)
            return (R.Start(context.player, params.quest, context.actor, nil, true))
        end,
    },
    confirm = {
        name = "Quests: count a goal",
        description = "Empty goal ID: counts the conversation with this NPC in the current step.",
        params = { quest = quest, objective = objective },
        run = function(context, params)
            local found, run = questCheck(context, params)
            if not found then
                return true
            end
            local identity = B.Identity(context.actor)
            for _, goal in ipairs(openObjectives(run)) do
                if params.objective and params.objective ~= "" then
                    if goal.id == params.objective then
                        R.Emit(context.player, "confirm", { run = run.id, objective = goal.id })
                    end
                elseif goal.actor == identity and goal.type == "talk" then
                    R.Emit(context.player, "talk", { run = run.id, actor = identity, dialogue = context.dialogue_id, confirmed = true })
                elseif goal.actor == identity and goal.type == "dialogue" then
                    R.Emit(context.player, "confirm", { run = run.id, objective = goal.id })
                end
            end
            return true
        end,
    },
    emit_event = {
        name = "Quests: event",
        description = "Moves \"Event\" goals with this ID forward. The quest can be left empty.",
        params = { event = { type = "string", required = true, max = 64, label = "Event ID" }, quest = optionalQuest },
        run = function(context, params)
            B.Signal(context.player, params.event, params.quest)
            return true
        end,
    },
    turn_in = {
        name = "Quests: hand in a quest",
        description = "Finishes the quest with its reward if all goals are done.",
        params = { quest = quest },
        preflight = function(context, params)
            local run = findRun(context.player, params.quest)
            if run ~= nil and run.status == "ready" then
                return true
            end
            local reason = run and Q.L("Not all goals of the quest are done yet") or Q.L("The quest is not taken")
            return B.Refuse(context.player, reason), reason
        end,
        run = function(context, params)
            local run = findRun(context.player, params.quest)
            local progress = Q.Progress.Load(context.player)
            return run ~= nil and run.status == "ready" and R.Finish(context.player, progress, run, "completed") ~= false
        end,
    },
    fail = {
        name = "Quests: fail a quest",
        description = "The text is shown to the player under \"QUEST FAILED\". Empty: the usual text.",
        params = { quest = quest, text = { type = "string", max = 200, label = "Text for the player" } },
        run = function(context, params)
            local run = findRun(context.player, params.quest)
            if run then
                local text = string.Trim(params.text or "")
                run.fail_text = text ~= "" and text or nil
                R.Interrupt(context.player, Q.Progress.Load(context.player), run, "fail", "failed", "dialogue")
                run.fail_text = nil
            end
            return true
        end,
    },
}

local conditions = {
    can_start = {
        name = "Quests: can be taken",
        excludes = { "quest.active", "quest.can_turn_in", "quest.taken" },
        run = function(context, params)
            local definition = Q.Store.Published[params.quest]
            return definition ~= nil and (R.Available(context.player, definition)) == true
        end,
    },
    not_started = {
        name = "Quests: never taken",
        excludes = { "quest.active", "quest.can_turn_in", "quest.taken", "quest.completed" },
        run = function(context, params)
            return findRun(context.player, params.quest) == nil and not Q.Conditions.completed.run(context.player, nil, params)
        end,
    },
    taken = {
        name = "Quests: taken (in progress or ready to hand in)",
        excludes = { "quest.can_start", "quest.not_started" },
        run = function(context, params)
            return findRun(context.player, params.quest) ~= nil
        end,
    },
    active = {
        name = "Quests: in progress, goals not done yet",
        excludes = { "quest.can_turn_in", "quest.can_start", "quest.not_started" },
        run = function(context, params)
            local run = findRun(context.player, params.quest)
            return run ~= nil and run.status == "active"
        end,
    },
    can_turn_in = {
        name = "Quests: goals done, ready to hand in",
        excludes = { "quest.active", "quest.can_start", "quest.not_started" },
        run = function(context, params)
            local run = findRun(context.player, params.quest)
            return run ~= nil and run.status == "ready"
        end,
    },
    completed = {
        name = "Quests: completed and handed in",
        excludes = { "quest.not_started" },
        run = function(context, params)
            return Q.Conditions.completed.run(context.player, nil, params) == true
        end,
    },
    objective = {
        name = "Quests: goal is active",
        params = { quest = quest, objective = { type = "string", required = true, max = 64, label = "Goal ID" } },
        run = function(context, params)
            local run = findRun(context.player, params.quest)
            for _, goal in ipairs(run and openObjectives(run) or {}) do
                if goal.id == params.objective then
                    return true
                end
            end
            return false
        end,
    },
}

-- Quest data for dialogue lines: {quest.title:ID}, {quest.status:ID},
-- {quest.goal:ID}, {quest.time:ID}. Unknown quests give an empty text.
local variables = {
    title = function(_, id)
        local definition = Q.Store.Published[id]
        return definition and definition.meta.title or ""
    end,
    status = function(player, id)
        local run = findRun(player, id)
        local definition = Q.Store.Published[id]
        local text
        if run then
            text = run.status == "ready" and "ready to hand in" or "in progress"
        elseif Q.Conditions.completed.run(player, nil, { quest = id }) == true then
            text = "completed"
        elseif definition then
            text = R.Available(player, definition) == true and "available" or "unavailable"
        end
        return text and Q.TextFor(player, text) or ""
    end,
    goal = function(player, id)
        local run = findRun(player, id)
        local goal = run and openObjectives(run)[1]
        if not goal then
            return ""
        end
        local target = tonumber(goal.target) or 1
        local title = goal.title or ""
        if target <= 1 or goal.type == "timer" or goal.type == "stay" or goal.type == "protect" then
            return title
        end
        return title .. " (" .. math.floor(run.progress[goal.id] or 0) .. " / " .. target .. ")"
    end,
    time = function(player, id)
        local run = findRun(player, id)
        return run and run.deadline and Q.TextFor(player, Q.TimeText(run.deadline - os.time())) or ""
    end,
}

local function register()
    local TS = Talksmith
    if not TS or not TS.API or TS.API.IntegrationVersion ~= 1 or not TS.Integrations or not TS.Integrations.Register then
        return
    end
    TS.Quests = Q
    B.RefreshQuestOptions()
    TS.Integrations.Register("quest", {
        name = "TalkSmith Quests",
        version = Q.API.Version,
        category = "progression",
        capabilities = { "actions", "conditions", "variables" },
        priority = 100,
        automatic = true,
        detect = function()
            return true
        end,
    })
    for id, definition in pairs(actions) do
        TS.Integrations.RegisterAction("quest", id, {
            name = definition.name,
            description = definition.description,
            permission = "talksmith.actions.progression",
            safe = definition.safe,
            params = definition.params,
            preflight = definition.preflight,
            run = definition.run,
        })
    end
    for id, definition in pairs(conditions) do
        TS.Integrations.RegisterCondition("quest", id, {
            name = definition.name,
            params = definition.params or { quest = quest },
            excludes = definition.excludes,
            run = definition.run,
        })
    end
    for id, resolve in pairs(TS.Integrations.RegisterVariable and variables or {}) do
        TS.Integrations.RegisterVariable("quest." .. id, {
            integration = "quest",
            resolve = function(context, argument)
                return IsValid(context.player) and resolve(context.player, string.Trim(tostring(argument or ""))) or ""
            end,
        })
    end
    if TS.Integrations.Refresh then
        TS.Integrations.Refresh("quest")
    end
end

-- At once: Dialogue loads its documents on "Initialize" and drops those with
-- unknown actions. Its autorun file normally runs first, so the registry is
-- ready here. If it ran later, register now and read the documents again.
register()
if not (Talksmith and Talksmith.Quests == Q) then
    hook.Add("Initialize", "TalksmithQuests.Bridge", function()
        register()
        local TS = Talksmith
        if TS and TS.Quests == Q and TS.Storage and TS.Storage.DialogueFileCount and TS.Dialogues.Reload then
            TS.Dialogues.Reload()
        end
    end)
end
hook.Add("InitPostEntity", "TalksmithQuests.Bridge", register)
hook.Add("OnReloaded", "TalksmithQuests.Bridge", register)
timer.Simple(0, register)
