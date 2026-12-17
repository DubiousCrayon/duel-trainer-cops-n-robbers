# The AI opponent

How the AI plays, why it's built this way, and how to tune and test it. Every number is
in `data/bots.json`.

## Rules it keeps (fairness)
- It plays through a Player exactly like you: it holds and taps the same buttons and
  turns its own camera. Guns, recoil, spread, movement, items, grenade arcs and car
  physics are the same code as yours.
- It only sees you with a clear line from its eyes: walls, car bodies, bushes and smoke
  all block it. Its view cone is `view_deg` wide (300° on Easy, a full 360° on Hard and
  Expert), with no distance limit. It senses you within `feel_m` (22–42 m) in any direction
  if there's a clear line.
- **Aggro radius (`aggro_m`, 60/90/110/130 m):** inside it, the AI knows roughly where you
  are (±2 m, refreshed twice a second), even through walls, and comes for you. This is the
  one place it knows more than a person would, on purpose.
- It hears gunshots (far) and footsteps by how you move: sprint 24 m, walk 14 m and crouch
  5 m, each × `hearing` (2.0 Easy up to 3.5 Expert).
- Outside its aggro radius it never reads your real position while you're hidden. When it
  loses you, it guesses (see Searching).
- Its reaction times are fast on purpose: 0.40 s on Easy down to 0.15 s on Expert. That's
  quicker than most people (skilled players measure about 0.22 s in studies). It still
  never snaps on instantly: it flicks onto you.

## Seeing and reacting
- **Noticing you takes its reaction time** (`reaction_s`):
  - up to ×1.3 longer far out at the side of its view (beyond 45°);
  - ×0.75 where it was already aiming for you (pre-aimed);
  - ×0.6 if it lost you less than 0.8 s ago.
- **Perception delay.** It keeps a 1.5 s memory of what it saw. It judges where you are and
  how you move from `track_delay_s` ago. When you switch strafe direction, it keeps leading
  the old way for that long and misses, like a person.
- **Opponent state.** It reads "reloading / using an item / knocked down" from `reaction_s`
  ago.

## Aiming (`bot_aim.gd`)
The design follows Quake III, the Counter-Strike bot, Unreal Tournament 3 and studies of
human mouse aiming:
1. **Flick.** A single smooth (minimum-jerk) swing whose duration follows Fitts' law:
   `T = fitts_a + fitts_b × log2(angle / width + 1)`.
   - The width is the bigger of the target's size and 8 % of the swing: a big swing only
     has to land near the target.
   - It lands 92–97 % of the way, with a miss that grows with the swing (`flick_noise`).
   - Then 60–120 ms pause and up to `corrections` smaller swings.
2. **Track.** It follows the motion it perceives (feed-forward), and pulls back onto you at
   `track_rate`.
3. **Drift.** The error wanders slowly; the target is re-picked every 0.25–0.8 s, never as
   per-frame jitter.
   - Size: `spread0_deg × focus_decay^(seconds on target)`, never below `spread_min_deg`.
   - It grows when you move fast across its view, for 0.3 s after you reverse, when it
     moves itself, and for 0.35 s after it gets hit.
4. **Recoil.** It feels the same kick and pulls down `recoil_comp` of it, `recoil_delay_s`
   late.
5. **Head or chest.** It goes for the head only once its drift is under `head_ratio` × the
   head's apparent size. Otherwise it aims at the upper chest.
6. **Firing.**
   - It only fires with the crosshair on the body (or head) as it sees it (× `fire_tol_mult`
     for sloppier levels).
   - It aims down sights except closer than `ads_min_m` (and shotguns up close).
   - Semi-auto guns are tapped no faster than `click_s`.
   - Bullet travel time is led by `lead` × the motion it perceives.
   - Speed limit: `turn_deg_s`.

## Deciding (utility AI)
Every 0.25 s it scores its options and takes the best. The current choice gets ×1.2 and
there are short commitments, so it doesn't dither.

| Option | Scored by |
|---|---|
| fight | who wins the trade: (your time to kill it) / (its time to kill you), from health + armour, gun damage × fire rate × range falloff × a hit-chance guess (`skill` for itself, 0.5 for you). Passed through a logistic curve; `aggression` moves the curve's centre. Also used to hold the angle for 0.5–1.5 s after losing you. |
| push | you're reloading, healing, plating or knocked down (as it saw it), or nearly dead while it has the edge. Also the chase: after you break line of sight it goes straight after you for `chase_s` (12–25 s) before searching, sprinting while it's more than 22 m away. |
| retreat | losing the trade *and* already hurt, or below `heal_below` with healing to use, or empty with spare ammo. At full health it never runs; it closes to its gun's range instead. |
| heal | needs it and has been out of sight long enough (or reached cover). Not interrupted unless you show up within 18 m or it gets shot. |
| search | lost you. |

