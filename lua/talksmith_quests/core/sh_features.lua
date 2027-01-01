local Q = TalksmithQuests
-- Shared authoring contracts. Runtime handlers live on the server; the editor
-- uses the same parameter definitions as publication validation.
Q.FeatureActions = {}

local function numberField(label, default, min, max)
    return { label = label, type = "number", default = default, min = min, max = max }
end

local function stringField(label, default, max, options)
    return { label = label, type = "string", default = default, max = max or 128, options = options }
end

local function booleanField(label, default)
    return { label = label, type = "boolean", default = default }
end

local function tagField()
    return stringField("Object tag in this run", "target", 64)
end

local function addPositionFields(fields, prefix, label)
    prefix = prefix or ""
    label = label or "Position"
    for _, axis in ipairs({ "x", "y", "z" }) do
        fields[prefix .. axis] = numberField(label .. " · " .. string.upper(axis), 0, -32768, 32768)
    end
end

local function addAngleFields(fields, prefix)
    prefix = prefix or ""
    for _, axis in ipairs({ "pitch", "yaw", "roll" }) do
        fields[prefix .. axis] = numberField(({ pitch = "Pitch", yaw = "Yaw", roll = "Roll" })[axis], 0, -360, 360)
    end
end

local function spawnFields(class)
    local fields = {
        class = stringField("Entity class", class),
        tag = tagField(),
        model = stringField("Model · empty: default", "", 260),
        count = numberField("Count", 1, 1, 16),
        spacing = numberField("Distance between objects", 64, 0, 512),
        skin = numberField("Skin", 0, 0, 255),
        bodygroups = stringField("Bodygroups, separated by spaces", "", 128),
        material = stringField("Material · empty: default", "", 260),
        red = numberField("Colour · red", 255, 0, 255),
        green = numberField("Colour · green", 255, 0, 255),
        blue = numberField("Colour · blue", 255, 0, 255),
        alpha = numberField("Opacity", 255, 0, 255),
        cleanup = stringField("When to remove", "finish", 32, { "exit", "finish" }),
    }
    addPositionFields(fields)
    addAngleFields(fields)
    return fields
end

-- Action catalog: editable parameters, defaults and author-facing descriptions.
local npc = spawnFields("npc_combine_s")
npc.appearance = stringField("Look", "own", 16, { "own", "offer" })
npc.weapon = stringField("NPC weapon · empty: unchanged", "", 128)
npc.health = numberField("Health · 0: default", 0, 0, 100000)
npc.relationship = stringField("Attitude to the quest owner", "hostile", 32, { "hostile", "friendly", "neutral" })
npc.open_target = booleanField("Other players can deal damage", true)

Q.FeatureActions.spawn_npc = {
    title = "Create NPC",
    fields = npc,
    hint = "The tag links the NPC to kill, protect and escort goals. \"Same as the quest NPC\" copies the model, skin and body parts of the NPC that gives the quest; otherwise the \"Model\" field is used. Up to 32 created objects per run.",
}

local entity = spawnFields("prop_physics")
entity.model.default = "models/props_c17/oildrum001.mdl"
entity.frozen = booleanField("Freeze physics", false)
entity.health = numberField("Durability · 0: do not track", 0, 0, 100000)

Q.FeatureActions.spawn_entity = {
    title = "Create entity",
    fields = entity,
    hint = "You can create props and registered SENTs. Durability makes it possible to use the \"Destroy objects\" goal.",
}

local trophy = spawnFields("item_healthkit")
trophy.tag = nil
trophy.cleanup = nil
trophy.count.max = 8
trophy.title = stringField("Name for the player · empty: automatic", "", 64)
trophy.owner = stringField("Who can take it", "winner", 16, { "winner", "everyone" })
trophy.lifetime = numberField("Disappears after, sec · 0: stays", 600, 0, 86400)
trophy.frozen = booleanField("Freeze physics", false)

Q.FeatureActions.reward_entity = {
    title = "Object in the world",
    reward = true,
    fields = trophy,
    hint = "Appears at the point when the quest is completed and stays after it. Class: prop_physics, a weapon, an item such as item_healthkit or an installed SENT. A map change removes it. Up to 16 such objects per player: the oldest one gives way.",
}

