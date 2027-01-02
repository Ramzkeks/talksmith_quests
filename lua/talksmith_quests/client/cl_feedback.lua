local Q = TalksmithQuests
local C = Q.Client
-- Loud, clear feedback for quest events: a large banner in the upper middle
-- of the screen plus a sound (accepted, updated, ready, completed, failed),
-- and a softer sound and a HUD row flash for each bit of progress.
C.Banners = C.Banners or {}
C.ProgressPulse = C.ProgressPulse or {}

local function buildFonts()
    local s = C.HUDScale and C.HUDScale() or 1
    surface.CreateFont("TalksmithQuests_BannerTitle", { font = "Manrope", size = math.Round(42 * s), weight = 800, extended = true, antialias = true })
    surface.CreateFont("TalksmithQuests_BannerEyebrow", { font = "Manrope SemiBold", size = math.Round(15 * s), weight = 700, extended = true, antialias = true })
    surface.CreateFont("TalksmithQuests_BannerSub", { font = "Manrope Medium", size = math.Round(19 * s), weight = 500, extended = true, antialias = true })
    C.BannerFontScale = s
end
buildFonts()
hook.Add("OnScreenSizeChanged", "TalksmithQuests.BannerFonts", buildFonts)
hook.Add("TalksmithQuests.StyleChanged", "TalksmithQuests.BannerFonts", buildFonts)

local looks = {
    accept = { color = "blue", icon = "flag" },
    stage = { color = "blue", icon = "arrow-right" },
    ready = { color = "green", icon = "check-circle" },
    complete = { color = "green", icon = "check-circle" },
    fail = { color = "red", icon = "x-circle" },
}

