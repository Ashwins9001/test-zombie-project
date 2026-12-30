# Changelog

Versions follow MAJOR.MINOR.PATCH. Each exported build also gets a build
number (see `version.json` and `tools/stamp_build.py`).

## 3.0.3

- The Ascent ice climb no longer blows out to white:
  - The four work lamps hung right on the climbing line, so your camera went straight through each one. They now sit either side of the line, dimmer, with softer housings.
  - The cold lights behind the ice are a third as bright, with no specular glints.
  - The headlamp is gentler on ice half a metre from your face.
- The Ascent blizzard: spindrift streaks are soft wisps that fade near the lens instead of hard white bars.
- README rewritten for 3.0:
  - A table of contents.
  - Gameplay GIFs of every chapter, the class powers, melee, a wonder weapon and the Armory.
  - A gallery of Blender model renders.
  - Every script described as it works now: no shop between chapters, the airlock, the body pool and spawn throttle, LODs, the weathered shader, and the scripts the old README missed.
  - The full list of dev flags and test robots.
- Dev:
  - `tools/capture_gifs.py` records the README GIFs hands-off (Movie Maker mode plus the test robots, then ffmpeg).
  - `tools/blender/render_gallery.py` renders the model gallery.
  - New flags: `--demo` (a hands-off gunner, with packs of infected coming at you), `--demo_loadout`, `--nosave` (never touches your settings), `--eruptioncine`.
  - Auto performance stays off while recording a movie.

## 3.0.2

- Kestrel EVA, now with no cutscenes and no fades. You suit up at the rack in first person and walk into an airlock booth beside it. When the squad is in, the door shuts and the light goes red. The chamber vents (hiss, frost mist) while a panel on the wall counts the pressure down. The hatch overhead unlocks, its wheel spins and it swings open onto space, and you climb the ladder out onto the hull yourself. Coming back, you climb down into the lock, the hatch shuts above you, it repressurises, and the inner door opens into the station. You're carried between the station booth and its identical twin under the hull while the doors are shut, keeping your exact position and facing, so nothing jumps. Teammates who don't make it in are brought in after 35 s.
- Kestrel hatch: the station door model that stood upright on the hull, right where the hatch is (the wall you opened onto), is gone. The deck now has a real opening with a ring coaming and nothing overhead, and a dev probe checks the way up is clear.
- The Ascent:
  - The icefall, the ice seal and the glacier ice are a deep glacier blue with only a trace of inner glow (they were brighter than the snow). The face lamps are softer too.
  - The way into the Listener cavern looked like solid rock but was walkable: two summit cliff meshes ran straight through the passage. They're hollowed out where the cave runs, and the doorway has a hazard-orange frame and a lamp over it.
- Assets (Blender):
  - New `tools/blender/audit.py` reports triangles, material slots, loose geometry, zero-area and back-to-back faces for every model.
  - Every export is now cleaned: triangulated, with zero-area slivers and hidden faces removed. That's 24 per parked car, 116-148 per palm and one on a Bloom growth.
  - Cars and wrecks get hand LODs at 1/2, 1/4 and 1/8 of the triangles, drawn by distance with no-flicker margins (0-28 m, 28-60 m, 60-110 m, 110 m+). Sharp edges are re-marked on each LOD so the glass doesn't smooth into starbursts.
- Materials: a new weathered PBR shader on vehicles, wrecks, the station, the gunship, outposts and landmarks:
  - Separated PBR: paint is a clearcoated dielectric (it was 30-40% metallic) and glass a smooth dielectric (it was up to 60% metallic).
  - Procedural wear: roughness breakup, grime climbing from the base, dust on upward faces, chipped edges where paint wears through to steel, and micro-scratches in the highlights.
  - Fewer draw calls: the plain colour slots of each mesh merge into one surface. A wreck goes from 6-7 draw calls to 2, a station rack from 8 to 3, and the gunship hull from 9 to 5.
- Lighting:
  - Bloom is kept tight to genuinely bright things: no glow on every pixel, a threshold of 1.0, capped hot cores, and halos that stay close to the light.
  - Aerial perspective in the fog gives distance some depth.
  - The daytime sun is lower (34 degrees), for long modelling shadows over a cool sky fill.
- Performance:
  - Husk bodies are pooled: 16 are built while the level loads and the pool is topped up in quiet frames, so a horde no longer builds bodies mid-fight.
  - Every spawn burst (office floors, swarms, final stands, rescues) is capped at 2 new enemies per physics frame and queued past that.
  - Enemies past 16 m cast no shadow and animate at half rate.
  - The warm-up set now includes every combat effect, and it is drawn in front of the camera behind the loading cover.
  - Models and the level and shop scenes are loaded on background threads at startup and kept in memory for the session.
