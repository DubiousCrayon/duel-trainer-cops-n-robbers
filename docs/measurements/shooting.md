# Shooting / SMG recoil / plate use: measurements from reference clips

Clips: shooting-smg-recoil (S), shooting-smg-recoil-while-crouched (C), shooting-around-cars (K), items-putting-in-armor (A). Frame numbers are 60 fps (f = t*60).
Video note: the capture repeats frames in a 2-new/1-repeat pattern (about 40 fps of real game frames), so timings are accurate to about ±1-2 frames.
**Angle assumption:** hip hFOV is 75° at 1280 px, so f_hip = 834 px. The over-shoulder ADS zoom was **measured** at 1.22x image scale (feature tracking, S f78→f91), so f_ADS ≈ 1018 px and ADS hFOV ≈ 64°. All degrees below rest on this.
Tools used: audio-envelope autocorrelation, OpenCV LK feature tracking with a similarity fit per frame (camera motion), and pixel counting on HUD crops. Scripts are in scratchpad/tools2/.

## 1. Weapon and fire rate
- **Weapon: PDW90.** The HUD slot shows a P90-style SMG with a purple (epic) slot background and reads **50|409**, which matches the PDW90 mag of 50 in weapons.json. *Measured, high.*
- **Fire rate: 70.0 ms period = 857 RPM.** Autocorrelation of the audio gives exactly 70 ms in all three clips (S 1.95-5.6 s, C 4.1-7.7 s, K 9.45-12.0 s). The ammo counter agrees (C: 50→3 in about 190 f, 4.2 f/shot). This **matches our table (857)**. *Measured, high.*

## 2. Recoil (ADS, full 50-round mag, no visible player compensation)

> **Re-measured (later pass, 90° hFOV with 1.22× ADS, 1 px ≈ 0.073°).** Feature tracking on the rock wall, cross-checked against the compass strip and the ammo counter:
> - Vertical: 0.53°/shot easing linearly to 0.355° (7.3 → 4.85 px), about 21° in total (290 px). Standing and crouched agree within 3%.
> - Horizontal: about 1.5–2° left over the whole mag, a fixed pattern. This is treated as **0**.
> - The climb is **smooth**: every frame moves up 1–4 px, with no per-shot jumps and no punch that springs back. This is why it is easy to pull down.
> - After firing, it returns about 100% (60 ms delay, then exponential with τ ≈ 0.18 s). This overlaps with leaving ADS.
> - In-game values: vertical_deg 0.53 → vertical_end_deg 0.355, horizontal 0, recovery_rate_per_s 5.5, crouch_mult 1. The camera eases each kick in over 70 ms (player_camera.gd).
>
> The older numbers below used a 75° hFOV assumption.
Camera pitch/yaw came from tracking the rock wall, with the character and HUD masked out.

| | Standing (S) | Crouched (C) |
|---|---|---|
| Total climb over 50 shots | **18.1°** (306 px) | **17.4°** (296 px) |
| Total horizontal | 1.9° camera-left | 2.05° camera-left |
| Per-shot vertical, shots 1-5 | 0.45° | 0.43° |
| Per-shot vertical, shots 25-30 | 0.36° | 0.36° |
| Per-shot vertical, shots 45-50 | 0.31° | 0.32° |
| Per-shot horizontal (5-shot windows) | -0.01…+0.08° | 0.00…+0.09° |

