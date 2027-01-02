local Q = TalksmithQuests

local function number(v, lo, hi)
    return Q.IsFinite(v) and v >= lo and v <= hi
end

-- live: also check what exists on the server now (NPCs, dialogues, quests).
-- stored: reading a saved file; what the server allows at the moment is
-- checked when the quest is published or taken, not here.
function Q.Definitions.Validate(d, draft, live, stored)
    local issues = {}
    local function err(path, msg)
        issues[#issues + 1] = { severity = "error", path = path, message = msg }
    end
    if not istable(d) then
        return false, { { severity = "error", path = "$", message = Q.L("The document is missing") } }
    end
    if d.schema ~= Q.Schema then
        err("schema", Q.L("Incompatible schema; the original data is kept"))
    end
    if not Q.SafeID(d.id) or d.id ~= Q.SafeID(d.id) then
        err("id", Q.L("A unique ID is needed: a-z, 0-9, _, -"))
    end
    if not istable(d.meta) or not isstring(d.meta.title) or Q.Length(d.meta.title) < 1 or Q.Length(d.meta.title) > 128 then
        err("meta", Q.L("Enter a title: up to 128 characters"))
    end
    if istable(d.meta) and (not isstring(d.meta.description) or Q.Length(d.meta.description) > 4096) then
        err("meta.description", Q.L("Description: up to 4096 characters"))
    end
    if not istable(d.settings) or not istable(d.nodes) then
        err("$", Q.L("The quest has no settings or steps"))
        return false, issues
    end
    if Q.Count(d.nodes) > 128 then
        err("nodes", Q.L("At most 128 steps"))
    end
    for id, n in pairs(d.nodes) do
        if
            not Q.SafeID(id)
            or not istable(n)
            or not Q.NodeTypes[n.type]
            or not istable(n.edges)
            or not number(n.x, -100000, 100000)
            or not number(n.y, -100000, 100000)
        then
            err("nodes." .. tostring(id), Q.L("The step is damaged"))
        end
        if istable(n) then
            if not isstring(n.title) or Q.Length(n.title) > 128 then
                err("nodes." .. tostring(id), Q.L("Enter the step title: up to 128 characters"))
            end
            for _, key in ipairs({ "events", "objectives", "effects", "choices", "condition" }) do
                if n[key] ~= nil and not istable(n[key]) then
                    err("nodes." .. tostring(id) .. "." .. key, Q.L("The step settings are damaged"))
                end
            end
            if
                n.type == "Stage" and not istable(n.objectives)
                or (n.type == "Action" or n.type == "Reward") and not istable(n.effects)
                or n.type == "Choice" and not istable(n.choices)
                or n.type == "Condition" and not istable(n.condition)
            then
                err("nodes." .. tostring(id), Q.L("The step has no settings"))
            end
        end
    end
    if #issues > 0 then
        return false, issues
    end
    if draft then
        return #issues == 0, issues
    end
    local s = d.settings
    -- Answer in a TalkSmith dialogue: actor and dialogue are required; the
    -- node and answer narrow it to one response (answer 0 or empty = any).
    local function dialogueRef(ref, path, needsAnswer)
        local hasNode = isstring(ref.node) and ref.node ~= ""
        local choice = ref.choice
        if
            not Q.ActorRef(ref.actor)
            or not Q.SafeID(ref.dialogue)
            or (needsAnswer and not hasNode)
            or (choice ~= nil and (not number(choice, 0, 8) or choice ~= math.floor(choice)))
        then
            err(path, needsAnswer and Q.L("Choose an Actor, a dialogue and a line") or Q.L("Choose an Actor and a dialogue"))
            return
        end
        if SERVER and live and Talksmith and Talksmith.Dialogues and Talksmith.Dialogues.Get then
            local doc = Talksmith.Dialogues.Get(ref.dialogue)
            local node = doc and hasNode and doc.nodes[ref.node]
            if not doc then
                err(path, Q.L("The TalkSmith dialogue was not found"))
            elseif hasNode and not node then
                err(path, Q.L("The line was not found in the dialogue"))
            elseif node and choice and choice > 0 and not (node.options or {})[choice] then
                err(path, Q.L("The line has no answer with this number"))
            end
            if live and Q.Bridge and not IsValid(Q.Bridge.FindActor(ref.actor)) then
                err(path, Q.L("The Actor was not found on the map"))
            end
        end
    end
    if not isstring(s.map) or #s.map < 1 or #s.map > 128 then
        err("settings.map", Q.L("Enter a map"))
    end
    for _, key in ipairs({ "offer", "turnin" }) do
        if s[key] ~= nil and s[key] ~= "" and not Q.ActorRef(s[key]) then
            err("settings." .. key, Q.L("Invalid NPC ID"))
        end
    end
    if SERVER and live and s.map == game.GetMap() then
        for _, key in ipairs({ "offer", "turnin" }) do
            if s[key] and s[key] ~= "" and not IsValid(Q.Runtime.FindActor(s[key])) then
                err("settings." .. key, Q.L("The NPC was not found on the map"))
            end
        end
    end
    if s.turnin_dialogue and s.turnin_dialogue ~= "" then
        dialogueRef({ actor = s.turnin, dialogue = s.turnin_dialogue, node = s.turnin_node, choice = s.turnin_choice }, "settings.turnin_dialogue", false)
    end
    for _, key in ipairs({ "cooldown", "time_limit" }) do
        if not number(s[key] or 0, 0, 604800) then
            err("settings." .. key, Q.L("Range: 0–604800 seconds"))
        end
    end
    if not Q.InList(s.disconnect, { "pause", "keep", "cancel" }) then
        err("settings.disconnect", Q.L("Choose what happens when the player disconnects"))
    end
    for _, key in ipairs({ "death", "team_change" }) do
        if not Q.InList(s[key] or "keep", { "keep", "fail" }) then
            err("settings." .. key, Q.L("Choose: continue or fail"))
        end
    end
    -- A typo here would lock the quest for everybody. Checked on publishing only:
    -- a quest that is already public keeps working when another one is removed.
    local function questExists(id)
        local store = SERVER and live and Q.Store
        return not store or not store.Drafts or store.Drafts[id] ~= nil or store.Published[id] ~= nil
    end
    -- prerequisites: must be completed first; exclusive: completing any of
    -- them closes this quest (alternative branches, "one of" offers).
    for _, key in ipairs({ "prerequisites", "exclusive" }) do
        if not istable(s[key] or {}) or istable(s[key]) and #s[key] > 64 then
            err("settings." .. key, Q.L("A list of up to 64 IDs is needed"))
        elseif istable(s[key]) then
            for _, id in ipairs(s[key]) do
                if not Q.SafeID(id) or id == d.id then
                    err("settings." .. key, key == "exclusive" and Q.L("A locking quest is not allowed") or Q.L("A required quest is not allowed"))
                elseif not questExists(id) then
                    err("settings." .. key, Q.L(key == "exclusive" and "The locking quest \"%s\" is not on the server" or "The required quest \"%s\" is not on the server", id))
                end
            end
        end
    end
    if s.category ~= nil and (not isstring(s.category) or Q.Length(s.category) > 48 or s.category:find("[%c]")) then
        err("settings.category", Q.L("Category: up to 48 characters"))
    end
    if s.jobs ~= nil then
        local valid = istable(s.jobs) and #s.jobs <= 64
        for _, job in ipairs(valid and s.jobs or {}) do
            if not isstring(job) or #job < 1 or Q.Length(job) > 64 or job:find("[%c]") then
                valid = false
            end
        end
        if not valid then
            err("settings.jobs", Q.L("Jobs: a list of up to 64 names"))
        end
    end
    if s.jobs_mode ~= nil and not Q.InList(s.jobs_mode, { "allow", "deny" }) then
        err("settings.jobs_mode", Q.L("Choose: only these jobs or all except them"))
    end
    if s.hours_from ~= nil or s.hours_to ~= nil then
        local from, to = Q.ParseClock(s.hours_from), Q.ParseClock(s.hours_to)
        for key, minutes in pairs({ hours_from = from or false, hours_to = to or false }) do
            if not minutes then
                err("settings." .. key, Q.L("Fill in both hours as HH:MM, for example 22:00"))
            end
        end
        if from and from == to then
            err("settings.hours_to", Q.L("The hours are the same: clear both fields for a quest without hours"))
        end
        if SERVER and not stored and not Q.ClockSupported() then
            err("settings.hours_from", Q.L("Hours work with StormFox 2. It was not found on the server."))
        end
    end
    for _, key in ipairs({ "repeatable", "auto_complete", "allow_abandon" }) do
        if not isbool(s[key]) then
            err("settings." .. key, Q.L("Choose \"yes\" or \"no\""))
        end
    end
    if s.closed ~= nil and not isbool(s.closed) then
        err("settings.closed", Q.L("Choose \"yes\" or \"no\""))
    end
    local spawnedTags = {}
    for _, n in pairs(d.nodes) do
        local lists = {}
        if istable(n) and istable(n.effects) then
            lists[#lists + 1] = n.effects
        end
        for _, list in pairs(istable(n) and istable(n.events) and n.events or {}) do
            lists[#lists + 1] = list
        end
        for _, list in ipairs(lists) do
            for _, e in ipairs(istable(list) and list or {}) do
                if istable(e) and Q.InList(e.id, { "spawn_npc", "spawn_entity", "spawn_vehicle" }) then
                    local tag = istable(e.params) and e.params.tag or "target"
                    local hostile = e.id == "spawn_npc" and (istable(e.params) and e.params.relationship or "hostile") == "hostile"
                    spawnedTags[e.id .. ":" .. tostring(tag) .. (hostile and ":hostile" or "")] = true
                end
            end
        end
    end
    local starts = 0
    local function effects(list, path, kind)
        if not istable(list) or #list > 32 then
            err(path, Q.L("A list of up to 32 actions is needed"))
            return
        end
        for i, e in ipairs(list) do
            local registry = kind == "reward" and Q.Rewards or Q.Actions
            local p = istable(e) and registry[e.id]
            if not p then
                err(path .. "." .. i, Q.L("Unknown action"))
            else
                local ok, result = pcall(p.validate, e.params or {})
                if not ok or not result then
                    local hint = Q.EffectParameterHint and Q.EffectParameterHint(e.id, e.params) or Q.L("Check the action parameters")
                    err(path .. "." .. i, Q.L(kind == "reward" and "Reward %s: %s" or "Action %s: %s", i, hint))
                end
                if SERVER and not stored and Q.DisabledActions and Q.DisabledActions[e.id] then
                    err(path .. "." .. i, Q.L("The action is turned off by the server"))
                end
                if SERVER and not stored and e.id == "money" and Q.MoneySupported and not Q.MoneySupported() then
                    err(path .. "." .. i, Q.L("Money needs DarkRP, Helix, nMoney2 or a TalksmithQuests.GiveMoney handler"))
                end
                local missing = SERVER and not stored and ok and result and Q.MissingSupport((Q.FeatureActions or {})[e.id], e.params)
                if missing then
                    err(path .. "." .. i, missing)
                end
            end
        end
    end
    for id, n in pairs(d.nodes) do
        local path = "nodes." .. tostring(id)
        if not Q.SafeID(id) or not istable(n) or not Q.NodeTypes[n.type] then
            err(path, Q.L("Unknown step type"))
        else
            if n.type == "Start" then
                starts = starts + 1
            end
            if not number(n.x, -100000, 100000) or not number(n.y, -100000, 100000) then
                err(path, Q.L("Invalid position of the step on the graph"))
            end
            if n.max_visits ~= nil and (not number(n.max_visits, 1, 100) or n.max_visits ~= math.floor(n.max_visits)) then
                err(path, Q.L("Step repeats: a whole number 1–100"))
            end
            if not istable(n.edges) then
                err(path, Q.L("The step has no transitions"))
            else
                for _, port in ipairs(Q.Outputs(n)) do
                    if not (n.type == "Stage" and port ~= "done" and not n.edges[port]) and not d.nodes[n.edges[port] or ""] then
                        err(path .. ".edges." .. port, Q.L("The next step is not chosen"))
                    end
                end
                for port, target in pairs(n.edges) do
                    if
                        not Q.InList(port, Q.Outputs(n))
                        or not d.nodes[target]
                        or not istable(d.nodes[target])
                        or Q.InList(d.nodes[target].type, { "Comment", "Group" })
                    then
                        err(path .. ".edges." .. port, Q.L("The transition leads to a step that does not exist"))
                    end
                end
            end
            if n.type == "Stage" then
                if n.routing then
                    local ok, message = Q.ValidateRouting(n.routing, d.nodes, stored)
                    if not ok then
                        err(path .. ".routing", message)
                    end
                end
                if n.timeout ~= nil and not number(n.timeout, 0, 604800) then
                    err(path, Q.L("Stage timer: 0–604800"))
                end
                if not Q.InList(n.mode, { "all", "any", "n" }) then
                    err(path, Q.L("Choose how many goals must be completed"))
                end
                if not istable(n.objectives) or #n.objectives < 1 or #n.objectives > 16 then
                    err(path, Q.L("1–16 goals are needed"))
                else
                    if n.mode == "n" and (not number(n.required, 1, #n.objectives) or n.required ~= math.floor(n.required)) then
                        err(path, Q.L("Goals needed: from 1 to the number of goals in the step"))
                    end
                    local ids = {}
                    for i, o in ipairs(n.objectives) do
                        local p = path .. ".objectives." .. i
                        if not istable(o) then
                            err(p, Q.L("Invalid goal"))
                        else
                            if not Q.SafeID(o.id) or ids[o.id] then
                                err(p, Q.L("The goal ID must be unique"))
                            else
                                ids[o.id] = true
                            end
                            if o.title ~= nil and (not isstring(o.title) or Q.Length(o.title) > 256) then
                                err(p, Q.L("Goal text: up to 256 characters"))
                            end
                            if not Q.ObjectiveTypes[o.type] then
                                err(p, Q.L("Unknown goal type"))
                            end
                            local provider = Q.Objectives.Registry[o.type]
                            if provider then
                                local ok, message = Q.ValidateParams(o.params or {}, provider.params or {})
                                if not ok then
                                    err(p, message)
                                end
                            end
                            if o.type == "deliver" and o.source == "money" then
                                if not number(o.target, 1, 10000000) then
                                    err(p, Q.L("Amount: a whole number from 1 to 10 000 000"))
                                end
                            elseif not number(o.target, 1, 10000) then
                                err(p, Q.L("Count/seconds: 1–10000"))
                            end
                            if o.type == "deliver" and o.source ~= nil then
                                if not Q.InList(o.source, Q.DeliverySources) then
                                    err(p, Q.L("Choose what to hand over"))
                                elseif SERVER and not stored then
                                    local missing = Q.MissingSupport(Q.DeliveryNeeds(o), o)
                                    if missing then
                                        err(p, missing)
                                    end
                                end
                            end
                            if Q.InList(o.type, { "talk", "deliver" }) and not Q.ActorRef(o.actor) then
                                err(p, Q.L("Enter an NPC ID"))
                            end
                            if o.type == "talk" and o.dialogue ~= nil and o.dialogue ~= "" then
                                if not Q.DialogueActorID(o.actor) then
                                    err(p, Q.L("Only a TalkSmith Actor can have its own dialogue"))
                                elseif not Q.SafeID(o.dialogue) then
                                    err(p, Q.L("Invalid dialogue ID"))
                                elseif SERVER and live and Talksmith and Talksmith.Dialogues and not Talksmith.Dialogues.Get(o.dialogue) then
                                    err(p, Q.L("The TalkSmith dialogue was not found"))
                                end
                            end
                            if o.confirm ~= nil and not isbool(o.confirm) then
                                err(p, Q.L("Choose \"yes\" or \"no\""))
                            end
                            if
                                SERVER
                                and live
                                and s.map == game.GetMap()
                                and Q.InList(o.type, { "talk", "deliver" })
                                and not IsValid(Q.Runtime.FindActor(o.actor))
                            then
                                err(p, Q.L("The goal's NPC was not found on the map"))
                            end
                            if o.type == "deliver" and o.source == "inventory" then
                                if not Q.GameItemID(o.item) then
                                    err(p, Q.L("Enter an item ID"))
                                end
                            elseif Q.InList(o.type, { "collect", "deliver" }) and o.source ~= "money" and not (Q.SafeID(o.item) or Q.IsItemModel(o.item)) then
                                err(p, Q.L("Enter an item ID"))
                            end
                            if
                                Q.InList(o.type, { "collect", "deliver", "talk", "kill", "kill_player", "destroy", "use", "event" })
                                and Q.IsFinite(o.target)
                                and o.target ~= math.floor(o.target)
                            then
                                err(p, Q.L("The count must be a whole number"))
                            end
                            if o.type == "collect" and Q.IsFinite(o.target) and o.target > 32 then
                                err(p, Q.L("At most 32 items per goal"))
                            end
                            if o.pickup_time ~= nil and not number(o.pickup_time, 0, 300) then
                                err(p, Q.L("Pickup time: from 0 to 300 sec"))
                            end
                            if o.angles ~= nil then
                                if not istable(o.angles) then
                                    err(p, Q.L("Invalid item angles"))
                                else
                                    for _, axis in ipairs({ "p", "y", "r" }) do
                                        if not number(o.angles[axis], -360, 360) then
                                            err(p, Q.L("Item angles: from -360 to 360"))
                                        end
                                    end
                                end
                            end
                            if o.type == "collect" and o.model and o.model ~= "" and not Q.IsItemModel(o.model) then
                                err(p, Q.L("The item model must be a models/...mdl path"))
                            end
                            if Q.InList(o.type, { "kill", "use" }) and (not isstring(o.class) or #o.class < 1 or #o.class > 128) then
                                err(p, Q.L("Enter an entity class"))
                            end
                            if o.tag ~= nil and o.tag ~= "" and not Q.SafeID(o.tag) then
                                err(p, Q.L("Invalid NPC tag"))
                            end
                            if o.vehicle_tag ~= nil and o.vehicle_tag ~= "" and not Q.SafeID(o.vehicle_tag) then
                                err(p, Q.L("Invalid vehicle tag"))
                            end
                            if o.outside ~= nil and not Q.InList(o.outside, { "reset", "pause", "fail" }) then
                                err(p, Q.L("Choose what happens when leaving the area"))
                            end
                            if Q.InList(o.type, { "destroy", "protect", "escort", "vehicle" }) and not Q.SafeID((o.params or {}).tag) then
                                err(p, Q.L("Enter the tag of the created object"))
                            elseif Q.InList(o.type, { "destroy", "protect", "escort", "vehicle" }) then
                                -- Without a spawn action the goal fails at once ("target lost").
                                local kind = o.type == "destroy" and "spawn_entity" or o.type == "vehicle" and "spawn_vehicle" or "spawn_npc"
                                local tag = o.params.tag
                                local title = ((Q.FeatureActions or {})[kind] or { title = kind }).title
                                if o.type == "protect" or o.type == "escort" then
                                    if not spawnedTags["spawn_npc:" .. tag] and not spawnedTags["spawn_npc:" .. tag .. ":hostile"] then
                                        err(p, Q.L("There is no \"%s\" action with the tag \"%s\"", title, tag))
                                    end
                                elseif not spawnedTags[kind .. ":" .. tag] and not (o.type == "destroy" and (spawnedTags["spawn_npc:" .. tag] or spawnedTags["spawn_npc:" .. tag .. ":hostile"])) then
                                    err(p, Q.L("There is no \"%s\" action with the tag \"%s\"", title, tag))
                                end
                            end
                            if o.type == "kill_player" and Q.IsFinite((o.params or {}).team) and o.params.team ~= math.floor(o.params.team) then
                                err(p, Q.L("The team ID must be a whole number"))
                            end
                            if Q.InList(o.type, { "escort", "vehicle" }) and o.target ~= 1 then
                                err(p, Q.L("The count must be 1 for this goal"))
                            end
                            if o.type == "event" and not Q.SafeID(o.event) then
                                err(p, Q.L("Enter an event"))
                            end
                            if o.type == "dialogue" then
                                dialogueRef(o, p, true)
                            end
                            if Q.InList(o.type, { "reach", "enter", "leave", "stay", "collect", "escort" }) or o.placement then
                                local v = o.placement
                                if
                                    not istable(v)
                                    or v.map ~= s.map
                                    or not number(v.x, -32768, 32768)
                                    or not number(v.y, -32768, 32768)
                                    or not number(v.z, -32768, 32768)
                                    or not number(v.radius, 8, 8192)
                                then
                                    err(p, Q.L("A point with a map and a radius of 8–8192 is needed"))
                                end
                            end
                            if o.hidden ~= nil and not isbool(o.hidden) or o.random ~= nil and not isbool(o.random) then
                                err(p, Q.L("Choose \"yes\" or \"no\""))
                            end
                            if o.points ~= nil then
                                if o.type ~= "collect" or not istable(o.points) or #o.points ~= Q.Count(o.points) or #o.points > Q.MaxItemPoints then
                                    err(p, Q.L("Extra item points: up to %s, only for collecting", Q.MaxItemPoints))
                                else
                                    for index, v in ipairs(o.points) do
                                        if
                                            not istable(v)
                                            or v.map ~= s.map
                                            or not number(v.x, -32768, 32768)
                                            or not number(v.y, -32768, 32768)
                                            or not number(v.z, -32768, 32768)
                                        then
                                            err(p, Q.L("Item point %s is set incorrectly or is on another map", index + 1))
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            elseif n.type == "Wait" then
                if not number(n.seconds, 1, 604800) then
                    err(path, Q.L("Wait: 1–604800 seconds"))
                end
            elseif n.type == "Choice" then
                if not istable(n.choices) or Q.Count(n.choices) < 1 or Q.Count(n.choices) > 8 then
                    err(path, Q.L("1–8 answers are needed"))
                else
                    for key, text in pairs(n.choices) do
                        if not Q.SafeID(key) or not isstring(text) or Q.Length(text) > 256 then
                            err(path, Q.L("An answer needs an ID and text up to 256 characters"))
                        end
                    end
                end
            elseif n.type == "Condition" then
                local p = istable(n.condition) and Q.Conditions[n.condition.id]
                local ok, result = false, false
                if p then
                    ok, result = pcall(p.validate, n.condition.params or {})
                end
                if not ok or not result then
                    err(path, Q.L("The condition is unavailable or set up incorrectly"))
                elseif n.condition.id == "completed" and not questExists((n.condition.params or {}).quest) then
                    err(path, Q.L("Condition: the quest \"%s\" is not on the server", tostring(n.condition.params.quest)))
                end
            elseif n.type == "Dialogue" then
                dialogueRef(n, path)
                if not number(n.seconds, 1, 3600) then
                    err(path, Q.L("Time for the conversation: 1–3600 seconds"))
                end
            elseif n.type == "Action" or n.type == "Reward" then
                effects(n.effects, path, n.type == "Reward" and "reward" or "action")
            end
            for event, list in pairs(istable(n.events) and n.events or {}) do
                if not Q.InList(event, { "enter", "progress", "complete", "exit", "fail", "cancel" }) then
                    err(path, Q.L("Unknown moment for an action"))
                end
                effects(list, path .. ".events." .. event, "action")
            end
        end
    end
    if starts ~= 1 or not Q.SafeID(d.start) or not istable(d.nodes[d.start]) or d.nodes[d.start].type ~= "Start" then
        err("start", Q.L("Exactly one quest start is needed"))
    end
    if #issues > 0 then
        return false, issues
    end
    local seen, visiting = {}, {}
    local function walk(id, bounded)
        local n = d.nodes[id]
        if visiting[id] then
            local boundedCycle = n.max_visits ~= nil
            local inCycle = false
            for _, v in ipairs(bounded) do
                if v == id then
                    inCycle = true
                end
                if inCycle and d.nodes[v].max_visits then
                    boundedCycle = true
                end
            end
            if not boundedCycle then
                err("nodes." .. id, Q.L("The steps go in a circle: set the number of repeats (1–100)"))
            end
            return
        end
        if seen[id] then
            return
        end
        seen[id] = true
        visiting[id] = true
        bounded[#bounded + 1] = id
        for _, target in pairs(n.edges) do
            walk(target, bounded)
        end
        for _, target in ipairs(Q.RouteTargets(n)) do
            walk(target, bounded)
        end
        visiting[id] = nil
        table.remove(bounded)
    end
    walk(d.start, {})
    for id, n in pairs(d.nodes) do
        if not seen[id] and n.type ~= "Comment" and n.type ~= "Group" then
            err("nodes." .. id, Q.L("This step cannot be reached"))
        end
    end
    return #issues == 0, issues
end
