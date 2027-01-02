local Q = TalksmithQuests
local C = Q.Client
local E = {
    history = {},
    future = {},
    pendingLocal = {},
    localWriteVersion = {},
    saveWriteVersion = {},
    saveChangeSequence = {},
}
Q.Editor = E

-- Docking runs lazily. Finish nested width/height calculations before painting
-- a rebuilt page, including auto-height labels and responsive columns.
local function layoutTree(panel)
    if not IsValid(panel) or not panel:IsVisible() then
        return
    end
    if panel._talksmithFitHeight then
        panel:_talksmithFitHeight()
    end
    panel:InvalidateLayout(true)
    for _, child in ipairs(panel:GetChildren()) do
        layoutTree(child)
    end
    panel:InvalidateLayout(true)
end

-- Height of word-wrapped text at a given width. DLabel's SizeToContentsY
-- measures wrapped text before the label has its final width (one word per
-- line), and AutoStretchVertical only corrects it a frame later in Think,
-- after column groups have already used the huge height. Measure directly.
local function wrappedHeight(text, font, width)
    surface.SetFont(font)
    local _, lineHeight = surface.GetTextSize("Ag")
    lineHeight = lineHeight or 16
    if width <= 0 then
        return lineHeight
    end
    local lines = 0
    for paragraph in (tostring(text or "") .. "\n"):gmatch("(.-)\n") do
        local line = ""
        lines = lines + 1
        for word in paragraph:gmatch("%S+") do
            local candidate = line == "" and word or line .. " " .. word
            if line ~= "" and surface.GetTextSize(candidate) > width then
                lines = lines + 1
                line = word
            else
                line = candidate
            end
        end
    end
    return lines * lineHeight
end

-- Wrapped label whose height follows its text and current width.
local function fitLabel(label)
    label._talksmithFitHeight = function(s)
        local height = wrappedHeight(s:GetText(), s:GetFont(), s:GetWide() - 4)
        if s:GetTall() ~= height then
            s:SetTall(height)
        end
    end
    label.PerformLayout = label._talksmithFitHeight
end

local function settleLayout(panel)
    for _ = 1, 4 do
        layoutTree(panel)
    end
end

-- Height of a dialog follows its content, up to the screen or the given limit;
-- longer content scrolls. The first call centres the window, later ones keep
-- its top edge in place.
local function fitWindow(window, body, limit)
    limit = math.min(ScrH() - 48, limit or ScrH())
    for _ = 1, 2 do
        settleLayout(window)
        local tall = math.floor(math.min(limit, window:GetTall() - body:GetTall() + body:GetCanvas():GetTall()))
        if tall == window:GetTall() then
            break
        end
        window:SetTall(tall)
    end
    settleLayout(window)
    if window.TSQFitted then
        local x, y = window:GetPos()
        window:SetPos(x, math.Clamp(y, 12, math.max(12, ScrH() - window:GetTall() - 12)))
    else
        window.TSQFitted = true
        window:Center()
    end
end

local function clearForm(scroll)
    -- Remove is deferred by VGUI; retiring controls must stop painting now.
    for _, child in ipairs(scroll:GetCanvas():GetChildren()) do
        child:SetVisible(false)
    end
    scroll:Clear()
end

local templateOrder = { "wait", "talk", "collect", "hunt", "area" }
local displayNames = {
    all = "All goals",
    any = "Any goal",
    n = "A set number",
    pause = "Pause",
    keep = "Continue",
    cancel = "Cancel",
    fail = "Fail",
    timer = "Wait",
    talk = "Talk to an NPC",
    dialogue = "Dialogue answer",
    kill = "Kill NPCs",
    collect = "Collect",
    deliver = "Hand over",
    use = "Use",
    reach = "Reach a point",
    enter = "Enter an area",
    leave = "Leave an area",
    stay = "Stay in an area",
    event = "Event",
    console_command = "Console command",
    money = "Money",
    health = "Health",
    armor = "Armor",
    ammo = "Ammo",
    weapon = "Weapon",
    remove_weapon = "Remove weapon",
    spawn = "Create object",
    notice = "Message",
    cleanup = "Remove created objects",
    add_time = "Add time",
    done = "Success",
    yes = "Yes",
    no = "No",
    timeout = "Time is up",
    progress = "Progress",
    complete = "Completed",
    exit = "When the goal ends",
    finish = "When the quest ends",
}
for id, definition in pairs(Q.FeatureActions or {}) do
    displayNames[id] = definition.title
end
for id, definition in pairs(Q.Objectives.Registry) do
    displayNames[id] = definition.title or id
end
for id, definition in pairs(Q.FeatureConditions or {}) do
    displayNames[id] = definition.title
end
for id, title in pairs({
    next = "Next in order",
    ["goto"] = "Go to a step",
    random = "Random step",
    condition = "By a condition",
    vehicle_list = "Sandbox list",
    winner = "Only the player who finished the quest",
    everyone = "Any player",
    own = "Its own (\"Model\" field)",
    offer = "Same as the quest NPC",
    walk = "Walk",
    run = "Run",
    auto = "Auto: AI Nodes, otherwise Navmesh",
    nodes = "AI Nodes only",
    navmesh = "Navmesh only",
    scripted = "Vehicle class",
    quest_items = "Items of this quest",
    inventory = "Inventory items (Helix)",
    hostile = "Hostile",
    friendly = "Friendly",
    neutral = "Neutral",
    reset = "Reset",
    pause = "Pause the quest",
    add = "Add",
    set = "Set",
    clear = "Remove",
    quest = "Whole quest",
    stage = "Current step",
    eq = "Equal to",
    ne = "Not equal to",
    ge = "At least",
    gt = "More than",
    le = "At most",
    lt = "Less than",
    allow = "Only the chosen ones",
    deny = "Everyone except the chosen",
    left = "Left",
    right = "Right",
}) do
    displayNames[id] = title
end
-- After the names were copied above, so every copy can be switched back.
Q.Localize(displayNames, true)
Q.Localize({ Q.FeatureActions, Q.FeatureConditions, Q.Objectives.Registry, Q.Actions, Q.Rewards, Q.Conditions })

local function objectiveDefaults(kind)
    local params = {}
    local provider = Q.Objectives.Registry[kind]
    for key, spec in pairs(provider and provider.params or {}) do
        if spec.default ~= nil then
            params[key] = spec.default
        end
    end
    return params
end

