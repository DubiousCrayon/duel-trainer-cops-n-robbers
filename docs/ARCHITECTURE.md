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
    car_model.gd     Arcade driving model (acceleration, brakes, grip and drift), engine gears for sound.
    car_shape.gd     Each car's size, seat, door and bullet boxes (CarShape.of(vehicle_id)).
    drive_math.gd    The AI driver's maths: intercept, proportional navigation, steering, dodge reach.
    blast.gd         Frag damage falloff and how long a flash blinds and deafens.
    weapon_state.gd  Magazine, reloads, fire rate, bloom and recoil pattern for one gun.
    hit_test.gd      Bullet vs player hit volumes (head sphere + body cylinder).
    loadout.gd       Loadout format + host-side validation against match limits.
  match/match_rules.gd  Scoring for Rounds and Kills modes.
  match/match_stats.gd  Host-side record of the match (hits, damage, kills, items, rounds) for the summary.
  ui/            Screens and the look:
    ui.gd            Theme (Oswald font, dark panels, lime accents, rarity tiles) + builders.
    icons.gd         Autoload "Icons": renders guns, vests, cars and items into tile pictures.
    main_menu.gd     Title screen over menu_stage.gd (cop, robber and cars in a little 3D scene).
    lobby.gd         Clickable cop / robber seats (Net.request_side), match settings, how loadouts work, ready / start.
    loadout_picker.gd Cop: "Select equipment" kit cards in the countdown before each round.
    robber_loadout.gd Robber: "Gear up" loadout builder (slots + stash) in the same countdown.
    settings_menu.gd Mouse, view, sound and keybinds.
    post_match.gd    Post-match summary (sent by the host with MATCH_END); back to lobby.
    hud.gd           In-match HUD: compass, scoreboard, health/armour, slots with pictures.
  game/          In-match nodes, built in code:
    arena.gd         The match: world, players, cars, HUD, pause menu; car entry/exit.
    player.gd        On-foot character, driving input, item/grenade keys, knockdowns.
    held_item.gd     Hand-held models for pouch items and grenades (primitives).
    player_camera.gd Over-the-shoulder camera, plus the orbit camera while driving.
    car.gd           A car (physics body), its network sync, pushing and ramming.
    car_look.gd      How a car looks: a body style per model (hatchback, sedan, van, pickup,
                     muscle car, supercar), lofted body, rimmed wheels that roll and steer,
                     mirrors, lights, textured seats/tyres; rental, model or police paint.
    combat.gd        Bullets, hits, health, healing items (host decides).
    grenades.gd      Smoke, gas, frag and flash grenades: flight, clouds, blasts, their sounds.
    sound_cues.gd    Sound visualisation: noise sources -> HUD direction icons (data/sounds.json).
    character_rig.gd The animated person: CC0 body, painted-on clothes, AnimationTree from the
                     CC0 animation library, arm IK for long guns.
    outfit_gear.gd   Cop (first player) and robber (second) looks: clothes colours plus vest,
                     cap, headset / beanie, mask, backpack pinned to bones.
    gun_model.gd     A weapon's 3D model sized to real length; grip, foregrip, stock and muzzle points.
    effects.gd       Bullet impacts (dust, sparks, blood, holes), muzzle flash, tyre smoke, skid marks.
    game_audio.gd    Positional sound pool: gunshots (near/far by distance), impacts, footsteps, reloads,
                     doors, crashes, hit markers; car engine/squeal loops; master limiter.
                     Volumes and ranges live in data/sounds.json "audio".
    bot_brain.gd     The AI opponent's brain (host only): sees/hears you (with a reaction-time
                     delay), scores its options (fight, push, retreat, heal, search), presses its
                     Player's buttons and turns its view. See docs/AI.md.
    bot_aim.gd       The AI's aim: Fitts'-law flick, corrections, tracking with drift and focus,
                     recoil pull-down.
    bot_tactics.gd   Where to fight from (cover/peek spot scoring), where to hide, grenade arcs.
    bot_search.gd    Occupancy map: where you might be when it can't see you.
    bot_driver.gd    Every AI's driving (skill per difficulty): chase on the car navmesh with
                     obstacle avoidance, predictive rams, recovery after a miss, unstick, bail.
    dev_dodger.gd    Test only (--dev-dodger): your character dodges the AI's car and counts rams.
    bot_nav.gd       Walkable map for the AI, baked from the map's static colliders + floor;
                     a wider one on its own map for driving.
    bush_mesh.gd     The one bush shape, built per size.
    surfaces.gd      Textured map materials (asphalt, concrete, stucco...), world-space mapped.
    world_kit.gd     Base for maps: sky, sun, ground, boxes, hooks for glass and bushes.
    gas_station.gd   The duel map: city block, gas station, road, stadium wall.
    training_yard.gd Grey-box test map with a 1 m checker floor.
