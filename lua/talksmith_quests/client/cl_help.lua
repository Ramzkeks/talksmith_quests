local Q = TalksmithQuests
local E = Q.Editor

-- Tutorial: the same window as in Talksmith Dialogue. The texts are
-- translated like all others; every page has an ID, so other screens can open it.
local PAGES = {
    { id = "intro", group = "Getting started", head = "What Talksmith Quests does", body = {
        "Talksmith Quests is a quest editor. A quest is a title, goals split into steps, a reward and a place where players take it.",
        "Players take a quest in the journal, from a quest NPC or at a quest board, do the steps from top to bottom and get the reward.",
        "No coding needed: everything is set up in this window, and map points are picked with the mouse right in the game.",
        "The addon works on its own. If the server also has Talksmith Dialogue, quests and dialogues can refer to each other.",
    } },
    { id = "window", group = "Getting started", head = "The editor window", body = {
        "On the left are all quests. Click to open one; the ⋯ button or a right-click offers copy, export and delete.",
        'Above the form are the tabs of the open quest: "Main", "Goals", "Rewards", "World and NPCs".',
        'The top bar has undo and redo, "Check", "Test", "Publish" and "Save".',
        "At the bottom are the check result and the last server message. Click the result to see the list of problems.",
        "F3 minimises the window so you can walk around the map and see where an NPC stands. Press F3 again to come back; nothing is lost.",
        "The — button next to the cross does the same. Drag the window by its top bar to move it.",
    } },
    { id = "create", group = "Getting started", head = "Your first quest, step by step", body = {
        '1. Press "Create", type a title and choose the first goal. The draft is saved on the server right away.',
        '2. On the "Goals" tab click a step and set it up: what to do, how many times and where.',
        '3. On the "Rewards" tab add what the player gets.',
        '4. Press "Check". If there are mistakes, a list appears at the bottom; click a line to go to the right place.',
        '5. Press "Test" to play the quest yourself. Other players do not see it, and a test gives no rewards.',
        '6. Press "Publish" and the quest appears in the players\' journal.',
    } },
    { id = "main", group = "The quest", head = "Main", body = {
        "Players see the title and the description. Start the description with what has to be done.",
        '"NPC or board" is where the quest is taken. Leave it empty to offer it in the journal and on every board.',
        '"Give the reward right after the last goal": turn it off and the player has to come back and hand the quest in.',
        "The time limit, repeats and the pause between them, death, disconnecting and changing team are set here too.",
        '"Access conditions": quests to finish first, quests that lock this one, and the jobs that may take it.',
        'With StormFox 2 a quest can have hours: "Main", "Access conditions". For example, a night shift from 22:00 to 06:00.',
        "A category groups quests in the journal and in the list on the left.",
    } },
    { id = "goals", group = "The quest", head = "Goals and steps", body = {
        "A quest is made of steps. The player does them in order, from top to bottom.",
        '"Add goal" creates a new step. The arrows in the step header change the order; copy and delete are next to them.',
        'One step can hold several tasks at once: add them with "+ Task in this step".',
        "For such a step choose what counts: all tasks, any one of them or a set number.",
        "A step can have its own time limit. If the player is too late, the quest fails.",
    } },
    { id = "types", group = "The quest", head = "Kinds of goals", body = {
        "Talking: talk to an NPC, choose an answer in a dialogue, hand over items.",
        "Places: reach a point, enter an area, leave it or hold out inside it.",
        "Fighting: kill NPCs or players, destroy objects, protect an NPC.",
        "Items and the world: collect items, use an object, get into a vehicle, escort an NPC.",
        "Other: wait for some time, or for an event from a dialogue or another addon.",
        "Every goal has a hint that says what it needs.",
    } },
    { id = "actions", group = "The quest", head = "Actions during a quest", body = {
        "A step can have actions: when it starts, when it is done, when it fails and at other moments.",
        "Create an NPC, an item or a vehicle, show a message, play music, move the camera or the player, change the time.",
        'A tag links a created object to a goal. Create NPCs with the tag bandits and enter bandits in the "Kill NPCs" goal.',
        '"When to remove" decides whether the object disappears when the step ends or when the quest ends.',
        "There is nothing to clean up: when a quest is over, its objects are removed.",
    } },
    { id = "routes", group = "The quest", head = "Branches", body = {
        'Normally the next step in the list follows. The "What next" block can change that.',
        "Go to a chosen step, to a random one, or by a condition: has a weapon, collected items, value of a variable.",
        'A variable is a number inside one run of the quest. The "Change quest variable" action changes it.',
        "Before deleting a step that another one leads to, change that transition first.",
    } },
    { id = "rewards", group = "The quest", head = "Rewards", body = {
        "The reward is given once, when the quest is completed. You can add several.",
        "Available: health, armor, ammo, weapons, money (DarkRP, Helix or nMoney2), Helix items and a server command.",
        '"Object in the world" puts a real object at a point of the map: for the winner only or for everyone.',
        "Only a superadmin can save and publish a server command.",
        "If a reward could not be given, the player sees a message and the attempt is written to the server log.",
    } },
    { id = "map", group = "The world", head = "NPCs and quest boards", body = {
        'On the "World and NPCs" tab create a quest NPC or a board: it appears where you are looking.',
        "Set the name, subtitle, model, skin, animation and talking distance.",
        'The ID is a short name the quest uses to find the NPC. Pick it in "NPC or board".',
        "NPCs are saved for each map separately and come back after a server restart.",
        "A board shows every quest that names it, plus quests with no place set.",
    } },
    { id = "places", group = "The world", head = "Points and areas", body = {
        'When a map point is needed, choose "My position" or "Point with crosshair". For the second one the window hides while you pick.',
        "The radius sets the size of an area. You can show it in the world to see its borders.",
        'The "Collect" goal can have several points: the items are spread over them, in order or at random. Turn on "Hidden" to leave the items without markers.',
        "If a point is inside a wall or under the floor, NPCs and items move to the nearest free spot.",
        "A quest belongs to the map it was made on. For another map, make a copy and change the points.",
    } },
    { id = "test", group = "Going live", head = "Check and test", body = {
        '"Check" looks for mistakes: empty fields, deleted dialogues, tags without objects, steps that cannot be reached.',
        "Click a line in the problem list to open the place that needs fixing.",
        '"Test" runs the current version for you only, even if it is not saved.',
        "You can end a test in the quest journal, like any other quest.",
    } },
    { id = "publish", group = "Going live", head = "Publishing and changes", body = {
        '"Save" writes the draft to the server. Players do not see it.',
        '"Publish" opens the quest to players. If you change the draft later, players get the changes only after you publish again.',
        "Players who already took the quest finish it under the old rules.",
        'To hide a quest for a while, turn on "Quest closed for players" and publish.',
        'When a quest is deleted, a copy of its file stays on the server in the "deleted" folder.',
        "If you close the window without saving, your changes stay on this computer and the quest is marked yellow in the list.",
    } },
    { id = "settings", group = "Going live", head = "Settings", body = {
        "Language and display are only for you: HUD, world markers, large notifications, volume.",
        '"Limits": how many quests a player can do at once.',
        '"Access rights": which groups may edit, publish, test and place NPCs.',
        '"Actions and rewards": what quest authors are allowed to use.',
        '"Appearance": colours, HUD look, world markers and sounds for all players.',
    } },
    { id = "player", group = "More", head = "What the player sees", body = {
        "The journal opens with the talksmith_quests command. It lists available, active and finished quests.",
        "The current goal is on the screen, and markers in the world show where to go.",
        "For an available quest the player sees the description, goals and reward. If it cannot be taken, the reason is shown.",
        "On a Helix server every character has quests, progress and history of its own.",
        "Changing the character pauses its quests, as leaving the server does. They go on when the player comes back to it.",
    } },
    { id = "dialogue", group = "More", head = "Together with Talksmith Dialogue", body = {
        "This is optional: without Dialogue all other goals, quest NPCs, boards and the journal work.",
        'From a quest: the goals "Talk to an NPC" and "Dialogue answer" can point to an Actor and its dialogue. A quest can be handed in by talking too.',
        'From a dialogue: answers have "Quests: …" actions (give, count a goal, hand in, fail) and conditions such as "can be taken" or "completed".',
        'All conditions of one rule or answer must be true at once. "In progress" ends when the goals are done: then the quest is "ready to hand in". For both use "taken".',
        'After a failure the quest can be taken again when its pause ("Pause between repeats, sec") is over. To start the talk differently, use "can be taken" in a start rule.',
        'The "fail a quest" action has a text for the player: it is shown under "QUEST FAILED".',
        "Lines can show quest data: {quest.title:ID}, {quest.status:ID}, {quest.goal:ID}, {quest.time:ID}.",
        'Next to a chosen dialogue there is an "Open dialogue" button: it opens that dialogue in Dialogue Studio.',
        "If Dialogue is removed from the server, your quests stay. Only steps that need a dialogue cannot be finished.",
    } },
    { id = "modes", group = "More", head = "Sandbox, DarkRP and Helix", body = {
        "The addon sees the gamemode by itself, nothing has to be set up. Which one was found is written in Settings.",
        "Sandbox: all base goals, actions and rewards. With the nMoney2 addon also money: rewards go to the wallet, and what does not fit goes to the bank account.",
        "DarkRP: money as a reward, taking money, handing money to an NPC, access to a quest by job.",
        "Helix: the same with the money of the character, plus inventory items, factions and classes.",
        'To ask for things, use the goal "Hand over" and choose what: items of this quest, inventory items or money.',
        'Conditions "Has money", "Has an inventory item" and "Job, faction or class" choose the next step.',
    } },
    { id = "events", group = "More", head = "Events from other addons", body = {
        'The "Event" goal counts when the server reports an event with this ID.',
        { key = 'Lua: TalksmithQuests.Event(ply, "door_opened")' },
        { key = "Console, for testing: talksmith_quest_event door_opened" },
        "This way your own button, door or mini-game can move a quest forward.",
    } },
    { id = "keys", group = "More", head = "Keys and commands", body = {
        { key = "F3 — minimise the window and see the game, press again to return" },
        { key = "Ctrl+S — save      Ctrl+Z / Ctrl+Y — undo / redo" },
        { key = "F1 — tutorial      ← / → — tutorial pages" },
        { key = "talksmith_quest_editor — open the editor" },
        { key = "talksmith_quests — quest journal" },
    } },
    { id = "try", group = "More", head = "Try it now", body = {
        'Open a ready-made example, see how it is built and press "Test".',
        "The example is saved as your own draft: change anything you like, players will not see it.",
    }, action = true },
}