local vehicle = spawnFields("Jeep")
vehicle.source = stringField("Vehicle source", "vehicle_list", 32, { "vehicle_list", "scripted" })
vehicle.count = nil
vehicle.spacing = nil

Q.FeatureActions.spawn_vehicle = {
    title = "Create vehicle",
    fields = vehicle,
    hint = "The \"vehicle_list\" source is a name from the Sandbox vehicle list. \"scripted\" is the class of an installed vehicle. There are no adapters for other vehicle systems.",
}

Q.FeatureActions.remove_entities = {
    title = "Remove objects by tag",
    fields = { tag = tagField(), delay = numberField("Delay, sec", 0, 0, 300) },
    hint = "Only objects of this run with this tag are removed.",
}

Q.FeatureActions.remove_vehicle = {
    title = "Remove vehicle",
    fields = { tag = tagField(), delay = numberField("Delay, sec", 0, 0, 300) },
    hint = "Passengers get out before it is removed. Only a vehicle of this run is removed.",
}

Q.FeatureActions.strip_weapons = {
    title = "Take all weapons",
    fields = {
        save = booleanField("Keep the weapons and ammo to give back", true),
        restore_on_finish = booleanField("Give back on completion, failure or cancel", true),
    },
    hint = "Weapons, magazines, spare ammo and the selected weapon are kept. A player can have one kept set at a time.",
}

Q.FeatureActions.restore_weapons = {
    title = "Give back the kept weapons",
    fields = {},
    hint = "Gives back the set kept by this run; the current weapons are replaced.",
}

Q.FeatureActions.set_health = {
    title = "Set health",
    fields = {
        amount = numberField("Health", 100, 1, 100000),
        full = booleanField("Restore to the maximum", false),
    },
}

Q.FeatureActions.set_armor = {
    title = "Set armor",
    fields = { amount = numberField("Armor", 100, 0, 255) },
}

Q.FeatureActions.manage_time = {
    title = "Change timer",
    fields = {
        mode = stringField("Mode", "add", 32, { "add", "set", "reset", "clear" }),
        scope = stringField("Timer", "quest", 32, { "quest", "stage" }),
        seconds = numberField("Seconds", 30, 0, 604800),
    },
    hint = "You can add time, set the time left, restore the original limit or remove the timer.",
}

local teleport = {}
addPositionFields(teleport)
addAngleFields(teleport)

Q.FeatureActions.teleport = {
    title = "Move player",
    fields = teleport,
    hint = "Free space for the player is checked before moving.",
}

local respawn = { enabled = booleanField("Use a respawn point", true) }
addPositionFields(respawn)
addAngleFields(respawn)

Q.FeatureActions.respawn_point = {
    title = "Respawn point",
    fields = respawn,
    hint = "Works only while this run is active; removed when it ends.",
}

local camera = {
    duration = numberField("Duration, sec", 5, 0.1, 60),
    fov = numberField("Starting FOV", 75, 20, 120),
    end_fov = numberField("Final FOV", 75, 20, 120),
    skippable = booleanField("Allow skipping with Space", true),
}
addPositionFields(camera)
addAngleFields(camera)
addPositionFields(camera, "end_", "Final position")
addAngleFields(camera, "end_")

Q.FeatureActions.camera = {
    title = "Camera",
    fields = camera,
    hint = "A smooth move from the first position to the last. It stops when the quest ends.",
}

Q.FeatureActions.stop_camera = {
    title = "Stop camera",
    fields = {},
}

Q.FeatureActions.music = {
    title = "Music",
    fields = {
        path = stringField("A sound/... file or an HTTPS URL", "", 512),
        volume = numberField("Volume", 0.5, 0, 1),
        loop = booleanField("Repeat", false),
    },
    hint = "New music of this run replaces the previous one; the sound stops when the quest ends.",
}

Q.FeatureActions.stop_music = {
    title = "Stop music",
    fields = {},
}

Q.FeatureActions.track_player = {
    title = "Show the player to other teams",
    fields = {
        teams = stringField("Team IDs, separated by spaces", "", 256),
        text = stringField("Marker text", "Goal", 128),
        duration = numberField("Duration · 0: until the quest ends", 0, 0, 3600),
    },
    hint = "Only the listed teams see the player's position. The player does not get their own marker.",
}