- **Mostly vertical.** The camera climbs steadily (about 5.2°/s at 857 RPM). The kick per shot **decays** from about 0.45° to 0.31° across the mag. *Measured, high.*
- **Horizontal** is a small leftward drift (mean 0.04°/shot) with a wobble. The window-by-window wobble sequence is almost **identical in the standing and crouched clips** (e.g. +0.08, +0.08, 0.00, +0.04, +0.07 …), so **the pattern looks fixed (deterministic), not random**. *Measured, medium-high.*
- **Crouching makes no measurable difference** to recoil. *Measured, high.*
- **First shot vs sustained:** no extra first-shot kick. The first shots are simply the largest in the decaying curve (about 1.4x the last ones). *Measured, medium.*
- **Recovery:** firing stopped at S f322. At the same moment the player let go of ADS. The camera then returns **fully** (≥90-100% of the 18°) **on its own**: 50% by about 12 f (0.2 s), 90% by about 27 f (0.45 s), settled by about 36 f (0.6 s). It eases out, close to an exponential with τ ≈ 0.17 s after a ~3 f delay, with peak speed about 90°/s. The crouched clip matches (about 0.5 s). *Measured timing, high. That it is automatic rather than the player pulling down is **inferred, medium**: the curve is smooth and consistent across clips. I could not tell whether it is triggered by stopping fire or by leaving ADS, because both happened together.*
- **Bullet impact spread:** the dust puffs on the wall at about 10-15 m land **within about 3-5 px of the reticle centre**, even late in the mag (S f258-303, high-fps crops). That is **≤0.3° half-angle at ADS**. The puffs trail slightly *below* centre because the camera has already kicked up for the next shot. The bloomed reticle gap (below) is much wider than where the bullets actually land. *Measured, medium (the puffs are soft).*

## 3. Ammo and reload
- **Mag 50**, and reserve fell 409→359 after the reload. *Measured, high.*
- At 0 rounds the counter goes **red**, and the ammo arc next to the reticle turns red at about 10 rounds and then disappears.
- **Reload (S):** last shot f322; the reload bar appears in the weapon slot at **f335**; the ammo shows 50 at **f491**. So **reload = 156 f = 2.60 s** from bar start to refill, or 2.82 s from the last shot. The bar is a lime fill rising from the bottom of the weapon slot, and the slot loses its selected outline while reloading. The reload seems to start by itself 13 f after the mag empties (*inferred: auto-reload on empty*). *Measured, high.*
- **Crouched (C):** the bar starts at about f460, and at f574 it is about 73% full, which works out to the same 2.6 s rate. The clip ends before the reload finishes.
- No fast reload was seen. Both reloads were from an empty mag, so I could not tell whether "fast" means a tactical (partial-mag) reload.

## 4. Reticle, feedback, VFX
- **Reticle:** four short white ticks (plus shape, open centre, semi-transparent). ADS adds a **centre dot**. The **ammo arc** is a white ")" at +67 px right of centre, about 40 px tall, and it shrinks as the mag empties.
- **Bloom (measured gap from centre to inner tick end, native px):** hip at rest ±22 px (1.5°). ADS at rest ±8 px (0.45°). While firing at ADS it grows to ±12 by about 6 shots, ±20 by about 25 shots, and **±24 px (1.35°) by about 35 shots**, then plateaus. After release it shrinks back within about 0.2 s. *Measured, medium (read off zoomed sheets).* Because the impacts stay inside about 0.3°, **the gap reads as a cosmetic/"max cone" indicator; the real ADS spread is much tighter.**
- **Tracers:** bright yellow streaks run from the muzzle to the impact on a fair share of shots (e.g. S f261, f273, f282). How often (every 1-3 shots) is uncertain (*low*). **Muzzle flash:** a large orange-yellow glow at the muzzle on most frames while firing.
- **Hit markers / damage numbers:** none seen, but there were no player or NPC targets.

## 5. Shooting around cars (K)
- **Through windows: yes (medium).** With the reticle on the side windows (f250-311 and f604-704), dust plumes rise from the rock wall *behind* the car, in line with the reticle. The glass shows no shatter and no decals, only faint specks.
- **Under the car at feet:** with the reticle on the gap under the chassis (f352-374), dust kicks up on the road under the car (medium). Whether the shots continue past the car is unclear (low).
- **Car body:** hits make a small bright yellow spark flash plus a little dust. There are **no persistent decals or visible damage** on the car. Penetration through the body could not be determined (low). The car is not destructible here, which matches tuning `vehicle.destructible=false`.
- The player strafes and compensates in this clip, so it is not used for recoil numbers. RPM is again 857.

