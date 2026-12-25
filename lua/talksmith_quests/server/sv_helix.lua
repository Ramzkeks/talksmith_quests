-- Helix: every character has quests, progress and history of its own. Works
-- with or without Talksmith Dialogue and does nothing under other gamemodes.
-- Leaving a character is treated like leaving the server (the quest setting
-- "When the player disconnects"), choosing one like joining it.
local Q = TalksmithQuests
local P, R = Q.Progress, Q.Runtime
local H = {}
Q.Helix = H

-- Helix puts the player at the character's saved place right after loading it.
local ENTER_DELAY = 0.5
local entering = setmetatable({}, { __mode = "k" })

local function sameCharacter(ply, character)
    local used = ply.TSQCharacter
    if not used or not character then
        return used == nil and character == nil
    end
    return used.id == tostring(character:GetID())
end

function H.Leave(ply)
    entering[ply] = nil
    if not ply.TSQCharacter then
        return
    end
    R.Pause(ply)
    ply.TSQCharacter = nil
    R.Sync(ply)
end

function H.Enter(ply)
    entering[ply] = nil
    local character = ply:GetCharacter()
    if sameCharacter(ply, character) then
        return
    end
    H.Leave(ply)
    if not character then
        return
    end
    -- Helix may number characters from 1 again after a database reset. The
    -- creation time tells a new character from an old one with the same ID.
    local created = isfunction(character.GetCreateTime) and tonumber(character:GetCreateTime()) or 0
    ply.TSQCharacter = { id = tostring(character:GetID()), created = tostring(math.floor(created)) }
    R.Restore(ply)
    local progress = P.Load(ply)
    if progress then
        R.RestoreRecovery(ply, progress)
    end
    R.Sync(ply)
end

-- The previous character is still the current one here.
hook.Add("PrePlayerLoadedCharacter", "TalksmithQuests.Helix", function(ply)
    if P.PerCharacter() and IsValid(ply) then
        H.Leave(ply)
        entering[ply] = true
    end
end)

hook.Add("PlayerLoadedCharacter", "TalksmithQuests.Helix", function(ply)
    if not P.PerCharacter() or not IsValid(ply) then
        return
    end
    entering[ply] = true
    timer.Simple(ENTER_DELAY, function()
        if IsValid(ply) and entering[ply] then
            H.Enter(ply)
        end
    end)
end)

-- A character can also be lost without these hooks: kicked, banned, deleted,
-- or already in use when the addon is loaded on a running server.
function H.Check(ply)
    if P.PerCharacter() and not entering[ply] and not sameCharacter(ply, ply:GetCharacter()) then
        H.Enter(ply)
    end
end
