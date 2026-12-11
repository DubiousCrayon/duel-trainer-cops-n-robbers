# Camera, aiming, reticle, bushes (camera-and-aiming.mp4, bush-visuals-mechanics.mp4)

Frame refs are 60 fps frame numbers (f) and clip seconds (t). Screen positions are fractions of 1280x720.
**M** = measured, **I** = inferred or estimated.

## 1. Default third-person framing (hip, right shoulder)
- **M** Default is the **right shoulder**: the character sits left of centre. Head centre is about (0.39, 0.46), torso centre about x 0.39. The frame cuts the body at about mid-thigh, so the camera is close (f240, f3600). Confidence: high.
- **M** The reticle is at the exact screen centre (640,360). Confidence: high.
- **M Horizontal FOV is about 90° (±5°), so focal length is about 640 px and vertical FOV is about 59°.** Method: the compass strip at the top is linear at 2.33 px per degree (15° labels 35 px apart). I compared its shift with how far very distant rock silhouettes moved in pure-yaw pairs:
  - f36→f66: the compass moved 16 px (6.9°) and the rock edges moved 77 px near the centre and 92 px at x+322. Both fit f≈640 (atan check: 26.6° − 19.7° = 6.9°).
  - f1026 vs f1266: a 3° turn at x≈+450 also fits f≈640.
  - Confidence: medium-high.
- **I Camera distance is about 1.9 m (±0.3) from the character axis.** Using f=640: head width (60 px, about 0.2 m with gear) gives 2.1 m. Shoulder width (180 px, about 0.5 m) gives 1.8 m. Head top to hanging hand (330 px, about 1.05 m) gives 2.0 m. Confidence: medium.
- **I Camera height is about 0.3–0.4 m above head centre, so about 2.0 m above the ground.** Head centre sits 2.2° below the optical axis, and the far horizon is at y≈275, which is a 7.6° downward pitch. That puts the head about 10° below the camera at 2 m. Confidence: medium-low (it depends on the pitch at that moment).
- **I Lateral shoulder offset is about 0.45 m.** The head is 145 px left of centre, which is 12.8° at 2 m. Confidence: medium.
- **M** When not aiming, the camera orbits freely. You can swing it right round to look at the character's face (f720–f810, f1320–f1380), and the character turns on its own. The screen-space offset is kept throughout. Confidence: high.

## 2. Right-click third-person aim
- **M The FOV barely changes: the zoom is only about 1.05×.** Distant rock-to-rock spacing went from 356 to 373 px between f1740 (hip) and f1800 (aim). That makes aim hFOV about 87° versus 90°. Confidence: medium (±0.03).
- **M/I Almost all of the "zoom" comes from the camera dollying forward.** The character's head grows about 2.2× on screen (≈55→≈130 px). Net of the FOV change, the camera distance falls by about half, from about 1.9 m to about 1.0–1.2 m. Confidence: medium.
- **I** The lateral offset stays about the same (about 0.37–0.45 m): the head centre is about 235 px left at about 1.1 m. The character now fills the lower-left third (body centre x≈0.33). Confidence: medium.
- **M Transition timing:**
  - The arm raise starts at about f1758. Camera movement runs about f1760→f1778, roughly 18 frames or 0.3 s, eased.
  - The reticle collapses over about 0.2 s (gap 27→16→7 px across t 29.4/29.5/29.6).
  - Aim-out takes about 0.2 s (t 30.2→30.4).
  - Confidence: medium-high.
- **M Pose:** the hip pose is a relaxed walk with the pistol lowered in the right hand. The aim pose is a two-handed raised pistol, and the character snaps to face the camera direction (strafe-locked). Confidence: high.
- **M Reticle:** the 4 ticks pull in from a 29 px gap to a 7–8 px gap.

## 3. First-person sights (B)
- **Not observed.** In all 86 s, every aimed frame is third-person over the shoulder (sampled at 10 fps, with 2 fps sheets checked visually). I have no FOV or timing data for it. Keep the placeholder and mark it unverified.

## 4. Shoulder swap (X)
- **M** I timed two swaps while aiming:
  - f2239→f2252: about 13 frames (0.22 s).
  - f2451→f2465: about 14 frames (0.23 s).
  - The camera slides sideways with an ease-in-out; there is no cut. Confidence: high.
- **M** The offsets are mirrored. Aimed body centre goes from x 0.33 to 0.72, and hip from about 0.39 to about 0.61 (f2796). It is slightly asymmetric because the right-handed aim pose twists the torso. The swap persists after leaving aim (t 45.5–47.5 is hip on the left shoulder). Confidence: medium-high.

## 5. Camera behaviour
- **Pitch limits:** not exercised. The largest sky fraction seen is about 33%, so the clip only shows moderate pitch. Confidence: low.
- **Wall collision:** at t 61–63 the camera is next to a wall on the left side and shows no visible pull-in. I did not see a clear collision case.
- **Lag:** none noticeable. The character's screen position and size stay constant while walking (t 59.8–61.8). The follow looks rigid or near-rigid (I: smoothing under about 0.05 s). Confidence: medium-low.

