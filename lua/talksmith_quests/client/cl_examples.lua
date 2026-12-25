local Q = TalksmithQuests
local E = Q.Editor

-- Ready-made quests. Points are placed around the author on open ground, so
-- an example can be tested on any map right after opening it.
local function spot(yaw, distance)
    local ply = LocalPlayer()
    local from = ply:EyePos()
    local direction = Angle(0, ply:EyeAngles().y + yaw, 0):Forward()
    local wall = util.TraceLine({ start = from, endpos = from + direction * distance, filter = ply, mask = MASK_PLAYERSOLID })
    local reach = wall.Hit and math.max(wall.Fraction * distance - 48, 0) or distance
    local above = from + direction * reach
    local floor = util.TraceLine({ start = above, endpos = above - Vector(0, 0, 2048), filter = ply, mask = MASK_PLAYERSOLID })
    return floor.Hit and floor.HitPos + Vector(0, 0, 4) or ply:GetPos()
end

local function area(pos, radius)
    local placement = Q.Placement(pos)
    placement.radius = radius or placement.radius
    return placement
end

local function enemies(class, tag, count, pos)
    return { id = "spawn_npc", params = { class = class, tag = tag, count = count, spacing = 80, x = math.Round(pos.x), y = math.Round(pos.y), z = math.Round(pos.z), cleanup = "exit" } }
end

-- steps: { title, objectives, enter actions }
local function build(description, steps, reward)
    local d = Q.Definitions.New(E.NewID(), LocalPlayer():SteamID64())
    d.meta.description = description
    d.nodes.stage = nil
    local previous = d.nodes.start
    for index, step in ipairs(steps) do
        local id = "stage_" .. index
        local node = Q.NewNode("Stage", index * 280, 80)
        node.title = step.title
        node.objectives = step.objectives
        node.events = step.enter and { enter = step.enter } or {}
        previous.edges.done = id
        d.nodes[id] = node
        previous = node
    end
    previous.edges.done = "reward"
    d.nodes.reward.effects = reward
    return d
end

