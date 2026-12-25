local Q = TalksmithQuests
local E = Q.Editor

-- Optional link with Talksmith Dialogue on the client. Without that addon
-- nothing here runs, and the quest editor simply has no "Open dialogue" button.
local function dialogueEditor()
    local editor = Talksmith and Talksmith.Editor
    return editor and editor.RequestOpen and editor.RequestDocuments and editor or nil
end

function E.CanOpenDialogue()
    return dialogueEditor() ~= nil
end

function E.OpenDialogue(id)
    local editor = dialogueEditor()
    if not editor then
        return
    end
    -- The quest window steps aside; F3 brings it back.
    E.SetPeek(true)
    if IsValid(editor.Frame) then
        -- It may hold unsaved work, so the author picks the dialogue there.
        editor.Frame:MakePopup()
        return
    end
    editor.RequestOpen()
    -- Dialogue answers one request in half a second, and its window asks for
    -- the list first: repeat until the dialogue is there.
    local tries = 0
    timer.Create("TalksmithQuests.OpenDialogue", 0.6, 9, function()
        tries = tries + 1
        if IsValid(editor.Frame) then
            if editor.Document then
                timer.Remove("TalksmithQuests.OpenDialogue")
            else
                editor.RequestDocuments(id)
            end
        elseif tries == 9 then
            notification.AddLegacy(Q.L("The dialogue editor did not open: check your rights in Talksmith Dialogue"), NOTIFY_ERROR, 5)
        end
    end)
end

-- Names of the quest actions and conditions inside Dialogue Studio come from
-- the server in one language; show them in the author's.
local function link()
    local localization = Talksmith and Talksmith.Localization
    if not localization or localization.TalksmithQuests then
        return
    end
    localization.TalksmithQuests = true
    local function catalogEntry(id)
        local catalog = Talksmith.Editor and Talksmith.Editor.Catalog
        return catalog and (catalog.actions and catalog.actions[id] or catalog.conditions and catalog.conditions[id])
    end
    local referenceText = localization.ReferenceTextFor
    function localization.ReferenceTextFor(id, kind, field, ...)
        local entry = isstring(id) and string.sub(id, 1, 6) == "quest." and catalogEntry(id)
        if entry and isstring(entry[field]) then
            for _, rule in pairs(istable(entry.params) and entry.params or {}) do
                for _, option in ipairs(istable(rule) and istable(rule.options) and rule.options or {}) do
                    if istable(option) and isstring(option.label) then
                        option.TSQLabel = option.TSQLabel or option.label
                        option.label = Q.T(option.TSQLabel)
                    end
                end
            end
            return Q.T(entry[field])
        end
        if referenceText then
            return referenceText(id, kind, field, ...)
        end
    end
    local parameter = localization.ReferenceParameter
    if parameter then
        function localization.ReferenceParameter(key, fallback, integration, ...)
            if integration == "quest" and isstring(fallback) then
                return Q.T(fallback)
            end
            return parameter(key, fallback, integration, ...)
        end
    end
end
link()
hook.Add("InitPostEntity", "TalksmithQuests.DialogueNames", link)
