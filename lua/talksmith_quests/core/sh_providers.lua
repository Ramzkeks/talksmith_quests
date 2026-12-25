local Q = TalksmithQuests

local function amount(p)
    return Q.IsFinite(p.amount) and p.amount >= 1 and p.amount <= 1000
end

function Q.EffectParameterHint(id, p)
    p = istable(p) and p or {}
    if id == "console_command" then
        if not isstring(p.command) or p.command == "" then
            return Q.L("Enter the server command name in the \"Command\" field")
        end
        return Q.L("Command: one name without spaces; arguments: up to 512 characters, no ; or line breaks, quotes in pairs")
    elseif id == "spawn" then
        if not Q.SpawnClasses[p.class] then
            return Q.L("Choose an allowed class for the created object")
        end
        if p.class == "prop_physics" and (not isstring(p.model) or not util.IsValidModel(p.model)) then
            return Q.L("Enter an existing prop model, for example models/props_c17/oildrum001.mdl")
        end
        for _, axis in ipairs({ "x", "y", "z" }) do
            if not Q.IsFinite(p[axis]) or math.abs(p[axis]) > 32768 then
                return Q.L("Coordinate %s: a number from -32768 to 32768; you can use your own position", string.upper(axis))
            end
        end
        return Q.L("Choose when to remove the object: leaving the step or finishing the quest")
    elseif id == "health" or id == "armor" or id == "ammo" or id == "add_time" then
        if not amount(p) then
            return Q.L("Count: a number from 1 to 1000")
        end
        return Q.L("Enter an existing ammo type, for example Pistol")
    elseif id == "weapon" or id == "remove_weapon" then
        return Q.L("Enter a weapon class, for example weapon_pistol")
    elseif id == "notice" then
        return Q.L("The message must be text up to 256 characters")
    elseif id == "money" then
        return Q.L("Amount: a whole number from 1 to 10 000 000")
    end
    return Q.L("Check the required parameters of the action \"%s\"", tostring(id))
end

