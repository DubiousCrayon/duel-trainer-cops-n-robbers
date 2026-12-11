# Movement feel: moving-on-foot.mp4 + movement-sprinting-and-jumping-w-turns.mp4

Frame numbers are at 60 fps. "J" means the jump clip and "F" means the on-foot clip. Working images are in `frames/move/`. Key frames are in `frames/key/move-*.png`.

**What the character holds.** In J it is an SMG (slot 1, 50/409). It is held low in one hand while sprinting and at the ready while idle. In F it is a pistol (slot 2), used when aiming late in the clip. In both clips a large duffel bag is slung on the back. So the speed reference is the **weapon value, 6.13 m/s**. The bag might add a carry penalty, but none was visible.

**Method notes.** Footstep audio is buried under ambient sound, and the autocorrelation gave nothing useful. Optical flow on the ground failed on the textureless asphalt and was confused by the HUD. The usable tools were:
- 60 fps crops of the character, read by eye.
- Phase correlation of the background's vertical shift. The camera follows the character rigidly in height, so in a jump the background traces a clean parabola. This works when the camera is not yawing.

## 1. States and speeds

| State | Seen | Evidence | Speed |
|---|---|---|---|
| Sprint (default fast move, arms pumping, gun low) | J most of the clip; F f640-750 | Full stride cycle about 22-26 f (about 4.6-5 steps/s), read from 60 fps crops (J f799-830, F f676-694) | 6.13 m/s (given) |
| Walk / slow move (arms hanging) | F f1040-1420, f1600-1760 | Full cycle **48 f** (right-foot lifts at f1215 and f1263, i.e. 2.5 steps/s). Also seen in the autocorrelation at 6.5-8 s, 20-22 s and 27-28 s | **Inferred 0.30-0.45 x sprint, about 1.9-2.8 m/s** (low confidence) |
| ADS / aimed move (pistol, tight over-shoulder camera) | F f1830-1990 | Body squares to the camera, slow shuffle | Not measurable (low) |
| Crouch | J f846-884 | See section 5 | Crouch-walk not measurable |
| Separate jog state | Not clearly seen | | |

The walk speed is inferred from cadence only. Walk cadence is 0.5x sprint cadence, and the walk step is assumed to be about 0.6-0.75x as long as a sprint step (sprint step = 6.13 / 4.8 ≈ 1.3 m). The direct distance measurements I tried (approaching a van) failed because the path was not straight toward it.

## 2. Acceleration and deceleration (inferred, low-med confidence)

- **Start:** J f132, landing from a standing jump. The character is in full sprint stride within about 2 steps, roughly 15-20 f (0.25-0.33 s). There is no visible wind-up or lean-in animation.
- **Stop:** no clean sprint-to-stop on flat ground appears in either clip. In J f870-900 the character is near-stationary right after crouching, with no visible slide. In F around f1420-1440 the walk-to-stop at a car door shows no momentum carry.
- **Recommendation:** quick but not instant, about 0.2 s to reach full speed and about 0.15 s to stop, with no slide.

## 3. Turning and facing (measured, med-high confidence)

- **Free-look / orient-to-movement.** The camera and body are independent while not aiming. Examples:
  - In J f800-830 the character runs straight toward the camera for more than 0.5 s (`move-freelook-run-toward-cam-f810.png`).
  - In J f630-650 and F f664-690 the character runs sideways across the screen while the camera holds still.
- **Backward input means turning around and running.** No backpedal animation was seen at speed.
- **Body rotation is fast but not instant.**
  - J f437-446: about 135° in about 9-10 f.
  - F f664-677: about 90° in about 10 f.
  - That is roughly **720-900°/s** of yaw slerp. The travel direction looks like it snaps with the input, with no visible turning radius or arc. The short visual lag is mesh rotation only.
- **Aiming:** when aiming (F f1830+), the body aligns to the camera yaw and the camera zooms to a tight right-shoulder view. This matches the "align only when aiming or shooting" model.

## 4. Jump (airtime measured with high confidence; height inferred)

Background vertical shift traces a clean parabola in two jumps:

