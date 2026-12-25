# Developer guide

**English** | [Русский](developer-guide.ru.md) | [Back to README](../README.md)

How to connect your own code to Talksmith Quests 0.3.0, and how the addon stores and runs quests. Quest authors do not need this page.

- [Overview](#overview)
- [Events from code](#events-from-code)
- [Custom economy](#custom-economy)
- [Hooks](#hooks)
- [Custom actions, rewards, and conditions](#custom-actions-rewards-and-conditions)
- [Custom goals](#custom-goals)
- [Reading and starting quests](#reading-and-starting-quests)
- [Talksmith Dialogue integration](#talksmith-dialogue-integration)
- [Quest document](#quest-document)
- [Storage](#storage)
- [Adding a language](#adding-a-language)
- [Studio host](#studio-host)
- [Checking in the game](#checking-in-the-game)

## Overview

The global table is `TalksmithQuests`. The version is in `TalksmithQuests.API.Version`, and the document format is in `TalksmithQuests.Schema` (2).

```text
lua/autorun/talksmith_quests_init.lua   loads everything
lua/talksmith_quests/core/              shared: schema, validation, actions, languages
lua/talksmith_quests/server/            storage, runtime, network, Helix, Dialogue bridge
lua/talksmith_quests/client/            Studio, journal, HUD, effects
lua/talksmith_quests/studio/            window shared with Talksmith Dialogue
lua/talksmith_quests/languages/         added languages
lua/entities/                           quest NPC, quest board, quest item
```

Put your code in your own addon, so that updating Talksmith Quests does not remove it. The addon loads from `autorun`, so wait for it:

```lua
hook.Add("Initialize", "MyAddon.Quests", function()
    if not TalksmithQuests then return end
    -- register your extensions here
end)
```

## Events from code

The simplest way to connect an addon is the **Event** goal. Give it an ID in Studio, for example `door_opened`, and report the event on the server:

```lua
TalksmithQuests.Event(ply, "door_opened")
TalksmithQuests.Event(ply, "door_opened", "quest_id") -- only for this quest
```

It returns `true` if at least one goal was counted. The same through a hook, without depending on the addon being installed:

```lua
hook.Run("TalksmithQuests.TriggerEvent", ply, "door_opened")
```

For testing, use the console command `talksmith_quest_event door_opened`. It needs the `test` right.

## Custom economy

DarkRP and Helix money works by itself. For another economy add these server hooks. They are asked first:

```lua
hook.Add("TalksmithQuests.GetMoney", "MyEconomy", function(ply)
    return ply:GetMyMoney()
end)

hook.Add("TalksmithQuests.GiveMoney", "MyEconomy", function(ply, amount, run)
    ply:AddMyMoney(amount)
    return true
end)

hook.Add("TalksmithQuests.TakeMoney", "MyEconomy", function(ply, amount, run)
    if ply:GetMyMoney() < amount then return false end
    ply:AddMyMoney(-amount)
    return true
end)
```

`GiveMoney` alone is enough for money rewards. Taking money and handing it over need all three.

## Hooks

| Hook | Side | Arguments | Purpose |
| --- | --- | --- | --- |
| `TalksmithQuests.Permission` | Server | `ply, right` | Return `true` or `false` to decide the access yourself. Rights: `edit`, `publish`, `test`, `placements` |
| `TalksmithQuests.Finished` | Server | `ply, runID, status` | A run has ended: `completed`, `failed`, `abandoned`, `cancelled`, or `expired` |
| `TalksmithQuests.TriggerEvent` | Server | `ply, event, questID` | Run it to count an **Event** goal |
| `TalksmithQuests.GetMoney`, `GiveMoney`, `TakeMoney` | Server | see above | Custom economy |
| `TalksmithQuests.StyleChanged` | Client | `style` | The server style has changed |
| `TalksmithQuests.LanguageChanged` | Client | `code` | The interface language has changed |

## Custom actions, rewards, and conditions

Register a provider on both the server and the client. `run` is called only on the server.

```lua
TalksmithQuests.RegisterProvider("action", "my_chat", {
    validate = function(params)
        return isstring(params.text) and #params.text <= 128
    end,
    run = function(ply, run, params, effectID)
        ply:ChatPrint(params.text)
        return true
    end,
})
```

The kinds are `action`, `reward`, and `condition`. A condition's `run(ply, run, params)` returns `true` or `false`. An ID uses lowercase Latin letters, digits, `_`, and `-`.

In Studio the action is listed under **Other** by its ID. To give it a form, describe the parameters on both sides:

```lua
TalksmithQuests.FeatureActions.my_chat = {
    title = "Chat message",
    fields = {
        text = { label = "Text", type = "string", default = "Hello!", max = 128 },
    },
}
```

Field types are `string`, `number`, and `boolean`; numbers can have `min` and `max`.

`validate` is called with data from the editor, so check every parameter in it. A failed action does not repeat by itself.

## Custom goals

Register a goal on both the server and the client. It appears in the list of goal types in Studio, together with its parameters.

```lua
TalksmithQuests.Objectives.Register("open_crate", {
    title = "Open a crate",
    event = "crate_opened",
    params = {
        crate = { label = "Crate", type = "string", default = "red", max = 32 },
    },
    match = function(params, payload, ply, questID, runID)
        return payload.crate == params.crate
    end,
})
```

Then report progress on the server:

```lua
TalksmithQuests.Runtime.Emit(ply, "crate_opened", { crate = "red", key = "crate_" .. ent:EntIndex() })
```

`key` identifies one occurrence, so the same one is not counted twice. Never pass a progress value received from a client. If you do not need your own parameters, the **Event** goal is simpler.

## Reading and starting quests

Server only:

```lua
local Q = TalksmithQuests

local definition = Q.Store.Published["quest_id"]              -- published quest or nil
local available, reason = Q.Runtime.Available(ply, definition) -- can the player take it
local ok, why = Q.Runtime.Start(ply, "quest_id")               -- take it with the normal checks
local run = Q.Progress.GetRecord(ply, "quest_id")              -- current run or nil
```

Treat the returned tables as read-only: change progress through goals and events. These internal functions may change in later versions.

## Talksmith Dialogue integration

The integration uses public hooks and the integration registry of Dialogue, and turns on by itself. Dialogue files are not changed. All other quest features work without Dialogue.

### NPC references

The fields for the giver, the hand-in NPC, and goal NPCs accept either a quest NPC ID (`giver1`) or a Dialogue Actor: `dialogue:<ID of the Actor's usual dialogue>`. In Studio both are chosen from a list or with the crosshair.

### From a quest to a dialogue

- The `talk` goal counts when the conversation with the Actor ends normally. With its own dialogue set, the Actor opens that dialogue for this step. With `confirm`, only the `quest.confirm` action counts it.
- The `dialogue` goal counts the chosen response in the chosen line.
- If the hand-in NPC is an Actor, a ready quest is handed in when the conversation with it ends. It can be narrowed down to one dialogue, line, and response.

### From a dialogue to a quest

| Action | Parameters | Result |
| --- | --- | --- |
| `quest.start` | `quest` | Gives the quest if it is available to the player |
| `quest.confirm` | `quest`, `objective` (optional) | Counts a goal; without an ID, the conversation with this Actor |
| `quest.emit_event` | `event`, `quest` (optional) | Counts **Event** goals |
| `quest.turn_in` | `quest` | Hands in a ready quest |
| `quest.fail` | `quest` | Fails the quest |
| `quest.offers` | none | Closes the conversation and opens this NPC's journal |

The Dialogue action `core.emit_event` also counts **Event** goals.

| Condition | True when |
| --- | --- |
| `quest.can_start` | The player can take the quest |
| `quest.not_started` | The quest is not active and was never completed |
| `quest.active` | The quest is in progress |
| `quest.can_turn_in` | The quest is ready to hand in |
| `quest.completed` | The quest was completed, not counting test runs |
| `quest.objective` | The goal with the given ID is active now |

| Variable | Text |
| --- | --- |
| `{quest.title:ID}` | Quest title |
| `{quest.status:ID}` | State |
| `{quest.goal:ID}` | Current goal with progress |
| `{quest.time:ID}` | Time left |

## Quest document

Studio shows a quest as a list of steps. In JSON it is a graph of nodes:

```text
Start → Stage → Stage → Reward → Success
```

| Field | Contents |
| --- | --- |
| `schema`, `id` | Format version and quest ID |
| `meta` | Title, description, author, revision |
| `settings` | Map, giver and hand-in, repeats, limits, behavior, access conditions |
| `start` | ID of the first node |
| `nodes` | Nodes by ID: type, goals, events, and `edges` to other nodes |

Node types: `Start`, `Stage`, `Condition`, `Choice`, `Wait`, `Dialogue`, `Action`, `Reward`, `Success`, `Fail`, `Comment`, `Group`. Studio creates linear quests with branches set on the steps. A document with a hand-made graph is kept, but only its basic settings can be edited there.

A complete small quest is in [`first_steps.json`](../data_static/talksmith_quests/examples/first_steps.json).

Limits: 48 KB per document, 256 quests, 32 created objects per run, 256 transitions in a row. By default a player can have 5 active quests; this is changed in **Settings → Limits**.

## Storage

Everything is in `garrysmod/data/talksmith/quests/v2/`:

| Path | Contents |
| --- | --- |
| `drafts/<id>.json` | Editable draft with its revision |
| `published/<id>.json` | Current published version |
| `published/<id>/<revision>.json` | Published snapshots |
| `deleted/<id>_<time>.json` | Quests deleted in Studio |
| `players/<SteamID64>.json` | Active runs and history |
| `players/<SteamID64>_helix<character>.json` | The same for a Helix character |
| `maps/<map>.json` | Quest NPCs and boards |
| `access.json` | Access groups, limits, disabled actions |
| `style.json` | Colors, HUD, notifications, sounds |

- A run keeps a snapshot of its quest, so publishing a new version does not break it.
- A write is read back and compared. The previous copy stays next to the file as `.bak.txt`.
- A damaged file is not silently overwritten.
- Before external effects such as money, a `pending` mark is saved, then `done` or `failed`. After a crash in between, the effect is not repeated: a missing reward is safer than a double one. Such a case is reported as `effect_requires_review`.

To restore a backup, stop the server first.

## Adding a language

1. Copy [`_example.lua`](../lua/talksmith_quests/languages/_example.lua) and name it after the language, for example `de.lua`.
2. Set the code and the name in `AddLanguage`.
3. Take the list of texts from [`sh_i18n.lua`](../lua/talksmith_quests/core/sh_i18n.lua) and translate the right side. Keep `%s`, `%d`, and `%.1f` in the same order.
4. Restart the map. The language appears in **Settings**.

The file can also be in your own addon, in the same `lua/talksmith_quests/languages/` folder. Untranslated texts are shown in English, and `talksmith_quests_language_missing de` lists them.

In the addon's own code write texts as `Q.L("Step %s", number)` and add the Russian translation to `sh_i18n.lua`. A test reports missing ones.

## Studio host

Talksmith Quests and Talksmith Dialogue share one window through `TalksmithStudio`, contract 1. Another addon can add a tab on the client:

```lua
TalksmithStudio.Register("my_tool", {
    contract = 1,
    title = "My tool",
    allowed = function() return LocalPlayer():IsSuperAdmin() end,
    mount = function(parent) return vgui.Create("DPanel", parent) end,
})
TalksmithStudio.Open("my_tool")
```

`allowed` only stops the tab from opening. Check the rights on the server as well.

## Checking in the game

The checklist for the real game is in [manual-qa.ru.md](manual-qa.ru.md) (in Russian).
