local Q = TalksmithQuests

-- Interface languages. Texts in the code are English, and a language is a
-- table "English text" = "translation". Russian is in core/sh_i18n.lua; every
-- other language is one file in talksmith_quests/languages (see _example.lua).
-- A text without a translation is shown in English.
--
-- The server always works with the English texts; each client shows them in
-- its own language, so one server can have players of several languages.
--   Q.L("Step %s", 2)  a text from the code (client: translated)
--   Q.T(text)          a ready sentence from the server
--   Q.Localize(tbl)    a table of labels, translated in place on a switch
Q.Languages = { "en" }
Q.LanguageNames = { en = "English" }
Q.Translations = { en = {} }

local PLACEHOLDER = "%%%.?%d*[sdf]"
local function placeholders(text)
    local found = {}
    for hole in string.gmatch(string.gsub(text, "%%%%", ""), PLACEHOLDER) do
        found[#found + 1] = hole
    end
    return table.concat(found, " ")
end

local active = "en"
local templates, cache, cached = {}, {}, 0

-- Adds a language or more texts to one that exists. A translation whose
-- placeholders differ from the English text would break string.format, so it
-- is reported and left in English.
function Q.AddLanguage(code, name, texts)
    if not isstring(code) or not string.match(code, "^%l[%w%-]*$") or not isstring(name) or not istable(texts) then
        ErrorNoHalt("[Talksmith Quests] A language needs a code, a name and a table of texts\n")
        return false
    end
    if not Q.Translations[code] then
        Q.Translations[code] = {}
        Q.Languages[#Q.Languages + 1] = code
    end
    Q.LanguageNames[code] = name
    for source, text in pairs(texts) do
        if not isstring(source) or not isstring(text) or placeholders(source) ~= placeholders(text) then
            ErrorNoHalt("[Talksmith Quests] " .. code .. ": the placeholders differ, the text stays in English: " .. tostring(source) .. "\n")
        elseif text ~= "" then
            Q.Translations[code][source] = text
        end
    end
    templates, cache, cached = {}, {}, 0
    return true
end

if CLIENT then
    -- Empty: not chosen yet. Then Talksmith Dialogue's language is used when
    -- that addon is installed, otherwise the default one.
    local setting = CreateClientConVar("talksmith_quests_language", "", true, false, "Talksmith Quests language: en, ru or an added one")

    -- Tells the server which language this player reads (dialogue variables).
    local report = CreateClientConVar("talksmith_quests_language_active", "", false, true)
    local function announce()
        if report:GetString() ~= active then
            RunConsoleCommand("talksmith_quests_language_active", active)
        end
    end

    local function wanted()
        local dialogue = Talksmith and Talksmith.Config and Talksmith.Config.language
        for _, code in ipairs({ setting:GetString(), dialogue or "", Q.Config and Q.Config.language or "" }) do
            if Q.LanguageNames[code] then
                return code
            end
        end
        return "en"
    end

    local localized = {}
    -- Settings of a field that are values, not labels.
    local values = { id = true, type = true, icon = true, options = true, class = true, model = true }
    function Q.Localize(tbl, labels, seen)
        seen = seen or {}
        if not istable(tbl) or seen[tbl] then
            return tbl
        end
        seen[tbl] = true
        for key, value in pairs(tbl) do
            if istable(value) then
                if key ~= "options" then
                    Q.Localize(value, labels, seen)
                end
            -- "quest" and "spawn_npc" are IDs unless the whole table is labels.
            elseif isstring(value) and (labels or not values[key] and not string.find(value, "^[%l%d_]*$")) then
                localized[#localized + 1] = { table = tbl, key = key, source = value }
                tbl[key] = Q.L(value)
            end
        end
        return tbl
    end

    -- loading: the rest of the addon is not there yet, only set the language.
    function Q.ApplyLanguage(loading)
        local language = wanted()
        if loading then
            active = language
            return
        end
        if language == active then
            announce()
            return
        end
        active = language
        cache, cached = {}, 0
        announce()
        for _, entry in ipairs(localized) do
            entry.table[entry.key] = Q.L(entry.source)
        end
        hook.Run("TalksmithQuests.LanguageChanged", active)
    end
    function Q.SetLanguage(language)
        if Q.LanguageNames[language] then
            RunConsoleCommand("talksmith_quests_language", language)
        end
    end

    cvars.AddChangeCallback("talksmith_quests_language", function()
        Q.ApplyLanguage()
    end, "TalksmithQuests.Language")
    -- Dialogue reads its saved language after this file, and can change later.
    hook.Add("InitPostEntity", "TalksmithQuests.Language", function()
        Q.ApplyLanguage()
    end)
    hook.Add("Talksmith.EditorSettingChanged", "TalksmithQuests.Language", function()
        timer.Simple(0, function()
            Q.ApplyLanguage()
        end)
    end)
    net.Receive("tsq_say", function()
        chat.AddText(color_white, Q.T(net.ReadString()))
    end)

    -- For translators: what a language still shows in English.
    concommand.Add("talksmith_quests_language_missing", function(_, _, args)
        local code = args[1] or active
        local texts = Q.Translations[code]
        if not texts or code == "en" then
            MsgN("[Talksmith Quests] talksmith_quests_language_missing <code>: " .. table.concat(Q.Languages, ", "))
            return
        end
        local missing = {}
        for source in pairs(Q.Translations.ru) do
            if not texts[source] then
                missing[#missing + 1] = source
            end
        end
        table.sort(missing)
        for _, source in ipairs(missing) do
            MsgN("    [" .. string.format("%q", source) .. "] = \"\",")
        end
        MsgN("[Talksmith Quests] " .. code .. ": texts without a translation: " .. #missing)
    end)
else
    function Q.Localize(tbl)
        return tbl
    end
    if SERVER then
        util.AddNetworkString("tsq_say")
        -- Chat line in the language of the player who reads it.
        function Q.Tell(ply, text)
            net.Start("tsq_say")
            net.WriteString(string.sub(text, 1, 2000))
            net.Send(ply)
        end
    end
end

function Q.Language()
    return active
end

function Q.L(source, ...)
    local text = Q.Translations[active][source] or source
    local count = select("#", ...)
    if count == 0 then
        return text
    end
    local values = { ... }
    for index = 1, count do
        -- Numbers stay numbers for %d and %.1f; the rest behaves like "..".
        if not isnumber(values[index]) then
            values[index] = tostring(values[index])
        end
    end
    return string.format(text, unpack(values, 1, count))
end

-- Sentences built on the server: "Go to the NPC: Ivan" is matched with the
-- template "Go to the NPC: %s". The most specific template wins.
local function buildTemplates(texts)
    local list = {}
    for source, text in pairs(texts) do
        -- Placeholders first, then the rest is escaped as plain text.
        local pattern, count = string.gsub(source, PLACEHOLDER, "\1")
        if count > 0 then
            local quoted, index = {}, 0
            for before in string.gmatch(pattern, "([^\1]*)\1") do
                index = index + 1
                -- Quoted parts are names given by authors: never translated.
                -- Names of fields and actions belong to the addon: translated.
                quoted[index] = string.sub(before, -1) == "\"" and before ~= "Field \"" and before ~= "There is no \""
            end
            pattern = string.gsub(pattern, "%%%%", "%%")
            pattern = string.gsub(pattern, "[%^%$%(%)%.%[%]%*%+%-%?%%]", "%%%0")
            pattern = string.gsub(pattern, "\1", "(.-)")
            local shown = string.gsub(text, "%%%.?%d*[df]", "%%s")
            list[#list + 1] = { pattern = "^" .. pattern .. "$", source = source, text = shown, quoted = quoted, weight = #pattern - count * 4 }
        end
    end
    table.sort(list, function(a, b)
        if a.weight ~= b.weight then
            return a.weight > b.weight
        end
        return a.source < b.source
    end)
    return list
end

local function translate(language, text, depth)
    local texts = Q.Translations[language]
    if texts[text] then
        return texts[text]
    end
    if not string.find(text, "%a") then
        return text
    end
    if not templates[language] then
        templates[language] = buildTemplates(texts)
    end
    for _, template in ipairs(templates[language]) do
        local captures = { string.match(text, template.pattern) }
        if captures[1] then
            for index, value in ipairs(captures) do
                if not template.quoted[index] and depth < 4 then
                    captures[index] = translate(language, value, depth + 1)
                end
            end
            return string.format(template.text, unpack(captures))
        end
    end
    return text
end
function Q.T(text)
    if active == "en" or not isstring(text) or text == "" then
        return text
    end
    if not cache[text] then
        if cached > 500 then
            cache, cached = {}, 0
        end
        cache[text] = translate(active, text, 0)
        cached = cached + 1
    end
    return cache[text]
end

-- Server text for one player, in the language of that player's client.
function Q.TextFor(ply, text)
    local language = IsValid(ply) and ply.GetInfo and ply:GetInfo("talksmith_quests_language_active") or "en"
    if language == "en" or not Q.Translations[language] then
        return text
    end
    return translate(language, text, 0)
end

-- Default texts that are saved with an NPC, a board or a quest: stored in English,
-- shown in the language of each player. Texts typed by an author stay as is.
local stored = { "Quest NPC", "Quest board", "Quests for everyone", "Complete the goal and take the reward." }
function Q.IsStoredText(text)
    return Q.InList(text, stored)
end
function Q.StoredText(text)
    for _, source in ipairs(stored) do
        for _, texts in pairs(Q.Translations) do
            if texts[source] == text then
                return source
            end
        end
    end
    return text
end
