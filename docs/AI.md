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
- **Gas.** It always walks out of gas clouds. With `grenades` 2 it also gases you when it
  can see you sitting still healing, plating or crouched behind low cover for over a
  second (8–26 m, 7–11 s cooldown).

## Searching (`bot_search.gd`)
An occupancy map (Damián Isla's technique) on 2.5 m cells:
- When it loses you, the chance sits where you were, plus some where you were heading.
- Every 0.25 s the chance spreads to neighbouring cells, but not through walls.
- Cells it can see are emptied.
- Sounds add a fuzzy blob (σ = 12 % of the distance).
- It walks to the likeliest cell, weighed by distance. Arriving, or finding it can't reach a
  cell, empties that area.
- `tactics` ≥ 2 (`sneak`): near where it expects you, it walks (quieter) with sights up.
- `grenades` 2: it gases a spot you vanished into 0.8–8 s ago if it's sure you're still
  there (≥ 40 % of the map's chance within 5 m), at 8–26 m, with a 7–11 s cooldown.

## Cars (Expert, `bot_driver.gd`)
- **Chase:** follows the navmesh to where it thinks you are.
- **Seeing a car:** every level sees you in a car from any direction if the car itself is
  in its line of sight (roof, nose or tail).
- **Ram:** on foot, only when you're not looking at its car (or it's already within 12 m).
  In a car, always: it T-bones your car, aiming where your car will be.
- **Bail out:** brakes below the no-damage speed and gets out when any of these happen:
  - you spot it within 40 m;
  - it rams you;
  - it's shot for 30+ health and armour behind the wheel;
  - it misses 2 passes;
  - it gets stuck;
  - you're in a car within 22 m and it has rammed you twice with your car slowed, or once
    with your car stopped (or 4 hits whatever).
- **Getting out:** before stopping it swings the car so its door (driver side, left) faces
  away from you, so it steps out behind the car. If you're watching from 9–45 m and it
  carries smoke, it throws smoke between you as soon as it's out.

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
| tactics | run and gun | cover, peeks, search map, sneaks | + chases | + drives |
| grenades | none | smoke | smoke + gas | smoke + gas |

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
  It prints `DEV: summary {...}` (kills, shots, hits, damage) at the end. 30–40 matches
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
