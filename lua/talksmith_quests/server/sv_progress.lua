local Q = TalksmithQuests
local P=Q.Progress
P.Cache={}; P.Errors={}
-- Written: the text of the last save. Dirty: progress waiting for the next tick.
P.Written={}; P.Dirty={}
-- Helix: progress belongs to the character, not to the player (sv_helix.lua).
function P.PerCharacter()
    return istable(ix) and istable(ix.char) and istable(ix.char.loaded) and isfunction(FindMetaTable("Player").GetCharacter)
end
function P.Identity(ply)
    if not IsValid(ply) or not ply:IsPlayer() then return nil end
    local id=ply:SteamID64()
    if not id or not id:match("^%d+$") or id=="0" then return nil end
    if P.PerCharacter() then
        local character=ply.TSQCharacter
        return character and id.."_helix"..character.id or nil
    end
    return id
end
function P.Load(ply)
    local id=P.Identity(ply)
    if not id then return nil,P.PerCharacter() and "character_required" or "identity_unavailable" end
    if P.Errors[id] then return nil,P.Errors[id] end
    if P.Cache[id] then return P.Cache[id] end
    local path=Q.Store.Root.."/players/"..id..".json"
    local d,reason,raw=Q.Store.Read(path)
    local created=P.PerCharacter() and ply.TSQCharacter.created
    if d and created and created~="0" and d.character~=nil and tostring(d.character)~=created then d,reason=nil,"missing" end
    if not d and reason=="missing" then
        if not created and file.Exists("talksmith/quests/progress/"..id..".json","DATA") then P.Errors[id]="legacy_progress_requires_migration"; return nil,P.Errors[id] end
        d={schema=Q.Schema,tracked="",runs={},history={},sequence=0}
    end
    if d and created then d.character=created end
    if not d or not istable(d.runs) or not istable(d.history) or not isnumber(d.sequence) then P.Errors[id]=reason or "invalid_progress"; return nil,P.Errors[id] end
    for runID,r in pairs(d.runs) do
        if not istable(r) or r.id~=runID or not istable(r.definition) or r.definition.schema~=Q.Schema
            or r.definition.id~=r.quest or not istable(r.definition.nodes) or not istable(r.definition.nodes[r.node])
            or not istable(r.definition.settings) or not istable(r.progress) or not istable(r.effects) or not istable(r.visits)
            or not istable(r.inventory) or not istable(r.rewards) or not istable(r.log)
            or not Q.IsFinite(r.entered) or not Q.IsFinite(r.started) or not Q.IsFinite(r.event_sequence)
            or not Q.InList(r.status,{"active","ready"}) then
            P.Errors[id]="invalid_run"; return nil,P.Errors[id]
        end
    end
    P.Cache[id]=d
    P.Written[id]=raw
    return d
end
local function write(id,d)
    P.Dirty[id]=nil
    if P.Errors[id] then return false,"progress_locked" end
    local raw=util.TableToJSON(d)
    if not raw or #raw>Q.Config.max_progress_bytes then return false,"progress_too_large" end
    P.Cache[id]=d
    if P.Written[id]==raw then return true end
    local path=Q.Store.Root.."/players/"..id..".json"
    local ok,reason=Q.Store.WriteLive(path,raw,P.Written[id])
    -- The quick way failed (a missing folder, for example): the careful one.
    if not ok then ok,reason=Q.Store.Write(path,d) end
    if not ok then P.Errors[id]=reason; return false,reason end
    P.Written[id]=raw
    timer.Create("TalksmithQuests.CheckProgress."..id,2,1,function()
        local good,why=Q.Store.CheckLive(path,P.Written[id])
        if not good then
            P.Errors[id]=why
            ErrorNoHalt("[Talksmith Quests] Could not save the progress of "..id..": "..tostring(why).."\n")
        end
    end)
    return true
end
-- Writes at once. Needed before a quest changes the game world, so a crash can
-- never give a reward twice.
function P.Commit(ply,d)
    local id=P.Identity(ply)
    if not id then return false,"progress_locked" end
    return write(id,d)
end
-- Writes on the next tick: one quest event changes progress many times, and
-- all of that goes to the disk once.
function P.Save(ply,d)
    local id=P.Identity(ply)
    if not id or P.Errors[id] then return false,"progress_locked" end
    if P.Closing then return write(id,d) end
    P.Cache[id]=d
    if not P.Dirty[id] then
        timer.Simple(0,function() if P.Dirty[id] then write(id,P.Dirty[id]) end end)
    end
    P.Dirty[id]=d
    return true
end
function P.Flush()
    for _,id in ipairs(table.GetKeys(P.Dirty)) do write(id,P.Dirty[id]) end
end
hook.Add("ShutDown","TalksmithQuests.FlushProgress",function()
    P.Closing=true
    P.Flush()
end)
function P.GetRecord(ply,quest)
    local d=P.Load(ply)
    if d then for _,r in pairs(d.runs) do if r.quest==quest then return r end end end
end