function C.Banner(kind, eyebrow, title, subtitle)
    if not C.BannersEnabled() then
        return false
    end
    -- A long burst of events keeps only the latest few.
    while #C.Banners >= 4 do
        table.remove(C.Banners, 2)
    end
    C.Banners[#C.Banners + 1] = { kind = kind, eyebrow = eyebrow, title = title or "", subtitle = subtitle }
    return true
end

local countable = { kill = true, kill_player = true, collect = true, deliver = true, destroy = true, use = true, event = true, talk = true }

local function nextGoal(run)
    for _, goal in ipairs(run.objectives or {}) do
        if goal.current < goal.target then
            return goal.title
        end
    end
    local stage = run.stage
    if not C.UnnamedStage(stage) then
        return stage
    end
end

-- Compares two journal states and announces what changed. Returns true when
-- the change was announced, so the plain server notice can be skipped.
function C.Announce(previous, state)
    local before, after, history = {}, {}, {}
    for _, run in ipairs(previous.active or {}) do
        before[run.id] = run
    end
    for _, run in ipairs(state.active or {}) do
        after[run.id] = run
    end
    for _, entry in ipairs(state.history or {}) do
        history[entry.id] = history[entry.id] or entry
    end
    local announced = false
    for id, old in pairs(before) do
        if not after[id] then
            local entry = history[id]
            local status = entry and entry.status
            if status == "completed" then
                C.Banner("complete", Q.L("QUEST COMPLETED"), old.title, old.rewards and old.rewards ~= "" and not old.test and (Q.L("Reward: %s", old.rewards)) or nil)
                C.PlaySound("complete")
            elseif status == "failed" then
                local why = entry.text or Q.ReasonText(entry.reason)
                C.Banner("fail", Q.L("QUEST FAILED"), old.title, why ~= "" and why or nil)
                C.PlaySound("fail")
            elseif status == "expired" then
                C.Banner("fail", Q.L("TIME IS UP"), old.title, Q.L("Quest failed"))
                C.PlaySound("fail")
            elseif status == "abandoned" or status == "cancelled" then
                C.Push(old.title .. ": " .. (status == "abandoned" and Q.L("you abandoned it") or Q.L("cancelled")), "info")
            end
            announced = announced or status ~= nil
        end
    end
    local progressed, finishedGoal = false, false
    for _, run in ipairs(state.active or {}) do
        local old = before[run.id]
        if not old then
            C.Banner("accept", run.test and Q.L("TEST RUN") or Q.L("NEW QUEST"), run.title, nextGoal(run))
            C.PlaySound("accept")
            announced = true
        elseif run.status == "ready" and old.status ~= "ready" then
            local where = run.turnin and run.turnin ~= "" and (Q.L("Return to: %s", run.turnin_name or run.turnin)) or Q.L("Open the journal and take your reward")
            C.Banner("ready", Q.L("READY TO HAND IN"), run.title, where)
            C.PlaySound("ready")
            announced = true
        elseif run.status == "active" and old.node ~= run.node then
            C.Banner("stage", Q.L("QUEST UPDATED"), run.title, nextGoal(run))
            C.PlaySound("stage")
            announced = true
        elseif run.status == "active" then
            local oldGoals = {}
            for _, goal in ipairs(old.objectives or {}) do
                if goal.id then
                    oldGoals[goal.id] = goal
                end
            end
            for _, goal in ipairs(run.objectives or {}) do
                local prev = goal.id and oldGoals[goal.id]
                if prev and prev.current < prev.target and goal.current >= goal.target then
                    C.Push(Q.L("Goal completed: %s", goal.title or ""), "done")
                    C.ProgressPulse[run.id .. ":" .. goal.id] = RealTime()
                    finishedGoal = true
                elseif prev and goal.current > prev.current and countable[goal.type] then
                    C.ProgressPulse[run.id .. ":" .. goal.id] = RealTime()
                    progressed = true
                end
            end
        end
    end
    if finishedGoal then
        C.PlaySound("objective")
        announced = true
    elseif progressed then
        C.PlaySound("progress", 0.12)
        announced = true
    end
    return announced
end

-- Soft-edged band: transparent ends, solid middle. One strip of quads whose
-- opacity follows a smooth curve: three separate pieces (gradient, rectangle,
-- gradient) showed a vertical line at both joins.
local bandMaterial = CreateMaterial("talksmith_quests_band", "UnlitGeneric", {
    ["$basetexture"] = "color/white",
    ["$vertexcolor"] = "1",
    ["$vertexalpha"] = "1",
    ["$translucent"] = "1",
    ["$nocull"] = "1",
})
local BAND_STEPS = 16
local bandStops = {}
for i = 0, BAND_STEPS do
    local t = i / BAND_STEPS
    bandStops[i] = t * t * t * (t * (t * 6 - 15) + 10)
end
local function band(x, y, w, h, color, alpha)
    x, y, w, h = math.floor(x), math.floor(y), math.floor(w), math.max(1, math.floor(h))
    alpha = math.Clamp(alpha, 0, 255)
    if w < 1 or alpha < 1 then
        return
    end
    local edge = math.min(w * 0.36, h * 4)
    local bottom = y + h
    local r, g, b = color.r, color.g, color.b
    local function vertex(px, py, a)
        mesh.Position(Vector(px, py, 0))
        mesh.TexCoord(0, 0.5, 0.5)
        mesh.Color(r, g, b, a)
        mesh.AdvanceVertex()
    end
    local function quad(left, leftAlpha, right, rightAlpha)
        vertex(left, y, leftAlpha)
        vertex(right, y, rightAlpha)
        vertex(right, bottom, rightAlpha)
        vertex(left, bottom, leftAlpha)
    end
    render.SetMaterial(bandMaterial)
    mesh.Begin(MATERIAL_QUADS, BAND_STEPS * 2 + 1)
    for i = 1, BAND_STEPS do
        local from, to = edge * (i - 1) / BAND_STEPS, edge * i / BAND_STEPS
        local fromAlpha, toAlpha = alpha * bandStops[i - 1], alpha * bandStops[i]
        quad(x + from, fromAlpha, x + to, toAlpha)
        quad(x + w - to, toAlpha, x + w - from, fromAlpha)
    end
    quad(x + edge, alpha, x + w - edge, alpha)
    mesh.End()
end

local function spaced(text, font, x, y, color, spacing)
    surface.SetFont(font)
    local chars, width = {}, 0
    for _, code in utf8.codes(text) do
        local char = utf8.char(code)
        local cw = surface.GetTextSize(char)
        chars[#chars + 1] = { char, cw }
        width = width + cw + spacing
    end
    width = width - spacing
    local cursor = x - width / 2
    for _, item in ipairs(chars) do
        draw.SimpleText(item[1], font, cursor, y, color, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
        cursor = cursor + item[2] + spacing
    end
    return width
end

local function ease(t)
    return 1 - (1 - t) ^ 3
end

hook.Add("HUDPaint", "TalksmithQuests.Banner", function()
    local banner = C.Banners[1]
    if not banner then
        return
    end
    if C.BannerFontScale ~= (C.HUDScale and C.HUDScale() or 1) then
        buildFonts()
    end
    local now = RealTime()
    banner.born = banner.born or now
    local duration = (C.Style.banner_time or 4) * (#C.Banners > 1 and 0.65 or 1)
    local age = now - banner.born
    if age >= duration then
        table.remove(C.Banners, 1)
        return
    end
    local T = Q.Theme
    local look = looks[banner.kind] or looks.accept
    local accent = T[look.color] or T.blue
    local u = C.HUDScale()
    local appear = ease(math.Clamp(age / 0.35, 0, 1))
    local fade = math.Clamp((duration - age) / 0.45, 0, 1)
    local alpha = math.min(appear, fade)
    local cx = ScrW() / 2
    local y = ScrH() * 0.15 - (1 - appear) * 24 * u
    surface.SetFont("TalksmithQuests_BannerTitle")
    local titleText = Q.Fit(banner.title, "TalksmithQuests_BannerTitle", ScrW() * 0.7)
    local titleW, titleH = surface.GetTextSize(titleText)
    local subText = banner.subtitle and Q.Fit(banner.subtitle, "TalksmithQuests_BannerSub", ScrW() * 0.6) or nil
    surface.SetFont("TalksmithQuests_BannerSub")
    local subW, subH = surface.GetTextSize(subText or "")
    local eyebrowH = 22 * u
    local height = 26 * u + eyebrowH + titleH + (subText and subH + 8 * u or 0) + 22 * u
    local width = math.min(ScrW(), math.max(titleW, subW, 260 * u) + 320 * u)
    local x = cx - width / 2
    -- Band, accent rules above and below, and a light sweep on arrival.
    band(x, y, width, height, T.canvas, 215 * alpha * C.HUDAlpha() + 30 * alpha)
    band(x + width * 0.12, y, width * 0.76, math.max(2, 2 * u), accent, 255 * alpha)
    band(x + width * 0.12, y + height - math.max(2, 2 * u), width * 0.76, math.max(2, 2 * u), accent, 160 * alpha)
    if age < 0.9 then
        local sweep = ease(age / 0.9)
        local sx = x + width * (sweep * 1.2 - 0.2)
        band(sx, y, width * 0.2, height, accent, 40 * (1 - sweep) * alpha)
    end
    local cursor = y + 18 * u
    local eyebrowColor = Color(accent.r, accent.g, accent.b, 255 * alpha)
    local eyebrowW = spaced(banner.eyebrow or "", "TalksmithQuests_BannerEyebrow", cx + 13 * u, cursor + eyebrowH / 2, eyebrowColor, 3 * u)
    Q.UI.DrawIcon(look.icon, math.floor(cx - eyebrowW / 2 - 13 * u), math.floor(cursor + eyebrowH / 2 - 9 * u), math.floor(18 * u), eyebrowColor)
    cursor = cursor + eyebrowH + 4 * u
    draw.SimpleText(titleText, "TalksmithQuests_BannerTitle", cx, cursor + titleH / 2, Color(T.text.r, T.text.g, T.text.b, 255 * alpha), TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
    cursor = cursor + titleH + 6 * u
    if subText then
        draw.SimpleText(subText, "TalksmithQuests_BannerSub", cx, cursor + subH / 2, Color(T.muted.r, T.muted.g, T.muted.b, 255 * alpha), TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
    end
end)

concommand.Add("talksmith_quest_banner_test", function()
    C.Banner("accept", Q.L("NEW QUEST"), Q.L("Notification check"), Q.L("This is how a taken quest looks"))
    C.PlaySound("accept")
    timer.Simple(1.2, function()
        C.PlaySound("progress")
    end)
    timer.Simple(1.6, function()
        C.PlaySound("objective")
    end)
    C.Banner("complete", Q.L("QUEST COMPLETED"), Q.L("Notification check"), Q.L("Reward: Money"))
    timer.Simple(4.2, function()
        C.PlaySound("complete")
    end)
end)
