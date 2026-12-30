# Dark Matter

**Version 3.0.3** · Godot 4.8 · GDScript · 1-4 player co-op and free-for-all PvP · Windows

A gritty sci-fi co-op shooter made with [Godot 4.8](https://godotengine.org/) and GDScript. Up to four players fight through a quarantined colony city, up a glacier, through a hospital, across a desert in a war rig, then out to an orbital station and Mars, across six story chapters, back to back with no shop in between: what you carry is what you find. There's also a **free-for-all PvP mode** with class builds, perks and killstreaks ([PvP](#pvp-free-for-all)), and co-op or PvP can run **over Steam** so friends join with one click ([Steam](#playing-over-steam)).

> *Tethys Colony. Nine days ago the research ship Saint Veyra fell out of orbit onto Harrow Bay. Whatever it carried grows in the dark, and it glows. The quarantine fleet fires on the city at dawn. The evac hydrofoil Marigold is waiting at the docks.*

The tone mixes an arcade feel (fast movement, slide-cancelling, score popups, kill combos, big special weapons) with creeping horror: lights that die, things at windows, enemies hiding in the dark. The look is its own: an inked, painterly style with heavy outlines, a rust-and-teal grade and lo-fi dither, drifting ash and smog, radio static when the infected are close and, by day, heat haze over glass and sand. The story, characters, names, art, models, voices and sounds are all original or generated (see [Credits](#credits)).

## Contents

- [Gameplay](#gameplay)
  - [The six chapters](#the-six-chapters)
  - [Mechanics and loadouts](#mechanics-and-loadouts)
- [Models](#models)
- [Running it](#running-it)
  - [Co-op](#co-op)
- [The campaign](#the-campaign)
- [Controls](#controls)
- [Classes](#classes)
- [Weapons](#weapons)
- [Enemies](#enemies)
- [Power-ups](#power-ups)
- [Vehicles](#vehicles)
  - [The Run: Rook's garage](#the-run-rooks-garage)
  - [Cars on the street](#cars-on-the-street)
- [Level features](#level-features)
  - [Final stand, bounds and stims](#final-stand-bounds-and-stims)
  - [Barricades](#barricades)
  - [The office tower: climbers and window boards](#the-office-tower-climbers-and-window-boards)
  - [High ground](#high-ground)
  - [Scenery](#scenery)
  - [Voice lines and captions](#voice-lines-and-captions)
- [Menu, loadout and appearance](#menu-loadout-and-appearance)
  - [The Loadout page](#the-loadout-page)
  - [Armory, skins and Gunsmith](#armory-skins-and-gunsmith)
- [Difficulty](#difficulty)
- [PvP: free-for-all](#pvp-free-for-all)
- [Playing over Steam](#playing-over-steam)
- [Sharing a playtest build with friends](#sharing-a-playtest-build-with-friends)
- [Settings, graphics and performance](#settings-graphics-and-performance)
  - [Performance](#performance)
- [Versions and tests](#versions-and-tests)
- [Blender assets](#blender-assets)
  - [Replacing whole characters](#replacing-whole-characters)
- [How the code works](#how-the-code-works)
  - [The big picture](#the-big-picture)
- [Every script, explained](#every-script-explained)
  - [autoload/](#autoload)
  - [data/](#data)
  - [scripts/level/](#scriptslevel)
  - [scripts/actors/](#scriptsactors)
  - [scripts/weapons/](#scriptsweapons)
  - [scripts/fx/](#scriptsfx)
  - [scripts/net/](#scriptsnet)
  - [scripts/ui/](#scriptsui)
  - [shaders/, tests/ and tools/](#shaders-tests-and-tools)
  - [Recording the GIFs and renders](#recording-the-gifs-and-renders)
- [Steam release checklist](#steam-release-checklist)
- [Credits](#credits)

## Gameplay

Every clip below was recorded by the game itself, hands-off, driven by the dev test robots (`tools/capture_gifs.py`; see [Recording the GIFs](#recording-the-gifs-and-renders)).

### The six chapters

| | |
| --- | --- |
| ![Lights Out: fighting down Kestrel Avenue](docs/media/lights_out.gif) **1. Lights Out**: the crash city at dusk, a horde down Kestrel Avenue | ![The Ascent: climbing the frozen waterfall](docs/media/ascent_climb.gif) **2. The Ascent**: ice axes up the 16 m frozen waterfall |
| ![Mercy General: flying Vesper's gunship](docs/media/mercy_gunship.gif) **3. Mercy General**: flying the gunship over the rescue roofs | ![The Run: driving across the Glass Flats](docs/media/the_run.gif) **4. The Run**: Rook's carrier across the Glass Flats |
| ![Kestrel Station: through the airlock to the hull](docs/media/kestrel_airlock.gif) **5. Kestrel Station**: the airlock cycles, the hatch opens, you climb out | ![Red Silence: Olympus Mons erupts](docs/media/red_silence.gif) **Finale: Red Silence**: Olympus Mons erupts over the outpost |

### Mechanics and loadouts

| | |
| --- | --- |
| ![Class powers](docs/media/abilities.gif) **Class powers**: Rocket Boots, Cloak and Repulse | ![Melee weapons and the Rocket Charge](docs/media/melee.gif) **Melee**: Thunder Maul, Ember Glaive, chainsword, sledge, then a Rocket Charge |
| ![The Singularity wonder weapon](docs/media/wonder_weapon.gif) **Wonder weapon**: the Singularity's black hole | ![The Armory](docs/media/loadout.gif) **Loadout**: the Armory, one armour set after another |

## Models

Every model is generated by a Python script in `tools/blender/` (see [Blender assets](#blender-assets)). These renders come from `tools/blender/render_gallery.py`: the exported `.glb` files in a plain studio, with their flat export colours. In the game the hard-surface models also get the weathered shader, and car paint is recoloured per car.

| | | |
| --- | --- | --- |
| ![Vesper's gunship](docs/media/models/gunship.jpg) Vesper's gunship *Corvid* | ![Roadside wrecks](docs/media/models/wrecks.jpg) Roadside wrecks: burnt, rusted, faded | ![A wreck and its three LODs](docs/media/models/wrecks_lods.jpg) One wreck at LOD0-3 (1, 1/2, 1/4, 1/8 of the triangles) |
| ![Parked cars](docs/media/models/cars.jpg) Parked cars: sedan, hatchback, pickup | ![The guns](docs/media/models/weapons.jpg) The guns, moving parts as separate nodes | ![Survivor heads](docs/media/models/heads.jpg) Six sculpted heads with hair and beards |
| ![The drop pod](docs/media/models/pod.jpg) The ODST-style drop pod and hatch | ![The Mars outpost](docs/media/models/mars.jpg) The Mars outpost: rover, mast, rocks, hab, dome | ![The crashed Long Night](docs/media/models/long_night.jpg) The crashed *Long Night* (Red Silence) |
| ![The cathedral](docs/media/models/cathedral.jpg) The skyline cathedral | ![The Listener](docs/media/models/listener.jpg) The Listener (the Ascent cavern) | |

<details>
<summary>Older in-game screenshots (2.x builds, before the 3.0 visual overhaul)</summary>

| | |
| --- | --- |
| ![Chapter 1: Lights Out](docs/screenshots/ch1_lights_out.png) **1. Lights Out** | ![Chapter 2: The Ascent](docs/screenshots/ch2_the_ascent.png) **2. The Ascent** |
| ![Chapter 3: Mercy General](docs/screenshots/ch3_mercy_general.png) **3. Mercy General** | ![Chapter 4: The Run](docs/screenshots/ch4_the_run.png) **4. The Run** |
| ![Chapter 5: Kestrel Station](docs/screenshots/ch5_kestrel.png) **5. Kestrel Station** | ![Finale: Red Silence](docs/screenshots/ch6_red_silence.png) **Finale: Red Silence** |

</details>

## Running it

1. Open Godot 4.8. In the Project Manager, click **Import**, pick this folder's `project.godot`, then click **Edit**.
2. Press **F5** to play from the main menu.
3. Press **F6** while `scenes/level.tscn` is open to jump straight into chapter 1.
4. `tools/character_preview.tscn` (F6) shows the character placeholders, or your own models, side by side.

There is no shop between chapters: they run back to back, and you keep what you find. `scenes/shop.tscn` now only shows the ending after the finale.

### Co-op

* **Host on Steam** (needs Steam running) opens a friends-only Steam lobby: no IP addresses or port forwarding. See [Playing over Steam](#playing-over-steam).
* **Host Co-op Game** opens a lobby on UDP port 24680. When everyone is in, the host clicks **Start Campaign**.
* **Join Co-op** connects to the host's IP address. `127.0.0.1` means the same PC.
* On a home network, use the host's LAN IP. Over the internet, use Tailscale/ZeroTier or forward port 24680.

To test co-op on one machine, run a second copy from the command line:

```
Godot_v4.8-stable_win64.exe --path . -- --host --autostart=2 --name=Host
Godot_v4.8-stable_win64.exe --path . -- --join=127.0.0.1 --name=Guest
```

**Dev flags** (after `--`; add `--headless` before `--path` to run without a window):

| Flag | Effect |
| --- | --- |
| `--solo`, `--chapter=N` (0-5) | Start the campaign at chapter N (0 Lights Out, 1 The Ascent, 2 Mercy General, 3 The Run, 4 Kestrel Station, 5 Red Silence) |
| `--pvp [--map=N]` | Start a solo free-for-all (0 = Hollow Star, 1 = Kappa Relay) |
| `--host --autopvp [--autopvp_delay=S]`, `--pvptest` | Host starts a free-for-all after S seconds / the host deals test damage to the first guest and prints the scores |
| `--nosteam` | Don't start Steam (run two copies on one PC, or play without your Steam account) |
| `--nosave` | Never write `user://settings.cfg`: recordings and tests leave your settings, loadout and name alone |
| `--noprefetch` | Skip loading the models in the background at startup |
| `--start_at=M`, `--checkpoint=N` | Start M metres along the route / at a checkpoint |
| `--class=ID`, `--weapon=ID`, `--difficulty=N` | Start as a class, holding a weapon, at a difficulty |
| `--heliplay` | Start Mercy General in the gunship's pilot seat |
| `--autodoor`, `--testhorde`, `--skipcutscene`, `--forcecutscene` | Open the shelter door / send a horde / skip cutscenes / play them even headless |
| `--debug` | Print enemies, players, truck, helicopter and holdout state every 5 s; check stairwell navigation |
| `--god` | You take no damage (for automated tests) |
| `--tp=x,y,z,yaw,pitch` | Put player 1 at a spot (degrees), for screenshots |
| `--shot=C:/x.png --shot_delay=S --shot_quit`, `--shot_tp`, `--shot_at=M`, `--shot_turn=R` | Save a screenshot after S seconds (optionally third person, M metres along the route, turned R radians) |
| `--demo [--demo_walk] [--demo_types=husk,runner] [--demo_delay=S]` | Hands-off demo gunner for recordings: packs of infected come at you every few seconds, and you turn and fire at the nearest |
| `--demo_loadout` | On the menu: open the Armory and cycle through the armour sets (use with `--nosave`) |

**Test robots** (each prints what it checked; see `docs/SMOKE_TEST_FEEDBACK.md`):

| Flag | What it drives |
| --- | --- |
| `--autobrief --autodrive [--vehicle=vireo]` | The Run: picks a ride and drives the whole route to the survey station |
| `--autoheli`, `--autostairdoor`, `--autowreck`, `--autoclear`, `--autobarricade`, `--autoshelter` | Fly the gunship over every rescue roof and land / open Mercy General's stairwell door / plant wreck charges / kill each holdout wave / build a barricade / light the beacon |
| `--climbtest`, `--cavetest`, `--crevassetest`, `--icetest` | The Ascent: climb the ice face / probe the cave mouth and Listener passage for anything that looks solid / list props near the ladder bridge / break the ice seal |
| `--eva_test=DIR` (with `--start_at=200`) | Kestrel: suits up, walks into the airlock, climbs out, welds the three breaches, climbs back in. Checks the camera never cuts and nothing fades |
| `--endtest [--fsclear]` | Light the beacon and fight (or clear) the final stand |
| `--eruptiontest` | Red Silence: start the Olympus Mons eruption 8 s in |
| `--abilitytest`, `--meleetest` | Fire every class power / swing every melee weapon on a pack of infected, then a Rocket Charge |
| `--wonderfire=blackhole\|control\|freeze`, `--wondertest` | Spawn ten infected and fire a wonder weapon at them / open the wonder case |
| `--dmgtest`, `--dev_aim`, `--burst=DIR` | Log health and difficulty / hold aim and log the scope state / save a frame every 0.25 s for 10 s |
| `--menu_shot=DIR`, `--gs_shot=DIR`, `--menutest`, `--friendtest` | Menu and Gunsmith screenshots / menu layout check / Steam friend list check |

## The campaign

Each map is a route of streets joined by intersections where the road turns. The side street you don't take is either walled off or a dead end hiding a special weapon crate or supplies (and usually something waiting). Every chapter has its own street style, sky, fog and skyline landmark.

A **prologue** (narrated title cards over black) tells the story so far before Chapter 1.

| # | Chapter | Look | What happens |
| - | --- | --- | --- |
| 1 | Lights Out | Crash site: ash under blue moonlight and orange fires | **ODST-style opening:** a dropship bay, klaxons, a hit, the pod drop and the hatch blowing off. **The Shrieker** waits halfway, a flight recorder tells you what hit the dropship, and the chapter ends **fighting up through the five-storey Halvorsen office**: lit cubicle floors, clear stairs with glowing step edges, infected waiting between the desks, a fallen beam to crouch under, and the beacon on the top floor. |
| 2 | **The Ascent** | A glacier in a blizzard: crags, pines, prayer flags, frozen lakes and ridges below | Uphill the whole way. Cross a bottomless **crevasse on Everest-style ladders** lashed end to end, survive an **avalanche** that buries the trail behind you, then **draw your ice axes and climb the 16 m frozen waterfall**: deep blue ice columns, a fixed rope, SPACE lunges for a high hold, and the axes leave glowing scars. The climb is a breather, so nothing follows you up. At the top, haul yourself over the lip, break the **ice seal** on the Saint Veyra cache (prototype weapons and **combat serums**), and go down the hazard-lit passage into the **Listener cavern**. |
| 3 | Mercy General | Hospital district, storm | Climb to Vesper's gunship. One player **flies** while the others man the doors: clear three rescue roofs, land on Mercy General and work down to the shelter. |
| 4 | **The Run** | A huge sunlit desert of dunes, mesas and black glass | Pick a ride from **Rook's garage** (the armoured carrier or one of four cars) and race across the desert as hordes of **Runners, Leapers and Ravagers** chase it down. **Drive it yourself** (see [Vehicles](#vehicles)) or let Rook drive and fight from the back. **The Behemoth** charges in. Reach the survey station. |
| 5 | Kestrel Station | Orbit: a ringed gas giant, Tethys below | Float through the station. **EVA:** the shutter won't open, so the orange harness rack is marked. Strap in and seal your helmet (first person), step into the airlock booth, and it cycles round you: red light, venting frost, the pressure counting down on the wall. The hatch above spins open onto space and you climb the ladder out onto the hull yourself. Weld three breaches, the last one up a ladder on the dorsal deck, then climb back down the hatch and the lock cycles you back into the station. No cutscenes, no fades. Your tether hauls you back if you stray. Ends with a warp jump. |
| 6 | Red Silence (finale) | Mars | **Intro:** the Long Night drops out of warp, falls through the Martian sky and sets down; you lower the cargo ramp yourself. Cross the outpost (find Dr Maren's last log). **Kill the Behemoth and Olympus Mons erupts**: burning rock rains down and a lava flow chases you, so outrun it to the uplink mast and **arm the planet cracker**. **Ending:** the warhead goes down the dig shaft and Mars breaks apart, with Maren's final recording: stop the flood at its source. |

**Final stand:** lighting a chapter's beacon draws in every infected nearby. One last horde comes through the way you came in, nothing new spawns after it, and the chapter only ends when **every last one is dead** (the objective counts them down and the waymarker points at the nearest).

**Gore and grime:** headshot kills burst the head, cleaves and explosions take limbs off, blood pools and sprays. Your armour and suit get steadily filthier over a chapter (time, kills and hits), and your squad sees it too.

**Story moments:** field recorders lie along the routes (press E to play them), plus the pod drop, the avalanche, the ice seal, the war rig's wheel, the warp landing, the ramp and the launch.

Chapters open with a camera fly-through cutscene (Space skips it in solo). Every line of dialogue is voiced. Bosses get a stark warning title card (CONTACT // BLOOM PATTERN CONFIRMED) and an intro shot. To finish a chapter, get everyone into the shelter and **light the beacon** (hold E). If the whole team goes down, the chapter restarts with the cash and gear you had at its start.

## Controls

Every key below can be **rebound** in **7 CONTROLS** on the menu (click an action, press the new key or mouse button; Esc cancels; Reset Defaults puts them back).

| Action | Key |
| --- | --- |
| Move / sprint (uses stamina) / jump | W A S D / Shift / Space |
| **Tactical sprint** | Double-tap Shift while moving forward (a faster burst, ~2.6 s) |
| **Mantle** (climb onto a ledge 0.5-2 m high) | Jump into it, or hold Space against it in the air |
| Crouch, or **slide** while running | C or Ctrl (pressing it just before landing also works) |
| **Prone** | Hold C / Ctrl for half a second while not sprinting. Release to stand; jumping also gets you up. Slow, but your recoil is lighter. |
| Slide-cancel (keep your speed) | Jump during a slide (speed boost), or crouch / sprint |
| **Dolphin dive** | Sprint, press **Space** to jump, then press **C / Ctrl** while you're still in the air. You launch forward flat out and land in a long belly slide. (Also works off a slide-jump.) |
| **Class ability** | F (Rocket Boots / Cloak / Repulse, see [Classes](#classes)). With Rocket Boots and a melee weapon in hand it becomes a **Rocket Charge**: you smash through everything in your path and finish with a ground slam. |
| Shoot / aim down sights | Left click / Right click |
| **Melee** (knife slash) | G (heavy melee weapons swing on left click). Within about 4 m you **lunge** at the infected in front of you, and a hard hit sends them tumbling. |
| Reload | R (guns also reload themselves when empty) |
| **Infrared sight** (thermal vision; stays on until you turn it off) | Y |
| **Build a barricade** | B (uses a barricade kit) |
| First / third person | T |
| Flashlight on / off | L |
| Shove | Z / middle mouse |
| Inspect weapon | V |
| Use, pick up, revive a teammate (hold) | E |
| Primary weapons 1-3 / sidearm / special | 1 / 2 / 3 / 4 / 5 / mouse wheel |
| Trauma kit (hold) / combat stim | H / Q |
| Frag grenade / firebomb | X / K (X throws a firebomb once you're out of frags) |
| Menu (settings, graphics) / fullscreen | Esc / F11 |

**Flying the gunship** (press E at the cockpit door): the mouse steers (the gunship turns to follow your view), W/S forward/back, A/D strafe, Space climb, C/Ctrl descend, Shift boost, left click fires the chin chaingun, **right click fires a missile** (12 on the wing rails; the pods empty as you fire), T switches between the cockpit and a chase camera, E leaves the seat once you've landed (the doors stay shut in flight). Everyone else presses E at the cabin to ride as a door gunner. It flies at a steady 36 km/h (61 with boost). The pilot gets a green helmet display: gun reticle, horizon and pitch ladder, a heading tape, speed, altitude and climb rate, a flight-path marker, and landing cues. In the cockpit view the canopy glass is hidden from the inside so nothing hazes the view.

**Waymarker and minimap:** a pulsing diamond with a label and distance always shows what to do next: open the door / lower the ramp, get on the war rig, climb the ice face, break the ice seal, the next stretch of route with the metres left, the stairwell, the gunship, the beacon, and in the final stand the nearest infected. Off screen it sticks to the edge with an arrow. A round **minimap** (top right) turns with you and shows the route, the waymarker, infected (red; specials orange, bosses big), teammates, the war rig, power-ups, the wonder case and recorders.

**Movement:** coyote time (you can still jump just after running off an edge), jump buffering (a jump pressed just before landing still happens), more air control, a small camera dip on landing, automatic step-up over kerbs, debris and sills up to 35 cm, and constant speed on ramps.

**Gunplay:** each burst has a learnable recoil pattern (the kick climbs over the first eight shots and drifts right then left), and the sights settle most of the way back when you release the trigger. The first shot of a burst is twice as accurate. Reloads hold the gun steady in a canted pose while the hands work, the gun body jolts on each beat (mag out, mag slapped home, slide racked, shell thumbed in, cylinder flicked shut), and the empty magazine tumbles out of view while the hand fetches a fresh one.

**Stamina and slide-cancelling:** sprinting, jumps, slides and dives use stamina. Slides you chain back to back cost more each time (8, 13, 18...), and a 1.6 s break resets the chain. Cancelling a slide in its first half gives back 40% of its cost, so quick, well-timed cancels are cheap and spamming isn't. The bar under the crosshair is white when you're fine, amber when one more slide or dive would leave you short, and flashing red with EXHAUSTED when you're winded. Exhausted, you can't sprint and you move 15% slower until it refills to 30.

**Carrying weapons:** up to **three primaries and a sidearm** (plus one special). A gun you pick up goes into the first empty primary slot; with all three full, it replaces the one in your hands. A sidearm always replaces your sidearm. Dropped purple wonder cases just hand you a random prototype, with no menu.

Health slowly regenerates up to 60 when you avoid damage for a few seconds. Trauma kits heal the rest. Stims give +40 health and 6 seconds of unlimited stamina.

## Classes

Pick your power on the **LOADOUT** page. It counts in both the campaign and PvP, and everyone can see it: each class wears its own gear. One key, **F** (rebindable), fires it. The bar above your stamina fills up as it recharges, and it pulses with **READY** when it's full.

| Class | Power (F) | Cooldown | What you see |
| --- | --- | --- | --- |
| **Jetstriker** | **Rocket Boots**: the camera pulls out to third person while the boot rockets fling you forward (you can't steer or shoot during the burn), then snaps back to first person | 6 s | calf thrusters flare, a fire trail |
| **Wraith** | **Cloak**: your body vanishes for 6 s. The infected can't see you at all, even while you shoot or cut them: they don't attack you. Other players see an occasional shimmer. | 20 s | hood and half-cape |
| **Warden** | **Repulse**: you plant your feet and fling your arms out (third person) while the chest core charges for a second, then a sphere of lightning bursts out of it and throws everything within 7 m back | 14 s | shoulder plates, glowing chest core; takes 15% less damage |

Class gear is hidden in first person (shadow only, like the rest of your body), so nothing hangs in front of the camera.

## Weapons

**Weapons:** VK-9 Sidearm, Hammer Magnum, **Twin Hammers** (akimbo magnums) and **Twin Wasps** (akimbo PDWs; the two guns fire in turn and kick independently, hip fire only), Wasp PDW, Breacher Shotgun, AR-77 Pulse Carbine (4x ACOG-style prism scope with an illuminated chevron and bullet-drop ladder), Riot Cannon and the Longwatch Rail Rifle (scoped). Every gun is a Blender model with gloved hands, its own inspect routine (V) and a hand-animated reload with matching foley.

**Heavy starter weapons:** **Revenant Chainsaw Gun** (left click fires bursting bolts from twin barrels along the spine; hold right click to rev the chain, which carves in a four-swing combo on its own: cleave, backhand, overhead chop and a heavy finisher, each with a blade trail and a short hit-stop. The engine idles while you hold it and bogs down as the chain bites. Anything caught on the teeth is held in place, blood sprays onto the blade and your visor, and kills dismember: the head comes off and tumbles while the neck pumps), **Hellfire Projector** (flamethrower), **Helion Charge Laser** (hold to charge), **Grimhammer Rocket Launcher**. **Melee weapons** (found and in the starter pool): Butcher Cleaver, Breach Sledge, Ash Machete, Solace Arc Blade, and two new ones. The **Thunder Maul** calls down a lightning shockwave on each heavy third or fourth blow. The **Ember Glaive** has a long reach and sets the infected burning.

**Special weapons** (found in the world, slot 3): **Lumen Lance** (piercing beam), **Ripsaw** (grenade launcher with a chainsaw), **Furnace** (flamethrower), **Breaker Blade** (charge, then launch enemies).

Added in 2.2, all original designs, modelled in Blender (`tools/blender/weapons.py`):

- **Ripcord Sawcarbine**: a carbine with a chain blade underneath. Left click fires; hold right click to rev the blade and carve whatever is in front of you. The blade has no fuel and never runs dry.
- **Vanta Marksman**: a semi-auto marksman rifle with a long scope.
- **Bulwark LMG**: a 120-round drum.
- **Kite Machine Pistol**: a full-auto sidearm.
- **Heavy melee**: the **Butcher Cleaver**, **Breach Sledge** and **Ash Machete**. Short reach and a narrow arc, so you have to aim them, but every hit lands hard: hit-stop, gore, a big shove, and kills often tear the infected apart. They swing in a 4-hit combo.
- The Chainsword's reach is down to 2.6 m, and the Ripsaw now refuels while you're not using it.

**The Solace Arc Blade:** An original hard-light melee weapon: one straight amber blade on an angular hilt with a gold collar. **Left click** swings a 4-hit melee combo (short reach, big hits, kills often cut them apart). **Right click** hurls a crescent **slash-wave** that flies about 22 m and cuts through everything in a 1.8 m lane (1.3 s cooldown).

**Wonder weapons:** every chapter (except the EVA) has one **wonder case**, always in the same place: at the side of the main route, **40% of the way through the chapter**. A tall violet beam of light marks it from down the street, it's a purple square on the minimap, and once you're within 70 m the waymarker switches to **WONDER CASE** and leads you to it. Hold E to open it and pick one of three super weapons (it goes in your special slot, key 3; one case per chapter, first come first served in co-op):

* **Singularity** (5 shots): fires a black hole that drags every infected nearby into it and crushes them;
* **Puppeteer** (1 shot): a green pulse that turns the infected around it on each other for 25 seconds;
* **Chronos** (3 shots): freezes time for everything within 32 m for 8 seconds, so you can cut them down.

**Combat serums** (from the cave cache, Blender injectors): **Adrenal** +35% speed, **Titan** half damage taken, **Fury** +60% damage. Each lasts 60 seconds.

## Enemies

**Enemies (the Bloomed):** Husks (the horde), **Sporers** (lob spore sacs), **Needlers** (bone-needle volleys), **Stalkers** (lunge and retreat), **Wisps** (floating orb-shooters), **Screamers** (hide dormant, then shriek for the horde), **Phasers** (blink short distances), **Berserkers** (tough and relentless, a flurry of fast hits). In daylight chapters, **swarm runners** are husks 40% faster. Bosses: the Shrieker, the Matriarch and the Behemoth.

**New infected** (The Run): **Runners** (rag-wrapped, amber goggles, very fast), **Leapers** (bone spurs and spines; they pounce in long jumps) and **Ravagers** (huge, armoured in black glass; they ram the rig).

Added in 2.2:

- **Hexer** (every chapter): a robed spellcaster that keeps its distance and casts a glowing sigil under you; a second later it erupts, so keep moving. Every third cast it rings you with four of them.
- **Skitter**: small, starved and fast; it comes in packs inside the hordes.
- **Shellback**: a hunched brute with bone plate over its chest and head. Shots from the front do about a third of their damage, so flank it.
- Hordes are much bigger (22 + 6 per player, scaled by difficulty) and come two at a time. On Nightmare and Dark Matter up to 45% of a horde comes from behind you. In the office chapter some of every horde climb the outside walls and come in through the smashed windows.
- **Holdouts** ("kill them all before you move on") now spawn their waves 14-32 m away, on the same level as you, with a real path in, so they come at you over open ground instead of trickling in from somewhere you can't reach. Any that get stuck or wander off are brought back, and once six or fewer remain they glow red through walls.

## Power-ups

Eight power-ups appear along every route, up to three per stretch: Endurance, Quick Hands, Swiftness, Vitality, **Deadeye** (+25% gun damage), **Bulwark** (25% less damage taken), **Scavenger** (refills all ammo) and **Overdrive** (your class ability recharges twice as fast). Each one bobs and spins on a stand, sits in a glowing ground ring and sends a coloured beam of light 14 m up, so you can spot it from down the street. It also shows on the minimap as a star, pinned to the rim when it's out of range.

## Vehicles

### The Run: Rook's garage

Talk to Rook before the run to open **Rook's garage**:

- the armoured carrier (a troop bay for everyone);
- the Scorcher, a blown muscle car;
- the Vireo GT sports coupe;
- the Mule open jeep;
- the Sandflea dune buggy.

Browsing swaps the parked vehicle. To drive, press **E** at the driver's door.

Controls: **W** gas, **S** brake / reverse, **A/D** steer, **SPACE** handbrake (kick the tail out and drift), **T** to cycle cockpit / chase / bonnet views, **E** to hand the wheel back.

The cockpit view has a dashboard, a turning wheel and a gear lever. The instruments show a speedometer, a tachometer with redline, the gear, an H-pattern shift gate and a drift meter.

In the cars, everyone else takes a passenger seat and can shoot (**SPACE** hops out). Rook rides shotgun and fires at the infected while you drive, or drives himself while you ride. Both work in solo play.

**Barricades on vehicles:** Press B while you're on or right beside the armoured carrier (The Run) and the barricade is bolted to the vehicle, not the road: it rides along as plating across the bay or the tailgate.

### Cars on the street

Parked cars (Blender sedans, hatchbacks and pickups) are solid: jump on the bonnet, then the roof. Shoot one and it starts smoking and burning below a third of its health, then blows a few seconds later (or at once if you keep shooting). The blast kills infected within 8 m and hurts players within 5 m. The body jumps and lands charred with the hood thrown open, and nearby cars chain-react. Grenades, rockets and gunship missiles set them off too.

## Level features

### Final stand, bounds and stims

- **Final stand:** lighting the beacon brings one fixed horde, and nothing else spawns after it. The counter is exact. Lost infected are brought to you out of sight, and the last 10 show through walls.
- **Out of bounds:** past the map edge (or under it) you get a 5-second countdown to get back.
- **Stims:** every survivor starts every chapter with at least one combat stim (Q).

### Barricades

you carry 2 kits (3 in Depot 9; the holdout hands out more between waves). B puts one 2 m in front of you: chest high, so you can shoot over it. Enemies that walk into it stop and smash it (bosses smash much harder); planks fall off as it weakens.

### The office tower: climbers and window boards

- **Pathing:** Runners, Skitters, Leapers and Ravagers only sprint straight at you on your own level. When you're a floor up, they follow the stairs like everyone else. Any infected stuck for 4 s, or standing under you with no route left, comes back in up the stair core onto your floor.
- **Window boards:** every smashed office window can be boarded up from inside (**hold E** at it). Infected that climb the outside wall hang on the sill, clawing at the boards until they break, and then climb in. Hold E again to repair them. Your survivor calls it out when a window is breached.

### High ground

Every route now has **scaffold towers**: a ladder (with an amber lamp) up to a railed deck 5-7 m high, ammo on top and sometimes a power-up.

The Lights Out office tower has five storeys: a central switchback stair core with railings (open, not against a wall), plus an exterior fire escape on the back wall. Half the low and mid-rise buildings on the city streets have a steel ladder up the front, marked by a small amber lamp, so you can take the roof and shoot down.

### Scenery

The Ascent is ringed by two real mountain ranges, made of procedural ridged-noise terrain with craggy summits and snowfields (snow sticks to the high, flatter faces). On Mars you can see space through the thin atmosphere: a star field, two small moons and a pale blue point of light low over the horizon.

### Voice lines and captions

Your survivor talks as things happen: dashing, cloaking, diving, new guns, power-ups, low ammo, a boss, climbers on the walls, a breached window, an area cleared, and more. Every spoken line in the game is **captioned**: radio and cutscene lines in the subtitle panel, your own and your teammates' lines just above it ("YOU: ..." or their name). Your survivor has male and female barks for reloading, kills, getting hurt, going down, the horde arriving and mission starts.

## Menu, loadout and appearance

The game opens on a title screen: the flickering DARK MATTER title split into cyan and magenta ghosts, an orbital targeting reticle turning slowly behind it, a heartbeat, whispers, the piano score and a **PLAY** button. PLAY cuts through static to the **Bloom terminal**, the main menu:

* a **command rail** on the left: **1 Play Solo · 2 Play with Friends** (Host on Steam / Host by IP / Join expand underneath) **· 3 PvP · 4 Loadout · 5 Difficulty · 6 Settings · 7 Controls**, each sliding out on hover and explaining itself underneath;
* a **mission dossier** on the right for the chosen chapter: a huge chapter number, the opening briefing, the objective, terrain and weather, and the known hostiles and boss;
* a **transmission ticker** of radio chatter crawling along the bottom, under scanlines and a violet vignette. Your survivor stands between the two.

The version and build number are in the bottom-right corner.

### The Loadout page

The Loadout page has two columns:
- **Power:** your class.
- **Weapons:** which primary you start every chapter with, a camo for every gun at once, or the Gunsmith for per-gun camos.

Under them, **ARMOUR & APPEARANCE** opens its own page:
- **Suit:** body, set, paint, camo, trim and visor.
- **Face & hair:** face, hair, hair colour and facial hair.
- **Full Armory:** a 3D preview where you can mix pieces from different sets.

**Back to Loadout** returns you.

New in 2.2, all original designs:
- **Bastion**: layered powered plate, a slab helm with a narrow visor bar, three-tier pauldrons and a hexagonal chest reactor.
- **Atlas Frame**: a mech exoskeleton, a caged helm with twin optics, hydraulic pistons along every limb and a power spine.
- **Hair and beards:** Long Waves, Side Braid, Curls and Buzz Fade hairstyles, plus Boxed Beard, Chin Strap and Long Beard. The male frame is broader and heavier, and the female frame has narrower shoulders.

### Armory, skins and Gunsmith

**Armory** (MMORPG-style character creator): male or female body, six sculpted faces (Blender), skin tone, eye colour (including glowing Cyber Cyan and Infected Red), markings (scar, war paint, cyber lines, freckles), fifteen hairstyles (long, bob, high ponytail, twin tails, pixie, buns, crown braid, crop, undercut, man bun, spiked, slick back, mohawk, long, shaved), hair colour and facial hair. The camera zooms onto the face while you edit it. Then the armour: five sets (Ranger, Vanguard, Wolf, Shade, Synchro) mixed per piece, paint, trim and visor colours. Female armour is moulded Warframe-style (sculpted bust plates, waist taper, faulds, glow lines). Helmets hide all hair.

**Animated skins** (marked ✦): guns and armour can wear moving, glowing finishes drawn by `shaders/animated_skin.gdshader`: circuit traces with light pulses running along them, flowing molten cracks, rising flames, drifting galaxy nebulae with twinkling stars, rippling aurora, a dark-matter vortex, crackling plasma arcs and a flickering hologram with scanlines. The pattern is projected in the object's own space, so it sticks to the gun or body as it moves. The armour versions are the ✦ entries in the Armory's camo list.

**Gunsmith attachments:** each gun can take an optic (iron sights, red dot, holographic or its factory scope), a suppressor (the infected can't hear your shots), an extended magazine (+50%) and, on the rifles, an underbarrel grenade launcher (**N**, 3 rounds, refilled at ammo crates). The model changes to match.

**Gunsmith:** 40+ camos for every gun, including the cave prototypes and the three wonder weapons (melee weapons keep their own finish). The list scrolls. Classics in several colourways: woodland, digital, tiger, hex, carbon, damascus, gold, rose gold, diamond, dark matter. Plus new finishes, some of which glow: neon circuit, molten / plasma lava, galaxy, nebula, dragon scale, chrome, black chrome, marble, aurora, hellfire and blue flame, splinter, zebra and candy stripe.

## Difficulty

**5 DIFFICULTY** on the menu cycles four levels (the host's choice applies to everyone in co-op):

| Level | Enemy health | Damage you take | Horde size | Health regen |
| --- | --- | --- | --- | --- |
| Recruit | 70% | 55% | 70% | 130% |
| Veteran | 100% | 100% | 100% | 100% |
| Nightmare | 145% | 150% | 130% | 80% |
| Dark Matter | 200% | 220% | 170% | 50% |

## PvP: free-for-all

A pub-shooter mode: everyone for themselves, first to **30 kills** or the most kills after **10 minutes**, then an automatic rematch on the same map 15 s later.

* **Start it:** **P · PVP LOBBY** on the menu. Pick a map, set your class, then **HOST PVP ON STEAM** (invite friends from the lobby), **HOST PVP BY IP**, or **PRACTICE SOLO** to walk the map alone. In the lobby the host clicks **START FREE-FOR-ALL**.
* **Class builds:** **CLASS BUILD** in the PvP lobby. Pick a ready-made class or **Custom**, then choose a primary, a sidearm, a lethal (frag or none) and one perk from each tier. Your build is saved and every life starts with it.

| Class | Loadout | Perks |
| --- | --- | --- |
| Assault | Pulse carbine, VK-9, frag | Scavenger, Steady Aim, Toughness |
| Rusher | Wasp PDW, VK-9, frag | Lightweight, Quickdraw, Marathon |
| Marksman | Longwatch rail rifle, Hammer Magnum | Lightweight, Quickdraw, Ghost |
| Breacher | Breacher shotgun, Hammer Magnum, frag | Flak Jacket, Fast Hands, Marathon |
| Gunslinger | Twin Wasps, Twin Hammers, frag | Scavenger, Fast Hands, Toughness |

| Tier | Perks |
| --- | --- |
| 1 | **Lightweight** (move 10% faster) · **Scavenger** (kills refill your ammo) · **Flak Jacket** (half explosive damage) |
| 2 | **Quickdraw** (aim 40% faster) · **Fast Hands** (reload and swap 40% faster) · **Steady Aim** (tighter hip fire, 25% less recoil) |
| 3 | **Ghost** (never on enemy radar) · **Marathon** (unlimited sprint, longer tactical sprint) · **Toughness** (no flinch when shot, health returns sooner) |

* **Killstreaks** (kills without dying): **3 UAV** (every enemy on your radar for 25 s) · **5 Overclock** (faster fire rate and reloads for 20 s) · **7 Aegis Plating** (40% less damage until you die).
* **Radar:** enemies show as red dots for 2 s after they fire (unless they run Ghost), or all the time while your UAV is up.
* **Rules:** 100 health that fully regenerates after a few seconds out of fire, headshots ×1.5, knife = one hit, frags hurt everyone (yourself too), 3 s respawn at the spawn furthest from enemies, 2 s spawn protection (it ends if you shoot). Suicides cost a kill unless someone hurt you in the last 5 s; then they get the kill.
* **HUD:** clock, your score, the leader, active streaks; kill feed (top right); medals (double / triple / fury / frenzy kill, headshot); hold **Tab** for the scoreboard (kills, deaths, K/D, best streak).
* **Hollow Star** (`scripts/level/ship_builder.gd`, the default map): a derelict carrier in high orbit, 96 × 64 m, with a starfield and the planet outside its windows. It's an original layout built on the habits good arena-shooter maps share:
  * three lanes with different ranges: the **Observation Gallery** (north: long window, pillars every 8 m to break the long sightlines), the **Hangar** (centre: a docked shuttle blocking the straight line across, catwalks and a bridge over the shuttle for high ground that is exposed from every side, one ramp at opposite ends) and the **Maintenance Tunnels** (south: a 3.3 m ceiling, two parallel corridors with three crossings, red emergency light, staggered crates);
  * two spawn decks, the **Bridge** (west: raised command dais, viewport) and the **Reactor** (east: a glowing core to fight round), each joined to all three lanes;
  * side rooms (the **Cargo Hold** and **Medbay**, with glass partitions) for rotating and flanking without crossing the middle;
  * a waist-high slit window from the Gallery into the Hangar: a risky shortcut sightline;
  * rotational symmetry, so both halves play the same.
* **Kappa Relay** (`scripts/level/arena_builder.gd`): an 84 × 84 m relay station on a plateau at dusk, with three lanes:
  * a raised central plaza with ramps on every side, corner cover and a hologram mast;
  * two two-storey habs in opposite corners, with inside ramps and upper windows over the plaza;
  * a container yard under a gantry crane;
  * a neon-lit covered arcade;
  * two sniper perches.

  Every walkable surface is a smooth ramp or flat slab, edges are trimmed with neon, and floodlights cast long evening shadows.

## Playing over Steam

The game uses [GodotSteam](https://godotsteam.com/) 4.24 (GDExtension, MIT, in `addons/godotsteam/`) with Steam's free test App ID **480** ("Spacewar"). Any Steam account can use it, with no store page and no fee. Friends see you as "Playing Spacewar".

1. Everyone starts **Steam** first, then the game.
2. The host clicks **HOST ON STEAM** (or **HOST PVP ON STEAM** in the PvP lobby).
3. Invite: **INVITE STEAM FRIENDS** opens an in-game list of your Steam friends (people already playing listed first) with an **INVITE** button each (`Steam.inviteUserToLobby`). A friend with the game open gets a **JOIN** pop-up (the `lobby_invite` callback). Or click **COPY LOBBY CODE** and send the code: friends paste it into the JOIN box on the main menu, which accepts an IP or a lobby code.
4. Traffic goes through Steam's relay, so nobody forwards ports. The host then starts the campaign or a free-for-all.

The Steam overlay (Shift+Tab) only attaches to games started from the Steam library, so the game doesn't depend on it: it tries the overlay's invite dialog and always shows its own list as well.

**Your Steam login:** the game never sees or stores a password or token. GodotSteam asks the Steam client that's already running on your PC who is signed in, which is why you're "logged in" automatically. Start with `--nosteam` to play without it.

**Releasing on Steam properly** (your own store page, achievements, the game's own name in friends lists) needs a Steamworks account and the one-off Steam Direct fee. Then set `STEAM_APP_ID` in `autoload/platform.gd` to your App ID and upload the export with SteamPipe.

## Sharing a playtest build with friends

The game exports as a single Windows program (no install needed):

1. In Godot: **Project → Export… → Windows Desktop → Export Project**, or from a terminal:
   `Godot_v4.8-stable_win64_console.exe --headless --path . --export-release "Windows Desktop" build/DarkMatter/DarkMatter.exe`
2. Zip the `build/DarkMatter` folder (it holds `DarkMatter.exe` and `HOW TO PLAY.txt`).
3. Your friends unzip it anywhere and double-click **DarkMatter.exe**. Windows SmartScreen may warn about an unknown publisher: **More info → Run anyway**. For co-op, one of you picks **Host Co-op** and the others **Join** with the host's IP (see [Co-op](#co-op)).

The zip is bigger than most email limits (Gmail and Outlook cap attachments around 20-25 MB), so share it through Google Drive, OneDrive or WeTransfer and send the link.

## Settings, graphics and performance

**Esc > Settings & Graphics** (also on the main menu) has: field of view (70-120°, default 95), render scale (FSR upscaling, the biggest speed-up), brightness, a quality preset, and toggles for shadows, volumetric fog, reflections, ambient occlusion, bounce lighting (SSIL), bloom, film effects, ink outlines, lo-fi dither, smog, anti-aliasing and texture filtering. There's no motion blur. The settings screen shows which graphics card is in use.

**NVIDIA / AMD vs Intel graphics:** Godot already asks Windows for the high-performance GPU on laptops with two GPUs, and its Vulkan renderer prefers dedicated cards. The console prints the chosen card at startup (`[Game] GPU: ...`). If it ever shows Intel, open Windows **Settings > System > Display > Graphics**, add the game's `.exe` (or the Godot editor `.exe`) and set it to **High performance**.

**Lighting:** ACES tonemapping; a low sun by day (34°) for long modelling shadows over a cool sky fill; soft contact-hardening shadows over four blended cascades; volumetric fog with aerial perspective (distance fades into the sky colour); SSAO, SSR, optional SSIL and SMAA; and a tight bloom that only catches genuinely bright things (threshold 1.0, capped hot cores, halos that stay close to the light).

### Performance

What the expensive effects cost, and what the game does about it. Typical GPU figures at 1080p on a mid-range card (GTX 1660 / RX 5600 class); the full table is in `docs/INSTRUCTIONS.md`:

| Effect | Cost | Notes |
| --- | --- | --- |
| Directional shadows (4 splits) | 1.0-3.0 ms | Scales with casters; enemies past 16 m cast none |
| Volumetric fog | 1.0-2.0 ms | Fixed cost, shed second by the governor |
| SSR | 0.8-2.0 ms | Settings toggle |
| SSAO | 0.5-1.0 ms | Shed third |
| SSIL | 1.5-3.0 ms | The dearest, shed first |
| Glow, SMAA | ~0.3-0.6 ms each | |

* **Auto performance** (`perf_governor.gd`): if the frame rate stays under 45 for five seconds, the game turns off the most expensive effects one at a time (SSIL, volumetric fog, SSAO, then 85% render scale) and tells you what it did. This only lasts for the session; your saved settings don't change. Turn it off with `"auto_perf": false` in settings.
* **Body pool:** 16 husk bodies (the most common enemy) are built while the level loads, behind the black cover, and the pool is topped up in quiet frames. A horde takes bodies from the pool instead of building them mid-fight (1-6 ms each).
* **Spawn throttle:** however big the burst (a horde, a swarm, an office floor, a final stand), at most 2 enemies are created per physics frame; the rest queue up.
* **Distance tiers:** past 16 m an enemy casts no shadow and animates at half rate. Past 32 m it hides its body and is drawn as one instance of a merged silhouette in a single `MultiMeshInstance3D` (`crowd_lod.gd`). Tiny details (teeth, claws, veins) stop drawing past 24 m.
* **Vehicle LODs:** cars and wrecks switch between four hand-made levels of detail by distance (0-28 m, 28-60 m, 60-110 m, 110 m+), with overlapping margins so they don't flicker. The furthest casts no shadow.
* **Fewer draw calls:** the plain colour slots of each hard-surface model are merged into one surface, so a wreck is 2 draw calls instead of 6-7.
* **Warm-up:** every enemy material, one body of each enemy type and every combat effect (blood, gore, impacts, tracers, decals, explosions, fire, smoke) are drawn once in front of the camera behind the loading cover, so their shaders compile before you can see.
* **Load times:** at startup, while you're in the menu, every model file and the level and shop scenes load on background threads (`ResourceLoader.load_threaded_request`) and stay in memory for the session. Procedural materials, meshes and body kits are cached across rounds in `Mat`, `Props` and `Humanoid`.

## Versions and tests

- **`version.json`** holds the version (`3.0.3`), a **build number** that goes up on every stamped build, the git commit, the build date, the channel (dev or release) and the save format. The menu shows it in the bottom-right corner, the log prints it at start-up, and `project.godot` carries the same version.
- **`python tools/stamp_build.py --out build/DarkMatter`** bumps the build number, records the commit (with a `+` if built from uncommitted changes) and writes `BUILD_INFO.txt` next to the exported game. `--version 3.1.0` starts a new version.
- **Unit tests:** `godot --headless --path . -s res://tests/run_tests.gd -- --nosteam` (or `tools/run_tests.sh`). About 700 checks in 6 seconds; the exit code is the number of failures. They check that:
  - every script compiles;
  - every function called with `.rpc()` still has its `@rpc` annotation (losing one once stopped enemies doing damage);
  - the weapon catalog is valid, melee reach is short, and every gun model is in `weapons.glb`;
  - every car and wreck has LOD0-3, each lighter than the last, and placed wrecks get their LOD children;
  - weathered models merge their colour slots but keep the surfaces the game recolours (`Paint`, `Glass`), and the weathered shader compiles;
  - every chapter's infected types and bosses exist;
  - higher difficulties are never easier;
  - the 3-primaries + sidearm inventory rule holds;
  - classes and power-ups are complete;
  - `version.json` is well formed;
  - every action has a default key.
- **Smoke tests:** `docs/SMOKE_TEST_FEEDBACK.md` lists the headless run of every chapter and each test robot, with what it should print. Run them before every release.
- **Round checklists:** `docs/INSTRUCTIONS.md` holds the latest round of feedback and how each item was checked.
- `CHANGELOG.md` lists what changed in each version.

## Blender assets

Every 3D model in `assets/models/` is generated by a Python script in `tools/blender/`, so it can be rebuilt or tweaked at any time. Run one inside Blender (Scripting tab, or the Blender MCP), or headless:

```
blender --background --python tools/blender/props.py
```

Set `HARROW_EXPORT=0` to build without exporting. `common.py` holds the shared helpers. Coordinates are given in Godot's axes (`G(x, y, z)` maps them to Blender's, because glTF turns Blender's +Y into Godot's -Z).

| Script | Exports | What it is |
| --- | --- | --- |
| `gunship.py` | `gunship.glb` | Vesper's gunship Corvid: armoured hull (boolean-cut cabin and doors), tandem open cockpit, wire-frame glazing, wing pods, chin turret, 4 rail missiles, 5-blade rotor and tail rotor as separate parts the game spins |
| `characters.py` | `zombie_kit.glb`, `armor_kit.glb` | Parts that attach to the procedural rig (below): gaunt skulls, a fanged jaw, sinewy arms, hooked claws, ribs and a spine ridge for the infected; helmet, visor, cuirass, pauldrons, gauntlets, knee pads and pack for survivors |
| `bodies.py` | `body_kit.glb` | Sculpted body shells that replace the infected's lathed tubes: three torsos with torn shirts (pecs, shoulder blades, cloth folds, ragged hems, hanging tatters, skin and wounds showing through the tears, exposed ribs), belted cargo trousers, creased trouser legs (one variant torn off at the calf), and laced boots with a sole and toe cap. Survivors get the boots too |
| `props.py` | `palms.glb`, `rocks.glb`, `bloom.glb`, `lifeguard.glb` | Palm trees, weathered sandstone rocks, glowing Bloom growths (metaballs) and a lifeguard tower |
| `weapons.py` | `weapons.glb` | Every gun (pistol, revolver, PDW, both shotguns, carbine with ACOG, sniper, rocket launcher) with moving parts as separate nodes (`<gun>__mag`, `__slide`, `__bolt`, `__pump`, `__cylinder`...), plus the knife, gloved hands (grip, support and pointing poses), a bracer, a 12-gauge shell and a speedloader |
| `cars.py` | `cars.glb` | Sedan, hatchback and pickup, each with a separately pivoted hood so it can blow open; paint is recoloured per car and charred when it explodes. Hand LODs `_LOD1`-`_LOD3` |
| `landmarks.py` | `ferris.glb`, `cathedral.glb` | Skyline landmarks: the Brightwater Ferris wheel (the wheel turns), a gothic cathedral |
| `heads.py` | `heads.glb` | Six sculpted heads (three male, three female) with eyes, irises, lids, brows, lashes, lips and ears; marking decals; beard, goatee and stubble; fourteen hairstyles built from a scalp shell plus Catmull-Rom strand tubes |
| `armor_sets.py` | `armor_sets.glb` | The five armour sets, male and female; the female cuirasses are moulded (bust cups, under-bust tuck, waist taper, faulds, glow lines, high collars) |
| `vehicles.py` | `carrier.glb`, `pod.glb` | Rook's armoured carrier (hollow cab with see-through windscreen and side windows, enclosed troop bay, firing band, turning wheels); the ODST-style drop pod (hull with a boolean-cut door, padded interior, seat and straps, hatch) and the dropship that crashes in the intro |
| `serum.py` | `serum.glb` | The combat-serum auto-injector (glowing vial recoloured per serum) and its case |
| `wrecks.py` | `wrecks.glb` | Wrecked cars for the road and beach: burnt sedan, rusted pickup, faded sedan, each with cut wheel arches and four visible wheels (some flat). Hand LODs `_LOD1`-`_LOD3` |
| `space.py` | `station.glb`, `mars.glb`, `astro_kit.glb` | Kestrel Station interior modules and hatches, Mars rocks and outpost, the astronaut suit kit |
| `rides.py` | `rides.glb` | Rook's garage: the Scorcher, Vireo GT, Mule and Sandflea, their wheels, and the cockpit dash, steering wheel and gear lever |
| `cliffs.py` | `cliffs.glb` | The Ascent's mountain cliffs |
| `listener.py` | `listener_head.glb` | The Listener's head (the Ascent cavern) |
| `ship_wreck.py` | `long_night_wreck.glb` | The crashed *Long Night* at the start of Red Silence, with a doorway cut in its tail |
| `ability_fx.py` | `ability_fx.glb` | Class power effect meshes (thruster flames, the Repulse shockwave) |
| `render_gallery.py` | `docs/media/models/*.jpg` | The README's model renders: each set in a plain studio, framed automatically |
| `audit.py` | (report) | Game-ready audit of every model: triangles, material slots, loose geometry, zero-area and back-to-back faces, weldable vertices. Writes `build/asset_audit.json` |

**Game-ready export:** `export_glb` (in `common.py`) cleans every mesh on the way out: modifiers applied, triangulated (beauty), zero-area and back-to-back faces and loose geometry removed. Vertices are not merged by distance, because split vertices carry the hard edges. `make_lods(ob)` adds `<name>_LOD1..3` at 1/2, 1/4 and 1/8 of the triangles, with sharp edges re-marked so flat panels stay flat; the game draws them by distance (`Props.add_lods`: 0-28 m, 28-60 m, 60-110 m, 110 m+).

**Materials in game:** the hard-surface sets (vehicles, wrecks, station, gunship, outposts, landmarks) get `assets/shaders/weathered.gdshader` via `Mat.weather_mesh`. PBR values are separated by material name: paint is a dielectric with a clearcoat, glass a smooth dielectric, bare metal fully metallic, rubber and char rough. Wear is procedural and needs no UVs: roughness breakup, grime that climbs from the base, dust on upward faces, edge chipping on bevelled edges (paint chips to bare steel), and micro-scratches in the highlights. The plain flat-colour slots of each mesh merge into one palette surface (colour per vertex, PBR values in CUSTOM0), so a wreck is a few draw calls instead of seven. Surfaces the game recolours by name (`Paint`, `Glass`, `Hull`...) stay separate.

The techniques: lofted superellipse sections for hulls and limbs (`|x/a|^p + |y/b|^p = 1`; p = 2 is an ellipse, larger p is boxier), Exact booleans for cut-outs, a wireframe modifier for window frames, metaballs for organic growths, displacement noise for rocks, and smooth-by-angle shading.

**How the kits stay animated:** each kit part is modelled in its joint's local space (a skull around the head joint, a forearm hanging down from the elbow) and is simply parented to that joint in `humanoid.gd`, so all the procedural animation (gait, reach, jaw, ragdoll-ish deaths) moves it with no skeleton or animation files. Materials named `Skin`, `Shirt`, `Pants`, `Shoes`, `Armor` and `Visor` in the glb are swapped at run time for the body's own colours, so every infected and survivor still looks different. Each mesh is loaded once and shared by every body.

### Replacing whole characters

Export `.glb` files into `assets/models/` with these names: `survivor.glb`, `husk.glb`, `sporer.glb`, `needler.glb`, `stalker.glb`, `screamer.glb`, `behemoth.glb`, `matriarch.glb`. They replace the placeholder bodies automatically. Animations named `idle`, `walk`, `run`, `attack` and `death` play by themselves. See `assets/models/README.md` for the details (scale, facing direction).

## How the code works

```
autoload/            Global singletons, loaded before any scene (Project Settings > Autoload)
data/                The game's numbers and story (no logic): weapons, chapters, classes, armour, PvP, rides, barks, version
scenes/              menu.tscn, level.tscn, shop.tscn (the ending screen); each is one node plus a script
scripts/level/       Building and running a chapter
scripts/actors/      Players, enemies, projectiles, the procedural bodies
scripts/weapons/     The first-person weapon models and their animation
scripts/fx/          Materials, particles, light flicker
scripts/net/         Multiplayer helpers
scripts/ui/          HUD, menu, shop, settings
shaders/             Post-processing, ink outlines, smog, thermal, ocean, animated skins
tools/               Dev tools (tests, build stamping, voice/music/sfx generators, GIF capture), tools/blender/ (model scripts)
tests/               run_tests.gd, the unit tests
assets/              PBR textures, skies, font, models/ (Blender exports), shaders/ (weathered PBR), voice/ (voiceover WAVs), sfx/
docs/                Smoke-test and round checklists; media/ (README GIFs and renders), screenshots/ (older shots)
prototypes/          The earlier 2D top-down and 3D arena versions (not used by the game)
addons/              GodotSteam (GDExtension) and the Godot AI editor plugin
```

### The big picture

**Multiplayer model:** the host is the authority. It runs the enemy AI, the director, events, the truck, the helicopter flight and the win/lose checks. Each player's own machine controls their survivor's movement and aiming. Godot's `MultiplayerSpawner` creates players and enemies on every machine, and `MultiplayerSynchronizer` streams their positions. One-off actions travel as `@rpc` calls ("I hit enemy Z12 for 40 damage", "build a barricade here"). The map itself is never sent over the network: every machine builds the same route from the same random seed.

**Godot basics used everywhere:** a game is a tree of *nodes*. A script `extends` a node type and Godot calls its `_ready()` once when it enters the tree, `_process(delta)` every rendered frame and `_physics_process(delta)` every physics tick (60 per second). `delta` is the seconds since the last call, so `position += velocity * delta` moves at the same speed on any frame rate. A recurring trick: `x = lerp(x, target, 1 - exp(-k * delta))` eases x toward a target at the same rate whatever the frame rate (exponential smoothing; bigger k = snappier).

## Every script, explained

### autoload/

**`game.gd` (Game)** holds everything that must survive a scene change: which chapter you're on, money, loadout, settings and the input map (it creates the key bindings in code with `_keys()`). It also moves the game along: menu → chapter → shop → next chapter → ending. The host triggers scene changes with RPCs so all peers switch together. Graphics presets are rows of booleans (shadows, fog, reflections, SSAO, bloom, film, MSAA, aniso, render scale, SSIL) copied into the settings, saved to `user://settings.cfg` with `ConfigFile`. It also parses the dev flags into `Game.cmd`. At startup it prefetches every model and the level and shop scenes on background threads and pins them for the session (`_prefetch_assets`). There is no shop between chapters: `_load_chapter` goes straight to the next one, and `shop.tscn` only shows the ending. `--nosave` makes `save_settings` a no-op.

**`net.gd` (Net)** handles hosting, joining and the player list. Hosting makes an `ENetMultiplayerPeer` server on port 24680; joining makes a client. Solo play uses `OfflineMultiplayerPeer`, which makes this instance a one-player server, so solo and co-op run exactly the same code. `players` maps peer id → name and colour index. `sender_id()` wraps `multiplayer.get_remote_sender_id()` (it returns 1 for calls you make to yourself) so RPC handlers can check who's asking.

**`platform.gd` (Platform)** wraps Steam (GodotSteam). It starts Steam with App ID 480, runs its callbacks, reads `+connect_lobby` from a Steam invite launch, and gives the player name (your callsign; the Steam name only if you never set one). Without Steam (not running, `--nosteam`, or the addon removed) everything falls back to direct IP. **`net.gd` (Net)** has two transports: ENet over UDP 24680, and Steam (`steam_host` opens a friends-only lobby and a `SteamMultiplayerPeer` host; `steam_join` joins a lobby and connects to its owner; `join_requested` handles "Join Game" from the friends list; `steam_invite` opens the overlay's invite dialog).

**`sfx.gd` (Sfx)** makes every sound effect from maths at startup; the only audio files are the voiceovers. A sound is an array of samples at 22,050 per second, turned into an `AudioStreamWAV`. The building blocks:
* **Noise** (`randf()*2-1`) for hiss, rain, explosions; **sine** `sin(2π·f·t)` for tones; **envelopes** such as `exp(-k·t)` for a sharp attack and fading tail.
* **One-pole low-pass filter:** `y += (x - y) * a`, which keeps the low rumble and removes hiss (smaller a = darker).
* **Gunshots** (`_layered_shot`) stack layers the way real recordings do:
  * a 3 ms noise *crack*;
  * a *body* of noise through a state-variable band-pass filter (`f = 2·sin(π·fc/rate)`, `low += f·band`, `high = x - low - q·band`, `band += f·high`) whose centre frequency sweeps down (e.g. 2600→700 Hz for the pistol), which gives each gun its pitch;
  * a *sub* thump, a sine sweeping down from 55-130 Hz;
  * a metallic *mechanism* click;
  * soft clipping with `tanh` for punch;
  * three quieter, darker *echo taps* (70, 160 and 290 ms later) that sound like the shot bouncing off the street.

  Each gun is a different set of numbers (shotgun: long, low and heavy; sniper: loud crack with long echoes).
* **Loops** (rain, drone, rotor) are made seamless by crossfading the end into the start. The **helicopter rotor** is noise chopped by `pow(0.5+0.5·sin(2π·6t), 6)`, which makes sharp "whup" pulses 6 times a second, over a low drone. **Thunder** is a crack plus heavily low-passed noise fading over 3.5 s.
* **Creep sounds** (knocks, creaks, a detuned music box, distant screams, a swarm roar, radio static, a dread drone) and the surf loop are built the same way. The static loop fades in as the nearest infected gets within 26 m.
* **Voices:** `play_voice(speaker, text)` plays `assets/voice/<id>.wav`, where id = the first 12 hex digits of `md5("SPEAKER|text")`, so a line finds its recording from its text alone. Narration, radio and logs go through their own buses (the radio bus is band-passed like a handset).
* `play_3d` creates a temporary `AudioStreamPlayer3D` (volume falls off with distance, pitch slightly randomised so repeats don't sound robotic); `play_ui` plays flat.

### data/

**`catalog.gd`** is pure data: every weapon (damage, fire rate, magazine, spread, range, sound, model kind), the shop, enemy types (health, speed, damage, attack range, scale) and money rewards. Rebalancing means editing numbers here.

**`campaign.gd`** is the story: 6 chapters, each a dictionary with its route (`[{len, turn, side, style, sea}]` segments: a segment can override the street style, and `sea` puts the beach and ocean on its left (-1) or right (1)), seed, street style, sky/ambient/moon colours, skyline landmarks (`backdrop`), fog, rain, lightning, which special enemies appear (`specials` weights), the opening `cutscene`, the closing `outro` (dialogue in the shelter: the radio, plus the recovered logs of Dr. Ilse Maren from the Saint Veyra, which reveal what the Bloom is a piece at a time), radio lines, and timed events by distance along the route: `line`, `scare`, `boss`, `holdout`, `swarm`, `finale`. Look keys: `daylight`, `sky` (HDRI file), `sky_energy`, `heat_haze`, `smog`/`smog_color`/`smog_height`, `surf`, `ground`/`ground_tint`. Flags turn on the special set pieces: `truck` (escort), `helicopter` (the gunship rescue run to Mercy General) and `coast` (the ocean along the shore west of the route's end). A finale chapter can give its own `boat_cutscene`.

**`classes.gd`** holds the three class powers (cooldowns, passives). **`armory.gd`** is survivor customisation: armour sets, paints, camos, trims, visors, faces and hair. A loadout is a small dictionary saved in the settings and sent to the host, so everyone sees your armour. **`pvp.gd`** holds the free-for-all arenas, class builds, perks and killstreaks. **`vehicles.gd`** is Rook's garage: each ride's handling (top speed, acceleration, braking, grip, drift) and seats. **`barks.gd`** holds your survivor's voice lines, and **`version.gd`** reads `version.json`.

### scripts/level/

**`level.gd`** runs one chapter. On every machine it builds the map (via `level_builder.gd`), sky, fog, lighting, rain, skyline, HUD and spawners. On the host it also bakes the navigation mesh, spawns players, runs the director, events, bosses, holdout waves, barricades, the truck and helicopter hooks, projectiles and win/lose checks.
* **Progress along the route:** the route is a polyline of street centre points. `progress_of(path, pos)` projects a position onto each segment AB with `t = clamp(((P-A)·(B-A)) / |B-A|², 0, 1)`, takes the closest projected point, and returns the distance travelled along the polyline up to it. Events fire when the furthest player's progress passes their `at`.
* **Spawn points** must be within a distance band of the nearest player and *not visible*: a raycast from each player's eyes to the point; if nothing blocks it within 35 m, the point is rejected so enemies appear around corners. During the helicopter ride everything counts as visible, so that check is skipped and the band is widened.
* **Lighting:** ambient fill (mostly a cool colour, partly the night sky), a moonlight or low-sun `DirectionalLight3D` with soft blended-cascade shadows, ACES tonemapping with exposure × your Brightness setting, volumetric fog that picks up ambient light (`volumetric_fog_ambient_inject`) so it glows faintly instead of swallowing the city, SSAO, SSR, SSIL, aerial perspective in the fog, and a tight glow (threshold 1.0). Storm chapters flash the moon and ambient for two quick pulses (`_tick_lightning`) and play thunder 0.6-2.2 s later, because sound travels slower than light.
* **`_warmup()`** pre-builds every enemy material, one body of each enemy type and one of every combat effect, then fills the husk **body pool**: 16 bodies, topped up by `_tick_body_pool` in quiet frames, and handed to `zombie.gd` by `take_pooled_body`. While the black loading cover is up, `_settle_frames` moves the warm-up set in front of the camera, so everything in it is actually drawn once and its pipelines are built, then frees it. Creating a material generates its noise texture and makes the renderer compile its shader pipeline; doing that at load time instead of mid-horde removes the stutter.
* **Spawn throttle:** `spawn_zombie` reserves the enemy's id and queues the spawn; `_drain_spawn_queue` creates at most 2 per physics frame (`SPAWNS_PER_FRAME`). Bosses pass `"now"` to skip the queue, and the rescue and lurker counts treat queued enemies as alive.
* **The Kestrel airlock** (`_tick_airlock`, `_airlock_cycle`): two identical booths, one in the station corridor and one under the hull hatch. When every living player is inside (stragglers are brought in after 35 s), the door shuts, the booth goes red, mist vents and a panel counts the pressure down. While the doors are shut, everyone is carried to the other booth with `player.carry_between`, keeping their exact position, facing and velocity, so nothing jumps. Then the hatch wheel spins and the lid opens onto space (or the inner door opens back into the station). No cutscene, no camera change, no fade.
* **Holdout** (`_start_holdout`/`_tick_holdout`) is a small state machine: breather (countdown, kits handed out) → wave (`director.start_horde(8 + 4·wave + 3·players)` plus specials from wave 2) → the wave ends when the queue is empty and ≤ 2 enemies remain (or after 90 s) → breather... After the last wave the shutter slides up with a `Tween` and the navigation is rebaked.
* **Barricades:** `request_barricade` (host) raycasts down to find the ground, refuses spots overlapping another barricade or a player, then `_spawn_barricade.rpc` builds it on every machine. Hits and breaks are RPCs too.
* **Wrecks** (The Run): the fixed crash came from reading a wreck that had already exploded; the code now checks `is_instance_valid` before touching it.
* **Safe zones** (`is_safe`, `nearest_target`, `all_players_safe`): axis-aligned boxes over the helipad roofs. Enemies pick targets with `nearest_target`, which skips anyone inside a zone; a target that steps into one stops being valid; idle wanderers turn back at a zone's edge; the director spawns nothing while every survivor is inside one. Mercy General's roof zone is removed when its stairwell door opens.
* **Mercy General's loiterers:** when the helicopter gets within 80 m, `on_heli_near_pad_b` spawns idle infected on the stairwell landings, the lobby and the street. No horde comes on landing. Once the door is open, `_tick_lurkers` wakes the one nearest the door every 5-8 s, so they come up a trickle at a time.
* **`waypoint()`** decides what the on-screen marker points at for the local player (see `waymarker.gd`).
* **Outro** (`_play_outro`): after the beacon is lit, a three-shot camera move through the shelter (beacon → squad → overhead) plays the chapter's `outro` dialogue on every machine; the host ends the chapter when it finishes.
* **Rooftop rescues** (`_tick_rescue`, host): roof n's infected (5 + players, a stalker from roof 2) spawn when the gunship gets within 90 m. Once they're dead and the gunship is grounded within 8 m of the roof's pad, the survivors board (`_rescue_board`): each runs to `heli.door_point()` at 3.8 m/s, then is re-parented to a cabin seat so it flies with the gunship. Mercy General only counts as the destination once every roof is done (`rescues_done`).
* **Swarms** (`_start_swarm`/`_tick_swarm`): a roar from 70 m ahead, a camera shake, then `count` fast runners (+4 per extra player) from spawn points 20-70 m ahead and `drops` more spawned at the roofline just in front of building facades 8-50 m ahead (`info["roof_points"]`), so they fall into the street. One spawns every 0.12 s, capped at 70 alive.
* **Atmosphere:** `_add_motes` hangs a world-space particle box (32 × 12 × 32 m, re-centred on the camera each frame, so you move through it) of ash by night or dust by day; a colour ramp makes about 1 in 8 a glowing teal spore, and they fade out within 2.5 m of the lens. `_tick_glimpse` (night only, every 45-90 s): a dark, slightly-too-tall figure appears 20-35 m ahead at the street's edge, only where it's in view but off-centre (`0.55 < forward·to < 0.95`) and in line of sight, and vanishes when you look straight at it (`forward·to > 0.985`, about 10°) or after 1.5-3 s. Nobody else sees it. `_tick_creep` plays a random creep sound 14-30 m away every 18-40 s.
* **Infrared** (Y, `toggle_thermal`): the post pass maps the picture to a white-hot heat palette, fog and smog thin out, and every enemy and teammate gets the glowing `thermal.gdshader` overlay. No battery: it stays on as long as you like.
* **Navigation bake:** the moving helicopter and Mercy General's stairwell door are left out of the bake (their collision layer is cleared for the moment the geometry is gathered). The navmesh always contains the doorway, and the closed door just blocks bodies, so opening it needs no rebake.

**`level_builder.gd`** builds the map from the chapter data, deterministically from the seed.
* `_layout()` walks the route: each segment gets its own `Node3D` frame where the street runs from z = 0 to z = -len. Between segments the heading turns ±90°: the forward vector is `(-sin(yaw), 0, -cos(yaw))`, an intersection square sits `len + width/2` ahead, and the next segment starts half a width past it.
* Streets get sidewalks, buildings with windows, alleys, cars, barricades, lamps, pickups, spawn points and puddles. Styles change facades and props: residential, downtown, highway, harbor, **industrial** (corrugated iron, shipping containers), **hospital** (white plaster, ambulances with flashing light bars), **beach** (pastel stucco, palms), **glass** (26-62 m curtain-wall towers with lobbies and canopies) and **desert** (low sandstone blocks with parapets, deep-set windows and cloth awnings, sand streets with no kerbs, rocks and wrecks). Every street also gets glowing Bloom growths pushing up through the pavement. Burnt cars are the Blender wreck model.
* **Per-segment styles:** each segment carries its own `style`; an intersection takes the style of the street you're turning into.
* **The beach** (`_beach`): on a segment's `sea` side, instead of buildings: a 5 m plank boardwalk with posts, a rail and palms, then sand all the way to the shoreline with lifeguard towers, umbrellas, dropped towels, a wreck or two and Bloom growths along the tide line (and spawn points, so the infected come up off the sand). The distance to the water is measured from the kerb to `coast_x` along the side's world direction. Junctions get a low sea wall on the sand side (`_sea_wall`).
* **The ocean** (`_ocean`, `ocean.gdshader`): one 900 m plane west of `coast_x` (the x of the route's end, where the pier starts), with the ground clipped at the shoreline and an invisible wall along it with a gap for the pier.
* **Rescue roofs** (`_rescue_roof`): three blocks between the clinic and Mercy General, each with a parapet, a stair hut, a water tank, six orange flares with flickering light, and points for the infected and the survivors. Filler blocks that would overlap them are skipped (`_hits_rescue`).
* Windows, puddles and road dashes are collected as transforms and drawn with one `MultiMeshInstance3D` each: one draw call for thousands of objects.
* **`_stair_tower()`** builds the Calder Street Clinic and Mercy General. Inside is a stairwell with four switchback flights, each rising 3 m over a 5 m run (atan(3/5) ≈ 31°, walkable for players and for the navigation mesh), in two side-by-side lanes joined by landings at each end, up to a 12 m roof with a hole above the last flight, a parapet and a helipad. Each flight is one tilted slab for collision plus 15 visual steps. A guard rail on the lane wall beside the opening stops the navmesh from linking the top of the ramp to a ledge enemies can't climb. Mercy General's version adds a steel door at the foot of the last flight and the loiter points behind it. Each roof is recorded as a safe zone.
* **`_rooftops()`** fills the gap between the two towers with buildings 6-24 m tall, so the pilot has to climb over some. `_hits_district()` converts each block's corners into Mercy General's frame (`_district_xf⁻¹ · p`) and skips any block that would overlap the tower or its street. Before this check, two tall blocks speared straight through the tower. Mercy General is white with a red cross on its pad and lit signs. **`_landing_district()`** builds its walled courtyard street and the shelter. They can only be reached by air. The route polyline is extended through them so progress keeps counting.
* `_shutter()` is Depot 9's gate; `_place_wrecks()` the truck chapter's car piles.
* **The Ascent:** `_icefall` builds the frozen waterfall (translucent blue columns, ripples, icicles, a fixed rope on screws, mist), and `_deep_cave` the passage down to the Listener cavern. The summit cliff meshes that would cross the passage are hollowed out with `Props.carve`, and the doorway gets a hazard frame and a lamp.
* **Kestrel EVA:** `_airlock_booth` builds each airlock booth: walls, a sliding door, the shaft, a ladder, a hinged lid with a hand wheel, light strips, a pressure panel and a mist emitter. The hull deck has a real opening at the hatch with nothing overhead.

**`director.gd`** (host) decides when and where enemies appear, the core of the pacing.
* **Where:** `level.spawn_point_for_director` picks a point min-max metres from the nearest survivor that nobody can see, then `_valid_spawn` snaps it onto the navmesh and rejects it if the snap moved it more than 2 m (inside a wall, over a drop), if it's 3 m off in height (the crevasse floor), more than 9 m above or below the survivor, or if the navmesh path to the survivor is missing or a huge detour (longer than 2.2× the straight line). If no street point fits (the team is up the ice cliff, on an office floor or in a cave), it samples the navmesh in a ring round a survivor instead. So infected always appear where they can actually reach you.
* Wanderers keep a population ahead of the team.
* A horde comes every ~2 minutes (22 + 6 per player, scaled by difficulty). Its members spawn one or two every 0.08 s (one every 0.14 s when frames are already running long), on top of the level's 2-per-frame spawn throttle.
* A special enemy comes every 25-45 s, picked from the chapter's weighted `specials` table: add up the weights, roll a number in that range, and walk the table until the running total passes it.
* An `intensity` value rises when survivors get hurt and decays over time. When it's high, the director sets a relax timer and backs off: a simple tension curve.

**`crowd_lod.gd`** is crowd level-of-detail for big hordes. An enemy further than 32 m from the camera hides its real body (`lod_far`), and this one `MultiMeshInstance3D` draws a simple merged silhouette (torso, head, reaching arms, legs combined into one mesh with `SurfaceTool.append_from`) at each far enemy's position. Each frame it writes up to 96 transforms: rotate to the enemy's heading, lean forward, sway `sin(phase·0.5)·0.08`, bob `|sin(phase)|·0.06` with phase advancing with the enemy's speed. Far enemies become one draw call instead of ~40 animated parts each. The enemy switches back to its full body as you approach (checked every ~0.3 s).

**`perf_governor.gd`** is the auto-performance step-down described in [Performance](#performance). It stays off in headless runs and Movie Maker recordings.

**`pvp_match.gd`** runs a free-for-all: the host is the referee for damage requests, deaths, scores, streaks, the kill feed and respawns. **`ship_builder.gd`** builds Hollow Star and **`arena_builder.gd`** builds Kappa Relay (see [PvP](#pvp-free-for-all)).

**`eruption.gd`** is Red Silence's Olympus Mons eruption: the crane-shot cutscene, lava bombs with red landing rings, and the lava flow that chases you to the mast. **`cracker_ending.gd`** is the two-act ending: the warhead down the dig shaft and the outpost tearing apart, then Mars breaking up, seen from orbit.

**`backdrop.gd`** builds the skyline beyond the map: a ring of 64 dark towers (one MultiMesh) placed at angle `θ = 2π·i/64` and distance `radius + random(10..70)` around the map centre, lit windows facing the city, blinking red beacons, plus the chapter's landmarks: crashed ship, Bloom spire, refinery flares, the hospital, the fleet's lights, and the Blender models: the **Ferris wheel** (out at sea past the pier; the wheel turns 0.05 rad/s about its axle), the **crashed carrier** (on fire) and the **cathedral**. **Smoke columns** are particle plumes that rise at 5-7 m/s, drift with a sideways "wind" gravity and grow from 0.4× to 2.6× over their 14 s life. **Dunes** are 40 flattened spheres in the sand texture and **mesas** 9 tapered cylinders of sandstone, each drawn as one MultiMesh. By day the tower ring uses glass curtain walls and no lit windows. Glow materials pulse with `0.75 + 0.25·sin(1.3t + phase)`.

**`truck.gd`** is Rook's ride in The Run: the armoured carrier or one of the garage cars (`data/vehicles.gd`), driven by you or by Rook, with cockpit, chase and bonnet views. It's an `AnimatableBody3D`: we move it from code and the physics engine carries everyone standing on the bed. Its state is just `dist`, the distance along the route: position = `point_at(path, dist)`, heading = direction to a point 6 m ahead, smoothed with `lerp_angle`. It drives only when at least half the living players are aboard (bed-box test in the truck's local space), stops at wrecks, loses health while enemies claw it and slowly repairs while driving. The host advances `dist`; other machines get it through a synchronizer and compute the same position.

**`heli.gd`** is Vesper's pilotable gunship. It shows `gunship.glb` (its `Hull` material is swapped for a rusty-metal one mapped in object space, so the texture moves with the gunship) and spins the model's rotor nodes; the collision is still simple boxes. The host simulates the flight from the pilot's controls (sent 60×/s with an unreliable RPC):
* desired velocity `v* = R(yaw)·(strafe·6, climb·5, -forward·10)` m/s (17 with boost): deliberately slow so you can look around and line up landings;
* actual velocity eases toward it, `v = lerp(v, v*, 1 - e^(-1.3·dt))`, which gives the floaty helicopter feel;
* the heading eases toward where the pilot looks (`1 - e^(-1.6·dt)` per tick);
* the nose dips with forward speed and banks with sideways speed and turning.

`test_move()` checks each step against the world. On contact the motion *slides* along the surface (`v - (v·n)·n` removes the part pointing into it), and a short downward test detects landing. Invisible waist-high walls in the doors are only active in the air. **Tilt:** the body leans with both its speed and the stick: pitch = `0.022·v_fwd + 0.035·a_fwd` (nose dips hard as you push forward, rears up up to ~24° when you brake or reverse), roll = `-0.05·v_side - 0.05·a_side - 0.3·turn` (banks into strafes and turns, up to ~29°), eased in at `1 - e^(-3.5 dt)`. Other machines smoothly chase the replicated position, heading and tilt. The nose gun is a host raycast along the pilot's crosshair direction; everyone draws the tracers. The cockpit is built for the view out: a raked windscreen, a chin window, thin pillars, a dash kept below knee height. From the pilot's eye (pushed forward, right behind the glass) nothing solid blocks roughly 55° above to 55° below the horizon. `set_cockpit_view()` hides the glass panes while you look from inside, so there's no haze or glare. `est_vel` estimates velocity from frame-to-frame movement on every machine; the helmet display uses it. The chase camera sits behind and above, and is pulled in by a raycast if a building is in the way. **Missiles** (right click, `request_missile`): a 0.55 s cooldown, launched from alternating rails at `aim·60 + gunship velocity` m/s; one of the four visible rail missiles disappears per quarter of the 12 spent. A small autopilot (a proportional-derivative steer toward `level.heli_goal()`: aim for the offset, damped by velocity) drives the automated test. It hovers 22 m off and 12 m above a rescue roof, strafes until it's clear, lands, waits for the boarders, then moves on.

**`barricade.gd`** is the B barricade: a `StaticBody3D` box on the world layer (3.2 × 1.25 m) with planks, posts and a scrap sheet. The navigation mesh is not rebaked when one goes up, so enemies keep pathing straight into it and attack it instead of calmly walking around. Planks fall away as health drops: plank i disappears below `(i+1)/(n+1)` of max health.

**`cutscene.gd`** plays the opening fly-throughs, boss reveals, each shelter's closing dialogue and the ending. It moves the camera between shots: position lerps `from→to` and the look target lerps `look→look_to`, both eased with smoothstep `3t² - 2t³` (starts and ends gently). It draws letterbox bars, subtitles and title cards. Lines are timed to their voice recordings: each line gets its clip length + 0.7 s, and if the voiced total is longer than the camera move, every shot is stretched by the same factor `k = need / total`. `warning_card()` is the boss card: a hard cut to black, the boss name with the last word set huge, a rule, and an orange WARNING band that scrolls along, held 1.7 s and then faded over 0.35 s while the reveal shot starts underneath. `level.cinematic` freezes players and enemies meanwhile.

**`interactable.gd`** is anything you press E on: a `Node3D` marker with an action name, prompt, hold time, radius and a `local_only` flag (handled on your machine, like ammo; otherwise the host decides).

**`props.gd`** holds static builders for cars, lamps, barrels, sandbags, jersey barriers, containers, the boat and pickups, plus the Blender props: `model(parent, file, variant, ...)` loads each glb's meshes once into a cache and places a `MeshInstance3D` with an optional box or cylinder collider (`wreck`, `palm` (trunk only, so you can walk under the fronds), `rock`, `bloom` (with a small teal light) and `lifeguard`). Anything solid gets a `StaticBody3D` on layer 1, which also makes it part of the navigation mesh. `model_mesh` passes every mesh through `Mat.weather_mesh` once (weathered materials, merged palette surface). `add_lods` adds a model's `_LOD1..3` meshes as children drawn by visibility range (`LOD_RANGES` 28/60/110 m with 2 m margins). `carve(mesh, xf, holes)` removes the triangles inside boxes; it hollows the cliffs where a cave runs.

### scripts/actors/

**`player.gd`** is your survivor (a `CharacterBody3D`).
* **Movement:** `velocity.xz = lerp(velocity.xz, wish·target_speed, accel·dt)`, with accel 12 on the ground and 2.5 in the air for air control. Gravity is added each tick and `move_and_slide()` resolves collisions.
* **Stamina** drains while sprinting and jumping, and recharges after a delay.
* **Slides:** start at up to 16 m/s, slow down by 6 m/s² and steer a little (slerp toward your input). A jump during a slide keeps the momentum (slide-cancel, with low acceleration for a moment). Coyote time and an input buffer make it forgiving.
* **Shooting** is a raycast from the camera with random spread rotated around the camera's axes. Hitting an enemy sends `server_hit.rpc_id(1, …)` to the host. Headshots: the hit height above the enemy's feet > `head_height()`. Damage falls off to 40% at max range.
* **Specials:** beams accumulate damage per enemy; the flamethrower sprays short-range cones; the charge laser scales damage with hold time; rockets spawn a throwable.
* **Third person:** the camera is offset behind the head and pulled in by a raycast if a wall is behind you.
* **Piloting:** the mouse turns a "view yaw" kept within 70° of the nose. The camera is placed by `heli.pilot_camera()`. Controls are sent to the host every tick. Height above the ground (a ray straight down) and the gun's aim point are stored for the helmet display. Leaving the seat tries five spots around the helicopter and picks the first with level ground at the helicopter's height (a ray down), so you never step into the stair opening.
* **Cutscenes:** while one plays, your own body is shown (it's in shot) and the first-person gun is hidden.
* **B** asks the host for a barricade 2 m ahead.
* **`carry_between(from_xf, to_xf)`** moves the player by the relative transform between two frames (position, facing and velocity); the airlock uses it.
* **Ice climbing, ladders, driving, piloting and the EVA tether** each take over movement while active (`ice_climbing`, `_ladder_tick`, `driving`, `piloting`, `_eva_tether_limit`).
* **`--demo`** (`_dev_demo`) turns the local player into a hands-off gunner for recordings.

**`zombie.gd`** is every enemy. The host runs a state machine (`IDLE, CHASE, STAGGER, WINDUP, LUNGE, RETREAT, DORMANT, CHARGE, DEAD`).
* **Chasing** uses a `NavigationAgent3D`: ask for the next point on the navmesh path and steer toward it.
* **Attacking** needs the target to be within reach sideways *and* roughly level (height difference < 1.6 m × size), so nothing claws you through a floor or ceiling (for example from the stairwell under a roof).
* **Targets** come from `level.nearest_target()`, which ignores anyone in a safe zone; idle wanderers turn around at a zone's edge.
* **Spitters** keep their distance. Their lobbed projectiles use the ballistic formula: flight time `t = horizontal distance / speed`, horizontal velocity `= flat / t`, and vertical velocity `vy = (Δy + ½·g·t²) / t`, which lands exactly on the target under gravity g.
* **Bosses** have special attacks (Behemoth charge, Matriarch brood, Shrieker scream).
* **Barricade check:** each barricade transforms the enemy's position into its own frame (`affine_inverse()`). If the enemy is within its width, less than ~0.9 m from its face, and its target is on the other side (opposite sign of local z), it stops and attacks the barricade.
* **On every machine:** the procedural body, eyes, blood, glowing Bloom growths (cached shared meshes, hidden past 26 m) and the LOD switch.
* `prewarm_materials()` lists every material combination an enemy can roll so they can be built at load.
* **Pooled bodies:** a husk takes a ready-made body from the level's pool when one is free (`level.take_pooled_body`) instead of building one.
* **Distance tiers:** past `MID_DISTANCE` (16 m) the parts that cast shadows stop casting and the body animates every other frame with the accumulated delta; past 32 m `crowd_lod.gd` draws it instead.

**`humanoid.gd`** is the procedural body used by players and enemies: capsules and spheres on a joint hierarchy, animated in code. Walking is a sine-wave gait: `phase += dt·(1.5 + 1.9·speed)`, hips swing `±sin(phase)·stride`, knees bend on `max(0, cos(phase))`, with arms opposite to legs. Zombies hunch, reach (shoulders raised plus a slow sway), twitch their heads and gnash a hinged jaw: `0.5 + |sin(14t)|·0.35·sin(attack·π)` during attacks. It builds faces, claws and armour, then attaches the Blender part kits (see [Blender assets](#blender-assets)): `_apply_zombie_kit` strips the procedural head, jaw, arm and hand meshes (keeping the glowing pupils) and parents one of three skulls (picked by the enemy's look seed), the jaw, the arms (mirrored with scale.x = -1 for the left side) and claws to those joints, plus a spine ridge and, on half of them, exposed ribs; `_build_armor` uses the armour kit. Whole-body Blender models replace it entirely if present. Tiny parts get a 24 m draw distance and no shadows.

**`ragdoll_flop.gd`** (in `scripts/fx/`) flings a corpse hit hard by melee or an explosion: it tumbles along the blow, bounces off floors and walls and flops flat. Purely visual; every peer runs its own.

**`projectile.gd`** is the enemy projectiles (spore, needle, orb, rock). Every machine simulates its own copy (`velocity.y -= g·dt`, `position += velocity·dt`), so nothing is streamed. Only the host's copy checks hits and tells everyone to remove theirs.

**`throwable.gd`** covers grenades, firebombs, Ripsaw shells and rockets. Same idea: everyone simulates, the host decides where it explodes. Rockets fly straight (no gravity) and explode on contact, near an enemy, or after 4 s. **Gunship missiles** are rockets that ignore the gunship's own collision, leave a smoke trail (left behind to fade when they hit), proximity-fuse within 2× their size of an enemy, and blow a 10 m radius for up to 1200 damage. Damage falls off linearly with distance like grenades.

### scripts/weapons/

**`view_model.gd`** is the gun in your hands, built from boxes and cylinders, with all animation in code:
* **Bob:** `sin` of a walk phase.
* **Sway:** mouse movement fed into a spring that relaxes back.
* **Recoil:** a kick that decays exponentially.
* **ADS:** `_ads` goes 0→1 in 0.18 s and is eased with smoothstep, then blends the gun from the hip pose to the centred sight pose, and narrows the FOV.
* **Reload, switch, sprint and slide tilt.**
* **Knife melee:** the gun dips out of the way along `sin(πt)` while a knife sweeps across the screen on a smoothstep arc.
* **Chainsaw teeth** (chainsword and Ripsaw): the teeth ride a loop around the bar made of two straights and two semicircles. A tooth's distance `s` along the loop (wrapping at the loop's length) maps to a point: on a straight it moves linearly; on a semicircle of radius r its angle is `s/r`, giving `(cos, sin)` around the end. Moving `s` at 1.5 m/s while revving (0.5 otherwise) makes the chain visibly run, with alternating big and small teeth so the motion reads clearly.

### scripts/fx/

**`materials.gd`** is the shared, cached material library.
* **`surface()`** uses photo-scanned PBR textures (colour, normal, roughness) with **world-space triplanar mapping**: the texture is projected from the x, y and z axes by world position and blended by how much the surface faces each axis (sharpness 4). Any box of any size gets correctly sized bricks without UVs.
* **`organic()`** makes skin and cloth from a `NoiseTexture2D` for variation, optional blood stains and a rim light. It's cached by its arguments, which is why enemy colour choices are quantised: fewer unique materials means less memory and no runtime texture generation.
* **`curtain_wall()`** is a generated texture of glass panes (each a slightly different shade, brightening towards the top like a sky reflection) and dark mullions, mapped in world space at one pane per 3.2 × 3.6 m, shiny and partly metallic.
* There are also flat, emissive and glass materials.
* **`weather_mesh(file, mesh)`** prepares the hard-surface models (vehicles, wrecks, station, gunship, outposts, landmarks; `WEAR_BY_FILE` sets how worn each set is). PBR values are separated by material name: paint is a dielectric with a clearcoat, glass a smooth dielectric, bare metal metallic, rubber and char rough. Opaque glass, transparent, emissive and textured surfaces keep their own materials. Surfaces the game swaps by name (`Paint`, `Glass`, `Hull`, `Lens`...) get their own weathered material, and every other slot is merged into one **palette** surface with the colour per vertex and the PBR values in `CUSTOM0`.
* **`assets/shaders/weathered.gdshader`** draws that wear with no UVs: object-space triplanar noise at two scales breaks up roughness, grime climbs from the base, and dust settles on upward faces. Edges are found from screen-space curvature (`fwidth(NORMAL) / fwidth(VERTEX)`) and chip through the paint to bare steel, and stretched noise adds micro-scratches to the highlights.

**`fx.gd`** has static effect builders: blood, sparks, tracers (a stretched glowing box from muzzle to hit that fades), decals, explosions (particles plus a flash light), fire, gas clouds, missile smoke trails (world-space particles that grow and fade) and big blasts. Effects are local to each machine.

**`ice_break.gd`** is the Ascent's ice seal: cracks spread while someone holds E, then it shatters into ~60 bouncing shards and a cold mist.

**`flicker.gd`** makes a light flicker: random dips for a "faulty" bulb, smooth noise for fire.

### scripts/net/

**`net_util.gd`** builds `MultiplayerSynchronizer`s (replicate chosen properties from the authority every N seconds) and `MultiplayerSpawner`s (replicate nodes added under a container using a spawn function, since this project builds nodes from code instead of `.tscn` files).

### scripts/ui/

* **`hud.gd`** draws team health, ammo and weapon, barricade kits, objective, money, prompts, the interaction bar, radio subtitles, centre messages, a countdown timer (holdout breathers), the boss bar, truck armour, the scope overlay and jump-scare flashes.
* **`crosshair.gd`** is a crosshair that spreads with movement, plus hit markers. It is hidden while you fly (the helmet display has its own reticle).
* **`heli_hud.gd`** is the pilot's green helmet display. The pitch ladder rungs are real directions, `flat_forward·cos θ + up·sin θ` for θ = -30°..30°, projected with `Camera3D.unproject_position`; the rung's on-screen direction is taken from projecting a second point 25 m to the side, so the ladder tilts with the bank by itself. Heading = `atan2(f.x, -f.z)` in degrees (north = -Z) on a tape at 5 px per degree, with a diamond at the waypoint's bearing. Speed, altitude and climb rate sit in boxes either side; the flight-path marker is the velocity direction projected 200 m ahead.
* **`waymarker.gd`** draws the objective diamond, label and distance. Off screen (or behind you, where the projection comes out mirrored, so it's flipped) it's pushed from the centre along the direction to the target until it touches the margin box: `k = min(half_w/|dx|, half_h/|dy|)`, edge point = `centre + k·(dx, dy)`, with an arrow pointing on.
* **`menu.gd`** is the main menu: the title screen, the Bloom terminal (Play Solo / Play with Friends / PvP / Loadout / Difficulty / Settings / Controls with key rebinding), the Loadout, Armory and Gunsmith pages, the lobbies and settings. It also handles the command-line shortcuts.
* **`shop.gd`** shows the ending screen after the finale. It was the between-chapter shop; chapters now run back to back.
* **`drive_dash.gd`** is the driver's instruments: speedometer, tachometer with redline, gear, H-pattern shift gate, steering wheel, handbrake lamp, drift meter and route progress.
* **`settings_panel.gd`** builds the sliders and toggles from the settings dictionary.
* **`ui_theme.gd`** is the shared font, panels and buttons.

* **`minimap.gd`** is the round radar in the top-right corner.

### shaders/, tests/ and tools/

**`post_process.gdshader`** runs on a full-screen quad:
* **Grade ("inked rust"):** crushed ink-blue shadows, bone-coloured mids, highlights that bloom toward amber, low saturation except the Bloom's teal. Day chapters can set their own `shadow_tint`/`highlight_tint`.
* **Paint:** a cheap 5-tap "brush" blur mixed back in where the image is flat, so surfaces look painted while edges stay crisp.
* **Lo-fi dither:** each colour channel is quantised to a few levels, with a 4 × 4 Bayer matrix threshold added first, `floor(c·n + bayer(x,y)) / n`, which trades banding for a fine ordered pattern.
* **Radio static** (`interference`, from `_tick_creep`): scanline tears and noise bands that strengthen as the infected close in.
* **Heat haze** (day chapters): the UV is offset by sine waves, strongest in a band around the horizon: `heat · (1 - smoothstep(0, 0.25, |uv.y - 0.46|))`.
* **Infrared:** luminance raised to the 0.8 power picks a colour from a white-hot thermal palette.
* Film grain (hashed noise per pixel and frame), chromatic aberration, vignette (darkens with distance from the screen centre), and red/green screen effects for damage and spore gas.

**`ink_outline.gdshader`** draws the heavy outlines: a full-screen pass that compares each pixel's depth and normal with its neighbours (a Sobel-like edge test) and darkens edges, fading with distance. **`smog.gdshader`** is a low `FogVolume` of drifting noise that hugs the ground (chapter keys `smog`, `smog_height`, `smog_color`). **`thermal.gdshader`** is the infrared overlay (`material_overlay`) worn by enemies and teammates while the sight is on: additive white heat, strongest where the surface faces you (`N·V`), so bodies read as glowing figures through the smog. **`ocean.gdshader`**: two crossing sine swells displace the vertices (`0.22·sin(0.11x + 0.9t) + 0.16·sin(0.07z - 0.05x + 0.6t)`), the normal comes from finite differences of that height, a scrolling noise normal map adds chop, the colour mixes deep → shallow by a fresnel term `(1 - N·V)³`, and white foam rides the crests, strongest within 25 m of the shore.

**`tools/gen_sfx.py`** designs the gunshots, foley, chainsaw and zombie voices offline with numpy/scipy (see the docstring for the layers each sound is built from). **`tools/gen_music.py`** writes the background score: a slow, out-of-tune piano in C minor built on the music box's falling figure, with additive piano strings (three detuned strings per note, stretched partials, felt hammer), a long hall and tape hiss. It loops seamlessly and plays on the menu and, quietly, in every chapter. **`tools/viewmodel_preview.tscn`** renders view-model poses (idle, inspect, reload, melee, chainsword swings, akimbo, ADS) to PNGs for checking animations: `--vm_out=DIR --vm_only=<id|swings|akimbo>`.

**`tools/character_preview.gd`** lines up every character for inspection (`--close --shot` for close-up screenshots). **`tools/gen_voices.py`** collects every spoken line (cutscenes, outros, radio events and boss intros from `data/`, and `show_line`/`_radio` calls with literal text in `scripts/`), maps each speaker to a Windows voice with its own pitch and rate (NARRATOR Richard, COMMAND/RADIO David, MARIGOLD Linda, ROOK Mark, VESPER Zira, MAREN LOG Zira pitched down, SURVIVOR Mark pitched up, bosses Richard deep), and calls **`tools/tts.ps1`**, which renders SSML with the offline Windows speech synthesiser. It only records missing lines and deletes WAVs no line uses any more. Re-run it after editing any dialogue: `python tools/gen_voices.py`.

**`tools/stamp_build.py`** stamps `version.json` (see [Versions and tests](#versions-and-tests)). **`tools/run_tests.sh`** runs the unit tests.

### Recording the GIFs and renders

* **`tools/capture_gifs.py`** records the [Gameplay](#gameplay) GIFs. Each clip is a hands-off run in Godot's Movie Maker mode (`--write-movie`, fixed 30 fps, so the footage is smooth however slowly the PC renders), driven by a test robot (`--demo`, `--autodrive`, `--eva_test`, `--climbtest`...) and always run with `--nosave --nosteam`. Then ffmpeg cuts one segment into a palette-optimised GIF in `docs/media/`. It opens a game window while recording. `pip install imageio-ffmpeg` provides ffmpeg. Options: `--only NAME`, `--convert-only`, and `--sheet` (contact sheets for choosing segments).
* **`tools/blender/render_gallery.py`** renders the [Models](#models) gallery headless: `blender --background --factory-startup --python tools/blender/render_gallery.py`.

## Steam release checklist

GodotSteam is already installed and wired up (see [Playing over Steam](#playing-over-steam)). For a real store release:

1. Pay the Steam Direct fee and create the app in Steamworks.
2. Set `STEAM_APP_ID` in `autoload/platform.gd` to your App ID. Achievements are reported automatically once it isn't 480.
3. Export: **Project > Export > Windows Desktop**. The GodotSteam DLLs (`libgodotsteam…dll`, `steam_api64.dll`) are copied next to the exe automatically. Upload the folder with SteamPipe.

## Credits

Every asset is either generated by this project or free to use under a permissive license:

* Textures (including `sand_01`, `sandstone_brick_wall_01`) and the sky HDRIs (night sky, `desert_sky.hdr` = Goegap, `beach_sky.hdr` = Kloofendal 48d Partly Cloudy): [Poly Haven](https://polyhaven.com/), CC0 (public domain, no attribution required)
* Font: [Oswald](https://github.com/googlefonts/OswaldFont), SIL Open Font License 1.1, free for any use including commercial (`assets/fonts/OFL.txt`)
* 3D models: generated by the scripts in `tools/blender/`
* Voices: generated offline with the speech voices built into Windows by `tools/gen_voices.py`
* Sound effects, music stingers, ambience, the procedural characters and all code: generated in this project
