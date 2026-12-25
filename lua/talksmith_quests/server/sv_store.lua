local Q = TalksmithQuests
Q.Store={Drafts={},Published={},LoadIssues={}}
local S=Q.Store
S.Root="talksmith/quests/v2"
function S.Write(path,value)
    local raw=util.TableToJSON(value,false)
    if not raw then return false,"encode_failed" end
    file.CreateDir(string.GetPathFromFilename(path))
    file.Write(path..".tmp.txt",raw)
    if file.Read(path..".tmp.txt","DATA")~=raw then return false,"write_failed" end
    local old=file.Read(path,"DATA")
    if old then
        file.Write(path..".bak.txt",old)
        if file.Read(path..".bak.txt","DATA")~=old then return false,"backup_failed" end
    end
    file.Write(path,raw)
    if file.Read(path,"DATA")~=raw then return false,"write_failed" end
    file.Delete(path..".tmp.txt")
    return true
end
-- Player progress is written in the middle of the action. Reading a file right
-- after writing it costs several milliseconds (antivirus checks), so this path
-- only writes: spare copy, backup, file. S.CheckLive reads it back a bit later.
function S.WriteLive(path,raw,old)
    if file.Write(path..".tmp.txt",raw)==false then return false,"write_failed" end
    if old and file.Write(path..".bak.txt",old)==false then return false,"backup_failed" end
    if file.Write(path,raw)==false then return false,"write_failed" end
    return true
end
function S.CheckLive(path,raw)
    if file.Read(path,"DATA")~=raw then
        file.Write(path,raw)
        if file.Read(path,"DATA")~=raw then return false,"write_failed" end
    end
    file.Delete(path..".tmp.txt")
    return true
end
function S.Read(path)
    local raw=file.Read(path,"DATA")
    if not raw then return nil,"missing" end
    if #raw>Q.Config.max_progress_bytes then return nil,"too_large" end
    local d=Q.Decode(raw)
    if not istable(d) or d.schema~=Q.Schema then return nil,"incompatible_or_corrupt" end
    return d,nil,raw
end
function S.Reload()
    for _,dir in ipairs({"talksmith","talksmith/quests",S.Root,S.Root.."/drafts",S.Root.."/published",S.Root.."/players"}) do file.CreateDir(dir) end
    S.Drafts={}; S.Published={}; S.LoadIssues={}
    for _,kind in ipairs({"drafts","published"}) do
        for _,name in ipairs(file.Find(S.Root.."/"..kind.."/*.json","DATA")) do
            local d,reason=S.Read(S.Root.."/"..kind.."/"..name)
            local valid=d and Q.Definitions.Validate(d,kind=="drafts",false,true)
            if valid and name==d.id..".json" then
                (kind=="drafts" and S.Drafts or S.Published)[d.id]=d
            else S.LoadIssues[kind.."/"..name]=reason or "validation_failed" end
        end
    end
    Q.Definitions.Registry=S.Published
    if Q.Bridge and Q.Bridge.RefreshQuestOptions then Q.Bridge.RefreshQuestOptions() end
    -- Empty folders of an early version are not data: warn only about real files.
    local function hasFiles(dir) return #(file.Find(dir.."/*.json","DATA") or {})>0 end
    if hasFiles("talksmith/quests/definitions") or hasFiles("talksmith/quests/progress") then
        S.LoadIssues.legacy=Q.L("Quests of an early version were found. The files are kept unchanged, but they are not loaded.")
    end
end
-- Highest revision ever published under this ID. New revisions continue after
-- it, so a lost or deleted draft cannot reuse an old published snapshot.
function S.LastRevision(id)
    local last=S.Published[id] and S.Published[id].meta.revision or 0
    for _,name in ipairs(file.Find(S.Root.."/published/"..id.."/*.json","DATA") or {}) do
        last=math.max(last,tonumber(string.match(name,"^(%d+)%.json$")) or 0)
    end
    return last
end
-- Same quest content, whatever the time and author of the save. Numbers are
-- compared loosely: JSON keeps fewer digits than memory.
local function same(a,b,top)
    if isnumber(a) and isnumber(b) then return math.abs(a-b)<=0.001*math.max(1,math.abs(a)) end
    if not istable(a) or not istable(b) then return a==b end
    local keys={}
    for key in pairs(a) do keys[key]=true end
    for key in pairs(b) do keys[key]=true end
    for key in pairs(keys) do
        if not (top and key=="published_at" or key=="modified" or key=="author" or key=="revision") and not same(a[key],b[key]) then return false end
    end
    return true
end
S.Same=same
-- The document the editor opens: the draft, or the published copy when its
-- draft is gone (saved again as a new draft).
function S.Document(id)
    if S.Drafts[id] then return S.Drafts[id] end
    local published=S.Published[id]
    if not published then return nil end
    local copy=Q.Copy(published)
    copy.published_at=nil
    copy.meta.revision=0
    return copy
