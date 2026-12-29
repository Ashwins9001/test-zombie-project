# Changelog

Versions follow MAJOR.MINOR.PATCH. Each exported build also gets a build
number (see `version.json` and `tools/stamp_build.py`).

## 2.2.0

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
