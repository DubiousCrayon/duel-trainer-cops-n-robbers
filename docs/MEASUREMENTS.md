# What we measured from the reference clips

The clips are on the `docs/reference-clips-initial` branch, 720p at 60 fps.
Detailed write-ups with frame numbers are in `docs/measurements/`.
**Confidence:** high = read directly from the footage, med = calculated, low = best guess.

## Camera
| Thing | Value | Conf. |
|---|---|---|
| Field of view | 59° vertical (= 90° horizontal at 16:9) | med-high |
| Aiming (right-click) | Camera moves in from 1.9 m to 1.1 m behind you; FOV narrows only ~5%; 0.30 s in, 0.20 s out | med |
| Default shoulder | Right; reticle exactly centred | high |
| Shoulder swap (X) | 0.22 s eased slide; works while aiming | high |
| Camera follow | Rigid, no lag; free orbit when not aiming | low-med |
| Reticle | Dot + 4 ticks; gap ≈ 2.6° hip, ~3.4° walking, 0.7° aimed | med |
| First-person sights (B), pitch limits | **Not in clips.** Placeholders. | none |

## On foot
| Thing | Value | Conf. |
|---|---|---|
| Sprint | 6.13 m/s with a weapon (community speed test) | high |
| Walk | ~2.4 m/s | **low** |
| Jump | 0.70 s airtime, so jump speed 3.43 m/s (apex ~0.6 m) | high / med |
| Bunny hop | Allowed, ≤0.15 s between jumps, no landing slowdown | med |
| Facing | Character turns to face where it runs; locks to camera only when aiming | high |
| Turning | Direction changes instantly; body turns ~800°/s | med |
| Crouch | 0.17 s down / 0.17 s up | med |

## Cars (rental "Fukurou Spark")
There's no speedometer in the game, so speeds come from timing road markings (±15–20%).

| Thing | Value | Conf. |
|---|---|---|
| Top speed | ~115 km/h | med |
| 0–100 km/h | ~6.2 s | med |
| Braking | ~9.5 m/s² | low-med |
| Handling | Slides: 20–30° drift in bends, 60–90° in hard turns, loses ~25% speed | med |
| Getting in | Tap E within ~2 m of the driver door; in the seat in ~5 frames | high |
| Getting out | Hold E 0.5 s, out at 0.63 s; you land running at the driver door | high |
| Bail-out damage | 87 km/h → 42, 116 km/h → 73 (= 0.0055 × km/h²) | med (checked by hand) |
| Ramming | No damage; down for ~1.8 s, can't move or aim | med |
| Pushing | Pusher drops to ~half speed; pushed car sticks to the bumper | med |
| Car camera | 2.4 m high, 5.4 m back when stopped → 8 m at top speed; swings behind with ~0.4 s lag | med |

## Shooting (PDW90)
| Thing | Value | Conf. |
|---|---|---|
| Fire rate | 857 rpm (70 ms between shots, from audio) | high |
| Recoil | Smooth, steady climb (each kick eased over ~70 ms, no punch-back); 0.53°/shot easing linearly to 0.355° (~21° over 50); horizontal ~0 (1.5–2° left over a whole mag, treated as 0); returns fully ~0.5 s after you stop (60 ms delay, time constant ~0.18 s) | high (shape), med (degrees) |
| Crouching | No change to recoil | med |
| Aimed spread | Impacts within ~0.4° of the reticle; the reticle bloom is mostly visual | med |
| Reload | 2.6 s from empty, starts automatically | high |
| Cars | Bullets pass through the windshield, side and rear windows (no breaking) and under cars; body, roof, pillars and wheels stop them | med |

## Items
| Thing | Value | Conf. |
|---|---|---|
| Steel plate | Applied from the inventory onto the vest; 1.3 s each (+0.2 s for the first), auto-chains until full with a 0.3 s gap | high |

## Still unknown
- Health regen: none in PvP (confirmed; the regen in the clip was a non-criminal mechanic).
- Whether armor absorbs bail-out damage.
- First-person sights (B), and how far you can look up or down.
- What someone outside a bush sees of a player inside it, and whether nametags hide.
- Hip-fire recoil, rifles, and shotguns. Only an aimed SMG was recorded.
- Walk speed. A clip walking and then sprinting past the same parked car would pin it down.