Q.FeatureActions.untrack_player = {
    title = "Remove the player's marker",
    fields = {},
}

Q.FeatureActions.set_variable = {
    title = "Change quest variable",
    fields = {
        name = stringField("Variable name", "progress", 64),
        operation = stringField("Operation", "set", 32, { "set", "add" }),
        value = numberField("Value", 1, -1000000, 1000000),
    },
    hint = "Number variables belong to one run. They can be used to choose the next step.",
}

local move = {
    tag = tagField(),
    follow = booleanField("Follow the player", false),
    mode = stringField("Speed", "run", 8, { "walk", "run" }),
    nav = stringField("Navigation", "auto", 8, { "auto", "nodes", "navmesh" }),
}
addPositionFields(move)

Q.FeatureActions.move_npc = {
    title = "NPC movement",
    fields = move,
    hint = "The NPC walks to the point by itself, without teleporting. Auto: the map's AI Nodes first, then Navmesh. If the NPC does not get there, the quest owner sees the reason in the chat.",
}

Q.FeatureActions.quest_event = {
    title = "Trigger a quest event",
    fields = {
        event = stringField("Event ID", "event", 64),
        quest = stringField("Only for the quest · empty: for all", "", 64),
    },
    hint = "Counts the player's \"Event\" goals with this ID, so a step of one quest can move another one forward.",
}

Q.FeatureActions.npc_relationship = {
    title = "Change NPC attitude",
    fields = {
        tag = tagField(),
        relationship = stringField("Attitude", "friendly", 32, { "hostile", "friendly", "neutral" }),
    },
}
-- Money and items of the gamemode. "requires": see Q.MissingSupport.
local function itemField()
    return { label = "Item ID", type = "string", default = "", max = 128, picker = "item" }
end

Q.FeatureActions.take_money = {
    title = "Take money",
    requires = "money",
    fields = { amount = numberField("Amount", 100, 1, 10000000) },
    hint = "A player who has less loses what there is, the quest goes on. To require the full amount use the \"Hand over\" goal or the \"Has money\" condition.",
}

Q.FeatureActions.give_item = {
    title = "Give an item",
    requires = "items",
    fields = { item = itemField(), amount = numberField("Count", 1, 1, 100) },
    hint = "The item goes to the inventory of the Helix character. What does not fit is dropped next to the player.",
}

Q.FeatureActions.take_item = {
    title = "Take an item",
    requires = "items",
    fields = { item = itemField(), amount = numberField("Count", 1, 1, 100) },
    hint = "Worn items and bags with things inside are not taken. A player who has fewer loses what there is, the quest goes on.",
}
-- A console action uses the existing separate-argument parser. Publication
-- permission scanning covers lifecycle actions as well as rewards.
Q.RegisterProvider("action", "console_command", Q.Rewards.console_command)

Q.FeatureActions.console_command = {
    title = "Server command",
    fields = { command = stringField("Command", "", 96), arguments = stringField("Arguments", "", 512) },
    hint = "{steamid64}, {userid}. Only a superadmin can save and publish commands.",
}
-- Register the catalog once; each action delegates to its server handler.
for id in pairs(Q.FeatureActions) do
    if id ~= "console_command" then
        local actionID = id
        Q.RegisterProvider(Q.FeatureActions[id].reward and "reward" or "action", actionID, {
            validate = function(params)
                return Q.ValidateFeatureAction(actionID, params)
            end,
            run = function(player, run, params, key)
                local handlers = Q.Runtime.FeatureHandlers or {}
                local handler = handlers[actionID]
                if not handler then
                    return false
                end
                return handler(player, run, Q.FeatureParams(actionID, params), key)
            end,
        })
    end
end

function Q.FeatureParams(id, params)
    local result = {}
    for key, spec in pairs(Q.FeatureActions[id].fields) do
        result[key] = params[key]
        if result[key] == nil then
            result[key] = spec.default
        end
    end
    return result
end

-- Validation has two layers: shared spawn fields and rules specific to an action.
local function isInteger(value)
    return value == math.floor(value)
end

local function wholeAmount(params)
    return isInteger(params.amount)
end

local function validItemAmount(params)
    return Q.GameItemID(params.item) and isInteger(params.amount)
