# Duel Trainer

A private 1v1 vehicle-combat practice arena: same cars, same kit, a tiny city
block with a gas station in the middle, and fights to sharpen car positioning
and third-person gunfights. It's an original game, built only for two players' practice.

**Status:** groundwork done (data, combat rules, match flow, online lobby, menus).
Values are now calibrated from gameplay clips (see [docs/MEASUREMENTS.md](docs/MEASUREMENTS.md)).
Playable now: on-foot movement, the over-the-shoulder camera, and guns with damage,
armor, recoil, reloads, rounds and respawns, healing items, steel plates, smoke/gas grenades and cars (driving, drifting,
bail-out damage, ramming knockdowns, pushing, shooting drivers through windows),
on the gas-station city block (or the grey-box training yard; pick the map in the lobby).

## The map
One city block with a gas station in the middle, a two-lane road around it with
concrete medians, and a stadium wall as the boundary.
- **Shop:** shoot out the front windows and jump through over the low sill. Cars smash
  the glass but the sill stops them, and bollards block the door. Behind the shop
  floor are a storage room, an office, restrooms and a back door. Windows come back
  every round.
- **Pumps, palms, light poles, guard rails, medians:** solid. Cars can't move them.
- **Hedges** (the long boxy ones in the planters, by the canopy, behind the shop and on
  the medians): solid. They stop you, cars and bullets. Jump onto a car (hood ~0.9 m,
  roof ~1.4 m; jumping at it gives you a climb boost) to shoot over them.
- **Bushes** (round spiky mounds in 6 sizes, from one that hides you crouched up to one
  that swallows a whole rental with you standing next to it): the only plants you can
  walk into. Bullets pass through. Inside one you're hidden and so is your nameplate;
  on your own screen the bush fades away so you can see out (its shadow stays), and
  it comes back once you're ~3 m clear.
