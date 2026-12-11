# Cars: handling, camera, enter/exit, exit damage, ramming, pushing

Clips: `cars-*.mp4` (60 fps). Frame refs are `f` = clip frame at 60 fps.
Key frames: `frames/key/car-chase-cam-top-speed.png`, `car-exit-hold-ring.png`, `car-exit-damage-at-87kmh.png`, `car-ram-knockdown.png`, `car-drift-turn.png`.

**The HUD has no speedometer** (high). The only HUD elements are the minimap, compass, health bar (plus armor segments when you wear armor), chat and hotbar. So every speed below is **inferred**. I used two methods:
- **(a) Lane-dash period.** I made slit-scan images (one screen row stacked over time) and timed the dashes. I assumed one dash plus its gap is 12 m, the US standard of 3 m + 9 m. The measured dash:cycle ratio of about 0.28 fits that.
- **(b) Ground-plane geometry.** I took camera height from the car's on-screen width (a car 1.75 m wide gives the scale), then timed road features between screen rows 610 and 715. This needs a focal length. The f = 736 px (hFOV about 82°) that makes (a) and (b) agree also gives a sensible camera height.

At top speed the two methods agree within 1% (31.7 vs 32 m/s). **All absolute speeds are ±15–20%, but ratios between them are better.** The in-game name of the rental is **"FUKUROU SPARK"** (it appears in the interaction prompt). It is most likely our **Fukurou Tensa (30/40/30)**.

## 1. Speed, acceleration, braking (rental)
| quantity | value | method / frames | conf. |
|---|---|---|---|
| Moving from rest | f50 (t=0.83) | slit, brake clip | high |
| Dash period → speed | 50f@t2.9 = 52 km/h; 40f@3.6 = 65; 34f@4.2 = 76; 31f@4.8 = 84; 30f@5.3–5.8 = 86; 27f@6.75 = 96; 25f@7.2 = 104; then a 22.5–23f plateau from about t=8.0 | slit y=600 | med |
| **Top speed** | **about 115 km/h (32 m/s)**. Confirmed 3 times: brake clip t=8–11.6, exit clip t=28–30 (116 km/h), turn clip t=8.5–9 | (a)+(b) | med (±15%) |
| 0→50 km/h | about 2.0 s | | med-low |
| **0→100 km/h** | **about 6.2 s** | | med-low |
| 0→top | about 7.2 s. The curve is close to exponential: roughly 7 m/s² at first, 3.5 m/s² near the top | | med-low |
| **Braking from top speed** | Brake lights come on around f700; the car is fully stopped around f905–915. That is **about 3.4 s, so about 9–10 m/s² (about 1 g), over roughly 50–55 m**. Long black skid marks show the wheels lock or slide. The driver also steered right while braking and looked around with the camera, so the data is messy. | brake clip t=11.6–15.2 | low-med |
| Handbrake | Not isolated. The turn clip's smoky, sideways slides (t=13.0–13.6 and t=17.0–17.8) look like handbrake or lift-off drifts | | low |

## 2. Turning at speed
- **It slides, it does not grip** (high). In every fast corner the body yaws 20–30° past the direction of travel. In the hard turns it goes 60–90° sideways (t=13.2 and t=17.2, frame `car-drift-turn.png`), with tyre smoke and skid marks. This is **oversteer, arcade drift**.
- Sweeper at t=6.8–7.8: heading changes about 80° in about 1.0 s at about 70–90 km/h. That gives an **effective path radius of about 15–20 m**, which only works because the car is sliding (lateral g far above a real grip limit) (low).
- **Speed loss in a slide:** from about 95 km/h before to about 72 km/h mid-slide, about 25% lost. The car is back at full speed about 1.5 s later (lag method, turn clip t=6–9) (low-med).
- Body roll: a small lean is visible (t=7.1–7.3). No suspension pitch was seen at the brake light (low).
- Steering response: I could not see input timing. Yaw builds over about 0.2–0.3 s after the turn starts (low).