end

local function validMaterial(value)
    return not value:find("..", 1, true) and not value:find("[%c]")
end

local function validBodygroups(value)
    return value:match("^[%d%s]*$") ~= nil
end

local function validOptionalModel(value)
    return value == "" or Q.IsItemModel(value)
end

local function validOptionalWeapon(value)
    return value == "" or Q.WeaponClassAllowed(value)
end

local fieldValidators = {
    tag = Q.SafeID,
    count = isInteger,
    skin = isInteger,
    model = validOptionalModel,
    material = validMaterial,
    bodygroups = validBodygroups,
    weapon = validOptionalWeapon,
}

local function validMusic(params)
    local path = params.path
    if path == "" or path:find("[%c]") then
        return false
    end

    local https = path:match("^https://[^%s]+$") ~= nil
    local localFile = not path:find(":", 1, true) and not path:find("..", 1, true)
    return https or localFile
end

local function validTrackingTeams(params)
    if not params.teams:match("^[%d%s]+$") then
        return false
    end

    local count = 0
    for teamID in params.teams:gmatch("%d+") do
        if tonumber(teamID) > 65535 then
            return false
        end
        count = count + 1
    end
    return count > 0 and count <= 32
end

local actionValidators = {
    spawn_npc = function(params)
        return Q.SpawnClassAllowed(params.class, "npc")
    end,
    spawn_entity = function(params)
        local needsModel = params.class == "prop_physics"
        return Q.SpawnClassAllowed(params.class, "entity") and (not needsModel or params.model ~= "")
    end,
    reward_entity = function(params)
        local needsModel = params.class == "prop_physics" or params.class == "prop_dynamic"
        return Q.RewardClassAllowed(params.class) and (not needsModel or params.model ~= "") and not params.title:find("[%c]")
    end,
    spawn_vehicle = function(params)
        return Q.VehicleClassAllowed(params.class, params.source)
    end,
    music = validMusic,
    track_player = validTrackingTeams,
    set_variable = function(params)
        return Q.SafeID(params.name) ~= nil
    end,
    take_money = wholeAmount,
    give_item = validItemAmount,
    take_item = validItemAmount,
    quest_event = function(params)
        return Q.SafeID(params.event) ~= nil and (params.quest == "" or Q.SafeID(params.quest) ~= nil)
    end,
}

function Q.ValidateFeatureAction(id, params)
    local definition = Q.FeatureActions[id]
    if not definition or not istable(params) or not Q.ValidateParams(params, definition.fields) then
        return false
    end

    local values = Q.FeatureParams(id, params)
    for field, validate in pairs(fieldValidators) do
        if values[field] ~= nil and not validate(values[field]) then
            return false
        end
    end

    local validateAction = actionValidators[id]
    return not validateAction or validateAction(values)
end

function Q.WeaponClassAllowed(class)
    if not isstring(class) or #class > 128 or not class:match("^[%w_]+$") then
        return false
    end
    return class:match("^weapon_[%w_]+$") ~= nil or class == "gmod_tool" or class == "gmod_camera" or weapons and weapons.GetStored(class) ~= nil
end

function Q.SpawnClassAllowed(class, kind)
    if not isstring(class) or #class > 128 or not class:match("^[%w_]+$") then
        return false
    end
    if kind == "npc" then
        if Q.SpawnClasses[class] then
            return class ~= "prop_physics"
        end
        for _, entry in pairs(list and list.Get("NPC") or {}) do
            if entry.Class == class then
                return true
            end
        end
        return false
    end
    return class == "prop_physics" or class == "prop_dynamic" or scripted_ents and scripted_ents.GetStored(class) ~= nil
end

function Q.RewardClassAllowed(class)
    if Q.SpawnClassAllowed(class, "entity") then
        return true
    end
    if not isstring(class) or #class > 128 or not class:match("^[%w_]+$") then
        return false
    end
    for key, entry in pairs(list and list.Get("SpawnableEntities") or {}) do
        if key == class or istable(entry) and entry.ClassName == class then
            return true
        end
    end
    return class ~= "gmod_tool" and class ~= "gmod_camera" and Q.WeaponClassAllowed(class)
end