- All of this round's feedback is in one checklist, `docs/INSTRUCTIONS.md`.

## 3.0.1

- The Ascent ice climb:
  - The climb is now a breather: no infected follow you up, those nearby lose interest, and no new ones spawn while anyone is on the ice.
  - The face is now a frozen waterfall: translucent blue columns glowing from within, frozen ripples, icicles at the lip, cauliflower ice at the foot, a fixed rope on ice screws, and mist.
  - SPACE lunges for a high hold (costs stamina).
  - Axe strikes leave glowing scars and kick the camera, and a headlamp lights the ice.
  - At the top you haul yourself over the lip instead of popping onto the plateau.
- Intro: no more flash of the spawn view and HUD between the prologue and the dropship, or at the pod hatch. After the pod scene, the chapter card shows just the title.
- The Run:
  - The roadside wrecks are rebuilt with cut wheel arches and tyres flush with the flanks, so all four wheels show from the road, the truck bed and the cab (before, the tyres hid inside the body). Vehicle models no longer get import LODs, which thinned the tyres at range.
  - Rook's carrier has a real cab: a raked two-pane windscreen, side and rear windows, pillars, mirrors, seats and a dash shelf. The cockpit view looks out over the road instead of at a wall, and Rook is seen at the wheel through the glass.
- Kestrel EVA: the hatch cutscenes are gone (the camera opened the hatch onto a wall). Suiting up flows straight into the airlock: a short black with the chamber pressure counting down, then you're on the hull in first person as your helmet visor boots up. Coming back is the same in reverse.
- Graphics: SMAA instead of FXAA (sharper rails, wires and signs), soft contact-hardening sun and moon shadows with blended cascades that fade out instead of stopping on a line, a longer shadow range at night, finer ambient occlusion and a wider, softer bloom.
- Feel: in first person the camera now rises and dips with your stride and leans into strafes, damped while aiming. Settings > Camera bob and lean turns it off.
- Dev: screenshot helpers skip quietly in headless runs. The smoke-test checklist lives in `docs/SMOKE_TEST_FEEDBACK.md`.

## 3.0.0

- Red Silence (Mars):
  - You start inside the crashed Long Night. The cargo ramp drops out of its tail, and outside are the hull, its trench, scattered panels and smoke.
  - Kill the Behemoth and Olympus Mons erupts. A crane-shot cutscene shows the summit blow: fire fountain, ash column, glowing bombs and a shockwave. Then burning rock rains down (red rings mark where it will land) and a lava flow chases you to the uplink mast.
  - New ending in two acts. On the ground, the warhead falls into the dig shaft, a pillar of light bursts out, fissures and lava geysers race across the outpost, and the Long Night escapes. From orbit, Mars swells, cracks, splits into shards round a molten heart, and a shockwave and debris tear past the camera.
- Kestrel Station EVA:
  - A wall-safe third-person camera pans out as you strap on the harness and seal the helmet.
  - The hatch's hand-wheel spins and the lid blows open in venting air. You climb out, and an infected scrambles over the hull edge and pounces: press SPACE to kick it into the void.
  - The last breach is up a ladder on a raised dorsal deck. Coming back, you climb down the hatch and it seals over you, and a horde comes through the shutter.
  - Your tether hauls you back if you stray off the hull. A waypoint and a key hint point to the harness rack.
- Weapons:
  - The Revenant is now a chainsaw gun. Left click fires bursting bolts; hold right click to rev the chain and carve in combos.
  - New Thunder Maul: its heavy blows call down a lightning shockwave.
  - New Ember Glaive: a long-reach polearm that sets the infected alight.
  - Rocket Charge: a Jetstriker who fires the Rocket Boots holding any melee weapon rockets forward weapon-first, smashing through everything in the way and ending in a ground slam.
  - Melee: Halo-style lunge, slash trails, impact bursts, a third-person swing, and ragdoll tumbles on hard hits.
  - Red dot and holographic sights work like the ACOG. Aimed in, you look through the sight: the housing frames a clear window, and a glowing red dot (holo: dot, ring and ticks) sits dead centre.
  - The Longwatch fires explosive rounds with a louder bang, shoots where the scope points, and keeps far zombies fully drawn. More recoil on revolvers, shotguns, the AK-47 and the DMR.
