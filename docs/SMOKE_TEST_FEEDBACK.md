# Smoke-test feedback: 3.0.1 refinement pass

How to use this file: each finding says **where** it shows up, **how to reproduce** it, **what's wrong**, and **the fix**. Work top to bottom. When a fix lands, tick its box and add the verification under it. Re-run the smoke test (below) after each batch.

## Smoke test procedure

Everything runs headless: never open a windowed client for automated checks.

```
GODOT=".../Godot_v4.8-stable_win64_console.exe"
# 1. Unit / regression suite (exit code = failures)
"$GODOT" --headless --path . -s res://tests/run_tests.gd -- --nosteam
# 2. Every chapter boots and runs ~60 s with no script errors
for c in 0 1 2 3 4 5; do "$GODOT" --headless --path . --quit-after 4000 -- --nosteam --solo --chapter=$c --god --debug --skipcutscene; done
# 3. Test robots: each must reach its end state
--chapter=3 --autobrief --autodrive --debug   # The Run: truck reaches state 4 (arrived) at ~968 m
--chapter=4 --eva_test=DIR --start_at=200     # Kestrel: walks into the airlock, climbs out, welds 3, climbs back; cam_same=true fade_layers=0 throughout, ends in the station booth, state=2
--chapter=1 --climbtest                        # Ascent: on_top=true, hunter_ticks=0
--chapter=1 --cavetest                         # Ascent: nothing listed across the cave mouth or down the Listener passage
--chapter=0 --endtest --fsclear                # final stand clears, chapter complete
--chapter=5 --endtest --fsclear                # Mars final stand, CAMPAIGN_COMPLETE
--chapter=0 --abilitytest / --meleetest        # every class power and melee weapon fires and kills
```

Model checks are done in Blender (live MCP or `blender --background`): render each changed `.glb` from gameplay eye heights, not just a flattering 3/4 view.

### Baseline (before this pass)

* Unit tests: 665 checks, 0 failed.
* All six chapters boot and run headless: no script errors. Only exit-time `ObjectDB instances leaked` warnings (harmless, engine shutdown order).
* Robots: Run reaches the station, EVA welds finish, climb tops out, both final stands clear, all powers and melee kill.
* So the outstanding problems are visual, feel and flow, not crashes. They're listed below.

---

## A. Reported by the player

### A1. The Run: roadside cars look like they have no wheels
- [x] **Fixed**
- **Where:** Chapter 4 (The Run), the convoy wrecks on the Glass Flats (`level_builder.gd::_wasteland` -> `Props.wreck` -> `wrecks.glb`), and the beach start.
- **Repro:** `--chapter=3`, ride in the truck bed or drive. Look at the wrecks beside the road.
- **Cause:** `tools/blender/props.py::build_wrecks` puts the tyres *inside* the body. The body loft's sides drop to y = 0.30 and the tyre tops reach y = 0.54-0.68, with the tyres sitting inboard of the body side. From a standing eye height, and certainly from the truck bed (~2.6 m) or cab, the flank hides the tyre completely. The models do have wheels, as a low render shows, but in play the cars read as wheel-less tubs. Godot's import also generates LODs for the glb (`meshes/generate_lods=true`), and those thin the small tyre surfaces further at range.
- **Fix:** rebuild the wrecks with cut wheel arches (body sides stop above the tyres), tyres that sit flush with or poke out past the body side, rims and hubs, a visible sag on the flat ones, and some damage detail. Turn off LOD generation for the vehicle glbs (`wrecks`, `cars`, `carrier`, `rides`): they're small, and LODs only hurt them.

### A2. The Run: the carrier's drive view is an opaque box (no windscreen)
- [x] **Fixed**
- **Where:** Chapter 4, Rook's carrier, cockpit view (`truck.gd`, driver eye `(-0.55, 2.05, -2.55)`).
- **Repro:** `--chapter=3 --autobrief`, take the wheel of the carrier, press T until you reach the cockpit view.
- **Cause:** `tools/blender/vehicles.py` builds the cab as one solid box (`Cab`, 2.55 x 1.3 x 2.1 m, y 1.0-2.3). The "windscreen" is a 28 cm glass strip painted on the front face, and the glass material is near-black and opaque (`(0.01, 0.015, 0.02)`, metallic 0.6). The eye sits *inside* the solid box, so all you see is the cab's own faces. A Blender render from the eye point confirms it: a flat grey wall.
- **Fix:** model a real cab: a hollow shell with a floor, firewall, roof and pillars, a large raked windscreen, side windows and a rear window into the bay, plus an interior (seats, a dash shelf for the cockpit dash to sit on). In Godot, give the glass a transparent, tinted, slightly reflective material (`truck.gd` overrides the `Glass` surface). Outside, the glass still reads dark but you can now see in.

