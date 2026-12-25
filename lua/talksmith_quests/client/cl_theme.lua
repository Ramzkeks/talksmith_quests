local Q = TalksmithQuests
Q.Studio = include("talksmith_quests/studio/cl_host.lua")
local UI = Q.UI
Q.Theme = UI.Theme
Q.Theme.accent = Q.Theme.blue
Q.Theme.head = Q.Theme.cardHead
Q.Theme.grid = Q.Theme.gridMinor

function Q.Button(parent, text, callback, width, options)
    local b = vgui.Create("DButton", parent)
    b:SetTall(30)
    if width then b:SetWide(width) end
    options = options or {}
    options.label = text
    UI.StyleButton(b, options)
    local paint=b.Paint
    b.Paint=function(panel,w,h)
        local label=options.label
        local extra=(options.icon and 25 or 0)+(options.iconRight and 25 or 0)
        options.label=Q.Fit(label,options.font or "Talksmith_E_Body",w-20-extra)
        paint(panel,w,h); options.label=label
    end
    if text~="" then UI.SetTooltip(b,text) end
    b.DoClick = callback
    return b
end
function Q.Menu() return UI.CreateMenu(230) end
function Q.StringRequest(title, message, value, accept)
    return UI.StringRequest(title, message, value, accept, nil, Q.L("Save"), Q.L("Cancel"))
end
function Q.PaintPanel(panel, color, border)
    panel.Paint = function(_, w, h)
        surface.SetDrawColor(color); surface.DrawRect(0, 0, w, h)
        if border then surface.SetDrawColor(Q.Theme.line); surface.DrawOutlinedRect(0, 0, w, h, 1) end
    end
end
function Q.Scroll(panel)
    local bar = panel:GetVBar()
    bar:SetWide(4); bar:SetHideButtons(true); bar.Paint = function() end
    bar.btnGrip.Paint = function(_, w, h) draw.RoundedBox(2, 0, 0, w, h, Q.Theme.line) end
    -- DScrollPanel sizes its canvas with SizeToChildren, which also counts
    -- retired (hidden, not yet removed) controls after a rebuild. Measure
    -- visible children only, so scrolling stops at the real end of content.
    panel.Rebuild = function(self)
        local canvas = self:GetCanvas()
        local bottom = 0
        for _, child in ipairs(canvas:GetChildren()) do
            if child:IsVisible() then
                local _, y = child:GetPos()
                local _, _, _, marginBottom = child:GetDockMargin()
                bottom = math.max(bottom, y + child:GetTall() + marginBottom)
            end
        end
        local _, _, _, paddingBottom = canvas:GetDockPadding()
        canvas:SetTall(bottom + paddingBottom)
    end
    return panel
end
function Q.Fit(text, font, width)
    text = tostring(text or "")
    surface.SetFont(font)
    if surface.GetTextSize(text) <= width then return text end
    local length = utf8.len(text) or #text
    while length > 0 do
        local shortened = utf8.sub(text, 1, length) .. "…"
        if surface.GetTextSize(shortened) <= width then return shortened end
        length = length - 1
    end
    return ""
end
-- Drag a window by a handle (its header or top bar). frame may be a function
-- that returns the window, for frames created by someone else (Studio host).
function Q.MakeDraggable(handle, frame)
    local function target()
        local f = isfunction(frame) and frame() or frame
        return IsValid(f) and f or nil
    end
    handle:SetCursor("sizeall")
    local pressed = handle.OnMousePressed
    handle.OnMousePressed = function(self, code)
        local f = target()
        if code == MOUSE_LEFT and f then
            local mx, my = gui.MousePos()
            local fx, fy = f:GetPos()
            self.TSQDrag = { mx - fx, my - fy }
            self:MouseCapture(true)
            return
        end
        if pressed then pressed(self, code) end
    end
    local released = handle.OnMouseReleased
    handle.OnMouseReleased = function(self, code)
        if self.TSQDrag then
            self.TSQDrag = nil
            self:MouseCapture(false)
            return
        end
        if released then released(self, code) end
    end
    local think = handle.Think
    handle.Think = function(self)
        if think then think(self) end
        local drag, f = self.TSQDrag, target()
        if not drag or not f then
            return
        end
        if not input.IsMouseDown(MOUSE_LEFT) then
            self.TSQDrag = nil
            self:MouseCapture(false)
            return
        end
        local mx, my = gui.MousePos()
        -- Keep a part of the window reachable on screen.
        local x = math.Clamp(mx - drag[1], 80 - f:GetWide(), ScrW() - 80)
        local y = math.Clamp(my - drag[2], 0, ScrH() - 40)
        f:SetPos(x, y)
        f.TSQMoved = true
    end
