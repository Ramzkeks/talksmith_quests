# Talksmith Quests

**English** | [Русский](README.ru.md)

**[Steam Workshop](https://steamcommunity.com/sharedfiles/filedetails/?id=3863252702)** · **[Documentation](https://ramzkeks.github.io/talksmith-docs/quests)** · **[Quick start](https://ramzkeks.github.io/talksmith-docs/quests/getting-started/quick-start)** · **[Talksmith Dialogue](https://github.com/Ramzkeks/talksmith_dialogue)**

### Advanced quest system for Garry's Mod

Build quests with steps, branches, enemies, vehicles, and rewards right in the game, without writing Lua code.

![Garry's Mod](https://img.shields.io/badge/Garry's%20Mod-Addon-4B69FF?style=flat-square)
![Talksmith Quests Studio](https://img.shields.io/badge/Visual-Talksmith%20Quests%20Studio-35B8C5?style=flat-square)
![Languages](https://img.shields.io/badge/Interface-English%20%7C%20Russian-E7A93B?style=flat-square)
![Version](https://img.shields.io/badge/Version-0.3.0-1F252B?style=flat-square)
[![MIT License](https://img.shields.io/badge/License-MIT-1F252B?style=flat-square)](licenses/LICENSE)

---

<p align="center">
  <a href="screenshots/fight.jpg"><img src="screenshots/fight.jpg" alt="A fight goal: the player and two enemies in an alley" width="100%"></a>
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

The addon works on its own. **Sandbox, DarkRP, and Helix** are supported out of the box (in Sandbox, money comes from nMoney2), and with [Talksmith Dialogue](https://github.com/Ramzkeks/talksmith_dialogue) installed, quests and dialogues can refer to each other.

## Screenshots

<p align="center">
  <a href="screenshots/quest-giver.jpg"><img src="screenshots/quest-giver.jpg" alt="A quest NPC with a name and a quest marker" width="49%"></a>
  <a href="screenshots/quest-offer.jpg"><img src="screenshots/quest-offer.jpg" alt="The journal with a quest offer and its reward" width="49%"></a>
</p>

<p align="center">
  <a href="screenshots/drive.jpg"><img src="screenshots/drive.jpg" alt="A marker shows the way to the warehouse" width="49%"></a>
  <a href="screenshots/collect.jpg"><img src="screenshots/collect.jpg" alt="Collecting packages in the warehouse" width="49%"></a>
</p>

<p align="center">
  <a href="screenshots/quest-board.jpg"><img src="screenshots/quest-board.jpg" alt="A quest board in the police station" width="49%"></a>
  <a href="screenshots/escort.jpg"><img src="screenshots/escort.jpg" alt="Escorting a witness to the hotel" width="49%"></a>
</p>

<p align="center">
  <a href="screenshots/quest-completed.jpg"><img src="screenshots/quest-completed.jpg" alt="The quest completed notification with the reward" width="100%"></a>
</p>

The screenshots were taken on the RP_SouthSide map. The map, the car, and the character models are not part of the addon.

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

## Installation

The easiest way is to subscribe on [Steam Workshop](https://steamcommunity.com/sharedfiles/filedetails/?id=3863252702). For a server, add the addon to its Workshop collection and restart the server completely.

Or install it manually: clone the repository into `garrysmod/addons` and restart the server.

```text
cd garrysmod/addons
git clone https://github.com/Ramzkeks/talksmith_quests.git
```

Join as `superadmin` and open **Spawnmenu → Utilities → Talksmith Quests → Talksmith Quests Studio**. The rest is in the [quick start](https://ramzkeks.github.io/talksmith-docs/quests/getting-started/quick-start).

## Documentation

The documentation is on the [Talksmith site](https://ramzkeks.github.io/talksmith-docs/quests), in English and Russian.

| Topic | Pages |
| --- | --- |
| Start | [Installation](https://ramzkeks.github.io/talksmith-docs/quests/getting-started/installation), [Quick start](https://ramzkeks.github.io/talksmith-docs/quests/getting-started/quick-start) |
| Editor | [Talksmith Quests Studio](https://ramzkeks.github.io/talksmith-docs/quests/studio) |
| Building a quest | [Goals](https://ramzkeks.github.io/talksmith-docs/quests/building/goals), [Actions](https://ramzkeks.github.io/talksmith-docs/quests/building/actions), [Worked examples](https://ramzkeks.github.io/talksmith-docs/quests/building/examples) |
| Integrations | [DarkRP and Helix](https://ramzkeks.github.io/talksmith-docs/quests/integrations/game-modes), [Talksmith Dialogue](https://ramzkeks.github.io/talksmith-docs/quests/integrations/dialogue) |
| Lua | [For developers](https://ramzkeks.github.io/talksmith-docs/quests/developers/overview) |
| Help | [Commands](https://ramzkeks.github.io/talksmith-docs/quests/reference/commands), [Permissions](https://ramzkeks.github.io/talksmith-docs/quests/reference/permissions), [Frequently asked questions](https://ramzkeks.github.io/talksmith-docs/quests/reference/faq) |

Found a problem? Open an [issue](https://github.com/Ramzkeks/talksmith_quests/issues) with reproduction steps, console or server errors, the map, and the game mode.

## License

Talksmith Quests is open source under the [MIT License](licenses/LICENSE). You can use, modify, and redistribute it, including commercially, subject to the license terms.

Bundled third-party files keep their own licenses:

- Manrope fonts: [SIL Open Font License 1.1](licenses/OFL.txt);
- Phosphor icons: [MIT License](licenses/PHOSPHOR_LICENSE.txt).
