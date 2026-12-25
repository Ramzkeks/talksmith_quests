-- Actions that use the money and items of the gamemode (core/sh_integrations.lua).
local Q = TalksmithQuests
local R = Q.Runtime
local handlers = R.FeatureHandlers

handlers.give_item = function(player, run, params)
    local given, dropped = Q.GiveItems(player, params.item, params.amount)
    if given and dropped > 0 then
        -- After the quest's own banner: a message sent together with it is not shown.
        timer.Simple(0.5, function()
            if IsValid(player) then
                R.Sync(player, Q.L("The inventory is full: %s is next to you", Q.GameItemName(params.item)))
            end
        end)
    end
    return given
end

-- Taking never breaks the quest: a player who has less loses what there is.
-- To require the full amount, use the "Hand over" goal or a condition.
handlers.take_item = function(player, run, params)
    local amount = math.min(params.amount, Q.CountItems(player, params.item))
    return Q.TakeItems(player, params.item, amount)
end

handlers.take_money = function(player, run, params)
    return Q.TakeMoney(player, math.min(params.amount, math.max(0, math.floor(Q.GetMoney(player)))), run)
end

-- Why the hand-over button did nothing, in words.
function R.DeliveryReason(player, runID, actor)
    local progress = Q.Progress.Load(player)
    local run = progress and progress.runs[runID]
    local node = run and run.definition.nodes[run.node]
    for _, objective in ipairs(node and node.objectives or {}) do
        if objective.type == "deliver" and objective.actor == actor and (run.progress[objective.id] or 0) < objective.target and not Q.CanDeliver(player, run, objective) then
            local needed = Q.DeliveryText(objective)
            return needed and Q.L("You do not have enough. Needed: %s", needed) or Q.L("You have not collected everything yet")
        end
    end
end
