# Cops & Robbers Combat Trainer

A private cops-and-robbers practice arena for sharpening car positioning and
third-person gunfights. You play one city block with a gas station in the middle,
using cars, guns, armor, healing items and grenades. Play **1v1 online** against a
friend, or alone against **1 to 5 AI bots**.

It's an original game built for two players' practice. It copies mechanics and
numbers only: no code, art, sound or branding from ROB RUN. All assets are free CC0
(see [Art](#art)).

**Contents**
- [What's in it](#whats-in-it)
- [Getting started](#getting-started)
- [The lobby](#the-lobby)
- [Picking your equipment](#picking-your-equipment)
- [Controls](#controls)
- [Fighting](#fighting)
- [Cars](#cars)
- [The map](#the-map)
- [The HUD](#the-hud)
- [Practising alone: the AI](#practising-alone-the-ai)
- [After the match](#after-the-match)
- [Settings](#settings)
- [Tuning numbers](#tuning-numbers)
- [Tests and dev flags](#tests-and-dev-flags)
- [More docs](#more-docs)
- [Art](#art)

---

## What's in it
- **Two sides:** a cop (police uniform, police car) and a robber (hoodie, beanie, mask,
  and a blue duffel bag slung low on the back so it never blocks your view).
- **Modes:** *Rounds* (one life each, first to N rounds) or *Kills* (respawns, first to N
  kills or most kills when time runs out).
- **Gear before every round:**
  - The cop picks one of five police kits.
  - The robber builds a loadout: gun and tier, sidearm, vest, getaway car, and a
    4-slot **pouch** of healing items, plates and grenades.
- **Guns:** 17 guns in five classes (rifles, an LMG, SMGs, shotguns and pistols). Main
  guns come in Mk1–Mk3 tiers. They have recoil, spread, damage falloff, headshots and
  reloads.
- **Armor and healing:** vests are a second health bar that you refill with steel plates.
  Healing items are instant or heal over time. There's no health regeneration.
- **Grenades:** smoke, gas, frag and flash.
- **Cars:**
  - Eight cars with arcade drifting, each with its own body, size and engine sound.
  - Getting out at speed hurts, and ramming people knocks them down.
  - Car bodies stop bullets, so cars are cover, but the windows are open and you can
    shoot drivers through them.
- **An AI opponent:**
  - Four difficulties, up to 5 bots at once.
  - It sees and hears like a player.
  - Every level drives, rams you and gets out behind its car; the higher the level,
    the better it reads your dodges.
- **A post-match summary** with a stats table and a round-by-round timeline.
- **Online play** over Tailscale (no router setup).

## Getting started

### Running it
1. Install **Godot 4.8** (standard version, not .NET): https://godotengine.org/download
2. In Godot's Project Manager, click **Import** and pick this folder's `project.godot`.
3. Press **F5** (Run).

### Main menu
Under the title, *Online 1v1 // vs AI* names the two ways to play.
- **Practice vs AI:** the big button. Next to it, pick the difficulty (Easy, Normal, Hard,
  Expert) and how many bots (1–5). It hosts a session with the bots already in it.
- **Host a duel / Join a duel:** play your brother online (below).
- **Settings & keys**, **Quit**.

### Playing together online
Both of you install **Tailscale** (free, https://tailscale.com/download) and sign in.
Then add your brother to your tailnet, or share your machine with him. Each PC gets a
private `100.x.y.z` address that works across the internet with no router setup.

1. **Host:** click *Host a duel* (the port is 24565 unless you change it).
2. **Joiner:** type the host's Tailscale IP (Tailscale app → your PC's address) and click
   *Join*.
3. Each of you clicks a seat (Cop or Robber) and *Ready*. The host sets the match rules
   and clicks *Start match*.

The host runs the match, and the joiner's game uses the host's numbers. The lobby shows a
short data fingerprint so you can confirm both sides match.

### Trying it alone without bots
Host a duel, click **Ready**, then **Start solo (test)**. Press Esc for the pause menu.
Tick "Show FPS + speed" there to see your speed in m/s. The training yard's floor has 1 m
squares, with a brighter line every 5 m.

## The lobby
- **Seats:** click the open **Cop** or **Robber** seat. Nobody can ready up without a seat.
  - The host starts in the seat they used last time.
  - Against the AI, the bots take the other seat. Click it (*Swap sides*) to trade places;
    all the bots move together.
- **AI opponent** (host only, when nobody else has joined):
  - The difficulty, and how many bots (1–5).
  - **AI loadout:** which of its side's five kits the bots use, or *Random kit each round*.
    It's remembered per side.
- **Match settings** (host only):

| Setting | Default | Notes |
|---|---|---|
| Map | Gas station block | or the grey-box Training yard |
| Mode | Rounds | Rounds: one life each. Kills: respawns |
| Rounds to win / Kills to win | 3 / 10 | |
| Round time limit | 180 s | 0 = none. In Rounds mode a time-out is a drawn round |
| Match time limit (Kills mode) | 900 s | most kills wins; a tie is a draw |
| Loadout time before each round | 10 s | the gear-up countdown |
| Pause between rounds | 4 s | |
| Respawn delay (Kills mode) | 3 s | |
| Fire rate % | 50 | see [Time to kill](#time-to-kill) |
| Start with full armor | on | |
| Spare magazines | 4 | |
| Infinite spare ammo | off | |
| Change loadout between rounds | on | off: you only choose before round 1 |
| Spawn in your car | on | everyone starts each round in the driver's seat |
| Self-kills score for opponent | on | e.g. dying from bailing out at speed |
| Max healing items / plates / grenades each | 8 / 8 / 3 | totals across your pouch |

## Picking your equipment
Before every round both players get the countdown (10 s by default) to gear up. When it
runs out you fight with what's selected, and your choice is kept for the next round and
the next match.

### Cop: Select equipment
Five police kits. Click a card or press 1–5. The card colour is its tier (green common,
purple rare, gold legendary), and each card shows its pouch boxes numbered with their
keys (3–6). Vest boxes are coloured by plates instead: 1–2 green, 3 purple, 4 gold,
Bastion (5) red.

| Kit | Gun | Sidearm | Vest | Car | Pouch |
|---|---|---|---|---|---|
| Patrol Officer | AP Scalar Mk1 | DP-9 | Light | Royal E | Steel Plate ×2, AFAK ×1 |
| Sergeant I | Harris 500 Mk1 | DP-9 | Medium | Royal E | Steel Plate ×3, Painkillers ×3 |
| Sergeant II | JP-7 Mk3 | DP-9 | Medium | Royal E | Steel Plate ×3, Painkillers ×3 |
| Lieutenant I | RC 5.56 Mk2 | LBR-44 | Assault | Royal J | Steel Plate ×5, Injector (Epic) ×3, Smoke ×1, Flash ×1 |
| Captain | CB45 Mk3 | Vulture 50 | Heavy | Royal J | Steel Plate (Legendary) ×5, Injector (Legendary) ×3, Flash ×1, Frag ×1 |

### Robber: Gear up
Build your own loadout. Click a box on the left, then pick from the stash on the right.
- **Primary** (any rifle, LMG, SMG or shotgun, with Mk buttons for the tier), **Sidearm**,
  **Vest**, **Getaway car**.
- **Pouch:** four boxes in a 2×2 grid, numbered **3, 4, 5, 6**. Those are their keys in a
  fight.
  - Each box holds any one healing item, plate or grenade, with a count. Mix them however
    you like, e.g. plates, an injector, smoke and gas.
  - Click an item in the stash to put it in the open box, and click again to add one
    more. +/− (or left/right click) set the count, and *Empty this slot* clears the box.
  - An item can only sit in one box. Picking it for another box moves it there and
    swaps with whatever was in that box. The stash marks items already in a box
    ("· key 4").
  - The match limits still apply across the pouch (8 healing, 8 plates, 3 grenades by
    default). The note at the top right shows how much you've used.
- **Quick presets** fill everything in one click:

| Preset | Gun | Sidearm | Vest | Car | Pouch |
|---|---|---|---|---|---|
| Street Thief | MC-10 Mk1 | DP-9 | Light | Fukurou Spark (rental) | Steel Plate ×2, Painkillers ×2 |
| Burglar | TAG-12K Mk1 | DP-9 | Medium | Fukurou Tensa | Steel Plate ×3, Painkillers ×3 |
| Hustler | PDW90 Mk2 | DP-9 | Medium | Fukurou Tensa | Steel Plate ×3, AFAK ×1, Painkillers ×2, Smoke ×1 |
| Enforcer | KL-545 Mk2 | LBR-44 | Assault | Longhorn Wild | Steel Plate ×5, Painkillers (Epic) ×4, Smoke ×1, Frag ×1 |
| Kingpin | STAR-H Mk3 | Vulture 50 | Heavy | Buletti Soltempra | Steel Plate (Legendary) ×5, Injector (Legendary) ×3, Gas ×1, Frag ×1 |

The kits and presets live in `data/kits.json`. A kit can hold at most 4 different pouch
items.

## Controls
Defaults; rebind any of them in Settings.

| Action | Key |
|---|---|
| Move / sprint | WASD / hold Shift |
| Crouch (toggle or hold, set in Settings) / jump | C / Space |
| Shoot / reload | Left mouse / R |
| Aim / first-person sights (rifles and SMGs, while aiming) | Right mouse / B |
| Primary / secondary weapon | 1 / 2 |
| Holster | Z |
| Swap shoulder | X |
| **Pouch boxes**: take out what's in that box | **3 / 4 / 5 / 6** |
| Use the item or throw the grenade in hand | Left mouse |
| Get in a car (at the driver door) / get out | E / hold E |
| Drive / handbrake | WASD / Space |
| Pause menu | Esc |
| Test: "I died" | F5 |

**Pouch keys:**
- The key takes the item out: you hold it in your hand instead of your gun (a plate,
  first aid kit, pill bottle, injector or grenade), and its box lights up.
  A plate is carried by its top edge at your side; using it, you lift it one-handed
  and slide it down into the front of your vest.
- **Left mouse** uses it: a plate goes on (and keeps going on until the vest is full),
  a healing item is taken, a grenade is thrown (the lime arc shows where it will land).
- With more left, you keep holding it. Use the **last one** and you move on to the next
  box that has something, in key order 1 → 2 → 3 → 4 → 5 → 6 → 1 (1 and 2 are your guns).
- The same key again, 1, 2 or Z puts it away and brings your gun back.
- In a car there's no hand free: the key uses a healing item or plate straight away, and
  grenades don't work.

## Fighting

### Health and armor
- **Health:** 100. No regeneration.
- **Vest armor:** a second bar on top that takes hits first; whatever's left over goes to
  health. It comes in 25-point segments.

  | Vest | No vest | Light | Medium | Assault | Heavy | Bastion |
  |---|---|---|---|---|---|---|
  | Armor | 0 | 25 | 50 | 75 | 100 | 125 (and takes 25% less damage) |

- **Headshots** do 1.5× damage. Gas ignores armor.
- You start each round with full armor (match setting).

### Healing items and plates

| Item | Effect | Use time | Notes |
|---|---|---|---|
| Painkillers | +25 health | 1.8 s | 3 s cooldown |
| Painkillers (Epic) | +40 health | 1.8 s | 3 s cooldown |
| AFAK | +100 health | 9 s | moving cancels it; 8 s cooldown |
| Injector (Epic) | +8 health/s for 5 s (40) | 0.9 s | 4 s cooldown |
| Injector (Legendary) | +16 health/s for 5 s (80) | 0.9 s | |
| Steel Plate | +1 armor segment (25) | 1.3 s | |
| Steel Plate (Legendary) | +2 armor segments (50) | 1.6 s | |

- Healing items restore health only; plates restore armor only.
- **Plates keep going** (0.3 s apart) until the vest is full or you run out, and they
  work on a broken (empty) vest too.
- You can heal and plate while driving.
- Any weapon key (shoot, reload, 1/2, holster) puts the item away.
- A short message under the crosshair says why something can't be used ("No vest",
  "Armor is full", "Slot 4 is empty"…).

### Grenades
- **Smoke:** a 7 m cloud for 20 s. It blocks sight and hides nameplates.
- **Gas:** a 5 m cloud for 8 s, 10 damage/s that ignores armor. It counts as the
  thrower's damage, and you can gas yourself.
- **Frag:** goes off 2 s after the throw. 130 damage within 1.5 m, falling to 15 at 7 m.
  - Armor soaks it. Walls and car bodies shield you; inside a car you take half.
  - It counts as the thrower's damage, and you can frag yourself.
- **Flash:** goes off 1.5 s after the throw. The screen goes white, then fades back.
  - Up to 4.5 s close up and looking at it. Less the further away; about a fifth when
    you're facing away. Nothing at all through walls, car bodies or smoke, or past 20 m.
  - Your ears ring and everything sounds muffled for up to 3 s (through walls too).
  - The AI is blinded the same way: it can't see you or shoot at you until it recovers.
- Frags, flashes, bounces and the pin being pulled all make noise; see sound indicators.
- All grenade numbers are placeholders, in `data/grenades.json`.
- Both go off 1.5 s after landing.

### Guns
- **Rifles:** DRM-14, KL-545, RC 5.56, SR Reaper, STAR-H.
- **LMG:** LM 249 (Mk2 only, 200-round belt).
- **SMGs:** AP Scalar, CB45, JP-7, MC-10, PDW90.
- **Shotguns:** Harris 500, ORDR-12, TAG-12K.
- **Pistols (sidearms):** DP-9, LBR-44, Vulture 50.
- **Mk tiers:** Mk3 has a bigger magazine and a few extra metres of full damage.
- **Damage falloff:** damage drops in steps past each gun's full-damage range.
- **Recoil and aiming:** recoil kicks mostly straight up (an SMG climbs about 43° over a
  full magazine if you don't pull down), climbs smoothly and recovers once you stop. Aiming down
  sights is very accurate; hip fire spreads.
- Exact numbers are in `data/weapons.json`.

### Time to kill
The match setting **Fire rate %** slows every gun down. It's 50% by default, so each gun
fires half as many bullets per second as its listed rpm (an AP Scalar does 500 rpm
instead of 1000), and fights last about twice as long. Damage per bullet is the real
number. Set 100 for full speed.

## Cars

| Car | Top speed | Acceleration | Handling | Body | Engine |
|---|---|---|---|---|---|
| Fukurou Spark (rental) | 27 | 38 | 40 | 3-door hatchback, 4.0 m | buzzy 3-cylinder |
| Fukurou Tensa | 30 | 40 | 30 | small 4-door sedan, 4.4 m, silver-blue | 4-cylinder |
| Longhorn Van | 30 | 20 | 30 | panel van, 4.9 m long, 2.1 m tall, roof rack | clattery diesel |
| Longhorn Titan | 55 | 45 | 60 | crew-cab pickup with a bed cover, 5.3 m, green | deep truck V8 |
| Royal E | 62 | 70 | 50 | the hatchback body (the usual police car) | V6 |
| Royal J | 65 | 85 | 60 | big 4-door sedan, 4.8 m, spotlight | V8 interceptor |
| Longhorn Wild | 75 | 90 | 20 | fastback muscle car, orange, hood scoop | lumpy V8 |
| Buletti Soltempra | 90 | 95 | 40 | low mid-engined supercar, red, rear wing | screaming V12 |

- **Looks:** a cop's car always wears the black-and-white police paint with a light bar
  and push bar. Robber cars wear the model's own colour, with the owner's colour as an
  accent: the rental's roof strip, the sedans' pinstripe, the van's side band, the
  pickup's stripe, the muscle car's racing stripes, the supercar's mirrors and wing ends.
  Seats are fabric (leather in the muscle car and supercar), the pickup's running boards
  and the van's step are diamond plate, and tyres have a tread.
- **Engine sound:** each car has its own engine loop. Sitting in a parked car it only
  hums quietly (a different hum per car: the muscle car rumbles, the rental barely
  whispers, the supercar has its own idle recording, a low V12 burble). Once you move it swells up to full volume over a second or two, and settles
  back to the hum when you stop. The pitch climbs through the gears and drops at each
  shift (4 gears in the van and the muscle car, 7 in the supercar).

- **Spawning:** everyone starts each round in their own car (match setting), parked at
  their corner. Cop cars are police cars.
- **Getting in and out:** press E at the driver door to get in. Hold E to get out; a ring
  fills.
- **Bail-out damage:** getting out above **25 km/h** hurts, more the faster you go (about
  42 damage at 87 km/h). Slow down first.
- **Driving:** arcade drifting. The handbrake (Space) slides the back out.
- **Ramming:** hitting someone on foot above 5 km/h knocks them down for 1.8 s (they
  can't move or shoot). Cars push each other around; car-on-car hits don't hurt the
  people inside.
- **Cover:** the body, roof, pillars and wheels stop bullets. The windshield, side
  windows and rear window are open, so you can shoot drivers through them. Each car's
  bullet boxes follow its own body: the van has no rear glass and a solid cargo box (big
  cover), the pickup's bed cover is solid at window height, and the supercar is only
  1.14 m tall (easy to shoot over, poor cover). Jump onto a car (the rental's hood is
  ~0.9 m, its roof ~1.4 m; jumping at it gives you a climb boost) to shoot over hedges.

## The map
**Gas station block:** one city block with a gas station in the middle, a two-lane road
around it with concrete medians, and a stadium wall as the boundary.
- **Shop:**
  - Shoot out the front windows and jump through over the low sill. Cars smash the glass,
    but the sill stops them, and bollards block the door.
  - Behind the shop floor are a storage room, an office, restrooms and a back door.
  - Windows come back every round.
- **Pumps, palms, light poles, guard rails, medians:** solid. Cars can't move them.
- **Hedges** (the long boxy ones in the planters, by the canopy, behind the shop and on
  the medians): solid. They stop you, cars and bullets.
- **Bushes** (round spiky mounds in 6 sizes, from one that hides you crouched up to one
  that swallows a whole rental with you standing next to it): the only plants you can
  walk into.
  - Bullets pass through.
  - Inside one, you and your nameplate are hidden.
  - On your own screen the bush fades away so you can see out (its shadow stays). It
    stays faintly visible and turns solid again the moment you leave.

**Training yard:** a grey-box test area with a 1 m floor grid.

## The HUD
- **Top:**
  - A compass strip.
  - The scoreboard: cop side on the left, robber side on the right, with the timer in
    between and "FIRST TO N" below.
  - A side with several bots shows "3 × BOT (HARD)" and a dot for each bot still up.
- **Bottom left:** your name, the segmented armor bar (blue) over the health bar (white),
  with a red trail when you take damage.
- **Bottom right:** six boxes, each with its key number in the top-left corner.
  - **1–2:** your guns, with "mag|reserve" ammo. A lime fill rises while you reload.
  - **3–6:** your pouch, in the order you set it up, tinted by rarity, with counts.
  - The item or grenade in use is outlined in lime.
- **Centre:**
  - The crosshair: a dot plus four ticks whose gap shows your current spread.
  - Hit markers (red on a kill), with a different sound for headshots.
  - The item-use progress bar and "can't use" messages.
- **Sound indicators:** noises near you show as an icon on a ring around the crosshair,
  pointing where they come from (top = ahead, bottom = behind). They're more solid the
  closer they are.
  - Footsteps: within about 14 m walking, 24 m sprinting, 5 m crouch-walking and 16 m
    landing a jump.
  - Car engines: 25 m at idle, up to 70 m at speed. A sliding car shows screeching
    tyres instead (at least 50 m), and a crash shows a burst (80 m).
  - Gunshots: pistols 80 m, SMGs 95 m, shotguns 100 m, rifles 120 m, LMGs 130 m.
  - Grenades: the pin (6 m) and each bounce (12 m) show a grenade. Smoke and gas going
    off show one at 35 m; frags (150 m) and flashes (120 m) show an explosion.
  - Your own steps, shots, grenades and car don't show. The distances are guesses, in
    `data/sounds.json` and `data/grenades.json`.
- **Cars:** "E Get in" near a driver door, and the hold-E ring when getting out.
- **Nameplates** over the other player; bushes, smoke and walls hide them.

## Practising alone: the AI
Click **Practice vs AI** on the main menu, or pick *AI opponent* in the lobby while you're
hosting and nobody has joined.

### How many bots
Pick **1 to 5**. They all sit on the other side, with the same difficulty and the same
*AI loadout* choice.
- **Rounds mode:** a round ends when a whole side is down. You have to drop every bot,
  and they only need to drop you once. A downed bot stays down until the next round.
- **Kills mode:** the bots' kills add up toward the goal.
- **No friendly fire:** their bullets and gas don't hurt each other.
- **Spawning:** the extra bots fan out beside their corner, each with its own car.
- **After the match:** the bots appear as one card with their stats added up.
- With someone else in the lobby it's always a 1v1 duel, so bots are off.

### Difficulties

| | Easy | Normal | Hard | Expert |
|---|---|---|---|---|
| Reaction time | 0.40 s | 0.24 s | 0.18 s | 0.15 s |
| View cone | 300° | 330° | 360° | 360° |
| Aggro radius (knows roughly where you are) | 60 m | 90 m | 110 m | 130 m |
| Senses you behind it within | 22 m | 30 m | 36 m | 42 m |
| Headshots | no | some | yes | yes |
| Grenades | none | smoke | smoke, gas, frag, flash | smoke, gas, frag, flash |
| Drives (rams you on foot) | sloppily, only when you're not looking | yes, only when you're not looking | well, even while you watch | best, even while you watch |

- **Easy:** slow to react and loose aim. It hip-fires up close and runs and guns.
- **Normal:** a decent player.
  - Fights from cover with peeks and searches smartly.
  - Sneaks up with sights raised.
  - Retreats to heal, punishes your reloads and heals, and smokes its retreat.
- **Hard:**
  - Quick reactions and flicks, tight tracking and strong recoil control.
  - Goes for headshots once its aim settles.
  - Chases you when you run hurt and gasses or frags you out of hiding.
  - Flashes the spot you vanished at before pushing it.
  - Runs from frags it sees land near it.
  - Fights from behind parked cars.
  - Gasses you when you sit still healing, plating or crouched behind low cover in its
    view.
- **Expert:** the sharpest aim and the best driver.

**Driving (every level).** Every AI drives the same cars as you, with the same keys and
physics. What changes with difficulty is how well:
- **Easy** sees your moves 0.6 s late, comes in fast (70 km/h) and locks its line early,
  so a late sidestep beats it. It gives up after one miss and gets out once you're
  watching it.
- **Normal** is a little sharper and also gets out once you're watching it.
- **Hard** predicts where you're going, slows to about 45 km/h so it can follow a dodge,
  aims at the middle of the gap you could dodge into (walls and pumps close a side) and
  rams you even while you watch. After a miss it handbrakes round.
- **Expert** sees your moves 0.1 s late and slows to about 38 km/h. In the last 1.3 s it
  simulates its own car 15 times a second for 21 steering choices and picks the one
  that leaves you the least room to dodge, whichever way you go. After a miss it backs
  straight into you if you're right behind it.

All levels:
- They steer round poles, pumps and hedges and unstick themselves.
- They T-bone your car if you're driving.
- They get out after a ram, after a few missed passes, or when shot up behind the wheel.
  First they slow below 25 km/h and swing the driver door away from you, then step out
  behind the car and smoke the exit if they have smoke.
- If you get far away on foot, they walk back to a car and chase again.

### It plays fair
It uses the same guns, recoil, spread, movement, items and grenades as you, and it turns
its own camera. It only knows what its eyes and ears tell it:
- **Sight:** it sees you only with a clear line. Walls, car bodies, bushes and smoke
  block it. If you're in a car, it sees you when it can see the car.
- **Hearing:** gunshots, and footsteps (sprint, walk and crouch carry different
  distances).
- **Losing you:** it guesses where you went and searches the likely spots. The exception
  is its aggro radius, inside which it knows roughly where you are (±2 m) even through
  walls.
- **Aim:** it reacts fast but never snaps. It flicks onto you, corrects, then tracks, and
  a sharp strafe change makes it miss for a moment.
- **Grenades:** bots only throw what their kit carries. Cops: Lieutenant I has smoke and
  flash, Captain flash and frag. Robbers: Hustler has smoke, Enforcer smoke and frag,
  Kingpin gas and frag.

How it works, the research behind it, and every tuning number: [docs/AI.md](docs/AI.md)
and `data/bots.json`.

## After the match
The VICTORY / DEFEAT banner shows for a few seconds, then everyone gets the **match
summary**:
- **The final score:** each side's card, with bots merged into one card.
- **A side-by-side stats table**, with the better number in lime: rounds, kills, deaths,
  damage dealt and taken, accuracy, headshots, longest kill, shots fired, healing used,
  plates used and grenades thrown.
- **A timeline:** what happened each round (or each kill in Kills mode). It shows who
  won, with what gun, whether it was a headshot, how far and when.

The host clicks *Back to lobby* to go again.

## Settings
Settings and keybinds are on the main menu and in the pause menu (Esc). They save to
`%APPDATA%\Godot\app_userdata\Duel Trainer\settings.cfg` (the project's short name) and persist between sessions.
- **Mouse sensitivity** goes down to 0.001 degrees per mouse dot (for high-DPI mice).
  Type an exact value in the box, and enter your mouse DPI to see the cm-per-360 readout.
- **Other settings:** aim (ADS) sensitivity multiplier, field of view (horizontal,
  70–110, game default 90), volume, invert mouse Y, crouch toggle or hold.
- **Keybinds:** click one, then press the new key or mouse button (Esc cancels).
  *Reset keybinds* restores the defaults.
- **The pause menu** also has "Show FPS + speed", *End match* (host) and *Leave session*.
- **Remembered between sessions:** your robber build, last cop kit, seat, bot count and
  the AI's kit.

## Tuning numbers
Every gameplay number lives in `data/*.json`:

| File | What's in it |
|---|---|
| `weapons.json` | guns, tiers, recoil, falloff |
| `armor.json` | vests, health, headshots |
| `consumables.json` | healing items, plates |
| `grenades.json` | smoke, gas, throwing |
| `vehicles.json` | cars |
| `tuning.json` | movement, camera, driving, bail-out damage, ramming |
| `sounds.json` | sound distances |
| `match_defaults.json` | lobby settings and their limits |
| `kits.json` | cop kits and robber presets |
| `bots.json` | the AI |

Values that are placeholder guesses are listed in each file's `_notes` / `unverified`
section. Measured values and how they were measured: [docs/MEASUREMENTS.md](docs/MEASUREMENTS.md).

- **From the Godot editor:** edit the JSON files directly.
- **From an exported game:** look in the `tuning/defaults/` folder next to the .exe. Copy
  a file up into `tuning/`, then keep and change only the values you want.

## Tests and dev flags
Run the unit tests:
```bash
godot --headless --path . -s tests/run_tests.gd
```

The tests cover:
- combat, armor and plates
- items and the pouch rules
- loadout limits
- match rules, including several bots on one side
- ballistics and recoil
- car physics and bail-out damage
- the AI's aim model and settings

Dev command-line flags let you run a full match without clicking through menus.

Host, and start straight away:
```bash
godot --path . -- --host --name=A --auto-ready --auto-start --set=rounds_to_win:2
```

Join, and die every 2 seconds:
```bash
godot --path . -- --join=127.0.0.1 --name=B --auto-ready --die-every=2
```

Against bots (`--bot=easy|normal|hard|expert`, `--bots=1..5`, `--bot-kit=<kit id>|random`):
```bash
godot --path . -- --host --name=A --auto-ready --auto-start --bot=hard --bots=3 --side=robber
```

| Flag | What it does |
|---|---|
| `--side=cop\|robber` | your seat |
| `--dev-kit=<kit id>` | your kit |
| `--set=key:value,...` | any match setting |
| `--dev-self-bot=normal` | an AI plays your side too (AI-vs-AI) |
| `--bot-debug[=seconds]` | prints what each bot sees and decides |
| `--quit-on-match-end` | prints the summary and quits |
| `--dev-hurt=N[:gas]` | take N damage when the fight starts |
| `--dev-hand-log` | print what is in your hand whenever it changes |
| `--dev-blast=kind:metres@seconds[:side],...` | host: set off a grenade that far ahead of you (side: metres to the right) that long into the fight, e.g. `flash:4@1,frag:-5@4` |
| `--dev-front-cam[=prefix]` | a camera facing you; with a prefix, saves frames of a plate going on (slowed down) |
| `--dev-press=action@seconds,...` | press keys, e.g. `util_1@0.5` takes out pouch box 3 |
| `--screenshot=out.png --screenshot-delay=S [--screenshot-state=2]` | save a screenshot |
| `--dev-cam=x,y,z:tx,ty,tz` | a fixed camera for screenshots |
| `--dev-open=summary [--dev-team=3]` | the post-match screen with made-up data |

Lag test for the kit picker: the joiner picks Kingpin at the last moment, and the pick
reaches the host 1.5 s late (the round still starts with it):
```bash
godot --path . -- --join=127.0.0.1 --name=B --auto-ready --dev-kit=kingpin --dev-pick-lag=1.5
```

## More docs
- [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md): how the code is put together.
- [docs/AI.md](docs/AI.md): the AI, with sources and benchmark results.
- [docs/MEASUREMENTS.md](docs/MEASUREMENTS.md): numbers measured from gameplay clips.
- [docs/VIDEO_CHECKLIST.md](docs/VIDEO_CHECKLIST.md): what's still to check in video.

## Art
All art and sound is free public-domain (CC0):
- characters, animations and guns from Quaternius
- sky and textures from Poly Haven
- gun, car and footstep sounds from OpenGameArt

A few small sounds (hit marker, impacts, tyre squeal) and every car's engine are
synthesised for this project (`tools/synth_fx_sounds.py`, `tools/engine_synth.py`).
The cars, outfits (including the robber's duffel bag) and icons are built in code. Nothing
comes from ROB RUN. See [assets/CREDITS.md](assets/CREDITS.md).
