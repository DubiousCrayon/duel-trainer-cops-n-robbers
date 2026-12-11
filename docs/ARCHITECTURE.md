# Architecture

## Engine
Godot 4.8 (GDScript), Jolt physics, 60 physics ticks per second.

## Folders
```
data/            All gameplay numbers (JSON). Edit these to tune; no code changes needed.
scenes/          Scenes. Menus are built in code; main.tscn is the root.
scripts/
  autoload/      Global singletons, loaded at startup:
    data.gd          Loads data/*.json, merges tuning overrides, swaps in host's tables online.
    settings.gd      This PC's settings: keybinds, sensitivity, name. user://settings.cfg
    net.gd           Host/join over ENet, lobby (names, ready, loadouts).
    match_manager.gd Match flow and scoring, run by the host and mirrored to the joiner.
  combat/        Pure rules (no scenes, no networking), unit-tested:
    ballistics.gd    Damage falloff, headshots, spread, lead calculation.
    health_state.gd  Health + armor (armor first, gas bypass, plates, Bastion reduction).
    item_user.gd     Using heals/plates: use time, move/jump cancel, cooldowns, heal-over-time.
    exit_damage.gd   Damage for bailing out of a moving car.
    loadout.gd       Loadout format + host-side validation against match limits.
  match/match_rules.gd  Scoring for Rounds and Kills modes.
  ui/            Menus (main menu, settings/keybinds, lobby).
  game/          In-match scenes. Currently a placeholder arena that tests match flow.
tests/run_tests.gd  Headless unit tests.
docs/           This file and the video checklist.
```

## Fairness: both players use identical numbers
When the joiner connects, the host sends its full data tables and match settings.
The joiner's game runs on those until they leave. The lobby shows a short "Data"
fingerprint so you can confirm you're on the same numbers. The game version must
match too, or the join is refused.

## Networking model (planned for gameplay)
Two players with a direct connection through Tailscale, so latency is low. The model
is chosen so neither player gets a "host advantage" in feel:

- **Movement**: each player simulates their own character and car locally (no input
  delay), and sends its state 60×/s. The other side interpolates about 50 ms behind.
- **Car collisions/pushing**: the host runs the authoritative physics for car-vs-car
  contact and sends the result; that's where host/joiner can briefly disagree, so
  it's kept to car contact only.
- **Shooting**: the shooter's game spawns the bullet instantly, so it looks and feels
  immediate. The host also simulates every bullet and decides hits using a short
  position history (rewound by the shooter's ping), so a shot that hit on your
  screen counts.
- **Damage, deaths, items, scoring**: decided only by the host, then broadcast.

## What is built vs. waiting on video
| Built and tested | Waiting on gameplay video |
|---|---|
| All weapon/armor/heal/car/grenade data | Third-person camera position, ADS zoom, first-person sights |
| Damage, falloff, headshots, armor, gas | On-foot movement feel (accel, jump, crouch) |
| Heal/plate timings, cancel rules, cooldowns | Car handling (grip, drift, braking) |
| Bail-out damage curve | Recoil patterns, bullet speed, spread feel |
| Match modes, timers, scoring, rematch | Knockdown, enter/exit animations |
| Host/join, lobby, loadouts, match settings | Arena layout scale (gas station, roads, bushes) |
| Rebindable keys, sensitivity, FOV | Grenade throw arc, smoke/gas cloud size |
