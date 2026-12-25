-- Studio contract 1. Each standalone package ships the same implementation.
local compatible=not TalksmithStudio or TalksmithStudio.Contract==1
local H=compatible and (TalksmithStudio or {}) or (TalksmithStudioV1 or {})
if compatible then TalksmithStudio=H else TalksmithStudioV1=H end
H.Contract=1; H.Workspaces=H.Workspaces or {}; H.Panels=H.Panels or {}
function H.Register(id,spec)
    if spec.contract~=H.Contract then return false,"incompatible_studio_contract" end
    H.Workspaces[id]=spec
    if IsValid(H.Tabs) then H.BuildTabs() end
    return true
end
function H.BuildTabs()
    H.Tabs:Clear()
    local count=table.Count(H.Workspaces); H.Tabs:SetTall(count>1 and 32 or 0); H.Tabs:SetVisible(count>1)
    local ids=table.GetKeys(H.Workspaces); table.sort(ids)
    for _,id in ipairs(ids) do
        local spec=H.Workspaces[id]
        local b=vgui.Create("DButton",H.Tabs); b:Dock(LEFT); b:SetWide(145); b:SetText(spec.title); b:SetFont("Talksmith_E_Body")
        b:SetTextColor(Color(235,239,237))
        b.Paint=function(s,w,h)
            surface.SetDrawColor(H.Active==id and Color(39,47,50) or Color(22,26,29)); surface.DrawRect(0,0,w,h)
            if H.Active==id then surface.SetDrawColor(78,164,176); surface.DrawRect(0,h-2,w,2) end
        end
        b.DoClick=function() H.Open(id) end
    end
end
function H.Close()
    for _,panel in pairs(H.Panels) do if IsValid(panel) then panel:SetVisible(false) end end
    if IsValid(H.Frame) then H.Frame:SetVisible(false) end
end
function H.Command(name,...)
    local spec=H.Workspaces[H.Active]
    if spec and spec.commands and spec.commands[name] then return spec.commands[name](...) end
end
function H.Open(id,reference)
    local spec=H.Workspaces[id]
    if not spec then return false,"workspace_unavailable" end
    if spec.allowed and not spec.allowed() then return false,"authorization_requested" end
    if not IsValid(H.Frame) then
        local f=vgui.Create("DFrame"); H.Frame=f; H.Panels={}
        f:SetSize(math.min(ScrW(),math.max(760,ScrW()*0.94)),math.min(ScrH(),math.max(520,ScrH()*0.92))); f:Center(); f:SetTitle(""); f:ShowCloseButton(false); f:SetDraggable(false); f:SetSizable(false); f:DockPadding(1,1,1,1); f:SetDeleteOnClose(false)
        if not compatible then notification.AddLegacy("Studio: incompatible host version, standalone mode is used",NOTIFY_ERROR,8) end
        -- Quests' server style (cl_style.lua) recolors the frame when present.
        local function themed(key,r,g,b) local T=TalksmithQuests and TalksmithQuests.Theme; local c=T and T[key]; if c then surface.SetDrawColor(c.r,c.g,c.b) else surface.SetDrawColor(r,g,b) end end
        f.Paint=function(_,w,h) themed("bar",18,21,24); surface.DrawRect(0,0,w,h) end
        f.OnClose=H.Close
        H.Tabs=vgui.Create("DPanel",f); H.Tabs:Dock(TOP); H.Tabs:SetTall(32); H.Tabs.Paint=function(_,w,h) themed("bar",18,21,24); surface.DrawRect(0,0,w,h) end; H.BuildTabs()
        H.Content=vgui.Create("DPanel",f); H.Content:Dock(FILL); H.Content.Paint=function(_,w,h) themed("canvas",13,17,19); surface.DrawRect(0,0,w,h) end
        f:InvalidateLayout(true)
        H.Content:InvalidateLayout(true)
    end
    for _,p in pairs(H.Panels) do if IsValid(p) then p:SetVisible(false) end end
    local panel=H.Panels[id]
    if not IsValid(panel) then panel=spec.mount(H.Content); H.Panels[id]=panel end
    if not IsValid(panel) then return false,"workspace_mount_failed" end
    panel:Dock(FILL); panel:SetVisible(true); H.Active=id
    -- A window the user moved by its top bar stays where they put it.
    H.Frame:SetSize(math.min(ScrW(),math.max(760,ScrW()*0.94)),math.min(ScrH(),math.max(520,ScrH()*0.92)))
    if not H.Frame.TSQMoved then H.Frame:Center() end
    H.Frame:SetVisible(true); H.Frame:MakePopup()
    if reference and spec.open then spec.open(reference) end
    return true
end
return H