function E.OpenHelp(pageID)
    if IsValid(E.HelpFrame) then
        E.HelpFrame:Remove()
    end
    local T, U = Q.Theme, Q.U
    local list = PAGES
    local page = 1
    for index, entry in ipairs(list) do
        if entry.id == pageID then
            page = index
        end
    end
    local showPage

    local screen = vgui.Create("EditablePanel")
    E.HelpFrame = screen
    screen:SetSize(ScrW(), ScrH())
    screen:SetPos(0, 0)
    screen:MakePopup()
    screen.Paint = function(_, w, h)
        surface.SetDrawColor(0, 0, 0, 170)
        surface.DrawRect(0, 0, w, h)
    end
    local card = vgui.Create("DPanel", screen)
    card:SetSize(math.min(math.Clamp(ScrW() * 0.82, 760, U(1200)), ScrW() - 24), math.min(math.Clamp(ScrH() * 0.78, 520, U(800)), ScrH() - 24))
    card:Center()
    card.Paint = function(_, w, h)
        draw.RoundedBox(8, 0, 0, w, h, T.bar)
        surface.SetDrawColor(T.line)
        surface.DrawOutlinedRect(0, 0, w, h, 1)
    end

    local header = vgui.Create("DPanel", card)
    header:Dock(TOP)
    header:SetTall(U(56))
    header:DockPadding(U(24), U(9), U(10), U(9))
    header.Paint = function(_, w, h)
        draw.SimpleText(Q.L("Talksmith Quests: tutorial"), "Talksmith_E_HelpTitle", U(24), h / 2, T.text, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
        surface.SetDrawColor(T.line)
        surface.DrawRect(0, h - 1, w, 1)
    end
    local close = Q.Button(header, "", function()
        screen:Remove()
    end, U(38), { quiet = true, icon = "x" })
    close:Dock(RIGHT)
    Q.UI.SetTooltip(close, Q.L("Close"))

    local footer = vgui.Create("DPanel", card)
    footer:Dock(BOTTOM)
    footer:SetTall(U(58))
    footer:DockPadding(U(24), U(11), U(24), U(11))
    footer.Paint = function(_, w, h)
        surface.SetDrawColor(T.line)
        surface.DrawRect(0, 0, w, 1)
        draw.SimpleText(string.format("%02d / %02d", page, #list), "Talksmith_E_Mono", w / 2, h / 2, T.muted, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
    end

    local navigation = Q.Scroll(vgui.Create("DScrollPanel", card))
    navigation:Dock(LEFT)
    navigation:SetWide(math.Clamp(card:GetWide() * 0.28, 200, U(310)))
    navigation:GetCanvas():DockPadding(U(12), U(8), U(12), U(12))
    Q.PaintPanel(navigation, T.side)
    local body = Q.Scroll(vgui.Create("DScrollPanel", card))
    body:Dock(FILL)
    body:GetCanvas():DockPadding(U(28), U(20), U(28), U(20))

    local buttons, group = {}, nil
    for index, entry in ipairs(list) do
        if entry.group ~= group then
            local caption = vgui.Create("DLabel", navigation)
            caption:Dock(TOP)
            caption:DockMargin(U(8), group and U(12) or U(4), 0, U(4))
            caption:SetTall(U(20))
            caption:SetFont("Talksmith_E_Tiny")
            caption:SetTextColor(T.dim)
            caption:SetText(Q.L(entry.group))
            group = entry.group
        end
        local button = vgui.Create("DButton", navigation)
        buttons[index] = button
        button:Dock(TOP)
        button:DockMargin(0, 0, 0, U(2))
        button:SetTall(U(34))
        button:SetText("")
        button._talksmithStyleOptions = { label = Q.L(entry.head) }
        button.Paint = function(s, w, h)
            local active = page == index
            if active or s:IsHovered() then
                draw.RoundedBox(4, 0, 0, w, h, active and T.accentSoft or T.card)
            end
            if active then
                draw.RoundedBox(1, 0, U(7), 3, h - U(14), T.blue)
            end
            draw.SimpleText(string.format("%02d", index), "Talksmith_E_Mono", U(12), h / 2, active and T.blue or T.dim, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
            draw.SimpleText(Q.Fit(Q.L(entry.head), "Talksmith_E_Small", w - U(52)), "Talksmith_E_Small", U(42), h / 2, active and T.text or T.muted, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
        end
        button.DoClick = function()
            showPage(index)
        end
    end

    local previous = Q.Button(footer, Q.L("Back"), function()
        showPage(page - 1)
    end, U(130), { quiet = true, icon = "caret-left" })
    previous:Dock(LEFT)
    local following = Q.Button(footer, Q.L("Next"), function()
        if page >= #list then
            screen:Remove()
        else
            showPage(page + 1)
        end
    end, U(140), { accent = true, iconRight = "caret-right" })
    following:Dock(RIGHT)

    local function line(text, font, color, gap)
        local label = vgui.Create("DLabel", body)
        label:Dock(TOP)
        label:DockMargin(0, 0, 0, gap)
        label:SetFont(font)
        label:SetTextColor(color)
        label:SetWrap(true)
        label:SetAutoStretchVertical(true)
        label:SetText(Q.L(text))
    end
    showPage = function(index)
        page = math.Clamp(index, 1, #list)
        local entry = list[page]
        for _, child in ipairs(body:GetCanvas():GetChildren()) do
            child:SetVisible(false)
        end
        body:Clear()
        line(entry.head, "Talksmith_E_HelpHead", T.blue, U(16))
        for _, row in ipairs(entry.body) do
            if istable(row) then
                line(row.key, "Talksmith_E_HelpKey", T.muted, U(12))
            else
                line(row, "Talksmith_E_HelpBody", T.text, U(12))
            end
        end
        if entry.action then
            local try = Q.Button(body, Q.L("Open examples"), function()
                screen:Remove()
                E.OpenExamples()
            end, nil, { accent = true, icon = "play" })
            try:Dock(TOP)
            try:DockMargin(0, U(8), 0, 0)
            try:SetTall(U(42))
        end
        previous:SetDisabled(page <= 1)
        following:SetStyleLabel(page >= #list and Q.L("Got it") or Q.L("Next"))
        body:GetVBar():SetScroll(0)
        body:InvalidateLayout(true)
        timer.Simple(0, function()
            if IsValid(navigation) and IsValid(buttons[page]) then
                navigation:ScrollToChild(buttons[page])
            end
        end)
    end
    screen.OnKeyCodePressed = function(_, key)
        if key == KEY_LEFT then
            showPage(page - 1)
        elseif key == KEY_RIGHT or key == KEY_SPACE then
            showPage(page + 1)
        end
    end
    screen.Think = function()
        if gui.IsGameUIVisible() and not gui.IsConsoleVisible() then
            gui.HideGameUI()
            screen:Remove()
        end
    end
    Q.UI.RegisterModalPanel(screen, false)
    showPage(page)
end
