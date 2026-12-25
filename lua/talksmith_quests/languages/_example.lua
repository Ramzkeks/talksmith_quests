-- How to add a language:
--   1. Copy this file and name it after the language: de.lua, pl.lua, uk.lua.
--      Files that start with "_" are not loaded.
--   2. Put your code and the name shown in Settings into AddLanguage.
--   3. Translate the texts on the right. All of them, in the same format, are
--      in core/sh_i18n.lua: copy its table and replace the Russian part.
--   4. Restart the map. The language appears in Settings by itself.
--
-- Keep %s, %d and %.1f in the same order: they are replaced with names and
-- numbers. A text you leave out is shown in English; the console command
-- "talksmith_quests_language_missing de" lists what is left.
-- The file can also come with your own addon, in the same folder:
-- lua/talksmith_quests/languages/.
TalksmithQuests.AddLanguage("de", "Deutsch", {
    ["Save"] = "Speichern",
    ["Quests"] = "Quests",
    ["Step %s"] = "Schritt %s",
})
