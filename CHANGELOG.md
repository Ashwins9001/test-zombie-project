# Changelog

Versions follow MAJOR.MINOR.PATCH. Each exported build also gets a build
number (see `version.json` and `tools/stamp_build.py`).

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