local examples = {
    {
        icon = "hud-map-pin",
        title = "Patrol",
        hint = "Visit three points in three minutes. Points and an overall time limit.",
        create = function()
            local points = {}
            for index, yaw in ipairs({ 0, 120, 240 }) do
                points[index] = {
                    title = Q.L("Point %s", index),
                    objectives = { { id = "point_" .. index, type = "reach", title = Q.L("Look around point %s", index), target = 1, placement = area(spot(yaw, 600)) } },
                }
            end
            local d = build(Q.L("Visit all the points before time runs out."), points, { { id = "armor", params = { amount = 25 } } })
            d.settings.time_limit = 180
            return d
        end,
    },
    {
        icon = "hud-package",
        title = "Supply run",
        hint = "Find three boxes and take them to a point. Items and two steps.",
        create = function()
            return build(Q.L("Collect the supplies and deliver them."), {
                { title = Q.L("Search"), objectives = { { id = "supplies", type = "collect", title = Q.L("Collect the supplies"), target = 3, item = "supplies", placement = area(spot(30, 500)) } } },
                { title = Q.L("Delivery"), objectives = { { id = "deliver", type = "reach", title = Q.L("Take the supplies to the point"), target = 1, placement = area(spot(200, 500)) } } },
            }, { { id = "health", params = { amount = 50 } } })
        end,
    },
    {
        icon = "crosshair",
        title = "Two waves",
        hint = "Defeat the zombies, then their reinforcements. Creating NPCs and tags.",
        create = function()
            return build(Q.L("Clear the place of zombies. Be ready for a second wave."), {
                {
                    title = Q.L("First wave"),
                    objectives = { { id = "wave_1", type = "kill", title = Q.L("Defeat the zombies"), target = 2, class = "npc_zombie", owned = true, tag = "wave_1" } },
                    enter = { enemies("npc_zombie", "wave_1", 2, spot(0, 500)) },
                },
                {
                    title = Q.L("Second wave"),
                    objectives = { { id = "wave_2", type = "kill", title = Q.L("Fight off the reinforcements"), target = 3, class = "npc_zombie", owned = true, tag = "wave_2" } },
                    enter = { { id = "notice", params = { text = Q.L("Reinforcements are coming!") } }, enemies("npc_zombie", "wave_2", 3, spot(60, 500)) },
                },
            }, { { id = "ammo", params = { amount = 60, ammo = "Pistol" } }, { id = "armor", params = { amount = 50 } } })
        end,
    },
    {
        icon = "hud-timer",
        title = "Hold the position",
        hint = "Hold out in an area for 30 seconds under attack. An area and enemies.",
        create = function()
            local center = spot(0, 250)
            return build(Q.L("Take the position and hold it."), {
                { title = Q.L("Position"), objectives = { { id = "reach", type = "reach", title = Q.L("Take the position"), target = 1, placement = area(center, 160) } } },
                {
                    title = Q.L("Defence"),
                    objectives = { { id = "hold", type = "stay", title = Q.L("Hold your position"), target = 30, outside = "pause", placement = area(center, 256) } },
                    enter = { enemies("npc_headcrab", "attackers", 3, spot(20, 600)) },
                },
            }, { { id = "health", params = { amount = 100 } } })
        end,
    },
    {
        icon = "arrows-clockwise",
        title = "Daily quest",
        hint = "Can be taken once a day. Repeats and the pause between them.",
        create = function()
            local d = build(Q.L("Go on your round and come back for the reward."), {
                { title = Q.L("Round"), objectives = { { id = "walk", type = "reach", title = Q.L("Reach the point of the round"), target = 1, placement = area(spot(0, 700)) } } },
            }, { { id = "armor", params = { amount = 15 } } })
            d.settings.repeatable = true
            d.settings.cooldown = 86400
            d.settings.auto_complete = false
            return d
        end,
    },
    {
        icon = "hud-chat-circle",
        title = "A job from an NPC",
        hint = "Talk to a quest NPC. Place it on the \"World and NPCs\" tab with the ID giver.",
        create = function()
            return build(Q.L("Find the person who has a job for you."), {
                { title = Q.L("Conversation"), objectives = { { id = "talk", type = "talk", title = Q.L("Talk to the NPC"), target = 1, actor = "giver" } } },
            }, { { id = "health", params = { amount = 25 } } })
        end,
    },
}

Q.Localize(examples)

-- Cards for the start screen and the examples window.
function E.ExampleEntries()
    local entries = {}
    for index, example in ipairs(examples) do
        entries[index] = {
            icon = example.icon,
            title = example.title,
            hint = example.hint,
            click = function()
                if IsValid(E.ExamplesFrame) then
                    E.ExamplesFrame:Remove()
                end
                local d = example.create()
                d.meta.title = example.title
                E.CreateFrom(d)
                notification.AddLegacy(Q.L("The example was added to the list. Press \"Test\" to play it"), NOTIFY_GENERIC, 5)
            end,
        }
    end
    return entries
end

function E.OpenExamples()
    if IsValid(E.ExamplesFrame) then
        E.ExamplesFrame:Remove()
    end
    local T, U = Q.Theme, Q.U
    local window = Q.Window(Q.L("Ready-made examples"), U(720), U(620), "TALKSMITH / QUESTS")
    E.ExamplesFrame = window
    Q.UI.RegisterModalPanel(window, false)
    local note = vgui.Create("DLabel", window)
    note:Dock(TOP)
    note:DockMargin(U(20), U(14), U(20), U(8))
    note:SetFont("Talksmith_E_Body")
    note:SetTextColor(T.muted)
    note:SetWrap(true)
    note:SetAutoStretchVertical(true)
    note:SetText(Q.L("The example opens as your own draft: change anything, players will not see it until you publish it. The points are placed near you."))
    local list = Q.Scroll(vgui.Create("DScrollPanel", window))
    list:Dock(FILL)
    list:GetCanvas():DockPadding(U(20), U(4), U(16), U(16))
    for _, example in ipairs(E.ExampleEntries()) do
        local card = Q.Button(list, example.title, example.click)
        card:Dock(TOP)
        card:DockMargin(0, 0, 0, U(8))
        card:SetTall(U(76))
        Q.PaintCard(card, example)
        Q.UI.SetTooltip(card, example.hint)
    end
end