- **Jump 1 (standing):** J takeoff f90/91, apex f110-111, landing f132/133. That is **42 f = 0.70 s**, rising and falling over about 21 f each. The parabola is symmetric, which means the camera follows rigidly with no smoothing. See `move-jump-apex-f110.png`.
- **Jump 2 (from running):** J takeoff about f142, apex about f157-158, landing about f181-183. That is about **40 f**. The camera yaw adds noise to this one.
- **Further jumps:** J around f546 and f696-730 (the second one mid-turn) show the same tuck pose for about 30+ f. These were not timed precisely.

Derived values:
- **Jump velocity:** v = g·t/2 = 9.8 × 0.35 = **3.43 m/s**.
- **Apex height:** v²/2g = **0.60 m**, i.e. one-third of character height.
  - This is consistent with parallax. Mid-distance objects shift 56 px against 17 px for far ones, which is plausible for about 0.6 m of rise with a 7-8 m reference depth and an assumed 80-90° FOV.
  - There is no independent absolute height check, so g = 9.8 is kept as an assumption.

Behaviour:
- **Repeat jumps:** the gap from Jump 1 landing to Jump 2 takeoff is **10 f (0.17 s)**. Repeat jumps are allowed with at most a tiny cooldown or landing lock.
- **Landing:** no visible slowdown, and the character keeps running immediately.
- **Horizontal speed in the air:** appears kept. In Jump 2 and the f696 mid-turn jump the scenery keeps approaching at running pace (med-low confidence).
- **Air control:** not determinable. Assume low.

## 5. Crouch (J f846-884; med confidence on timing)

- **Crouch-down:** entered straight out of a sprint or landing. The pose goes from upright at f846 to a fully low, weapon-forward crouch by f855-856, i.e. **about 10 f (0.17 s)**. See `move-crouch-f866.png`.
- **Stand-up:** f880 to f890, about **10 f (0.17 s)**.
- **Camera:** the character's head stays at the same screen position while crouched, so the camera height follows the crouch. The visible drop is about 0.4-0.6 m (inferred).
- **Movement while crouched:** small and slow. Speed could not be measured.

## 6. Strafing and backpedal

- Not seen as separate animations outside ADS. In free-look, every direction is a forward run with the body rotated.
- ADS movement squares the body to the camera, which implies strafe and backpedal. Their speed was not measurable.

## 7. Gameplay-relevant animation notes

- **Sprint is the default fast movement and has no stamina.** The weapon is held low in one hand (SMG) and is not raised while sprinting.
- **Aiming switches to over-shoulder strafe movement.** The camera zooms closer and the body locks to the camera. Sprint arm-pumping is absent while aiming, so aiming probably blocks sprint (inferred).
- **Jump pose:** one knee tucked, about 20 f up and 20 f down. The landing goes straight back into the run.

## Recommended values

| Key | Value | Basis | Confidence |
|---|---|---|---|
| player.sprint_speed.weapon | 6.13 | given | — |
| player.walk_speed | **2.4** (range 1.9-2.8; was 3.6) | inferred from cadence ratio | low |
| player.crouch_walk_speed | 1.8 (keep below walk; was 2.2) | not measured | low |
| player.ads_speed_mult | 0.5-0.6 (keep 0.6) | not measured | low |
| player.ads_blocks_sprint | true | inferred | med |
| player.jump_velocity | **3.43** (was 4.6) | airtime 0.70 s with g 9.8 | high for airtime, med for velocity |
| player.gravity | 9.8 (implied apex 0.60 m) | assumed | med |
| player.jump_cooldown_s | ≤0.15 (allow bunny hop) | 10 f gap measured | med |
| player.air_control | 0.2-0.3 (keep ground speed, little steering) | inferred | low |
| player.landing_slowdown | none | observed | med |
| player.accel_time_s | 0.2 | inferred | low-med |
| player.decel_time_s | 0.15, no slide | inferred | low-med |
| player.facing_mode | orient-to-movement; align to camera only while aiming or shooting | measured | high |
| player.turn_rate_deg_s | 720-900 (mesh yaw slerp); movement direction instant | measured | med |
| player.crouch_transition_s | 0.17 down, 0.17 up | measured | med |
| player.crouch_camera_drop_m | about 0.5 | inferred | low |
