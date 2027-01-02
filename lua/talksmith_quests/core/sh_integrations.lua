-- Built-in support of gamemodes. Sandbox is the base: everything that needs
-- nothing but Garry's Mod. DarkRP adds money and jobs; Helix adds characters
-- (server/sv_helix.lua), money, inventory items, factions and classes.
-- Another economy can connect through hooks, they are asked first:
--   TalksmithQuests.GiveMoney(player, amount, run)  true: paid, false: failed
--   TalksmithQuests.TakeMoney(player, amount, run)  true: taken, false: failed
--   TalksmithQuests.GetMoney(player)                the player's money
local Q = TalksmithQuests

local function darkrp()
    local meta = FindMetaTable("Player")
    return DarkRP ~= nil or meta ~= nil and meta.addMoney ~= nil
end
local function helix()
    return istable(ix) and istable(ix.char) and istable(ix.currency)
end

function Q.Mode()
    return helix() and "helix" or darkrp() and "darkrp" or "sandbox"
end
Q.ModeNames = { sandbox = "Sandbox", darkrp = "DarkRP", helix = "Helix" }

-- The Helix character in use, nil without Helix or before one is chosen.
function Q.Character(ply)
    if not helix() or not IsValid(ply) or not isfunction(ply.GetCharacter) then
        return nil
    end
    return ply:GetCharacter() or nil
end

local wallet = { value = "WalletMoney", folder = "wallet" }
local bank = { value = "BankMoney", folder = "bank" }

function Q.HasNMoney()
    return NMONEY2_MAXVALUE ~= nil and Q.Mode() == "sandbox"
end

local function nmoneyFile(ply, place)
    return "nmoney2/" .. place.folder .. "/" .. string.Replace(ply:SteamID(), ":", "") .. ".txt"
end

local function nmoneyRead(ply, place)
    local amount = tonumber(ply:GetNWString(place.value))
    if not amount and SERVER and not ply:IsBot() then
        amount = tonumber(file.Read(nmoneyFile(ply, place), "DATA") or "")
    end
    return math.max(0, math.floor(amount or 0))
end

local function nmoneyWrite(ply, place, amount)
    local text = string.format("%.0f", amount)
    ply:SetNWString(place.value, text)
    if not ply:IsBot() then
        file.Write(nmoneyFile(ply, place), text)
    end
end

function Q.NMoneyWalletLimit()
    return math.max(0, math.floor(tonumber((nMoneyServerSettings or {}).MAX_WALLET_MONEY) or 5000))
end

function Q.NMoneyRoom(ply)
    return math.max(0, Q.NMoneyWalletLimit() - nmoneyRead(ply, wallet))
end

function Q.NMoneyToBank(ply, amount)
    nmoneyWrite(ply, bank, math.min(tonumber(NMONEY2_MAXVALUE) or amount, nmoneyRead(ply, bank) + amount))
end

local function nmoneyGive(ply, amount)
    local cash = math.min(amount, Q.NMoneyRoom(ply))
    local rest = amount - cash
    if cash > 0 then
        nmoneyWrite(ply, wallet, nmoneyRead(ply, wallet) + cash)
    end
    if rest > 0 then
        Q.NMoneyToBank(ply, rest)
    end
    return true, rest
end

local function nmoneyTake(ply, amount)
    local held = nmoneyRead(ply, wallet)
    local cash = math.min(amount, held)
    if cash > 0 then
        nmoneyWrite(ply, wallet, held - cash)
    end
    if amount > cash then
        nmoneyWrite(ply, bank, math.max(0, nmoneyRead(ply, bank) - (amount - cash)))
    end
    return true
end

-- MONEY -----------------------------------------------------------------------
local function hooked(name)
    local hooks = hook.GetTable()[name]
    return hooks ~= nil and next(hooks) ~= nil
end

function Q.MoneySupported()
    return hooked("TalksmithQuests.GiveMoney") or Q.Mode() ~= "sandbox" or Q.HasNMoney()
end

-- Taking and counting: an economy that only answers GiveMoney cannot do it.
function Q.MoneyTakeSupported()
    if hooked("TalksmithQuests.GiveMoney") or hooked("TalksmithQuests.TakeMoney") then
        return hooked("TalksmithQuests.TakeMoney") and hooked("TalksmithQuests.GetMoney")
    end
    return Q.Mode() ~= "sandbox" or Q.HasNMoney()
end

function Q.FormatMoney(amount)
    if DarkRP and DarkRP.formatMoney then
        return DarkRP.formatMoney(amount)
    end
    if helix() and isfunction(ix.currency.Get) then
        return ix.currency.Get(amount)
    end
    local text = string.Comma and string.Comma(amount) or tostring(amount)
    return Q.HasNMoney() and text .. "$" or "$" .. text
