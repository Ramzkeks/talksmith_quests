local Q=TalksmithQuests
Q.Access={edit={"superadmin"},publish={"superadmin"},test={"superadmin"},placements={"superadmin"}}
Q.DisabledActions={}
local path="talksmith/quests/v2/access.json"
function Q.LoadAccess()
    if not file.Exists(path,"DATA") then return end
    local value,reason=Q.Store.Read(path)
    if not value or not istable(value.roles) or not istable(value.disabled) then
        Q.AccessReadOnly=true
        ErrorNoHalt("[TalkSmith Quests] Access settings preserved: "..tostring(reason or "invalid").."\n")
        return
    end
    Q.Access=value.roles; Q.DisabledActions=value.disabled
    Q.Config.max_active=math.Clamp(tonumber(value.max_active) or 5,1,20)
end
function Q.SaveAccess(ply,value)
    if not ply:IsSuperAdmin() or Q.AccessReadOnly or not istable(value.roles) or not istable(value.disabled) then return false end
    for _,right in ipairs({"edit","publish","test","placements"}) do
        if not istable(value.roles[right]) or #value.roles[right]>32 then return false end
        for _,group in ipairs(value.roles[right]) do if not isstring(group) or #group>64 then return false end end
    end
    local clean={schema=Q.Schema,roles=value.roles,disabled={},max_active=math.Clamp(tonumber(value.max_active) or 5,1,20)}
    for id,disabled in pairs(value.disabled) do if (Q.Actions[id] or Q.Rewards[id]) and disabled==true then clean.disabled[id]=true end end
    if not Q.Store.Write(path,clean) then return false end
    Q.LoadAccess()
    return true
end
timer.Simple(0,Q.LoadAccess)