end
-- Sizes of windows drawn in fixed pixels: they grow with the fonts on screens
-- above 1080p and stay as they are on smaller ones.
function Q.W(value)
    return math.Round(value * math.Clamp(ScrH() / 1080, 1, 1.7))
end
function Q.Header(parent, title, eyebrow, close, document)
    local W = Q.W
    local header = vgui.Create("DPanel", parent)
    header:Dock(TOP); header:SetTall(W(54))
    header.Paint = function(_, w, h)
        local T = Q.Theme
        surface.SetDrawColor(T.bar); surface.DrawRect(0, 0, w, h)
        surface.SetDrawColor(T.line); surface.DrawLine(0, h-1, w, h-1)
        draw.SimpleText(eyebrow or "WORKFLOW", "Talksmith_E_Tiny", W(16), W(15), T.blue, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
        draw.SimpleText(title, "Talksmith_E_Title", W(16), W(36), T.text, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
        if document then
            local name, status = document()
            draw.SimpleText(Q.Fit(name or "", "Talksmith_E_Head", w * 0.4), "Talksmith_E_Head", w/2, W(20), T.text, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
            draw.SimpleText(Q.Fit(status or "", "Talksmith_E_Tiny", w * 0.4), "Talksmith_E_Tiny", w/2, W(39), T.dim, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
        end
    end
    local b = Q.Button(header, "", close, W(38), {quiet=true, icon="x"})
    b:Dock(RIGHT); b:DockMargin(0, W(10), W(6), W(10))
    Q.MakeDraggable(header, parent)
    return header
end
function Q.Window(title, width, height, eyebrow)
    local f = vgui.Create("DFrame")
    f:SetTitle(""); f:ShowCloseButton(false); f:SetDraggable(false); f:SetSizable(false)
    f:DockPadding(1, 1, 1, 1)
    f:SetSize(math.min(width, ScrW()-24), math.min(height, ScrH()-24)); f:Center()
    Q.PaintPanel(f, Q.Theme.bar, true)
    Q.Header(f, title, eyebrow, function() f:Remove() end)
    f:MakePopup()
    return f
end
-- Card list uses the same 66 px rows, typography and selection rail as Dialogue;
-- a card with a third line is taller.
function Q.CardList(parent)
    local W = Q.W
    local list = Q.Scroll(vgui.Create("DScrollPanel", parent))
    list.Items = {}
    Q.PaintPanel(list, Q.Theme.side)
    function list:Reset()
        self:Clear(); self.Items = {}
    end
    -- DScrollPanel:AddItem is an engine method called while creating children.
    -- Do not override it: doing so recursively creates panels until stack overflow.
    function list:AddCard(id, title, subtitle, metadata, callback)
        local row = vgui.Create("DButton", self)
        row:Dock(TOP); row:SetTall(W((metadata or "") ~= "" and 74 or 66)); row:DockMargin(W(7), 0, W(7), W(5)); row:SetText("")
        row.Paint = function(s, w, h)
            local T = Q.Theme; local selected = self.ActiveID == id
            if selected or s:IsHovered() then draw.RoundedBox(5, 0, 0, w, h, selected and T.accentSoft or T.card) end
            if selected then surface.SetDrawColor(T.blue); surface.DrawRect(0, W(7), W(3), h-W(14)) end
            draw.SimpleText(Q.Fit(title, "Talksmith_E_Body", w-W(24)), "Talksmith_E_Body", W(12), W(10), T.text)
            draw.SimpleText(Q.Fit(subtitle, "Talksmith_E_Mono", w-W(24)), "Talksmith_E_Mono", W(12), W(30), selected and T.blue or T.muted)
            draw.SimpleText(Q.Fit(metadata, "Talksmith_E_Tiny", w-W(24)), "Talksmith_E_Tiny", W(12), W(51), T.dim)
        end
        row.DoClick = function() self.ActiveID=id; if callback then callback() end end
        UI.SetTooltip(row, title)
        self.Items[#self.Items+1]=row
        return row
    end
    -- Group caption between cards (journal categories).
    function list:AddHeader(text, count)
        local header = vgui.Create("DPanel", self)
        header:Dock(TOP); header:SetTall(W(30)); header:DockMargin(W(7), W(6), W(7), 2)
        header.Paint = function(_, w, h)
            local T = Q.Theme
            local label = Q.Fit(text, "Talksmith_E_Small", w - W(50))
            draw.SimpleText(label, "Talksmith_E_Small", W(6), h / 2, T.blue, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
            surface.SetFont("Talksmith_E_Small")
            local tw = math.min(w - W(50), (surface.GetTextSize(label)))
            if count then draw.SimpleText(tostring(count), "Talksmith_E_Tiny", w - W(6), h / 2, T.dim, TEXT_ALIGN_RIGHT, TEXT_ALIGN_CENTER) end
            surface.SetDrawColor(T.lineSoft)
            surface.DrawRect(tw + W(14), math.floor(h / 2), math.max(0, w - tw - W(44)), 1)
        end
        return header
    end
    return list
end
function Q.Empty(parent, title, message)
    local panel = vgui.Create("DPanel", parent)
    panel:Dock(FILL)
    panel.Paint = function(_, w, h)
        local T=Q.Theme
        local cw=math.min(550, math.max(160,w-48)); local x=(w-cw)/2; local y=math.max(20,h/2-62)
        surface.SetDrawColor(T.side); surface.DrawRect(x,y,cw,124)
        surface.SetDrawColor(T.lineSoft); surface.DrawOutlinedRect(x,y,cw,124,1)
        draw.SimpleText(Q.Fit(title,"Talksmith_E_Title",cw-30),"Talksmith_E_Title",w/2,y+34,T.text,TEXT_ALIGN_CENTER)
        draw.SimpleText(Q.Fit(message,"Talksmith_E_Body",cw-30),"Talksmith_E_Body",w/2,y+78,T.muted,TEXT_ALIGN_CENTER)
    end
    return panel
end
-- Quest workspace components. Palette, fonts and icons are shared with
-- Dialogue; the layout is flatter: one top bar, section tabs, cell forms.
function Q.U(value)
    return math.Round(value * math.Clamp(ScrH() / 1080, 0.85, 1.7))
end
local function iconAt(name, x, y, size, color)
    if name then UI.DrawIcon(name, math.floor(x), math.floor(y), size, color) end
end
function Q.DrawDashedRect(x, y, w, h, color, dash, gap)
    dash = dash or 6; gap = gap or 4
    surface.SetDrawColor(color)
    for i = x, x + w - 1, dash + gap do
        local length = math.min(dash, x + w - i)
        surface.DrawRect(i, y, length, 1); surface.DrawRect(i, y + h - 1, length, 1)
    end
    for j = y, y + h - 1, dash + gap do
        local length = math.min(dash, y + h - j)
        surface.DrawRect(x, j, 1, length); surface.DrawRect(x + w - 1, j, 1, length)
    end
end
-- Navigation rail item. state() returns active, badge.
-- Section tab: icon, label and an optional counter; the active one is underlined.
function Q.TabItem(parent, label, icon, callback, state)
    local b = vgui.Create("DButton", parent)
    b:SetText(""); b:Dock(LEFT)
    b._talksmithStyleOptions = { label = label }
    b.hover = 0
    local size, gap = Q.U(16), Q.U(8)
    local function badgeWidth(badge)
        if badge == "" then return 0 end
        surface.SetFont("Talksmith_E_Tiny")
        return surface.GetTextSize(badge) + Q.U(12)
    end
    b.Think = function(s)
        local _, badge = state()
        local extra = badgeWidth(badge)
        surface.SetFont("Talksmith_E_Body")
        local width = Q.U(28) + size + gap + surface.GetTextSize(label) + (extra > 0 and extra + gap or 0)
        if s:GetWide() ~= width then s:SetWide(width) end
    end
    b.Paint = function(s, w, h)
        local T = Q.Theme
        local active, badge = state()
        s.hover = Lerp(math.min(FrameTime() * 12, 1), s.hover, s:IsHovered() and 1 or 0)
        if s.hover > 0.01 then
            draw.RoundedBox(4, 2, Q.U(5), w - 4, h - Q.U(10), Color(255, 255, 255, math.floor(8 * s.hover)))
        end
        local x = Q.U(14)
        iconAt(icon, x, (h - size) / 2, size, active and T.blue or T.muted)
        x = x + size + gap
        draw.SimpleText(label, "Talksmith_E_Body", x, h / 2, (active or s:IsHovered()) and T.text or T.muted, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
        local extra = badgeWidth(badge)
        if extra > 0 then
            local bh = Q.U(18)
            local bx = w - Q.U(14) - extra
            draw.RoundedBox(bh / 2, bx, (h - bh) / 2, extra, bh, active and T.selection or T.card)
            draw.SimpleText(badge, "Talksmith_E_Tiny", bx + extra / 2, h / 2, active and T.text or T.muted, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
        end
        if active then
            surface.SetDrawColor(T.blue)
            surface.DrawRect(Q.U(10), h - 2, w - Q.U(20), 2)
        end
    end
    b.DoClick = callback
    return b
end
-- Keycap centred on y; returns its width.
function Q.DrawKey(key, x, y)
    local T = Q.Theme
    surface.SetFont("Talksmith_E_Tiny")
    local w, h = surface.GetTextSize(key) + Q.U(14), Q.U(20)
    draw.RoundedBox(4, x, math.floor(y - h / 2), w, h, T.line)
    draw.RoundedBox(4, x + 1, math.floor(y - h / 2) + 1, w - 2, h - 2, T.cardHead)
    draw.SimpleText(key, "Talksmith_E_Tiny", x + w / 2, y, T.text, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
    return w
end
-- Shortcuts with captions; wraps to the panel width.
function Q.KeyRow(parent, keys)
    local row = vgui.Create("DPanel", parent)
    row:Dock(TOP); row:SetTall(Q.U(30))
    row.Paint = function(s, w)
        local x, line, height = 0, 0, Q.U(30)
        for _, entry in ipairs(keys) do
            surface.SetFont("Talksmith_E_Tiny")
            local width = surface.GetTextSize(entry[1]) + Q.U(22)
            surface.SetFont("Talksmith_E_Small")
            width = width + surface.GetTextSize(entry[2]) + Q.U(26)
            if x > 0 and x + width > w then x, line = 0, line + 1 end
            local y = line * height + height / 2
            local keyWidth = Q.DrawKey(entry[1], x, y)
            draw.SimpleText(entry[2], "Talksmith_E_Small", x + keyWidth + Q.U(8), y, Q.Theme.muted, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
            x = x + width
        end
        local tall = (line + 1) * height
        if s:GetTall() ~= tall then s:SetTall(tall) end
    end
    return row
end
local function addTile(s, x0, y0, w, h, title)
    local T = Q.Theme
    local hovered = s:IsHovered()
    if hovered then draw.RoundedBox(4, x0, y0, w, h, T.accentSoft) end
    Q.DrawDashedRect(x0, y0, w, h, hovered and T.blue or T.line)
    local size = Q.U(18)
    surface.SetFont("Talksmith_E_Body")
    local x = x0 + (w - size - Q.U(8) - surface.GetTextSize(title)) / 2
    iconAt("plus", x, y0 + (h - size) / 2, size, hovered and T.blue or T.muted)
    draw.SimpleText(title, "Talksmith_E_Body", x + size + Q.U(8), y0 + h / 2, hovered and T.text or T.muted, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
end
local function cardText(x0, y0, w, h, x, entry, hovered)
    local T = Q.Theme
    local right = x0 + w - Q.U(34)
    local cy = y0 + h / 2
    if entry.tag and entry.tag ~= "" then
        draw.SimpleText(entry.tag, "Talksmith_E_Tiny", right, y0 + Q.U(10), T.dim, TEXT_ALIGN_RIGHT, TEXT_ALIGN_TOP)
    end
    local hint = entry.hint or ""
    local titleY = hint ~= "" and cy - Q.U(10) or cy
    draw.SimpleText(Q.Fit(entry.title or "", "Talksmith_E_Head", right - x - Q.U(8)), "Talksmith_E_Head", x, titleY, T.text, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
    if hint ~= "" then
        draw.SimpleText(Q.Fit(hint, "Talksmith_E_Small", right - x), "Talksmith_E_Small", x, cy + Q.U(11), entry.hintColor or T.muted, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
    end
    iconAt("caret-right", x0 + w - Q.U(26), cy - Q.U(7), Q.U(14), hovered and T.blue or T.dim)
end
local function iconBox(x, y0, h, icon, active, hovered)
    local T = Q.Theme
    local box = Q.U(34)
    draw.RoundedBox(4, x, y0 + (h - box) / 2, box, box, active and T.selection or T.field)
    iconAt(icon, x + (box - Q.U(18)) / 2, y0 + (h - Q.U(18)) / 2, Q.U(18), (active or hovered) and T.blue or T.muted)
    return x + box + Q.U(12)
end
local function drawCard(s, x0, y0, w, h, entry)
    local T = Q.Theme
    if entry.add or entry.kind == "add" then return addTile(s, x0, y0, w, h, entry.title) end
    local hovered = s:IsHovered()
    local active = entry.active
    draw.RoundedBox(4, x0, y0, w, h, active and T.accentSoft or hovered and T.cardHead or T.card)
    surface.SetDrawColor(active and T.blue or hovered and T.line or T.lineSoft)
    surface.DrawOutlinedRect(x0, y0, w, h, 1)
    local x = x0 + Q.U(14)
    if entry.icon then x = iconBox(x, y0, h, entry.icon, active or entry.kind == "finish", hovered) end
    cardText(x0, y0, w, h, x, entry, hovered)
end
-- Card: icon, title, hint. entry.add draws a dashed "add" tile instead.
function Q.PaintCard(b, entry)
    b.Paint = function(s, w, h) drawCard(s, 0, 0, w, h, entry) end
end
-- Timeline row for ordered steps: number rail on the left, card on the right.
function Q.PaintStep(b, entry)
    b.Paint = function(s, w, h)
        local T = Q.Theme
        local hovered = s:IsHovered()
        local rail = Q.U(44)
        local cx, cy, r = math.floor(rail / 2), math.floor(h / 2), Q.U(14)
        surface.SetDrawColor(T.lineSoft)
        if not entry.first then surface.DrawRect(cx, 0, 2, cy - r) end
        if not entry.last then surface.DrawRect(cx, cy + r, 2, h - cy - r) end
        if entry.kind == "finish" then
            draw.RoundedBox(r, cx - r + 1, cy - r, r * 2, r * 2, T.selection)
            iconAt("flag", cx - Q.U(8) + 1, cy - Q.U(8), Q.U(8) * 2, T.blue)
        elseif entry.kind == "add" then
            draw.RoundedBox(r, cx - r + 1, cy - r, r * 2, r * 2, hovered and T.selection or T.card)
            iconAt("plus", cx - Q.U(7) + 1, cy - Q.U(7), Q.U(7) * 2, hovered and T.blue or T.dim)
        else
            draw.RoundedBox(r, cx - r + 1, cy - r, r * 2, r * 2, hovered and T.blue or T.card)
            draw.SimpleText(tostring(entry.number or ""), "Talksmith_E_Tiny", cx + 1, cy, hovered and T.canvas or T.text, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
        end
        drawCard(s, rail + Q.U(6), Q.U(4), w - rail - Q.U(6), h - Q.U(8), entry)
    end
end
-- Form cell: caption inside a filled box; focus draws the accent underline.
function Q.PaintCell(host, control)
    host.Paint = function(s, w, h)
        local T = Q.Theme
        local focused = IsValid(control) and control.HasFocus and control:HasFocus()
        local hovered = s:IsHovered() or IsValid(control) and control:IsHovered()
        draw.RoundedBox(4, 0, 0, w, h, focused and T.fieldFocus or T.field)
        surface.SetDrawColor(focused and T.line or hovered and T.line or T.lineSoft)
        surface.DrawOutlinedRect(0, 0, w, h, 1)
        if focused then
            surface.SetDrawColor(T.blue); surface.DrawRect(1, h - 2, w - 2, 2)
        end
    end
end
function Q.PaintCellEntry(entry, placeholder)
    entry.Paint = function(s, w, h)
        local T = Q.Theme
        if placeholder and placeholder ~= "" and s:GetValue() == "" and not s:HasFocus() then
            draw.SimpleText(Q.Fit(placeholder, "Talksmith_E_Body", w - 6), "Talksmith_E_Body", 3, s:IsMultiline() and Q.U(2) or h / 2, T.dim, TEXT_ALIGN_LEFT, s:IsMultiline() and TEXT_ALIGN_TOP or TEXT_ALIGN_CENTER)
        end
        s:DrawTextEntryText(T.text, T.blue, T.text)
    end
end
function Q.PaintCellCombo(combo)
    combo:SetTextInset(3, 0)
    combo.Paint = function(s, w, h)
        iconAt("caret-down", w - Q.U(16), (h - Q.U(14)) / 2, Q.U(14), s:IsHovered() and Q.Theme.blue or Q.Theme.muted)
    end
end
-- Section title with a hairline that runs to the right edge.
function Q.PaintSection(label)
    label.Paint = function(s, w, h)
        surface.SetFont(s:GetFont())
        local tw = surface.GetTextSize(s:GetText())
        if tw + Q.U(24) < w then
            surface.SetDrawColor(Q.Theme.lineSoft)
            surface.DrawRect(tw + Q.U(12), math.floor(h / 2), w - tw - Q.U(12), 1)
        end
    end
end
function Q.Client.Send(channel,data)
    local raw=util.TableToJSON(data); local zip=raw and util.Compress(raw)
    if not zip or #zip>60000 or #raw>Q.Config.max_doc_bytes+4096 then notification.AddLegacy(Q.L("The document is too large"),NOTIFY_ERROR,4); return end
    net.Start(channel); net.WriteUInt(#zip,16); net.WriteData(zip,#zip); net.SendToServer()
end
function Q.Client.Read()
    local size=net.ReadUInt(16)
    if size<1 or size>60000 then return end
    local raw=util.Decompress(net.ReadData(size),Q.Config.max_progress_bytes)
    return raw and Q.Decode(raw)
end

Q.Client.Receivers={}
function Q.Client.Receive(name,callback)
    Q.Client.Receivers[name]=callback
    net.Receive(name,function() local data=Q.Client.Read(); if data then callback(data) end end)
end
local transfers={}
net.Receive("tsq_chunk",function()
    local name=net.ReadString(); local id=net.ReadUInt(32); local index=net.ReadUInt(8); local count=net.ReadUInt(8); local size=net.ReadUInt(16)
    if not Q.Client.Receivers[name] or count<2 or count>20 or index<1 or index>count or size>50000 then return end
    local current=transfers[name]
    if not current or current.id~=id then current={id=id,count=count,parts={},expires=CurTime()+15}; transfers[name]=current end
    if current.count~=count or current.expires<CurTime() then transfers[name]=nil; return end
    current.parts[index]=net.ReadData(size)
    for i=1,count do if not current.parts[i] then return end end
    local raw=util.Decompress(table.concat(current.parts),Q.Config.max_progress_bytes)
    transfers[name]=nil
    local data=raw and Q.Decode(raw)
    if data then Q.Client.Receivers[name](data) end
end)