-- Pass arguments separately to the engine; never concatenate a console script.
function Q.ConsoleRewardArguments(p, ply)
    if not istable(p) or not isstring(p.command) or #p.command > 96 or not p.command:match("^[%w_%.%-]+$") then
        return nil
    end
    local source = p.arguments or ""
    if not isstring(source) or #source > 512 or source:find("[;%c]") then
        return nil
    end
    local args, token, quoted, started = {}, {}, false, false
    for i = 1, #source do
        local char = source:sub(i, i)
        if char == '"' then
            quoted = not quoted
            started = true
        elseif char == " " and not quoted then
            if started then
                args[#args + 1] = table.concat(token)
                token = {}
                started = false
            end
        else
            token[#token + 1] = char
            started = true
        end
    end
    if quoted then
        return nil
    end
    if started then
        args[#args + 1] = table.concat(token)
    end
    if #args > 32 then
        return nil
    end
    if ply then
        for i, value in ipairs(args) do
            args[i] = value
                :gsub("{steamid64}", function()
                    return ply:SteamID64()
                end)
                :gsub("{userid}", function()
                    return tostring(ply:UserID())
                end)
        end
    end
    return args
end

Q.RegisterProvider("reward", "console_command", {
    validate = function(p)
        return Q.ConsoleRewardArguments(p) ~= nil
    end,
    run = function(ply, r, p)
        local args = Q.ConsoleRewardArguments(p, ply)
        if not args then
            return false
        end
        RunConsoleCommand(p.command, unpack(args))
        return true
    end,
})
Q.RegisterProvider("condition", "completed", {
    validate = function(p)
        return Q.SafeID(p.quest) ~= nil
    end,
    run = function(ply, run, p)
        local d = Q.Progress.Load(ply)
        for _, h in ipairs(d and d.history or {}) do
            if h.quest == p.quest and h.status == "completed" and not h.test then
                return true
            end
        end
        return false
    end,
})
Q.RegisterProvider("condition", "team", {
    validate = function(p)
        return Q.IsFinite(p.team)
    end,
    run = function(ply, run, p)
        return ply:Team() == p.team
    end,
})
local providers = {
    health = {
        validate = amount,
        run = function(ply, r, p)
            ply:SetHealth(math.min(ply:GetMaxHealth(), ply:Health() + p.amount))
            return true
        end,
    },
    armor = {
        validate = amount,
        run = function(ply, r, p)
            ply:SetArmor(math.min(100, ply:Armor() + p.amount))
            return true
        end,
    },
    weapon = {
        validate = function(p)
            return Q.WeaponClassAllowed and Q.WeaponClassAllowed(p.class) or isstring(p.class) and p.class:match("^weapon_[a-z0-9_]+$") ~= nil
        end,
        run = function(ply, r, p)
            -- Give returns nothing when the player already carries the weapon
            -- (it only tops up ammo): that is a success, not a failure.
            local owned = ply:HasWeapon(p.class)
            return IsValid(ply:Give(p.class)) or owned
        end,
    },
    ammo = {
        validate = function(p)
            return amount(p) and isstring(p.ammo) and game.GetAmmoID(p.ammo) >= 0
        end,
        run = function(ply, r, p)
            ply:GiveAmmo(p.amount, p.ammo, true)
            return true
        end,
    },
    notice = {
        validate = function(p)
            return isstring(p.text) and Q.Length(p.text) <= 256
        end,
        run = function(ply, r, p)
            ply:ChatPrint(p.text)
            return true
        end,
    },
}
for id, p in pairs(providers) do
    Q.RegisterProvider("action", id, p)
    Q.RegisterProvider("reward", id, p)
end
Q.RegisterProvider("action", "cleanup", {
    validate = function()
        return true
    end,
    run = function(ply, r)
        Q.Runtime.Cleanup(r)
        return true
    end,
})
Q.RegisterProvider("action", "add_time", {
    validate = amount,
    run = function(ply, r, p)
        if r.deadline then
            r.deadline = r.deadline + p.amount
        end
        return true
    end,
})

Q.RegisterProvider("action", "remove_weapon", {
    validate = function(p)
        return Q.WeaponClassAllowed and Q.WeaponClassAllowed(p.class) or isstring(p.class) and p.class:match("^weapon_[a-z0-9_]+$") ~= nil
    end,
    run = function(ply, r, p)
        ply:StripWeapon(p.class)
        return true
    end,
})
Q.SpawnClasses = { npc_zombie = true, npc_headcrab = true, npc_combine_s = true, prop_physics = true }
Q.RegisterProvider("action", "spawn", {
    validate = function(p)
        return Q.SpawnClasses[p.class] == true
            and Q.IsFinite(p.x)
            and Q.IsFinite(p.y)
            and Q.IsFinite(p.z)
            and math.abs(p.x) <= 32768
            and math.abs(p.y) <= 32768
            and math.abs(p.z) <= 32768
            and (p.class ~= "prop_physics" or isstring(p.model) and util.IsValidModel(p.model))
            and Q.InList(p.cleanup or "finish", { "exit", "finish" })
    end,
    run = function(ply, r, p, effectID)
        local count = 0
        for ent, owner in pairs(Q.Runtime.Owned) do
            if IsValid(ent) and owner.run == r.id then
                count = count + 1
            end
        end
        if count >= 32 then
            return false
        end
        r.spawns = r.spawns or {}
        r.spawns[effectID] = { params = Q.Copy(p), node = r.node }
        return Q.Runtime.SpawnOwned(ply, r, r.spawns[effectID], effectID)
    end,
})

local money = {
    validate = function(p)
        return Q.IsFinite(p.amount) and p.amount >= 1 and p.amount <= 10000000 and p.amount == math.floor(p.amount)
    end,
    run = function(ply, r, p)
        return Q.GiveMoney(ply, p.amount, r)
    end,
}
Q.RegisterProvider("reward", "money", money)
Q.RegisterProvider("action", "money", money)
