local Q = TalksmithQuests
local R = Q.Runtime
local rewards = R.RewardEntities
local sequence = 0

local function allowed(ply, entity)
    local reward = rewards[entity]
    return not reward or reward.shared or ply:SteamID64() == reward.owner
end

R.RewardAllowed = allowed

local function guardTouch(entity)
    for _, name in ipairs({ "StartTouch", "Touch", "EndTouch" }) do
        local original = entity[name]
        if isfunction(original) then
            entity[name] = function(self, other, ...)
                if IsValid(other) and other:IsPlayer() and not allowed(other, self) then
                    return
                end
                return original(self, other, ...)
            end
        end
    end
end

local function create(ply, params, index)
    local entity = ents.Create(params.class)
    if not IsValid(entity) then
        return nil
    end
    sequence = sequence + 1
    rewards[entity] = {
        owner = ply:SteamID64(),
        shared = params.owner == "everyone",
        expires = params.lifetime > 0 and CurTime() + params.lifetime or nil,
        order = sequence,
    }
    local column, row = (index - 1) % 4, math.floor((index - 1) / 4)
    entity:SetPos(Vector(params.x + column * params.spacing, params.y + row * params.spacing, params.z))
    entity:SetAngles(Angle(params.pitch, params.yaw, params.roll))
    if params.model ~= "" then
        entity:SetModel(params.model)
    end
    local ok = pcall(function()
        entity:Spawn()
        entity:Activate()
    end)
    if not ok or not IsValid(entity) then
        rewards[entity] = nil
        if IsValid(entity) then
            entity:Remove()
        end
        return nil
    end
    R.ApplyLook(entity, params)
    if params.frozen then
        local phys = entity:GetPhysicsObject()
        if IsValid(phys) then
            phys:EnableMotion(false)
        end
    else
        R.LiftFromFloor(entity, math.max(column, row) * params.spacing)
        R.Separate(entity, {})
    end
    if not rewards[entity].shared then
        guardTouch(entity)
        if isfunction(entity.CPPISetOwner) then
            pcall(entity.CPPISetOwner, entity, ply)
        end
    end
    return entity
end

local function trim(owner)
    local mine = {}
    for entity, reward in pairs(rewards) do
        if not IsValid(entity) then
            rewards[entity] = nil
        elseif reward.owner == owner then
            mine[#mine + 1] = { entity = entity, order = reward.order }
        end
    end
    table.sort(mine, function(a, b)
        return a.order < b.order
    end)
    for index = 1, #mine - (Q.Config.max_reward_entities or 16) do
        rewards[mine[index].entity] = nil
        mine[index].entity:Remove()
    end
end

R.FeatureHandlers.reward_entity = function(ply, run, params)
    if run.definition.settings.map ~= game.GetMap() then
        return false
    end
    local created = {}
    for index = 1, params.count do
        local entity = create(ply, params, index)
        if not entity then
            for _, previous in ipairs(created) do
                rewards[previous] = nil
                if IsValid(previous) then
                    previous:Remove()
                end
            end
            return false
        end
        created[index] = entity
    end
    trim(ply:SteamID64())
    local place = Vector(params.x, params.y, params.z)
    timer.Simple(0.5, function()
        if IsValid(ply) then
            R.Sync(ply, Q.L("The reward is waiting for you: %s, %s m away", Q.RewardEntityName(params), math.floor(ply:GetPos():Distance(place) * 0.0254)))
        end
    end)
    return true
end

local function deny(ply, entity)
    if IsValid(ply) and not allowed(ply, entity) then
        return false
    end
end

for _, name in ipairs({
    "PlayerCanPickupWeapon",
    "PlayerCanPickupItem",
    "AllowPlayerPickup",
    "PlayerUse",
    "PhysgunPickup",
    "GravGunPickupAllowed",
    "GravGunPunt",
    "CanPlayerEnterVehicle",
    "CanPlayerUnfreeze",
    "CanDrive",
}) do
    hook.Add(name, "TalksmithQuests.RewardOwner", deny)
end

hook.Add("CanTool", "TalksmithQuests.RewardOwner", function(ply, trace)
    return deny(ply, trace.Entity)
end)

hook.Add("CanProperty", "TalksmithQuests.RewardOwner", function(ply, _, entity)
    return deny(ply, entity)
end)

hook.Add("EntityTakeDamage", "TalksmithQuests.RewardOwner", function(entity, damage)
    local attacker = rewards[entity] and damage:GetAttacker()
    if IsValid(attacker) and attacker:IsPlayer() and not allowed(attacker, entity) then
        return true
    end
end)

hook.Add("WeaponEquip", "TalksmithQuests.RewardTaken", function(weapon)
    rewards[weapon] = nil
end)

timer.Create("TalksmithQuests.Rewards", 1, 0, function()
    for entity, reward in pairs(rewards) do
        if not IsValid(entity) then
            rewards[entity] = nil
        elseif reward.expires and CurTime() >= reward.expires then
            rewards[entity] = nil
            entity:Remove()
        end
    end
end)