## 3. Car camera
- **Orbit camera with free mouse-look while driving** (high). While braking (brake clip f702–f816) the player swung the camera right round to the front of the car. When there is no mouse input, the camera returns behind the car with a lag of about **0.3–0.5 s**. During drifts the car is seen in near-profile for about 0.5 s (turn clip t=13.0–13.6) (med).
- **It pulls back (and/or widens FOV) with speed** (high, from the car's on-screen width):

| speed | car width on screen | distance to rear bumper* |
|---|---|---|
| 0 | about 240 px | about 5.4 m |
| 50 km/h | 217 px | about 5.9 m |
| 87 km/h | 180 px | about 7.2 m |
| 115 km/h | 162–168 px | about 8.0 m |

  *Assumes f = 736 px. That is hFOV 82°, or **vertical FOV about 52° (the Godot default, keep-height)**.
- Camera height about **2.4 m above the ground**. This does not depend on the FOV assumption (computed from the car's width and the horizon). Pitch is about 5° down (horizon at y≈300 of 720). The car sits a little below screen centre (bumper at y≈560–595). Pitching the camera down raises it on the orbit (the hit clip gives about 3.7 m height when looking down).

## 4. Getting in and out (`getting-in-n-out`, `getting-out-damage`)
- **Get-in prompt** ("FUKUROU SPARK – E Get In") shows near the driver door. It also showed at the driver-side front fender, so the radius is about 2 m. The trunk (Open / Take Cargo / Modification) and the hood (Open) have their own prompts. Every entry was by the **driver door (car's left; the cars are left-hand drive)** (med).
- **Entry is a tap and is nearly instant.** The player standing at the door (f305 / f428) **snaps into the seat within 2–5 frames** (f310 / f430). The door-close animation then plays and the camera swings behind the car (f430→f460). The car can drive from about **0.3–0.5 s** after the press (med).
- **Exit is a hold of E.** A circular hold ring appears and fills in **about 28–30 frames (0.5 s)**. The player appears outside **about 8–10 frames later**. From when the ring first shows to the player being outside: f471→509, f688→725 and f1782→1822. That is **37–40 frames, about 0.63 s**, the same at 0 km/h and at top speed (high). Frame: `car-exit-hold-ring.png`.
- The player **appears next to the driver door with the door left open**. The camera blends to the on-foot view in about 10 frames. **The player keeps control and lands running, with no ragdoll or stumble even at 116 km/h** (high). The empty car keeps rolling and slows over a few seconds.
- **Exit damage.** No armor was worn, so the health bar alone was read by pixel-fill. The red "chip" trail drains over about 1.2 s.

| exit | speed at exit | HP before → after | damage | conf. |
|---|---|---|---|---|
| t=3.75 (f225) | about 0–10 km/h (the car stops next to the player right away) | 100 → 100 | 0 | med |
| t=12.12 (f726) | **about 87 km/h** (about 0.75 of top) | 100 → 58 | **42** | med (speed ±15%) |
| t=30.40 (f1824) | **about 116 km/h** (about top speed) | 100 → 27 | **73** | med (speed ±15%) |

  The two damaging points fit **damage ≈ 0.0055 × v_kmh²** almost exactly (k = 0.00555 and 0.00543), i.e. damage scales with speed squared. A linear fit with a threshold (1.07 × (v − 48 km/h)) also matches both points, but it would give 0 at 48 km/h. The data cannot separate the two; I prefer the v² law.

  The rental at full speed is **not lethal at 100 HP**. Whether armor absorbs exit damage is **unknown**.
- Health regeneration (seen incidentally): after the 42-damage exit, health stayed flat for about 4.9 s (t=12.15→17.0), then rose about **16 HP/s** to full by t=19.7. It could be passive regeneration or a heal item (low).

## 5. Ramming a player (`getting-knocked-down`, `hitting-another-player`)
- **No damage.** Armor (3 blue segments) and health were unchanged before and after the hit (high).
- Clip 1 (victim's view), car at moderate speed (est. 20–35 km/h): contact at **f74**. The victim is scooped onto the hood and rolls over it as a ragdoll (f78–106), lands beside or behind the car (f110), plays a get-up animation (f114–f170), is upright at f171, and the **camera snaps back to normal behind the player at f180**. So: **impact → control = 106 f = 1.77 s**, about 0.6 s airborne plus about 1.0 s on the ground and getting up (med-high).
- Clip 2 (driver's view), car at about **35–40 km/h** (lag method): contact at **f219–221**. The victim is flung away tumbling, with a dust trail, about **10–15 m** (2–3 car lengths beyond the car) (low). He is standing again at about **f340 (about 2.0 s)**.
- While down the victim cannot move or aim. The weapon stays in hand and the crosshair stays on screen. The car is barely slowed by the hit.

## 6. Pushing a stationary rental
- The approach was about 70–90 km/h (low). On contact (f383–396, sparks) **the pusher's speed drops to about 45–50% instantly**: the slit lag went from about 2.4 to about 5.5 frames. That is exactly an **equal-mass, perfectly inelastic** collision (med).
- The parked car then **stays glued to the front bumper**, pushed straight for about 3.5 s (t=6.5→10). It **barely rotates**. Fence panels it hits fall over (physics props). The pusher slowly gains speed again while pushing (lag 5.5 → 3.9).
- When the pusher steers off (t≈10.0), the pushed car **stops within about 0.8 s**: a parked car has high friction, as if braked (med).

## 7. Other observations
- Cars knock over light props (fence panels). I did not see poles or getting stuck.
- At low speed, car contact with a player gives the same scoop-onto-hood knockdown (clip 1). I did not see a minimum speed.

## Recommended values
Measured values are marked (M). Values inferred from assumptions are marked (I).
```
vehicle.enter_is_instant: true                   # (M) seat snap ≤5 f; door/camera anim 0.3-0.5 s before driving
vehicle.enter_radius_m: 2.0                      # (I) prompt shown at front fender too
vehicle.enter_only_at_doors: true; exit_side: driver (left) # (M)
vehicle.exit_hold_s: 0.5                          # (M) hold ring fill
vehicle.exit_time_s: 0.63                         # (M) press → on foot (hold + ~0.13 s)
vehicle.exit_keeps_control: true                  # (M) no stumble at 116 km/h
vehicle.exit_damage: model "k*v_kmh^2", k=0.0055  # (M pts, I law) 87→42, 116→73
  curve points (km/h→dmg): 20→0, 50→14, 87→42, 116→73, 135→100 (lethal, extrapolated)
  safe_speed_kmh: ~20 (I); ignores_armor: unknown
vehicle.ram.knockdown_s: 1.8                     # (M) 1.77 s scoop; ~2.0 s when flung far
vehicle.ram.ragdoll_s: 0.6-0.8, getup_s: 1.0     # (M)
vehicle.ram.damage: 0                            # (M)
vehicle.ram.fling: ~10-15 m at ~37 km/h          # (I, low)
rental (Fukurou Tensa?) top_speed_kmh: 115       # (I ±15%)
rental zero_to_100_kmh_s: 6.2 ; zero_to_50: 2.0  # (I)
brake_decel_mps2: 9.5 (≈55 m from 115 km/h)      # (I, low-med)
steer: drift/oversteer; slip angle 20-30° in sweepers, 60-90° in hard turns;
  ~80°/s yaw at 80 km/h, ~25% speed loss mid-slide; low lateral grip at rear
vehicle_rating_map suggestion (if rental = Tensa 30/40/30):
  top_speed_kmh at_0=70, at_100=220 ; zero_to_100_kmh_s at_0=9.0, at_100=2.5
car_camera: orbit (free look), auto-recentre lag 0.3-0.5 s, height 2.4 m,
  pitch -5°, distance 5.4 m @0 → 8.0 m @115 km/h (linear in speed), vFOV ≈52° (I)
push: equal mass, inelastic (pusher loses ~50% speed), parked car friction high
```
**Uncertainties.** All absolute speeds and distances depend on the 12 m dash assumption, which is the same as assuming FOV ≈ 82° horizontal. Braking start time is approximate. I have no data for the other cars. Whether armor absorbs exit damage is untested.
