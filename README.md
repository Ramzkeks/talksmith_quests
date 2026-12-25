# Talksmith Quests

**English** | [Русский](README.ru.md)

**[Goals and actions](docs/features.en.md)** · **[Developer guide](docs/developer-guide.en.md)** · **[Talksmith Dialogue](https://github.com/Ramzkeks/talksmith_dialogue)**

### Visual quest editor for Garry's Mod

Build quests with steps, branches, enemies, vehicles, and rewards right in the game, without writing Lua code.

![Garry's Mod](https://img.shields.io/badge/Garry's%20Mod-Addon-4B69FF?style=flat-square)
![Talksmith Quests Studio](https://img.shields.io/badge/Visual-Talksmith%20Quests%20Studio-35B8C5?style=flat-square)
![Languages](https://img.shields.io/badge/Interface-English%20%7C%20Russian-E7A93B?style=flat-square)
![Version](https://img.shields.io/badge/Version-0.3.0-1F252B?style=flat-square)
[![MIT License](https://img.shields.io/badge/License-MIT-1F252B?style=flat-square)](LICENSE)

---

<p align="center">
  <a href="docs/images/fight.jpg"><img src="docs/images/fight.jpg" alt="A fight goal: the player and two enemies in an alley" width="100%"></a>
</p>

## What is Talksmith Quests?

Talksmith Quests is a complete quest system for Garry's Mod servers: an in-game editor for authors, and a journal, HUD tracker, and world markers for players.

A single quest can combine:

- steps with one or several goals at once;
- 17 goal types, from talking to an NPC to escorting, defending, and PvP;
- 36 actions: spawn NPCs and vehicles, move the camera, play music, teleport the player, and more;
- branches: by condition, at random, or to a chosen step;
- rewards: health, armor, weapons, ammo, money, Helix items, and server commands;
- access rules: earlier quests, jobs, factions, cooldowns, and time limits;
- quest NPCs and quest boards placed on the map.

The addon works on its own. **Sandbox, DarkRP, and Helix** are supported out of the box, and with [Talksmith Dialogue](https://github.com/Ramzkeks/talksmith_dialogue) installed, quests and dialogues can refer to each other.

## Contents

- [Main features](#main-features)
- [How a quest is made](#how-a-quest-is-made)
- [Talksmith Quests Studio](#talksmith-quests-studio)
- [What players see](#what-players-see)
- [Goals, actions, and branches](#goals-actions-and-branches)
- [Game modes](#game-modes)
- [Talksmith Dialogue integration](#talksmith-dialogue-integration)
- [Quick start](#quick-start)
- [Installation](#installation)
- [Commands](#commands)
- [Permissions and security](#permissions-and-security)
- [Saved data](#saved-data)
- [Languages](#languages)
- [Known limits](#known-limits)
- [Frequently asked questions](#frequently-asked-questions)
- [License](#license)

## Main features

| Feature | What it provides |
| --- | --- |
| In-game editor | Create, check, test, and publish quests without leaving the server |
| Step-based goals | Several goals in one step: all of them, any of them, or a set number |
| Points on the map | Pick places with your crosshair or your own position instead of typing coordinates |
| Quest objects | Spawned NPCs, props, and vehicles belong to one player's quest and are removed when it ends |
| Safe test run | Play your draft yourself before publishing; quest rewards are not granted |
| Ready-made examples | Patrol, supply run, two waves, defense, daily quest, and an NPC job |
| Journal and HUD | Available, active, and finished quests, a tracker, markers, and notifications with sounds |
| Server style | Colors, HUD side and size, notifications, and sounds for all players |
| Several editors | A save or publish made from an outdated copy never silently overwrites newer work |
| Separate permissions | Editing, publishing, testing, and NPC placement are allowed separately |

## How a quest is made

1. Create a quest and choose its first goal.
2. Add steps and goals.
3. Add actions: who appears, what happens, and when.
4. Choose the reward.
5. Decide where the quest is taken: the journal, an NPC, or a quest board.
6. Check it and play a test run.
7. Publish it for the players.

```text
The player takes a quest
          ↓
A step starts and its actions run
          ↓
The player completes the goals
          ↓
Next step, branch, or finish
          ↓
The reward is granted once
```

## Talksmith Quests Studio

### Quest list

All quests are on the left, with search and categories. Click to open one; the `⋯` button or a right-click offers copy, export, and delete.

### Quest tabs

| Tab | What is configured |
| --- | --- |
| Main | Title, description, map, where the quest is taken and handed in, repeats, time limit, behavior on death or disconnect, access conditions |
| Goals | Steps from top to bottom, their goals, actions, time limits, and what comes next |
| Rewards | What the player receives on completion |
| World and NPCs | Quest NPCs and boards: name, model, animations, interaction distance |

### Checking and publishing

- **Check** lists the problems; click one to go to the right place.
- **Test** runs the current draft for you only.
- **Publish** saves the draft and opens the quest to players.

Players who have already taken a quest finish the version they started with.

### Drafts and conflicts

A new quest is saved as a server draft right away. Unsaved changes are also kept on your computer every 15 seconds. If another editor changed or deleted the same quest, Studio shows a window where you choose which version to keep.

### Shortcuts

| Key | Action |
| --- | --- |
| `Ctrl+S` | Save |
| `Ctrl+Z` / `Ctrl+Y` | Undo / redo |
| `F1` | Tutorial |
| `F3` | Minimize the window to see the game, and bring it back |

## What players see

- **Journal**: available and active quests, and the last 100 results.
- **HUD tracker**: the current goals with progress and time left.
- **World markers**: NPCs to talk to, targets, items, and areas.
- **Notifications and sounds** for a new quest, an update, completion, and failure.
- **Quest NPCs and boards**: press `E` to open their quests.

Every player can turn markers and notifications off, and change the HUD size, the volume, and the language.

<p align="center">
  <a href="docs/images/quest-giver.jpg"><img src="docs/images/quest-giver.jpg" alt="A quest NPC with a name and a quest marker" width="49%"></a>
  <a href="docs/images/quest-offer.jpg"><img src="docs/images/quest-offer.jpg" alt="The journal with a quest offer and its reward" width="49%"></a>
</p>

<p align="center">
  <a href="docs/images/drive.jpg"><img src="docs/images/drive.jpg" alt="A marker shows the way to the warehouse" width="49%"></a>
  <a href="docs/images/collect.jpg"><img src="docs/images/collect.jpg" alt="Collecting packages in the warehouse" width="49%"></a>
</p>

<p align="center">
  <a href="docs/images/quest-board.jpg"><img src="docs/images/quest-board.jpg" alt="A quest board in the police station" width="49%"></a>
  <a href="docs/images/escort.jpg"><img src="docs/images/escort.jpg" alt="Escorting a witness to the hotel" width="49%"></a>
</p>

<p align="center">
  <a href="docs/images/quest-completed.jpg"><img src="docs/images/quest-completed.jpg" alt="The quest completed notification with the reward" width="100%"></a>
</p>

The screenshots were taken on the RP_SouthSide map. The map, the car, and the character models are not part of the addon.

## Goals, actions, and branches

| Group | Goals |
| --- | --- |
| Talking | Talk to an NPC, choose an answer in a dialogue, hand over items or money |
| Places | Reach a point, enter an area, leave it, stay inside it |
| Combat | Kill NPCs, kill players, destroy objects, protect an NPC |
| World | Collect items, use an object, get into a vehicle, escort an NPC |
| Other | Wait, or receive an event from a dialogue, another quest, or Lua |

Actions run when a step starts, progresses, completes, ends, fails, or is cancelled.

After a step, the quest can continue in order, jump to a chosen step, pick a weighted random step, branch by a condition, or finish early.

The full list with parameters and worked examples is in **[Goals and actions](docs/features.en.md)**.

## Game modes

The game mode is detected automatically.

| | Sandbox | DarkRP | Helix |
| --- | --- | --- | --- |
| Goals, actions, and rewards | Yes | Yes | Yes |
| Money | Through hooks | Yes | Yes, character money |
| Inventory items | No | No | Yes |
| Who can take a quest | Teams | Jobs | Factions and classes |
| Whose progress is saved | Player | Player | Character |

On Helix every character has their own quests and history. Switching characters works like leaving the server: the quest continues when the character returns.

A custom economy can be connected with [three server hooks](docs/developer-guide.en.md#custom-economy).

## Talksmith Dialogue integration

[Talksmith Dialogue](https://github.com/Ramzkeks/talksmith_dialogue) is optional. When both addons are installed, the integration turns on by itself:

- a Dialogue Actor can give a quest, accept it, or be the target of a goal;
- a dialogue response can start a quest, count a goal, hand the quest in, or fail it;
- responses can be shown depending on the quest state;
- lines can contain live quest data, for example `{quest.goal:ID}`;
- both editors share one Studio window.

See [the integration reference](docs/developer-guide.en.md#talksmith-dialogue-integration) for the full list.

## Quick start

### 1. Open Studio

Join the server as `superadmin` and use any of these:

- **Spawnmenu → Utilities → Talksmith Quests → Talksmith Quests Studio**;
- `talksmith_quest_editor` in the client console.

The tutorial opens on the first visit.

### 2. Create a quest

Press **Create**, type a title, and choose the first goal. The quest uses the current map.

### 3. Set up the goal and the reward

Open the step on the **Goals** tab, then add a reward on the **Rewards** tab.

### 4. Test it

Press **Test** and play the quest. Quest rewards are not granted in a test, but step actions do run: NPCs appear, and weapons can be given or taken.

### 5. Publish it

Press **Publish**. Players will see the quest in `talksmith_quests`.

> For a quick introduction, open **Examples**: an example becomes your own draft, with its points placed around you.

## Installation

### From GitHub

Clone or unpack the repository into the addons folder:

```text
cd garrysmod/addons
git clone https://github.com/Ramzkeks/talksmith_quests.git
```

The result must contain:

```text
garrysmod/addons/talksmith_quests/lua/autorun/talksmith_quests_init.lua
```

Restart the server completely. No database or third-party library is required. Fonts, icons, and sounds are sent to clients by the addon; on a dedicated server, set up FastDL or allow downloads.

### Updating

Replace the addon folder and restart the server. Quests and progress are stored separately in `garrysmod/data`, so they are kept.

## Commands

| Command | Purpose |
| --- | --- |
| `talksmith_quest_editor` | Open Studio |
| `talksmith_quests` | Open the journal |
| `talksmith_quests_language en` / `ru` | Interface language |
| `talksmith_quest_hud 0/1` | HUD tracker |
| `talksmith_quest_hud_scale 70–150` | HUD size, % |
| `talksmith_quest_markers 0/1` | World markers |
| `talksmith_quest_marker_limit 0–12` | How many large markers with distance to show |
| `talksmith_quest_banner 0/1` | Large notifications |
| `talksmith_quest_sound_volume 0–100` | Quest sound volume |
| `talksmith_quest_banner_test` | Show sample notifications and sounds |
| `talksmith_quest_event <ID>` | Count an **Event** goal, for testing; from the server console add a SteamID64 or a name |

The main player options are also in **Studio → Settings**.

## Permissions and security

- goals, distances, items, and time are checked by the server;
- the client only asks to take, hand in, or abandon a quest and never reports its own progress;
- quests are validated before they are published;
- rewards are recorded before they are granted, so they are not granted twice;
- spawned objects belong to one quest run, and cleanup does not touch anything else;
- saved files are verified after writing, and the previous copy is kept.

`superadmin` has full access. Under **Settings → Access rights** other groups can be allowed to:

| Right | Allows |
| --- | --- |
| `edit` | Create and change drafts |
| `publish` | Publish quests |
| `test` | Run test quests |
| `placements` | Place quest NPCs and boards |

Quests with the **Server command** action or reward can be saved, published, and tested only by `superadmin`. The server owner can also turn off any built-in action.

## Saved data

Everything is stored in `garrysmod/data/talksmith/quests/v2/`: drafts, published versions, player progress, NPC placement, access rights, and style. Back up this folder before large changes.

A deleted quest is moved to the `deleted` folder and can be restored by hand. Quests can be moved between servers with JSON export and import. An imported quest opens as a draft.

## Languages

English and Russian are included. Every player chooses their own language, and it changes without reconnecting. Until then, the language chosen in Talksmith Dialogue is used, or English.

To add a language, copy [`_example.lua`](lua/talksmith_quests/languages/_example.lua) and translate the texts. See [the guide](docs/developer-guide.en.md#adding-a-language).

## Known limits

- Progress is personal. There is no shared progress for a group yet.
- NPC movement needs AI nodes or a navmesh on the map.
- Areas are spherical.
- After reconnecting, spawned NPCs and vehicles return with their initial health and position.
- There are no special adapters for simfphys, LFS, or LVS vehicles.

Version 0.3.0 was checked in the game on Sandbox, DarkRP, and Helix, with and without Talksmith Dialogue, and with three clients and two editors at once on one local server. It has not yet been tested on a large public server. Bug reports are welcome.

## Frequently asked questions

### Do I need to program to make a quest?

No. Goals, actions, branches, rewards, and NPCs are all configured in Studio.

### Is Talksmith Dialogue required?

No. Only goals that refer to a dialogue need it.

### Is DarkRP or Helix required?

No. They add money, items, jobs, and factions.

### Can several players do the same quest at once?

Yes. Each player has their own progress, NPCs, and items.

### What happens when a player disconnects or the map changes?

By default the quest is paused and continues when the player returns. On another map it waits, and the journal shows which map is needed.

### Can players change published quests?

No. Ordinary players cannot open Studio or receive quest drafts.

### How should I report a problem?

Open an [issue](https://github.com/Ramzkeks/talksmith_quests/issues) with reproduction steps, console or server errors, the map, and the game mode. If the problem affects one quest, attach its exported JSON.

## License

Talksmith Quests is open source under the [MIT License](LICENSE). You can use, modify, and redistribute it, including commercially, subject to the license terms.

Bundled third-party files keep their own licenses:

- Manrope fonts: [SIL Open Font License 1.1](licenses/OFL.txt);
- Phosphor icons: [MIT License](licenses/PHOSPHOR_LICENSE.txt).