end

function Q.GetMoney(ply)
    local amount = hook.Run("TalksmithQuests.GetMoney", ply)
    if amount == nil then
        local character = Q.Character(ply)
        if character then
            amount = character:GetMoney()
        elseif isfunction(ply.getDarkRPVar) then
            amount = ply:getDarkRPVar("money")
        elseif Q.HasNMoney() then
            amount = nmoneyRead(ply, wallet) + nmoneyRead(ply, bank)
        end
    end
    return tonumber(amount) or 0
end

function Q.GiveMoney(ply, amount, run)
    local paid = hook.Run("TalksmithQuests.GiveMoney", ply, amount, run)
    if paid ~= nil then
        return paid ~= false
    end
    if isfunction(ply.addMoney) then
        ply:addMoney(amount)
        return true
    end
    if Q.HasNMoney() then
        return nmoneyGive(ply, amount)
    end
    local character = Q.Character(ply)
    return character ~= nil and character:GiveMoney(amount) ~= false
end

function Q.TakeMoney(ply, amount, run)
    if amount <= 0 then
        return true
    end
    local taken = hook.Run("TalksmithQuests.TakeMoney", ply, amount, run)
    if taken ~= nil then
        return taken ~= false
    end
    if Q.GetMoney(ply) < amount then
        return false
    end
    if isfunction(ply.addMoney) then
        ply:addMoney(-amount)
        return true
    end
    if Q.HasNMoney() then
        return nmoneyTake(ply, amount)
    end
    local character = Q.Character(ply)
    return character ~= nil and character:TakeMoney(amount) ~= false
end

-- INVENTORY ITEMS (Helix) -------------------------------------------------------
function Q.ItemsSupported()
    return helix() and istable(ix.item) and istable(ix.item.list)
end

function Q.GameItem(id)
    return Q.ItemsSupported() and isstring(id) and ix.item.list[id] or nil
end

function Q.GameItemName(id)
    local item = Q.GameItem(id)
    return item and isstring(item.name) and item.name ~= "" and item.name or tostring(id)
end

function Q.GameItemID(value)
    return isstring(value) and #value >= 1 and #value <= 128 and value:match("^[%w_%-%.]+$") ~= nil
end

