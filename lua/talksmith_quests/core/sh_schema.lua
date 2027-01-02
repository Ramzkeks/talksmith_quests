local Q = TalksmithQuests
Q.NodeTypes = {Start=true, Stage=true, Condition=true, Choice=true, Wait=true, Dialogue=true, Action=true, Reward=true, Success=true, Fail=true, Comment=true, Group=true}
Q.NodeLabels = {Start="Start",Stage="Stage",Condition="Condition",Choice="Choice",Wait="Wait",Dialogue="Dialogue",Action="Action",Reward="Reward",Success="Completion",Fail="Fail",Comment="Comment",Group="Group"}
Q.Localize(Q.NodeLabels, true)
Q.ObjectiveTypes = {talk=true, dialogue=true, kill=true, collect=true, deliver=true, use=true, reach=true, enter=true, leave=true, stay=true, timer=true, event=true}
Q.Config.max_active = 5
Q.Config.max_doc_bytes = 49152
Q.Config.max_progress_bytes = 4194304
-- Language of a client that has not chosen one: "en", "ru" or an added one.
Q.Config.language = Q.Config.language or "en"
Q.Actions = Q.Actions or {}
Q.Conditions = Q.Conditions or {}
Q.Rewards = Q.Rewards or {}
function Q.RegisterProvider(kind, id, provider)
    local registry = ({action=Q.Actions, condition=Q.Conditions, reward=Q.Rewards})[kind]
    if not registry or not Q.SafeID(id) or not istable(provider) or not isfunction(provider.run) or not isfunction(provider.validate) then return false end
    registry[id] = provider
    return true
end
function Q.CanEdit(ply, right)
    if not IsValid(ply) then return false end
    local allowed = hook.Run("TalksmithQuests.Permission", ply, right or "edit")
    if allowed ~= nil then return allowed == true end
    if ply:IsSuperAdmin() then return true end
    if Q.Access then return Q.InList(ply:GetUserGroup(),Q.Access[right or "edit"] or {}) end
    return ply:IsSuperAdmin()
end
function Q.Position(p) return Vector(p.x or 0, p.y or 0, p.z or 0) end
function Q.Placement(pos)
    return {map=game.GetMap(), x=math.Round(pos.x), y=math.Round(pos.y), z=math.Round(pos.z), radius=96}
end
Q.MaxItemPoints = 31
function Q.ItemSpots(objective)
    local spots = { objective.placement }
    for _, point in ipairs(istable(objective.points) and objective.points or {}) do
        spots[#spots + 1] = point
    end
    return spots
end
function Q.Outputs(node)
    if node.type == "Success" or node.type == "Fail" or node.type == "Comment" or node.type == "Group" then return {} end
    if node.type == "Condition" then return {"yes", "no"} end
    if node.type == "Stage" then return {"done", "fail", "timeout", "cancel"} end
    if node.type == "Choice" then return Q.SortedKeys(istable(node.choices) and node.choices or {}) end
    if node.type == "Dialogue" then return {"done", "fail", "timeout"} end
    return {"done"}
end
function Q.NewNode(kind, x, y)
    local n = {type=kind, title=Q.NodeLabels[kind] or kind, x=x or 0, y=y or 0, edges={}, events={}}
    if kind == "Stage" then n.mode="all"; n.required=1; n.objectives={{id="objective_1", type="timer", title=Q.L("Wait 5 seconds"), target=5}} end
    if kind == "Wait" then n.seconds=5 end
    if kind == "Condition" then n.condition={id="completed", params={quest="previous_quest"}} end
    if kind == "Choice" then n.choices={accept=Q.L("Continue"), decline=Q.L("Abandon")} end
    if kind == "Dialogue" then n.dialogue=""; n.actor=""; n.node=""; n.choice=1; n.seconds=120 end
    if kind == "Action" or kind == "Reward" then n.effects={{id=kind=="Reward" and "armor" or "health", params={amount=10}}} end
    return n
end
function Q.Definitions.New(id, author)
    local start, stage, reward, success = Q.NewNode("Start",0,80), Q.NewNode("Stage",280,80), Q.NewNode("Reward",560,80), Q.NewNode("Success",840,80)
    start.edges.done="stage"; stage.edges.done="reward"; reward.edges.done="success"
    return {schema=Q.Schema,id=Q.SafeID(id) or "new_quest",meta={title=Q.L("New quest"),description=Q.L("Complete the goal and take the reward."),author=author or "",revision=0},settings={map=game.GetMap(),offer="",turnin="",auto_complete=true,allow_abandon=true,repeatable=false,cooldown=60,time_limit=0,death="keep",disconnect="pause",team_change="keep",prerequisites={}},start="start",nodes={start=start,stage=stage,reward=reward,success=success}}
end
function Q.Definitions.Get(id) return Q.Definitions.Registry[id] end
function Q.Definitions.Exists(id) return Q.Definitions.Get(id) ~= nil end