- The Ascent:
  - A real blizzard: driving snow, spindrift over the ground, gusts that white out the view and make the wind howl, and frost at the screen edges.
  - The crevasse is now a jagged crack. Leaning ice slabs narrow into darkness, snow cornices overhang the lip, and cold mist and a low moan rise from below. No camp clutter blocks the ladder bridge.
  - The cave's ice seal is translucent glacial ice, lit from inside and ringed with crystals.
  - The ice climb has axe lurches, brittle ice that gives way, spindrift and no gun in view. There are new cliffs at the cave entrance.
- Mercy General:
  - The gunship re-arms its rockets while landed.
  - The infected can't climb it, no new ones spawn while it's down, and the stragglers clear when you reach the pad.
- The Run:
  - Every wreck has four wheels.
  - Rook sits properly in the cars.
  - No gun floats in view while you drive.
  - The rides have proper wheels and hollow cabins.
- Movement: dolphin dive, prone (hold crouch while not sprinting), and zombies climb walls.
- Cloak hides your body and gun in first person (active camo). Rocket Boots have their own third-person pose.
- A tip card explains each new kind of infected the first time you meet it.
- Helicopter: a piloting key hint, and the nose dips when you aim down.
- Fixes:
  - A stray pistol no longer shows next to other guns.
  - The minimap hides behind full menus.
  - Main menu: buttons, the hover hint and the mission dossier have fixed sizes. Long text is trimmed or scrolls instead of stretching the panels off-screen.
  - Out-of-bounds follows the route.
  - HUD cards hide during cutscenes.
  - Loading no longer flashes the level.

## 2.3.0

- Guns:
  - Proper iron sights for aiming down sights: a front post and rear aperture on the carbine, PDW, DMR and LMG; the AK-47 has its own post and notch.
  - New AK-47: heavy 7.62 full auto with its own model and sound. Sold in shops, on weapon racks and as a PvP primary.
  - The Longwatch is now a real anti-materiel rifle: bull barrel, muzzle brake, a big scope and bipod, harder hits, a deeper boom, heavy kick, slower to aim, and it slows you down.
- Gunsmith attachments per gun, each shown on the model:
  - Optic: iron sights / red dot / holographic / factory scope.
  - Suppressor: quiet shots that the infected can't hear.
  - Extended magazine: +50%.
  - Underbarrel grenade launcher: N fires it, 3 rounds, refilled at ammo crates.
- The Run:
  - Rook's garage: pick the armoured carrier or one of four new rides: the Scorcher (blown muscle car), the Vireo GT (sports coupe), the Mule (open jeep) and the Sandflea (dune buggy).
  - Cars have passenger seats you can shoot from. Rook rides shotgun when you drive.
  - New handling: grip and slide, SPACE handbrake for drifts, power oversteer, body roll, tyre smoke and squeal, automatic gears with an engine note that follows the revs. Barriers and wrecks bounce you back and cost armour.
  - First-person cockpit with a dashboard, a turning wheel and a gear lever. T cycles cockpit / chase / bonnet views.
  - Driver instruments: speedometer, tachometer with redline, gear, H-pattern shift gate, wheel, handbrake lamp, drift meter.
- The Ascent:
  - The ice seal cracks visibly as you hold E, then shatters into tumbling shards with a cold mist.
  - A deep cave with blind Listeners, a checkpoint at the entrance and the survey team's control room.
  - New cliffs, stair guards, fall damage.
- Class powers: new effects made in Blender. Rocket Boots get flame plumes and a launch ring, Cloak gets a hex-panel active-camo shell, and the Warden's Repulse gets glyph rings and a spiked shockwave.
- Lights Out starts on a pier at the beach, with more ladders up the buildings. Kestrel Station is less glaring. No more stray shapes between cutscene loads.

## 2.2.0

Third playtest round:

- Final stand:
  - Exactly one fixed horde once the beacon is lit: nothing else spawns, no respawning.
  - The countdown only counts infected that exist.
  - Lost or stuck infected (climbers outside boarded windows, infected on the wrong floor) are moved near you, only while nobody can see it.
  - The last 10 show through walls.