end
-- Quests that cannot be started without this one.
function S.RequiredBy(id)
    local titles={}
    for _,entry in ipairs(S.List()) do
        local other=entry.id
        local d=S.Drafts[other] or S.Published[other]
        if other~=id and Q.InList(id,d.settings.prerequisites or {}) then titles[#titles+1]=d.meta.title end
    end
    return titles
end
-- Removes a quest from the editor and from players' lists. A copy goes to
-- "deleted"; published snapshots stay. Players who already took it finish it:
-- a run keeps its own definition.
function S.Delete(id)
    local draft,published=S.Drafts[id],S.Published[id]
    if not id or not draft and not published then return false,Q.L("Quest not found") end
    local required=S.RequiredBy(id)
    if #required>0 then return false,Q.L("Cannot delete: this quest is required by \"%s\"", table.concat(required,"\", \"")) end
    file.CreateDir(S.Root.."/deleted")
    local ok,reason=S.Write(S.Root.."/deleted/"..id.."_"..os.time()..".json",draft or published)
    if not ok then return false,reason end
    for _,kind in ipairs({"published","drafts"}) do
        local path=S.Root.."/"..kind.."/"..id..".json"
        file.Delete(path)
        if file.Exists(path,"DATA") then return false,"write_failed" end
        file.Delete(path..".bak.txt")
    end
    S.Drafts[id]=nil; S.Published[id]=nil
    if Q.Bridge and Q.Bridge.RefreshQuestOptions then Q.Bridge.RefreshQuestOptions() end
    return true
end
function S.Save(d,expected,author)
    local valid,issues=Q.Definitions.Validate(d,true)
    if not valid then return false,"validation_failed",issues end
    if S.LoadIssues["drafts/"..d.id..".json"] then return false,"stored_document_requires_recovery" end
    local old=S.Drafts[d.id]
    if expected~=(old and old.meta.revision or 0) then return false,"revision_conflict",old end
    if not old and Q.Count(S.Drafts)>=Q.Config.max_definitions then return false,"definition_limit" end
    local copy=Q.Copy(d)
    copy.meta.revision=math.max(expected,S.LastRevision(d.id))+1; copy.meta.author=author; copy.meta.modified=os.time()
    local raw=util.TableToJSON(copy)
    if not raw or #raw>Q.Config.max_doc_bytes then return false,"document_too_large" end
    local ok,reason=S.Write(S.Root.."/drafts/"..copy.id..".json",copy)
    if not ok then return false,reason end
    S.Drafts[copy.id]=copy
    if Q.Bridge and Q.Bridge.RefreshQuestOptions then Q.Bridge.RefreshQuestOptions() end
    return true,copy
end
function S.Publish(id,revision)
    local d=S.Drafts[id]
    if not d or d.meta.revision~=revision then return false,"revision_conflict" end
    local valid,issues=Q.Definitions.Validate(d,false,true)
    if not valid then return false,"validation_failed",issues end
    if S.LoadIssues["published/"..id..".json"] then return false,"stored_document_requires_recovery" end
    local existing=file.Exists(S.Root.."/published/"..id.."/"..revision..".json","DATA") and S.Read(S.Root.."/published/"..id.."/"..revision..".json")
    if existing and not same(existing,d,true) then
        -- An older quest was published under this number: take the next one.
        d=Q.Copy(d)
        revision=S.LastRevision(id)+1
        d.meta.revision=revision
        local ok,reason=S.Write(S.Root.."/drafts/"..id..".json",d)
        if not ok then return false,reason end
        S.Drafts[id]=d
    end
    local snapshot=Q.Copy(d)
    snapshot.published_at=os.time()
    file.CreateDir(S.Root.."/published/"..id)
    local path=S.Root.."/published/"..id.."/"..revision..".json"
    if file.Exists(path,"DATA") then
        if not existing then return false,"snapshot_requires_recovery" end
        snapshot=existing
    else
        local ok,reason=S.Write(path,snapshot)
        if not ok then return false,reason end
    end
    local ok,reason=S.Write(S.Root.."/published/"..id..".json",snapshot)
    if not ok then return false,reason end
    S.Published[id]=snapshot
    if Q.Bridge and Q.Bridge.RefreshQuestOptions then Q.Bridge.RefreshQuestOptions() end
    return true,snapshot
end
function S.List()
    local list={}
    local ids={}
    for id in pairs(S.Drafts) do ids[id]=true end
    for id in pairs(S.Published) do ids[id]=true end
    for _,id in ipairs(Q.SortedKeys(ids)) do local d=S.Drafts[id] or S.Published[id]; list[#list+1]={id=id,title=d.meta.title,revision=d.meta.revision,published=S.Published[id] and S.Published[id].meta.revision or 0,closed=d.settings.closed==true,category=d.settings.category or ""} end
    return list
end
timer.Simple(0,S.Reload)
