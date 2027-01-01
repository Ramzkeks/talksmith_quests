local Q = TalksmithQuests
local known = {}

function Q.CheckHours()
    local changed = false
    local current = {}
    for id, definition in pairs(Q.Store.Published) do
        local settings = definition.settings
        if settings.hours_from and settings.hours_to then
            current[id] = Q.HoursOpen(settings)
            if known[id] ~= nil and known[id] ~= current[id] then
                changed = true
            end
        end
    end
    known = current
    if changed then
        for _, ply in ipairs(player.GetHumans()) do
            Q.Runtime.Sync(ply)
        end
    end
    return changed
end

timer.Create("TalksmithQuests.Hours", 1, 0, Q.CheckHours)
