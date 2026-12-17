# Asset credits

Everything in `assets/` is free to use. None of it comes from ROB RUN.

| Asset | Source | Licence |
|---|---|---|
| Sky: hilly_terrain_01_puresky (2k HDR) | Poly Haven, polyhaven.com | CC0 |
| Character body, eyes, eyebrows, hair (Universal Base Characters, "Superhero Male" + "Simple Parted" hair) | Quaternius, quaternius.com | CC0 |
| Character animations (Universal Animation Library 1 and 2, Standard) | Quaternius, quaternius.com | CC0 |
| Gun models (Ultimate Gun Pack: 17 of the guns) | Quaternius, quaternius.com | CC0 |
| Textures: asphalt_02, clean_asphalt, brushed_concrete, concrete_wall_008, white_stucco, coast_sand_01 (1k: diffuse, normal, roughness) | Poly Haven, polyhaven.com | CC0 |
| Car textures: fabric_leather_02, poly_wool_herringbone, metal_plate (downscaled to 512: diffuse, normal, roughness) | Poly Haven, polyhaven.com | CC0 |
| Armour plate texture: blue_metal_plate (cropped, greyscaled and downscaled to 512: diffuse, normal, roughness; tinted steel grey or gold in the game) | Poly Haven, polyhaven.com | CC0 |
| Gunshots (cut from AR-15, AK-47, Tikka T3, SKS, Carl Gustav M45, PPSh-41, Benelli Nova, Winchester Model 12, CD shotgun, Walther PPQ, S&W 642, 1911 recordings) | "Free Firearm Sound Library", Ben Jaszczak and contributors, via opengameart.org | CC0 |
| Reload sounds | "Gun reload sounds", SpringySpringo, opengameart.org | CC0 |
| Car door open/close, old shared engine loop (fallback) | "Car Sound Effects Pack (Low Quality)", GGBotNet, opengameart.org | CC0 |
| Car crash | "Crash Collision", qubodup, opengameart.org | CC0 |
| Footsteps | "Footsteps", GboxMikeFozzy, opengameart.org | CC0 |

`assets/characters/body/clothing_mask.png` and `clothed.gdshader` are made for this
project (the mask is baked by `tools/bake_clothing_mask.py`).

`assets/audio/fx/` (hit marker, headshot, kill, bullet impacts, tyre squeal) is synthesised
for this project by `tools/synth_fx_sounds.py`. Gunshots were trimmed to one shot and
normalised with `tools/cut_gun_sound.py`. The grenade sounds in the same folder (frag and
flash bangs, ear ringing, bounce, pin, canister hiss) are synthesised for this project by
`tools/synth_grenade_sounds.py`.

`assets/audio/car/engine_<car>.ogg` (one engine per car, plus a separate idle for the
supercar) is synthesised for this project
by `tools/engine_synth.py`. Tyre tread, grilles and the paint's orange-peel ripple are
drawn in code (`scripts/game/car_look.gd`).

`assets/fonts/Oswald.ttf` is Oswald by Vernon Adams, Kalapi Gajjar and Cyreal, under the
SIL Open Font License 1.1 (`assets/fonts/OFL.txt`), from the google/fonts repository.
Free to bundle with the game.

CC0 means public domain: no attribution required. It's listed here anyway so we know
where each file came from.