## 6. Reticle and HUD
- **M Reticle:** a 2 px centre dot plus 4 ticks, each about 9–10 px long and about 2 px wide, white. Measured gap from centre to the inner tick end:
  - Idle hip: 29 px.
  - Walking: 36–40 px, settling back over about 0.5–1 s (t 7.7→9.0: 42→29).
  - Aimed: 7–8 px.
  - With f=640, the hip gap is about 2.6° and the aimed gap about 0.7° (half-angle).
- **M** A small white ")" arc appears about 35 px right of centre, about 40 px tall, from about t 27 onward (hip and aim). Its purpose is unknown; it may be an ammo or reload indicator. Unarmed (bush clip): no tick reticle at all.
- **M HUD positions:**
  - Minimap: top-left, (0.02–0.13, 0.04–0.20).
  - FPS/ping: above the minimap.
  - Compass strip: top centre, (0.38–0.62, y 0.05), with a marker at 0.5.
  - Objective box: top-right, (0.83–0.98, y 0.13).
  - Global event banner: full-width strip at y≈0.08.
  - Chat: bottom-left at y≈0.82.
  - Player name plus a single health bar: bottom-left, (0.02–0.17, y 0.91–0.94). No separate armor bar is visible.
  - "Shipments" button: bottom centre, (0.45–0.55, y 0.925).
  - 6 item slots: bottom-right, (0.67–0.94, y 0.90–0.94). The selected slot has a green outline and an ammo count (e.g. "14/96").
  - Inventory (TAB) icon: at 0.96.
  - Emote: at (0.97, 0.82).

## 7. Bushes
- **M Seen from outside, the bush is fully opaque.** You only catch glimpses of the car through gaps in the leaves (t 10.3, 11.0). The hidden car's floating marker (yellow chevron) is hidden while you are outside the bush (t 9–11.8, 14.5–15.3) and shows while you are inside. The close-range interaction prompt ("Get In") still shows through the bush. Confidence: high.
- **M Entering makes the bush vanish completely for you** (alpha goes to 0, with no outline or dithering left): f712 slightly faded, f714 about 50%, f716 about 25%, f720 gone. That is about 8 frames (0.13 s), linear-looking. The bush's ground shadow stays. Confidence: high.
- **M Leaving brings it back:** f865 starts, f869 about 50%, f871 opaque. That is about 6 frames (0.1 s). Confidence: high.
- **I Size:** it fully covers a hatchback of about 4 m. Footprint is about 5×3 m and height about 2.2–2.5 m (top above the character's head). A second, smaller bush (t 33–36) is about 1.2–1.5 m tall. Confidence: medium-low.
- **Not observed:** what an outside observer sees of a person inside, and whether player nameplates hide (there is only one player). From inside, everything else inside the bush (the car) is fully visible.

## 8. 1v1-relevant notes
- The aim zoom is mostly a dolly, so target sizes barely change (about 5%), and peripheral awareness stays wide (87° FOV).
- Aiming pulls the reticle in from about 2.6° to 0.7° within 0.2 s, and the character strafe-locks.
- A shoulder swap takes 0.22 s and works mid-aim, which helps when peeking around cover on either side (t 62–78 shows peeking a wall corner while aimed).
- Bushes cut off sightlines only from outside and give no partial transparency, so whoever is inside sees out clearly.

## Recommended values
| key | value | basis |
|---|---|---|
| camera.fov | **59° vertical** (= 90° horizontal at 16:9; Godot keep_height) | M, med-high |
| camera.ads_fov | 56.5° vertical (≈87° h), i.e. ads FOV ratio 0.95 | M, med |
| camera.ads_zoom | 0.05 (if fractional FOV reduction) | M, med |
| camera.distance | 1.9 m | I, med |
| camera.ads_distance | 1.1 m | I, med |
| camera.shoulder_offset | [0.45, 0.35, 0] m relative to a head-height pivot (~1.65 m) | I, med |
| camera.ads_shoulder_offset | [0.40, 0.30, 0] | I, med-low |
| camera.default_shoulder | right | M, high |
| camera.ads_transition_s | 0.30 in (ease-out), 0.20 out | M |
| camera.shoulder_swap_s | 0.22 (ease-in-out), mirror x | M, high |
| camera.follow_smoothing | ~0 (rigid) | I, low |
| camera.pitch_limits | unknown; suggest −70°/+60° | not observed |
| reticle.gap_px@720p | idle 29, walk 38, ads 8; settle ≈0.5–1 s | M |
| reticle.tick | 10×2 px, dot 2 px | M |
| first_person_ads_fov | unverified (not in clip) | — |
| cover.bush_fade_in_s / out_s | 0.13 entering (to alpha 0) / 0.10 leaving | M, high |
| cover.bush_alpha_inside | 0.0 (shadow kept) | M, high |
| cover.bushes_hide_nameplate | true (vehicle marker hidden from outside) | M |
| cover.bush_size | ~5×3×2.3 m large, ~1.3 m small | I |

Key frames are in `/tmp/claude-0/s/539040644679/scratchpad/frames/key/`:
- camera-default-hip-right-shoulder.png
- camera-aimed-right-shoulder.png
- camera-aimed-left-shoulder.png
- camera-hip-left-shoulder.png
- bush-outside-adjacent.png
- bush-fading-on-entry.png
- bush-inside-hidden.png