- Out of bounds: a 5-second on-screen countdown to get back, then you die (counts as a suicide in PvP).
- Every survivor starts each chapter with a combat stim.
- Ladders: a solid back (you can't walk through them), you stay centred on the rungs, and a proper step-off at the top.
- The Run:
  - A driving HUD (speed, lane position, route progress, controls) and a steering wheel in the cab.
  - Rook stands in the troop bay and shoots the infected while you drive; he drives when you ride in the bay. Works solo.
  - A hint at the start tells you that you can drive.
- Story cutscenes:
  - Chapter endings can't be skipped.
  - Kestrel ends with the Long Night undocking and blasting into warp, seen from outside.
  - Mars opens with the ship shot down and crash-landing; you start in the wreck and take guns from its weapons locker.
- Campaign maps get the PvP maps' look: glossy ground, reflection probes along the route, lighter haze, glare from the sun or moon and bright lights.
- More scenery:
  - City: suspension bridge, searchlights, construction cranes.
  - Mountain and desert: wind farms and power-line pylons.
  - Desert and Mars: dust devils.
  - Space: a debris field and an orbital ring.
  - Mars: habitat domes.
  - Patrolling aircraft over every map.

Second playtest round:

- Office tower: chasers only sprint straight on their own level and use the stairs otherwise. Stuck infected re-enter up the stair core onto your floor.
- Office windows can be boarded up (hold E). Climbers have to smash the boards before they get in.
- New weapon: the Solace Arc Blade (original design). Left click is a melee combo, right click throws a slash-wave.
- Class powers reworked, still one key (F) with a HUD recharge bar:
  - Rocket Boots: a third-person dash, then back to first person.
  - Cloak: you're invisible, and the infected won't attack you even while you fight.
  - Repulse: a one-second charge pose, then a spherical lightning shockwave from the chest.
- Class gear no longer shows in first person.
- Simpler HUD: a numbered weapon list (1-3 primaries, 4 sidearm, 5 special) with ammo, and a short kit line.
- Simpler menu: 7 entries, with co-op options folded under Play with Friends.
- New LOADOUT page: power, weapons and armour on one page.
- New armour sets Bastion and Atlas Frame (original), new hairstyles and beards, and more distinct male and female builds.
- Voice lines for many more events, and closed captions for every spoken line.
- Real procedural mountain ranges on The Ascent, and a Mars sky with stars and moons.
- Scaffold towers with ladders, ammo and power-ups on every route.
- In-game tips explain the dolphin dive and class powers.

First playtest round:

- **Fixed: enemies did no damage, on every difficulty.** `receive_damage` had lost its `@rpc` annotation. A unit test now guards every RPC function.
- Fixed third-person interaction: range is measured from your eyes, and it's more forgiving in third person.
- Lights Out office: five storeys, a central switchback stair with railings, an exterior fire escape, and smashed windows the infected climb in through during hordes.
- Removed the shop between chapters: the next chapter loads straight away.
- Inventory: carry three primaries and a sidearm (keys 1-3, 4 sidearm, 5 special).
- Wonder cases give a random prototype instead of opening a menu.
- New weapons, with Blender models: the Ripcord Sawcarbine (a chainsaw-gun with no fuel limit), the Vanta Marksman, the Bulwark LMG and the Kite Machine Pistol.
- New heavy melee weapons: the Butcher Cleaver, Breach Sledge and Ash Machete. They have short reach, hit-stop and gore, and kills can gib.
- Chainsword reach cut to 2.6 m. The Ripsaw refuels while idle.
- Slide-cancel stamina rework: chained slides cost more, early cancels refund some of the cost, exhaustion is soft, and the bar is colour-coded.
- New: the dolphin dive (crouch in mid-air at speed).
- Classes for PvE and PvP: Jetstriker (Rocket Boots), Wraith (Cloak) and Warden (Repulse), each with visible gear.
- Eight power-up kinds (four new), with light beams, ground rings and minimap stars.
- New infected: the Hexer (area spells), the Skitter (fast packs) and the Shellback (frontal armour). Every chapter now has all three.
- Bigger hordes (horde size x0.8 / 1 / 1.5 / 2 by difficulty). On higher difficulties some of each horde spawns behind you.
- Holdout waves spawn where you can fight them. Stragglers are herded back, and the last six are revealed through walls.
- Barricades built on the armoured carrier are bolted to it and ride along.
- Roof ladders on city buildings, for high ground.
- Performance: adaptive horde spawning and an automatic, session-only graphics governor.
- Build versioning (`version.json`, a build-stamping tool, the version shown in the menu) and a headless unit-test suite.

## 2.1.0

- Steam invites without the overlay: an in-game friend list, an invite pop-up and lobby codes.

## 2.0.0

- PvP free-for-all on the Hollow Star map, with a PvP lobby, class builds, perks and streaks.
- Animated gun and armour skins.