-- What a quest may take: never something worn or a bag with things inside.
local function removable(ply, id)
    local character = Q.Character(ply)
    local inventory = character and character:GetInventory()
    local result = {}
    if not inventory or not Q.GameItem(id) then
        return result, inventory
    end
    for _, item in pairs(inventory:GetItemsByUniqueID(id)) do
        local bag = item.isBag and ix.item.inventories[item:GetData("id")]
        if not item:GetData("equip") and not (bag and next(bag:GetItems()) ~= nil) then
            result[#result + 1] = item
        end
    end
    return result, inventory
end

function Q.CountItems(ply, id)
    return #removable(ply, id)
end

function Q.TakeItems(ply, id, amount)
    local items = removable(ply, id)
    if #items < amount then
        return false
    end
    for index = 1, amount do
        items[index]:Remove()
    end
    return true
end

-- A full inventory must not cost the player the reward or fail the quest: what
-- does not fit is dropped next to the character, as Helix itself does.
function Q.GiveItems(ply, id, amount)
    local _, inventory = removable(ply, id)
    if not inventory or not Q.GameItem(id) then
        return false
    end
    local dropped = 0
    for _ = 1, amount do
        if not inventory:Add(id, 1) then
            dropped = dropped + 1
            ix.item.Spawn(id, ply:GetPos() + ply:GetForward() * 24 + Vector(0, 0, 16 + dropped % 8 * 4))
        end
    end
    return true, dropped
end

-- JOBS, FACTIONS, CLASSES -------------------------------------------------------
local function addKey(keys, value)
    if isstring(value) and value ~= "" then
        keys[Q.Lower(value)] = true
    end
end

-- A player matches by the DarkRP job command, the Helix faction or class ID,
-- or the team name. The comparison ignores letter case.
function Q.PlayerJobKeys(ply)
    local keys = {}
    if not IsValid(ply) then
        return keys
    end
    local teamID = ply:Team()
    local job = RPExtraTeams and RPExtraTeams[teamID]
    addKey(keys, istable(job) and job.command)
    addKey(keys, team and team.GetName and team.GetName(teamID))
    local character = Q.Character(ply)
    if character then
        local faction = ix.faction and ix.faction.indices[ply:Team()]
        local class = ix.class and ix.class.list[character:GetClass()]
        for _, info in ipairs({ faction or {}, class or {} }) do
            addKey(keys, info.uniqueID)
            addKey(keys, info.name)
        end
    end
    return keys
end

-- For the editor: what can be chosen in "Who can take the quest".
function Q.JobList()
    local result = {}
    if helix() and ix.faction and istable(ix.faction.indices) then
        for _, faction in pairs(ix.faction.indices) do
            result[#result + 1] = { name = faction.name, command = faction.uniqueID, team = faction.index, kind = "faction" }
        end
        for _, class in pairs(ix.class and ix.class.list or {}) do
            result[#result + 1] = { name = class.name, command = class.uniqueID, kind = "class" }
        end
    else
        for id, info in pairs(team.GetAllTeams()) do
            local job = RPExtraTeams and RPExtraTeams[id]
            if isnumber(id) and id > 0 and id < 1000 and istable(info) and isstring(info.Name) then
                result[#result + 1] = { name = info.Name, command = istable(job) and job.command or nil, category = istable(job) and job.category or nil, team = id }
            end
        end
    end
    table.sort(result, function(a, b)
        if (a.kind or "") ~= (b.kind or "") then
            return a.kind == "faction"
        end
        return tostring(a.name) < tostring(b.name)
    end)
    return result
end

-- What an action, a reward or a condition needs from the server. Returns the
-- reason in words when the server does not have it.
function Q.MissingSupport(definition, params)
    local need = istable(definition) and definition.requires
    if need == "money" and not Q.MoneyTakeSupported() then
        return Q.L("The server has no money that quests can check and take: DarkRP, Helix or nMoney2 is needed")
    end
    if need == "items" then
        if not Q.ItemsSupported() then
            return Q.L("Inventory items need Helix")
        end
        if not Q.GameItem((params or {}).item) then
            return Q.L("There is no such item on the server: %s", tostring((params or {}).item))
        end
    end
end

function Q.ParseClock(text)
    if not isstring(text) then
        return nil
    end
    local hours, minutes, half = string.match(string.lower(string.Trim(text)), "^(%d%d?):(%d%d)%s*([ap]?m?)$")
    hours, minutes = tonumber(hours), tonumber(minutes)
    if not hours or minutes > 59 then
        return nil
    end
    if half == "am" or half == "pm" then
        if hours < 1 or hours > 12 then
            return nil
        end
        hours = hours % 12 + (half == "pm" and 12 or 0)
    elseif half ~= "" or hours > 23 then
        return nil
    end
    return hours * 60 + minutes
end

function Q.ClockText(minutes)
    minutes = math.floor(minutes) % 1440
    return string.format("%02d:%02d", math.floor(minutes / 60), minutes % 60)
end

function Q.ClockSupported()
    return istable(StormFox2) and istable(StormFox2.Time) and isfunction(StormFox2.Time.Get)
end

function Q.GameClock()
    if not Q.ClockSupported() then
        return nil
    end
    local ok, minutes = pcall(StormFox2.Time.Get)
    return ok and Q.IsFinite(minutes) and minutes % 1440 or nil
end

function Q.HoursOpen(settings)
    local from, to = Q.ParseClock(settings.hours_from), Q.ParseClock(settings.hours_to)
    if not from or not to or from == to then
        return true
    end
    local now = Q.GameClock()
    if not now then
        return false, Q.L("The hours of this quest need StormFox 2. Please tell an administrator")
    end
    local open = from < to and now >= from and now < to or from > to and (now >= from or now < to)
    if open then
        return true
    end
    return false, Q.L("Available from %s to %s", Q.ClockText(from), Q.ClockText(to))
end

-- HANDING OVER ------------------------------------------------------------------
-- The "Hand over" goal takes the quest's own items (no source), inventory
-- items of the character or money.
Q.DeliverySources = { "inventory", "money" }

function Q.DeliveryNeeds(objective)
    if objective.source == "money" then
        return { requires = "money" }
    elseif objective.source == "inventory" then
        return { requires = "items" }
    end
end

function Q.CanDeliver(ply, run, objective)
    if objective.source == "money" then
        return Q.GetMoney(ply) >= objective.target
    elseif objective.source == "inventory" then
        return Q.CountItems(ply, objective.item) >= objective.target
    end
    return (run.inventory[objective.item] or 0) >= objective.target
end

-- A test run checks the goal, but leaves the author's own things alone.
function Q.TakeDelivery(ply, run, objective)
    if objective.source == "money" then
        return run.test == true or Q.TakeMoney(ply, objective.target, run)
    elseif objective.source == "inventory" then
        return run.test == true or Q.TakeItems(ply, objective.item, objective.target)
    end
    run.inventory[objective.item] = run.inventory[objective.item] - objective.target
    return true
end

function Q.DeliveryText(objective)
    if objective.source == "money" then
        return Q.FormatMoney(objective.target)
    elseif objective.source == "inventory" then
        return Q.GameItemName(objective.item) .. " ×" .. objective.target
    end
end