## Positioning (`bot_tactics.gd`)
- **Fight spots.** Every 0.8–1.4 s it scores about 40 spots around it, using Killzone's
  approach.
  - Cover: 40 if hidden standing but a side-step gives a shot (peekable), 20 if just
    hidden.
  - A shot at you: +40 from a peek, +20 in the open.
  - Near its gun's range: +20.
  - Walk: −20 if far. Walk seen by you: −15.
  - New angle: +10. Current spot: +8.
  - While you're shooting at it, it only considers cover a step or two away and fights where
    it stands otherwise. Walking across open ground mid-trade loses.
- **Peek cycle at a cover spot:**
  1. Hide 0.25–1 s (reloads here).
  2. Pre-aim where you were.
  3. Side-step out and shoot for 0.7–1.5 s × (1 + aggression).
  4. Step back early if it took 30+ damage or ran dry.
  5. Next time it picks a different corner if it can.
- **In the open.** It strafes A-D with uneven timing (0.25–0.7 s, shorter up close,
  sometimes the same way twice) and keeps its range. Crouches sometimes at range
  (`crouch_chance`).
- **Retreat spot.** Hidden standing (or at least crouched), close, away from you, without
  walking through your view. No cover at all: smoke between you (`grenades` ≥ 1).
- **Behind cars (Hard+, `car_cover_bonus`).** Parked cars nearby add spots on their far
  side (middle, by the nose, by the tail) and those score +15/+18 when they hide it. It
  crouches behind the car and stands or leans round the end to shoot.
- **Gas and frags.** It always walks out of gas clouds, and runs from a frag that lands
  within 90 % of its blast radius once a reaction time has passed since the throw. With
  `grenades` 2 it also gases (or frags, if it carries one; frag first) you when it can see
  you sitting still healing, plating or crouched behind low cover for over a second
  (8–26 m, 7–11 s cooldown).
- **Flashes.** With `grenades` 2 and a flash, when it starts pushing a spot you vanished
  at (8–24 m), it flashes just short of it first (6–9 s cooldown).
- **Being flashed.** While blinded it sees nothing (`Player.is_blind()`), so it can't
  notice, track or shoot you; it keeps moving on what it last knew.