### A3. Kestrel: the harness -> EVA transition is clunky, and the hatch cutscene opens onto a wall
- [x] **Fixed** (the hatch cutscene is removed)
- **Where:** Chapter 5 (Kestrel Station), `level.gd`: `_eva_harness_scene` -> black -> `_eva_exit_scene` (hatch push-in, wheel spin, lid blows, climb out, pounce QTE) and `_eva_return_scene` on the way back.
- **Repro:** `--chapter=4 --start_at=200`, walk to the orange harness rack, press E.
- **Problems:**
  1. Three hard cuts in a row: harness close-up -> black -> a new camera on the hull hatch -> the pounce camera -> first person.
  2. The exit scene's camera sits at fixed offsets from the hatch (`hatch + side*3.2 + fwd*3.5`). Those offsets don't account for the hull's superstructure, so the lid "opens onto a wall" and the shots clip into geometry.
  3. After the scene you're left in **third person** (`tp=true` in `--eva_test`) with a first-person helmet-visor overlay framing the screen. The two don't match.
  4. The return is another hatch scene (walk to the hatch, sink into it) with the same camera problem.
- **Fix:** remove `_eva_exit_scene` and `_eva_return_scene`. One continuous airlock transition both ways: the harness close-up eases toward the airlock door, a short black with an airlock readout (pressure counting down / up, lock clunks, hiss), then you fade in **first person** on the hull while the helmet visor boots up (frame fades in, readout types in, a breath). Coming back is the same in reverse. The lid still opens and closes, for co-op partners to see.

---

## B. Found in this pass

### B1. Visual quality: anti-aliasing and shadows
- [x] **Fixed**
- **Where:** `autoload/game.gd::apply_graphics` / `level.gd::_build_environment`.
- **Problems:** with MSAA off (the default), AA is FXAA, which smears thin geometry (railings, wires, text on signs). The sun and moon cast hard-edged shadows with visible cascade seams (no split blending), and shadows pop off at 60 m at night.
- **Fix:** use SMAA (sharper than FXAA, still cheap) when MSAA is off. Soften the shadows: give the directional light an angular size (contact-hardening penumbra), enable cascade blending, raise the soft-shadow filter quality and fade shadows out instead of cutting them. Raise the night shadow distance a little. Finer SSAO detail and tuned glow levels give the lights a filmic bloom.

### B2. Game feel: the camera is static while moving
- [x] **Fixed**
- **Where:** `player.gd` camera block (`# --- camera & view model`).
- **Problem:** the weapon bobs, but the camera itself doesn't move with your stride or lean into strafes. Movement feels floaty next to modern shooters.
- **Fix:** a subtle stride bob (vertical + a hint of roll, tied to the footstep phase, scaled by speed, off while aiming or in vehicles), a small strafe lean, and a springy landing dip that overshoots slightly. A settings toggle ("Camera bob") turns it off for motion-sensitive players.

### B3. Dev screenshot helper errors in headless runs
- [x] **Fixed**
- **Where:** `level.gd::_dev_shot`.
- **Problem:** `--eva_test` (and other `--shot` helpers) call `get_texture().get_image()` under the dummy renderer and print `Parameter "t" is null` errors, which drown real errors in smoke logs.
- **Fix:** skip the capture (with one log line) when the display server is headless.

### B4. Glass on every vehicle reads as black plastic
- [x] **Fixed** (with A2)
- The carrier's side slits and windscreen use an opaque near-black material, so from outside the cab looks windowless too. The new glass material is shared.

---

## C. Watch items (not changed in this pass)

- `director.paused` is toggled independently by the heli hold (Mercy General), the climb hold (Ascent) and the EVA (Kestrel). Each lives in a different chapter, so they never fight today. If two ever share a chapter, give them a reference count.
- Exit-time `ObjectDB instances leaked` warnings on quit: engine shutdown order with static caches (`Props._model_meshes`, `Humanoid._kits`). Harmless, but clearing the caches in `Game._exit_tree` would silence them.

---

## Verification (after this pass)

* Unit tests: 664 checks, 0 failed. The one fewer check is `test_rpc_annotations`: the removed `@rpc _eva_return_scene` no longer counts.
* All six chapters boot and run headless with no script errors.
* `--autodrive` (carrier): arrives at the survey station (state 4, 968 m). `--autodrive --vehicle=vireo` runs the whole route.
* `--eva_test` (3.0.2 airlock): suited in first person -> in the booth -> cycled into the outer lock -> `hatch clear: ray=clear` -> climbed out onto the deck -> welds 3/3 -> down the ladder -> cycled back into the station booth, state 2, harness and visor off. `cam_same=true fade_layers=0` at every step. See `docs/INSTRUCTIONS.md` for this round.
* `--climbtest`: on_top=true, hunter_ticks=0.
* Models checked in Blender from gameplay angles: `wrecks.glb` (four visible wheels on every variant, from standing and from above) and `carrier.glb` (the driver-eye render looks out through the windscreen).
* Not checkable headless: the on-screen look of SMAA, soft shadows, bloom and camera bob. Check those in a normal play session.
