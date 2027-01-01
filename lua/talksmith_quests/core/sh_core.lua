local Q = TalksmithQuests

Q.Config = Q.Config or {
    max_definitions = 256,
    max_stages = 64,
    max_objectives = 16,
    max_doc_bytes = 524288,
    max_progress_bytes = 524288,
    max_quests_per_player = 256,
    backups = 5,
    corpse_time = 20 -- Seconds before the body of a killed quest NPC goes away.
}

Q.Objectives = Q.Objectives or {}
Q.Objectives.Registry = Q.Objectives.Registry or {}
Q.Objectives.Catalog = Q.Objectives.Catalog or {}
Q.Definitions = Q.Definitions or {}
Q.Definitions.Registry = Q.Definitions.Registry or {}
Q.Runtime = Q.Runtime or {}
Q.Progress = Q.Progress or {}
Q.Network = Q.Network or {}
Q.Client = Q.Client or {}

function Q.Count(value)
    if not istable(value) then
        return 0
    end
    local count = 0
    for _ in pairs(value) do
        count = count + 1
    end
    return count
end

function Q.Copy(value, seen)
    if not istable(value) then
        return value
    end

    seen = seen or {}
    if seen[value] then
        return seen[value]
    end

    local result = {}
    seen[value] = result
    for key, child in pairs(value) do
        result[Q.Copy(key, seen)] = Q.Copy(child, seen)
    end
    return result
end

function Q.SafeID(value)
    if not isstring(value) or #value < 1 or #value > 64 then
        return nil
    end

    value = string.lower(value)
    if not string.match(value, "^[a-z0-9][a-z0-9_%-]*$") then
        return nil
    end
    return value
end

-- NPC references in quests: a quest NPC ID ("giver1") or a TalkSmith Dialogue
-- Actor, addressed by the ID of its own dialogue ("dialogue:merchant").
Q.DialogueActorPrefix = "dialogue:"