## Searching (`bot_search.gd`)
An occupancy map (Damián Isla's technique) on 2.5 m cells:
- When it loses you, the chance sits where you were, plus some where you were heading.
- Every 0.25 s the chance spreads to neighbouring cells, but not through walls.
- Cells it can see are emptied.
- Sounds add a fuzzy blob (σ = 12 % of the distance).
- It walks to the likeliest cell, weighed by distance. Arriving, or finding it can't reach a
  cell, empties that area.
- `tactics` ≥ 2 (`sneak`): near where it expects you, it walks (quieter) with sights up.
- `grenades` 2: it gases (or frags) a spot you vanished into 0.8–8 s ago if it's sure you're still
  there (≥ 40 % of the map's chance within 5 m), at 8–26 m, with a 7–11 s cooldown.

## Driving (every level, `bot_driver.gd`, `drive_math.gd`)
Every level drives the same cars with the same keys and physics as you (throttle,
steering, handbrake, hold E). How well it drives comes from the `driving` block of each
difficulty in `data/bots.json`. The design follows the research summarised in Sources:
missile guidance, racing AI, pursuit-evasion games and commercial chase AI.

- **What it sees:** your position and movement as they were `perceive_s` ago, carried
  forward. Your movement is smoothed over `vel_smooth_s`, so a quick juke takes it a
  moment to notice, and it only trusts that movement `lead_cap_s` ahead.
- **Its hands:** the wheel follows its intent `steer_lag_s` late, with a slow wander of
  ±`noise_deg`. A damped heading controller asks for a turn rate in proportion to the
  error, minus the turn already under way, so it lines up without swinging past.
- **The route:** it follows the navmesh, looking further ahead the faster it goes. It
  slows for the next bends (cornering grip `a_lat`) and picks a clear heading among up to
  16 swept boxes across ±112° (context steering), plus whiskers off the nose. That keeps
  it off light poles, pumps, medians and hedges, and it brakes for anything dead ahead.
- **Ramming you on foot:**
  1. It works out when it can reach you: the time to swing round plus the time to drive
     there, re-solved as your predicted spot moves.
  2. While far out (Hard, Expert: `minimax`) it aims at the middle of the gap you could
     sidestep into by then. Walls, cars and pumps close a side, and it leans the way
     you're already moving, but never so far off that standing still saves you.
  3. Inside `neutral_s` it follows what you actually do. Inside `commit_s` its line is
     locked except for `late_gain` of a correction.
  4. It slows to `ram_kmh` for the final run, and also enough to make the turn onto you
     (`plan_turns`). Slower can follow a dodge: the car's 5.5 m turn circle grows with
     speed. Expert lifts off for a moment when you change direction (`lift_on_flip`).
  5. You're inside its turning circle: it opens up room first, or backs into you.
  6. Expert only (`planner`): in the last 1.3 s it stops aiming at a point and plans
     instead. Every frame it tries 21 steering and throttle choices, runs the real
     car physics 1.2 s ahead for each, and scores how close each comes to every way you
     could still go: keep running, stop, sprint left or right (each starting after a
     0.2 s reaction, and stopped by walls). If you're already running one way it weights
     "keep going" 3 to 1 over "fake back". It picks the choice that leaves you the
     smallest way out. Once it starts planning it keeps at it even if your dodge pushes
     the impact a little further off.
  - Easy and Normal only ram when you're not looking its way, standing still or very
    close (`ram_when_watched`). Otherwise they drive up and get out to fight.
- **Ramming your car:** it aims where your car will be. Near the end it blends in
  proportional navigation (turn N × as fast as the line of sight turns), which holds a
  collision course. On Hard and Expert it aims a little behind your middle, so a miss
  goes behind you.
- **After a miss:** it opens up room, then comes round (`recovery`):
  - loop: a wide turn;
  - uturn: a handbrake U-turn;
  - reverse: as uturn, but it backs straight into you when you're right behind it and
    it's slow.
- **Unsticking:** pressing on but not moving (or nose to a wall), it reverses with the
  wheel turned the other way, then avoids that direction for a few seconds.
- **Bail out:** it brakes below the no-damage speed and gets out when any of these happen:
  - it rams you;
  - Easy and Normal (`bail_when_watched`): you're watching it within 40 m;
  - it's shot for 30+ health and armour behind the wheel;
  - it misses `ram_tries` passes;
  - it gets nowhere for 8 s;
  - you're in a car within 22 m and it has rammed you twice with your car slowed, or once
    with your car stopped (or `ram_tries` + 1 hits whatever).
- **Getting out:** before stopping it swings the car so its door (driver side, left) faces
  away from you, so it steps out behind the car (all but Easy: `safe_side`). If you're
  watching from 9–45 m and it carries smoke, it throws smoke between you as soon as it's
  out.
- **Seeing a car:** every level sees you in a car from any direction if the car itself is
  in its line of sight (roof, nose or tail).

| driving | Easy | Normal | Hard | Expert |
|---|---|---|---|---|
| sees your moves (perceive_s) | 0.6 s late | 0.4 s | 0.25 s | 0.1 s |
| trusts your movement ahead (lead_cap_s) | 0 s | 0.5 s | 1.0 s | 1.5 s |
| steering lag / wander | 0.25 s / ±8° | 0.15 s / ±5° | 0.1 s / ±2.5° | 0.05 s / ±1° |
| final ram speed | 70 km/h | 55 km/h | 45 km/h | 38 km/h |
| aims at your escape gap | no | no | yes | yes |
| locks its line before impact | 0.8 s | 0.5 s | 0.35 s | 0.2 s |
| plans the last 1.3 s with the car physics | no | no | no | yes |
| rams you while you watch | no | no | yes | yes |
| after a miss | loop | loop | handbrake U-turn | U-turn or reverse ram |
| missed passes before getting out | 1 | 2 | 3 | 4 |
| fumbled passes (too hot or off line) | 30 % | 15 % | 7 % | 2 % |

Ram test, hits per minute, with your character watching the car (`--bot-ram-test
--dev-dodger-watch`, see Testing it). Expert and old Expert: 12 runs of 2 minutes on
sprints and late sidesteps; the rest 4 runs. Runs vary a lot: treat ±0.5 as noise.

| You... | Easy | Normal | Hard | Expert | old Expert |
|---|---|---|---|---|---|
| stand still | 3.3 | 2.8 | 3.8 | 3.5 | 4.6 |
| wander about | 1.9 | 3.8 | 5.5 | 5.6 | 5.9 |
| sprint across its path, flipping direction at random | 1.1 | 2.1 | 2.6 | 3.9 | 4.3 |
| sidestep late as it arrives | 1.4 | 1.8 | 2.6 | 4.1 | 4.0 |

The old Expert read your movement instantly, with no reaction time at all. The new one
sees it 0.1 s late and makes up for it with the planner, so it ends up about level with
the old one on moving targets. "Stand still" is mostly luck: one run where the car keeps
catching you as you get up can score 15–25 hits.
Easy's fast approach still catches some late sidesteppers, but in a real game it rarely
rams: it only rams when you're not looking, and gets out once you watch it.

## Several AIs (1–5)
- All the AIs sit on one side with the same difficulty (`Net.set_bot(level, count)`; ids
  `BOT_ID`, `BOT_ID + 1`, ...). Each runs its own brain: its own eyes, reaction delay,
  search map and aim. They don't share what they see; the aggro radius already brings
  them all toward you.
- Each one fights the enemy it's already on while they're up, else the nearest one
  (`_opponent()`).
- `MatchRules` keeps a side for everyone: a round ends when a whole side is down, rounds
  go to every member of the winning side, and Kills mode adds the side's kills up. With one
  player a side it's the plain duel.
- No friendly fire between same-side players (`Combat._apply_damage`).

## Difficulty levels
Competence (reaction, aim) and personality (aggression) are separate knobs, as in the
CS bot profiles.

| | Easy | Normal | Hard | Expert |
|---|---|---|---|---|
| reaction | 0.40 s | 0.24 s | 0.18 s | 0.15 s |
| aim drift (start → steady) | 6° → 2.2° | 3.2° → 0.9° | 2.6° → 0.6° | 2.0° → 0.45° |
| recoil pulled down | 30 % | 70 % | 85 % | 90 % |
| tactics | run and gun | cover, peeks, search map, sneaks | + chases | + chases |
| drives | yes, sloppily | yes | yes, well | yes, best (see Driving) |
| grenades | none | smoke | smoke, gas, frag, flash | smoke, gas, frag, flash |

AI-vs-AI results (rounds to win 3, both sides and many kits, each setup played twice with
the brains swapped):

| Matchup | Matches won |
|---|---|
| new Hard vs old Hard | 21–9 |
| new Normal vs old Hard | 17–13 |
| new Easy vs old Easy | 8–12 (still easy) |
| Hard vs Normal | 20–10 |
| Normal vs Easy | 12–4 |
| Expert on foot vs Hard | 14–10 |
| Expert with car vs Hard | 12–12 |

## Testing it
- Watch a fight between two AIs:
  ```bash
  godot --path . -- --host --bot=hard --dev-self-bot=expert --auto-ready --auto-start
  ```
- `--bot-debug[=seconds]` prints its state, option scores, aim phase and drift.
- AI-vs-AI ladder, much faster than real time:
  ```bash
  godot --headless --path . --fixed-fps 60 --disable-vsync -- --host --bot=A --dev-self-bot=B --auto-ready --auto-start --quit-on-match-end --dev-kit=<kit> --bot-kit=<kit> --side=cop
  ```
  It prints `DEV: summary {...}` (kills, shots, hits, damage) at the end.
- Ram test: your character dodges the AI's car by itself and counts the hits:
  ```bash
  godot --headless --path . --fixed-fps 60 --disable-vsync -- --host --bot=expert --auto-ready --auto-start --set=start_in_vehicle:true --dev-dodger=juke --dev-dodger-time=120 --dev-dodger-home=-6,18 --bot-ram-test
  ```
  - `--dev-dodger-watch` keeps your view on the car (as a player would).
  - Styles: still, walk, strafe (sprints across the car's path, changing direction now
    and then) and juke (wanders, then sprints out of the way as the car arrives).
  - `--bot-ram-test` keeps the AI ramming instead of getting out.
  - `--drive-debug` prints the driver's state 5 times a second.
  - `--drive-set=key:value,...` overrides its driving settings.
  - It prints `RAMTEST ... hits H passes P`. 30–40 matches
  tell a 65/35 difference from noise; 55/45 needs about 400 rounds.

## Sources
- Counter-Strike bot source (ReGameDLL_CS) and CS2 `botprofile.db`: reaction queue,
  error ∝ range × (1 − skill), focus, fire gating.
- Quake III `ai_dmq3.c`: reaction gate, dodge penalty, aggression from health.
- Unreal Tournament 3 `UTBot.uc`: acquisition and hit penalties, turn rate.
- Killzone tactical position scoring and The Last of Us cover and search.
- Damián Isla, *Probabilistic Target-Tracking and Search Using Occupancy Maps* (AI Game
  Programming Wisdom 3).
- Infinite Axis Utility System (Dave Mark), as in the open-source IAUS implementations.
- Studies of FPS player reaction times (about 219 ms competitive vs 271 ms novice).
