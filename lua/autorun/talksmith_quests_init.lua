TalksmithQuests = TalksmithQuests or {}
local Q = TalksmithQuests
Q.API = { Version = "0.3.0" }
Q.Schema = 2
local shared = {
    "core/sh_language.lua",
    "core/sh_i18n.lua",
    "core/sh_core.lua",
    "core/sh_schema.lua",
    "core/sh_integrations.lua",
    "core/sh_providers.lua",
    "core/sh_features.lua",
    "core/sh_validate.lua",
    "core/sh_templates.lua",
}
local server = {
    "server/sv_store.lua",
    "server/sv_permissions.lua",
    "server/sv_progress.lua",
    "server/sv_runtime.lua",
    "server/sv_helix.lua",
    "server/sv_features.lua",
    "server/sv_integrations.lua",
    "server/sv_rewards.lua",
    "server/sv_hours.lua",
    "server/sv_movement.lua",
    "server/sv_navtest.lua",
    "server/sv_net.lua",
    "server/sv_style.lua",
    "server/sv_bridge.lua",
}
local client = {
    "studio/cl_host.lua",
    "client/cl_ui.lua",
    "client/cl_theme.lua",
    "client/cl_style.lua",
    "client/cl_runtime.lua",
    "client/cl_feedback.lua",
    "client/cl_effects.lua",
    "client/cl_npc.lua",
    "client/cl_editor.lua",
    "client/cl_help.lua",
    "client/cl_examples.lua",
    "client/cl_navtest.lua",
    "client/cl_bridge.lua",
}
-- Languages added by authors, also from other addons: see languages/_example.lua.
for _, name in ipairs(file.Find("talksmith_quests/languages/*.lua", "LUA") or {}) do
    if string.sub(name, 1, 1) ~= "_" then
        table.insert(shared, 3, "languages/" .. name)
    end
end
for _, path in ipairs(shared) do
    if SERVER then
        AddCSLuaFile("talksmith_quests/" .. path)
    end
    include("talksmith_quests/" .. path)
    if CLIENT and path == "core/sh_i18n.lua" then
        Q.ApplyLanguage(true)
    end
end
if SERVER then
    resource.AddFile("resource/fonts/manrope_regular.ttf")
    resource.AddFile("resource/fonts/manrope_bold.ttf")
    resource.AddFile("resource/fonts/manrope_medium.ttf")
    resource.AddFile("resource/fonts/manrope_semibold.ttf")
    for _, name in ipairs(file.Find("materials/talksmith/ui/*.png", "GAME")) do
        resource.AddFile("materials/talksmith/ui/" .. name)
    end
    for _, name in ipairs(file.Find("sound/talksmith/quests/*.wav", "GAME")) do
        resource.AddFile("sound/talksmith/quests/" .. name)
    end
    for _, path in ipairs(client) do
        AddCSLuaFile("talksmith_quests/" .. path)
    end
    for _, path in ipairs(server) do
        include("talksmith_quests/" .. path)
    end
else
    for _, path in ipairs(client) do
        include("talksmith_quests/" .. path)
    end
end