tests/run_tests.gd  Headless unit tests.
tools/bake_clothing_mask.py  Rebuilds assets/characters/body/clothing_mask.png from the body model.
tools/cut_gun_sound.py       Trims one shot out of a firearm recording: src dst seconds [gain_db].
tools/synth_fx_sounds.py     Rebuilds assets/audio/fx/*.ogg from scratch: out_dir.
assets/         Free (CC0) art; see assets/CREDITS.md.
docs/           This file and the video checklist.
```

## The AI opponent
The AI is an extra entry in `Net.players` (id `Net.BOT_ID`) that the host simulates, like
its own player. Its Player node is "local" on the host but has a BotBrain child. Player reads
every button through `_pressed()` / `_just_pressed()` / `_move_input()` / `press()`, which
ask the brain instead of the keyboard. The bot has its own PlayerCamera (not on screen), so
aiming, the crosshair ray and recoil work exactly as for a person. `Net.sim_peer(id)` maps
the bot to the host for network authority (its player and car). Joins are refused while the
AI is in the lobby. Tuning: data/bots.json. How it plays and how to test it: docs/AI.md.

## Fairness: both players use identical numbers
When the joiner connects, the host sends its full data tables and match settings.
The joiner's game runs on those until they leave. The lobby shows a short "Data"
fingerprint so you can confirm you're on the same numbers. The game version must
match too, or the join is refused.

## Networking model
Two players with a direct connection through Tailscale, so latency is low. The model
is chosen so neither player gets a "host advantage" in feel:

- **Movement**: each player simulates their own character locally (no input
  delay), and sends its state 60×/s. The other side shows it 100 ms behind, smoothed.
- **Cars**: whoever last drove a car simulates it (its owner at the start of each
  round) and sends its state 60×/s. The other game shows a physics copy that follows
  those updates, so cars bump into it with equal mass. When you push the other car,
  your game tells its simulator, which moves it along with your bumper.
  Getting in goes through the host so two people can't take the same seat.
- **Ramming**: the driver's game sees the person in front of the car and tells their
  game to fall over; nobody takes damage from a ram.
- **Shooting**: the shooter's game spawns the bullet instantly, so it looks and feels
  immediate. The host also simulates every bullet and decides hits using a short
  position history (rewound by the shooter's ping), so a shot that hit on your
  screen counts.
- **Damage, deaths, items, scoring**: decided only by the host, then broadcast.

## Measurements
Gameplay values are calibrated from the reference clips. See [MEASUREMENTS.md](MEASUREMENTS.md).

## Sound cues
Anything that makes noise is a "cue": a kind (`footsteps`, `car_engine`, ...), a position
and a hearing radius. Nodes in the group `sound_source` report theirs every frame through
`sound_cues(out)` (Player, Car). One-off noises call `arena.sound_cues.emit(...)`. The HUD
draws an icon on a ring around the crosshair for every cue within earshot, skipping your
own. Kinds, icons and distances are in `data/sounds.json`. A new sound means a new kind
there, plus a source that reports it; the HUD needs no changes (an unknown icon is a dot).
The cues are worked out on each machine from the player and car state the two games
already share, so they add no network traffic.

## Characters and guns
`CharacterRig` is built in code from `assets/characters`. Player feeds it what the
character is doing each frame (speed, crouch, airborne, aiming, pitch, driving, dead,
knocked) from its own state or from the other player's snapshots, and calls
`play_action()` for reload, heal and throw. The library only has pistol poses, so for
long guns the stock goes in the right shoulder and two-bone IK puts both hands on the
gun (`HandTurn` then turns each hand onto its grip). Pistols ride in the right hand.
The gun always points where the player aims, so it lines up with the shot.

Each weapon names its model in `data/weapons.json` (`model`, optional `model_len_m`,
`grip_frac`, `fore_frac`). The other player's game shows the right gun from their
loadout plus a state flag for which slot is out.

