local Q = TalksmithQuests
local C = Q.Client
-- Server-wide look (colors, HUD, sounds) with a few personal overrides.
-- Theme colors are changed in place, so every panel that keeps a reference
-- to Q.Theme.blue and friends repaints with the new value at once.
C.Style = C.Style or Q.NormalizeStyle(nil)
local personalBanner = CreateClientConVar("talksmith_quest_banner", "1", true, false, "Large quest notifications in the middle of the screen")
local personalVolume = CreateClientConVar("talksmith_quest_sound_volume", "100", true, false, "Quest sound volume, % of the server volume", 0, 100)
local personalScale = CreateClientConVar("talksmith_quest_hud_scale", "100", true, false, "Quest HUD size, %", 70, 150)

local T = Q.Theme
-- Captured once per theme table, so reloading this file keeps true defaults.
if C.ThemeDefaultsFor ~= T then
    C.ThemeDefaultsFor = T
    C.ThemeDefaults = {}
    for key, color in pairs(T) do
        if istable(color) and color.r then
            C.ThemeDefaults[key] = { r = color.r, g = color.g, b = color.b, a = color.a }
        end
    end
end
local defaults = C.ThemeDefaults
local defaultCanvas = defaults.canvas

local function set(key, r, g, b)
    local color = T[key]
    if color then
        color.r, color.g, color.b = math.Clamp(math.Round(r), 0, 255), math.Clamp(math.Round(g), 0, 255), math.Clamp(math.Round(b), 0, 255)
    end
end

local function mix(a, b, t)
    return a + (b - a) * t
end

function C.ApplyStyle(style)
    style = Q.NormalizeStyle(style)
    C.Style = style
    local function color(key)
        local r, g, b = Q.HexColor(style[key])
        return r, g, b
    end
    local r, g, b = color("accent")
    for _, key in ipairs({ "blue", "teal", "selection", "accentSoft" }) do
        set(key, r, g, b)
    end
    set("green", color("success"))
    set("red", color("danger"))
    set("dangerSoft", color("danger"))
    set("yellow", color("warning"))
    -- Surfaces keep their default steps above the chosen background.
    local br, bg, bb = color("background")
    for _, key in ipairs({ "bar", "side", "canvas", "gridMinor", "gridMajor", "card", "cardHead", "field", "fieldFocus", "line", "lineSoft" }) do
        local base = defaults[key]
        if base then
            set(key, br + base.r - defaultCanvas.r, bg + base.g - defaultCanvas.g, bb + base.b - defaultCanvas.b)
        end
    end
    local tr, tg, tb = color("text")
    set("text", tr, tg, tb)
    set("muted", mix(br, tr, 0.7), mix(bg, tg, 0.7), mix(bb, tb, 0.7))
    set("dim", mix(br, tr, 0.5), mix(bg, tg, 0.5), mix(bb, tb, 0.5))
    hook.Run("TalksmithQuests.StyleChanged", style)
end

-- HUD helpers used by the tracker, markers and banners.
function C.HUDAlpha()
    return (C.Style.hud_opacity or 80) / 100
end

function C.HUDScale()
    return math.Clamp(ScrH() / 1080, 0.85, 1.7) * (C.Style.hud_scale or 100) / 100 * math.Clamp(personalScale:GetInt(), 70, 150) / 100
end

function C.BannersEnabled()
    return C.Style.banner ~= false and personalBanner:GetBool()
end

local lastSound = {}
-- kind: accept, stage, progress, objective, ready, complete, fail.
function C.PlaySound(kind, minimumGap)
    local path = C.Style.sounds and C.Style.sounds[kind]
    local volume = (C.Style.sound_volume or 80) / 100 * math.Clamp(personalVolume:GetInt(), 0, 100) / 100
    if not path or path == "" or volume <= 0 then
        return
    end
    if lastSound[kind] and RealTime() - lastSound[kind] < (minimumGap or 0.08) then
        return
    end
    lastSound[kind] = RealTime()
    sound.PlayFile("sound/" .. path, "noblock", function(channel)
        if IsValid(channel) then
            channel:SetVolume(volume)
            channel:Play()
        else
            surface.PlaySound(path)
        end
    end)
end

-- HUD fonts follow the HUD size (server style times the personal setting).
local function buildHUDFonts()
    local scale = C.HUDScale()
    if C.HUDFonts and C.HUDFontScale == scale then
        return
    end
    C.HUDFontScale = scale
    local function font(name, face, size, weight)
        surface.CreateFont(name, { font = face, size = math.Round(size * scale), weight = weight, extended = true, antialias = true })
    end
    font("TalksmithQuests_HUD_Title", "Manrope", 20, 700)
    font("TalksmithQuests_HUD_Body", "Manrope", 15, 400)
    font("TalksmithQuests_HUD_Mono", "Manrope Medium", 14, 500)
    font("TalksmithQuests_HUD_Small", "Manrope Medium", 14, 500)
    font("TalksmithQuests_HUD_Notice", "Manrope Medium", 14, 500)
    font("TalksmithQuests_HUD_Head", "Manrope SemiBold", 16, 600)
    font("TalksmithQuests_HUD_Tiny", "Manrope SemiBold", 12, 600)
    C.HUDFonts = {
        title = "TalksmithQuests_HUD_Title",
        body = "TalksmithQuests_HUD_Body",
        mono = "TalksmithQuests_HUD_Mono",
        small = "TalksmithQuests_HUD_Small",
        notice = "TalksmithQuests_HUD_Notice",
        head = "TalksmithQuests_HUD_Head",
        tiny = "TalksmithQuests_HUD_Tiny",
    }
end
hook.Add("OnScreenSizeChanged", "TalksmithQuests.HUDFonts", buildHUDFonts)
hook.Add("TalksmithQuests.StyleChanged", "TalksmithQuests.HUDFonts", buildHUDFonts)
cvars.AddChangeCallback("talksmith_quest_hud_scale", buildHUDFonts, "TalksmithQuests.HUDFonts")

C.Receive("tsq_style", function(style)
    C.ApplyStyle(style)
end)

C.ApplyStyle(C.Style)
