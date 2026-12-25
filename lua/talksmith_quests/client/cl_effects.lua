local Q = TalksmithQuests
local C = Q.Client

local camera
local music
local musicRequest = 0
local pendingMusicRun
local trackedPlayers = {}

local function stopMusic(runID)
    if pendingMusicRun == runID then
        musicRequest = musicRequest + 1
        pendingMusicRun = nil
    end
    if music and music.run == runID then
        if IsValid(music.channel) then
            music.channel:Stop()
        end
        music = nil
    end
end

local function playMusic(runID, params)
    if music then
        stopMusic(music.run)
    end
    musicRequest = musicRequest + 1
    local requestID = musicRequest
    pendingMusicRun = runID

    local function loaded(channel, errorCode, errorName)
        -- An asynchronous download may finish after cancellation or replacement.
        if requestID ~= musicRequest then
            if IsValid(channel) then
                channel:Stop()
            end
            return
        end
        pendingMusicRun = nil
        if not IsValid(channel) then
            C.Push(Q.L("Could not play the quest music"), "info")
            return
        end
        music = { run = runID, channel = channel }
        channel:SetVolume(params.volume)
        channel:EnableLooping(params.loop)
        channel:Play()
    end

    local flags = params.loop and "noplay noblock" or "noplay"
    if params.path:match("^https://") then
        sound.PlayURL(params.path, flags, loaded)
    else
        local path = params.path
        if path:sub(1, 6) ~= "sound/" then
            path = "sound/" .. path
        end
        sound.PlayFile(path, flags, loaded)
    end
end

local function stopCamera(runID)
    if camera and camera.run == runID then
        camera = nil
    end
end

local effectHandlers = {
    camera = function(runID, params)
        camera = { run = runID, params = params, started = CurTime() }
    end,
    stop_camera = stopCamera,
    music = playMusic,
    stop_music = stopMusic,
    track = function(runID, params)
        -- Use the local clock; it need not match the server's clock.
        trackedPlayers[runID] = { position = params.position, text = params.text, expires = CurTime() + 2.5 }
    end,
    untrack = function(runID)
        trackedPlayers[runID] = nil
    end,
    clear = function(runID)
        stopMusic(runID)
        stopCamera(runID)
        trackedPlayers[runID] = nil
    end,
}

C.Receive("tsq_effect", function(message)
    if not istable(message) or not isstring(message.run) or not istable(message.params) then
        return
    end
    local handle = effectHandlers[message.kind]
    if handle then
        handle(message.run, message.params)
    end
end)

hook.Add("CalcView", "TalksmithQuests.CinematicCamera", function()
    if not camera then
        return
    end
    local params = camera.params
    local elapsed = CurTime() - camera.started
    if elapsed >= params.duration or params.skippable and elapsed > 0.25 and input.IsKeyDown(KEY_SPACE) then
        camera = nil
        return
    end

    local progress = math.Clamp(elapsed / params.duration, 0, 1)
    progress = progress * progress * (3 - 2 * progress)
    return {
        origin = LerpVector(progress, Vector(params.x, params.y, params.z), Vector(params.end_x, params.end_y, params.end_z)),
        angles = LerpAngle(progress, Angle(params.pitch, params.yaw, params.roll), Angle(params.end_pitch, params.end_yaw, params.end_roll)),
        fov = Lerp(progress, params.fov, params.end_fov),
        drawviewer = true,
    }
end)

hook.Add("HUDPaint", "TalksmithQuests.EffectHints", function()
    local ply = LocalPlayer()
    if not IsValid(ply) then
        return
    end
    local theme = Q.Theme
    if camera and camera.params.skippable then
        draw.SimpleText(Q.L("Space · skip"), "Talksmith_HUD_Notice", ScrW() / 2, ScrH() - 40, theme.muted, TEXT_ALIGN_CENTER)
    end

    local markers = GetConVar("talksmith_quest_markers")
    if markers and not markers:GetBool() then
        return
    end
    local count = 0
    for runID, tracker in pairs(trackedPlayers) do
        if tracker.expires < CurTime() then
            trackedPlayers[runID] = nil
        elseif count < 8 and tracker.position.map == game.GetMap() then
            count = count + 1
            local position = Q.Position(tracker.position)
            local direction = (position - ply:EyePos()):GetNormalized()
            local eye = ply:EyeAngles()
            local unit = math.Clamp(ScrH() / 1080, 1, 1.7)
            local x, y, dx, dy, onScreen =
                C.MarkerPosition(position:ToScreen(), direction:Dot(eye:Right()), direction:Dot(eye:Up()), direction:Dot(eye:Forward()), ScrW(), ScrH(), unit)
            x, y = math.Round(x), math.Round(y)
            local half = math.Round(18 * unit)
            draw.RoundedBox(7 * unit, x - half, y - half, half * 2, half * 2, Color(theme.canvas.r, theme.canvas.g, theme.canvas.b, 240))
            if onScreen then
                C.DrawCenteredIcon("crosshair", x, y, 24 * unit, theme.text)
            else
                local arrow = Q.UI.IconMaterial("hud-arrow-fat-right")
                if arrow and not arrow:IsError() then
                    surface.SetMaterial(arrow)
                    surface.SetDrawColor(theme.text)
                    surface.DrawTexturedRectRotated(x, y, 24 * unit, 24 * unit, -math.deg(math.atan2(dy, dx)))
                end
            end
            local distance = math.floor(ply:GetPos():Distance(position) * 0.0254)
            draw.SimpleText(Q.L("%s · %s m", tracker.text, distance), "Talksmith_E_Small", x, y + 22 * unit, theme.text, TEXT_ALIGN_CENTER)
        end
    end
end)

hook.Add("ShutDown", "TalksmithQuests.StopAudio", function()
    if music then
        stopMusic(music.run)
    end
    musicRequest = musicRequest + 1
end)
