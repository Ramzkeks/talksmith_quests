local Q = TalksmithQuests
-- Server-wide look of the quest UI: colors, HUD and sounds. Every player gets
-- it on join and after each change; superadmin edits it in Studio settings.
local PATH = "talksmith/quests/v2/style.json"
Q.Style = Q.NormalizeStyle(nil)

function Q.LoadStyle()
    local raw = file.Read(PATH, "DATA")
    Q.Style = Q.NormalizeStyle(raw and Q.Decode(raw) or nil)
end

function Q.SendStyle(target)
    for _, ply in ipairs(target and { target } or player.GetHumans()) do
        Q.Network.Send("tsq_style", ply, Q.Style)
    end
end

function Q.SaveStyle(input)
    local style = Q.NormalizeStyle(input)
    file.CreateDir("talksmith/quests/v2")
    local ok, reason = Q.Store.Write(PATH, style)
    if not ok then
        return false, reason
    end
    Q.Style = style
    Q.SendStyle()
    return true
end

hook.Add("PlayerInitialSpawn", "TalksmithQuests.Style", function(ply)
    timer.Simple(1, function()
        if IsValid(ply) then
            Q.SendStyle(ply)
        end
    end)
end)

Q.LoadStyle()
