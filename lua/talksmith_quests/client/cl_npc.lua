-- NPC preview and asset discovery adapted from TalkSmith Dialogue cl_settings.lua.
local Q=TalksmithQuests
local N={}
Q.NPCEditor=N
N.ModelSuggestions = {
        "models/Humans/Group01/male_02.mdl",
        "models/Humans/Group01/female_02.mdl",
        "models/Humans/Group03/male_07.mdl",
        "models/Humans/Group03/female_06.mdl",
        "models/breen.mdl",
        "models/alyx.mdl",
        "models/barney.mdl",
        "models/kleiner.mdl",
        "models/mossman.mdl",
        "models/eli.mdl",
        "models/gman_high.mdl",
        "models/police.mdl",
        "models/combine_soldier.mdl",
        "models/combine_super_soldier.mdl",
        "models/zombie/classic.mdl",
    }

-- IsValidModel alone can reject mounted, not-yet-precached models on the client.
function N.IsAvailableModel(model)
    return Q.IsItemModel(model) and (file.Exists(model, "GAME") or util.IsValidModel(model))
end

function N.BuildModelPreview(parent)
    local T = Q.Theme
    local mp = parent:Add("DModelPanel")
    mp:SetModel("models/error.mdl")
    mp:SetFOV(38)
    mp.rotYaw = 0
    mp.zoom = 1.1
    mp.scale = Q.NPCDefaults().scale
    mp.previewSkin = 0
    mp.previewBodygroups = {}
    mp:SetAnimated(true)

    mp.PaintOver = function(self, w, h)
        surface.SetDrawColor(T.line)
        surface.DrawOutlinedRect(0, 0, w, h, 1)
        draw.RoundedBox(0, 1, h - 48, w - 2, 47, T.side)
        draw.SimpleText(Q.L("Mouse: rotate · wheel: zoom"), "Talksmith_E_Tiny", w / 2, h - 30, T.muted, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
        draw.SimpleText(Q.L("Double-click: reset the view"), "Talksmith_E_Tiny", w / 2, h - 13, T.dim, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
        if self.previewError then
            draw.RoundedBox(3, 10, 10, w - 20, 28, Color(T.red.r, T.red.g, T.red.b, 35))
            draw.SimpleText(self.previewError, "Talksmith_E_Small", w / 2, 24, T.red, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
        end
    end

    function mp:Reframe()
        local ent = self.Entity
        if not IsValid(ent) then
            return
        end
        local mins, maxs = ent:GetRenderBounds()
        local scale = self.scale or 1
        local center = (mins + maxs) * 0.5 * scale
        local w, h = self:GetSize()
        w, h = math.max(w, 1), math.max(h, 1)
        -- The field of view is horizontal: a wide, low panel sees less in
        -- height. The caption at the bottom covers 48 px more.
        local tangent = math.tan(math.rad(self:GetFOV()) * 0.5)
        local free = math.max(h - 48, h * 0.4)
        local halfHeight = math.max((maxs.z - mins.z) * 0.5, 4) * scale
        local halfWidth = math.max(maxs.x - mins.x, maxs.y - mins.y, 8) * 0.5 * scale
        local fit = math.max(halfHeight * w / (tangent * free), halfWidth / tangent)
        local dist = fit * (self.zoom or 1.1) + halfWidth
        center.z = center.z - (h - free) * 0.5 * (2 * dist * tangent / w)
        self:SetCamPos(center + Vector(dist, 0, 0))
        self:SetLookAt(center)
    end

    function mp:OnSizeChanged()
        self:Reframe()
    end

    function mp:LayoutEntity(ent)
        if self.bAnimated then
            self:RunAnimation()
            if self.previewSeq and self.previewSeq ~= "" and ent:GetCycle() >= 0.99 then
                ent:SetCycle(0)
            end
        end
        ent:SetAngles(Angle(0, self.rotYaw or 0, 0))
    end

    function mp:SetPreviewSequence(name)
        self.previewSeq = name
        local ent = self.Entity
        if not IsValid(ent) then
            return
        end
        local seq = isstring(name) and name ~= "" and ent:LookupSequence(name) or -1
        if not seq or seq < 0 then
            seq = ent:LookupSequence("idle_all_01")
            if seq < 0 then
                seq = ent:SelectWeightedSequence(ACT_IDLE)
            end
        end
        if seq and seq >= 0 then
            ent:ResetSequence(seq)
            ent:SetCycle(0)
        end
    end

    function mp:SetPreviewModel(model)
        if not isstring(model) or model == "" then
            return
        end
        if not N.IsAvailableModel(model) then
            self.previewError = Q.L("Model not found")
            return false
        end
        self.previewError = nil
        self:SetModel(model)
        local ent = self.Entity
        if IsValid(ent) then
            ent:SetModelScale(self.scale or 1, 0)
            ent:SetSkin(math.Clamp(self.previewSkin or 0, 0, math.max(ent:SkinCount() - 1, 0)))
            for id, value in pairs(self.previewBodygroups or {}) do
                local count = ent:GetBodygroupCount(id)
                if count and count > 0 then
                    ent:SetBodygroup(id, math.Clamp(value, 0, count - 1))
                end
            end
            self:SetPreviewSequence(self.previewSeq or "")
        end
        self:Reframe()
        return true
    end
    function mp:SetPreviewScale(scale)
        self.scale = math.Clamp(tonumber(scale) or Q.NPCDefaults().scale, 0.25, 4)
        if IsValid(self.Entity) then
            self.Entity:SetModelScale(self.scale, 0)
        end
        self:Reframe()
    end
    function mp:SetPreviewSkin(skin)
        self.previewSkin = math.max(math.floor(tonumber(skin) or 0), 0)
        if IsValid(self.Entity) then
            self.Entity:SetSkin(math.Clamp(self.previewSkin, 0, math.max(self.Entity:SkinCount() - 1, 0)))
        end
    end
    function mp:SetPreviewBodygroup(id, value)
        id = math.max(math.floor(tonumber(id) or 0), 0)
        value = math.max(math.floor(tonumber(value) or 0), 0)
        self.previewBodygroups[id] = value
        if IsValid(self.Entity) then
            local count = self.Entity:GetBodygroupCount(id) or 0
            self.Entity:SetBodygroup(id, math.Clamp(value, 0, math.max(count - 1, 0)))
        end
    end
    function mp:GetEnt()
        return self.Entity
    end

    function mp:ResetView()
        self.rotYaw = 0
        self.zoom = 1.1
        self:Reframe()
    end

    mp.OnMousePressed = function(self2, code)
        if code ~= MOUSE_LEFT then
            return
        end
        local now = SysTime()
        if self2.lastClickTime and (now - self2.lastClickTime) < 0.25 then
            self2.lastClickTime = nil
            self2.drag = false
            self2:MouseCapture(false)
            self2:ResetView()
            return
        end
        self2.lastClickTime = now
        self2.drag = true
        self2.lastX = select(1, self2:CursorPos())
        self2:MouseCapture(true)
    end
    mp.OnMouseReleased = function(self2)
        self2.drag = false
        self2:MouseCapture(false)
    end
    mp.Think = function(self2)
        if self2.drag then
            if not input.IsMouseDown(MOUSE_LEFT) then
                self2.drag = false
                return
            end
            local mx = select(1, self2:CursorPos())
            self2.rotYaw = (self2.rotYaw or 0) + (mx - (self2.lastX or mx)) * 0.5
            self2.lastX = mx
        end
    end
    mp.OnMouseWheeled = function(self2, delta)
        self2.zoom = math.Clamp((self2.zoom or 1.1) * (delta > 0 and 0.9 or 1.1), 0.5, 3)
        self2:Reframe()
        return true
    end
    mp.DoDoubleClick = function(self2)
        self2:ResetView()
    end
    return mp
end


function N.ModelSequences(model)
    local names = {}
    if not isstring(model) or model == "" then
        return names
    end
    local ent = ClientsideModel(model, RENDERGROUP_OTHER)
    if IsValid(ent) then
        for i = 0, ent:GetSequenceCount() - 1 do
            local n = ent:GetSequenceName(i)
            if isstring(n) and n ~= "" and n ~= "unknown" then
                names[#names + 1] = n
            end
        end
        ent:Remove()
    end
    table.sort(names)
    return names
end

local modelListCache
function N.CollectModels()
    if modelListCache then
        return modelListCache
    end
    local seen, out = {}, {}
    local function add(list, path)
        if not isstring(path) or path == "" then
            return
        end
        if not string.EndsWith(string.lower(path), ".mdl") then
            return
        end
        local key = string.lower(path)
        if seen[key] then
            return
        end
        seen[key] = true
        list[#list + 1] = path
    end

    for _, path in ipairs(N.ModelSuggestions) do
        add(out, path)
    end

    local installed = {}
    if player_manager and player_manager.AllValidModels then
        for _, path in pairs(player_manager.AllValidModels() or {}) do
            add(installed, path)
        end
    end
    for _, name in ipairs(file.Find("models/player/*.mdl", "GAME") or {}) do
        add(installed, "models/player/" .. name)
    end
    table.sort(installed)
    for _, path in ipairs(installed) do
        out[#out + 1] = path
    end

    modelListCache = out
    return out
end


-- Use the quest modal manager so pickers keep their input above Studio.
function N.OpenPicker(kind,model,current,onSelect,appearance)
    local W=Q.W
    local animations=kind=="animation"
    local window=Q.Window(animations and Q.L("Model animations") or Q.L("NPC model"),W(900),W(650),"TALKSMITH / QUESTS")
    Q.UI.RegisterModalPanel(window,false)
    local footer=vgui.Create("DPanel",window); footer:Dock(BOTTOM); footer:SetTall(W(48)); footer:DockPadding(W(12),W(8),W(12),W(8))
    Q.PaintPanel(footer,Q.Theme.bar,true)
    local selected=current or ""
    local preview
    local function apply()
        if animations then
            local ent=preview:GetEnt()
            if selected~="" and (not IsValid(ent) or ent:LookupSequence(selected)<0) then
                notification.AddLegacy(Q.L("This model has no such animation"),NOTIFY_ERROR,4); return
            end
        elseif not N.IsAvailableModel(selected) then
            notification.AddLegacy(Q.L("Model not found"),NOTIFY_ERROR,4); return
        end
        window:Remove(); onSelect(selected)
    end
    local choose=Q.Button(footer,Q.L("Choose"),apply,W(130),{accent=true}); choose:Dock(RIGHT)
    local cancel=Q.Button(footer,Q.L("Cancel"),function() window:Remove() end,W(110)); cancel:Dock(RIGHT); cancel:DockMargin(0,0,W(8),0)
    if animations then
        local clear=Q.Button(footer,Q.L("Automatic"),function() selected=""; apply() end,W(160)); clear:Dock(LEFT)
    end
    local body=vgui.Create("DPanel",window); body:Dock(FILL); body:DockPadding(W(12),W(12),W(12),W(12)); body.Paint=function() end
    preview=N.BuildModelPreview(body); preview:Dock(LEFT); preview:SetWide(W(320)); preview:DockMargin(0,0,W(14),0)
    preview:SetPreviewScale(appearance and appearance.scale or Q.NPCDefaults().scale)
    preview:SetPreviewModel(model)
    if animations then
        preview:SetPreviewSkin(appearance and appearance.skin or 0)
        local id=0
        for value in ((appearance and appearance.bodygroups) or ""):gmatch("%d+") do
            preview:SetPreviewBodygroup(id,tonumber(value)); id=id+1
        end
        preview:SetPreviewSequence(selected)
    end
    local right=vgui.Create("DPanel",body); right:Dock(FILL); right.Paint=function() end
    local search=vgui.Create("DTextEntry",right); search:Dock(TOP); search:SetTall(W(32)); search:DockMargin(0,0,0,W(10))
    Q.UI.StyleEntry(search); search:SetPlaceholderText(animations and Q.L("Search animations") or Q.L("Search or models/…mdl")); search:SetUpdateOnType(true)
    local list=Q.Scroll(vgui.Create("DScrollPanel",right)); list:Dock(FILL)
    local items=animations and N.ModelSequences(model) or N.CollectModels()
    local function refresh(filter)
        for _,child in ipairs(list:GetCanvas():GetChildren()) do child:SetVisible(false) end
        list:Clear()
        local count=0
        for _,value in ipairs(items) do
            if string.find(string.lower(value),string.lower(filter or ""),1,true) then
                count=count+1
                if count<=300 then
                    local options={active=selected==value}
                    local row=Q.Button(list,value,function()
                        selected=value
                        if animations then preview:SetPreviewSequence(value) else preview:SetPreviewModel(value) end
                    end,nil,options)
                    row:Dock(TOP); row:SetTall(W(32)); row:DockMargin(0,0,0,W(5))
                    row.Think=function() options.active=selected==value end
                end
            end
        end
        if count==0 or count>300 then
            local note=vgui.Create("DLabel",list); note:Dock(TOP); note:SetTall(W(48)); note:SetWrap(true)
            note:SetText(count==0 and Q.L("Nothing found. You can type the exact name in the search box.") or Q.L("The first 300 results are shown. Narrow your search."))
        end
        list:InvalidateLayout(true)
    end
    search.OnValueChange=function(_,value) selected=value; refresh(value) end
    search.OnEnter=function() if animations then preview:SetPreviewSequence(selected) else preview:SetPreviewModel(selected) end end
    refresh("")
    return window
end