local function orderedOptions(registry, preferred)
    local options, seen = {}, {}
    for _, id in ipairs(preferred) do
        if registry[id] then
            options[#options + 1] = id
            seen[id] = true
        end
    end
    for _, id in ipairs(Q.SortedKeys(registry)) do
        if not seen[id] then
            options[#options + 1] = id
        end
    end
    return options
end

local nextEditorSend = 0
local editorRequests = {}
timer.Remove("TalksmithQuests.EditorRequests")

local function sendNextEditorRequest()
    if #editorRequests == 0 then
        timer.Remove("TalksmithQuests.EditorRequests")
        return
    end
    if CurTime() < nextEditorSend then
        return
    end
    C.Send("tsq_editor", table.remove(editorRequests, 1))
    nextEditorSend = CurTime() + 0.14
    if #editorRequests == 0 then
        timer.Remove("TalksmithQuests.EditorRequests")
    end
end

local function request(p)
    if p.document and E.CommitFields then
        E.CommitFields()
    end
    -- The server accepts one editor command per 0.1 seconds. Preserve the
    -- order of save/load/publish when the author clicks through quickly.
    editorRequests[#editorRequests + 1] = Q.Copy(p)
    if not timer.Exists("TalksmithQuests.EditorRequests") then
        timer.Create("TalksmithQuests.EditorRequests", 0.02, 0, sendNextEditorRequest)
    end
    sendNextEditorRequest()
end

-- The editor presents a quest as ordered steps. The nodes remain an internal
-- save format, so existing published quests and the runtime keep working.
function E.LinearSteps(d)
    if not d or not istable(d.nodes) then
        return nil, Q.L("The document is not loaded")
    end
    local start = d.nodes[d.start]
    if not start or start.type ~= "Start" then
        return nil, Q.L("The start of the quest was not found")
    end
    local steps, seen = {}, {}
    local id = d.start
    while id do
        if seen[id] then
            return nil, Q.L("The quest contains a loop")
        end
        seen[id] = true
        local node = d.nodes[id]
        if not node then
            return nil, Q.L("A link leads to a missing element")
        end
        if node.type ~= "Start" and node.type ~= "Stage" and node.type ~= "Reward" and node.type ~= "Success" then
            return nil, Q.L("The quest has branches or special actions")
        end
        if node.type == "Stage" and (not istable(node.objectives) or #node.objectives < 1) then
            return nil, Q.L("One of the steps has no goals")
        end
        if node.type ~= "Stage" and next(node.events or {}) then
            return nil, Q.L("The quest has special actions outside its steps")
        end
        for port, target in pairs(node.edges or {}) do
            if target and target ~= "" and port ~= "done" then
                return nil, Q.L("The quest has extra transitions")
            end
        end
        if node.type == "Stage" then
            steps[#steps + 1] = { id = id, node = node }
        end
        if node.type == "Reward" then
            local finish = d.nodes[node.edges and node.edges.done]
            if not finish or finish.type ~= "Success" then
                return nil, Q.L("There is no ending after the reward")
            end
            if next(finish.edges or {}) or next(finish.events or {}) then
                return nil, Q.L("There are extra actions after the reward")
            end
            seen[node.edges.done] = true
            for key in pairs(d.nodes) do
                if not seen[key] then
                    return nil, Q.L("The quest has disconnected elements")
                end
            end
            if #steps == 0 then
                return nil, Q.L("The quest has no goals")
            end
            return steps, id
        end
        id = node.edges and node.edges.done
    end
    return nil, Q.L("The quest reward was not found")
end

local function relink(steps, rewardID)
    local d = E.doc
    d.nodes[d.start].edges.done = steps[1].id
    for i, step in ipairs(steps) do
        step.node.edges.done = steps[i + 1] and steps[i + 1].id or rewardID
        step.node.x = i * 280
        step.node.y = 80
    end
    d.nodes[rewardID].x = (#steps + 1) * 280
    local finish = d.nodes[rewardID].edges.done
    if d.nodes[finish] then
        d.nodes[finish].x = (#steps + 2) * 280
    end
end

local function addItemPoint(o, place)
    o.points = o.points or {}
    if #o.points < Q.MaxItemPoints then
        o.points[#o.points + 1] = { map = place.map, x = place.x, y = place.y, z = place.z }
    end
end

local function uniqueObjectiveID(d)
    local used = {}
    for _, node in pairs(d.nodes or {}) do
        if node.type == "Stage" then
            for _, objective in ipairs(node.objectives or {}) do
                if objective.id then
                    used[objective.id] = true
                end
            end
        end
    end
    local index = 1
    while used["objective_" .. index] do
        index = index + 1
    end
    return "objective_" .. index
end

local function snapshot()
    if not E.doc then
        return
    end
    E.history[#E.history + 1] = Q.Copy(E.doc)
    if #E.history > 80 then
        table.remove(E.history, 1)
    end
    E.future = {}
end

local function changed()
    if not E.doc then
        return
    end
    E.changeSequence = (E.changeSequence or 0) + 1
    E.dirty = true
    E.lastChange = CurTime()
end

local function load(d, preserveView)
    if not d then
        return
    end
    local previousView = preserveView and E.view
    local previousStep = preserveView and E.activeStep
    E.doc = Q.Copy(d)
    E.revision = d.meta.revision or 0
    E.history = {}
    E.future = {}
    E.dirty = false
    E.selected = nil
    E.activeStep = nil
    E.event = "enter"
    E.showAdvanced = false
    E.showStepActions = false
    local repaired = false
    for _, node in pairs(E.doc.nodes or {}) do
        if node.type == "Stage" and node.timeout == "" then
            node.timeout = nil
            repaired = true
        end
    end
    for _, key in ipairs({ "cooldown", "time_limit" }) do
        if E.doc.settings[key] == "" then
            E.doc.settings[key] = 0
            repaired = true
        end
    end
    local seenObjectives = {}
    local linear = E.LinearSteps(E.doc)
    local nodes = {}
    if linear then
        for _, step in ipairs(linear) do
            nodes[#nodes + 1] = step.node
        end
    else
        for _, node in pairs(E.doc.nodes or {}) do
            nodes[#nodes + 1] = node
        end
    end
    for _, node in ipairs(nodes) do
        if node.type == "Stage" then
            for _, objective in ipairs(node.objectives or {}) do
                if not Q.SafeID(objective.id) or seenObjectives[objective.id] then
                    objective.id = uniqueObjectiveID(E.doc)
                    repaired = true
                end
                seenObjectives[objective.id] = true
            end
        end
    end
    if repaired then
        E.dirty = true
    end
    if IsValid(E.list) then
        E.list.ActiveID = d.id
    end
    E.view = previousView or "quest"
    E.activeStep = previousStep
    E.Inspect()
    if E.RefreshList then
        E.RefreshList()
    end
    E.status:SetTextColor(repaired and Q.Theme.yellow or Q.Theme.dim)
    E.status:SetText(repaired and Q.L("Goal data or number fields were corrected · save the quest") or "")
    local after = E.afterLoad
    E.afterLoad = nil
    if after and after.id == d.id then
        after.fn()
    end
end

-- Default names of NPCs and boards are stored in English and shown in the
-- author's language; Q.NormalizeNPC turns them back before they are sent.
local function placementTexts(settings)
    for _, field in ipairs({ "name", "subtitle" }) do
        if isstring(settings[field]) and Q.StoredText(settings[field]) ~= settings[field] then
            settings[field] = Q.StoredText(settings[field])
        end
        settings[field] = Q.IsStoredText(settings[field]) and Q.L(settings[field]) or settings[field]
    end
    return settings
end

-- Compares document content; revision numbers are server bookkeeping.
local function sameDocument(a, b)
    if type(a) ~= type(b) then
        return false
    end
    if type(a) ~= "table" then
        return a == b
    end
    for key, value in pairs(a) do
        if key ~= "revision" and not sameDocument(value, b[key]) then
            return false
        end
    end
    for key in pairs(b) do
        if key ~= "revision" and a[key] == nil then
            return false
        end
    end
    return true
end

local function restore(from, to)
    if #from == 0 or not E.doc then
        return
    end
    to[#to + 1] = Q.Copy(E.doc)
    E.doc = table.remove(from)
    E.selected = nil
    E.Inspect()
    changed()
end

-- Where a problem is, in the words of the editor: "Step 2 "…" · goal 1".
local phaseNames = Q.Localize({ enter = "at the start", progress = "on progress", complete = "when done", exit = "on leaving", fail = "on failure", cancel = "on cancel" }, true)
local settingPlaces = Q.Localize({
    map = "map", offer = "NPC or board", turnin = "Hand-in NPC", turnin_dialogue = "hand-in dialogue", cooldown = "pause between repeats",
    time_limit = "time for the whole quest", disconnect = "player disconnects", death = "player death", team_change = "team change",
    prerequisites = "required quests", exclusive = "locking quests", category = "journal category", jobs = "jobs", jobs_mode = "jobs",
    hours_from = "hours", hours_to = "hours", repeatable = "repeats", auto_complete = "giving the reward", allow_abandon = "abandoning the quest", closed = "closed quest",
}, true)
function E.IssuePlace(path)
    path = path or ""
    local setting = path:match("^settings%.([%w_]+)")
    if setting then
        return Q.L("Main · %s", settingPlaces[setting] or setting)
    elseif path:match("^meta") then
        return Q.L("Main · title and description")
    elseif path == "id" then
        return Q.L("Quest ID")
    end
    local id, rest = path:match("^nodes%.([^.]+)%.?(.*)$")
    local node = id and E.doc and E.doc.nodes[id]
    if not node then
        return Q.L("The whole quest")
    end
    local place = Q.NodeLabels[node.type] or Q.L("Step")
    if node.type == "Reward" then
        place = Q.L("Rewards")
    elseif node.type == "Stage" then
        place = Q.L("Step")
        for index, step in ipairs(E.LinearSteps(E.doc) or {}) do
            if step.id == id then
                place = Q.L("Step %s", index)
            end
        end
        local goal = (node.objectives or {})[1]
        local title = goal and goal.title or node.title
        if title and title ~= "" then
            place = place .. " " .. Q.L("\"%s\"", title)
        end
    end
    local objective = rest:match("^objectives%.(%d+)")
    local phase, number = rest:match("^events%.([%w_]+)%.?(%d*)")
    if objective then
        return Q.L("%s · goal %s", place, objective)
    elseif phase then
        return Q.L("%s · action %s%s", place, phaseNames[phase] or "", number ~= "" and " " .. number or "")
    elseif rest:match("^edges") or rest:match("^routing") then
        return Q.L("%s · what next", place)
    elseif rest:match("^%d+$") then
        return place .. " · " .. rest
    end
    return place
end

function E.CommitFields()
    for _, entry in ipairs(E.commitFields or {}) do
        if IsValid(entry.panel) then
            entry.commit()
        end
    end
end

function E.Save()
    E.CommitFields()
    if E.doc and not E.saving then
        E.SaveLocal()
        E.saveWriteVersion[E.doc.id] = E.localWriteVersion[E.doc.id]
        E.saveChangeSequence[E.doc.id] = E.changeSequence
        request({ op = "save", document = E.doc, revision = E.revision })
        E.saving = true
        timer.Simple(5, function()
            E.saving = false
        end)
    end
end

function E.Publish()
    E.CommitFields()
    if not E.doc then
        return
    end
    if E.dirty or E.saving then
        E.publishAfterSave = E.doc.id
        if not E.saving then
            E.Save()
        end
        return
    end
    request({ op = "publish", id = E.doc.id, revision = E.revision })
end

-- Opens a quest from the list; fn runs once its document is loaded.
function E.WithQuest(id, fn)
    if E.doc and E.doc.id == id then
        fn()
        return
    end
    E.afterLoad = { id = id, fn = fn }
    E.OpenEntry(id)
end

-- Asks first; the server keeps a copy of the deleted file.
function E.DeleteQuest(id, title)
    local entry
    for _, item in ipairs(E.catalog or {}) do
        if item.id == id then
            entry = item
        end
    end
    local message = entry and (entry.published or 0) > 0 and Q.L("Players will no longer be able to take it. Those who already have it can finish it.")
        or Q.L("The draft will disappear from the list.")
    Q.UI.Confirm(Q.L("Delete the quest?"), Q.L("\"%s\"", title) .. ". " .. message, {
        {
            label = Q.L("Delete"),
            danger = true,
            callback = function()
                if entry then
                    request({ op = "delete", id = id })
                else
                    E.Forget(id)
                end
            end,
        },
        { label = Q.L("Cancel"), quiet = true },
    })
end

function E.Delete()
    if E.doc then
        E.DeleteQuest(E.doc.id, E.doc.meta.title or E.doc.id)
    end
end

-- Opens a finished document as the current quest and saves it as a draft, so
-- it stays in the list even if the author switches to another one.
function E.CreateFrom(doc, view)
    if E.doc and E.dirty then
        E.SaveLocal()
    end
    load(doc)
    changed()
    E.view = view or "objectives"
    E.Inspect()
    E.RefreshList()
    E.Save()
end

function E.Duplicate()
    local d = E.doc
    if not d then
        return
    end
    E.CommitFields()
    Q.StringRequest(Q.L("Copy"), Q.L("New ID"), d.id .. "_copy", function(id)
        if not Q.SafeID(id) then
            notification.AddLegacy(Q.L("Invalid ID"), NOTIFY_ERROR, 4)
            return
        end
        local copy = Q.Copy(d)
        copy.id = id
        copy.meta.revision = 0
        copy.meta.title = Q.L("%s · copy", Q.CutText(copy.meta.title or id, 110))
        E.CreateFrom(copy, "quest")
    end)
end

function E.CopyJSON()
    if E.doc then
        SetClipboardText(util.TableToJSON(E.doc, true))
        notification.AddLegacy(Q.L("JSON copied"), NOTIFY_GENERIC, 3)
    end
end

-- Drop every local trace of a quest and return to the catalog.
function E.Forget(id)
    file.Delete("talksmith_quests_drafts/" .. id .. ".json")
    file.Delete("talksmith_quests_drafts/" .. id .. ".pending.txt")
    E.pendingLocal[id] = nil
    if E.doc and E.doc.id == id then
        E.doc = nil
        E.dirty = false
        E.saving = false
        E.history, E.future = {}, {}
        E.view = "library"
        E.commitFields = {}
        E.Inspect()
    end
    E.RefreshList()
end

function E.SaveLocal()
    if not E.doc then
        return
    end
    file.CreateDir("talksmith_quests_drafts")
    file.Write("talksmith_quests_drafts/" .. E.doc.id .. ".json", util.TableToJSON(E.doc, true))
    file.Write("talksmith_quests_drafts/" .. E.doc.id .. ".pending.txt", "1")
    E.pendingLocal[E.doc.id] = true
    E.localWriteVersion[E.doc.id] = (E.localWriteVersion[E.doc.id] or 0) + 1
end

function E.Close()
    E.CommitFields()
    if E.doc and E.dirty then
        E.SaveLocal()
    end
    Q.Studio.Close()
end

function E.Preview()
    if not E.doc then
        return
    end
    local d = E.doc
    local W = Q.W
    local window = Q.Window(Q.L("Player preview"), W(620), W(580), "QUEST PREVIEW")
    local body = Q.Scroll(vgui.Create("DScrollPanel", window))
    body:Dock(FILL)
    body:GetCanvas():DockPadding(W(24), W(16), W(24), W(24))
    local function text(value, font, color)
        local label = vgui.Create("DLabel", body)
        label:Dock(TOP)
        label:DockMargin(0, 0, 0, W(14))
        label:SetFont(font or "Talksmith_E_Body")
        label:SetTextColor(color or Q.Theme.text)
        label:SetText(tostring(value or ""))
        label:SetWrap(true)
        fitLabel(label)
    end
    text(d.meta.title, "Talksmith_E_Title")
    -- Like in the journal: the untouched default follows the player's language.
    local description = Q.StoredText(d.meta.description or "")
    text(Q.IsStoredText(description) and Q.L(description) or d.meta.description, nil, Q.Theme.muted)
    local steps, rewardID = E.LinearSteps(d)
    text(Q.L("GOALS"), "Talksmith_E_Tiny", Q.Theme.blue)
    if steps then
        for i, step in ipairs(steps) do
            for j, goal in ipairs(step.node.objectives or {}) do
                local prefix = #step.node.objectives > 1 and (i .. "." .. j) or tostring(i)
                text(prefix .. " · " .. (goal.title or displayNames[goal.type] or Q.L("Goal")))
            end
        end
    else
        text(
            Q.L("Goal preview is not available for a quest with custom transitions."),
            nil,
            Q.Theme.muted
        )
    end
    text(Q.L("REWARDS"), "Talksmith_E_Tiny", Q.Theme.blue)
    local reward = rewardID and d.nodes[rewardID]
    local effects = reward and reward.effects or {}
    if #effects == 0 then
        text(Q.L("None set"), nil, Q.Theme.muted)
    end
    for _, effect in ipairs(effects) do
        local amount = (effect.params or {}).amount
        text((displayNames[effect.id] or effect.id) .. (amount and (" · " .. tostring(amount)) or ""))
    end
    fitWindow(window, body, Q.U(700))
end

local studioFrame
-- The tutorial opens by itself once, on the first visit to the editor.
local helpSeen = CreateClientConVar("talksmith_quest_help_seen", "0", true, false)

function E.NewID()
    return "quest_" .. os.time() .. "_" .. math.random(1000, 9999)
end

function E.Mount(parent)
    local T = Q.Theme
    local U = Q.U
    local root = vgui.Create("DPanel", parent)
    E.root = root
    Q.PaintPanel(root, Q.Theme.canvas)
    Q.UI.Frame = root
    local toolbarButtons, globalButtons = {}, {}
    local function questPage()
        return E.doc ~= nil and E.view ~= "library" and E.view ~= "server"
    end
    local function new()
        local W = Q.W
        local picker = Q.Window(Q.L("New quest"), W(540), W(330), "TALKSMITH / QUESTS")
        -- The shared menu lives above the frame, so native DoModal would block
        -- its clicks. The managed modal stack handles input without DoModal.
        Q.UI.RegisterModalPanel(picker, false)
        local footer = vgui.Create("DPanel", picker)
        footer:Dock(BOTTOM)
        footer:SetTall(W(58))
        footer:DockPadding(W(18), W(10), W(18), W(10))
        Q.PaintPanel(footer, Q.Theme.bar, true)
        local body = vgui.Create("DPanel", picker)
        body:Dock(FILL)
        body.Paint = function() end
        local note = vgui.Create("DLabel", body)
        note:SetFont("Talksmith_E_Body")
        note:SetTextColor(Q.Theme.muted)
        note:SetText(Q.L("Name the quest and choose its first goal."))
        local nameLabel = vgui.Create("DLabel", body)
        nameLabel:SetFont("Talksmith_E_Small")
        nameLabel:SetTextColor(Q.Theme.muted)
        nameLabel:SetText(Q.L("Title for players"))
        local name = vgui.Create("DTextEntry", body)
        name:SetPlaceholderText(Q.L("For example: Find the supplies"))
        Q.UI.StyleEntry(name)
        local typeLabel = vgui.Create("DLabel", body)
        typeLabel:SetFont("Talksmith_E_Small")
        typeLabel:SetTextColor(Q.Theme.muted)
        typeLabel:SetText(Q.L("First goal"))
        local selected = "wait"
        local creationLabels = {
            wait = Q.L("Wait a while"),
            talk = Q.L("Talk with an NPC"),
            collect = Q.L("Collect and hand over"),
            hunt = Q.L("Kill NPCs"),
            area = Q.L("Stay inside an area"),
        }
        local typeChoice = vgui.Create("DComboBox", body)
        typeChoice:SetValue(creationLabels[selected])
        typeChoice:SetSortItems(false)
        Q.UI.StyleCombo(typeChoice)
        for _, kind in ipairs(templateOrder) do
            typeChoice:AddChoice(creationLabels[kind], kind)
        end
        typeChoice.OnSelect = function(_, _, _, kind)
            selected = kind
        end
        -- Absolute layout prevents a focused text entry from changing the
        -- docking order and jumping below the goal selector.
        body.PerformLayout = function(_, w)
            local x = W(18)
            local contentWidth = w - W(36)
            note:SetPos(x, W(10))
            note:SetSize(contentWidth, W(32))
            nameLabel:SetPos(x, W(52))
            nameLabel:SetSize(contentWidth, W(22))
            name:SetPos(x, W(78))
            name:SetSize(contentWidth, W(34))
            typeLabel:SetPos(x, W(128))
            typeLabel:SetSize(contentWidth, W(22))
            typeChoice:SetPos(x, W(154))
            typeChoice:SetSize(contentWidth, W(34))
        end
        local cancel = Q.Button(footer, Q.L("Cancel"), function()
            picker:Remove()
        end, W(104), { quiet = true })
        cancel:Dock(LEFT)
        local create = Q.Button(footer, Q.L("Create quest"), function()
            local title = string.Trim(name:GetValue() or "")
            if title == "" then
                -- Game notifications are hidden behind the window: say it here.
                note:SetTextColor(Q.Theme.red)
                note:SetText(Q.L("Enter the quest title"))
                name:RequestFocus()
                return
            end
            local doc = Q.FromTemplate(selected, E.NewID(), LocalPlayer():SteamID64(), LocalPlayer():GetPos())
            doc.meta.title = title
            picker:Remove()
            E.CreateFrom(doc)
        end, W(160), { accent = true })
        create:Dock(RIGHT)
    end
    -- One top bar: brand and open quest on the left, quest actions on the right.
    local topbar = vgui.Create("DPanel", root)
    topbar:Dock(TOP)
    topbar:SetTall(U(56))
    topbar:DockPadding(0, U(10), U(10), U(10))
    -- Docking follows creation order: close and "more" first, then actions.
    local actions
    local brandWidth = U(230)
    topbar.Paint = function(_, w, h)
        surface.SetDrawColor(T.bar)
        surface.DrawRect(0, 0, w, h)
        surface.SetDrawColor(T.line)
        surface.DrawLine(0, h - 1, w, h - 1)
        Q.UI.DrawIcon("flag", U(18), math.floor((h - U(22)) / 2), U(22), T.blue)
        local x = U(18) + U(22) + U(11)
        draw.SimpleText("Talksmith Quests", "Talksmith_E_Title", x, h / 2 - U(7), T.text, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
        draw.SimpleText("WORKFLOW", "Talksmith_E_Tiny", x, h / 2 + U(11), T.blue, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
        surface.SetFont("Talksmith_E_Title")
        brandWidth = x + surface.GetTextSize("Talksmith Quests") + U(24)
        if not questPage() then
            return
        end
        surface.SetDrawColor(T.lineSoft)
        surface.DrawRect(brandWidth, U(14), 1, h - U(28))
        local tx = brandWidth + U(18)
        local room = (actions:IsVisible() and actions:GetPos() or w) - tx - U(20)
        draw.SimpleText(Q.Fit(E.doc.meta.title or E.doc.id, "Talksmith_E_Head", room), "Talksmith_E_Head", tx, h / 2 - U(9), T.text, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
        local status = E.saving and Q.L("Saving…")
            or E.dirty and Q.L("There are unsaved changes")
            or Q.L("All changes saved")
        local sx = tx
        if E.dirty then
            draw.RoundedBox(U(3), tx, math.floor(h / 2 + U(10) - U(3)), U(6), U(6), T.yellow)
            sx = tx + U(12)
        end
        draw.SimpleText(Q.Fit(status, "Talksmith_E_Tiny", room - (sx - tx)), "Talksmith_E_Tiny", sx, h / 2 + U(10), E.dirty and T.yellow or T.dim, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
    end
    -- The top bar moves the whole Studio window.
    Q.MakeDraggable(topbar, function()
        return Q.Studio.Frame
    end)
    local close = Q.Button(topbar, "", E.Close, U(38), { quiet = true, icon = "x" })
    close:Dock(RIGHT)
    Q.UI.SetTooltip(close, Q.L("Close"))
    local minimise = Q.Button(topbar, "", function()
        E.SetPeek(true)
    end, U(38), { quiet = true, icon = "minus" })
    minimise:Dock(RIGHT)
    Q.UI.SetTooltip(minimise, Q.L("Minimise and see the game · F3"))
    local function openDrafts()
        local menu = Q.Menu()
        local names = file.Find("talksmith_quests_drafts/*.json", "DATA") or {}
        for _, name in ipairs(names) do
            menu:AddOption(name, function()
                local d = Q.Decode(file.Read("talksmith_quests_drafts/" .. name, "DATA") or "")
                local valid, issues = Q.Definitions.Validate(d, true)
                if valid then
                    load(d)
                    changed()
                    E.RefreshList()
                else
                    notification.AddLegacy(issues[1] and issues[1].message or Q.L("The draft is damaged"), NOTIFY_ERROR, 5)
                end
            end)
        end
        if #names == 0 then
            notification.AddLegacy(Q.L("There are no local drafts"), NOTIFY_GENERIC, 3)
            return
        end
        menu:Open()
    end
    local function openImport()
        local f = Q.Window(Q.L("Quest import · schema 2"), Q.W(650), Q.W(500), "IMPORT")
        Q.UI.RegisterModalPanel(f, false)
        local entry = vgui.Create("DTextEntry", f)
        entry:Dock(FILL)
        entry:SetMultiline(true)
        Q.UI.StyleEntry(entry)
        local b = Q.Button(f, Q.L("Open as a local draft"), function()
            local d = Q.Decode(entry:GetValue())
            local valid, issues = Q.Definitions.Validate(d, true)
            if valid then
                load(d)
                changed()
                f:Remove()
            else
                notification.AddLegacy(issues[1].message, NOTIFY_ERROR, 5)
            end
        end)
        b:Dock(BOTTOM)
        b:SetTall(Q.W(30))
    end
    local more = Q.Button(topbar, "", function()
        local menu = Q.Menu()
        local function option(label, icon, fn)
            local item = menu:AddOption(label, fn)
            if item and Q.UI.StyleMenuOption then
                Q.UI.StyleMenuOption(item, { label = label, icon = icon })
            end
        end
        if E.doc then
            option(Q.L("Player preview"), "clipboard-text", E.Preview)
            option(Q.L("Copy this quest"), "copy", E.Duplicate)
            option(Q.L("Copy quest JSON"), "copy", E.CopyJSON)
        end
        option(Q.L("Import from JSON"), "download-simple", openImport)
        option(Q.L("Drafts on this computer"), "folder-open", openDrafts)
        menu:Open()
    end, U(38), { quiet = true, icon = "dots-three" })
    more:Dock(RIGHT)
    more:DockMargin(0, 0, U(4), 0)
    Q.UI.SetTooltip(more, Q.L("Import, export and drafts"))
    -- Studio-wide pages. Labels give way to icons first on narrow windows.
    local function global(text, icon, fn, tooltip)
        surface.SetFont("Talksmith_E_Body")
        local width = surface.GetTextSize(text) + 45 + U(8)
        local options = { quiet = true, icon = icon }
        local b = Q.Button(topbar, text, fn, width, options)
        b:Dock(RIGHT)
        b:DockMargin(0, 0, U(4), 0)
        Q.UI.SetTooltip(b, tooltip)
        globalButtons[#globalButtons + 1] = { panel = b, label = text, width = width }
        return b, options
    end
    global(Q.L("Tutorial"), "question", function()
        E.OpenHelp()
    end, Q.L("How to make a quest: a simple guide · F1"))
    global(Q.L("Settings"), "gear-six", function()
        E.CommitFields()
        E.view = E.view == "server" and (E.doc and "quest" or "library") or "server"
        E.Inspect()
    end, Q.L("Display, language, rights and appearance"))
    actions = vgui.Create("DPanel", topbar)
    actions:Dock(RIGHT)
    actions:DockMargin(0, 0, U(10), 0)
    actions.Paint = function() end
    local function tool(text, icon, fn, options, tooltip)
        surface.SetFont("Talksmith_E_Body")
        -- Q.Button fits the label into width - 45 px (padding and icon).
        local width = text == "" and U(36) or surface.GetTextSize(text) + 45 + U(14)
        options = options or { quiet = true }
        options.icon = icon
        local b = Q.Button(actions, text, fn, width, options)
        b:Dock(LEFT)
        b:DockMargin(0, 0, U(6), 0)
        Q.UI.SetTooltip(b, tooltip or text)
        toolbarButtons[#toolbarButtons + 1] = { panel = b, label = text, width = width }
        return b
    end
    local undo = tool("", "arrow-counter-clockwise", function()
        restore(E.history, E.future)
    end, nil, Q.L("Undo"))
    undo.Think = function(s)
        s:SetDisabled(#E.history == 0)
    end
    local redo = tool("", "arrow-clockwise", function()
        restore(E.future, E.history)
    end, nil, Q.L("Redo"))
    redo.Think = function(s)
        s:SetDisabled(#E.future == 0)
    end
    local divider = vgui.Create("DPanel", actions)
    divider:Dock(LEFT)
    divider:SetWide(1)
    divider:DockMargin(U(4), U(4), U(10), U(4))
    divider.Paint = function(_, w, h)
        surface.SetDrawColor(T.lineSoft)
        surface.DrawRect(0, 0, w, h)
    end
    tool(Q.L("Check"), "check", function()
        if E.doc then
            request({ op = "validate", document = E.doc })
        end
    end, nil, Q.L("Find mistakes before publishing"))
    tool(Q.L("Test"), "play", function()
        if E.doc then
            request({ op = "test", document = E.doc })
        end
    end, nil, Q.L("Run the draft for yourself. A test gives no rewards."))
    tool(Q.L("Publish"), "upload-simple", E.Publish, nil, Q.L("Save and open the quest to the players on the server"))
    local save = tool(Q.L("Save"), "floppy-disk", E.Save, { accent = true, quiet = false }, Q.L("Save the draft on the server"))
    save.Think = function(s)
        s:SetDisabled(not E.doc or not E.dirty or E.saving == true)
    end

    -- Status bar: check result, last message, how to look at the game.
    local statusBar = vgui.Create("DPanel", root)
    statusBar:Dock(BOTTOM)
    statusBar:SetTall(U(34))
    statusBar:DockPadding(U(8), U(4), U(8), U(3))
    statusBar.Paint = function(_, w, h)
        surface.SetDrawColor(T.bar)
        surface.DrawRect(0, 0, w, h)
        surface.SetDrawColor(T.line)
        surface.DrawRect(0, 0, w, 1)
    end
    local function go(view)
        return function()
            E.CommitFields()
            E.view = view
            E.Inspect()
        end
    end
    local navCache = {}
    local function questCounts()
        if navCache.doc ~= E.doc or navCache.sequence ~= E.changeSequence then
            local steps, rewardID = E.LinearSteps(E.doc)
            local reward = steps and E.doc.nodes[rewardID]
            navCache = {
                doc = E.doc,
                sequence = E.changeSequence,
                steps = steps and tostring(#steps) or "",
                rewards = reward and #(reward.effects or {}) > 0 and tostring(#reward.effects) or "",
            }
        end
        return navCache
    end
    local function checkState()
        local v = E.doc and E.validation
        if v and v.id ~= E.doc.id then
            v = nil
        end
        if v and v.sequence ~= E.changeSequence then
            return "check-circle", T.muted, Q.L("Changed since the check"), Q.L("Click to check again")
        elseif v and v.count > 0 then
            return "warning", T.yellow, Q.L("Problems: %s", v.count), Q.L("Show or hide the problem list")
        elseif v then
            return "check-circle", T.green, Q.L("No mistakes"), Q.L("Ready to publish")
        end
        return "check-circle", T.muted, Q.L("Not checked"), Q.L("Click to check")
    end
    E.issuesButton = Q.Button(statusBar, "", function()
        if not E.doc then
            return
        end
        if (E.issueCount or 0) > 0 then
            E.SetProblemsVisible(not E.problems:IsVisible())
        else
            request({ op = "validate", document = E.doc })
        end
    end)
    E.issuesButton:Dock(LEFT)
    E.issuesButton:DockMargin(0, 0, U(14), 0)
    E.issuesButton.Think = function(s)
        local _, _, title, hint = checkState()
        if s.checkTitle ~= title then
            s.checkTitle = title
            surface.SetFont("Talksmith_E_Small")
            s:SetWide(surface.GetTextSize(title) + U(40))
            Q.UI.SetTooltip(s, hint)
        end
    end
    E.issuesButton.Paint = function(s, w, h)
        local icon, color, title = checkState()
        if s:IsHovered() then
            draw.RoundedBox(4, 0, 0, w, h, T.card)
        end
        Q.UI.DrawIcon(icon, U(8), math.floor((h - U(16)) / 2), U(16), color)
        draw.SimpleText(title, "Talksmith_E_Small", U(31), h / 2, color, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
    end
    -- F3 is always in sight: it also works without the mouse.
    local peekText = Q.L("see the game")
    local peekHint = Q.Button(statusBar, "", function()
        E.SetPeek(true)
    end)
    peekHint:Dock(RIGHT)
    surface.SetFont("Talksmith_E_Small")
    peekHint:SetWide(surface.GetTextSize(peekText) + U(54))
    peekHint.Paint = function(s, w, h)
        local hovered = s:IsHovered()
        if hovered then
            draw.RoundedBox(4, 0, 0, w, h, T.card)
        end
        Q.DrawKey("F3", U(8), h / 2)
        draw.SimpleText(peekText, "Talksmith_E_Small", U(44), h / 2, hovered and T.text or T.muted, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
    end
    Q.UI.SetTooltip(peekHint, Q.L("Minimise the window and walk around the map. Press F3 again to come back"))
    E.status = vgui.Create("DLabel", statusBar)
    E.status:Dock(FILL)
    E.status:SetFont("Talksmith_E_Small")
    E.status:SetTextColor(T.dim)
    E.status:SetText("")

    -- Quest list, always at hand: search, create, examples and import.
    local side = vgui.Create("DPanel", root)
    side:Dock(LEFT)
    -- Keeps the divider clear: the list paints its own background.
    side:DockPadding(0, 0, 1, 0)
    side.Paint = function(_, w, h)
        surface.SetDrawColor(T.side)
        surface.DrawRect(0, 0, w, h)
        surface.SetDrawColor(T.line)
        surface.DrawRect(w - 1, 0, 1, h)
    end
    local sideHeader = vgui.Create("DPanel", side)
    sideHeader:Dock(TOP)
    sideHeader:SetTall(U(50))
    sideHeader:DockPadding(U(14), U(9), U(10), U(9))
    sideHeader.Paint = function(_, w, h)
        draw.SimpleText(Q.L("Quests"), "Talksmith_E_Head", U(14), h / 2, T.text, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
        surface.SetFont("Talksmith_E_Head")
        draw.SimpleText(tostring(#(E.catalog or {})), "Talksmith_E_Small", U(14) + surface.GetTextSize(Q.L("Quests")) + U(8), h / 2 + U(1), T.dim, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
    end
    surface.SetFont("Talksmith_E_Strong")
    local createButton = Q.Button(sideHeader, Q.L("Create"), new, surface.GetTextSize(Q.L("Create")) + 45 + U(8), { accent = true, icon = "plus" })
    createButton:Dock(RIGHT)
    Q.UI.SetTooltip(createButton, Q.L("New quest"))
    local searchRow = vgui.Create("DPanel", side)
    searchRow:Dock(TOP)
    searchRow:SetTall(U(42))
    searchRow:DockPadding(U(10), 0, U(10), U(8))
    searchRow.Paint = function() end
    local searchHost = vgui.Create("DPanel", searchRow)
    searchHost:Dock(FILL)
    searchHost:DockPadding(U(32), 0, U(8), 0)
    local search = vgui.Create("DTextEntry", searchHost)
    search:Dock(FILL)
    Q.UI.StyleEntry(search)
    Q.PaintCellEntry(search, Q.L("Search quests"))
    Q.PaintCell(searchHost, search)
    local searchPaint = searchHost.Paint
    searchHost.Paint = function(s, w, h)
        searchPaint(s, w, h)
        Q.UI.DrawIcon("magnifying-glass", U(10), math.floor((h - U(16)) / 2), U(16), T.muted)
    end
    local sideFooter = vgui.Create("DPanel", side)
    sideFooter:Dock(BOTTOM)
    sideFooter:SetTall(U(50))
    sideFooter:DockPadding(U(8), U(8), U(9), U(8))
    sideFooter.Paint = function(_, w)
        surface.SetDrawColor(T.line)
        surface.DrawRect(0, 0, w, 1)
    end
    local examplesOptions = { quiet = true, icon = "clipboard-text" }
    local examplesButton = Q.Button(sideFooter, Q.L("Examples"), function()
        E.OpenExamples()
    end, nil, examplesOptions)
    examplesButton:Dock(LEFT)
    Q.UI.SetTooltip(examplesButton, Q.L("Ready-made quests: open one, look inside and make it your own"))
    local importOptions = { quiet = true, icon = "download-simple" }
    local importButton = Q.Button(sideFooter, Q.L("Import"), openImport, nil, importOptions)
    importButton:Dock(FILL)
    Q.UI.SetTooltip(importButton, Q.L("Import from JSON"))
    sideFooter.PerformLayout = function(_, w)
        local half = math.floor((w - U(17)) / 2)
        examplesButton:SetWide(half)
        -- A narrow column has room for the words or for the icons, not both.
        surface.SetFont("Talksmith_E_Body")
        local words = math.max((surface.GetTextSize(Q.L("Examples"))), (surface.GetTextSize(Q.L("Import"))))
        local icons = words + 45 <= half
        examplesOptions.icon = icons and "clipboard-text" or nil
        importOptions.icon = icons and "download-simple" or nil
    end

    -- Workspace: page header, content and the problems drawer.
    local content = vgui.Create("DPanel", root)
    content:Dock(FILL)
    content.Paint = function() end
    -- Sections of the open quest.
    local tabs = vgui.Create("DPanel", content)
    tabs:Dock(TOP)
    tabs:SetTall(U(46))
    tabs:DockPadding(U(10), 0, U(16), 0)
    local tabItems = {}
    for _, section in ipairs({
        { "quest", Q.L("Main"), "pencil-simple" },
        { "objectives", Q.L("Goals"), "clipboard-text", "steps" },
        { "rewards", Q.L("Rewards"), "diamond-fill", "rewards" },
        { "map", Q.L("World and NPCs"), "user-focus" },
    }) do
        local view, badge = section[1], section[4]
        tabItems[#tabItems + 1] = Q.TabItem(tabs, section[2], section[3], go(view), function()
            local active = E.view == view or (view == "objectives" and E.view == "objective")
            return active, badge and E.doc and questCounts()[badge] or ""
        end)
    end
    tabs.Paint = function(_, w, h)
        surface.SetDrawColor(T.side)
        surface.DrawRect(0, 0, w, h)
        surface.SetDrawColor(T.line)
        surface.DrawRect(0, h - 1, w, 1)
        local x = U(24)
        for _, tab in ipairs(tabItems) do
            x = x + tab:GetWide()
        end
        if E.view ~= "objective" and w - x > U(160) then
            -- Little room: only the first part of the hint, or nothing; never a cut sentence.
            local hint = E.pageSubtitle or ""
            surface.SetFont("Talksmith_E_Small")
            if surface.GetTextSize(hint) > w - x - U(24) then
                hint = string.Explode(" · ", hint, false)[1]
            end
            if surface.GetTextSize(hint) <= w - x - U(24) then
                draw.SimpleText(hint, "Talksmith_E_Small", w - U(20), h / 2, T.dim, TEXT_ALIGN_RIGHT, TEXT_ALIGN_CENTER)
            end
        end
    end
    local pageHeader = vgui.Create("DPanel", content)
    pageHeader:Dock(TOP)
    pageHeader:SetTall(U(56))
    pageHeader:DockPadding(U(12), U(10), U(16), U(10))
    local back = Q.Button(pageHeader, "", function()
        E.CommitFields()
        E.view = E.view == "objective" and "objectives" or E.doc and "quest" or "library"
        E.Inspect()
    end, U(36), { quiet = true, icon = "caret-left" })
    back:Dock(LEFT)
    Q.UI.SetTooltip(back, Q.L("Back"))
    E.pageActions = vgui.Create("DPanel", pageHeader)
    E.pageActions:Dock(RIGHT)
    E.pageActions:SetWide(0)
    E.pageActions.Paint = function() end
    pageHeader.Paint = function(_, w, h)
        surface.SetDrawColor(T.side)
        surface.DrawRect(0, 0, w, h)
        surface.SetDrawColor(T.lineSoft)
        surface.DrawRect(0, h - 1, w, 1)
        local x = back:IsVisible() and U(58) or U(24)
        local title = E.pageTitle or ""
        draw.SimpleText(title, "Talksmith_E_Title", x, h / 2, T.text, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
        if E.pageSubtitle and E.pageSubtitle ~= "" then
            surface.SetFont("Talksmith_E_Title")
            local sx = x + surface.GetTextSize(title) + U(14)
            local limit = w - sx - E.pageActions:GetWide() - U(32)
            draw.SimpleText(Q.Fit(E.pageSubtitle, "Talksmith_E_Small", limit), "Talksmith_E_Small", sx, h / 2 + U(1), T.dim, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
        end
    end
    pageHeader.PerformLayout = function()
        local total = 0
        for _, child in ipairs(E.pageActions:GetChildren()) do
            if child:IsVisible() then
                total = total + child:GetWide() + U(6)
            end
        end
        if E.pageActions:GetWide() ~= total then
            E.pageActions:SetWide(total)
        end
    end
    E.problems = Q.Scroll(vgui.Create("DScrollPanel", content))
    E.problems:Dock(BOTTOM)
    E.problems:SetTall(0)
    E.problems:SetVisible(false)
    Q.PaintPanel(E.problems, Q.Theme.bar, true)
    E.SetProblemsVisible = function(visible)
        visible = visible and (E.issueCount or 0) > 0
        E.problems:SetTall(visible and math.min(E.issueCount * 62, 248) or 0)
        E.problems:SetVisible(visible)
        root:InvalidateLayout(true)
    end
    function E.problems:AddLine(message, path)
        local place = E.IssuePlace(path)
        local row = Q.Button(self, "", function()
            local id = path and path:match("^nodes%.([^.]+)")
            if id and E.doc and E.doc.nodes[id] then
                E.view = E.doc.nodes[id].type == "Reward" and "rewards" or "objective"
                E.activeStep = id
                E.Inspect()
            elseif path and (string.StartWith(path, "settings.") or string.StartWith(path, "meta")) then
                E.view = "quest"
                E.showAdvanced = true
                E.Inspect()
            end
        end)
        row:Dock(TOP)
        row:SetTall(62)
        row.Paint = function(_, w, h)
            surface.SetDrawColor(Q.Theme.card)
            surface.DrawRect(0, 0, w, h)
            surface.SetDrawColor(Q.Theme.line)
            surface.DrawOutlinedRect(0, 0, w, h, 1)
            draw.SimpleText(Q.Fit(place, "Talksmith_E_Tiny", w - 24), "Talksmith_E_Tiny", 12, 8, Q.Theme.muted)
        end
        local description = vgui.Create("DLabel", row)
        description:Dock(FILL)
        description:DockMargin(12, 24, 12, 4)
        description:SetText(message)
        description:SetFont("Talksmith_E_Small")
        description:SetTextColor(Q.Theme.yellow)
        description:SetWrap(true)
        description:SetMouseInputEnabled(false)
        Q.UI.SetTooltip(row, message .. " · " .. place)
        return row
    end
    E.list = Q.CardList(side)
    E.list:Dock(FILL)
    local addListRow = E.list.AddCard
    function E.list:AddCard(id, title, subtitle, tone, callback)
        local row = addListRow(self, id, title, subtitle, "", callback)
        local list = self
        local color = tone == "published" and T.green
            or (tone == "dirty" or tone == "local") and T.yellow
            or tone == "closed" and T.red
            or T.muted
        local function openMenu()
            local menu = Q.Menu()
            local function option(label, icon, fn, danger)
                Q.UI.AddMenuOption(menu, label, fn, { icon = icon, danger = danger })
            end
            option(Q.L("Open"), "folder-open", callback)
            option(Q.L("Copy this quest"), "copy", function()
                E.WithQuest(id, E.Duplicate)
            end)
            option(Q.L("Copy quest JSON"), "copy", function()
                E.WithQuest(id, E.CopyJSON)
            end)
            Q.UI.AddMenuSpacer(menu)
            option(Q.L("Delete"), "trash", function()
                E.DeleteQuest(id, title)
            end, true)
            menu:Open()
        end
        row:SetTall(U(54))
        row:DockMargin(U(8), 0, U(8), U(3))
        local more = Q.Button(row, "", openMenu, U(30), { quiet = true, icon = "dots-three" })
        more:Dock(RIGHT)
        more:DockMargin(0, U(12), U(6), U(12))
        Q.UI.SetTooltip(more, Q.L("Copy, export and delete"))
        local paintMore = more.Paint
        more.Paint = function(s, w, h)
            if s:IsHovered() or row:IsHovered() or list.ActiveID == id then
                paintMore(s, w, h)
            end
        end
        row.Paint = function(s, w, h)
            local active = list.ActiveID == id
            if active or s:IsHovered() or more:IsHovered() then
                draw.RoundedBox(4, 0, 0, w, h, active and T.accentSoft or T.card)
            end
            if active then
                draw.RoundedBox(1, 0, U(9), 3, h - U(18), T.blue)
            end
            local room = w - U(12) - U(42)
            draw.SimpleText(Q.Fit(title, "Talksmith_E_Body", room), "Talksmith_E_Body", U(12), U(18), T.text, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
            draw.RoundedBox(U(3), U(12), U(34), U(6), U(6), color)
            draw.SimpleText(Q.Fit(subtitle, "Talksmith_E_Tiny", room - U(12)), "Talksmith_E_Tiny", U(24), U(37), tone == "draft" and T.dim or color, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
        end
        row.DoRightClick = openMenu
        Q.UI.SetTooltip(row, title .. " · " .. id)
        return row
    end
    function E.RefreshList()
        E.list:Reset()
        E.list.ActiveID = E.doc and E.doc.id
        local query = Q.Lower(search:GetValue())
        local serverIDs = {}
        -- Cards are grouped by journal category; quests without one go last.
        local groups, order = {}, {}
        for _, entry in ipairs(E.catalog or {}) do
            serverIDs[entry.id] = true
            local category = E.doc and E.doc.id == entry.id and E.doc.settings.category or entry.category or ""
            if not groups[category] then
                groups[category] = {}
                order[#order + 1] = category
            end
            table.insert(groups[category], entry)
        end
        table.sort(order, function(a, b)
            if (a == "") ~= (b == "") then
                return b == ""
            end
            return Q.Lower(a) < Q.Lower(b)
        end)
        local grouped = #order > 1 or order[1] ~= nil and order[1] ~= ""
        local sorted = {}
        for _, category in ipairs(order) do
            local matching = {}
            for _, entry in ipairs(groups[category]) do
                local title = E.doc and E.doc.id == entry.id and E.doc.meta.title or entry.title
                if string.find(Q.Lower(entry.id .. " " .. title .. " " .. category), query, 1, true) then
                    matching[#matching + 1] = entry
                end
            end
            if grouped and #matching > 0 then
                sorted[#sorted + 1] = { header = category ~= "" and category or Q.L("No category"), count = #matching }
            end
            for _, entry in ipairs(matching) do
                sorted[#sorted + 1] = entry
            end
        end
        for _, entry in ipairs(sorted) do
            if entry.header then
                E.list:AddHeader(entry.header, entry.count)
            end
            local title = entry.header == nil and (E.doc and E.doc.id == entry.id and E.doc.meta.title or entry.title)
            if title then
                local pending = E.pendingLocal[entry.id] or file.Exists("talksmith_quests_drafts/" .. entry.id .. ".pending.txt", "DATA")
                local dirty = E.doc and E.doc.id == entry.id and E.dirty
                local closed = entry.closed
                if E.doc and E.doc.id == entry.id then
                    closed = E.doc.settings.closed == true
                end
                local warning = (E.questWarnings or {})[entry.id]
                local subtitle = warning or dirty and Q.L("There are unsaved changes")
                    or pending and Q.L("Local changes · save them")
                    or closed and Q.L("Closed for players")
                    or entry.published > 0 and (Q.L("Published · v%s", entry.published))
                    or Q.L("Draft")
                local tone = warning and "closed" or (dirty or pending) and "dirty" or closed and "closed" or entry.published > 0 and "published" or "draft"
                E.list:AddCard(entry.id, title, subtitle, tone, function()
                    E.OpenEntry(entry.id)
                end)
            end
        end
        E.localDocs = {}
        local localIDs = E.localDocs
        local names = file.Find("talksmith_quests_drafts/*.json", "DATA") or {}
        table.sort(names)
        for _, name in ipairs(names) do
            local id = name:match("^([a-z0-9_-]+)%.json$")
            if id and not serverIDs[id] then
                local localDoc = Q.Decode(file.Read("talksmith_quests_drafts/" .. name, "DATA") or "")
                if istable(localDoc) and localDoc.id == id and istable(localDoc.meta) and isstring(localDoc.meta.title) then
                    localIDs[id] = localDoc
                    if string.find(Q.Lower(id .. " " .. localDoc.meta.title), query, 1, true) then
                        E.list:AddCard(id, localDoc.meta.title, Q.L("On this computer · save it"), "local", function()
                            E.OpenEntry(id)
                        end)
                    end
                end
            end
        end
        if E.doc and not serverIDs[E.doc.id] and not localIDs[E.doc.id] and string.find(Q.Lower(E.doc.id .. " " .. E.doc.meta.title), query, 1, true) then
            local id = E.doc.id
            E.list:AddCard(id, E.doc.meta.title, Q.L("On this computer · save it"), "local", function()
                E.OpenEntry(id)
            end)
        end
        if #E.list.Items == 0 then
            local empty = vgui.Create("DLabel", E.list)
            empty:Dock(TOP)
            empty:DockMargin(U(16), U(16), U(16), 0)
            empty:SetFont("Talksmith_E_Small")
            empty:SetTextColor(T.dim)
            empty:SetWrap(true)
            empty:SetText(query ~= "" and Q.L("Nothing found") or Q.L("No quests yet. Press \"Create\" or open \"Examples\"."))
            fitLabel(empty)
        end
    end
    local refreshCatalog = E.RefreshList
    E.RefreshList = function(fromTop)
        local bar = E.list:GetVBar()
        local offset = fromTop ~= true and IsValid(bar) and bar:GetScroll() or 0
        for _, row in ipairs(E.list:GetCanvas():GetChildren()) do
            row:SetVisible(false)
        end
        refreshCatalog()
        settleLayout(E.list)
        if IsValid(bar) then
            bar:SetScroll(offset)
        end
    end
    search.OnChange = function()
        E.RefreshList(true)
    end
    -- Open a quest by ID: the current one, unsaved local edits, a draft that
    -- lives only on this computer, or the server copy.
    function E.OpenEntry(id)
        if E.doc and E.doc.id == id then
            E.CommitFields()
            E.view = "quest"
            E.Inspect()
            return
        end
        if E.doc and E.dirty then
            E.SaveLocal()
        end
        if (E.localDocs or {})[id] then
            load(E.localDocs[id])
            return
        end
        if E.pendingLocal[id] or file.Exists("talksmith_quests_drafts/" .. id .. ".pending.txt", "DATA") then
            local localDoc = Q.Decode(file.Read("talksmith_quests_drafts/" .. id .. ".json", "DATA") or "")
            if istable(localDoc) and localDoc.id == id and istable(localDoc.meta) then
                load(localDoc)
                changed()
                return
            end
        end
        request({ op = "load", id = id })
    end

    -- Editor form. Objective pages add a second column for events and routing.
    local form = vgui.Create("DPanel", content)
    form:Dock(FILL)
    Q.PaintPanel(form, Q.Theme.side)
    E.eventInspector = Q.Scroll(vgui.Create("DScrollPanel", form))
    E.eventInspector:Dock(RIGHT)
    E.eventInspector:SetWide(400)
    E.eventInspector:SetVisible(false)
    E.eventInspector:GetCanvas():DockPadding(U(20), U(16), U(20), U(24))
    E.eventInspector.Paint = function(_, w, h)
        surface.SetDrawColor(T.bar)
        surface.DrawRect(0, 0, w, h)
        surface.SetDrawColor(T.lineSoft)
        surface.DrawRect(0, 0, 1, h)
    end
    E.inspector = Q.Scroll(vgui.Create("DScrollPanel", form))
    E.inspector:Dock(FILL)
    E.inspector:GetCanvas():DockPadding(U(24), U(16), U(24), U(24))
    Q.PaintPanel(E.inspector, Q.Theme.side)
    local inspectorLayout = E.inspector.PerformLayout
    E.inspector.PerformLayout = function(self, w, h)
        local right = E.ContentRightPadding(self:GetWide())
        if self.ContentRight ~= right then
            self.ContentRight = right
            self:GetCanvas():DockPadding(U(24), U(16), right, U(24))
        end
        inspectorLayout(self, w, h)
    end
    form.PerformLayout = function(_, w)
        E.eventInspector:SetWide(math.Clamp(w * 0.4, 280, 560))
    end
    E.UpdateNavigation = function()
        if not E.doc and E.view ~= "server" then
            E.view = "library"
        end
        actions:SetVisible(questPage())
        tabs:SetVisible(questPage())
        E.issuesButton:SetVisible(E.doc ~= nil)
        pageHeader:SetVisible(E.view == "objective" or E.view == "server")
        root:InvalidateLayout(true)
    end
    root.PerformLayout = function(_, w)
        side:SetWide(math.Clamp(w * 0.17, U(220), U(300)))
        local icon = U(36)
        local fixed = brandWidth + U(230) + 3 * U(38) + U(40)
        local full, slim = 0, 0
        for _, item in ipairs(toolbarButtons) do
            full = full + item.width + U(6)
            slim = slim + icon + U(6)
        end
        local globals = 0
        for _, item in ipairs(globalButtons) do
            globals = globals + item.width + U(4)
        end
        if not questPage() then
            full, slim = 0, 0
        end
        local slimGlobals = w < fixed + full + globals
        local slimActions = w < fixed + full + #globalButtons * (icon + U(4))
        for _, item in ipairs(globalButtons) do
            item.panel:SetWide(slimGlobals and icon or item.width)
            item.panel:SetStyleLabel(slimGlobals and "" or item.label)
        end
        local total = U(16)
        for _, item in ipairs(toolbarButtons) do
            local width = (slimActions or item.label == "") and icon or item.width
            item.panel:SetWide(width)
            item.panel:SetStyleLabel(slimActions and "" or item.label)
            total = total + width + U(6)
        end
        actions:SetWide(total)
    end
    root.Think = function()
        -- First visit: the tutorial, once the console or game menu is closed.
        if not helpSeen:GetBool() and studioFrame() and not gui.IsGameUIVisible() then
            helpSeen:SetBool(true)
            E.OpenHelp()
        end
        if E.dirty and E.doc and CurTime() - (E.lastAutosave or 0) > 15 then
            E.lastAutosave = CurTime()
            E.SaveLocal()
        end
    end
    request({ op = "list" })
    E.CreateNew = new
    -- Without a quest only the settings page can stay open (language change).
    E.view = E.doc and (E.view or "quest") or E.view == "server" and "server" or "library"
    E.Inspect()
    return root
end

-- Long lists stay readable: forms and timelines stop at a comfortable width.
function E.ContentRightPadding(width)
    local limits = { server = 980, objectives = 900, rewards = 1180 }
    local limit = limits[E.view]
    return limit and math.max(Q.U(24), width - limit) or Q.U(24)
end

-- payload goes to the server; without one, onPick(picked) runs here and
-- onReturn after the Studio is back.
function E.BeginWorldAim(payload, target, label, onPick, onReturn)
    E.worldAim = { payload = payload, target = target, label = label, released = false, onPick = onPick, onReturn = onReturn }
    Q.Studio.Close()
end

hook.Add("Think", "TalksmithQuests.WorldAim", function()
    local aim = E.worldAim
    if not aim then
        return
    end
    if gui.IsGameUIVisible() or input.IsKeyDown(KEY_ESCAPE) or input.IsMouseDown(MOUSE_RIGHT) then
        E.worldAim = nil
        E.worldAimBlockUntil = CurTime() + 0.35
        if not gui.IsGameUIVisible() then
            timer.Simple(0.2, function()
                if C.EditorAuthorized then
                    Q.Studio.Open("quests")
                    if aim.onPick then
                        aim.onPick(false)
                        aim.onReturn()
                    end
                end
            end)
        elseif aim.onPick then
            -- Esc opened the game menu: the window returns after it closes.
            local function back()
                if gui.IsGameUIVisible() then
                    timer.Simple(0.3, back)
                elseif C.EditorAuthorized then
                    Q.Studio.Open("quests")
                    aim.onPick(false)
                    aim.onReturn()
                end
            end
            timer.Simple(0.3, back)
        end
        return
    end
    if not aim.released then
        if not input.IsMouseDown(MOUSE_LEFT) then
            aim.released = true
        end
        return
    end
    if input.IsMouseDown(MOUSE_LEFT) then
        E.worldAim = nil
        E.worldAimBlockUntil = CurTime() + 0.35
        if aim.target then
            E.captureTarget = aim.target
        end
        if aim.onPick then
            aim.onPick(true)
        elseif aim.payload.op == "place" and aim.payload.kind == "giver" and E.doc and (E.doc.settings.offer or "") == "" then
            E.pendingOffer = { id = aim.payload.id, quest = E.doc.id }
        end
        if aim.payload then
            request(aim.payload)
        end
        timer.Simple(0.25, function()
            if C.EditorAuthorized then
                Q.Studio.Open("quests")
                if aim.onReturn then
                    aim.onReturn()
                end
            end
        end)
    end
end)

hook.Add("PlayerBindPress", "TalksmithQuests.WorldAimBlockFire", function(_, bind)
    if (E.worldAim or CurTime() < (E.worldAimBlockUntil or 0)) and string.StartWith(bind, "+attack") then
        return true
    end
end)

hook.Add("CreateMove", "TalksmithQuests.WorldAimBlockAttack", function(cmd)
    if E.worldAim or CurTime() < (E.worldAimBlockUntil or 0) then
        cmd:RemoveKey(IN_ATTACK)
        cmd:RemoveKey(IN_ATTACK2)
    end
end)

hook.Add("HUDPaint", "TalksmithQuests.WorldAimHint", function()
    local aim = E.worldAim
    if not aim then
        return
    end
    local T = Q.Theme
    local u = math.Clamp(ScrH() / 1080, 0.85, 1.7)
    local actions = { { key = Q.L("LMB"), label = Q.L("Choose") }, { key = Q.L("RMB / Esc"), label = Q.L("Cancel") } }
    local actionsWidth = 0
    for _, action in ipairs(actions) do
        surface.SetFont("Talksmith_E_Tiny")
        action.keyWidth = surface.GetTextSize(action.key) + 12 * u
        surface.SetFont("Talksmith_HUD_Notice")
        action.width = action.keyWidth + 7 * u + surface.GetTextSize(action.label)
        actionsWidth = actionsWidth + action.width
    end
    actionsWidth = actionsWidth + 20 * u
    surface.SetFont("Talksmith_E_Head")
    local w = math.min(ScrW() - 32, math.max(surface.GetTextSize(aim.label or Q.L("Choose an object")) + 56 * u, actionsWidth + 28 * u))
    local x = (ScrW() - w) / 2
    local y = ScrH() * 0.12
    draw.RoundedBox(7 * u, x, y, w, 78 * u, Color(T.canvas.r, T.canvas.g, T.canvas.b, 205))
    Q.UI.DrawIcon("crosshair", x + 14 * u, y + 15 * u, 20 * u, T.blue)
    draw.SimpleText(Q.Fit(aim.label or Q.L("Choose an object"), "Talksmith_E_Head", w - 56 * u), "Talksmith_E_Head", x + 42 * u, y + 15 * u, T.text)
    local cursor = x + (w - actionsWidth) / 2
    for _, action in ipairs(actions) do
        draw.RoundedBox(4 * u, cursor, y + 44 * u, action.keyWidth, 22 * u, T.card)
        draw.SimpleText(action.key, "Talksmith_E_Tiny", cursor + action.keyWidth / 2, y + 55 * u, T.text, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
        draw.SimpleText(action.label, "Talksmith_HUD_Notice", cursor + action.keyWidth + 7 * u, y + 55 * u, T.muted, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
        cursor = cursor + action.width + 20 * u
    end
end)

-- F3 "peek": while the quest Studio is open, F3 fades it to ~20% opacity and
-- returns mouse and keyboard to the game; F3 again restores the editor.
-- With Studio closed, F3 keeps whatever it is bound to.
local PEEK_ALPHA = 51
E.peek = false

function studioFrame()
    local studio = Q.Studio
    local frame = studio and studio.Frame
    if IsValid(frame) and frame:IsVisible() and studio.Active == "quests" then
        return frame
    end
end

local function setPeekInput(frame, enabled)
    frame:SetMouseInputEnabled(enabled)
    frame:SetKeyboardInputEnabled(enabled)
    if IsValid(Q.UI.Frame) then
        Q.UI.Frame:SetMouseInputEnabled(enabled)
        Q.UI.Frame:SetKeyboardInputEnabled(enabled)
    end
end

function E.SetPeek(on)
    local frame = studioFrame()
    if not frame then
        E.peek = false
        Q.UI.Peek = false
        return
    end
    if on then
        if IsValid(Q.UI.GetActiveModalPanel()) then
            notification.AddLegacy(Q.L("Close the open window to see the game"), NOTIFY_HINT, 3)
            return
        end
        Q.UI.ClosePopupMenu()
        E.CommitFields()
        E.peek = true
        Q.UI.Peek = true
        frame:SetAlpha(PEEK_ALPHA)
        setPeekInput(frame, false)
        local focus = vgui.GetKeyboardFocus()
        if IsValid(focus) then
            focus:KillFocus()
        end
    else
        E.peek = false
        Q.UI.Peek = false
        frame:SetAlpha(255)
        setPeekInput(frame, true)
        frame:MakePopup()
    end
end

-- Editor shortcuts. Typing a name must not be undone by Ctrl+Z, so undo and
-- redo wait until no text field is focused.
local function typing()
    local focus = vgui.GetKeyboardFocus()
    return IsValid(focus) and focus:GetClassName() == "TextEntry"
end
local shortcuts = {
    { key = KEY_F1, run = function() E.OpenHelp() end },
    { key = KEY_S, ctrl = true, run = function()
        if E.doc and E.dirty or typing() then
            E.Save()
        end
    end },
    { key = KEY_Z, ctrl = true, run = function()
        if not typing() then
            restore(E.history, E.future)
        end
    end },
    { key = KEY_Y, ctrl = true, run = function()
        if not typing() then
            restore(E.future, E.history)
        end
    end },
}
hook.Add("Think", "TalksmithQuests.Shortcuts", function()
    local ready = studioFrame() and not E.peek and not gui.IsGameUIVisible() and not gui.IsConsoleVisible() and not IsValid(Q.UI.GetActiveModalPanel())
    local ctrl = input.IsKeyDown(KEY_LCONTROL) or input.IsKeyDown(KEY_RCONTROL)
    for _, shortcut in ipairs(shortcuts) do
        local down = input.IsKeyDown(shortcut.key)
        if down and not shortcut.down and ready and ctrl == (shortcut.ctrl == true) then
            shortcut.run()
        end
        shortcut.down = down
    end
end)

local f3WasDown = false
hook.Add("Think", "TalksmithQuests.Peek", function()
    if E.peek and not studioFrame() then
        -- Studio was closed while peeking: the next open starts opaque.
        E.peek = false
        Q.UI.Peek = false
        local frame = Q.Studio and Q.Studio.Frame
        if IsValid(frame) then
            frame:SetAlpha(255)
        end
    end
    local down = input.IsKeyDown(KEY_F3)
    if down and not f3WasDown and studioFrame() and not gui.IsGameUIVisible() and not gui.IsConsoleVisible() then
        local ply = LocalPlayer()
        if not (IsValid(ply) and ply:IsTyping()) then
            E.SetPeek(not E.peek)
        end
    end
    f3WasDown = down
end)

-- While Studio is open, F3 belongs to the editor (default bind: gm_showspare1).
hook.Add("PlayerBindPress", "TalksmithQuests.PeekBind", function(_, bind, pressed, code)
    if not pressed or not studioFrame() then
        return
    end
    if code == KEY_F3 or string.find(bind or "", "gm_showspare1", 1, true) or code == KEY_F1 and not E.peek then
        return true
    end
end)

hook.Add("HUDPaint", "TalksmithQuests.PeekHint", function()
    if not E.peek or not studioFrame() then
        return
    end
    local T = Q.Theme
    local u = math.Clamp(ScrH() / 1080, 0.85, 1.7)
    local title, key, action = Q.L("Viewing the game"), "F3", Q.L("back to the editor")
    surface.SetFont("Talksmith_E_Head")
    local titleWidth = surface.GetTextSize(title)
    surface.SetFont("Talksmith_E_Tiny")
    local keyWidth = surface.GetTextSize(key) + 14 * u
    surface.SetFont("Talksmith_HUD_Notice")
    local actionWidth = surface.GetTextSize(action)
    local w = 14 * u + 20 * u + 10 * u + titleWidth + 18 * u + keyWidth + 8 * u + actionWidth + 16 * u
    local h = 42 * u
    local x, y = (ScrW() - w) / 2, 24 * u
    draw.RoundedBox(7 * u, x, y, w, h, Color(T.canvas.r, T.canvas.g, T.canvas.b, 215))
    Q.UI.DrawIcon("magnifying-glass", x + 14 * u, y + (h - 20 * u) / 2, 20 * u, T.blue)
    local cursor = x + 44 * u
    draw.SimpleText(title, "Talksmith_E_Head", cursor, y + h / 2, T.text, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
    cursor = cursor + titleWidth + 18 * u
    draw.RoundedBox(4 * u, cursor, y + (h - 22 * u) / 2, keyWidth, 22 * u, T.card)
    draw.SimpleText(key, "Talksmith_E_Tiny", cursor + keyWidth / 2, y + h / 2, T.text, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
    draw.SimpleText(action, "Talksmith_HUD_Notice", cursor + keyWidth + 8 * u, y + h / 2, T.muted, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
end)

local objectiveIcons = {
    collect = "hud-package",
    deliver = "hud-package",
    talk = "hud-chat-circle",
    dialogue = "hud-chat-circle",
    reach = "hud-map-pin",
    enter = "hud-arrow-square-in",
    leave = "hud-sign-out",
    stay = "hud-timer",
    timer = "hud-timer",
    kill = "crosshair",
    kill_player = "crosshair",
    destroy = "crosshair",
    protect = "flag",
    escort = "hud-map-pin",
    vehicle = "hud-arrow-square-in",
    use = "hud-hand",
    event = "flag",
}
local effectIcons = {
    notice = "hud-chat-circle",
    music = "play",
    stop_music = "stop",
    camera = "magnifying-glass",
    stop_camera = "stop",
    health = "plus",
    armor = "plus",
    set_health = "sliders-horizontal",
    set_armor = "sliders-horizontal",
    teleport = "hud-arrow-fat-right",
    respawn_point = "hud-map-pin",
    track_player = "user-focus",
    untrack_player = "user-minus",
    weapon = "crosshair-simple",
    ammo = "crosshair-simple",
    remove_weapon = "minus",
    strip_weapons = "minus",
    restore_weapons = "arrow-counter-clockwise",
    spawn = "hud-package",
    spawn_npc = "user-plus",
    spawn_entity = "hud-package",
    reward_entity = "hud-package",
    spawn_vehicle = "hud-arrow-square-in",
    move_npc = "hud-arrow-fat-right",
    npc_relationship = "user-focus",
    cleanup = "trash",
    remove_entities = "trash",
    remove_vehicle = "trash",
    add_time = "hud-timer",
    manage_time = "hud-timer",
    set_variable = "sliders-horizontal",
    console_command = "gear-six",
    money = "diamond-fill",
    take_money = "diamond-fill",
    give_item = "hud-package",
    take_item = "hud-package",
    quest_event = "flag",
}
local objectiveGroups = Q.Localize({
    { "Movement", { "reach", "enter", "leave", "stay", "escort", "vehicle" } },
    { "Talking", { "talk", "dialogue" } },
    { "Items", { "collect", "deliver", "use" } },
    { "Combat", { "kill", "kill_player", "destroy", "protect" } },
    { "Other", { "timer", "event" } },
})
local actionGroups = Q.Localize({
    { "Messages and effects", { "notice", "music", "stop_music", "camera", "stop_camera" } },
    { "Player", { "money", "take_money", "give_item", "take_item", "health", "armor", "set_health", "set_armor", "teleport", "respawn_point", "track_player", "untrack_player" } },
    { "Weapon", { "weapon", "ammo", "remove_weapon", "strip_weapons", "restore_weapons" } },
    { "World and NPCs", { "spawn", "spawn_npc", "spawn_entity", "spawn_vehicle", "move_npc", "npc_relationship", "cleanup", "remove_entities", "remove_vehicle", "reward_entity" } },
    { "Quest logic", { "add_time", "manage_time", "set_variable", "quest_event", "console_command" } },
})

-- Helix items are offered only where they exist, or where a quest has them.
local function offered(definition, current)
    return current or not definition or definition.requires ~= "items" or Q.ItemsSupported()
end

local function menuOption(menu, label, callback, icon)
    local option = menu:AddOption(label, callback)
    if option and icon and Q.UI.StyleMenuOption then
        Q.UI.StyleMenuOption(option, { label = label, icon = icon })
    end
    return option
end

-- Long catalogs open as grouped columns. Registered ids missing from the
-- groups (third-party providers) are listed under "Other".
local function groupedMenu(registry, groups, pick)
    local menu = Q.Menu()
    local seen, list, count = {}, {}, 0
    for _, group in ipairs(groups) do
        local ids = {}
        for _, id in ipairs(group[2]) do
            if registry[id] and not seen[id] then
                seen[id] = true
                if offered(Q.FeatureActions[id]) then
                    ids[#ids + 1] = id
                end
            end
        end
        list[#list + 1] = { group[1], ids }
        count = count + #ids
    end
    local rest = {}
    for _, id in ipairs(Q.SortedKeys(registry)) do
        if not seen[id] then
            rest[#rest + 1] = id
        end
    end
    list[#list + 1] = { Q.L("Other"), rest }
    count = count + #rest
    if count > 12 and menu.SetColumns then
        menu:SetColumns(Q.U(290), 3)
    end
    for _, group in ipairs(list) do
        if #group[2] > 0 then
            if count > 8 and menu.AddHeader then
                menu:AddHeader(group[1])
            end
            for _, id in ipairs(group[2]) do
                menuOption(menu, displayNames[id] or id, function()
                    pick(id)
                end, effectIcons[id] or objectiveIcons[id])
            end
        end
    end
    menu:Open()
    return menu
end

-- Selecting one of these values changes which fields are shown.
local rebuildKeys = { type = true, mode = true, id = true, class = true, source = true }

-- What the server does while the author has not touched these settings.
local impliedValues = { outside = "reset", death = "keep", team_change = "keep" }

local function groupOrder(groups)
    local order = {}
    for _, group in ipairs(groups) do
        for _, id in ipairs(group[2]) do
            order[#order + 1] = id
        end
    end
    return order
end

local function effectSummary(effect)
    local p = effect.params or {}
    if effect.id == "money" and p.amount then
        return Q.L("Amount: %s", Q.FormatMoney(p.amount))
    end
    if effect.id == "quest_event" then
        return Q.L("Event: %s", tostring(p.event or ""))
    end
    if effect.id == "take_money" and p.amount then
        return Q.L("Amount: %s", Q.FormatMoney(p.amount))
    end
    if (effect.id == "give_item" or effect.id == "take_item") and (p.item or "") ~= "" then
        return Q.GameItemName(p.item) .. " ×" .. tostring(p.amount or 1)
    end
    if effect.id == "reward_entity" then
        return Q.RewardEntityName(p) .. ((p.count or 1) > 1 and " ×" .. p.count or "")
    end
    local value = p.amount and (Q.L("Count: %s", p.amount)) or p.class or p.text or p.command
    return value and tostring(value) or Q.L("Click to set up")
end

local function buildInspector()
    if not IsValid(E.inspector) then
        return
    end
    local U = Q.U
    if E.UpdateNavigation then
        E.UpdateNavigation()
    end
    local canvas = E.inspector:GetCanvas()
    canvas:DockPadding(U(24), U(16), E.ContentRightPadding(E.inspector:GetWide()), U(24))
    E.commitFields = {}
    clearForm(E.inspector)
    E.npcSettingsScroll = nil
    clearForm(E.eventInspector)
    E.eventInspector:SetVisible(E.view == "objective")
    E.eventInspector:GetParent():InvalidateLayout(true)
    for _, child in ipairs(E.pageActions:GetChildren()) do
        child:SetVisible(false)
    end
    E.pageActions:Clear()
    local pageTitles = {
        library = { Q.L("Quests"), "" },
        quest = { Q.L("Main"), Q.L("Title, where to take it, rules") },
        objectives = { Q.L("Goals"), Q.L("The player does the steps from top to bottom") },
        objective = { Q.L("Step"), "" },
        rewards = { Q.L("Rewards"), Q.L("Given when the quest is completed · not given in a test run") },
        map = { Q.L("World and NPCs"), Q.L("Quest NPC and quest board") },
        server = { Q.L("Settings"), Q.L("Language, display, access rights and actions") },
    }
    if pageTitles[E.view] then
        E.pageTitle, E.pageSubtitle = pageTitles[E.view][1], pageTitles[E.view][2]
    end
    local panel = E.inspector
    local formContext = {
        record = snapshot,
        change = changed,
        refresh = function()
            E.Inspect()
        end,
    }
    local function pageAction(icon, tooltip, fn, options)
        options = options or { quiet = true }
        options.icon = icon
        local b = Q.Button(E.pageActions, "", fn, U(36), options)
        b:Dock(RIGHT)
        b:DockMargin(U(6), 0, 0, 0)
        Q.UI.SetTooltip(b, tooltip)
        return b
    end
    local function cardGrid(parent, entries, minWidth, height)
        height = height or U(72)
        local gap = U(10)
        local grid = vgui.Create("DPanel", parent)
        grid:Dock(TOP)
        grid:DockMargin(0, U(4), 0, U(16))
        grid:SetTall(height)
        grid.Paint = function() end
        local cards = {}
        for _, entry in ipairs(entries) do
            local card = Q.Button(grid, entry.label or entry.title, entry.click)
            Q.PaintCard(card, entry)
            if entry.tooltip then
                Q.UI.SetTooltip(card, entry.tooltip)
            end
            cards[#cards + 1] = card
        end
        grid.PerformLayout = function(self, w)
            local columns = math.max(1, math.floor((w + gap) / ((minWidth or U(290)) + gap)))
            local width = (w - (columns - 1) * gap) / columns
            for index, card in ipairs(cards) do
                card:SetPos((index - 1) % columns * (width + gap), math.floor((index - 1) / columns) * (height + gap))
                card:SetSize(width, height)
            end
            local total = math.max(0, math.ceil(#cards / columns) * (height + gap) - gap)
            if self:GetTall() ~= total then
                self:SetTall(total)
            end
        end
        return grid
    end
    -- Ordered steps as a timeline: numbers on a rail, one card per step.
    local function stepList(entries)
        local rows = {}
        for index, entry in ipairs(entries) do
            entry.first = index == 1
            entry.last = index == #entries
            local row = Q.Button(panel, entry.label or entry.title, entry.click)
            row:Dock(TOP)
            row:SetTall(U(74))
            Q.PaintStep(row, entry)
            if entry.tooltip then
                Q.UI.SetTooltip(row, entry.tooltip)
            end
            rows[index] = row
        end
        return rows
    end
    -- Full-width action cell; accent buttons keep their natural width.
    local function compactButton(text, fn, options)
        options = options or {}
        local row = vgui.Create("DPanel", panel)
        row:Dock(TOP)
        row:SetTall(U(44))
        row:DockMargin(0, U(2), 0, U(8))
        row.Paint = function() end
        if not options.accent then
            options.alignLeft = true
            options.iconRight = options.iconRight or "caret-right"
        end
        local b = Q.Button(row, text, fn, 320, options)
        b:Dock(options.accent and LEFT or FILL)
        if options.accent then
            row.PerformLayout = function(_, w)
                surface.SetFont("Talksmith_E_Body")
                b:SetWide(math.min(w, math.max(U(200), surface.GetTextSize(text) + U(56))))
            end
        end
        return b
    end
    local function heading(text, isField)
        local l = vgui.Create("DLabel", panel)
        l:Dock(TOP)
        l:SetText(text)
        l:SetMouseInputEnabled(false)
        if isField then
            l:SetTall(U(22))
            l:DockMargin(0, U(6), 0, U(4))
            l:SetFont("Talksmith_E_Small")
            l:SetTextColor(Q.Theme.muted)
        else
            l:SetTall(U(28))
            l:DockMargin(0, U(12), 0, U(8))
            l:SetFont("Talksmith_E_Head")
            l:SetTextColor(Q.Theme.text)
            Q.PaintSection(l)
        end
        return l
    end
    local function info(text)
        local l = vgui.Create("DLabel", panel)
        l:Dock(TOP)
        l:SetTall(U(20))
        l:DockMargin(0, 0, 0, U(10))
        l:SetText(text)
        l:SetFont("Talksmith_E_Small")
        l:SetTextColor(Q.Theme.dim)
        l:SetWrap(true)
        fitLabel(l)
        return l
    end
    -- Every input is a cell: caption inside the box, hint shown while empty.
    local function field(label, object, key, kind, options, hint)
        local recordChange, markChange, refresh = formContext.record, formContext.change, formContext.refresh
        local host = vgui.Create("DPanel", panel)
        host:Dock(TOP)
        host:DockMargin(0, 0, 0, U(8))
        host:SetTall(kind == "multiline" and U(124) or U(58))
        host.Paint = function() end
        local tooltip = hint and (label .. " · " .. hint) or label
        if kind == "bool" then
            local b = Q.UI.Check(host, {
                value = object[key] == true,
                label = label,
                switch = true,
                inset = U(14),
                onChange = function(v)
                    recordChange()
                    object[key] = v
                    markChange()
                    if key == "auto_complete" or key == "closed" then
                        refresh()
                    end
                end,
            })
            b:Dock(FILL)
            Q.PaintCell(host, b)
            Q.UI.SetTooltip(b, tooltip)
            return b
        end
        local caption = vgui.Create("DLabel", host)
        caption:Dock(TOP)
        caption:DockMargin(U(12), U(7), U(12), 0)
        caption:SetTall(U(16))
        caption:SetText(label)
        caption:SetFont("Talksmith_E_Tiny")
        caption:SetTextColor(Q.Theme.muted)
        caption:SetMouseInputEnabled(false)
        Q.UI.SetTooltip(host, tooltip)
        if options then
            local b = vgui.Create("DComboBox", host)
            b:Dock(FILL)
            -- Text controls draw their text 3 px inside: line it up with the caption.
            b:DockMargin(U(12) - 3, 0, U(6), U(3))
            -- An untouched setting shows what the server will do; a value that
            -- has to be chosen says so instead of staying blank.
            local current = object[key]
            if current == nil and impliedValues[key] and Q.InList(impliedValues[key], options) then
                current = impliedValues[key]
            end
            b:SetValue((current == nil or current == "") and Q.L("Choose…") or displayNames[current] or tostring(current))
            b:SetSortItems(false)
            Q.UI.StyleCombo(b)
            Q.PaintCellCombo(b)
            Q.PaintCell(host, b)
            for _, v in ipairs(options) do
                b:AddChoice(displayNames[v] or v, v, false, objectiveIcons[v] or effectIcons[v])
            end
            host.OnMousePressed = function()
                b:DoClick()
            end
            b.OnSelect = function(_, _, v, data)
                recordChange()
                object[key] = data or v
                markChange()
                if formContext.commit or rebuildKeys[key] then
                    refresh()
                end
            end
            return b
        end
        local b = vgui.Create("DTextEntry", host)
        b:Dock(FILL)
        b:DockMargin(U(12) - 3, 0, U(12), kind == "multiline" and U(5) or U(3))
        b:SetMultiline(kind == "multiline")
        b:SetText(tostring(object[key] or ""))
        Q.UI.StyleEntry(b)
        Q.PaintCellEntry(b, hint)
        Q.PaintCell(host, b)
        host.OnMousePressed = function()
            b:RequestFocus()
        end
        local function commit()
            local raw = b:GetValue()
            local value = raw
            if kind == "number" then
                raw = string.Trim(raw)
                if raw == "" then
                    if key == "timeout" or key == "turnin_choice" or key == "choice" then
                        value = nil
                    elseif key == "time_limit" or key == "cooldown" or key == "pickup_time" then
                        value = 0
                    else
                        notification.AddLegacy(Q.L("Enter a number: %s", label), NOTIFY_ERROR, 4)
                        b:SetText(tostring(object[key] or ""))
                        return
                    end
                else
                    value = tonumber(raw)
                    if not value then
                        notification.AddLegacy(Q.L("Enter a number: %s", label), NOTIFY_ERROR, 4)
                        b:SetText(tostring(object[key] or ""))
                        return
                    end
                end
            end
            if value ~= object[key] then
                recordChange()
                object[key] = value
                markChange()
                if E.doc and object == E.doc.meta and key == "title" then
                    E.RefreshList()
                end
            end
        end
        if E.doc and object == E.doc.meta or formContext.record == snapshot or formContext.commit then
            E.commitFields = E.commitFields or {}
            local fields = formContext.commits or E.commitFields
            fields[#fields + 1] = { panel = b, commit = commit }
        end
        b.OnEnter = commit
        b.OnLoseFocus = commit
        -- Apply valid spatial edits immediately; incomplete input stays in the entry.
        if kind == "number" and object.map and Q.InList(key, { "radius", "x", "y", "z" }) then
            b.OnChange = function()
                local value = tonumber(b:GetValue())
                local low, high = key == "radius" and 8 or -32768, key == "radius" and 8192 or 32768
                if Q.IsFinite(value) and value >= low and value <= high then
                    commit()
                end
            end
        end
        return b
    end
    local function switchRow(label, value, onChange)
        local row = vgui.Create("DPanel", panel)
        row:Dock(TOP)
        row:SetTall(U(58))
        row:DockMargin(0, 0, 0, U(8))
        local check = Q.UI.Check(row, { value = value, label = label, switch = true, inset = U(14), onChange = onChange })
        check:Dock(FILL)
        Q.PaintCell(row, check)
        Q.UI.SetTooltip(check, label)
        return check
    end
    -- Text field with a dropdown of known values (NPCs, dialogues, replies).
    -- items() returns { header = "..." } or { label, value, icon } entries.
    local function pickerField(label, object, key, kind, hint, items)
        local recordChange, markChange, refresh = formContext.record, formContext.change, formContext.refresh
        local entry = field(label, object, key, kind, nil, hint)
        local host = entry:GetParent()
        local pick = Q.Button(host, "", function()
            E.CommitFields()
            local menu = Q.UI.CreateMenu and Q.UI.CreateMenu(math.max(U(340), host:GetWide())) or Q.Menu()
            local count = 0
            for _, item in ipairs(items()) do
                if item.header then
                    if menu.AddHeader then
                        menu:AddHeader(item.header)
                    end
                else
                    count = count + 1
                    menuOption(menu, item.label, function()
                        recordChange()
                        object[key] = item.value
                        if IsValid(entry) and entry.SetText then
                            entry:SetText(tostring(item.value))
                        end
                        markChange()
                        refresh()
                    end, object[key] == item.value and "check" or item.icon)
                end
            end
            if count == 0 then
                local empty = menu:AddOption(type(items) == "table" and items.empty or Q.L("The list is empty"))
                if empty and empty.SetEnabled then
                    empty:SetEnabled(false)
                end
            end
            if host.LocalToScreen then
                local x, y = host:LocalToScreen(0, host:GetTall() + 2)
                menu:Open(x, y)
            else
                menu:Open()
            end
        end, U(30), { quiet = true, icon = "caret-down" })
        pick:Dock(RIGHT)
        pick:DockMargin(0, 0, 0, U(3))
        Q.UI.SetTooltip(pick, Q.L("Choose from the list"))
        return entry
    end
    local references = E.references or {}
    -- Lists of the gamemode: items, jobs or factions, teams.
    local pickers = {
        item = function()
            local list = {}
            if not Q.ItemsSupported() then
                list[1] = { header = Q.L("Inventory items need Helix") }
            end
            for _, id in ipairs(Q.SortedKeys(Q.ItemsSupported() and ix.item.list or {})) do
                local category = ix.item.list[id].category
                list[#list + 1] = { value = id, label = Q.GameItemName(id) .. "  ·  " .. id .. (isstring(category) and ("  ·  " .. category) or ""), icon = "hud-package" }
            end
            return list
        end,
        job = function()
            local list = { empty = Q.L("No jobs were found on the server") }
            for _, job in ipairs(references.jobs or {}) do
                list[#list + 1] = { value = job.command or job.name, label = job.name .. (job.kind == "class" and ("  ·  " .. Q.L("class")) or ""), icon = "user-focus" }
            end
            return list
        end,
        team = function()
            local list = { { value = -1, label = Q.L("Any team"), icon = "user-focus" } }
            for _, job in ipairs(references.jobs or {}) do
                if job.team then
                    list[#list + 1] = { value = job.team, label = job.name .. "  ·  " .. job.team, icon = "user-focus" }
                end
            end
            return list
        end,
    }
    local function specField(spec, object, key)
        local kind = spec.type == "boolean" and "bool" or (spec.type == "number" or spec.type == "integer") and "number" or nil
        if spec.picker and pickers[spec.picker] then
            return pickerField(spec.label or key, object, key, kind, nil, pickers[spec.picker])
        end
        return field(spec.label or key, object, key, kind, spec.options)
    end
    -- NPC references: quest NPCs and TalkSmith Dialogue Actors on this map.
    local function npcItems(actorsOnly, withBoards)
        return function()
            local list = {}
            if not actorsOnly then
                list[#list + 1] = { header = Q.L("Quest NPCs") }
                for _, giver in ipairs(references.givers or {}) do
                    list[#list + 1] = { label = giver.name ~= "" and (giver.name .. "  ·  " .. giver.id) or giver.id, value = giver.id, icon = "user-focus" }
                end
            end
            if withBoards and #(references.boards or {}) > 0 then
                list[#list + 1] = { header = Q.L("Quest boards") }
                for _, board in ipairs(references.boards) do
                    list[#list + 1] = { label = board.name ~= "" and (board.name .. "  ·  " .. board.id) or board.id, value = board.id, icon = "clipboard-text" }
                end
            end
            list[#list + 1] = { header = Q.L("TalkSmith dialogue Actors") }
            for _, actor in ipairs(references.actors or {}) do
                local name = actor.name ~= "" and actor.name or actor.dialogue
                list[#list + 1] = { label = Q.L("%s  ·  dialogue %s", name, actor.dialogue), value = actor.id, icon = "hud-chat-circle" }
            end
            return list
        end
    end
    local function dialogueItems()
        return function()
            local list = {}
            for _, id in ipairs(references.dialogues or {}) do
                local title = (references.dialogue_titles or {})[id] or id
                list[#list + 1] = { label = title ~= id and (title .. "  ·  " .. id) or id, value = id, icon = "hud-chat-circle" }
            end
            return list
        end
    end
    -- Replies and answers are fetched once per dialogue (op "dialogue_nodes").
    local function dialogueNodes(dialogue)
        E.dialogueNodes = E.dialogueNodes or {}
        E.dialogueNodesRequested = E.dialogueNodesRequested or {}
        if Q.SafeID(dialogue or "") and not E.dialogueNodes[dialogue] and not E.dialogueNodesRequested[dialogue] then
            E.dialogueNodesRequested[dialogue] = true
            request({ op = "dialogue_nodes", id = dialogue })
        end
        return E.dialogueNodes[dialogue]
    end
    local function nodeItems(object, dialogueKey)
        local items = { empty = Q.L("Choose a dialogue first") }
        return setmetatable(items, {
            __call = function()
                local list = {}
                local known = dialogueNodes(object[dialogueKey])
                for _, node in ipairs(known and known.nodes or {}) do
                    local text = node.text ~= "" and node.text or Q.L("(no text)")
                    list[#list + 1] = { label = node.id .. "  ·  " .. text, value = node.id, icon = node.id == known.start and "play" or "clipboard-text" }
                end
                return list
            end,
        })
    end
    local function answerItems(object, dialogueKey, nodeKey)
        local items = { empty = Q.L("Choose a line first") }
        return setmetatable(items, {
            __call = function()
                local list = { { label = Q.L("Any answer"), value = 0, icon = "dots-three" } }
                local known = dialogueNodes(object[dialogueKey])
                for _, node in ipairs(known and known.nodes or {}) do
                    if node.id == object[nodeKey] then
                        for index, text in ipairs(node.answers or {}) do
                            list[#list + 1] = { label = index .. ".  " .. (text ~= "" and text or Q.L("(no text)")), value = index, icon = "arrow-right" }
                        end
                    end
                end
                return list
            end,
        })
    end
    -- Readable summary of a TalkSmith reference: who, which dialogue, which answer.
    local function describeDialogue(actorRef, dialogue, node, choice)
        local parts = {}
        if actorRef and actorRef ~= "" then
            local name
            for _, actor in ipairs(references.actors or {}) do
                if actor.id == actorRef then
                    name = Q.L("%s (TalkSmith Actor)", actor.name ~= "" and actor.name or actor.dialogue)
                end
            end
            for _, giver in ipairs(references.givers or {}) do
                if giver.id == actorRef then
                    name = Q.L("%s (quest NPC)", giver.name ~= "" and giver.name or giver.id)
                end
            end
            parts[#parts + 1] = name or (Q.L("%s — not on this map", actorRef))
        end
        if dialogue and dialogue ~= "" then
            parts[#parts + 1] = Q.L("\"%s\"", (references.dialogue_titles or {})[dialogue] or dialogue)
            local known = E.dialogueNodes and E.dialogueNodes[dialogue]
            for _, entry in ipairs(known and known.nodes or {}) do
                if entry.id == node then
                    parts[#parts + 1] = Q.L("line \"%s\"", entry.text ~= "" and entry.text or entry.id)
                    local answer = tonumber(choice) or 0
                    parts[#parts + 1] = answer > 0 and entry.answers[answer] and (Q.L("answer \"%s\"", entry.answers[answer])) or Q.L("any answer")
                end
            end
        end
        if #parts > 0 then
            info(table.concat(parts, "  →  "))
        end
        local id = dialogue and dialogue ~= "" and dialogue or Q.DialogueActorID(actorRef)
        if id and E.CanOpenDialogue() then
            compactButton(Q.L("Open dialogue"), function()
                E.OpenDialogue(id)
            end, { icon = "hud-chat-circle" })
        end
    end
    local function button(text, fn, options)
        local b = Q.Button(panel, text, fn, nil, options)
        b:Dock(TOP)
        b:SetTall(U(40))
        b:DockMargin(0, U(2), 0, U(8))
        return b
    end
    -- Segmented control for sub-pages (settings tabs, NPC tabs).
    local function segmented(items, active, pick)
        local bar = vgui.Create("DPanel", panel)
        bar:Dock(TOP)
        bar:SetTall(U(40))
        bar:DockMargin(0, U(2), 0, U(16))
        bar.Paint = function(_, w, h)
            draw.RoundedBox(4, 0, 0, w, h, Q.Theme.field)
            surface.SetDrawColor(Q.Theme.lineSoft)
            surface.DrawOutlinedRect(0, 0, w, h, 1)
        end
        local buttons = {}
        for _, item in ipairs(items) do
            buttons[#buttons + 1] = Q.Button(bar, item[2], function()
                pick(item[1])
            end, nil, { quiet = true, active = active == item[1], icon = item[3] })
        end
        bar.PerformLayout = function(_, w, h)
            local inset = U(4)
            local room = w - inset * 2
            -- Icons give way when a label would be cut.
            surface.SetFont("Talksmith_E_Body")
            local fits = true
            for _, item in ipairs(items) do
                fits = fits and surface.GetTextSize(item[2]) + 48 <= room / #items
            end
            for i, b in ipairs(buttons) do
                b._talksmithStyleOptions.icon = fits and items[i][3] or nil
                local x = inset + math.floor((i - 1) * room / #buttons)
                b:SetPos(x, inset)
                b:SetSize(inset + math.floor(i * room / #buttons) - x, h - inset * 2)
            end
        end
        return bar
    end
    -- Two or three responsive columns; they stack when the page is narrow.
    local function columns(...)
        local builders = { ... }
        local parent = panel
        local group = vgui.Create("DPanel", parent)
        group:Dock(TOP)
        group:SetTall(1)
        group:DockMargin(0, 0, 0, U(8))
        group.Paint = function() end
        local cells = {}
        for _, build in ipairs(builders) do
            local cell = vgui.Create("DPanel", group)
            cell.Paint = function() end
            cells[#cells + 1] = cell
            panel = cell
            build()
        end
        panel = parent
        group.ColumnCells = cells
        group.SplitAt = false -- Own width at which the columns stop stacking.
        local gap = U(16)
        local minimum = #cells > 2 and U(540) or U(780)
        local function contentHeights()
            local key = {}
            for i, cell in ipairs(cells) do
                local height = 0
                for _, child in ipairs(cell:GetChildren()) do
                    local _, top, _, bottom = child:GetDockMargin()
                    height = height + child:GetTall() + top + bottom
                end
                key[i] = height
            end
            return table.concat(key, ",")
        end
        -- Child heights can change after layout (late text measurement); relayout
        -- the group then, so a stale tall cell never leaves an empty gap.
        group.Think = function(self)
            local key = contentHeights()
            if self._talksmithHeights ~= key then
                self._talksmithHeights = key
                self:InvalidateLayout(true)
                -- Re-dock the page and resize the scroll canvas that holds it.
                local parent = self:GetParent()
                for _ = 1, 3 do
                    if not IsValid(parent) then
                        break
                    end
                    parent:InvalidateLayout(true)
                    if parent.Rebuild then
                        break
                    end
                    parent = parent:GetParent()
                end
            end
        end
        group.PerformLayout = function(self, w)
            local split = w >= (self.SplitAt or minimum)
            local width = split and math.floor((w - gap * (#cells - 1)) / #cells) or w
            local tallest, y = 0, 0
            for i, cell in ipairs(cells) do
                cell:SetWide(width)
                cell:InvalidateLayout(true)
                local height = 0
                for _, child in ipairs(cell:GetChildren()) do
                    local _, top, _, bottom = child:GetDockMargin()
                    height = height + child:GetTall() + top + bottom
                end
                cell:SetTall(height)
                if split then
                    cell:SetPos((i - 1) * (width + gap), 0)
                    tallest = math.max(tallest, height)
                else
                    cell:SetPos(0, y)
                    y = y + height + gap
                end
            end
            local height = split and tallest or math.max(0, y - gap)
            if self:GetTall() ~= height then
                self:SetTall(height)
            end
        end
        return group
    end
    if E.view == "library" then
        -- No quest open: where to begin.
        local title = vgui.Create("DLabel", panel)
        title:Dock(TOP)
        title:DockMargin(0, U(18), 0, U(4))
        title:SetTall(U(32))
        title:SetFont("Talksmith_E_HelpTitle")
        title:SetTextColor(Q.Theme.text)
        title:SetText(Q.L("Where to start"))
        info(Q.L("Choose a quest on the left or start here."))
        local function startCard(entry)
            return function()
                local card = Q.Button(panel, entry.title, entry.click)
                card:Dock(TOP)
                card:SetTall(U(84))
                Q.PaintCard(card, entry)
            end
        end
        columns(startCard({ icon = "plus", title = Q.L("New quest"), hint = Q.L("A title and the first goal"), click = E.CreateNew }), startCard({
            icon = "question",
            title = Q.L("Tutorial"),
            hint = Q.L("Step by step, with tips"),
            click = function()
                E.OpenHelp()
            end,
        }))
        local entries = {}
        for index, step in ipairs({
            { Q.L("Create a quest"), Q.L("Think of a title and choose the first goal"), "create" },
            { Q.L("Add goals"), Q.L("What the player does: talk, find, defeat, reach"), "goals" },
            { Q.L("Choose the reward and where to take it"), Q.L("Money, weapons, health · NPC, board or journal"), "rewards" },
            { Q.L("Check and publish"), Q.L("\"Test\" runs the quest for you only, \"Publish\" opens it to everyone"), "publish" },
        }) do
            entries[index] = {
                number = index,
                title = step[1],
                hint = step[2],
                click = function()
                    E.OpenHelp(step[3])
                end,
            }
        end
        -- Steps and examples share one row height, so both columns line up.
        local steps, examples = {}, {}
        local group = columns(function()
            heading(Q.L("How to make a quest"))
            steps = stepList(entries)
            heading(Q.L("Keys"))
            Q.KeyRow(panel, { { "F3", Q.L("minimise the window and see the game") }, { "Ctrl + S", Q.L("save") }, { "Ctrl + Z", Q.L("undo") }, { "Ctrl + Y", Q.L("redo") }, { "F1", Q.L("tutorial") } })
        end, function()
            heading(Q.L("Ready-made examples"))
            for _, entry in ipairs(E.ExampleEntries()) do
                local card = Q.Button(panel, entry.title, entry.click)
                card:Dock(TOP)
                card:DockMargin(0, U(4), 0, U(4))
                Q.PaintCard(card, entry)
                Q.UI.SetTooltip(card, entry.hint)
                examples[#examples + 1] = card
            end
        end)
        local function fitRows(height)
            for _, row in ipairs(steps) do
                row:SetTall(height)
            end
            for _, card in ipairs(examples) do
                card:SetTall(height - U(4) * 2)
            end
        end
        fitRows(U(74))
        -- On a tall window the rows grow to use the free height.
        local settle = group.Think
        group.Think = function(self)
            local height = U(74)
            if self:GetWide() >= U(780) then
                local _, top = self:GetPos()
                local free = E.inspector:GetTall() - top - U(48) - U(32)
                height = math.Clamp(math.floor(free / math.max(#examples, 1)), height, U(100))
            end
            if self.RowHeight ~= height then
                self.RowHeight = height
                fitRows(height)
            end
            settle(self)
        end
        return
    end
    if E.view == "server" then
        local function slider(label, value, min, max, onChange)
            heading(label, true)
            local control = Q.UI.Slider(panel, { min = min, max = max, decimals = 0, value = value, onChange = onChange })
            control:Dock(TOP)
            control:DockMargin(0, 0, 0, U(10))
            return control
        end
        local function convarSwitch(label, name)
            local cv = GetConVar(name)
            return switchRow(label, cv and cv:GetBool() or false, function(value)
                RunConsoleCommand(name, value and "1" or "0")
            end)
        end
        heading(Q.L("Display"))
        info(Q.L("These settings are only for you."))
        heading(Q.L("Language"), true)
        local languages = {}
        for _, code in ipairs(Q.Languages) do
            languages[#languages + 1] = { code, Q.LanguageNames[code] }
        end
        -- Four in a row, so added languages keep readable names.
        for first = 1, #languages, 4 do
            segmented({ unpack(languages, first, math.min(first + 3, #languages)) }, Q.Language(), Q.SetLanguage)
        end
        columns(function()
            convarSwitch(Q.L("Quest HUD"), "talksmith_quest_hud")
            convarSwitch(Q.L("World markers"), "talksmith_quest_markers")
            convarSwitch(Q.L("Large notifications in the middle of the screen"), "talksmith_quest_banner")
        end, function()
            local volume = GetConVar("talksmith_quest_sound_volume")
            slider(Q.L("Quest sound volume, %"), volume and volume:GetInt() or 100, 0, 100, function(value)
                RunConsoleCommand("talksmith_quest_sound_volume", tostring(value))
            end)
            local size = GetConVar("talksmith_quest_hud_scale")
            slider(Q.L("HUD size, %"), size and size:GetInt() or 100, 70, 150, function(value)
                RunConsoleCommand("talksmith_quest_hud_scale", tostring(value))
            end)
            compactButton(Q.L("Show sample notifications and sounds"), function()
                RunConsoleCommand("talksmith_quest_banner_test")
            end, { icon = "play" })
        end)
        heading(Q.L("Integrations"))
        info(({
            helix = Q.L("Helix: quests, progress and rewards belong to the character. Money, inventory items, factions and classes are available."),
            darkrp = Q.L("DarkRP: money and jobs are available in goals, rewards and access conditions."),
            sandbox = Q.HasNMoney() and Q.L("Sandbox with nMoney2: all base goals and rewards work, money comes from nMoney2. Inventory items need Helix.")
                or Q.L("Sandbox: all base goals and rewards work. Money needs DarkRP, Helix or nMoney2, inventory items need Helix."),
        })[Q.Mode()])
        info(references.dialogue
            and Q.L("TalkSmith Dialogue is connected: goals and hand-in can point to dialogue Actors, and dialogues have \"Quests: …\" actions and conditions.")
            or Q.L("TalkSmith Dialogue was not found. It is optional: install it if you want to link quests to dialogues."))
        if not E.access then
            heading(Q.L("Server"))
            info(Q.L("Server settings are available to superadmins."))
            return
        end
        formContext = {
            record = function() end,
            change = function()
                E.accessDirty = true
            end,
            refresh = function()
                E.Inspect()
            end,
        }
        heading(Q.L("Server"))
        info(Q.L("Limits, rights and actions are applied with \"Save settings\"; appearance has its own button."))
        segmented({
            { "general", Q.L("Limits"), "sliders-horizontal" },
            { "permissions", Q.L("Access rights"), "user-focus" },
            { "actions", Q.L("Actions and rewards"), "check-circle" },
            { "style", Q.L("Appearance"), "diamond-fill" },
        }, E.settingsPage or "general", function(id)
            E.CommitFields()
            E.settingsPage = id
            E.Inspect()
        end)
        if E.settingsPage == "style" then
            -- Server-wide look. Changes preview at once in this editor and
            -- reach every player after "Save appearance".
            E.styleDraft = E.styleDraft or Q.NormalizeStyle(E.style)
            local style = E.styleDraft
            local function preview()
                if C.ApplyStyle then
                    C.ApplyStyle(style)
                end
            end
            formContext = {
                record = function() end,
                change = preview,
                refresh = function()
                    E.Inspect()
                end,
            }
            info(Q.L("Colours, HUD and sounds for all players. You see changes in this window at once; players get them after saving."))
            local presets = {
                accent = { "4EA4B0", "4F8EDB", "917ABC", "5BAA78", "E0884A", "D86A9B", "D2A248", "CD5B52" },
                success = { "5BAA78", "4CAF50", "7BC47F", "4EA4B0" },
                danger = { "CD5B52", "E05252", "D9534F", "E0884A" },
                warning = { "D2A248", "E8B84A", "E0884A", "C9A227" },
                background = { "0D1113", "101418", "0B0F17", "15131A", "121212", "1A1D21" },
                text = { "EBEFED", "FFFFFF", "E6E1D6", "D8DEE9" },
            }
            local function colorField(label, key)
                local entry = field(label, style, key, nil, nil, "#RRGGBB")
                local host = entry:GetParent()
                local commit = entry.OnLoseFocus
                local function accept()
                    local before = style[key]
                    commit()
                    if not Q.HexColor(style[key]) then
                        style[key] = before
                        entry:SetText(before)
                        notification.AddLegacy(Q.L("Colour as RRGGBB, for example 4EA4B0"), NOTIFY_ERROR, 4)
                        return
                    end
                    preview()
                end
                entry.OnLoseFocus = accept
                entry.OnEnter = accept
                local pick = Q.Button(host, "", function()
                    local menu = Q.UI.CreateMenu and Q.UI.CreateMenu(U(260)) or Q.Menu()
                    if menu.AddHeader then
                        menu:AddHeader(Q.L("Ready-made colours"))
                    end
                    for _, hex in ipairs(presets[key] or {}) do
                        local option = menu:AddOption("#" .. hex, function()
                            style[key] = hex
                            preview()
                            E.Inspect()
                        end)
                        if IsValid(option) then
                            local r, g, b = Q.HexColor(hex)
                            option.PaintOver = function(_, w, h)
                                draw.RoundedBox(3, w - h + 4, 4, h - 8, h - 8, Color(r, g, b))
                            end
                        end
                    end
                    if host.LocalToScreen then
                        local x, y = host:LocalToScreen(0, host:GetTall() + 2)
                        menu:Open(x, y)
                    else
                        menu:Open()
                    end
                end, U(30), { quiet = true, icon = "caret-down" })
                pick:Dock(RIGHT)
                pick:DockMargin(0, 0, 0, U(3))
                local swatch = vgui.Create("DPanel", host)
                swatch:Dock(RIGHT)
                swatch:SetWide(U(24))
                swatch:DockMargin(0, U(3), U(8), U(9))
                swatch.Paint = function(_, w, h)
                    local r, g, b = Q.HexColor(style[key])
                    draw.RoundedBox(4, 0, 0, w, h, r and Color(r, g, b) or Q.Theme.field)
                    surface.SetDrawColor(Q.Theme.line)
                    surface.DrawOutlinedRect(0, 0, w, h, 1)
                end
            end
            local function styleSlider(label, key, min, max)
                heading(label, true)
                local control = Q.UI.Slider(panel, {
                    min = min,
                    max = max,
                    decimals = 0,
                    value = style[key],
                    onChange = function(value)
                        style[key] = value
                        preview()
                    end,
                })
                control:Dock(TOP)
                control:DockMargin(0, 0, 0, U(10))
            end
            heading(Q.L("Colours"))
            columns(function()
                colorField(Q.L("Accent: buttons, markers, selection"), "accent")
                colorField(Q.L("Success: completed goals"), "success")
                colorField(Q.L("Danger: failure, enemies"), "danger")
            end, function()
                colorField(Q.L("Warning"), "warning")
                colorField(Q.L("Window and HUD background"), "background")
                colorField(Q.L("Text"), "text")
            end)
            heading(Q.L("HUD and notifications"))
            columns(function()
                styleSlider(Q.L("HUD opacity, %"), "hud_opacity", 20, 100)
                styleSlider(Q.L("HUD size, %"), "hud_scale", 70, 150)
                field(Q.L("Quest tracker"), style, "hud_side", nil, { "right", "left" })
            end, function()
                switchRow(Q.L("Large notifications in the middle of the screen"), style.banner, function(value)
                    style.banner = value
                end)
                styleSlider(Q.L("Notification time, sec"), "banner_time", 2, 10)
                compactButton(Q.L("Show a sample"), function()
                    preview()
                    RunConsoleCommand("talksmith_quest_banner_test")
                end, { icon = "play" })
            end)
            heading(Q.L("World markers"))
            columns(function()
                switchRow(Q.L("Icons above quest NPCs and boards"), style.npc_markers, function(value)
                    style.npc_markers = value
                    preview()
                end)
                switchRow(Q.L("Goal markers"), style.goal_markers, function(value)
                    style.goal_markers = value
                    preview()
                end)
            end, function()
                styleSlider(Q.L("Distance of the icons above NPCs, m"), "npc_marker_distance", 5, 150)
            end)
            info(Q.L("Turned off here, they are hidden for all players. The icons above NPCs are not seen through walls."))
            heading(Q.L("Sounds"))
            styleSlider(Q.L("Volume, %"), "sound_volume", 0, 100)
            local soundLabels = {
                { "accept", Q.L("Quest taken") },
                { "stage", Q.L("Quest updated") },
                { "progress", Q.L("Goal progress") },
                { "objective", Q.L("Goal completed") },
                { "ready", Q.L("Ready to hand in") },
                { "complete", Q.L("Quest completed") },
                { "fail", Q.L("Quest failed") },
            }
            local function soundColumn(first, last)
                return function()
                    for index = first, last do
                        local key, label = soundLabels[index][1], soundLabels[index][2]
                        local entry = field(label, style.sounds, key, nil, nil, Q.L("Path inside sound/ · empty: no sound"))
                        local play = Q.Button(entry:GetParent(), "", function()
                            E.CommitFields()
                            preview()
                            if C.PlaySound then
                                C.PlaySound(key, 0)
                            end
                        end, U(36), { quiet = true, icon = "play" })
                        play:Dock(RIGHT)
                        play:DockMargin(0, 0, U(8), U(8))
                        Q.UI.SetTooltip(play, Q.L("Listen"))
                    end
                end
            end
            columns(soundColumn(1, 4), soundColumn(5, #soundLabels))
            compactButton(Q.L("Restore the default appearance"), function()
                E.styleDraft = Q.NormalizeStyle(nil)
                if C.ApplyStyle then
                    C.ApplyStyle(E.styleDraft)
                end
                E.Inspect()
            end, { icon = "arrow-counter-clockwise" })
            compactButton(Q.L("Discard unsaved changes"), function()
                E.styleDraft = nil
                if C.ApplyStyle then
                    C.ApplyStyle(E.style)
                end
                E.Inspect()
            end, { icon = "x" })
            compactButton(Q.L("Save appearance"), function()
                E.CommitFields()
                request({ op = "style", style = style })
            end, { accent = true, icon = "floppy-disk" })
            return
        end
        if E.settingsPage == "permissions" then
            info(Q.L("User groups for each action. Superadmins always keep full access."))
            local entries = {}
            local names = {
                edit = Q.L("Editing quests"),
                publish = Q.L("Publishing"),
                test = Q.L("Testing"),
                placements = Q.L("Placing NPCs"),
            }
            for _, right in ipairs({ "edit", "publish", "test", "placements" }) do
                local groups = table.concat(E.access.roles[right] or {}, ", ")
                entries[#entries + 1] = {
                    icon = "user-focus",
                    title = names[right],
                    hint = groups ~= "" and groups or Q.L("Superadmin only"),
                    click = function()
                        Q.StringRequest(names[right], Q.L("Groups, separated by commas"), table.concat(E.access.roles[right] or {}, ","), function(value)
                            E.access.roles[right] = {}
                            for group in value:gmatch("[^,%s]+") do
                                E.access.roles[right][#E.access.roles[right] + 1] = group
                            end
                            E.accessDirty = true
                            E.Inspect()
                        end)
                    end,
                }
            end
            cardGrid(panel, entries, U(300))
        elseif E.settingsPage == "actions" then
            info(Q.L("Actions and rewards that are turned off do not work in quests."))
            local all = {}
            for id in pairs(Q.Actions) do
                all[id] = true
            end
            for id in pairs(Q.Rewards) do
                all[id] = true
            end
            local ids = Q.SortedKeys(all)
            local function actionColumn(first, last)
                return function()
                    for index = first, last do
                        local id = ids[index]
                        switchRow(displayNames[id] or id, not E.access.disabled[id], function(value)
                            E.access.disabled[id] = not value
                            E.accessDirty = true
                        end)
                    end
                end
            end
            -- Two columns on a small screen: long names need the room.
            if E.inspector:GetWide() < U(900) then
                local half = math.ceil(#ids / 2)
                columns(actionColumn(1, half), actionColumn(half + 1, #ids)).SplitAt = U(400)
            else
                local third = math.ceil(#ids / 3)
                columns(actionColumn(1, third), actionColumn(third + 1, third * 2), actionColumn(third * 2 + 1, #ids))
            end
        else
            columns(function()
                field(Q.L("Active quests at once"), E.access, "max_active", "number", nil, Q.L("from 1 to 20"))
            end, function()
                info(Q.L("How many quests one player can do at the same time."))
            end)
        end
        compactButton(Q.L("Save settings"), function()
            request({ op = "access", access = E.access })
        end, { accent = true, icon = "floppy-disk" })
        return
    end
    if not E.doc then
        return
    end
    local d = E.doc
    local function itemPoints(o)
        local points = o.points or {}
        heading(Q.L("More points for the items"))
        info(Q.L("Items are spread over all points evenly. If there are more points than items, the extra points stay empty."))
        for index, point in ipairs(points) do
            local row = vgui.Create("DPanel", panel)
            row:Dock(TOP)
            row:SetTall(U(40))
            row:DockMargin(0, 0, 0, U(6))
            local away = math.sqrt((point.x - o.placement.x) ^ 2 + (point.y - o.placement.y) ^ 2 + (point.z - o.placement.z) ^ 2)
            local text = Q.L("Point %s: %s m from the first one", index + 1, math.Round(away * 0.0254, 1))
            row.Paint = function(_, w, h)
                draw.RoundedBox(4, 0, 0, w, h, Q.Theme.field)
                draw.SimpleText(Q.Fit(text, "Talksmith_E_Body", w - U(56)), "Talksmith_E_Body", U(12), h / 2, Q.Theme.text, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
            end
            local remove = Q.Button(row, "", function()
                snapshot()
                table.remove(o.points, index)
                if #o.points == 0 then
                    o.points = nil
                end
                changed()
                E.Inspect()
            end, U(40), { danger = true, quiet = true, icon = "trash" })
            remove:Dock(RIGHT)
            Q.UI.SetTooltip(remove, Q.L("Delete this point"))
            if E.showCoordinates then
                local builders = {}
                for _, key in ipairs({ "x", "y", "z" }) do
                    builders[#builders + 1] = function()
                        field(string.upper(key), point, key, "number")
                    end
                end
                columns(unpack(builders))
            end
        end
        if #points < Q.MaxItemPoints then
            local row = vgui.Create("DPanel", panel)
            row:Dock(TOP)
            row:SetTall(U(40))
            row:DockMargin(0, 0, 0, U(8))
            row.Paint = function() end
            local here = Q.Button(row, Q.L("+ My position"), function()
                snapshot()
                addItemPoint(o, Q.Placement(LocalPlayer():GetPos()))
                changed()
                E.Inspect()
            end, 145, { icon = "hud-map-pin" })
            local aim = Q.Button(row, Q.L("+ With crosshair"), function()
                E.BeginWorldAim({ op = "capture", mode = "aim" }, { itemPoint = o }, Q.L("One more point for the items"))
            end, 165, { icon = "crosshair" })
            row.PerformLayout = function(_, w, h)
                local half = math.floor((w - U(8)) / 2)
                here:SetPos(0, 0)
                here:SetSize(half, h)
                aim:SetPos(half + U(8), 0)
                aim:SetSize(w - half - U(8), h)
            end
        end
        if #points > 0 then
            field(Q.L("Random points"), o, "random", "bool", nil, Q.L("which points get the items is chosen anew each time the step starts"))
        end
    end
    local function placement(o)
        heading(o.type == "collect" and Q.L("Item placement") or Q.L("Map point"))
        if not o.placement then
            info(Q.L("No point chosen yet: stand on the spot or point at it with the crosshair."))
        end
        local row = vgui.Create("DPanel", panel)
        row:Dock(TOP)
        row:SetTall(U(40))
        row:DockMargin(0, 0, 0, U(8))
        row.Paint = function() end
        local here = Q.Button(row, Q.L("My position"), function()
            snapshot()
            o.placement = Q.Placement(LocalPlayer():GetPos())
            changed()
            E.Inspect()
        end, 145, { icon = "hud-map-pin" })
        local aim = Q.Button(row, Q.L("Point with crosshair"), function()
            E.BeginWorldAim({ op = "capture", mode = "aim" }, o, Q.L("Goal point"))
        end, 165, { icon = "crosshair" })
        row.PerformLayout = function(_, w, h)
            local half = math.floor((w - U(8)) / 2)
            here:SetPos(0, 0)
            here:SetSize(half, h)
            aim:SetPos(half + U(8), 0)
            aim:SetSize(w - half - U(8), h)
        end
        if o.type == "collect" then
            compactButton(Q.L("Copy the object under the crosshair"), function()
                E.BeginWorldAim({ op = "capture", mode = "entity" }, o, Q.L("Object: model, position and angle"))
            end, { icon = "copy" })
        end
        if o.placement then
            if o.type ~= "collect" then
                field(Q.L("Area radius"), o.placement, "radius", "number", nil, Q.L("in game units"))
                local options = { active = C.PreviewQuest == d.id and C.PreviewObjective == o.id, icon = "magnifying-glass" }
                local toggle
                local function syncToggle()
                    local showing = C.PreviewQuest == d.id and C.PreviewObjective == o.id
                    if toggle._previewShowing == showing then
                        return
                    end
                    toggle._previewShowing = showing
                    options.active = showing
                    toggle:SetStyleLabel(showing and Q.L("Hide the area in the world") or Q.L("Show the area in the world"))
                end
                toggle = button(Q.L("Show the area in the world"), function()
                    E.CommitFields()
                    if C.PreviewQuest == d.id and C.PreviewObjective == o.id then
                        C.PreviewQuest = nil
                        C.PreviewObjective = nil
                    else
                        C.PreviewQuest = d.id
                        C.PreviewObjective = o.id
                    end
                    syncToggle()
                end, options)
                toggle.Think = syncToggle
                syncToggle()
            end
            compactButton(E.showCoordinates and Q.L("Hide coordinates") or Q.L("Exact coordinates"), function()
                E.showCoordinates = not E.showCoordinates
                E.Inspect()
            end, { icon = "sliders-horizontal", iconRight = E.showCoordinates and "caret-down" or "caret-right" })
            if E.showCoordinates then
                field(Q.L("Map of the point"), o.placement, "map")
                local builders = {}
                for _, key in ipairs({ "x", "y", "z" }) do
                    builders[#builders + 1] = function()
                        field(string.upper(key), o.placement, key, "number")
                    end
                end
                columns(unpack(builders))
                if o.type == "collect" then
                    o.angles = o.angles or { p = 0, y = 0, r = 0 }
                    local angleBuilders = {}
                    for _, key in ipairs({ "p", "y", "r" }) do
                        angleBuilders[#angleBuilders + 1] = function()
                            field(Q.L("Angle %s", key), o.angles, key, "number")
                        end
                    end
                    columns(unpack(angleBuilders))
                end
            end
            if o.type == "collect" then
                itemPoints(o)
            end
        end
    end
    local function effects(list, reward)
        local registry = reward and Q.Rewards or Q.Actions
        local function defaults(id)
            if Q.FeatureActions and Q.FeatureActions[id] then
                local params = Q.FeatureParams(id, {})
                local pos = LocalPlayer():GetPos()
                if params.x ~= nil then
                    params.x = pos.x
                    params.y = pos.y
                    params.z = pos.z
                end
                if params.end_x ~= nil then
                    params.end_x = pos.x
                    params.end_y = pos.y
                    params.end_z = pos.z
                end
                return params
            end
            if id == "health" or id == "armor" then
                return { amount = 10 }
            end
            if id == "add_time" then
                return { amount = 30 }
            end
            if id == "ammo" then
                return { amount = 30, ammo = "Pistol" }
            end
            if id == "weapon" or id == "remove_weapon" then
                return { class = "weapon_pistol" }
            end
            if id == "notice" then
                return { text = Q.L("Quest completed") }
            end
            if id == "money" then
                return { amount = 500 }
            end
            if id == "console_command" then
                return { command = "", arguments = "" }
            end
            if id == "spawn" then
                local pos = LocalPlayer():GetPos()
                return { class = "npc_zombie", x = pos.x, y = pos.y, z = pos.z, cleanup = "exit" }
            end
            return {}
        end
        local function edit(index)
            local original = list[index]
            if not original then
                return
            end
            local draft = Q.Copy(original)
            draft.params = draft.params or {}
            local feature = Q.FeatureActions and Q.FeatureActions[draft.id]
            -- One or two short fields need a small window; its height is fitted
            -- to the fields after they are built.
            local small = not feature and Q.InList(draft.id, { "health", "armor", "ammo", "add_time" })
            local window = Q.Window(
                displayNames[draft.id] or draft.id,
                small and math.max(440, U(440)) or math.max(560, U(600)),
                U(300),
                reward and Q.L("REWARD") or Q.L("ACTION")
            )
            Q.UI.RegisterModalPanel(window, false)
            local footer = vgui.Create("DPanel", window)
            footer:Dock(BOTTOM)
            footer:SetTall(52)
            footer:DockPadding(16, 10, 16, 10)
            Q.PaintPanel(footer, Q.Theme.bar, true)
            local body = Q.Scroll(vgui.Create("DScrollPanel", window))
            body:Dock(FILL)
            body:GetCanvas():DockPadding(20, 16, 20, 16)
            local modalFields = {}
            local function commitModal()
                for _, entry in ipairs(modalFields) do
                    if IsValid(entry.panel) then
                        entry.commit()
                    end
                end
            end
            local render
            -- Point the author picks in the world: the window steps aside and
            -- comes back with the place filled in. view: camera position and
            -- direction instead of the spot under the crosshair.
            local function pickPlace(p, prefix, title, view)
                local function take(aimed)
                    local ply = LocalPlayer()
                    local eye = ply:EyeAngles()
                    local pos = view and ply:EyePos() or ply:GetPos()
                    if aimed and not view then
                        local tr = ply:GetEyeTrace()
                        -- Off the surface, so NPCs and players are not placed inside it.
                        pos = tr.HitPos + tr.HitNormal * (tr.HitNormal.z > 0.7 and 2 or 24)
                    end
                    p[prefix .. "x"], p[prefix .. "y"], p[prefix .. "z"] = math.Round(pos.x, 1), math.Round(pos.y, 1), math.Round(pos.z, 1)
                    if p[prefix .. "yaw"] ~= nil then
                        p[prefix .. "pitch"] = view and math.Round(eye.p, 1) or 0
                        -- A spawned NPC or object faces the author who aimed at the spot.
                        p[prefix .. "yaw"] = math.Round(math.NormalizeAngle(eye.y + (aimed and not view and draft.id ~= "teleport" and draft.id ~= "respawn_point" and 180 or 0)), 1)
                        p[prefix .. "roll"] = 0
                    end
                end
                heading(title)
                info(string.format(Q.L("Now: X %d, Y %d, Z %d"), p[prefix .. "x"] or 0, p[prefix .. "y"] or 0, p[prefix .. "z"] or 0))
                local row = vgui.Create("DPanel", panel)
                row:Dock(TOP)
                row:SetTall(U(40))
                row:DockMargin(0, 0, 0, U(8))
                row.Paint = function() end
                local here = Q.Button(row, view and Q.L("My current view") or Q.L("My position"), function()
                    commitModal()
                    take(false)
                    render(true)
                end, 150, { icon = "hud-map-pin" })
                local aim = Q.Button(row, view and Q.L("Pick a view in the game") or Q.L("Point with crosshair"), function()
                    commitModal()
                    window:SetVisible(false)
                    E.BeginWorldAim(nil, nil, view and Q.L("Stand and look where the camera should look") or title, function(picked)
                        if not IsValid(window) then
                            return
                        end
                        if picked then
                            take(true)
                        end
                        render(true)
                    end, function()
                        if IsValid(window) then
                            window:SetVisible(true)
                            Q.UI.RegisterModalPanel(window, false)
                        end
                    end)
                end, 170, { icon = "crosshair" })
                row.PerformLayout = function(_, w, h)
                    local half = math.floor((w - U(8)) / 2)
                    here:SetPos(0, 0)
                    here:SetSize(half, h)
                    aim:SetPos(half + U(8), 0)
                    aim:SetSize(w - half - U(8), h)
                end
            end
            local function exactToggle()
                compactButton(E.showCoordinates and Q.L("Hide coordinates") or Q.L("Exact coordinates"), function()
                    commitModal()
                    E.showCoordinates = not E.showCoordinates
                    render(true)
                end, { icon = "sliders-horizontal", iconRight = E.showCoordinates and "caret-down" or "caret-right" })
            end
            render = function(skipCommit)
                if not skipCommit then
                    commitModal()
                end
                modalFields = {}
                local scrolled = body:GetVBar():GetScroll()
                clearForm(body)
                local previousPanel, previousContext = panel, formContext
                panel = body
                formContext = {
                    record = function() end,
                    change = function() end,
                    refresh = function()
                        render()
                    end,
                    commit = true,
                    commits = modalFields,
                }
                local id, p = draft.id, draft.params
                local feature = Q.FeatureActions and Q.FeatureActions[id]
                if feature then
                    p = Q.FeatureParams(id, p)
                    draft.params = p
                    local preferred = {
                        "source",
                        "item",
                        "class",
                        "title",
                        "owner",
                        "lifetime",
                        "tag",
                        "appearance",
                        "model",
                        "count",
                        "spacing",
                        "health",
                        "weapon",
                        "relationship",
                        "open_target",
                        "save",
                        "restore_on_finish",
                        "scope",
                        "mode",
                        "operation",
                        "name",
                        "value",
                        "amount",
                        "full",
                        "enabled",
                        "follow",
                        "teams",
                        "text",
                        "duration",
                        "skippable",
                        "path",
                        "volume",
                        "loop",
                        "command",
                        "arguments",
                        "x",
                        "y",
                        "z",
                        "pitch",
                        "yaw",
                        "roll",
                        "end_x",
                        "end_y",
                        "end_z",
                        "end_pitch",
                        "end_yaw",
                        "end_roll",
                        "fov",
                        "end_fov",
                        "model",
                        "skin",
                        "bodygroups",
                        "material",
                        "red",
                        "green",
                        "blue",
                        "alpha",
                        "frozen",
                        "delay",
                        "cleanup",
                    }
                    -- Places first and without typing; numbers are optional.
                    local spatial = {}
                    local function place(prefix, title, view)
                        for _, axis in ipairs({ "x", "y", "z", "pitch", "yaw", "roll" }) do
                            if feature.fields[prefix .. axis] then
                                spatial[prefix .. axis] = true
                            end
                        end
                        pickPlace(p, prefix, title, view)
                    end
                    if feature.fields.end_x then
                        place("", Q.L("Start: where the camera looks from"), true)
                        place("end_", Q.L("End: where the camera moves to"), true)
                    elseif feature.fields.x and p.follow ~= true then
                        place("", id == "move_npc" and Q.L("Where the NPC goes") or id == "teleport" and Q.L("Where to move the player") or id == "respawn_point" and Q.L("Respawn point") or Q.L("Where it appears"))
                    end
                    local keys = orderedOptions(feature.fields, preferred)
                    local function fields(wanted)
                        for _, key in ipairs(keys) do
                            local spec = feature.fields[key]
                            if (spatial[key] == true) == wanted then
                                specField(spec, p, key)
                            end
                        end
                    end
                    if next(spatial) then
                        exactToggle()
                        if E.showCoordinates then
                            fields(true)
                        end
                        heading(Q.L("Settings"))
                    end
                    fields(false)
                    if feature.hint then
                        info(feature.hint)
                    end
                    if feature.requires == "money" and references.money_take == false then
                        info(Q.L("The server has no money that quests can check and take: DarkRP, Helix or nMoney2 is needed"))
                    end
                else
                    if id == "health" or id == "armor" or id == "ammo" or id == "add_time" then
                        field(Q.L("Count"), p, "amount", "number")
                    end
                    if id == "money" then
                        field(Q.L("Amount"), p, "amount", "number", nil, Q.L("from 1 to 10 000 000"))
                        info((E.references or {}).money == false and Q.L("The server has no DarkRP, Helix or nMoney2: this reward cannot be published. Another economy can connect through the TalksmithQuests.GiveMoney hook.")
                            or Q.HasNMoney() and Q.L("nMoney2 money: it goes to the wallet, and what does not fit goes to the bank account. A test run gives no rewards.")
                            or Q.L("DarkRP money or the money of the Helix character. A test run gives no rewards."))
                    end
                    if id == "weapon" or id == "remove_weapon" then
                        field(Q.L("Weapon class"), p, "class")
                        if id == "weapon" and Q.ItemsSupported() then
                            info(Q.L("Helix: such a weapon is lost on death or when the character is changed. To give one for good, choose \"Give an item\"."))
                        end
                    end
                    if id == "ammo" then
                        field(Q.L("Ammo type"), p, "ammo")
                    end
                    if id == "notice" then
                        field(Q.L("Message to the player"), p, "text", "multiline")
                    end
                    if id == "console_command" then
                        field(Q.L("Command"), p, "command")
                        field(Q.L("Arguments"), p, "arguments")
                        info(
                            Q.L("Run by the server console after completion. {steamid64} is the player's SteamID64; {userid} is the UserID. Put an argument with spaces in double quotes. Saving and publishing: superadmin.")
                        )
                    end
                    if id == "spawn" then
                        field(Q.L("Object class"), p, "class", nil, Q.SortedKeys(Q.SpawnClasses))
                        if p.class == "prop_physics" then
                            field(Q.L("Model"), p, "model")
                        end
                        pickPlace(p, "", Q.L("Where it appears"))
                        exactToggle()
                        if E.showCoordinates then
                            for _, axis in ipairs({ "x", "y", "z" }) do
                                field(string.upper(axis), p, axis, "number")
                            end
                        end
                        field(Q.L("When to remove the object"), p, "cleanup", nil, { "exit", "finish" })
                    end
                    if id == "cleanup" then
                        info(Q.L("Removes objects created by this quest."))
                    end
                end
                panel, formContext = previousPanel, previousContext
                fitWindow(window, body, U(700))
                body:GetVBar():SetScroll(scrolled)
            end
            local remove = Q.Button(footer, Q.L("Delete"), function()
                if E.doc ~= d or list[index] ~= original then
                    window:Remove()
                    return
                end
                snapshot()
                table.remove(list, index)
                changed()
                window:Remove()
            end, 120, { danger = true, quiet = true, icon = "trash" })
            remove:Dock(LEFT)
            local apply = Q.Button(footer, Q.L("Apply"), function()
                if E.doc ~= d or list[index] ~= original then
                    window:Remove()
                    return
                end
                commitModal()
                local provider = registry[draft.id]
                local ok, valid = false, false
                if provider then
                    ok, valid = pcall(provider.validate, draft.params)
                end
                if not ok or not valid then
                    notification.AddLegacy(Q.EffectParameterHint(draft.id, draft.params), NOTIFY_ERROR, 7)
                    return
                end
                snapshot()
                list[index] = Q.Copy(draft)
                changed()
                window:Remove()
            end, 130, { accent = true })
            apply:Dock(RIGHT)
            local cancel = Q.Button(footer, Q.L("Cancel"), function()
                window:Remove()
            end, 100, { quiet = true })
            cancel:Dock(RIGHT)
            cancel:DockMargin(0, 0, 8, 0)
            window.OnRemove = function()
                if IsValid(E.inspector) then
                    E.Inspect()
                end
            end
            render()
        end
        local entries = {
            {
                add = true,
                title = reward and Q.L("Add reward") or Q.L("Add action"),
                label = reward and Q.L("+ Add reward") or Q.L("+ Add action"),
                click = function()
                    groupedMenu(registry, actionGroups, function(id)
                        snapshot()
                        list[#list + 1] = { id = id, params = defaults(id) }
                        changed()
                        E.Inspect()
                    end)
                end,
            },
        }
        for index, effect in ipairs(list) do
            entries[#entries + 1] = {
                icon = effectIcons[effect.id] or "flag",
                title = displayNames[effect.id] or effect.id,
                hint = effectSummary(effect),
                click = function()
                    edit(index)
                end,
            }
        end
        cardGrid(panel, entries, reward and U(280) or U(1000), U(64))
    end
    local steps, rewardID = E.LinearSteps(d)
    if E.view == "quest" then
        columns(function()
            heading(Q.L("Description"))
            field(Q.L("Quest title"), d.meta, "title")
            field(Q.L("Description for the player"), d.meta, "description", "multiline", nil, Q.L("What the player sees in the journal"))
            field(Q.L("Quest map"), d.settings, "map")
        end, function()
            heading(Q.L("Taking and handing in"))
            field(Q.L("Quest closed for players"), d.settings, "closed", "bool", nil, Q.L("Cannot be taken; only \"Test\" starts it. Works after saving"))
            if d.settings.closed then
                info(Q.L("Players do not see the quest in the journal, at NPCs or on boards. Only the \"Test\" button starts it. Takes effect after \"Save\", publishing is not needed."))
            end
            pickerField(Q.L("NPC or board"), d.settings, "offer", nil, Q.L("Empty: the quest is taken in the journal and on any board"), npcItems(false, true))
            field(Q.L("Give the reward right after the last goal"), d.settings, "auto_complete", "bool")
            if not d.settings.auto_complete then
                pickerField(Q.L("Hand-in NPC"), d.settings, "turnin", nil, Q.L("Empty: handed in through the journal"), npcItems())
            end
            field(Q.L("Time for the whole quest, sec"), d.settings, "time_limit", "number", nil, Q.L("0: no limit"))
            field(Q.L("Let the player abandon it"), d.settings, "allow_abandon", "bool")
        end)
        columns(function()
            heading(Q.L("Repeats"))
            field(Q.L("Repeatable quest"), d.settings, "repeatable", "bool")
            field(Q.L("Pause between repeats, sec"), d.settings, "cooldown", "number", nil, Q.L("0: no pause. It also counts after a failure"))
            field(Q.L("When the team changes"), d.settings, "team_change", nil, { "keep", "fail" })
        end, function()
            heading(Q.L("Behaviour"))
            field(Q.L("When the player disconnects"), d.settings, "disconnect", nil, { "pause", "keep", "cancel" })
            field(Q.L("When the player dies"), d.settings, "death", nil, { "keep", "fail" })
        end)
        columns(function()
            heading(Q.L("Access conditions"))
            local titles = {}
            for _, entry in ipairs(E.catalog or {}) do
                titles[entry.id] = entry.title
            end
            -- A list of values typed with commas or toggled in a dropdown.
            -- items() returns { value, label, icon } for the dropdown.
            local function listField(label, key, hint, items, header, allowSpaces, valid)
                local function parse(text)
                    local values, seen = {}, {}
                    local pattern = allowSpaces and "[^,]+" or "[^,%s]+"
                    for value in tostring(text or ""):gmatch(pattern) do
                        value = string.Trim(value)
                        if value ~= "" and not seen[value] and (not valid or valid(value)) then
                            values[#values + 1] = value
                            seen[value] = true
                        end
                    end
                    return values
                end
                local holder = { value = table.concat(d.settings[key] or {}, ", ") }
                local pageContext = formContext
                formContext = {
                    record = snapshot,
                    change = function()
                        local values = parse(holder.value)
                        d.settings[key] = (#values > 0 or key ~= "jobs") and values or nil
                        changed()
                    end,
                    refresh = pageContext.refresh,
                }
                local entry = field(label, holder, "value", nil, nil, hint)
                formContext = pageContext
                local host = entry:GetParent()
                local pick = Q.Button(host, "", function()
                    E.CommitFields()
                    local selected = {}
                    for _, value in ipairs(d.settings[key] or {}) do
                        selected[Q.Lower(value)] = true
                    end
                    local menu = Q.UI.CreateMenu and Q.UI.CreateMenu(math.max(U(320), host:GetWide())) or Q.Menu()
                    if menu.AddHeader then
                        menu:AddHeader(header)
                    end
                    local list = items()
                    for _, item in ipairs(list) do
                        local value = item.value
                        menuOption(menu, item.label, function()
                            local values = {}
                            for _, current in ipairs(d.settings[key] or {}) do
                                if Q.Lower(current) ~= Q.Lower(value) then
                                    values[#values + 1] = current
                                end
                            end
                            if not selected[Q.Lower(value)] then
                                values[#values + 1] = value
                            end
                            snapshot()
                            d.settings[key] = (#values > 0 or key ~= "jobs") and values or nil
                            changed()
                            E.Inspect()
                        end, selected[Q.Lower(value)] and "check" or item.icon)
                    end
                    if #list == 0 then
                        local empty = menu:AddOption(list.empty or Q.L("The list is empty"))
                        if empty and empty.SetEnabled then
                            empty:SetEnabled(false)
                        end
                    end
                    if host.LocalToScreen then
                        local x, y = host:LocalToScreen(0, host:GetTall() + 2)
                        menu:Open(x, y)
                    else
                        menu:Open()
                    end
                end, U(30), { quiet = true, icon = "caret-down" })
                pick:Dock(RIGHT)
                pick:DockMargin(0, 0, 0, U(3))
                Q.UI.SetTooltip(pick, Q.L("Choose from the list"))
            end
            local function questItems()
                local list = { empty = Q.L("There are no other quests in the list") }
                for _, quest in ipairs(E.catalog or {}) do
                    if quest.id ~= d.id then
                        list[#list + 1] = { value = quest.id, label = (quest.title or quest.id) .. "  ·  " .. quest.id, icon = "flag" }
                    end
                end
                return list
            end
            local function questNames(ids)
                local names = {}
                for _, id in ipairs(ids or {}) do
                    names[#names + 1] = titles[id] and (titles[id] .. " (" .. id .. ")") or (Q.L("%s — not in the list", id))
                end
                return names
            end
            local function questID(value)
                return Q.SafeID(value) == value and value ~= d.id
            end
            listField(Q.L("Required quests"), "prerequisites", Q.L("IDs separated by commas, or choose from the list"), questItems, Q.L("Quests in the list"), nil, questID)
            local required = questNames(d.settings.prerequisites)
            info(#required == 0 and Q.L("The quest is available at once, without other quests before it.")
                or (Q.L("Finish first: %s", table.concat(required, ", "))))
            listField(Q.L("Locking quests"), "exclusive", Q.L("If the player has completed any of them, this quest cannot be taken"), questItems, Q.L("Quests in the list"), nil, questID)
            local closing = questNames(d.settings.exclusive)
            info(#closing == 0 and Q.L("No quest locks this one.")
                or (Q.L("The quest is locked after completing: %s. Handy for \"either-or\" branches.", table.concat(closing, ", "))))
            -- Who may take the quest: DarkRP jobs, Helix factions and classes, or
            -- teams of another gamemode.
            local factions = Q.Mode() == "helix"
            local mode = { value = d.settings.jobs_mode or "allow" }
            local modeField = field(Q.L("Who can take the quest"), mode, "value", nil, { "allow", "deny" })
            modeField.OnSelect = function(_, _, _, value)
                snapshot()
                d.settings.jobs_mode = value
                changed()
                E.Inspect()
            end
            local jobsLabel = d.settings.jobs_mode == "deny" and (factions and Q.L("Forbidden for factions and classes") or Q.L("Forbidden for jobs"))
                or (factions and Q.L("Allowed for factions and classes") or Q.L("Allowed for jobs"))
            listField(jobsLabel, "jobs", factions and Q.L("Empty: everyone. Helix factions or classes, separated by commas") or Q.L("Empty: everyone. DarkRP names or commands, separated by commas"), function()
                local list = { empty = Q.L("No jobs were found on the server") }
                for _, job in ipairs(references.jobs or {}) do
                    list[#list + 1] = { value = job.command or job.name, label = job.name .. (job.kind and ("  ·  " .. (job.kind == "class" and Q.L("class") or Q.L("faction"))) or job.command and ("  ·  /" .. job.command) or "") .. (job.category and ("  ·  " .. job.category) or ""), icon = "user-focus" }
                end
                return list
            end, factions and Q.L("Factions and classes") or Q.L("Server jobs"), true)
            local jobNames = {}
            for _, job in ipairs(references.jobs or {}) do
                jobNames[Q.Lower(job.command or job.name)] = job.name
                jobNames[Q.Lower(job.name)] = job.name
            end
            local jobs = {}
            for _, job in ipairs(d.settings.jobs or {}) do
                jobs[#jobs + 1] = jobNames[Q.Lower(job)] or job
            end
            info(#jobs == 0 and (factions and Q.L("Characters of any faction can take the quest.") or Q.L("Players of any job can take the quest."))
                or ((d.settings.jobs_mode == "deny" and Q.L("Cannot take it: ") or Q.L("Only these can take it: ")) .. table.concat(jobs, ", ")))
            local hours = { hours_from = d.settings.hours_from or "", hours_to = d.settings.hours_to or "" }
            local hoursContext = formContext
            formContext = {
                record = snapshot,
                change = function()
                    for key, value in pairs(hours) do
                        value = string.Trim(value)
                        local minutes = Q.ParseClock(value)
                        d.settings[key] = value ~= "" and (minutes and Q.ClockText(minutes) or value) or nil
                    end
                    changed()
                end,
                refresh = hoursContext.refresh,
            }
            field(Q.L("Available from, game time"), hours, "hours_from", nil, nil, Q.L("Empty: at any time. For example 22:00"))
            field(Q.L("Available until, game time"), hours, "hours_to", nil, nil, Q.L("Empty: at any time. For example 06:00"))
            formContext = hoursContext
            info(references.clock == false and Q.L("Hours work with StormFox 2. It was not found on the server.")
                or Q.L("The quest can be taken only between these hours of StormFox 2; 22:00 to 06:00 goes through midnight. A quest already taken goes on."))
            -- Journal groups: quests with the same category are listed together.
            pickerField(Q.L("Journal category"), d.settings, "category", nil, Q.L("Empty: \"Other quests\""), function()
                local list, seen = {}, {}
                for _, entry in ipairs(E.catalog or {}) do
                    local category = entry.category or ""
                    if category ~= "" and not seen[category] then
                        seen[category] = true
                        list[#list + 1] = { label = category, value = category, icon = "folder-open" }
                    end
                end
                table.sort(list, function(a, b)
                    return Q.Lower(a.label) < Q.Lower(b.label)
                end)
                if #list == 0 then
                    list[1] = { header = Q.L("No categories yet: type a name") }
                end
                return list
            end)
            heading(Q.L("Copy and ID"))
            compactButton(Q.L("Copy this quest"), E.Duplicate, { icon = "copy" })
            info(Q.L("Technical ID: %s", d.id))
            compactButton(Q.L("Delete quest"), E.Delete, { danger = true, quiet = true, icon = "trash" })
        end, function()
            heading(Q.L("Hand-in dialogue"))
            if d.settings.auto_complete then
                pickerField(Q.L("Hand-in NPC"), d.settings, "turnin", nil, Q.L("The TalkSmith Actor who accepts the quest"), npcItems())
            end
            pickerField(Q.L("Dialogue for hand-in"), d.settings, "turnin_dialogue", nil, Q.L("Empty: the Actor's usual dialogue"), dialogueItems())
            if (d.settings.turnin_dialogue or "") ~= "" then
                pickerField(Q.L("Line"), d.settings, "turnin_node", nil, Q.L("Empty: handed in when the conversation ends"), nodeItems(d.settings, "turnin_dialogue"))
                if (d.settings.turnin_node or "") ~= "" then
                    pickerField(Q.L("Answer"), d.settings, "turnin_choice", "number", Q.L("Empty: any answer"), answerItems(d.settings, "turnin_dialogue", "turnin_node"))
                end
            end
            if (d.settings.turnin_dialogue or "") ~= "" then
                dialogueNodes(d.settings.turnin_dialogue)
            end
            describeDialogue(d.settings.turnin, d.settings.turnin_dialogue, d.settings.turnin_node, d.settings.turnin_choice)
            info(Q.L("If the hand-in NPC is a TalkSmith Actor, the quest is handed in by talking to it; the dialogue can use \"Quests: …\" actions."))
        end)
        return
    end
    if E.view == "objectives" or E.view == "objective" then
        if not steps then
            info(
                Q.L("This old quest has custom transitions. %s. Its data is kept; its goals cannot be edited step by step.", tostring(rewardID))
            )
            return
        end
        local function addObjective(kind)
            snapshot()
            local id = "stage_" .. os.time()
            local suffix = 1
            while d.nodes[id] do
                suffix = suffix + 1
                id = "stage_" .. os.time() .. "_" .. suffix
            end
            local node = Q.NewNode("Stage", 0, 80)
            node.title = Q.L("Stage")
            node.objectives[1] = {
                id = uniqueObjectiveID(d),
                type = kind,
                title = displayNames[kind] or Q.L("New goal"),
                target = Q.InList(kind, { "timer", "stay", "protect" }) and 10 or 1,
            }
            local objective = node.objectives[1]
            objective.params = objectiveDefaults(kind)
            if kind == "kill" then
                objective.class = "npc_zombie"
                objective.owned = false
            end
            if kind == "use" then
                objective.class = "prop_physics"
            end
            if kind == "collect" or kind == "deliver" then
                objective.item = "item"
            end
            if kind == "talk" or kind == "deliver" then
                objective.actor = d.settings.offer ~= "" and d.settings.offer or "giver"
            end
            d.nodes[id] = node
            local insertAt = #steps + 1
            table.insert(steps, insertAt, { id = id, node = node })
            relink(steps, rewardID)
            E.activeStep = id
            E.view = "objective"
            changed()
            E.Inspect()
        end
        if E.view == "objectives" then
            E.pageSubtitle = Q.L("Steps: %s · the player does them from top to bottom", #steps)
            local entries = {}
            for index, step in ipairs(steps) do
                local goal = step.node.objectives[1]
                local count = #step.node.objectives
                local hint = count > 1 and (Q.L("Tasks at once: %s · %s", count, displayNames[step.node.mode] or Q.L("All goals")))
                    or (displayNames[goal.type] or Q.L("Goal"))
                if step.node.timeout then
                    hint = Q.L("%s · limit %s s", hint, step.node.timeout)
                end
                entries[#entries + 1] = {
                    kind = "step",
                    number = index,
                    icon = count > 1 and "clipboard-text" or objectiveIcons[goal.type] or "flag",
                    title = count > 1 and (C.UnnamedStage(step.node.title) and Q.L("Task group") or step.node.title) or goal.title or displayNames[goal.type],
                    hint = hint,
                    click = function()
                        E.activeStep = step.id
                        E.activeObjective = 1
                        E.view = "objective"
                        E.Inspect()
                    end,
                }
            end
            entries[#entries + 1] = {
                kind = "add",
                title = Q.L("Add goal"),
                label = Q.L("+ Add goal"),
                click = function()
                    groupedMenu(Q.ObjectiveTypes, objectiveGroups, addObjective)
                end,
            }
            local rewardNames = {}
            for index, effect in ipairs(d.nodes[rewardID].effects or {}) do
                if index > 3 then
                    rewardNames[#rewardNames + 1] = "…"
                    break
                end
                local amount = (effect.params or {}).amount
                rewardNames[#rewardNames + 1] = (displayNames[effect.id] or effect.id) .. (amount and (" " .. amount) or "")
            end
            entries[#entries + 1] = {
                kind = "finish",
                icon = "diamond-fill",
                title = Q.L("Reward and completion"),
                hint = #rewardNames > 0 and table.concat(rewardNames, ", ") or Q.L("No rewards yet"),
                click = function()
                    E.view = "rewards"
                    E.Inspect()
                end,
            }
            stepList(entries)
            return
        end
        local selectedIndex = 1
        for i, step in ipairs(steps) do
            if step.id == E.activeStep then
                selectedIndex = i
                break
            end
        end
        local selected = steps[selectedIndex]
        local stage = selected.node
        E.pageTitle = Q.L("Step %s of %s", selectedIndex, #steps)
        E.pageSubtitle = #stage.objectives > 1 and (stage.title or Q.L("Task group"))
            or (displayNames[stage.objectives[1].type] or "")
        -- Step actions live in the page header, right to left.
        local remove = pageAction("trash", Q.L("Delete step"), function()
            if #steps <= 1 then
                return
            end
            for _, step in ipairs(steps) do
                if step.id ~= selected.id then
                    for _, target in ipairs(Q.RouteTargets(step.node)) do
                        if target == selected.id then
                            notification.AddLegacy(Q.L("First change the transitions that lead to this step"), NOTIFY_ERROR, 5)
                            return
                        end
                    end
                end
            end
            snapshot()
            d.nodes[selected.id] = nil
            table.remove(steps, selectedIndex)
            relink(steps, rewardID)
            E.activeStep = steps[math.min(selectedIndex, #steps)].id
            changed()
            E.Inspect()
        end, { quiet = true, danger = true })
        remove:SetEnabled(#steps > 1)
        pageAction("copy", Q.L("Copy this step"), function()
            snapshot()
            local id = "stage_" .. os.time()
            local suffix = 1
            while d.nodes[id] do
                suffix = suffix + 1
                id = "stage_" .. os.time() .. "_" .. suffix
            end
            local node = Q.Copy(stage)
            d.nodes[id] = node
            for _, objective in ipairs(node.objectives or {}) do
                objective.id = uniqueObjectiveID(d)
            end
            table.insert(steps, selectedIndex + 1, { id = id, node = node })
            relink(steps, rewardID)
            E.activeStep = id
            changed()
            E.Inspect()
        end)
        local down = pageAction("arrow-down", Q.L("Move down"), function()
            if selectedIndex >= #steps then
                return
            end
            snapshot()
            steps[selectedIndex], steps[selectedIndex + 1] = steps[selectedIndex + 1], steps[selectedIndex]
            relink(steps, rewardID)
            changed()
            E.Inspect()
        end)
        down:SetEnabled(selectedIndex < #steps)
        local up = pageAction("arrow-up", Q.L("Move up"), function()
            if selectedIndex <= 1 then
                return
            end
            snapshot()
            steps[selectedIndex], steps[selectedIndex - 1] = steps[selectedIndex - 1], steps[selectedIndex]
            relink(steps, rewardID)
            changed()
            E.Inspect()
        end)
        up:SetEnabled(selectedIndex > 1)
        E.activeObjective = math.Clamp(E.activeObjective or 1, 1, #stage.objectives)
        if #stage.objectives > 1 then
            heading(Q.L("Tasks of the step"))
            info(Q.L("The tasks are done at the same time. Choose a task to set it up."))
            columns(function()
                field(Q.L("Group title"), stage, "title")
            end, function()
                field(Q.L("When to move on"), stage, "mode", nil, { "all", "any", "n" })
                if stage.mode == "n" then
                    field(Q.L("How many tasks must be done"), stage, "required", "number")
                end
            end)
            local entries = {}
            for index, objective in ipairs(stage.objectives) do
                entries[#entries + 1] = {
                    icon = objectiveIcons[objective.type] or "flag",
                    title = objective.title or displayNames[objective.type],
                    hint = displayNames[objective.type],
                    active = index == E.activeObjective,
                    click = function()
                        E.activeObjective = index
                        E.Inspect()
                    end,
                }
            end
            cardGrid(panel, entries, U(240), U(64))
        end
        for i, o in ipairs(stage.objectives or {}) do
            if i == E.activeObjective then
                E.taskHeading = heading(#stage.objectives > 1 and (Q.L("Task %s", i)) or Q.L("What the player does"))
                local typeField
                columns(function()
                    typeField = field(Q.L("Goal type"), o, "type", nil, orderedOptions(Q.ObjectiveTypes, groupOrder(objectiveGroups)))
                end, function()
                    field(Q.L("Text in the journal and HUD"), o, "title", nil, nil, Q.L("What the player sees in the tracker"))
                end)
                typeField.OnSelect = function(_, _, _, kind)
                    if kind == o.type then
                        return
                    end
                    local generic = Q.InList(o.title, { "New goal", Q.L("New goal"), "Новая цель", "Wait 5 seconds", Q.L("Wait 5 seconds"), "Подождите 5 секунд" })
                    snapshot()
                    o.type = kind
                    o.target = Q.InList(kind, { "timer", "stay", "protect" }) and 10
                        or Q.InList(kind, { "kill", "kill_player", "destroy", "collect", "deliver" }) and 3
                        or 1
                    o.placement = nil
                    o.points = nil
                    o.random = nil
                    o.hidden = nil
                    o.actor = nil
                    o.class = nil
                    o.item = nil
                    o.source = nil
                    o.event = nil
                    o.owned = nil
                    o.params = nil
                    o.dialogue = nil
                    o.node = nil
                    o.choice = nil
                    o.params = objectiveDefaults(kind)
                    o.vehicle_tag = nil
                    o.outside = nil
                    o.tag = nil
                    if kind == "kill" then
                        o.class = "npc_zombie"
                        o.owned = false
                    end
                    if kind == "use" then
                        o.class = "prop_physics"
                    end
                    if kind == "collect" or kind == "deliver" then
                        o.item = "item"
                    end
                    if kind == "talk" or kind == "deliver" then
                        o.actor = d.settings.offer ~= "" and d.settings.offer or "giver"
                    end
                    if generic then
                        local titles = {
                            timer = Q.L("Wait 10 seconds"),
                            stay = Q.L("Stay in the area for 10 seconds"),
                            kill = Q.L("Kill 3 NPCs"),
                            collect = Q.L("Collect 3 items"),
                            deliver = Q.L("Hand over 3 items"),
                            talk = Q.L("Talk to the NPC"),
                            reach = Q.L("Reach the point"),
                            enter = Q.L("Enter the area"),
                            leave = Q.L("Leave the area"),
                            use = Q.L("Use the object"),
                            dialogue = Q.L("Talk in the dialogue"),
                            event = Q.L("Do the action"),
                        }
                        o.title = titles[kind] or Q.L("New goal")
                    end
                    changed()
                    E.Inspect()
                end
                local amountLabel = Q.InList(o.type, { "timer", "stay", "protect" }) and Q.L("How many seconds")
                    or Q.InList(o.type, { "kill", "kill_player", "destroy", "use" }) and Q.L("How many times")
                    or o.type == "deliver" and o.source == "money" and Q.L("Amount")
                    or Q.InList(o.type, { "collect", "deliver" }) and Q.L("How many items")
                    or o.type == "event" and Q.L("How many events")
                if o.type == "deliver" then
                    local what = { value = o.source or "quest_items" }
                    local sources = { "quest_items", "money" }
                    if Q.ItemsSupported() or o.source == "inventory" then
                        table.insert(sources, 2, "inventory")
                    end
                    local whatField = field(Q.L("What to hand over"), what, "value", nil, sources)
                    whatField.OnSelect = function(_, _, _, value)
                        if value == what.value then
                            return
                        end
                        snapshot()
                        o.source = value ~= "quest_items" and value or nil
                        o.item = value == "quest_items" and "item" or value == "inventory" and "" or nil
                        o.target = value == "money" and 500 or 3
                        changed()
                        E.Inspect()
                    end
                end
                if amountLabel then
                    field(amountLabel, o, "target", "number")
                end
                if Q.InList(o.type, { "talk", "deliver" }) then
                    pickerField("NPC", o, "actor", nil, Q.L("Quest NPC or TalkSmith Actor"), npcItems())
                    if o.type == "talk" and Q.DialogueActorID(o.actor) then
                        pickerField(Q.L("Dialogue for this goal"), o, "dialogue", nil, Q.L("Empty: the Actor's usual dialogue"), dialogueItems())
                        describeDialogue(o.actor, o.dialogue)
                        field(Q.L("Count only by an action in the dialogue"), o, "confirm", "bool", nil, Q.L("Otherwise the goal counts when the conversation ends"))
                        info(
                            o.confirm and Q.L("The goal is counted by the \"Quests: count a goal\" action in one of the dialogue's answers.")
                                or Q.L("While the goal is active, the Actor opens this dialogue for the player. The goal counts when the conversation ends.")
                        )
                    elseif o.type == "talk" then
                        info(Q.L("Choose a TalkSmith Actor to give it a separate dialogue for this step."))
                    end
                end
                if Q.InList(o.type, { "kill", "use" }) then
                    field(Q.L("Entity class"), o, "class")
                end
                if o.type == "kill" then
                    field(Q.L("Count only this quest's NPCs"), o, "owned", "bool")
                end
                if o.type == "kill" then
                    field(Q.L("NPC tag"), o, "tag", nil, nil, Q.L("Empty: any NPC of this class"))
                end
                if o.type == "stay" then
                    field(Q.L("When leaving the area"), o, "outside", nil, { "reset", "pause", "fail" })
                end
                if Q.InList(o.type, { "reach", "enter", "leave", "stay" }) then
                    field(Q.L("Required vehicle (tag)"), o, "vehicle_tag", nil, nil, Q.L("Empty: on foot or in any vehicle"))
                end
                if o.type == "deliver" and o.source == "inventory" then
                    pickerField(Q.L("Item ID"), o, "item", nil, nil, pickers.item)
                    info(Q.L("The items are taken from the inventory of the Helix character when the player presses \"Hand over\" next to the NPC. Worn items are not taken."))
                elseif o.type == "deliver" and o.source == "money" then
                    info(references.money_take == false and Q.L("The server has no money that quests can check and take: DarkRP, Helix or nMoney2 is needed")
                        or Q.L("The money is taken when the player presses \"Hand over\" next to the NPC. A test run takes nothing."))
                elseif Q.InList(o.type, { "collect", "deliver" }) then
                    field(Q.L("Item ID"), o, "item", nil, nil, Q.L("The same for collecting and handing over"))
                end
                if o.type == "collect" then
                    field(Q.L("Pickup time, sec"), o, "pickup_time", "number", nil, Q.L("0: instant"))
                    field(Q.L("Item model"), o, "model", nil, nil, "models/….mdl")
                    field(Q.L("Hidden: no markers on the items"), o, "hidden", "bool", nil, Q.L("the player has to find them, as in a treasure hunt"))
                    info(
                        Q.L("Pickup: hold E. You can copy the model and position from an object below.")
                    )
                end
                if o.type == "event" then
                    pickerField(Q.L("Event ID"), o, "event", nil, Q.L("For example: door_opened"), function()
                        local list, seen = {}, {}
                        local function add(id, source, icon)
                            if isstring(id) and id ~= "" and not seen[Q.Lower(id)] then
                                seen[Q.Lower(id)] = true
                                list[#list + 1] = { label = id .. "  ·  " .. source, value = id, icon = icon }
                            end
                        end
                        for _, node in pairs(d.nodes or {}) do
                            for _, effects in pairs(node.events or {}) do
                                for _, effect in ipairs(effects) do
                                    if effect.id == "quest_event" then
                                        add((effect.params or {}).event, Q.L("an action of this quest"), "flag")
                                    end
                                end
                            end
                        end
                        for _, entry in ipairs(references.events or {}) do
                            add(entry.event, Q.L("dialogue \"%s\"", entry.dialogue), "hud-chat-circle")
                        end
                        if #list == 0 then
                            list[1] = { header = Q.L("No events were found in dialogues: type your own ID") }
                        end
                        return list
                    end)
                    info(Q.L("The goal counts an event with this ID: the TalkSmith dialogue action \"Emit event\" or \"Quests: event\", the quest action \"Trigger a quest event\", Lua TalksmithQuests.Event(player, \"ID\") or the TalksmithQuests.TriggerEvent hook. To check in the game, enter talksmith_quest_event ID in the console."))
                end
                local provider = Q.Objectives.Registry[o.type]
                if provider then
                    o.params = o.params or {}
                    for _, key in ipairs(Q.SortedKeys(provider.params)) do
                        local spec = provider.params[key]
                        specField(spec, o.params, key)
                    end
                    if provider.description then
                        info(provider.description)
                    end
                end
                -- Goals about spawned objects need a spawn action with the same tag;
                -- otherwise the goal is lost at once. Offer to add one.
                local spawnKind = ({ protect = "spawn_npc", escort = "spawn_npc", destroy = "spawn_entity", vehicle = "spawn_vehicle", kill = "spawn_npc" })[o.type]
                local spawnTag = o.type == "kill" and o.tag or (o.params or {}).tag
                if spawnKind and isstring(spawnTag) and spawnTag ~= "" then
                    local spawned, hostileWards = false, false
                    for _, node in pairs(d.nodes or {}) do
                        local lists = { node.effects }
                        for _, effects in pairs(node.events or {}) do
                            lists[#lists + 1] = effects
                        end
                        for _, effects in ipairs(lists) do
                            for _, effect in ipairs(effects or {}) do
                                local kindMatches = effect.id == spawnKind or o.type == "destroy" and effect.id == "spawn_npc"
                                local ward = o.type == "protect" or o.type == "escort"
                                local hostile = effect.id == "spawn_npc" and ((effect.params or {}).relationship or "hostile") == "hostile"
                                if kindMatches and ((effect.params or {}).tag or "target") == spawnTag then
                                    if ward and hostile then
                                        hostileWards = true
                                    else
                                        spawned = true
                                    end
                                end
                            end
                        end
                    end
                    local spawnTitle = (Q.FeatureActions[spawnKind] or { title = spawnKind }).title
                    if spawned or hostileWards then
                        info(Q.L("The goal follows objects with the tag \"%s\". The player sees markers above them%s", spawnTag, (o.type == "protect" or o.type == "escort") and Q.L(" and a health bar.") or "."))
                        if spawned and hostileWards then
                            info(Q.L("Hostile NPCs with the same tag count as attackers: their death does not fail the goal."))
                        elseif not spawned then
                            local warning = info(Q.L("All NPCs with the tag \"%s\" are created hostile: they will attack the player, and the death of any of them fails the goal. Set the protected NPC to \"Friendly\" and give attackers their own tag.", spawnTag))
                            warning:SetTextColor(Q.Theme.yellow)
                        end
                    else
                        local ward = (o.type == "protect" or o.type == "escort") and Q.L(" (friendly or neutral)") or ""
                        local warning = info(Q.L("The quest has no \"%s\" action%s with the tag \"%s\". Without it %s", spawnTitle, ward, spawnTag, o.type == "kill" and Q.L("the goal will not count any NPC.") or Q.L("the goal will fail at once.")))
                        warning:SetTextColor(Q.Theme.yellow)
                        compactButton(Q.L("Add \"%s\" with the tag \"%s\" to the start of the step", spawnTitle, spawnTag), function()
                            snapshot()
                            stage.events = stage.events or {}
                            stage.events.enter = stage.events.enter or {}
                            local params = Q.FeatureParams(spawnKind, {})
                            local pos = LocalPlayer():GetPos()
                            params.x, params.y, params.z = math.Round(pos.x), math.Round(pos.y), math.Round(pos.z)
                            params.tag = spawnTag
                            if spawnKind == "spawn_npc" then
                                local hostile = o.type == "kill" or o.type == "destroy"
                                params.class = hostile and o.class and o.class ~= "*" and Q.SpawnClassAllowed(o.class, "npc") and o.class or hostile and "npc_combine_s" or "npc_citizen"
                                params.relationship = hostile and "hostile" or "friendly"
                                params.health = hostile and 0 or 200
                            elseif spawnKind == "spawn_entity" then
                                params.health = 100
                            end
                            table.insert(stage.events.enter, { id = spawnKind, params = params })
                            E.event = "enter"
                            changed()
                            E.Inspect()
                            notification.AddLegacy(Q.L("Action added: on the right, \"When the goal starts\". The position is your current one."), NOTIFY_GENERIC, 5)
                        end, { icon = "user-plus" })
                    end
                end
                if o.type == "dialogue" then
                    pickerField(Q.L("TalkSmith Actor"), o, "actor", nil, Q.L("dialogue:<ID of the Actor's dialogue>"), npcItems(true))
                    pickerField(Q.L("Dialogue"), o, "dialogue", nil, Q.L("The dialogue the Actor opens at this step"), dialogueItems())
                    pickerField(Q.L("Line with the needed answer"), o, "node", nil, Q.L("Choose a line of the dialogue"), nodeItems(o, "dialogue"))
                    pickerField(Q.L("Answer"), o, "choice", "number", Q.L("Empty: any answer to this line"), answerItems(o, "dialogue", "node"))
                    dialogueNodes(o.dialogue)
                    describeDialogue(o.actor, o.dialogue, o.node, o.choice)
                    compactButton(Q.L("Choose an Actor in the world"), function()
                        E.BeginWorldAim({ op = "capture", mode = "aim" }, o, Q.L("Goal Actor"))
                    end, { icon = "crosshair" })
                    info(Q.L("While the goal is active, the Actor opens this dialogue for the player (E at the NPC or a button in the journal). The goal counts after the chosen answer."))
                end
                if Q.InList(o.type, { "reach", "enter", "leave", "stay", "collect", "escort" }) then
                    placement(o)
                end
                if #stage.objectives > 1 then
                    button(Q.L("Delete task %s", i), function()
                        snapshot()
                        table.remove(stage.objectives, i)
                        if stage.mode == "n" then
                            stage.required = math.min(stage.required or 1, #stage.objectives)
                        end
                        changed()
                        E.Inspect()
                    end, { quiet = true, danger = true, icon = "trash" })
                end
            end
        end
        local addTask = compactButton(Q.L("+ Task in this step"), function()
            if #stage.objectives >= 16 then
                return
            end
            groupedMenu(Q.ObjectiveTypes, objectiveGroups, function(kind)
                snapshot()
                local objective = {
                    id = uniqueObjectiveID(d),
                    type = kind,
                    title = displayNames[kind] or Q.L("New task"),
                    target = Q.InList(kind, { "timer", "stay", "protect" }) and 10 or 1,
                }
                objective.params = objectiveDefaults(kind)
                if kind == "kill" then
                    objective.class = "npc_zombie"
                    objective.owned = false
                end
                if kind == "use" then
                    objective.class = "prop_physics"
                end
                if kind == "collect" or kind == "deliver" then
                    objective.item = "item"
                end
                if kind == "talk" or kind == "deliver" then
                    objective.actor = d.settings.offer ~= "" and d.settings.offer or "giver"
                end
                stage.objectives[#stage.objectives + 1] = objective
                E.activeObjective = #stage.objectives
                E.revealTask = true
                changed()
                E.Inspect()
            end)
        end)
        Q.PaintCard(addTask, { add = true, title = Q.L("Add a task to this step") })
        panel = E.eventInspector
        heading(Q.L("Time"))
        field(Q.L("Time limit for the step, sec"), stage, "timeout", "number", nil, Q.L("Empty: no limit"))
        heading(Q.L("Actions"))
        local events = { "enter", "progress", "complete", "exit", "fail", "cancel" }
        local eventLabels = {
            enter = Q.L("When the goal starts"),
            progress = Q.L("On progress"),
            complete = Q.L("When done"),
            exit = Q.L("On leaving"),
            fail = Q.L("On failure"),
            cancel = Q.L("On cancel"),
        }
        stage.events = stage.events or {}
        local phase = { value = E.event or "enter" }
        local eventPicker = field(Q.L("When to run"), phase, "value", nil, events)
        eventPicker:Clear()
        for _, event in ipairs(events) do
            local count = istable(stage.events[event]) and #stage.events[event] or 0
            eventPicker:AddChoice(eventLabels[event] .. (count > 0 and (" · " .. count) or ""), event)
        end
        eventPicker:SetValue(eventLabels[phase.value] or eventLabels.enter)
        eventPicker.OnSelect = function(_, _, _, event)
            E.event = event
            E.Inspect()
        end
        local event = phase.value
        stage.events[event] = stage.events[event] or {}
        effects(stage.events[event], false)
        heading(Q.L("What next"))
        stage.routing = stage.routing or { mode = "next" }
        local route = stage.routing
        local routePicker = field(Q.L("How the quest continues"), route, "mode", nil, { "next", "goto", "random", "condition", "finish" })
        routePicker:Clear()
        for _, mode in ipairs({ "next", "goto", "random", "condition", "finish" }) do
            routePicker:AddChoice(mode == "finish" and Q.L("Finish the quest") or displayNames[mode], mode)
        end
        routePicker:SetValue(route.mode == "finish" and Q.L("Finish the quest") or displayNames[route.mode])
        if route.mode ~= "next" then
            stage.max_visits = stage.max_visits or 1
        end
        local choices, labels = { rewardID }, { [rewardID] = Q.L("Finish and give the reward") }
        for index, step in ipairs(steps) do
            if step.id ~= selected.id then
                choices[#choices + 1] = step.id
                labels[step.id] = Q.L("Step %s · %s", index, step.node.objectives[1].title or step.node.title)
            end
        end
        local function destination(label, object, key)
            local combo = field(label, object, key, nil, choices)
            combo:SetValue(labels[object[key]] or Q.L("Choose a step"))
            combo:Clear()
            for _, id in ipairs(choices) do
                combo:AddChoice(labels[id], id)
            end
        end
        if route.mode == "goto" then
            destination(Q.L("Next step"), route, "target")
        elseif route.mode == "finish" then
            route.target = rewardID
            info(Q.L("The remaining steps are skipped; the quest goes to the reward."))
        elseif route.mode == "random" then
            route.targets = route.targets or {}
            info(Q.L("Add options; a bigger weight means a bigger chance."))
            for _, id in ipairs(choices) do
                switchRow(labels[id], route.targets[id] ~= nil, function(value)
                    snapshot()
                    route.targets[id] = value and 1 or nil
                    changed()
                    E.Inspect()
                end)
                if route.targets[id] then
                    field(Q.L("Option weight"), route.targets, id, "number", nil, Q.L("Bigger is more likely"))
                end
            end
        elseif route.mode == "condition" then
            route.condition = route.condition
                or {
                    id = "variable",
                    params = {
                        name = "progress",
                        comparison = "ge",
                        value = 1,
                    },
                }
            local conditionIDs = {}
            for _, id in ipairs(Q.SortedKeys(Q.Conditions)) do
                if offered((Q.FeatureConditions or {})[id], id == route.condition.id) then
                    conditionIDs[#conditionIDs + 1] = id
                end
            end
            local conditionPicker = field(Q.L("Condition"), route.condition, "id", nil, conditionIDs)
            conditionPicker.OnSelect = function(_, _, _, id)
                snapshot()
                route.condition.id = id
                route.condition.params = {}
                local definition = (Q.FeatureConditions or {})[id]
                for key, spec in pairs(definition and definition.fields or {}) do
                    route.condition.params[key] = spec.default
                end
                if id == "team" then
                    route.condition.params.team = LocalPlayer():Team()
                end
                if id == "completed" then
                    route.condition.params.quest = "previous_quest"
                end
                changed()
                E.Inspect()
            end
            local definition = (Q.FeatureConditions or {})[route.condition.id]
            local specs = definition and definition.fields
                or route.condition.id == "team" and { team = { label = Q.L("Team ID"), type = "number", picker = "team" } }
                or { quest = { label = Q.L("ID of the completed quest"), type = "string" } }
            route.condition.params = route.condition.params or {}
            for _, key in ipairs(Q.SortedKeys(specs)) do
                local spec = specs[key]
                specField(spec, route.condition.params, key)
            end
            destination(Q.L("Condition is met"), route, "yes")
            destination(Q.L("Condition is not met"), route, "no")
        end
        if route.mode ~= "next" then
            field(Q.L("Maximum visits to this step"), stage, "max_visits", "number", nil, Q.L("Protects from endless loops"))
        end
        return
    end
    if E.view == "rewards" then
        if not steps then
            info(Q.L("Custom quest: %s. The rewards were left unchanged.", tostring(rewardID)))
            return
        end
        local reward = d.nodes[rewardID]
        effects(reward.effects, true)
        return
    end
    if E.view == "map" then
        -- The tab follows the open quest: its offer NPC (or turn-in NPC) is
        -- selected and its current look is fetched from the map by ID.
        if E.npcQuest ~= d.id then
            E.npcQuest = d.id
            E.placeKind = "giver"
            E.placeSaved = {}
            E.npcID = d.settings.offer ~= "" and d.settings.offer
                or (d.settings.turnin or "") ~= "" and d.settings.turnin
                or "giver"
            E.npcDraft = Q.NPCDefaults()
            E.npcFetchedID = nil
            E.npcRequested = nil
        end
        -- The tab edits either a quest NPC or a quest board; both share the
        -- settings format, each kind keeps its own selection.
        local board = E.placeKind == "board"
        local function switchKind(kind)
            E.CommitFields()
            E.placeSaved = E.placeSaved or {}
            E.placeSaved[E.placeKind or "giver"] = { id = E.npcID, draft = E.npcDraft, fetched = E.npcFetchedID, requested = E.npcRequested, found = E.npcFound }
            E.placeKind = kind
            local saved = E.placeSaved[kind]
            if saved then
                E.npcID, E.npcDraft, E.npcFetchedID, E.npcRequested, E.npcFound = saved.id, saved.draft, saved.fetched, saved.requested, saved.found
            else
                local offerIsBoard = false
                for _, entry in ipairs(references.boards or {}) do
                    offerIsBoard = offerIsBoard or entry.id == d.settings.offer
                end
                E.npcID = kind == "board" and (offerIsBoard and d.settings.offer or (E.npcBoards or {})[1] or "board") or "giver"
                E.npcDraft = kind == "board" and Q.BoardDefaults() or Q.NPCDefaults()
                E.npcFetchedID = nil
                E.npcRequested = nil
            end
            E.Inspect()
        end
        segmented({
            { "giver", Q.L("Quest NPC"), "user-focus" },
            { "board", Q.L("Quest board"), "clipboard-text" },
        }, E.placeKind or "giver", switchKind)
        if E.npcRequested ~= E.npcID and Q.SafeID(E.npcID or "") then
            E.npcRequested = E.npcID
            request({ op = "npc_get", id = E.npcID })
        end
        E.npcDraft = E.npcDraft or (board and Q.BoardDefaults() or Q.NPCDefaults())
        local npc = E.npcDraft
        npc.sequences = npc.sequences or {}
        local preview
        local function refreshPreview()
            if not IsValid(preview) then
                return
            end
            if preview:GetModel() ~= npc.model then
                preview:SetPreviewModel(npc.model)
            end
            preview:SetPreviewScale(npc.scale)
            preview:SetPreviewSkin(npc.skin)
            preview.previewBodygroups = {}
            local ent = preview:GetEnt()
            if IsValid(ent) then
                for i = 0, ent:GetNumBodyGroups() - 1 do
                    ent:SetBodygroup(i, 0)
                end
            end
            local i = 0
            for value in npc.bodygroups:gmatch("%d+") do
                preview:SetPreviewBodygroup(i, tonumber(value))
                i = i + 1
            end
            preview:SetPreviewSequence(npc.sequence)
        end
        formContext = {
            record = function() end,
            change = function()
                refreshPreview()
                -- A new ID loads that NPC; rebuild after the focus change ends.
                if E.npcID ~= E.npcRequested then
                    timer.Simple(0, function()
                        if E.view == "map" then
                            E.Inspect()
                        end
                    end)
                end
            end,
            refresh = function()
                E.Inspect()
            end,
            commit = true,
        }
        local identity = E
        E.npcID = E.npcID or "giver"
        local function settings()
            E.CommitFields()
            local value, reason = Q.NormalizeNPC(npc, board and Q.BoardDefaults or nil)
            if not value then
                notification.AddLegacy(reason, NOTIFY_ERROR, 5)
                return
            end
            if not Q.SafeID(E.npcID) then
                notification.AddLegacy(board and Q.L("Enter the board ID") or Q.L("Enter the NPC ID"), NOTIFY_ERROR, 5)
                return
            end
            return value
        end
        local function chooseModel(value)
            npc.model = value
            npc.skin = 0
            npc.bodygroups = ""
            npc.sequence = ""
            npc.sequences = {}
            E.Inspect()
        end
        local function slider(label, key, min, max, decimals)
            heading(label, true)
            local control = Q.UI.Slider(panel, {
                min = min,
                max = max,
                decimals = decimals or 0,
                value = tonumber(npc[key]) or min,
                onChange = function(value)
                    npc[key] = value
                    refreshPreview()
                end,
            })
            control:Dock(TOP)
            control:DockMargin(0, 0, 0, 10)
        end
        -- Keep the preview outside the settings scroll canvas.
        local npcWorkspace = vgui.Create("DPanel", panel)
        npcWorkspace:Dock(TOP)
        npcWorkspace:SetTall(480)
        npcWorkspace.Paint = function() end
        local previewColumn = vgui.Create("DPanel", npcWorkspace)
        previewColumn.Paint = function() end
        local settingsScroll = Q.Scroll(vgui.Create("DScrollPanel", npcWorkspace))
        settingsScroll:GetCanvas():DockPadding(0, 0, 12, 12)
        E.npcSettingsScroll = settingsScroll
        local outerPanel = panel
        local function npcColumns(left, right)
            panel = previewColumn
            left()
            panel = settingsScroll
            right()
            panel = outerPanel
        end
        npcColumns(function()
            heading(board and Q.L("Quest board") or Q.L("Quest NPC"))
            local idEntry = field(board and Q.L("Board ID") or Q.L("NPC ID"), identity, "npcID", nil, nil, board and Q.L("Quests that name this board are taken here") or Q.L("Links the NPC to taking, hand-in and goals"))
            local idHost = idEntry:GetParent()
            local pickActor = Q.Button(idHost, "", function()
                E.CommitFields()
                local menu = Q.UI.CreateMenu and Q.UI.CreateMenu(math.max(U(300), idHost:GetWide())) or Q.Menu()
                if menu.AddHeader then
                    menu:AddHeader(board and Q.L("Quest boards on the map") or Q.L("Quest NPCs on the map"))
                end
                local roles = {}
                if d.settings.offer ~= "" then
                    roles[d.settings.offer] = Q.L("taking")
                end
                if (d.settings.turnin or "") ~= "" then
                    roles[d.settings.turnin] = roles[d.settings.turnin] and Q.L("taking and hand-in") or Q.L("hand-in")
                end
                local placed = board and E.npcBoards or E.npcActors or {}
                for _, id in ipairs(placed) do
                    menuOption(menu, id .. (roles[id] and (Q.L("  ·  %s for this quest", roles[id])) or ""), function()
                        E.npcID = id
                        E.Inspect()
                    end, id == E.npcID and "check" or (board and "clipboard-text" or "user-focus"))
                end
                if #placed == 0 then
                    local empty = menu:AddOption(board and Q.L("There are no quest boards on the map") or Q.L("There are no quest NPCs on the map"))
                    if empty and empty.SetEnabled then
                        empty:SetEnabled(false)
                    end
                end
                if idHost.LocalToScreen then
                    local x, y = idHost:LocalToScreen(0, idHost:GetTall() + 2)
                    menu:Open(x, y)
                else
                    menu:Open()
                end
            end, U(30), { quiet = true, icon = "caret-down" })
            pickActor:Dock(RIGHT)
            pickActor:DockMargin(0, 0, 0, U(3))
            Q.UI.SetTooltip(pickActor, Q.L("Choose an NPC from the map"))
            local noun = board and Q.L("Board") or "NPC"
            if E.npcFetchedID ~= E.npcID then
                info(Q.L("Loading \"%s\" from the map…", tostring(E.npcID)))
            elseif E.npcFound then
                info(Q.L("%s \"%s\" is on the map: its current settings are shown.", noun, E.npcID))
            else
                info(Q.L("%s \"%s\" is not on the map. Set it up and press \"%s\".", noun, tostring(E.npcID), board and Q.L("Place a board at the crosshair") or Q.L("Place an NPC at the crosshair")))
            end
            if board and E.npcFound and d.settings.offer ~= E.npcID then
                compactButton(Q.L("Offer this quest on the board \"%s\"", E.npcID), function()
                    snapshot()
                    d.settings.offer = E.npcID
                    changed()
                    E.Inspect()
                end, { icon = "flag" })
            elseif board and E.npcFound then
                info(Q.L("This quest is offered on this board. General quests (with no NPC set) are shown on every board."))
            end
            preview = Q.NPCEditor.BuildModelPreview(panel)
            preview:Dock(FILL)
            preview:SetTall(430)
            preview:DockMargin(0, 8, 0, 12)
            preview:SetPreviewModel(npc.model)
            refreshPreview()
        end, function()
            E.npcTab = E.npcTab or "identity"
            if board and E.npcTab == "animation" then
                E.npcTab = "identity"
            end
            local tabs = {
                { "identity", board and Q.L("Sign") or Q.L("Name"), "pencil-simple" },
                { "appearance", board and Q.L("Model") or Q.L("Look"), board and "clipboard-text" or "user-focus" },
            }
            if not board then
                tabs[3] = { "animation", Q.L("Animations"), "play" }
            end
            segmented(tabs, E.npcTab, function(id)
                E.CommitFields()
                E.npcTab = id
                E.Inspect()
            end)
            if E.npcTab == "identity" then
                heading(board and Q.L("Sign above the board") or Q.L("Name and interaction"))
                field(board and Q.L("Title") or Q.L("Name"), npc, "name")
                field(Q.L("Subtitle"), npc, "subtitle", nil, nil, board and Q.L("Shown when there are no new quests") or Q.L("Line under the name, optional"))
                field(board and Q.L("Show the sign above the board") or Q.L("Show the name above the NPC"), npc, "show_name", "bool")
                if board then
                    info(Q.L("Above the board players see an icon, the title and the number of quests they can take; a board with quests glows softly."))
                end
                slider(Q.L("Sign height"), "name_offset", 20, 160)
                slider(Q.L("Interaction distance"), "distance", 64, 512)
                info(board and Q.L("Settings are applied to the board with the buttons at the bottom of the page.") or Q.L("Settings are applied to the NPC with the buttons at the bottom of the page."))
            elseif E.npcTab == "appearance" then
                heading(Q.L("Model and body parts"))
                local modelEntry = field(Q.L("Model path"), npc, "model", nil, nil, "models/….mdl")
                local commitModel = modelEntry.OnLoseFocus
                modelEntry.OnLoseFocus = function()
                    local old = npc.model
                    commitModel()
                    if npc.model ~= old then
                        chooseModel(npc.model)
                    end
                end
                compactButton(Q.L("Choose a model from the list"), function()
                    E.CommitFields()
                    Q.NPCEditor.OpenPicker("model", npc.model, npc.model, chooseModel, npc)
                end)
                compactButton(Q.L("Model of the object under the crosshair"), function()
                    E.CommitFields()
                    local ent = LocalPlayer():GetEyeTrace().Entity
                    local model = IsValid(ent) and ent:GetModel()
                    if not model or not Q.NPCEditor.IsAvailableModel(model) then
                        notification.AddLegacy(Q.L("Point at an object with a model"), NOTIFY_ERROR, 4)
                        return
                    end
                    chooseModel(model)
                end)
                slider(Q.L("Scale"), "scale", 0.25, 4, 2)
                local ent = preview:GetEnt()
                if IsValid(ent) then
                    local skins = ent:SkinCount()
                    if skins > 1 then
                        slider(Q.L("Skin"), "skin", 0, skins - 1)
                    else
                        info(Q.L("The model has only one skin."))
                    end
                    local parts = 0
                    for id = 0, ent:GetNumBodyGroups() - 1 do
                        local count = ent:GetBodygroupCount(id)
                        if count > 1 then
                            parts = parts + 1
                            local values = {}
                            for v in npc.bodygroups:gmatch("%d+") do
                                values[#values + 1] = tonumber(v)
                            end
                            heading(ent:GetBodygroupName(id), true)
                            local control = Q.UI.Slider(panel, {
                                min = 0,
                                max = count - 1,
                                decimals = 0,
                                value = values[id + 1] or 0,
                                onChange = function(value)
                                    local groups = {}
                                    for v in npc.bodygroups:gmatch("%d+") do
                                        groups[#groups + 1] = tonumber(v)
                                    end
                                    for i = 1, ent:GetNumBodyGroups() do
                                        groups[i] = groups[i] or 0
                                    end
                                    groups[id + 1] = math.floor(value)
                                    npc.bodygroups = table.concat(groups, " ")
                                    refreshPreview()
                                end,
                            })
                            control:Dock(TOP)
                            control:DockMargin(0, 0, 0, 10)
                        end
                    end
                    if parts == 0 then
                        info(Q.L("The model has no body parts to change."))
                    end
                end
            else
                heading(Q.L("Idle animation"))
                info(npc.sequence ~= "" and npc.sequence or Q.L("Automatic"))
                compactButton(Q.L("Choose an animation"), function()
                    E.CommitFields()
                    Q.NPCEditor.OpenPicker("animation", npc.model, npc.sequence, function(value)
                        npc.sequence = value
                        E.Inspect()
                    end, npc)
                end)
                heading(Q.L("Random animations"))
                info(
                    Q.L("The NPC picks the next animation from the list when the previous one ends. Empty list: the idle animation.")
                )
                for i, name in ipairs(npc.sequences) do
                    local row = vgui.Create("DPanel", panel)
                    row:Dock(TOP)
                    row:SetTall(34)
                    row:DockMargin(0, 0, 0, 6)
                    row.Paint = function() end
                    local remove = Q.Button(row, "×", function()
                        table.remove(npc.sequences, i)
                        E.Inspect()
                    end, 34, { danger = true, quiet = true })
                    remove:Dock(RIGHT)
                    local play = Q.Button(row, name, function()
                        preview:SetPreviewSequence(name)
                    end)
                    play:Dock(FILL)
                    play:DockMargin(0, 0, 8, 0)
                end
                compactButton(Q.L("Add animation"), function()
                    Q.NPCEditor.OpenPicker("animation", npc.model, "", function(value)
                        if value ~= "" and #npc.sequences < 32 and not Q.InList(value, npc.sequences) then
                            npc.sequences[#npc.sequences + 1] = value
                        end
                        E.Inspect()
                    end, npc)
                end)
            end
        end)
        local actions = vgui.Create("DPanel", panel)
        actions:Dock(TOP)
        actions:SetTall(104)
        actions.Paint = function() end
        local controls = {}
        local function action(label, fn, options)
            controls[#controls + 1] = Q.Button(actions, label, fn, nil, options)
        end
        action(board and Q.L("Place a board at the crosshair") or Q.L("Place an NPC at the crosshair"), function()
            local value = settings()
            if value then
                E.BeginWorldAim({ op = "place", id = E.npcID, kind = board and "board" or "giver", settings = value }, nil, board and Q.L("Place for the board") or Q.L("Place for the NPC"))
            end
        end, { accent = true, icon = board and "clipboard-text" or "user-plus" })
        action(board and Q.L("Apply to the board with this ID") or Q.L("Apply to the NPC with this ID"), function()
            local value = settings()
            if value then
                request({ op = "npc_update", id = E.npcID, settings = value })
            end
        end)
        action(Q.L("Load the NPC or board under the crosshair"), function()
            E.BeginWorldAim({ op = "npc_read" }, nil, Q.L("Choose a quest NPC or a board"))
        end, { icon = "crosshair" })
        action(board and Q.L("Delete the board under the crosshair") or Q.L("Delete the NPC under the crosshair"), function()
            E.BeginWorldAim({ op = "remove_placement" }, nil, board and Q.L("Board to delete") or Q.L("NPC to delete"))
        end, { danger = true, quiet = true, icon = "user-minus" })
        actions.PerformLayout = function(self, w)
            local count = w >= 900 and 3 or w >= 560 and 2 or 1
            local width = math.floor((w - 12 * (count - 1)) / count)
            for i, control in ipairs(controls) do
                control:SetPos(((i - 1) % count) * (width + 12), math.floor((i - 1) / count) * 52)
                control:SetSize(width, 40)
            end
            local height = math.ceil(#controls / count) * 52
            if self:GetTall() ~= height then
                self:SetTall(height)
            end
        end
        npcWorkspace.PerformLayout = function(self, w, h)
            local left = math.floor((w - 24) * 0.46)
            previewColumn:SetPos(0, 0)
            previewColumn:SetSize(left, h)
            settingsScroll:SetPos(left + 24, 0)
            settingsScroll:SetSize(w - left - 24, h)
        end
        npcWorkspace.Think = function(self)
            -- Small screens scroll the page instead of squeezing the preview away.
            local height = math.max(Q.U(560), E.inspector:GetTall() - actions:GetTall() - 48 - Q.U(58))
            if self:GetTall() ~= height then
                self:SetTall(height)
                self:InvalidateLayout(true)
            end
        end
        npcWorkspace:Think()
        return
    end
end

function E.Inspect()
    if not IsValid(E.inspector) then
        return
    end
    -- The section hub was replaced by the tabs.
    if E.view == "overview" then
        E.view = "quest"
    end
    local page = table.concat({
        E.view or "",
        E.doc and E.doc.id or "",
        -- Choosing another task of the same step keeps the place on the page.
        E.activeStep or "",
        -- The settings tabs sit in the middle of one page, so they keep it too.
    }, ":")
    local offsets = {}
    for i, scroll in ipairs({ E.inspector, E.eventInspector, E.npcSettingsScroll }) do
        local bar = IsValid(scroll) and scroll:GetVBar()
        offsets[i] = E.layoutPage == page and IsValid(bar) and bar:GetScroll() or 0
    end
    offsets[1] = E.restoreOffset or offsets[1]
    E.restoreOffset = nil
    buildInspector()
    settleLayout(E.root)
    if E.revealTask and E.view == "objective" and IsValid(E.taskHeading) then
        -- A new task: show its settings from the start.
        local _, y = E.taskHeading:GetPos()
        offsets[1] = math.max(0, y - Q.U(12))
    end
    E.revealTask = nil
    if E.view == "server" and offsets[1] > 0 then
        -- A shorter settings tab gets free space below, so the tabs stay under
        -- the cursor instead of sliding down.
        local missing = offsets[1] + E.inspector:GetTall() - E.inspector:GetCanvas():GetTall()
        if missing > 0 then
            local space = vgui.Create("DPanel", E.inspector)
            space:Dock(TOP)
            space:SetTall(missing)
            space.Paint = function() end
            settleLayout(E.inspector)
        end
    end
    for i, scroll in ipairs({ E.inspector, E.eventInspector, E.npcSettingsScroll }) do
        local bar = scroll:GetVBar()
        if IsValid(bar) then
            -- A scroll created by this rebuild (NPC settings) has no saved offset.
            bar:SetScroll(offsets[i] or 0)
            scroll:InvalidateLayout(true)
        end
    end
    E.layoutPage = page
end

local codes = Q.Localize({
    encode_failed = "Could not prepare the data for saving",
    write_failed = "Could not write the file on the server",
    backup_failed = "Could not make a backup copy",
    stored_document_requires_recovery = "The quest file is damaged and needs recovery",
    snapshot_requires_recovery = "The quest version needs recovery",
    definition_limit = "The server's quest limit has been reached",
    document_too_large = "The quest is larger than allowed",
    access_saved = "Server settings saved",
    access_invalid = "Could not save the server settings: check the values",
    permission_denied = "Not enough rights",
    quest_deleted = "The quest was deleted on the server",
    revision_conflict = "The server has a newer revision · choose which version to keep",
    style_saved = "Appearance saved and sent to players",
    placement_removed = "NPC removed from the map",
    placement_file_requires_recovery = "The NPC placement file needs recovery",
    saved = "Draft saved",
    published = "Quest published",
    valid = "The check found no mistakes",
    test_started = "Test started",
    deleted = "Quest deleted · a copy stays in the \"deleted\" folder on the server",
    validation_failed = "Fix the problems before publishing",
}, true)
-- Server codes in the author's language; ready sentences pass through.
local function codeText(code)
    if codes[code] then
        return codes[code]
    end
    local text = Q.ReasonText(code) -- Translates ready sentences.
    return text ~= "" and text or Q.L("The action could not be done (%s)", tostring(code))
end
local fileProblems = Q.Localize({
    validation_failed = "The quest file was not loaded: it has mistakes",
    incompatible_or_corrupt = "The quest file is damaged or made by another version",
    too_large = "The quest file is too large",
}, true)

C.Receive("tsq_editor_data", function(data)
    if data.catalog then
        -- Another author saved, published or deleted a quest: only the list changes.
        E.catalog = data.catalog
        if IsValid(E.root) then
            E.RefreshList()
        end
        return
    end
    if data.open then
        C.EditorAuthorized = true
        Q.Studio.Open("quests")
    end
    -- A save can finish after the editor was closed: keep the new revision,
    -- or the next save from this document is refused as a conflict.
    if data.code == "saved" and data.document and E.doc and E.doc.id == data.document.id then
        E.revision = data.document.meta.revision or E.revision
        E.doc.meta.revision = E.revision
        E.saving = false
        E.conflictRetry = nil
    end
    if not IsValid(E.root) then
        if data.code then
            notification.AddLegacy(codeText(data.code), data.ok and NOTIFY_GENERIC or NOTIFY_ERROR, 4)
        end
        return
    end
    if data.code == "saved" and data.document then
        local id = data.document.id
        local current = E.doc and E.doc.id == id
        -- An autosave can run while the server answers: for the open quest the
        -- edits decide, not the number of local writes.
        local clean = current and (E.changeSequence == E.saveChangeSequence[id] or sameDocument(E.doc, data.document))
            or not current and E.localWriteVersion[id] == E.saveWriteVersion[id]
        if clean then
            E.pendingLocal[id] = nil
            file.Delete("talksmith_quests_drafts/" .. id .. ".pending.txt")
        elseif current and E.pendingLocal[id] then
            -- Newer local edits stay pending; rebase them on the saved revision.
            E.SaveLocal()
        end
    end
    E.catalog = data.list or E.catalog or {}
    if data.quest_warnings then
        E.questWarnings = {}
        for _, warning in ipairs(data.quest_warnings) do
            E.questWarnings[warning.id] = Q.T(warning.message)
        end
    end
    if data.deleted then
        E.Forget(data.deleted)
    end
    E.RefreshList()
    if data.code == "saved" or data.ok == false then
        E.saving = false
    end
    if data.access then
        E.access = data.access
    end
    if data.style then
        E.style = data.style
        if data.code == "style_saved" then
            E.styleDraft = nil
        end
    end
    E.references = data.references or E.references
    if data.document then
        if data.loaded or not E.doc then
            load(data.document)
        elseif data.document.id == E.doc.id then
            local editedSinceSave = data.code == "saved" and E.changeSequence ~= E.saveChangeSequence[data.document.id]
            if editedSinceSave or sameDocument(E.doc, data.document) then
                -- Same content: keep the page, its controls and the undo history.
                E.revision = data.document.meta.revision or E.revision
                E.doc.meta.revision = E.revision
                if not editedSinceSave and (data.code == "saved" or data.code == "published") then
                    E.dirty = false
                end
            else
                load(data.document, true)
            end
        end
    end
    if E.publishAfterSave and data.code then
        local id = E.publishAfterSave
        E.publishAfterSave = nil
        if data.code == "saved" and data.document and E.doc and E.doc.id == id and data.document.id == id and not E.dirty then
            local revision = E.revision
            timer.Simple(0.25, function()
                if E.doc and E.doc.id == id and E.revision == revision and not E.dirty then
                    request({ op = "publish", id = id, revision = revision })
                end
            end)
        elseif data.code == "saved" then
            notification.AddLegacy(
                Q.L("The quest changed while it was being saved. Press \"Publish\" again."),
                NOTIFY_ERROR,
                5
            )
        end
    end
    if data.conflict then
        E.conflict = data.conflict
        E.saving = false
        local server = data.conflict
        local serverRevision = istable(server.meta) and server.meta.revision or 0
        local mine = istable(server.meta) and server.meta.author == LocalPlayer():SteamID64()
        if E.doc and E.doc.id == server.id then
            if mine and not E.conflictRetry and not data.publishing then
                -- The server copy is this author's own earlier save (another
                -- session, a local draft): continue on top of it silently.
                E.conflictRetry = true
                E.revision = serverRevision
                E.doc.meta.revision = serverRevision
                E.Save()
            else
                E.conflictRetry = nil
                local id = server.id
                Q.UI.Confirm(Q.L("The quest was changed on the server"), Q.L("The server has revision %s%s, you have %s. Your changes are kept on this computer.", serverRevision, mine and "" or Q.L(" by another author"), tostring(E.revision)), {
                    {
                        label = Q.L("Save my version"),
                        accent = true,
                        callback = function()
                            if E.doc and E.doc.id == id then
                                E.revision = serverRevision
                                E.doc.meta.revision = serverRevision
                                E.Save()
                            end
                        end,
                    },
                    {
                        label = Q.L("Open the server version"),
                        callback = function()
                            if E.doc and E.doc.id == id then
                                load(server)
                            end
                        end,
                    },
                    { label = Q.L("Cancel"), quiet = true },
                })
            end
        end
    end
    if data.missing and E.doc and E.doc.id == data.missing then
        local id = data.missing
        E.saving = false
        Q.UI.Confirm(Q.L("The quest was deleted on the server"), Q.L("Another author deleted this quest. Your version is still open here."), {
            {
                label = Q.L("Save it again"),
                accent = true,
                callback = function()
                    if E.doc and E.doc.id == id then
                        E.revision = 0
                        E.doc.meta.revision = 0
                        E.Save()
                    end
                end,
            },
            {
                label = Q.L("Delete here too"),
                danger = true,
                callback = function()
                    E.Forget(id)
                end,
            },
            { label = Q.L("Cancel"), quiet = true },
        })
    end
    if data.actors then
        E.npcActors = data.actors
    end
    if data.boards then
        E.npcBoards = data.boards
    end
    if data.dialogue_nodes and data.dialogue_nodes.id then
        E.dialogueNodes = E.dialogueNodes or {}
        E.dialogueNodes[data.dialogue_nodes.id] = data.dialogue_nodes
        if E.view == "objective" or E.view == "quest" then
            E.Inspect()
        end
    end
    if data.ok and (data.code == "The NPC was saved on the map" or data.code == "NPC settings saved" or data.code == "The board was saved on the map" or data.code == "Board settings saved" or data.code == "placement_removed") then
        -- The map changed: look the NPC up again on the next NPC tab build.
        E.npcRequested = nil
        E.npcFetchedID = nil
        if E.view == "map" then
            E.Inspect()
        end
    end
    if data.npc and data.npc.fetched then
        -- Reply to the NPC tab's lookup; ignore it if the author moved on.
        if data.npc.id == E.npcID then
            E.npcFetchedID = data.npc.id
            E.npcFound = data.npc.found
            if data.npc.found then
                E.npcDraft = placementTexts(data.npc.settings)
                -- An ID of the other kind (a board typed in NPC mode) switches the tab.
                if data.npc.kind and data.npc.kind ~= (E.placeKind or "giver") then
                    E.placeKind = data.npc.kind
                end
            end
            if E.view == "map" then
                E.Inspect()
            end
        end
    elseif data.npc then
        E.placeKind = data.npc.kind or "giver"
        E.npcID = data.npc.id
        E.npcDraft = placementTexts(data.npc.settings)
        E.npcFetchedID = data.npc.id
        E.npcRequested = data.npc.id
        E.npcFound = true
        E.npcQuest = E.doc and E.doc.id
        E.view = "map"
        E.Inspect()
    end
    if data.placement and E.captureTarget and E.captureTarget.itemPoint then
        snapshot()
        addItemPoint(E.captureTarget.itemPoint, data.placement)
        E.captureTarget = nil
        changed()
        E.Inspect()
    elseif data.placement and E.captureTarget then
        snapshot()
        if data.model then
            E.captureTarget.model = data.model
        end
        if data.angles then
            E.captureTarget.angles = data.angles
        end
        E.captureTarget.placement = data.placement
        if data.identity ~= "" then
            E.captureTarget.actor = data.identity
        end
        if data.class ~= "" then
            E.captureTarget.class = data.class
        end
        E.captureTarget = nil
        changed()
        E.Inspect()
    end
    if E.pendingOffer and data.code then
        local pending = E.pendingOffer
        E.pendingOffer = nil
        if data.ok and data.code == "The NPC was saved on the map" and E.doc and E.doc.id == pending.quest and (E.doc.settings.offer or "") == "" then
            snapshot()
            E.doc.settings.offer = pending.id
            changed()
            E.Inspect()
            notification.AddLegacy(Q.L("The NPC was linked to the quest"), NOTIFY_GENERIC, 4)
        end
    end
    E.problems:Clear()
    E.issueCount = 0
    E.SetProblemsVisible(false)
    local issueCount = 0
    for _, issue in ipairs(data.issues or {}) do
        E.problems:AddLine(Q.T(issue.message), issue.path)
        issueCount = issueCount + 1
    end
    -- Files of other quests are not this quest's problems: they are named in
    -- the catalog status instead.
    local unreadable, listed = {}, {}
    for path, message in pairs(data.load_issues or {}) do
        local id = path:match("/([^/]+)%.json$")
        if id and E.doc and E.doc.id == id then
            E.problems:AddLine(fileProblems[message] or Q.T(message), "")
            issueCount = issueCount + 1
        elseif id and not listed[id] then
            listed[id] = true
            unreadable[#unreadable + 1] = id
        end
    end
    table.sort(unreadable)
    if data.load_issues then
        E.unreadable = unreadable
    end
    local warning = E.doc and (E.questWarnings or {})[E.doc.id]
    if warning then
        E.problems:AddLine(warning, "")
        issueCount = issueCount + 1
    end
    E.issueCount = issueCount
    if E.doc and (data.code == "valid" or data.code == "validation_failed") then
        E.validation = { id = E.doc.id, sequence = E.changeSequence, count = issueCount }
    end
    if issueCount > 0 and (data.code == "validation_failed" or data.code == "valid") then
        E.SetProblemsVisible(true)
    end
    if data.code then
        E.status:SetTextColor(data.load_issues and data.load_issues.legacy and Q.Theme.yellow or Q.Theme.dim)
        E.status:SetText(
            os.date("%H:%M")
                .. " · "
                .. codeText(data.code)
                .. (data.load_issues and data.load_issues.legacy and Q.L(" · Quests of an early version are not loaded") or "")
        )
        if data.code ~= "revision_conflict" then
            notification.AddLegacy(codeText(data.code), data.ok and NOTIFY_GENERIC or NOTIFY_ERROR, 4)
        end
    elseif #(E.unreadable or {}) > 0 then
        E.status:SetTextColor(Q.Theme.yellow)
        E.status:SetText(Q.L("Not loaded because of mistakes in the files: %s", table.concat(E.unreadable, ", ")))
    elseif data.load_issues and data.load_issues.legacy then
        E.status:SetTextColor(Q.Theme.yellow)
        E.status:SetText(Q.L("Quests of an early version were found · the files are kept, but not loaded"))
    end
end)

function E.PreviewPlacement()
    if not C.PreviewObjective then
        return
    end
    if not E.doc or E.doc.id ~= C.PreviewQuest then
        C.PreviewQuest = nil
        C.PreviewObjective = nil
        return
    end
    for _, node in pairs(E.doc.nodes or {}) do
        for _, objective in ipairs(node.objectives or {}) do
            if objective.id == C.PreviewObjective then
                return objective.placement
            end
        end
    end
    C.PreviewQuest = nil
    C.PreviewObjective = nil
end

-- Remove the previous scene hook when this file is hot-reloaded.
hook.Remove("PostDrawTranslucentRenderables", "TalksmithQuests.PlacementPreview")

hook.Add("PostDrawHUD", "TalksmithQuests.PlacementPreview", function()
    local p = E.PreviewPlacement()
    if not p or p.map ~= game.GetMap() then
        return
    end
    local position = Q.Position(p)
    local radius = math.Clamp(tonumber(p.radius) or 96, 8, 8192)
    -- Draw after the world, props and viewmodel, retaining the current camera.
    cam.Start3D()
    cam.IgnoreZ(true)
    -- The final argument is writeZ, NOT ignoreZ: false draws through geometry.
    render.DrawWireframeSphere(position, radius, 32, 24, Q.Theme.accent, false)
    cam.IgnoreZ(false)
    cam.End3D()
end)
Q.Studio.Register("quests", {
    contract = 1,
    title = Q.L("Quests"),
    allowed = function()
        if C.EditorAuthorized then
            return true
        end
        request({ op = "open" })
        return false
    end,
    mount = E.Mount,
    open = function(id)
        request({ op = "load", id = id })
    end,
    commands = {
        save = E.Save,
        undo = function()
            restore(E.history, E.future)
        end,
        redo = function()
            restore(E.future, E.history)
        end,
        validate = function()
            if E.doc then
                request({ op = "validate", document = E.doc })
            end
        end,
    },
})

hook.Add("TalksmithQuests.LanguageChanged", "TalksmithQuests.Editor", function()
    if IsValid(E.HelpFrame) then
        E.HelpFrame:Remove()
    end
    if not IsValid(E.root) then
        return
    end
    -- Build the window again in the new language; the open quest, its unsaved
    -- changes and the page stay.
    E.CommitFields()
    Q.UI.ClosePopupMenu()
    local open = E.root:IsVisible() and studioFrame() ~= nil
    local bar = IsValid(E.inspector) and E.inspector:GetVBar()
    local offset = IsValid(bar) and bar:GetScroll() or 0
    E.layoutPage = nil
    E.root:Remove()
    E.root = nil
    Q.Studio.Panels.quests = nil
    Q.Studio.Workspaces.quests.title = Q.L("Quests")
    if open then
        Q.Studio.Open("quests")
        if IsValid(E.root) and IsValid(E.inspector) then
            -- The new window shows the same place of the page.
            settleLayout(studioFrame() or E.root)
            E.restoreOffset = offset
            E.Inspect()
        end
    end
end)

function C.OpenEditor()
    if E.peek then
        -- Minimised with F3: the command brings the window back.
        E.SetPeek(false)
        return
    end
    Q.Studio.Open("quests")
    -- Opening again raises the window: keep the tutorial or dialog above it.
    local modal = Q.UI.GetActiveModalPanel()
    if IsValid(modal) then
        modal:MoveToFront()
    end
end

concommand.Add("talksmith_quest_editor", C.OpenEditor)

hook.Add("AddToolMenuCategories", "TalksmithQuests.MenuCategory", function()
    spawnmenu.AddToolCategory("Utilities", "TalksmithQuests", "Talksmith Quests")
end)

hook.Add("PopulateToolMenu", "TalksmithQuests.Menu", function()
    spawnmenu.AddToolMenuOption("Utilities", "TalksmithQuests", "TalksmithQuestsStudio", "Talksmith Quests Studio", "", "", function(panel)
        panel:Button(Q.L("Open Talksmith Quests Studio"), "talksmith_quest_editor")
    end)
end)

concommand.Add("talksmith_quest_hide_area", function()
    C.PreviewQuest = nil
    C.PreviewObjective = nil
end)