function Q.DialogueActorID(value)
    if isstring(value) and string.sub(value, 1, #Q.DialogueActorPrefix) == Q.DialogueActorPrefix then
        return Q.SafeID(string.sub(value, #Q.DialogueActorPrefix + 1))
    end
end

function Q.ActorRef(value)
    local dialogue = Q.DialogueActorID(value)
    if dialogue then
        return Q.DialogueActorPrefix .. dialogue
    end
    return Q.SafeID(value)
end

function Q.SafeRefID(value)
    if not isstring(value) or #value < 1 or #value > 96 then
        return nil
    end

    value = string.lower(value)
    if not string.match(value, "^[a-z0-9][a-z0-9_.%-]*$") then
        return nil
    end
    if string.find(value, "..", 1, true) or string.sub(value, -1) == "." then
        return nil
    end
    return value
end

-- string.lower only knows ASCII: "Волки" and "волки" would stay different.
local cyrillic = {}
for code = 0x410, 0x42F do
    cyrillic[utf8.char(code)] = utf8.char(code + 0x20)
end
for code = 0x400, 0x40F do
    cyrillic[utf8.char(code)] = utf8.char(code + 0x50)
end
function Q.Lower(value)
    return (string.gsub(string.lower(tostring(value or "")), "\208[\128-\175]", cyrillic))
end

-- Text length in characters; Cyrillic takes two bytes per letter.
function Q.Length(value)
    return utf8.len(value) or #value
end

-- Cut to a byte limit without splitting a letter.
function Q.CutText(value, bytes)
    value = tostring(value or "")
    if #value <= bytes then
        return value
    end
    local last = bytes
    while last > 0 do
        local following = string.byte(value, last + 1)
        if following < 128 or following > 191 then
            break
        end
        last = last - 1
    end
    return string.sub(value, 1, last)
end

-- JSON keys stay strings: IDs made of digits ("1", "007") must not turn into
-- numbers, or progress and choices saved under them are lost after a reload.
function Q.Decode(raw)
    return util.JSONToTable(raw, false, true)
end

-- 09:59, 1:05:00, 2 д 3 ч.
function Q.TimeText(seconds)
    seconds = math.max(0, math.ceil(tonumber(seconds) or 0))
    if seconds >= 86400 then
        local hours = math.floor(seconds % 86400 / 3600)
        return Q.L("%s d%s", math.floor(seconds / 86400), hours > 0 and Q.L(" %s h", hours) or "")
    elseif seconds >= 3600 then
        return string.format("%d:%02d:%02d", math.floor(seconds / 3600), math.floor(seconds % 3600 / 60), seconds % 60)
    end
    return string.format("%02d:%02d", math.floor(seconds / 60), seconds % 60)
end

-- Player-facing texts for internal codes. Unknown codes are not shown.
local broken = "The quest is set up incorrectly. Please tell an administrator"
Q.Reasons = {
    timeout = "Time is up",
    stage_timeout = "Time for this stage is up",
    protected_target_lost = "The protected target was lost",
    quest_vehicle_lost = "The quest vehicle was lost",
    left_required_area = "You left the required area",
    death = "You died",
    team_change = "You changed team",
    disconnect = "You left the server",
    dialogue = "That is how the conversation ended",
    fail_node = "The quest conditions were not met",
    reward_requires_review = "The reward could not be given. Please tell an administrator",
    effect_requires_review = "The quest was interrupted by a server failure",
    spawn_restore_failed = "Could not bring the quest objects back to the map",
    effect_failed = broken,
    exit_effect_failed = broken,
    enter_effect_failed = broken,
    complete_effect_failed = broken,
    interrupt_effect_failed = broken,
    progress_effect_failed = broken,
    action_failed = broken,
    condition_unavailable = broken,
    condition_error = broken,
    missing_edge = broken,
    visit_limit = broken,
    transition_budget = broken,
    definition_unavailable = broken,
    not_published = "This quest is no longer offered",
    run_unavailable = "This quest is already over",
    run_paused = "You cannot do this now: the quest is paused or you are dead",
    permission_denied = "Not enough rights",
    progress_unavailable = "Quest progress is temporarily unavailable",
    progress_locked = "Quest progress is temporarily unavailable",
    character_required = "Choose a character first",
    identity_unavailable = "Quest progress is temporarily unavailable",
}
Q.Localize(Q.Reasons, true)
function Q.ReasonText(reason)
    if not isstring(reason) or reason == "" then
        return ""
    end
    -- Ready sentences pass through; bare codes (latin, underscores) do not.
    return Q.Reasons[reason] or (string.match(reason, "^[%w_%.%-]+$") and "" or Q.T(reason))
end

local weaponNames = Q.Localize({
    weapon_pistol = "Pistol", weapon_357 = ".357 Revolver", weapon_smg1 = "Submachine gun", weapon_ar2 = "Pulse rifle",
    weapon_shotgun = "Shotgun", weapon_crossbow = "Crossbow", weapon_rpg = "Rocket launcher", weapon_frag = "Grenade", weapon_slam = "SLAM mine",
    weapon_crowbar = "Crowbar", weapon_stunstick = "Stun baton", weapon_physcannon = "Gravity gun", weapon_physgun = "Physics gun",
    weapon_bugbait = "Bugbait", weapon_medkit = "Medkit", weapon_fists = "Fists", gmod_tool = "Tool gun", gmod_camera = "Camera",
}, true)
local ammoNames = Q.Localize({
    pistol = "for the pistol", ["357"] = "for the revolver", smg1 = "for the submachine gun", smg1_grenade = "submachine gun grenades",
    ar2 = "for the pulse rifle", ar2altfire = "energy orbs", buckshot = "for the shotgun", xbowbolt = "crossbow bolts",
    rpg_round = "rockets", grenade = "grenades", slam = "SLAM mines",
}, true)
function Q.WeaponName(class)
    class = tostring(class or "")
    if weaponNames[class] then
        return weaponNames[class]
    end
    local stored = weapons and weapons.GetStored and weapons.GetStored(class)
    local listed = list and list.Get and (list.Get("Weapon") or {})[class]
    for _, name in ipairs({ stored and stored.PrintName or "", listed and listed.PrintName or "" }) do
        if isstring(name) and name ~= "" and string.sub(name, 1, 1) ~= "#" then
            return name
        end
    end
    return (string.gsub(string.gsub(class, "^weapon_", ""), "_", " "))
end
function Q.AmmoName(ammo)
    return ammoNames[string.lower(tostring(ammo or ""))] or tostring(ammo or "")
end

function Q.ClampString(value, maximum)
    value = tostring(value or "")
    if #value > maximum then
        return string.sub(value, 1, maximum)
    end
    return value
end

function Q.IsFinite(value)
    return isnumber(value) and value == value and value ~= math.huge and value ~= -math.huge
end

function Q.InList(value, options)
    for _, option in ipairs(options or {}) do
        if value == option then
            return true
        end
    end
    return false
end

function Q.SortedKeys(value)
    local keys = {}
    for key in pairs(value or {}) do
        keys[#keys + 1] = key
    end
    table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
    return keys
end

-- Messages name the field the way the editor shows it, not its internal key.
function Q.ValidateParams(params, schema)
    if not istable(params) then
        return false, Q.L("There are no settings")
    end

    if Q.Count(params) > 32 then
        return false, Q.L("Too many settings")
    end

    for name, spec in pairs(schema or {}) do
        local value = params[name]
        local label = Q.L("Field \"%s\": ", spec.label or name)
        if value == nil then
            if spec.required then
                return false, Q.L("%sfill it in", label)
            end
        else
            if spec.type == "string" then
                if not isstring(value) then
                    return false, Q.L("%stext is needed", label)
                end
                if spec.min and Q.Length(value) < spec.min then
                    return false, Q.L("%sat least %s characters", label, spec.min)
                end
                if spec.max and Q.Length(value) > spec.max then
                    return false, Q.L("%sat most %s characters", label, spec.max)
                end
            elseif spec.type == "number" or spec.type == "integer" then
                if not Q.IsFinite(value) then
                    return false, Q.L("%sa number is needed", label)
                end
                if spec.type == "integer" and value ~= math.floor(value) then
                    return false, Q.L("%sa whole number is needed", label)
                end
                if spec.min and value < spec.min then
                    return false, Q.L("%sat least %s", label, spec.min)
                end
                if spec.max and value > spec.max then
                    return false, Q.L("%sat most %s", label, spec.max)
                end
            elseif spec.type == "boolean" and not isbool(value) then
                return false, Q.L("%s\"yes\" or \"no\" is needed", label)
            end

            if spec.options and not Q.InList(value, spec.options) then
                return false, Q.L("%schoose a value from the list", label)
            end
        end
    end

    for name, value in pairs(params) do
        if not schema[name] then
            return false, Q.L("Unneeded setting: %s", tostring(name))
        end
        if istable(value) or isfunction(value) or isentity(value) then
            return false, Q.L("The setting \"%s\" cannot be a list", tostring(name))
        end
    end

    return true
end

function Q.Objectives.Register(id, definition)
    id = Q.SafeRefID(id)
    if not id or not istable(definition) or not isstring(definition.event) then
        return false
    end

    definition.id = id
    definition.params = definition.params or {}
    Q.Objectives.Registry[id] = definition
    if Q.ObjectiveTypes then Q.ObjectiveTypes[id] = true end
    return true
end

function Q.Objectives.Get(id)
    return Q.Objectives.Registry[id] or Q.Objectives.Catalog[id]
end

function Q.Objectives.GetCatalog()
    local catalog = {}
    for id, definition in pairs(Q.Objectives.Registry) do
        catalog[id] = {
            id = id,
            title = definition.title or id,
            description = definition.description or "",
            event = definition.event,
            params = Q.Copy(definition.params or {})
        }
    end
    return catalog
end


-- Model paths are accepted as legacy item keys without changing delivery IDs.
function TalksmithQuests.IsItemModel(value)
    return isstring(value) and #value<=260 and value:lower():match("^models/[%w_/%-%.]+%.mdl$")~=nil and not value:find("..",1,true)
end
function TalksmithQuests.ItemModel(objective)
    local model=objective.model
    if not model or model=="" then model=objective.item end
    return TalksmithQuests.IsItemModel(model) and model or nil
end

function TalksmithQuests.NPCDefaults()
    return {name=Q.L("Quest NPC"),subtitle="",model="models/Humans/Group01/male_02.mdl",scale=1.05,skin=0,bodygroups="",sequence="idle_all_01",sequences={},show_name=true,name_offset=82,distance=160}
end
function TalksmithQuests.NormalizeNPC(input, defaults)
    if not istable(input) then return nil,Q.L("Invalid NPC settings") end
    local out=(defaults or TalksmithQuests.NPCDefaults)()
    for key in pairs(out) do if input[key]~=nil then out[key]=input[key] end end
    out.name,out.subtitle=TalksmithQuests.StoredText(out.name),TalksmithQuests.StoredText(out.subtitle)
    -- Limits are in bytes (networked strings); the message counts Cyrillic letters.
    for key,limit in pairs({name={192,Q.L("Name: up to 96 characters")},subtitle={192,Q.L("Subtitle: up to 96 characters")},sequence={128,Q.L("Animation: up to 128 characters")},bodygroups={128,Q.L("Model parts: up to 128 characters")}}) do
        if not isstring(out[key]) or #out[key]>limit[1] then return nil,limit[2] end
    end
    if not TalksmithQuests.IsItemModel(out.model) then return nil,Q.L("Invalid NPC model path") end
    if not out.bodygroups:match("^[%d%s]*$") then return nil,Q.L("Model parts: numbers separated by spaces") end
    for key,range in pairs({scale={0.25,4},skin={0,255},name_offset={0,300},distance={32,512}}) do
        if not TalksmithQuests.IsFinite(out[key]) or out[key]<range[1] or out[key]>range[2] then return nil,Q.L("%s: from %s to %s", ({scale=Q.L("Size"),skin=Q.L("Skin"),name_offset=Q.L("Name height"),distance=Q.L("Talking distance")})[key], range[1], range[2]) end
    end
    if type(out.show_name)~="boolean" then return nil,Q.L("Invalid NPC name display") end
    if not istable(out.sequences) then return nil,Q.L("Invalid list of NPC animations") end
    local sequences={}
    for key,value in pairs(out.sequences) do
        if type(key)~="number" or key<1 or key>32 or key%1~=0 or not isstring(value) or value=="" or #value>128 then
            return nil,Q.L("NPC list: at most 32 animations, names up to 128 characters")
        end
        sequences[key]=value
    end
    local count=0; for _ in pairs(sequences) do count=count+1 end
    for i=1,count do if not sequences[i] then return nil,Q.L("Invalid order of NPC animations") end end
    out.sequences=sequences
    out.skin=math.floor(out.skin)
    return out
end

-- Quest boards share the NPC settings format; only the defaults differ.
function TalksmithQuests.BoardDefaults()
    return {name=Q.L("Quest board"),subtitle=Q.L("Quests for everyone"),model="models/props_c17/Frame002a.mdl",scale=1,skin=0,bodygroups="",sequence="",sequences={},show_name=true,name_offset=40,distance=160}
end

-- Jobs, factions or teams a quest is limited to (see Q.PlayerJobKeys).
function TalksmithQuests.JobAllowed(ply, settings)
    local list = istable(settings) and settings.jobs
    if not istable(list) or #list == 0 then return true end
    local keys, listed = TalksmithQuests.PlayerJobKeys(ply), false
    for _, job in ipairs(list) do
        if keys[TalksmithQuests.Lower(job)] then listed = true break end
    end
    if settings.jobs_mode == "deny" then return not listed end
    return listed
end

-- Server-wide look of the quest UI, HUD and sounds. Colors are hex RGB.
TalksmithQuests.StyleDefaults = {
    accent = "4EA4B0", success = "5BAA78", danger = "CD5B52", warning = "D2A248",
    background = "0D1113", text = "EBEFED",
    hud_opacity = 80, hud_scale = 100, hud_side = "right",
    banner = true, banner_time = 4,
    npc_markers = true, npc_marker_distance = 38, goal_markers = true,
    sound_volume = 80,
    sounds = {
        accept = "talksmith/quests/accept.wav", stage = "talksmith/quests/stage.wav",
        progress = "talksmith/quests/progress.wav", objective = "talksmith/quests/objective.wav",
        ready = "talksmith/quests/ready.wav", complete = "talksmith/quests/complete.wav",
        fail = "talksmith/quests/fail.wav",
    },
}
function TalksmithQuests.HexColor(value)
    if not isstring(value) then return nil end
    local hex = value:gsub("^#", ""):upper()
    if not hex:match("^%x%x%x%x%x%x$") then return nil end
    return tonumber(hex:sub(1, 2), 16), tonumber(hex:sub(3, 4), 16), tonumber(hex:sub(5, 6), 16), hex
end
function TalksmithQuests.NormalizeStyle(input)
    local Q = TalksmithQuests
    local out = Q.Copy(Q.StyleDefaults)
    if not istable(input) then return out end
    for _, key in ipairs({ "accent", "success", "danger", "warning", "background", "text" }) do
        local _, _, _, hex = Q.HexColor(input[key])
        if hex then out[key] = hex end
    end
    for key, range in pairs({ hud_opacity = { 20, 100 }, hud_scale = { 70, 150 }, banner_time = { 2, 10 }, sound_volume = { 0, 100 }, npc_marker_distance = { 5, 150 } }) do
        local value = tonumber(input[key])
        if Q.IsFinite(value) then out[key] = math.Clamp(math.floor(value), range[1], range[2]) end
    end
    if input.hud_side == "left" or input.hud_side == "right" then out.hud_side = input.hud_side end
    for _, key in ipairs({ "banner", "npc_markers", "goal_markers" }) do
        if isbool(input[key]) then out[key] = input[key] end
    end
    for key in pairs(out.sounds) do
        local path = istable(input.sounds) and input.sounds[key]
        -- Empty means silent; otherwise a relative path inside sound/.
        if path == "" or isstring(path) and #path <= 160 and path:match("^[%w_/%.%-]+%.[wmo][agp][v3g]$") and not path:find("..", 1, true) then
            out.sounds[key] = path
        end
    end
    return out
end