## 6. Steel plate (A)
- **How it is used:** TAB opens the BAG/EQUIPMENT panel and the player **drags the Steel Plate onto the vest slot** (f191-204, the vest slot shows a circular-arrow "apply" icon). No hotkey was seen. With 5 plates and an empty vest, **three plates were applied back to back** automatically until the vest was full. *Measured.*
- **Timing (lime progress fill rising in the plate's bag slot):** plate 1 f215→f305 = **90 f (1.50 s)**; plate 2 f323→f401 = **78 f (1.30 s)**; plate 3 f419→f497 = **78 f (1.30 s)**. There is an **18 f (0.30 s) gap** between plates, and about 10 f from drop to fill start. Each segment is granted at the frame the fill completes (vest bar steps at f305/401/497, count 5→4→3→2). *Measured, high.*
- **Amount:** **1 segment per plate**, and the vest has **3 segments**. *Measured, high.*
- **HUD animation:** the armor bar at bottom left **animates** each segment in over about 1.1 s with ease-out (e.g. 0→63 px from f305 to f372), so it trails the real value.
- The bag value text dropped by $400 per plate ($7,950→$6,750). This is *inferred* to be the bag's total item value, not a cost of applying.
- **While applying:** the weapon is holstered (slot 1 loses its highlight) and the character holds the plate to the chest. The player **stood still**, so whether you can move while applying is **not tested**.

## 7. HUD layout (fractions of 1280x720)
- Minimap top-left x 0.022-0.131, y 0.036-0.203. Compass strip top-centre y≈0.055 (x 0.39-0.62), with a waypoint distance chip below it (y≈0.087).
- Name at x 0.025, y 0.91. **Armor bar** (blue, thin, 3 segments) x 0.023-0.166, y 0.925-0.929. **Health bar** (white, thicker) x 0.023-0.166, y 0.935-0.942.
- **Weapon slots** at bottom right: slot 1 (primary, wide) x 0.672-0.742, slot 2 (pistol) x 0.745-0.815, slots 3-6 as small squares up to x 0.94; all y 0.90-0.95, with key labels 1-6 under them (y 0.97) and a TAB bag icon at x 0.97. The ammo **"mag|reserve"** sits inside the slot at bottom right. The selected slot has a yellow-green outline, and the slot background colour shows the rarity.
- The kill/chat feed is on the left at y 0.71-0.82. The "ammo arc" sits beside the reticle.

## Recommended values (PDW90 / smg class)
| key | value | basis |
|---|---|---|
| pdw90.rpm | **857** (70 ms) | measured, high |
| pdw90.mag | 50 | measured |
| smg.recoil.vertical_deg | **0.45 first → 0.31 at shot 50** (lerp, or 0.37 average) | measured |
| smg.recoil.horizontal_deg | **0.04 mean leftward bias, ±0.05 fixed wobble pattern** | measured |
| smg.recoil.pattern | fixed (deterministic), same standing and crouched | measured, med-high |
| smg.recoil.crouch_mult | 1.0 | measured |
| smg.recoil.recovery | exponential, rate ≈ 6/s (τ 0.17 s), 3 f delay, full return in about 0.5-0.6 s (peak about 90°/s). If linear: about 40°/s average | measured timing; trigger is inferred |
| smg.spread.aim (actual) | ≤0.3° half-angle, flat during the mag | measured, medium |
| reticle gap (visual) | hip 1.5°, ADS 0.45° → 1.35° after about 35 shots, back to rest in about 0.2 s | measured, medium |
| ads zoom | 1.22x (ADS hFOV ≈ 64° given 75° hip); transition about 13-15 f (0.22-0.25 s) | measured |
| pdw90.reload_time | **2.6 s** (plus about 0.2 s before auto-reload starts on empty) | measured, high |
| fast reload | none: reload time is the same with rounds left or empty (confirmed by the player) | player |
| plate.use_time | **1.3 s** (first plate in a chain 1.5 s); **0.3 s gap** between chained plates | measured, high |
| plate.segments | 1 of 3 | measured |
| plate.apply | drag onto vest in inventory; chains automatically until full; weapon holstered | measured |
| HUD armor bar fill anim | about 1.1 s ease-out per segment | measured |

**Uncertainties:** absolute degrees depend on the 75° hip FOV assumption (scale everything if the real FOV differs). It is unknown whether recovery is triggered by stopping fire or by leaving ADS. Hip-fire recoil and spread were not measured (both clips are ADS). Tracer frequency, penetration through car bodies, and moving while plating remain unverified.

Key frames: frames/key/shoot-smg-ads-reticle-hud.png, shoot-smg-end-of-mag-climb.png, shoot-smg-tracer-impact.png, shoot-cars-through-window-dust.png, item-plate-applying.png.