function Q.RewardEntityName(params)
    if isstring(params.title) and string.Trim(params.title) ~= "" then
        return params.title
    end
    local class = tostring(params.class or "")
    local stored = scripted_ents and scripted_ents.GetStored(class)
    local listed = list and (list.Get("SpawnableEntities") or {})[class]
    for _, name in ipairs({ stored and stored.t and stored.t.PrintName or "", listed and listed.PrintName or "" }) do
        if isstring(name) and name ~= "" and string.sub(name, 1, 1) ~= "#" then
            return name
        end
    end
    if Q.WeaponClassAllowed(class) then
        return Q.WeaponName(class)
    end
    return Q.L("Object")
end

function Q.VehicleClassAllowed(class, source)
    if not isstring(class) or #class < 1 or #class > 128 then
        return false
    end
    if source == "vehicle_list" then
        return (list and list.Get("Vehicles") or {})[class] ~= nil
    end
    return class:match("^[%w_]+$") ~= nil and scripted_ents and scripted_ents.GetStored(class) ~= nil
end

-- Objective catalog. Progress is evaluated by server handlers.
local function registerObjective(id, title, fields, hint)
    Q.Objectives.Register(id, {
        title = title,
        event = "feature_" .. id,
        params = fields,
        description = hint,
        match = function(params, payload)
            return (not params.tag or params.tag == payload.tag)
        end,
    })
end

registerObjective(
    "kill_player",
    "Kill players",
    { team = { label = "Team of the victims · -1: any", type = "number", default = -1, min = -1, max = 65535, picker = "team" } },
    "Only kills by another player count, suicides do not."
)
Q.Objectives.Registry.kill_player.match = function(params, payload)
    return params.team == nil or params.team == -1 or params.team == payload.team
end
registerObjective(
    "destroy",
    "Destroy objects",
    { tag = tagField() },
    "Create objects with this tag and a durability above zero. Destruction by the quest owner counts."
)
registerObjective(
    "protect",
    "Protect an NPC",
    { tag = tagField() },
    "NPCs with this tag must survive for the set time; losing any of them fails the stage. Hostile NPCs with the same tag count as attackers. The player sees a marker and a health bar above the NPC."
)
registerObjective(
    "escort",
    "Escort an NPC",
    { tag = tagField(), follow = booleanField("The NPC follows the player", true) },
    "All NPCs with this tag must reach the area. If an NPC dies or is removed, the stage fails."
)
registerObjective(
    "vehicle",
    "Get into a vehicle",
    { tag = tagField() },
    "The player must take a seat in a vehicle of this run with this tag."
)

-- Conditions available to authored step routing.
Q.FeatureConditions = {
    variable = {
        title = "Quest variable",
        fields = {
            name = stringField("Variable", "progress", 64),
            comparison = stringField("Comparison", "ge", 32, { "eq", "ne", "ge", "gt", "le", "lt" }),
            value = numberField("Value", 1, -1000000, 1000000),
        },
    },
    has_weapon = {
        title = "Has a weapon",
        fields = { class = stringField("Weapon class", "weapon_pistol") },
    },
    has_item = {
        title = "Items collected",
        fields = {
            item = stringField("Item ID", "item", 64),
            amount = numberField("Count", 1, 1, 10000),
        },
    },
    has_money = {
        title = "Has money",
        requires = "money",
        fields = { amount = numberField("Amount", 100, 1, 10000000) },
    },
    has_game_item = {
        title = "Has an inventory item",
        requires = "items",
        fields = { item = itemField(), amount = numberField("Count", 1, 1, 100) },
    },
    job = {
        title = "Job, faction or class",
        fields = { job = { label = "Name or ID", type = "string", default = "", max = 128, picker = "job" } },
    },
}
local conditionHandlers = {
    has_money = function(player, run, params)
        return Q.GetMoney(player) >= (params.amount or 100)
    end,
    has_game_item = function(player, run, params)
        return Q.CountItems(player, params.item) >= (params.amount or 1)
    end,
    job = function(player, run, params)
        return Q.PlayerJobKeys(player)[Q.Lower(params.job or "")] == true
    end,
    has_weapon = function(player, run, params)
        return player:HasWeapon(params.class or "weapon_pistol")
    end,
    has_item = function(player, run, params)
        return (run.inventory[params.item or "item"] or 0) >= (params.amount or 1)
    end,
    variable = function(player, run, params)
        local value = (run.variables or {})[params.name or "progress"] or 0
        local expected = params.value or 1
        local comparisons = {
            eq = value == expected,
            ne = value ~= expected,
            ge = value >= expected,
            gt = value > expected,
            le = value <= expected,
            lt = value < expected,
        }
        return comparisons[params.comparison or "ge"] == true
    end,
}

