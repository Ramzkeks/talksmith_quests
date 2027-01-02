local Q = TalksmithQuests
Q.Client.State = { available = {}, active = {}, history = {}, tracked = "" }
local C = Q.Client
local hud = CreateClientConVar("talksmith_quest_hud", "1", true, false)
local markers = CreateClientConVar("talksmith_quest_markers", "1", true, false)
local markerLimit = CreateClientConVar("talksmith_quest_marker_limit", "4", true, false)

local function sendInput(op, id, arg)
    C.Send("tsq_input", { op = op, id = id or "", arg = arg, entity = IsValid(C.Source) and C.Source:EntIndex() or -1 })
end

-- ID used by quest references: a quest NPC's or board's own ID, or
-- "dialogue:<id>" for a TalkSmith Dialogue Actor or an NPC bound to a dialogue.
function C.Identity(ent)
    if not IsValid(ent) then
        return ""
    end
    local id = ent:GetNWString("TSQIdentity")
    if id ~= "" then
        return id
    end
    local speakers = Talksmith and Talksmith.Speakers
    local dialogue
    if speakers and speakers.IsSpeaker and speakers.GetDialogue then
        dialogue = speakers.IsSpeaker(ent) and speakers.GetDialogue(ent)
    elseif ent:GetClass() == "talksmith_actor" and ent.GetDialogueID then
        dialogue = ent:GetDialogueID()
    end
    return isstring(dialogue) and dialogue ~= "" and (Q.DialogueActorPrefix .. dialogue) or ""
end

-- Seconds left until a server deadline. A paused run keeps the same value.
function C.TimeLeft(run, deadline)
    local now = C.ServerNow or os.time()
    if not run.paused then
        now = now + CurTime() - (C.StateAt or CurTime())
    end
    return math.max(0, math.ceil(deadline - now))
end

local timeGoals = { timer = true, stay = true, protect = true }
local function goalAmount(goal)
    if timeGoals[goal.type] then
        return Q.TimeText(goal.target - math.min(goal.target, goal.current or 0))
    end
    return math.floor(goal.current or 0) .. " / " .. goal.target
end

