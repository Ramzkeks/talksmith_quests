# Goals and actions

**English** | [Русский](features.ru.md) | [Back to README](../README.md)

Everything a quest can be built from in Talksmith Quests 0.3.0: 17 goals, 36 actions, rewards, branches, and conditions. The ID column is the name used in exported JSON and in code.

- [How the parts fit together](#how-the-parts-fit-together)
- [Goals](#goals)
- [Actions](#actions)
- [Rewards](#rewards)
- [Branches and conditions](#branches-and-conditions)
- [Access to a quest](#access-to-a-quest)
- [Worked examples](#worked-examples)
- [Cleanup and restoring](#cleanup-and-restoring)

## How the parts fit together

A quest is a list of **steps**. A step contains one or more **goals** and runs **actions** at chosen moments. After the last step the player gets the **rewards**.

**Tags** connect actions to goals. An action creates NPCs with the tag `bandits`, and the "Kill NPCs" goal counts NPCs with the tag `bandits`. A tag only works inside one player's run, so several players can do the same quest at once.

If a goal needs an object with a tag and no action creates it, **Check** reports it, and the goal page offers to add the action with one click.

## Goals

A step can require all goals, any of them, or a set number.

### Talking

| Goal | ID | How it works |
| --- | --- | --- |
| Talk to an NPC | `talk` | A quest NPC or a Talksmith Dialogue Actor. With an Actor, it counts when the conversation ends, or only through a dialogue action |
| Dialogue answer | `dialogue` | The player chooses a set response in a dialogue. An empty response means any |
| Hand over | `deliver` | Give collected quest items, money, or Helix inventory items to an NPC |

### Places

| Goal | ID | How it works |
| --- | --- | --- |
| Reach a point | `reach` | Be inside the area; being there from the start counts |
| Enter an area | `enter` | Cross the border from outside to inside |
| Leave an area | `leave` | Be inside first, then go out |
| Stay in an area | `stay` | Spend the set time inside. On leaving: reset the time, pause it, or fail |

An area is a sphere with a center and a radius. These goals can also require a vehicle: enter its tag, and the player has to arrive in it.

### Combat

| Goal | ID | How it works |
| --- | --- | --- |
| Kill NPCs | `kill` | NPC class or `*` for any, a tag, and "Count only this quest's NPCs" |
| Kill players | `kill_player` | Any player or one team. Suicides do not count |
| Destroy objects | `destroy` | Created objects with the tag and a durability above zero |
| Protect an NPC | `protect` | NPCs with the tag must survive for the set time. Losing one fails the step. Hostile NPCs with the same tag count as attackers |

A quest's own NPC counts for the owner of the quest even if another player or the world killed it.

### Items and the world

| Goal | ID | How it works |
| --- | --- | --- |
| Collect | `collect` | Picks up quest items placed on the map. Only the quest owner can take them; up to 32 |
| Use | `use` | Press `E` on an object of the set class. Holding the key counts once |
| Get into a vehicle | `vehicle` | Take a seat in the created vehicle. Losing it fails the step |
| Escort an NPC | `escort` | Bring all NPCs with the tag to the area. Losing one fails the step |

### Other

| Goal | ID | How it works |
| --- | --- | --- |
| Wait | `timer` | The set number of seconds since the step started |
| Event | `event` | An event with the same ID. Case and outer spaces are ignored |

An event can come from a dialogue, from the "Trigger a quest event" action, from Lua, from a hook, or from the console. See the [developer guide](developer-guide.en.md#events-from-code).

## Actions

Actions are on the right of the step page. Each one runs at a chosen moment: when the goal starts, on progress, on completion, on leaving, on failure, or on cancel.

### Objects and NPCs

| Action | ID | What is configured |
| --- | --- | --- |
| Create NPC | `spawn_npc` | Class, tag, count, spacing, place, model, weapon, health, attitude to the player, look, when to remove |
| Create entity | `spawn_entity` | A prop or a registered entity, tag, count, place, look, frozen physics, durability |
| Create vehicle | `spawn_vehicle` | A vehicle from the Sandbox list or a registered vehicle class, tag, place, look |
| Create object | `spawn` | The simple older form for basic classes, kept for existing quests |
| NPC movement | `move_npc` | Send a tagged group to a point, or make it follow the player |
| Change NPC attitude | `npc_relationship` | Hostile, friendly, or neutral |
| Remove objects by tag | `remove_entities` | Tag and delay |
| Remove vehicle | `remove_vehicle` | Tag and delay. Passengers get out first |
| Remove created objects | `cleanup` | Removes everything this run has created |

### The player

| Action | ID | What is configured |
| --- | --- | --- |
| Health / Armor | `health`, `armor` | Adds an amount, up to the maximum |
| Set health / Set armor | `set_health`, `set_armor` | Sets an exact value |
| Weapon / Remove weapon | `weapon`, `remove_weapon` | Weapon class |
| Ammo | `ammo` | Ammo type and amount |
| Take all weapons | `strip_weapons` | Can keep the loadout and return it when the quest ends in any way |
| Give back the kept weapons | `restore_weapons` | Returns weapons, magazines, spare ammo, and the active weapon |
| Move player | `teleport` | Place and view direction. The place must have room for a player |
| Respawn point | `respawn_point` | A temporary respawn point for this run |

### Money and items

| Action | ID | What is configured |
| --- | --- | --- |
| Money | `money` | DarkRP, Helix, or a custom economy |
| Take money | `take_money` | Takes what the player has if it is less than the amount |
| Give an item | `give_item` | Helix item and count. What does not fit drops nearby |
| Take an item | `take_item` | Helix item and count. Worn items and filled bags are not touched |

### Presentation

| Action | ID | What is configured |
| --- | --- | --- |
| Message | `notice` | Text for the player |
| Camera | `camera` | Start and end positions, angles, field of view, duration, skipping with Space |
| Stop camera | `stop_camera` | Ends the camera of this run |
| Music | `music` | A sound file or an HTTPS link, volume, repeat |
| Stop music | `stop_music` | Stops the music of this run |
| Show the player to other teams | `track_player` | Teams, caption, and duration. Only those teams receive the position |
| Remove the player's marker | `untrack_player` | Stops the tracking |

### Flow and server

| Action | ID | What is configured |
| --- | --- | --- |
| Add time | `add_time` | Extends the time limit |
| Change timer | `manage_time` | Quest or step timer: add, set, reset, or remove |
| Change quest variable | `set_variable` | Sets or adds a number. Each run has its own variables |
| Trigger a quest event | `quest_event` | Counts the player's "Event" goals, including those in another quest |
| Server command | `console_command` | Command name and separate arguments, with `{steamid64}` and `{userid}`. `superadmin` only |

## Rewards

Rewards are granted once, when the quest is completed: health, armor, a weapon, ammo, money, a Helix item, a message, or a server command. In a test run they are skipped.

By default the reward comes right after the last goal. Turn off **Give the reward right after the last goal** on the **Main** tab, and the player will hand the quest in through the journal or to the chosen NPC.

## Branches and conditions

The **What next** block of a step decides how the quest continues:

| Option | Result |
| --- | --- |
| Next in order | The step below |
| Go to a step | The chosen step |
| Random step | One of several, by weight. A weight of 3 is three times as likely as 1 |
| By a condition | Different steps for "yes" and "no" |
| Finish the quest | Straight to the reward |

| Condition | ID |
| --- | --- |
| Another quest is completed | `completed` |
| Player's team | `team` |
| Quest variable: equal, not equal, greater, less, at least, at most | `variable` |
| Has a weapon | `has_weapon` |
| Quest items collected | `has_item` |
| Has money | `has_money` |
| Has an inventory item (Helix) | `has_game_item` |
| Job, faction, or class | `job` |

A loop needs a visit limit on one of its steps. A quest with an endless loop, a missing target step, or invalid weights cannot be published.

## Access to a quest

Under **Main → Access conditions**:

- **Required quests** must be completed first;
- **Locking quests** close this quest once any of them is completed, which gives "either-or" storylines;
- jobs can be allowed or denied: DarkRP jobs, Helix factions and classes, or team names in other game modes.

The **Main** tab also sets repeats and the pause between them, the time limit, and what happens on death, disconnect, or a team change. A category groups quests in the journal.

## Worked examples

### Escort

1. Add the goal **Escort an NPC**: tag `guide`, and the destination area.
2. When the goal starts, add **Create NPC**: `npc_citizen`, tag `guide`, attitude **Friendly**, health 200, removed when the quest ends.
3. Leave **The NPC follows the player** on.

The player leads the NPC to the area. If the NPC dies, the step fails.

### Defense

1. Add the goal **Protect an NPC**: tag `medic`, 60 seconds.
2. When the goal starts, create a friendly NPC with the tag `medic`.
3. Add another **Create NPC** with a hostile class and the tag `raiders`.

### Drive

1. When the goal starts, add **Create vehicle**: Sandbox list, `Jeep`, tag `car`, removed when the quest ends.
2. Add the goal **Get into a vehicle**, tag `car`.
3. In the next step add **Reach a point** and enter `car` as the required vehicle.

### A story that remembers a choice

1. When an optional task is completed, add 1 to the variable `helped`.
2. In a later step choose **What next → By a condition** and compare `helped` with 1.
3. Pick a step for each result. The variable is kept after reconnecting.

## Cleanup and restoring

- A quest can have up to 32 created objects at once.
- An object is removed when its step ends or when the quest ends, as chosen in the action. The bodies of quest NPCs disappear after 20 seconds.
- If several players take one quest at the same moment, their NPCs and vehicles appear next to each other instead of in one spot.
- When a player leaves, the objects are removed and the timers are paused by default. When the player returns, the remaining objects appear again with their initial health and position.
- On another map the quest waits.
- Camera, music, tracking, and respawn points end together with the quest.