for id, definition in pairs(Q.FeatureConditions) do
    Q.RegisterProvider("condition", id, {
        validate = function(params)
            return Q.ValidateParams(params, definition.fields)
                and (not params.name or Q.SafeID(params.name) ~= nil)
                and (definition.requires ~= "items" and (not params.item or Q.SafeID(params.item) ~= nil) or definition.requires == "items" and Q.GameItemID(params.item))
                and (id ~= "job" or isstring(params.job) and string.Trim(params.job) ~= "")
                and (not params.class or Q.WeaponClassAllowed(params.class))
        end,
        run = conditionHandlers[id],
    })
end

Q.RegisterProvider("reward", "give_item", Q.Actions.give_item)

local oldHint = Q.EffectParameterHint

function Q.EffectParameterHint(id, params)
    local definition = Q.FeatureActions[id]
    if definition and id ~= "console_command" then
        local ok, message = Q.ValidateParams(params or {}, definition.fields)
        if not ok then
            return definition.title .. ". " .. message
        end
        return Q.L("Check the parameters: %s. %s", definition.title, definition.hint or Q.L("The numbers must be within the allowed range."))
    end
    return oldHint(id, params)
end

-- Routing references are also used by the graph validator to detect cycles.
function Q.RouteTargets(node)
    local targets = {}
    local route = node.routing
    if not istable(route) then
        return targets
    end
    if route.mode == "goto" or route.mode == "finish" then
        targets[#targets + 1] = route.target
    elseif route.mode == "random" then
        for target in pairs(route.targets or {}) do
            targets[#targets + 1] = target
        end
    elseif route.mode == "condition" then
        targets[#targets + 1] = route.yes
        targets[#targets + 1] = route.no
    end
    return targets
end

local function validRouteTarget(id, nodes)
    local node = Q.SafeID(id) and nodes[id]
    return node and not Q.InList(node.type, { "Comment", "Group", "Start" })
end

local function validateDirectRoute(route, nodes)
    if not validRouteTarget(route.target, nodes) then
        return false, Q.L("Choose the next step")
    end
    return true
end

local function validateRandomRoute(route, nodes)
    if not istable(route.targets) or Q.Count(route.targets) < 1 or Q.Count(route.targets) > 32 then
        return false, Q.L("Choose from 1 to 32 random transitions")
    end
    for id, weight in pairs(route.targets) do
        local validWeight = Q.IsFinite(weight) and weight >= 1 and weight <= 100 and isInteger(weight)
        if not validRouteTarget(id, nodes) or not validWeight then
            return false, Q.L("Invalid target or weight of a transition")
        end
    end
    return true
end

local function validateConditionalRoute(route, nodes, stored)
    local condition = istable(route.condition) and Q.Conditions[route.condition.id]
    if not condition or not validRouteTarget(route.yes, nodes) or not validRouteTarget(route.no, nodes) then
        return false, Q.L("Choose a condition and both transitions")
    end
    local ok, valid = pcall(condition.validate, route.condition.params or {})
    if not ok or not valid then
        return false, Q.L("Invalid parameters of the transition condition")
    end
    local missing = SERVER and not stored and Q.MissingSupport(Q.FeatureConditions[route.condition.id], route.condition.params)
    if missing then
        return false, missing
    end
    return true
end

local routeValidators = {
    ["goto"] = validateDirectRoute,
    finish = validateDirectRoute,
    random = validateRandomRoute,
    condition = validateConditionalRoute,
}

function Q.ValidateRouting(route, nodes, stored)
    if not istable(route) then
        return false, Q.L("Unknown transition mode")
    end
    if route.mode == "next" then
        return true
    end
    local validate = routeValidators[route.mode]
    if not validate then
        return false, Q.L("Unknown transition mode")
    end
    return validate(route, nodes, stored)
end