-- All lines of a text that fit the width; a long word gets its own line.
local function textLines(text, font, width)
    surface.SetFont(font)
    local lines, line = {}, ""
    for word in tostring(text or ""):gmatch("%S+") do
        local longer = line == "" and word or line .. " " .. word
        if line ~= "" and surface.GetTextSize(longer) > width then
            lines[#lines + 1] = line
            line = word
        else
            line = longer
        end
    end
    lines[#lines + 1] = line
    return lines
end

function C.OpenJournal(source)
    local W = Q.W
    C.Source = IsValid(source) and source or nil
    if IsValid(C.Journal) then
        C.JournalTab = IsValid(source) and "available" or (#(C.State.active or {}) > 0 and "active" or "available")
        C.SelectedQuest = nil
        C.Journal:SetVisible(true)
        C.Journal:MakePopup()
        C.RefreshJournal()
        return
    end
    local f = Q.Window(Q.L("Quest journal"), math.min(W(1120), ScrW() * 0.9), math.min(W(800), ScrH() * 0.9), "TALKSMITH / QUESTS")
    C.Journal = f
    local top = vgui.Create("DPanel", f)
    top:Dock(TOP)
    top:SetTall(W(46))
    top:DockPadding(W(12), W(8), W(12), W(8))
    Q.PaintPanel(top, Q.Theme.bar, true)
    C.JournalTab = IsValid(source) and "available" or (#(C.State.active or {}) > 0 and "active" or "available")
    local list = Q.CardList(f)
    list:Dock(LEFT)
    list:SetWide(math.Clamp(f:GetWide() * 0.29, W(240), W(320)))
    local detail = Q.Scroll(vgui.Create("DScrollPanel", f))
    detail:Dock(FILL)
    detail:GetCanvas():DockPadding(W(28), W(18), W(28), W(24))
    Q.PaintPanel(detail, Q.Theme.canvas)
    local tabOptions = {}
    local statuses = {
        active = Q.L("In progress"),
        ready = Q.L("Ready to hand in"),
        completed = Q.L("Completed"),
        failed = Q.L("Failed"),
        cancelled = Q.L("Cancelled"),
        abandoned = Q.L("You abandoned it"),
        expired = Q.L("Time is up"),
    }
    local function sourceIdentity()
        return C.Identity(C.Source)
    end
    local function show(q)
        C.SelectedQuest = q and q.id
        list.ActiveID = C.SelectedQuest
        detail:Clear()
        if not q then
            local empty = vgui.Create("DPanel", detail)
            empty:Dock(TOP)
            empty:SetTall(W(260))
            empty.Paint = function(_, w, h)
                Q.UI.DrawIcon("clipboard-text", w / 2 - W(20), W(56), W(40), Q.Theme.dim)
                draw.SimpleText(Q.L("No quests yet"), "Talksmith_E_Title", w / 2, W(124), Q.Theme.text, TEXT_ALIGN_CENTER)
                local hints = {
                    available = Q.L("New quests appear at NPCs and on boards."),
                    active = Q.L("Take a quest on the \"Available\" tab."),
                    history = Q.L("Finished quests will appear here."),
                }
                draw.SimpleText(Q.Fit(hints[C.JournalTab], "Talksmith_E_Body", w - W(24)), "Talksmith_E_Body", w / 2, W(164), Q.Theme.muted, TEXT_ALIGN_CENTER)
            end
            return
        end
        local function label(text, font, height)
            local l = vgui.Create("DLabel", detail)
            l:Dock(TOP)
            l:SetTall(W(height or 30))
            l:SetText(text or "")
            l:SetFont(font or "Talksmith_E_Body")
            l:SetTextColor(Q.Theme.text)
            l:SetWrap(true)
            l:SetAutoStretchVertical(true)
            l:DockMargin(0, 0, 0, W(14))
            return l
        end
        local function button(text, fn, enabled)
            local b = Q.Button(detail, text, fn, nil, {
                accent = text == Q.L("Take quest") or text == Q.L("Hand in quest"),
                danger = text == Q.L("Abandon"),
            })
            b:Dock(TOP)
            b:SetTall(W(30))
            b:DockMargin(0, W(6), 0, 0)
            if enabled ~= nil then
                b:SetEnabled(enabled)
            end
            return b
        end
        label(q.title, "Talksmith_E_Display", 48)
        -- The untouched default description follows the player's language.
        local description = Q.StoredText(q.description or "")
        label(Q.IsStoredText(description) and Q.L(description) or q.description, nil, 70)
        if q.stage and not C.UnnamedStage(q.stage) and q.status ~= "ready" then
            label(q.stage)
        end
        if q.status == "ready" then
            label(Q.L("Goals completed · the quest is ready to hand in"))
        end
        local preview = C.JournalTab == "available"
        local function heading(text)
            -- Spaces of this small font are too narrow between capitals.
            local l = label(string.gsub(text, " ", "  "), "Talksmith_E_Tiny", 18)
            l:SetTextColor(Q.Theme.blue)
            l:DockMargin(0, W(4), 0, W(8))
        end
        local function warning(text)
            label(text):SetTextColor(Q.Theme.yellow)
        end
        -- One goal: the whole title is shown, however many lines it takes.
        local function goalRow(o, last)
            local row = vgui.Create("DPanel", detail)
            row:Dock(TOP)
            row:SetTall(W(preview and 40 or 56))
            row:DockMargin(0, 0, 0, W(last and 16 or 8))
            local amount = (not preview or o.target > 1) and (preview and (timeGoals[o.type] and Q.TimeText(o.target) or "× " .. o.target) or goalAmount(o)) or ""
            local lines, lineHeight = { o.title }, W(20)
            row.PerformLayout = function(s, w)
                surface.SetFont("Talksmith_E_Mono")
                local side = amount ~= "" and surface.GetTextSize(amount) + W(28) or W(12)
                lines = textLines(o.title, "Talksmith_E_Body", w - W(38) - side)
                local _, height = surface.GetTextSize("Щg")
                lineHeight = height + W(4)
                local tall = #lines * lineHeight + W(preview and 20 or 34)
                if s:GetTall() ~= tall then
                    s:SetTall(tall)
                end
            end
            row.Paint = function(_, w, h)
                surface.SetDrawColor(Q.Theme.side)
                surface.DrawRect(0, 0, w, h)
                local done = not preview and o.current >= o.target
                -- The icon, the first line and the amount share one centre line;
                -- the text block is centred above the progress bar.
                local area = preview and h or h - W(14)
                local center = (area - (#lines - 1) * lineHeight) / 2
                Q.UI.DrawIcon(done and "check-circle" or "circle-fill", W(12), math.Round(center - W(8)), W(16), done and Q.Theme.green or Q.Theme.dim)
                for i, line in ipairs(lines) do
                    draw.SimpleText(line, "Talksmith_E_Body", W(38), center + (i - 1) * lineHeight, Q.Theme.text, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
                end
                draw.SimpleText(amount, "Talksmith_E_Mono", w - W(12), center, Q.Theme.muted, TEXT_ALIGN_RIGHT, TEXT_ALIGN_CENTER)
                if not preview then
                    surface.SetDrawColor(Q.Theme.lineSoft)
                    surface.DrawRect(W(12), h - W(13), w - W(24), W(3))
                    surface.SetDrawColor(done and Q.Theme.green or Q.Theme.blue)
                    surface.DrawRect(W(12), h - W(13), (w - W(24)) * math.Clamp(o.current / math.max(1, o.target), 0, 1), W(3))
                end
            end
        end
        if q.reason and q.reason ~= "" then
            warning(q.reason)
        end
        if q.warning then
            warning(q.warning)
        end
        if C.JournalTab == "history" and q.time then
            label(os.date("%d.%m.%Y, %H:%M", q.time)):SetTextColor(Q.Theme.muted)
        end
        if q.map and q.map ~= game.GetMap() then
            warning(Q.L("Paused. The quest continues on the map %s", q.map))
        end
        local goals = {}
        for _, o in ipairs(preview and q.goals or q.objectives or {}) do
            -- "Turn in" is a marker for the HUD, not a goal: the button is below.
            if not o.turnin then
                goals[#goals + 1] = o
            end
        end
        if #goals > 0 then
            heading(Q.L("WHAT TO DO"))
            for i, o in ipairs(goals) do
                goalRow(o, i == #goals)
            end
        end
        local deadline = q.node_deadline or q.deadline
        if deadline then
            local l = label("")
            l.Think = function(s)
                local text = Q.L("Time left: %s", Q.TimeText(C.TimeLeft(q, deadline)))
                if s.TSQText ~= text then
                    s.TSQText = text
                    s:SetText(text)
                end
            end
            l:Think()
        elseif preview and (q.time_limit or 0) > 0 then
            label(Q.L("Time to complete: %s", Q.TimeText(q.time_limit)))
        end
        if q.rewards and q.rewards ~= "" then
            heading(Q.L("REWARD"))
            label(q.rewards)
        end
        if preview then
            local needsNPC = q.offer and q.offer ~= "" and sourceIdentity() ~= q.offer
            if needsNPC then
                label(Q.L("To take the quest, go to the NPC: %s", q.offer_name or Q.L("the quest NPC")))
            end
            button(Q.L("Take quest"), function()
                sendInput("accept", q.id)
            end, q.allowed == true and not needsNPC)
        elseif C.JournalTab == "active" then
            if q.status == "ready" then
                local needsNPC = q.turnin and q.turnin ~= "" and sourceIdentity() ~= q.turnin
                label(
                    needsNPC and (Q.L("Hand in the quest to the NPC: %s", q.turnin_name or Q.L("the quest NPC")))
                        or Q.L("Press the button to finish the quest and get the reward")
                )
                button(Q.L("Hand in quest"), function()
                    sendInput("turnin", q.id)
                end, not needsNPC)
            end
            for _, key in ipairs(Q.SortedKeys(q.choices)) do
                button(q.choices[key], function()
                    sendInput("choice", q.id, key)
                end)
            end
            if q.dialogue and not q.warning then
                button(Q.L("Start dialogue"), function()
                    sendInput("dialogue", q.id)
                end)
            end
            if IsValid(C.Source) then
                local sourceID = sourceIdentity()
                local canTalk, canDeliver, onlyMoney = false, false, true
                for _, objective in ipairs(q.objectives or {}) do
                    if objective.actor == sourceID and objective.current < objective.target then
                        if objective.type == "talk" then
                            canTalk = true
                        end
                        if objective.type == "deliver" then
                            canDeliver = true
                            onlyMoney = onlyMoney and objective.source == "money"
                        end
                    end
                end
                if canTalk then
                    button(Q.L("Talk about the quest"), function()
                        sendInput("talk", q.id)
                        -- The conversation window must not open behind the journal.
                        if Q.DialogueActorID(sourceID) then
                            C.Journal:SetVisible(false)
                        end
                    end)
                end
                if canDeliver then
                    button(onlyMoney and Q.L("Hand over the money") or Q.L("Hand over items"), function()
                        sendInput("deliver", q.id)
                    end)
                end
            end
            if q.test then
                label(Q.L("Test run · no rewards are given"))
                button(C.ShowTestLog and Q.L("Hide diagnostics") or Q.L("Show diagnostics"), function()
                    C.ShowTestLog = not C.ShowTestLog
                    show(q)
                end)
                if C.ShowTestLog then
                    for _, entry in ipairs(q.log or {}) do
                        label(entry.node .. " · " .. entry.message, nil, 24)
                    end
                end
            end
            if C.State.tracked ~= q.id or q.allow_abandon then
                local secondary = vgui.Create("DPanel", detail)
                secondary:Dock(TOP)
                secondary:SetTall(W(34))
                secondary:DockMargin(0, W(12), 0, 0)
                secondary.Paint = function() end
                if C.State.tracked ~= q.id then
                    local track = Q.Button(secondary, Q.L("Show in HUD"), function()
                        sendInput("track", q.id)
                    end, W(180), { quiet = true, alignLeft = true })
                    track:Dock(LEFT)
                end
                if q.allow_abandon then
                    local abandon = Q.Button(secondary, Q.L("Abandon quest"), function()
                        Q.UI.Confirm(Q.L("Abandon the quest?"), Q.L("\"%s\": all progress of this quest will be lost.", q.title), {
                            {
                                label = Q.L("Abandon"),
                                danger = true,
                                callback = function()
                                    sendInput("abandon", q.id)
                                end,
                            },
                            { label = Q.L("Keep the quest"), quiet = true },
                        })
                    end, W(210), { quiet = true, alignLeft = true })
                    abandon:Dock(RIGHT)
                end
            end
        end
    end
    function C.RefreshJournal()
        if not IsValid(f) then
            return
        end
        local selected = C.SelectedQuest
        local scroll = detail:GetVBar():GetScroll()
        list:Reset()
        local found
        local visible = {}
        local activeQuestIDs = {}
        for _, run in ipairs(C.State.active or {}) do
            activeQuestIDs[run.quest] = true
        end
        -- At a board or NPC the "available" tab lists what can be taken there:
        -- its own quests and the general ones (no offer NPC).
        local source = C.JournalTab == "available" and sourceIdentity() or ""
        local groups, order = {}, {}
        local own = {} -- Group key of the source's own quests, always first.
        for _, q in ipairs(C.State[C.JournalTab] or {}) do
            local here = source == "" or (q.offer or "") == "" or q.offer == source
            if (C.JournalTab ~= "available" or not activeQuestIDs[q.id]) and here then
                local category = source ~= "" and q.offer == source and own or C.JournalTab ~= "history" and q.category or ""
                if not groups[category] then
                    groups[category] = {}
                    order[#order + 1] = category
                end
                table.insert(groups[category], q)
            end
        end
        -- Named categories in alphabetical order, quests without one last.
        table.sort(order, function(a, b)
            if (a == own) ~= (b == own) then
                return a == own
            elseif a == own then
                return false
            end
            if (a == "") ~= (b == "") then
                return b == ""
            end
            return Q.Lower(a) < Q.Lower(b)
        end)
        local headers = #order > 1 or order[1] and order[1] ~= ""
        local board = IsValid(C.Source) and C.Source:GetClass() == "talksmith_quest_board"
        local firstAllowed
        for _, category in ipairs(order) do
            if headers then
                local title = category == own and (board and Q.L("On this board") or Q.L("Quests of this NPC")) or category ~= "" and category or Q.L("Other quests")
                list:AddHeader(title, #groups[category])
            end
            if C.JournalTab == "available" then
                -- What can be taken now goes first; the order is otherwise kept.
                local sorted = {}
                for _, wanted in ipairs({ true, false }) do
                    for _, q in ipairs(groups[category]) do
                        if (q.allowed == true) == wanted then
                            sorted[#sorted + 1] = q
                        end
                    end
                end
                groups[category] = sorted
                if not firstAllowed and sorted[1] and sorted[1].allowed then
                    firstAllowed = sorted[1]
                end
            end
            for _, q in ipairs(groups[category]) do
                visible[#visible + 1] = q
                local needsNPC = C.JournalTab == "available" and q.offer and q.offer ~= "" and sourceIdentity() ~= q.offer
                local status = statuses[q.status] or (not q.allowed and Q.L("Not available yet") or needsNPC and Q.L("NPC needed") or Q.L("Available now"))
                list:AddCard(q.id, q.title, status, q.map or "", function()
                    show(q)
                    detail:GetVBar():SetScroll(0)
                end)
                if q.id == selected then
                    found = q
                end
            end
        end
        show(found or firstAllowed or visible[1])
        if C.State.error then
            detail:Clear()
            local l = vgui.Create("DLabel", detail)
            l:Dock(TOP)
            l:SetTall(W(120))
            l:SetWrap(true)
            l:SetFont("Talksmith_E_Body")
            l:SetTextColor(Q.Theme.red)
            l:SetText(
                Q.L("Could not load or save your progress.\nQuests are temporarily unavailable, please tell an administrator.\n\nError code: %s", C.State.error)
            )
        end
        detail:InvalidateLayout(true)
        detail:GetVBar():SetScroll(found and scroll or 0)
        for id, options in pairs(tabOptions) do
            options.active = C.JournalTab == id
        end
    end
    for _, item in ipairs({
        { "available", Q.L("Available") },
        { "active", Q.L("Active") },
        { "history", Q.L("History") },
    }) do
        local options = { quiet = true }
        tabOptions[item[1]] = options
        local button = Q.Button(top, item[2], function()
            C.JournalTab = item[1]
            C.SelectedQuest = nil
            C.RefreshJournal()
        end, W(145), options)
        button:Dock(LEFT)
        button:DockMargin(0, 0, W(8), 0)
    end
    C.RefreshJournal()
    net.Start("tsq_request")
    net.SendToServer()
end

C.Feed = C.Feed or {}

function C.Push(text, kind)
    if not text or text == "" then
        return
    end
    table.insert(C.Feed, 1, { text = text, kind = kind or "info", born = CurTime(), untilTime = CurTime() + 4.5 })
    while #C.Feed > 3 do
        table.remove(C.Feed)
    end
end

-- Steps keep their generic title until the author names them.
local unnamedStages = { [""] = true, ["Этап"] = true, ["Новый шаг"] = true, Stage = true, ["New step"] = true }
function C.UnnamedStage(title)
    return title == nil or unnamedStages[title] == true or title == Q.L("Stage") or title == Q.L("New step")
end

-- The server writes its own sentences in one language; authors' texts
-- (titles, descriptions, goals) stay as they are.
local function translateState(state)
    local function rewards(entry)
        if istable(entry.rewards) then
            local lines = {}
            for index, line in ipairs(entry.rewards) do
                lines[index] = Q.T(line)
            end
            entry.rewards = table.concat(lines, ", ")
        end
    end
    for _, quest in ipairs(state.available or {}) do
        rewards(quest)
        quest.reason = Q.T(quest.reason)
        quest.offer_name = Q.T(quest.offer_name)
    end
    for _, run in ipairs(state.active or {}) do
        rewards(run)
        run.warning = Q.T(run.warning)
        run.turnin_name = Q.T(run.turnin_name)
        for _, goal in ipairs(run.objectives or {}) do
            if goal.system then
                goal.title = Q.T(goal.title)
            end
        end
        for _, line in ipairs(run.log or {}) do
            line.message = Q.T(line.message)
        end
    end
    for _, entry in ipairs(state.history or {}) do
        entry.reason = entry.text or Q.T(entry.reason)
    end
    state.error = Q.T(state.error)
end

hook.Add("TalksmithQuests.LanguageChanged", "TalksmithQuests.Journal", function()
    if IsValid(C.Journal) then
        local open, source = C.Journal:IsVisible(), C.Source
        C.Journal:Remove()
        if open then
            C.OpenJournal(source)
            return
        end
    end
    net.Start("tsq_request")
    net.SendToServer()
end)

C.Receive("tsq_state", function(state)
    translateState(state)
    local previous = C.State
    -- The first state after joining only restores the journal: no banners.
    -- The same goes for another Helix character: its quests are not new.
    local first = not C.StateReceived or C.StateCharacter ~= state.character
    C.StateCharacter = state.character
    C.StateReceived = true
    local before = {}
    for _, run in ipairs(previous.active or {}) do
        before[run.id] = run
    end
    local newRun
    for _, run in ipairs(state.active or {}) do
        if not before[run.id] then
            newRun = run
        end
    end
    C.State = state
    C.ServerNow = state.server_time
    C.StateAt = CurTime()
    local announced = not first and C.Announce and C.Announce(previous, state)
    if state.notice and state.notice ~= "" and state.notice ~= "Quest progress updated" and not announced then
        C.Push(Q.T(state.notice), "info")
    end
    if IsValid(C.Journal) and C.Journal:IsVisible() then
        if newRun and C.JournalTab == "available" then
            C.JournalTab = "active"
            C.SelectedQuest = newRun.id
        elseif C.JournalTab == "active" and C.SelectedQuest and before[C.SelectedQuest] then
            local stillActive = false
            for _, run in ipairs(state.active or {}) do
                if run.id == C.SelectedQuest then
                    stillActive = true
                    break
                end
            end
            if not stillActive then
                C.JournalTab = "history"
            end
        end
    end
    -- A closed journal is only hidden, and it is filled again when it opens.
    if C.RefreshJournal and IsValid(C.Journal) and C.Journal:IsVisible() then
        C.RefreshJournal()
    end
end)

-- Bodies of quest NPCs fade away after a while, whether the quest goes on or not.
hook.Add("CreateClientsideRagdoll", "TalksmithQuests.Corpse", function(owner, body)
    if not IsValid(owner) or not owner:IsNPC() or owner:GetNWString("TSQRun", "") == "" then
        return
    end
    local delay = Q.Config.corpse_time or 20
    timer.Simple(delay, function()
        if IsValid(body) then
            body:SetSaveValue("m_bFadingOut", true)
        end
    end)
    timer.Simple(delay + 3, function()
        if IsValid(body) then
            body:Remove()
        end
    end)
end)
net.Receive("tsq_offer", function()
    C.OpenJournal(net.ReadEntity())
end)
-- HUD look follows the server style (cl_style.lua): scale, opacity, side.
local hudFallbackFonts = {
    title = "Talksmith_HUD_Title",
    body = "Talksmith_E_Body",
    mono = "Talksmith_E_Mono",
    small = "Talksmith_E_Small",
    notice = "Talksmith_HUD_Notice",
    head = "Talksmith_E_Head",
    tiny = "Talksmith_E_Tiny",
}
local function hudFont(key)
    return C.HUDFonts and C.HUDFonts[key] or hudFallbackFonts[key]
end
local function hudScale()
    return C.HUDScale and C.HUDScale() or math.Clamp(ScrH() / 1080, 0.85, 1.7)
end
local function hudAlpha()
    return C.HUDAlpha and C.HUDAlpha() or 0.8
end
local function hudLeft()
    return C.Style ~= nil and C.Style.hud_side == "left"
end
C.HUDFontKey = hudFont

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
-- Shifts that give the drawn part of the bundled 64px icons equal margins inside
-- a circle. The pin sits a little lower: its point makes the body look high.
local markerIconOffsets = {
    ["hud-map-pin"] = { 0, 0.024 },
    ["hud-hand"] = { 0.0312, 0 },
    ["hud-sign-out"] = { -0.0312, 0 },
    ["hud-timer"] = { 0, 0.0312 },
    flag = { -0.0312, -0.0156 },
    ["clipboard-text"] = { 0, 0.0156 },
}

function C.DrawCenteredIcon(name, x, y, size, color)
    size = math.Round(size / 2) * 2
    local offset = markerIconOffsets[name]
    local dx, dy = offset and offset[1] * size or 0, offset and offset[2] * size or 0
    Q.UI.DrawIcon(name, x - size / 2 + math.Round(dx), y - size / 2 + math.Round(dy), size, color)
end

local function hudWidth(text, font)
    surface.SetFont(font)
    return surface.GetTextSize(text or "")
end

local function hudLines(text, font, width)
    local lines, line = {}, ""
    for word in tostring(text or ""):gmatch("%S+") do
        local nextLine = line == "" and word or line .. " " .. word
        if line ~= "" and hudWidth(nextLine, font) > width then
            lines[#lines + 1] = line
            line = word
        else
            line = nextLine
        end
    end
    if line ~= "" then
        lines[#lines + 1] = line
    end
    if #lines == 0 then
        lines[1] = ""
    end
    if #lines > 2 then
        lines[2] = table.concat(lines, " ", 2)
    end
    return { Q.Fit(lines[1], font, width), lines[2] and Q.Fit(lines[2], font, width) or nil }
end

-- Measured rows keep small quests small, while long titles wrap inside a bounded HUD.
-- Visual language matches the editor's world-aim hint: dark plate, accent icon,
-- small "chips" for counters and keys.
function C.BuildHUDLayout(quest)
    local scale = hudScale()
    local maxWidth = math.min(420 * scale, ScrW() - 56)
    local ready = quest.status == "ready"
    local deadline = quest.node_deadline or quest.deadline
    local textX = 44 * scale
    local width = math.min(maxWidth, math.max(190 * scale, hudWidth(quest.title, hudFont("title")) + textX + 16 * scale))
    local rows = {}
    if ready then
        rows[1] = { title = Q.L("Return for your reward"), icon = "arrow-right", done = false, meta = "", ready = true }
    else
        -- Show unfinished goals first; completed goals cannot hide the next action.
        for _, done in ipairs({ false, true }) do
            for _, o in ipairs(quest.objectives or {}) do
                if #rows < 4 and (o.current >= o.target) == done then
                    local meta = ""
                    if timeGoals[o.type] then
                        meta = Q.TimeText(o.target - o.current)
                    elseif o.target > 1 then
                        meta = math.floor(o.current) .. "/" .. o.target
                    end
                    rows[#rows + 1] = {
                        pulse = o.id and C.ProgressPulse and C.ProgressPulse[tostring(quest.id) .. ":" .. o.id],
                        title = o.title,
                        icon = done and "check" or objectiveIcons[o.type] or "flag",
                        done = done,
                        meta = meta,
                        progress = not done and o.target > 1 and math.Clamp(o.current / o.target, 0, 1) or nil,
                    }
                end
            end
        end
    end
    for _, row in ipairs(rows) do
        row.metaWidth = row.meta ~= "" and hudWidth(row.meta, hudFont("mono")) + 26 * scale or 0
        width = math.min(maxWidth, math.max(width, hudWidth(row.title, hudFont("body")) + textX + 16 * scale + row.metaWidth))
    end
    local stage = quest.stage
    if quest.map and quest.map ~= game.GetMap() then
        stage = Q.L("Paused · map %s", quest.map)
    elseif quest.choices then
        stage = Q.L("Make a choice in the journal")
    elseif C.UnnamedStage(stage) or stage == quest.title or ready then
        stage = nil
    end
    if stage then
        width = math.min(maxWidth, math.max(width, hudWidth(stage, hudFont("small")) + textX + 16 * scale))
    end
    if deadline then
        local footerWidth = hudWidth(Q.TimeText(C.TimeLeft(quest, deadline)), hudFont("mono")) + textX + 44 * scale
        if not ready and #(quest.objectives or {}) > 4 then
            footerWidth = footerWidth + hudWidth(Q.L("%s more · in the journal", #quest.objectives - 4), hudFont("small")) + 14 * scale
        end
        width = math.max(width, math.min(maxWidth, footerWidth))
    end
    local titleLines = hudLines(quest.title, hudFont("title"), width - textX - 14 * scale)
    local cursor = 12 * scale + #titleLines * 24 * scale
    if stage then
        cursor = cursor + 20 * scale
    end
    local separatorY = cursor + 6 * scale
    cursor = separatorY + 9 * scale
    for _, row in ipairs(rows) do
        row.lines = hudLines(row.title, hudFont("body"), width - textX - 14 * scale - row.metaWidth)
        row.y = cursor
        cursor = cursor + #row.lines * 20 * scale
        if row.progress then
            row.barY = cursor + 3 * scale
            cursor = cursor + 7 * scale
        end
        cursor = cursor + 8 * scale
    end
    local extra = ready and 0 or math.max(0, #(quest.objectives or {}) - #rows)
    local footerY = cursor
    if extra > 0 or deadline then
        cursor = cursor + 24 * scale
    end
    return {
        scale = scale,
        width = width,
        height = cursor + 4 * scale,
        rows = rows,
        titleLines = titleLines,
        stage = stage,
        ready = ready,
        extra = extra,
        deadline = deadline,
        footerY = footerY,
        separatorY = separatorY,
        textX = textX,
    }
end

-- Rounded "chip" used for counters and timers, as for keys in the aim hint.
local function hudChip(text, font, x, y, h, color, align)
    local T = Q.Theme
    local w = hudWidth(text, font) + h * 0.9
    if align == TEXT_ALIGN_RIGHT then
        x = x - w
    elseif align == TEXT_ALIGN_CENTER then
        x = x - w / 2
    end
    draw.RoundedBox(4, x, y, w, h, Color(T.card.r, T.card.g, T.card.b, 235))
    draw.SimpleText(text, font, x + w / 2, y + h / 2, color, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
    return w
end

-- Shared HUD background plate.
local function plate(x, y, w, h, u, alpha)
    local T = Q.Theme
    draw.RoundedBox(7 * u, x, y, w, h, Color(T.canvas.r, T.canvas.g, T.canvas.b, 255 * hudAlpha() * (alpha or 1)))
end

-- Shrink gently over the last 150 metres, with a stable readable size nearby.
function C.MarkerScale(distanceMetres)
    local fraction = math.Clamp((distanceMetres - 5) / 145, 0, 1)
    local eased = fraction * fraction * (3 - 2 * fraction)
    return 0.65 + 0.18 * eased
end

-- Camera-space direction is checked before ToScreen: behind-camera projections
-- are mirrored and must never be treated as visible world markers.
function C.MarkerPosition(screen, right, up, forward, w, h, u)
    local margin = 72 * u
    local halfW = math.max(1, w / 2 - margin)
    local halfH = math.max(1, h / 2 - margin)
    if forward > 0 and screen.visible and screen.x > margin and screen.x < w - margin and screen.y > margin and screen.y < h - margin then
        return screen.x, screen.y - 24 * u, 0, 1, true
    end
    if forward <= 0 then
        local horizontal = math.sqrt(right * right + forward * forward)
        local side = horizontal > 0.001 and right / horizontal or 0
        local dx, dy = side, math.max(-forward, 0.15)
        local length = math.sqrt(dx * dx + dy * dy)
        return w / 2 + side * halfW, h / 2 + halfH, dx / length, dy / length, false
    end
    local dx, dy = right, -up
    local length = math.sqrt(dx * dx + dy * dy)
    if length < 0.001 then
        dx, dy, length = 0, -1, 1
    end
    dx, dy = dx / length, dy / length
    local distance = math.min(halfW / math.max(math.abs(dx), 0.001), halfH / math.max(math.abs(dy), 0.001))
    return w / 2 + dx * distance, h / 2 + dy * distance, dx, dy, false
end

hook.Add("HUDPaint", "TalksmithQuests.HUD", function()
    local ply = LocalPlayer()
    if not IsValid(ply) then
        return
    end
    local quest
    for _, r in ipairs(C.State.active) do
        if r.id == C.State.tracked then
            quest = r
            break
        end
    end
    local T = Q.Theme
    local scale = hudScale()
    local W = math.min(360 * scale, ScrW() - 56)
    local X = hudLeft() and 28 or ScrW() - W - 28
    local Y = 28
    local y = Y
    if hud:GetBool() and quest then
        local layout = C.BuildHUDLayout(quest)
        local u = layout.scale
        W = layout.width
        X = hudLeft() and 28 or ScrW() - W - 28
        local tx = X + layout.textX
        -- Secondary lines stay readable over a bright sky behind the plate.
        local secondary = Color(math.floor((T.text.r + T.muted.r) / 2), math.floor((T.text.g + T.muted.g) / 2), math.floor((T.text.b + T.muted.b) / 2))
        plate(X, y, W, layout.height, u)
        Q.UI.DrawIcon(layout.ready and "check-circle" or "flag", X + 14 * u, y + 13 * u, 20 * u, layout.ready and T.green or T.blue)
        for i, line in ipairs(layout.titleLines) do
            draw.SimpleText(line, hudFont("title"), tx, y + (11 + (i - 1) * 24) * u, T.text)
        end
        if layout.stage then
            draw.SimpleText(Q.Fit(layout.stage, hudFont("small"), W - layout.textX - 14 * u), hudFont("small"), tx, y + (13 + #layout.titleLines * 24) * u, secondary)
        end
        draw.RoundedBox(0, X + 14 * u, y + layout.separatorY, W - 28 * u, 1, Color(T.lineSoft.r, T.lineSoft.g, T.lineSoft.b, 200))
        for _, row in ipairs(layout.rows) do
            local cy = y + row.y
            local iconColor = row.done and T.green or row.ready and T.blue or secondary
            -- Fresh progress flashes the row in the accent color.
            local flash = row.pulse and math.Clamp(1 - (RealTime() - row.pulse) / 0.9, 0, 1) or 0
            if flash > 0 then
                local accent = row.done and T.green or T.blue
                draw.RoundedBox(4 * u, X + 8 * u, cy - 4 * u, W - 16 * u, #row.lines * 20 * u + 8 * u, Color(accent.r, accent.g, accent.b, 60 * flash))
                iconColor = accent
            end
            Q.UI.DrawIcon(row.icon, X + 16 * u, cy + 2 * u, 16 * u, iconColor)
            for i, line in ipairs(row.lines) do
                draw.SimpleText(line, hudFont("body"), tx, cy + (i - 1) * 20 * u, row.done and secondary or T.text)
            end
            if row.meta ~= "" then
                hudChip(row.meta, hudFont("mono"), X + W - 14 * u, cy - 1 * u, 20 * u, row.done and secondary or T.text, TEXT_ALIGN_RIGHT)
            end
            if row.progress then
                local bw = W - layout.textX - 14 * u
                draw.RoundedBox(1, tx, y + row.barY, bw, 3 * u, Color(255, 255, 255, 18))
                if row.progress > 0 then
                    draw.RoundedBox(1, tx, y + row.barY, math.max(3 * u, bw * row.progress), 3 * u, T.blue)
                end
            end
        end
        if layout.extra > 0 then
            draw.SimpleText(Q.L("%s more · in the journal", layout.extra), hudFont("small"), tx, y + layout.footerY + 3 * u, secondary)
        end
        if layout.deadline then
            local sec = C.TimeLeft(quest, layout.deadline)
            local chipW = hudChip(
                Q.TimeText(sec),
                hudFont("mono"),
                X + W - 14 * u,
                y + layout.footerY,
                20 * u,
                sec < 15 and T.red or T.text,
                TEXT_ALIGN_RIGHT
            )
            Q.UI.DrawIcon("hud-timer", X + W - 14 * u - chipW - 20 * u, y + layout.footerY + 2 * u, 16 * u, sec < 15 and T.red or secondary)
        end
        y = y + layout.height + 8 * u
    end
    if hud:GetBool() then
        for i = #C.Feed, 1, -1 do
            if C.Feed[i].untilTime <= CurTime() then
                table.remove(C.Feed, i)
            end
        end
        for _, item in ipairs(C.Feed) do
            local age = CurTime() - item.born
            local left = item.untilTime - CurTime()
            local alpha = math.Clamp(math.min(age / 0.2, left / 0.5), 0, 1)
            local h = 38 * scale
            local w = math.min(math.min(420 * scale, ScrW() - 56), hudWidth(item.text, hudFont("notice")) + 54 * scale)
            local x = hudLeft() and 28 or ScrW() - 28 - w
            local col = item.kind == "done" and T.green or T.blue
            plate(x, y, w, h, scale, alpha)
            Q.UI.DrawIcon(item.kind == "done" and "check-circle" or "flag", x + 13 * scale, y + (h - 18 * scale) / 2, 18 * scale, Color(col.r, col.g, col.b, 255 * alpha))
            draw.SimpleText(
                Q.Fit(item.text, hudFont("notice"), w - 54 * scale),
                hudFont("notice"),
                x + 40 * scale,
                y + h / 2,
                Color(T.text.r, T.text.g, T.text.b, 255 * alpha),
                TEXT_ALIGN_LEFT,
                TEXT_ALIGN_CENTER
            )
            y = y + h + 6 * scale
        end
    end
    -- Lower edge of this column when it shares the corner with the kill feed.
    C.HUDBottom = not hudLeft() and y > Y and y or nil
    if not quest then
        return
    end
    if C.GoalMarkersEnabled() and (not quest.map or quest.map == game.GetMap()) then
        C.DrawQuestMarkers(ply, quest)
    end
end)

-- The kill feed uses the same corner: move it below the quest panel and the
-- notices. A gamemode or addon with its own kill feed handling is left alone.
hook.Add("DrawDeathNotice", "TalksmithQuests.KillFeed", function(x, y)
    local bottom = C.HUDBottom and (C.HUDBottom + 8) / ScrH()
    if not bottom or bottom <= y or bottom > 0.8 or not GAMEMODE or not GAMEMODE.DrawDeathNotice then
        return
    end
    if table.Count(hook.GetTable().DrawDeathNotice or {}) > 1 then
        return
    end
    GAMEMODE:DrawDeathNotice(x, bottom)
    return true
end)

-- Colors and icons of the small badges above goal entities.
local targetLooks = {
    kill = { color = "red", icon = "crosshair" },
    kill_player = { color = "red", icon = "crosshair" },
    destroy = { color = "red", icon = "crosshair" },
    protect = { color = "green", icon = "user-focus" },
    escort = { color = "green", icon = "user-focus" },
    vehicle = { color = "blue", icon = "hud-arrow-square-in" },
    collect = { color = "blue", icon = "hud-package" },
}

local function projectMarker(ply, p, screenScale)
    local direction = (p - ply:EyePos()):GetNormalized()
    local eye = ply:EyeAngles()
    return C.MarkerPosition(p:ToScreen(), direction:Dot(eye:Right()), direction:Dot(eye:Up()), direction:Dot(eye:Forward()), ScrW(), ScrH(), screenScale)
end

-- Full marker: badge, off-screen arrow and a distance chip.
local function bigMarker(ply, p, kind)
    local T = Q.Theme
    local distanceMetres = ply:GetPos():Distance(p) * 0.0254
    local screenScale = math.max(1, hudScale())
    local u = screenScale * C.MarkerScale(distanceMetres)
    local x, y, ux, uy, onScreen = projectMarker(ply, p, screenScale)
    x, y = math.Round(x), math.Round(y)
    local look = targetLooks[kind]
    local accent = look and T[look.color] or T.blue
    local r = math.floor(23 * u)
    local ring = math.max(2, math.floor(2 * u))
    draw.RoundedBox(r, x - r, y - r, r * 2, r * 2, Color(accent.r, accent.g, accent.b, 235))
    draw.RoundedBox(r - ring, x - r + ring, y - r + ring, (r - ring) * 2, (r - ring) * 2, Color(T.canvas.r, T.canvas.g, T.canvas.b, 240))
    if onScreen then
        C.DrawCenteredIcon(objectiveIcons[kind] or "hud-map-pin", x, y, 26 * u, T.text)
    else
        local arrow = Q.UI.IconMaterial("hud-arrow-fat-right")
        if arrow and not arrow:IsError() then
            surface.SetMaterial(arrow)
            surface.SetDrawColor(accent)
            surface.DrawTexturedRectRotated(x, y, 28 * u, 28 * u, -math.deg(math.atan2(uy, ux)))
        end
    end
    local distance = Q.L("%s m", math.floor(distanceMetres))
    local chipH = 22 * screenScale
    local chipW = hudWidth(distance, hudFont("small")) + 18 * screenScale
    draw.RoundedBox(4, x - chipW / 2, y + r + 5 * u, chipW, chipH, Color(T.canvas.r, T.canvas.g, T.canvas.b, 215))
    draw.SimpleText(distance, hudFont("small"), x, y + r + 5 * u + chipH / 2, T.text, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
    return onScreen
end

-- Small badge above an entity, on screen only. NPCs to protect or escort
-- also get a health bar. Returns false when the point is off screen.
local function smallMarker(ply, p, kind, entity)
    local T = Q.Theme
    local screenScale = math.max(1, hudScale())
    local x, y, _, _, onScreen = projectMarker(ply, p, screenScale)
    if not onScreen then
        return false
    end
    local look = targetLooks[kind] or targetLooks.collect
    local accent = T[look.color] or T.blue
    local distanceMetres = ply:GetPos():Distance(p) * 0.0254
    local u = screenScale * math.max(0.85, C.MarkerScale(distanceMetres))
    -- MarkerPosition lifts on-screen markers; a badge sits on its point.
    x, y = math.Round(x), math.Round(y + 24 * screenScale)
    local r = math.floor(17 * u)
    local ring = math.max(2, math.floor(2 * u))
    draw.RoundedBox(r, x - r, y - r, r * 2, r * 2, Color(accent.r, accent.g, accent.b, 230))
    draw.RoundedBox(r - ring, x - r + ring, y - r + ring, (r - ring) * 2, (r - ring) * 2, Color(T.canvas.r, T.canvas.g, T.canvas.b, 235))
    C.DrawCenteredIcon(look.icon, x, y, 20 * u, accent)
    local maximum = IsValid(entity) and entity:GetNWInt("TSQMaxHealth", 0) or 0
    if maximum > 0 and (kind == "protect" or kind == "escort") then
        local fraction = math.Clamp(entity:GetNWInt("TSQHealth", maximum) / maximum, 0, 1)
        local bw, bh = 60 * u, math.max(4, 6 * u)
        local bx, by = x - bw / 2, y + r + 4 * u
        local barColor = fraction > 0.5 and T.green or fraction > 0.25 and T.yellow or T.red
        draw.RoundedBox(2, bx - 1, by - 1, bw + 2, bh + 2, Color(T.canvas.r, T.canvas.g, T.canvas.b, 220))
        draw.RoundedBox(2, bx, by, math.max(1, bw * fraction), bh, barColor)
    end
    return true, x, y - r
end

local function entityTop(entity)
    return entity:GetPos() + Vector(0, 0, entity:OBBMaxs().z + 14)
end

local function nearest(ply, list)
    local best, bestDistance
    for _, entity in ipairs(list) do
        local distance = ply:GetPos():DistToSqr(entity:GetPos())
        if not bestDistance or distance < bestDistance then
            best, bestDistance = entity, distance
        end
    end
    return best
end

-- Distance chip above a small badge.
local function distanceChip(ply, entity, x, top)
    local T = Q.Theme
    local s = math.max(1, hudScale())
    local distance = Q.L("%s m", math.floor(ply:GetPos():Distance(entity:GetPos()) * 0.0254))
    local chipW, chipH = hudWidth(distance, hudFont("small")) + 18 * s, 22 * s
    draw.RoundedBox(4, x - chipW / 2, top - chipH - 4 * s, chipW, chipH, Color(T.canvas.r, T.canvas.g, T.canvas.b, 215))
    draw.SimpleText(distance, hudFont("small"), x, top - 4 * s - chipH / 2, T.text, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
end

function C.DrawQuestMarkers(ply, quest)
    local count = 0
    local limit = math.Clamp(markerLimit:GetInt(), 0, 12)
    local function marker(p, kind)
        if count >= limit then
            return
        end
        count = count + 1
        return bigMarker(ply, p, kind)
    end
    -- Items to pick up: every item gets a badge, not only the first few; the
    -- nearest one gets the full marker with distance and an off-screen arrow.
    local hasCollect = false
    for _, o in ipairs(quest.objectives or {}) do
        if o.type == "collect" and o.current < o.target then
            hasCollect = true
            break
        end
    end
    local items = {}
    if hasCollect then
        for _, ent in ipairs(ents.FindByClass("talksmith_quest_item")) do
            if ent:GetNWString("TSQRun") == quest.id and not ent:GetNWBool("TSQHidden") then
                items[#items + 1] = ent
            end
        end
        local closest = nearest(ply, items)
        for _, ent in ipairs(items) do
            if ent ~= closest then
                smallMarker(ply, ent:WorldSpaceCenter() + Vector(0, 0, 24), "collect")
            end
        end
        if closest then
            marker(closest:WorldSpaceCenter() + Vector(0, 0, 24), "collect")
        end
    end
    for _, o in ipairs(quest.objectives or {}) do
        if o.current < o.target then
            -- Goal entities: NPCs to kill, protect or escort, objects, vehicles.
            local targets = {}
            for _, index in ipairs(o.entities or {}) do
                local ent = Entity(index)
                if IsValid(ent) and (not ent:IsNPC() or ent:Health() > 0) then
                    targets[#targets + 1] = ent
                end
            end
            if o.class and o.class ~= "" then
                -- The goal counts any NPC of a class on the map: mark the nearest few.
                local found = {}
                for _, ent in ipairs(o.class == "*" and ents.FindByClass("npc_*") or ents.FindByClass(o.class)) do
                    if ent:IsNPC() and ent:Health() > 0 and ply:GetPos():DistToSqr(ent:GetPos()) < 3000 ^ 2 then
                        found[#found + 1] = ent
                    end
                end
                table.sort(found, function(a, b)
                    return ply:GetPos():DistToSqr(a:GetPos()) < ply:GetPos():DistToSqr(b:GetPos())
                end)
                for i = 1, math.min(8, #found) do
                    targets[#targets + 1] = found[i]
                end
            end
            local closest = nearest(ply, targets)
            for _, ent in ipairs(targets) do
                local visible, x, top = smallMarker(ply, entityTop(ent), o.type, ent)
                if visible and ent == closest then
                    distanceChip(ply, ent, x, top)
                end
            end
            if closest then
                -- Off screen: an arrow to the nearest target.
                local _, _, _, _, onScreen = projectMarker(ply, entityTop(closest), math.max(1, hudScale()))
                if not onScreen then
                    marker(entityTop(closest), o.type)
                end
            elseif o.placement and o.placement.map == game.GetMap() and (o.type ~= "collect" or #items == 0) then
                local position = Q.Position(o.placement)
                local target = o.entity and ents.GetByIndex(o.entity)
                if IsValid(target) and target:GetNWString("TSQRun") == quest.id then
                    position = target:WorldSpaceCenter()
                end
                marker(position + Vector(0, 0, 40), o.type)
            end
        end
    end
end
concommand.Add("talksmith_quests", function()
    C.Source = nil
    C.OpenJournal()
end)

hook.Add("InitPostEntity", "TalksmithQuests.ClientState", function()
    timer.Simple(2, function()
        net.Start("tsq_request")
        net.SendToServer()
    end)
end)

local nextJournalRefresh = 0

hook.Add("Think", "TalksmithQuests.JournalRefresh", function()
    if IsValid(C.Journal) and C.Journal:IsVisible() and CurTime() > nextJournalRefresh then
        nextJournalRefresh = CurTime() + 5
        net.Start("tsq_request")
        net.SendToServer()
    end
end)

function C.GoalMarkersEnabled()
    return markers:GetBool() and C.Style.goal_markers ~= false
end

function C.OfferMarkersEnabled()
    return markers:GetBool() and C.Style.npc_markers ~= false
end

local markerBlockers = bit.bor(CONTENTS_SOLID, CONTENTS_MOVEABLE, CONTENTS_OPAQUE, CONTENTS_GRATE, CONTENTS_MONSTER)

function C.OfferMarkerVisible(ply, ent, point)
    local eye = ply:EyePos()
    local vehicle = ply:GetVehicle()
    local body = IsValid(vehicle) and vehicle:GetParent() or nil
    local function blocks(hit)
        return hit ~= ent and hit ~= vehicle and hit ~= body and not hit:IsPlayer() and not hit:IsNPC()
    end
    for _, target in ipairs({ point, ent:WorldSpaceCenter() }) do
        if not util.TraceLine({ start = eye, endpos = target, filter = blocks, mask = markerBlockers }).Hit then
            return true
        end
    end
    return false
end

hook.Add("HUDPaint", "TalksmithQuests.OfferMarkers", function()
    if not C.OfferMarkersEnabled() or not IsValid(LocalPlayer()) then
        return
    end
    local offers = {}
    for _, q in ipairs(C.State.available or {}) do
        if q.allowed and q.offer and q.offer ~= "" then
            offers[q.offer] = true
        end
    end
    local classes = { "talksmith_quest_board", "talksmith_quest_giver" }
    -- TalkSmith Dialogue speakers can offer quests too; look only when needed.
    for id in pairs(offers) do
        if Q.DialogueActorID(id) then
            classes[#classes + 1] = "talksmith_actor"
            classes[#classes + 1] = "npc_*"
            break
        end
    end
    local count = 0
    local reach = (C.Style.npc_marker_distance or 38) / 0.0254
    for _, class in ipairs(classes) do
        for _, ent in ipairs(ents.FindByClass(class)) do
            if
                count < math.Clamp(markerLimit:GetInt(), 0, 12)
                and LocalPlayer():GetPos():DistToSqr(ent:GetPos()) < reach ^ 2
                and offers[C.Identity(ent)]
            then
                -- Sits above the name (or the board's sign), never on top of it.
                local board = class == "talksmith_quest_board"
                local offset, lift = ent:GetNWFloat("TSQNameOffset", board and 40 or 82), board and 66 or 10
                local speakers = Talksmith and Talksmith.Speakers
                if ent:GetNWString("TSQIdentity") == "" and speakers and speakers.GetNameOffset then
                    offset, lift = speakers.GetNameOffset(ent), 50
                end
                local point = ent:GetPos() + Vector(0, 0, offset)
                local p = point:ToScreen()
                if p.visible and C.OfferMarkerVisible(LocalPlayer(), ent, point) then
                    -- Same badge as objective markers, smaller: a quest is offered here.
                    local T = Q.Theme
                    local u = hudScale()
                    local r = math.floor(16 * u)
                    p.x, p.y = math.Round(p.x), math.Round(p.y - r - lift * u)
                    local ring = math.max(2, math.floor(2 * u))
                    draw.RoundedBox(r, p.x - r, p.y - r, r * 2, r * 2, Color(T.blue.r, T.blue.g, T.blue.b, 220))
                    draw.RoundedBox(r - ring, p.x - r + ring, p.y - r + ring, (r - ring) * 2, (r - ring) * 2, Color(T.canvas.r, T.canvas.g, T.canvas.b, 230))
                    C.DrawCenteredIcon("flag", p.x, p.y, 18 * u, T.blue)
                    count = count + 1
                end
            end
        end
    end
end)

hook.Add("HUDPaint", "TalksmithQuests.PickupProgress", function()
    local ply = LocalPlayer()
    if not IsValid(ply) then
        return
    end
    local item = ply:GetNWEntity("TSQPickup")
    if not IsValid(item) then
        return
    end
    local duration = math.max(0.01, ply:GetNWFloat("TSQPickupDuration", 1))
    local fraction = math.Clamp((CurTime() - ply:GetNWFloat("TSQPickupStart", CurTime())) / duration, 0, 1)
    local T = Q.Theme
    local key = string.upper(input.LookupBinding("+use") or "E")
    local u = hudScale()
    local hint = Q.L("Hold the key")
    local w = math.min(ScrW() - 32, math.max(hudWidth(Q.L("Picking up an item"), hudFont("head")), hudWidth(hint, hudFont("small"))) + 84 * u)
    local x = (ScrW() - w) / 2
    local y = math.min(ScrH() * 0.72, ScrH() - 90 * u)
    plate(x, y, w, 64 * u, u)
    local cx, cy = x + 32 * u, y + 32 * u
    -- A determinate ring grows clockwise around the actual use binding.
    draw.NoTexture()
    local function ring(progress, color)
        surface.SetDrawColor(color)
        local segments = 64
        for i = 1, math.ceil(segments * progress) do
            local a = math.rad(-90 + (i - 1) * 360 / segments)
            local b = math.rad(-90 + math.min(i / segments, progress) * 360)
            surface.DrawPoly({
                { x = cx + math.cos(a) * 22 * u, y = cy + math.sin(a) * 22 * u },
                { x = cx + math.cos(b) * 22 * u, y = cy + math.sin(b) * 22 * u },
                { x = cx + math.cos(b) * 20 * u, y = cy + math.sin(b) * 20 * u },
                { x = cx + math.cos(a) * 20 * u, y = cy + math.sin(a) * 20 * u },
            })
        end
    end
    ring(1, Color(T.text.r, T.text.g, T.text.b, 24))
    ring(fraction, T.blue)
    draw.SimpleText(Q.Fit(key, hudFont("tiny"), 36 * u), hudFont("tiny"), cx, cy, T.text, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
    draw.SimpleText(Q.L("Picking up an item"), hudFont("head"), x + 66 * u, y + 12 * u, T.text)
    draw.SimpleText(hint, hudFont("small"), x + 66 * u, y + 35 * u, T.muted)
end)

-- Quests a player can take at this board: its own and the general ones.
function C.BoardQuestCount(board)
    local id = board:GetNWString("TSQIdentity")
    local active, count = {}, 0
    for _, run in ipairs(C.State.active or {}) do
        active[run.quest] = true
    end
    for _, q in ipairs(C.State.available or {}) do
        if q.allowed and not active[q.id] and (q.offer == id or (q.offer or "") == "") then
            count = count + 1
        end
    end
    return count
end

local function plural(count, one, few, many)
    if not Q.InList(Q.Language(), { "ru", "uk", "be" }) then
        return count == 1 and one or many
    end
    local mod10, mod100 = count % 10, count % 100
    if mod10 == 1 and mod100 ~= 11 then
        return one
    elseif mod10 >= 2 and mod10 <= 4 and (mod100 < 12 or mod100 > 14) then
        return few
    end
    return many
end

hook.Add("HUDPaint", "TalksmithQuests.NPCNames", function()
    local ply = LocalPlayer()
    if not IsValid(ply) then
        return
    end
    local T = Q.Theme
    for _, class in ipairs({ "talksmith_quest_giver", "talksmith_quest_board" }) do
        local board = class == "talksmith_quest_board"
        for _, ent in ipairs(ents.FindByClass(class)) do
            if ent:GetNWBool("TSQShowName", board) and ply:GetPos():DistToSqr(ent:GetPos()) < (board and 900 or 500) ^ 2 then
                local pos = ent:GetPos() + Vector(0, 0, ent:GetNWFloat("TSQNameOffset", board and 40 or 82))
                local tr = util.TraceLine({ start = ply:EyePos(), endpos = pos, filter = { ply, ent } })
                local screen = pos:ToScreen()
                if not tr.Hit and screen.visible then
                    local name = Q.T(ent:GetNWString("TSQName"))
                    if board then
                        -- A board is a labelled sign: icon, name and how many quests wait here.
                        local u = hudScale()
                        local count = C.BoardQuestCount(ent)
                        local line = count > 0 and (Q.L("%s %s available", count, plural(count, Q.L("quest"), Q.L("quests (2-4)"), Q.L("quests"))))
                            or (Q.T(ent:GetNWString("TSQSubtitle")) ~= "" and Q.T(ent:GetNWString("TSQSubtitle")) or Q.L("No new quests"))
                        local nameW = hudWidth(name ~= "" and name or Q.L("Quest board"), hudFont("head"))
                        local lineW = hudWidth(line, hudFont("small"))
                        local w = math.max(nameW, lineW) + 64 * u
                        local h = 56 * u
                        local x, y = screen.x - w / 2, screen.y - h
                        local bob = math.sin(RealTime() * 2) * 2 * u
                        x, y = math.Round(x), math.Round(y + bob)
                        draw.RoundedBox(7 * u, x, y, w, h, Color(T.canvas.r, T.canvas.g, T.canvas.b, 255 * hudAlpha()))
                        local accent = count > 0 and T.blue or T.dim
                        draw.RoundedBox(2, x + 10 * u, y + h - 3 * u, w - 20 * u, 2 * u, Color(accent.r, accent.g, accent.b, 200))
                        local r = math.floor(15 * u)
                        local cx, cy = math.Round(x + 12 * u) + r, math.Round(y + h / 2)
                        draw.RoundedBox(r, cx - r, cy - r, r * 2, r * 2, Color(accent.r, accent.g, accent.b, 45))
                        C.DrawCenteredIcon("clipboard-text", cx, cy, 18 * u, accent)
                        draw.SimpleText(name ~= "" and name or Q.L("Quest board"), hudFont("head"), x + 52 * u, y + 8 * u, T.text)
                        draw.SimpleText(line, hudFont("small"), x + 52 * u, y + 29 * u, count > 0 and T.blue or T.muted)
                    else
                        -- A dark plate keeps the name readable on bright walls and sky.
                        local u = hudScale()
                        local subtitle = Q.T(ent:GetNWString("TSQSubtitle"))
                        local textW = math.max(hudWidth(name, hudFont("head")), hudWidth(subtitle, hudFont("small")))
                        if textW > 0 then
                            local w, h = textW + 20 * u, (subtitle ~= "" and 48 or 28) * u
                            draw.RoundedBox(6 * u, screen.x - w / 2, screen.y - 4 * u, w, h, Color(T.canvas.r, T.canvas.g, T.canvas.b, 255 * hudAlpha()))
                        end
                        draw.SimpleText(name, hudFont("head"), screen.x, screen.y, T.text, TEXT_ALIGN_CENTER)
                        draw.SimpleText(subtitle, hudFont("small"), screen.x, screen.y + 21 * u, T.blue, TEXT_ALIGN_CENTER)
                    end
                end
            end
        end
    end
end)

-- Boards with quests for this player glow softly in the accent color.
hook.Add("PreDrawHalos", "TalksmithQuests.BoardHalo", function()
    local ply = LocalPlayer()
    if not IsValid(ply) or not C.OfferMarkersEnabled() then
        return
    end
    local glowing = {}
    for _, ent in ipairs(ents.FindByClass("talksmith_quest_board")) do
        if ply:GetPos():DistToSqr(ent:GetPos()) < 700 ^ 2 and C.BoardQuestCount(ent) > 0 then
            glowing[#glowing + 1] = ent
        end
    end
    if #glowing > 0 then
        local T = Q.Theme
        local pulse = 0.55 + 0.45 * math.sin(RealTime() * 2.4)
        halo.Add(glowing, Color(T.blue.r, T.blue.g, T.blue.b, 255 * pulse), 2, 2, 1, true, false)
    end
end)