- **Cars:** the rental hatchback. Only the windshield, side windows and rear window
  can be shot through (they don't break). The body, the roof, the pillars and the
  wheels stop bullets, so a car is real cover.

## Sound indicators
Noises near you show as an icon on a ring around the crosshair, pointing where they come
from: top = ahead, bottom = behind. They are more solid the closer they are.
- **Footsteps:** heard within about 14 m walking, 24 m sprinting, 5 m crouch-walking and
  16 m landing a jump.
- **Car engines:** heard within 25 m at idle, up to 70 m at speed.
- Your own steps and your own car don't show.
- All distances are guesses for now; they're in `data/sounds.json`.

## Trying it alone
Host a duel, click **Ready**, then **Start solo (test)**. Press Esc for the pause menu.
Tick "Show FPS + speed" there to see your speed in m/s; the floor has 1 m squares,
with a brighter line every 5 m.

## Default controls (rebind in Settings)
| | |
|---|---|
| Shoot / reload | Left mouse / R |
| Primary / secondary weapon | 1 / 2 |
| Move / sprint | WASD / hold Shift |
| Crouch (toggle or hold, set in Settings) / jump | C / Space |
| Aim / first-person sights | Right mouse / B while aiming |
| Swap shoulder | X |
| Holster | Z |
| Pouch slots: use what's in that box (heal, plate, or grenade in hand; press again to put a grenade away) | 3 / 4 / 5 / 6 |
| Throw the grenade in hand | left mouse |
| Get in a car (at the driver door) / get out (hold) | E / hold E |
| Drive / handbrake | WASD / Space |
| Pause | Esc |
| Test: "I died" | F5 |

## Running it
1. Install **Godot 4.8** (standard version, not .NET): https://godotengine.org/download
2. In Godot's Project Manager, click **Import** and pick this folder's `project.godot`.
3. Press **F5** (Run).

## Playing together online
Both of you install **Tailscale** (free, https://tailscale.com/download) and sign in.
Then add your brother to your tailnet, or share your machine with him. This gives each PC a private
`100.x.y.z` address that works across the internet with no router setup.

- **Host:** click *Host a duel*.
- **Joiner:** type the host's Tailscale IP (Tailscale app → your PC's address) and click *Join*.
- Both click *Ready*. The host sets the match rules and clicks *Start match*.
- **Pick a side** in the lobby: click the open **Cop** or **Robber** seat. The host starts in
  the seat they used last time; whoever joins clicks the other one. Nobody can ready up without
  a seat.
- Against the AI, the AI takes whichever seat you leave open. Click its seat (*Swap sides*) to
  trade places.
- **AI loadout** (bot matches only): under the AI difficulty, pick which kit the AI uses
  (any of its side's five kits) or *Random kit each round*. It's remembered per side.

## Picking your equipment
Before every round both of you get the countdown (10 seconds by default) to gear up. When
the timer runs out you fight with what you've got selected, and it's kept for the next
round and the next match.

- **Cop:** a **Select equipment** screen with five police kits: Patrol Officer, Sergeant I,
  Sergeant II, Lieutenant I, Captain. Click a card or press 1-5. Card colour is the tier:
  green, purple, gold.
- **Robber:** a **Gear up** screen to build your own loadout. Click a slot on the left
  (primary, sidearm, vest, getaway car, or one of the 4 **pouch** boxes) and pick from the
  stash on the right; Mk buttons set the gun tier. The pouch boxes are numbered 3-6: those
  are their keys in a fight. Each takes any healing item, plate or grenade, so you can run e.g. two grenade types plus plates and one heal;
  +/- (or left/right click) sets the count. Totals per kind still follow the match limits
  (8 healing, 8 plates, 3 grenades by default).
  *Quick presets* (Street Thief ... Kingpin) fill everything in one click.
- The kits and presets live in `data/kits.json` if you want to change them.
- The match setting *Change loadout between rounds* off means you only choose before round 1.

## After the match
When someone wins, the VICTORY / DEFEAT banner shows for a few seconds, then both of you get a
**match summary**: the final score, a side-by-side table (kills, deaths, damage dealt and
taken, accuracy, headshots, longest kill, shots, healing, plates, grenades; the better number
is lime) and what happened each round (who won, with what gun, headshot or not, how far, how
long it took). The host clicks *Back to lobby* to go again.

## Time to kill
The match setting **Fire rate %** slows every gun down: it's 50% by default, so each gun fires
half as many bullets per second as its listed rpm (an AP Scalar does 500 rpm instead of 1000)
and fights last about twice as long. Damage per bullet is the real number. Set 100 for the
guns' full speed.

## Practising alone: the AI opponent
Click **Practice vs AI** on the main menu, or pick *AI opponent* in the lobby while you're
hosting and nobody has joined.

**How many:** pick 1 to 5 bots (next to the difficulty on the main menu or in the lobby).
They all sit on the other side, with the same difficulty and the same *AI loadout* choice.
- In Rounds mode a round ends when a whole side is down: you have to drop every bot,
  and they need to drop you once. Each round they all respawn.
- In Kills mode their kills add up toward the goal.
- No friendly fire: the bots' bullets and gas don't hurt each other.
- The scoreboard shows "3 × BOT (HARD)", with a dot for each bot still up. After the match
  the bots appear as one card, with their stats added up.
- The extra bots spawn fanned out beside their side's corner, each with its own car.
- With someone else in the lobby it's always a 1v1 duel, so bots are off.

Difficulties:

- **Easy:** slow to react, loose aim, hip-fires up close, runs and guns. No headshots,
  no grenades.
- **Normal:** a decent player (about as strong as the old Hard). Fights from cover with
  peeks, searches smartly, sneaks up with sights raised, retreats to heal, punishes your
  reloads and heals, smokes its retreat.
- **Hard:** quick reactions and flicks, tight tracking, strong recoil control, headshots
  once its aim settles. It chases you when you run hurt and gasses you out of hiding.
- **Expert:** the sharpest aim, and it drives. It chases you in its car and rams you when
  you're not looking its way, and rams your car if you're driving. If you spot it, get
  rammed, or shoot it up behind the wheel, it slows below 25 km/h, swings its door away
  from you and gets out (no bail-out damage) to fight from behind its car, smoking the
  exit if it has smoke.
- Hard and Expert fight from behind parked cars, and gas you when you sit still healing
  or crouched behind low cover. Bots only throw what their kit carries.

The AI plays by your rules. It uses the same guns, recoil, spread, movement, items and
grenades, and it only knows what its eyes and ears tell it:
- It sees you only with a clear line; walls, car bodies, bushes and smoke block it.
- It hears gunshots and footsteps (sprint, walk and crouch carry different distances).
- When it loses you, it guesses where you went, except within its aggro radius (60–130 m by
  difficulty), where it knows roughly where you are even through walls and comes for you.

Its reactions are fast (0.40 s on Easy down to 0.15 s on Expert), but it never snaps:
it flicks onto you and then settles. A sharp strafe change still makes it miss for a moment.

How it works and every tuning number: [docs/AI.md](docs/AI.md) and `data/bots.json`.

## Tuning numbers
Every gameplay number lives in `data/*.json`: guns, armor, healing, cars, grenades,
movement, camera, and match defaults. Values that are placeholder guesses are listed
in each file's `_notes` / `unverified` section.

- **From the Godot editor:** edit the JSON files directly.
- **From an exported game:** look in the `tuning/defaults/` folder next to the .exe.
  Copy a file up into `tuning/`, then keep and change only the values you want.

## Settings
Settings & keybinds are on the main menu and in the pause menu (Esc). They save to
`%APPDATA%\Godot\app_userdata\Duel Trainer\settings.cfg` and persist between sessions.
Mouse sensitivity goes down to 0.001 degrees per mouse dot (for high-DPI mice); type an exact value
in the box next to the slider, and enter your DPI to see the cm-per-360 readout.

## Tests
```bash
godot --headless --path . -s tests/run_tests.gd
```

Dev command-line flags, for testing a full match without clicking through menus:
```bash
godot --path . -- --host --name=A --auto-ready --auto-start --set=rounds_to_win:2
```
```bash
godot --path . -- --join=127.0.0.1 --name=B --auto-ready --die-every=2
```

Against the AI (`--bot=easy|normal|hard|expert`); `--dev-self-bot=normal` lets an AI play your
side too, to watch AI-vs-AI fights; `--bot-debug` prints what the AI is doing each second:
```bash
godot --path . -- --host --name=A --auto-ready --auto-start --bot=normal --side=robber
```

Lag test for the kit picker: the joiner picks Kingpin at the last moment and the pick
reaches the host 1.5 s late (the round still starts with it):
```bash
godot --path . -- --join=127.0.0.1 --name=B --auto-ready --dev-kit=kingpin --dev-pick-lag=1.5
```

See [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) for how it's put together.

## Art
All art and sound is free public-domain (CC0) assets: characters, animations and guns from
Quaternius, sky and textures from Poly Haven, gun/car/footstep sounds from OpenGameArt.
A few small sounds (hit marker, impacts, tyre squeal) are synthesised for this project.
Nothing comes from ROB RUN. See [assets/CREDITS.md](assets/CREDITS.md).
