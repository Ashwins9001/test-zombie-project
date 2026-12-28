# Harrow Bay

A gritty sci-fi co-op shooter made with [Godot 4.8](https://godotengine.org/) and GDScript. Up to four players fight through a quarantined colony city across seven story chapters. Between chapters you buy weapons and supplies.

> *Tethys Colony. Nine days ago the research ship Saint Veyra fell out of orbit onto Harrow Bay. Whatever it carried grows in the dark, and it glows. The quarantine fleet fires on the city at dawn. The evac hydrofoil Marigold is waiting at Pier Six.*

The tone mixes an arcade feel (fast movement, slide-cancelling, score popups, kill combos, big special weapons) with creeping horror: lights that die, things at windows, enemies hiding in the dark. The story, characters, names and art are all original.

## Running it

1. Open Godot 4.8. In the Project Manager, click **Import**, pick this folder's `project.godot`, then click **Edit**.
2. Press **F5** to play from the main menu.
3. **Playtest: Helicopter** on the main menu drops you straight into the pilot seat on the Mercy General roof.
4. Press **F6** while `scenes/level.tscn` is open to jump straight into chapter 1.
5. `tools/character_preview.tscn` (F6) shows the character placeholders, or your own models, side by side.

### Co-op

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
| `--solo`, `--chapter=N` (0-6) | Start the campaign at chapter N |
| `--start_at=M` | Start M metres along the route (on the truck bed in The Run) |
| `--heliplay` | Start Mercy General in the helicopter pilot seat |
| `--autodoor`, `--testhorde`, `--skipcutscene` | Open the shelter door / send a horde / skip cutscenes |
| `--debug` | Print enemies, players, truck, helicopter and holdout state every 5 s; check stairwell navigation |
| `--god` | You take no damage (for automated tests) |
| `--weapon=ID` | Start holding a weapon |
| `--autoheli`, `--autowreck`, `--autoclear`, `--autobarricade` | Test robots: autopilot to Kestrel Tower / plant wreck charges / kill each holdout wave / build a barricade on spawn |
| `--autostairdoor` | After the autopilot lands: open Kestrel Tower's stairwell door and step out onto the roof |
| `--autoshelter`, `--forcecutscene` | Jump everyone into the shelter and light the beacon / play cutscenes even in a headless test run |
| `--shot=C:/x.png --shot_delay=S --shot_quit`, `--shot_tp` | Save a screenshot after S seconds (optionally third person) |

## Controls

| Action | Key |
| --- | --- |
| Move / sprint (uses stamina) / jump | W A S D / Shift / Space |
| Crouch, or **slide** while running | C or Ctrl (pressing it just before landing also works) |
| Slide-cancel (keep your speed) | Jump during a slide (speed boost), or crouch / sprint |
| Shoot / aim down sights | Left click / Right click |
| **Melee** (knife slash) / reload | Tap R / hold R (guns also reload themselves when empty) |
| **Build a barricade** | B (uses a barricade kit) |
| First / third person | T |
| Flashlight on / off | L |
| Shove | V |
| Use, pick up, revive a teammate (hold) | E |
| Primary / sidearm / special weapon | 1 / 2 / 3 / mouse wheel |
| Trauma kit (hold) / combat stim | H / Q |
| Frag grenade / firebomb | G / F |
| Menu (settings, graphics) / fullscreen | Esc / F11 |

**Flying the helicopter** (press E at the cockpit door): the mouse steers (the helicopter turns to follow your view), W/S forward/back, A/D strafe, Space climb, C/Ctrl descend, Shift boost, left click fires the nose chaingun, T switches between the cockpit and a chase camera, E leaves the seat once you've landed. Everyone else presses E at the cabin to ride as a door gunner. It flies at a steady 36 km/h (61 with boost). The pilot gets a green helmet display: gun reticle, horizon and pitch ladder, a heading tape, speed, altitude and climb rate, a flight-path marker, and landing cues. In the cockpit view the canopy glass is hidden from the inside so nothing hazes the view.

**Waymarker:** a pulsing diamond with a label and distance shows where to go (stairwell → helicopter → Kestrel pad → stairwell door → shelter, and in every chapter the shelter once you're close). Off screen, it sticks to the edge with an arrow.

Health slowly regenerates up to 60 when you avoid damage for a few seconds. Trauma kits heal the rest. Stims give +40 health and 6 seconds of unlimited stamina.

## The campaign

Each map is a route of streets joined by intersections where the road turns. The side street you don't take is either walled off or a dead end hiding a special weapon crate or supplies (and usually something waiting). Every chapter has its own street style, sky, fog and skyline landmark.

| # | Chapter | Look | What happens |
| - | --- | --- | --- |
| 1 | Lights Out | Rainy suburbs, the crashed Saint Veyra on the skyline | Pick a gun from the shelter rack. **The Shrieker** waits halfway: its screams call the horde. |
| 2 | The Nest | Downtown, a glowing Bloom spire | A wall of Bloom blocks the road: kill **the Matriarch** to dissolve it. |
| 3 | Depot 9 | Industrial yards, refinery fires | **Holdout:** survive 4 waves at a steel shutter (the Shrieker joins the last one). Build barricades with **B** between waves. |
| 4 | The Overpass | A jammed highway in a lightning storm | **The Behemoth** charges in straight lines. Make it hit a wall, then unload. |
| 5 | The Run | Downtown at night | Ride in the back of Rook's armoured truck and keep it alive. Blow up the wrecks blocking the road. |
| 6 | Mercy General | Hospital district, storm | Climb the hospital stairwell to the roof. Both rooftop helipads are safe: enemies ignore anyone on them. One player **flies the helicopter** over the city to Kestrel Tower while the others shoot from the doors. Land, open the stairwell door, and work down past the infected loitering in the stairwell (they notice you one at a time) to the shelter. |
| 7 | Pier Six | The harbour, the quarantine fleet overhead | Restart three pumps while everything in the city comes for you, then board the Marigold. |

Chapters open with a camera fly-through cutscene (Space skips it in solo), and bosses get an intro shot. To finish a chapter, get everyone into the shelter and **light the beacon** (hold E). If the whole team goes down, the chapter restarts with the cash and gear you had at its start.

**Barricades:** you carry 2 kits (3 in Depot 9; the holdout hands out more between waves). B puts one 2 m in front of you: chest high, so you can shoot over it. Enemies that walk into it stop and smash it (bosses smash much harder); planks fall off as it weakens.

**Enemies (the Bloomed):** Husks (the horde), **Sporers** (lob spore sacs), **Needlers** (bone-needle volleys), **Stalkers** (lunge and retreat), **Wisps** (floating orb-shooters), **Screamers** (hide dormant, then shriek for the horde). Bosses: the Shrieker, the Matriarch and the Behemoth.

**Heavy starter weapons:** **Revenant Chainsword** (click to cleave, hold right click to rev; the chain teeth visibly run around the blade), **Hellfire Projector** (flamethrower), **Helion Charge Laser** (hold to charge), **Grimhammer Rocket Launcher**.
**Weapons:** VK-9 Sidearm, Hammer Magnum, Wasp PDW, Breacher Shotgun, AR-77 Pulse Carbine, Riot Cannon and the Longwatch Rail Rifle (scoped). All guns can aim down sights.
**Special weapons** (found in the world, slot 3): **Lumen Lance** (piercing beam), **Ripsaw** (grenade launcher with a chainsaw), **Furnace** (flamethrower), **Breaker Blade** (charge, then launch enemies).

## Settings and graphics

**Esc > Settings & Graphics** (also on the main menu) has: field of view (70-120°, default 95), render scale (FSR upscaling, the biggest speed-up), brightness, a quality preset, and toggles for shadows, volumetric fog, reflections, ambient occlusion, bounce lighting (SSIL), bloom, film effects, anti-aliasing and texture filtering. There's no motion blur. The settings screen shows which graphics card is in use.

**NVIDIA / AMD vs Intel graphics:** Godot already asks Windows for the high-performance GPU on laptops with two GPUs, and its Vulkan renderer prefers dedicated cards. The console prints the chosen card at startup (`[Game] GPU: ...`). If it ever shows Intel, open Windows **Settings > System > Display > Graphics**, add the game's `.exe` (or the Godot editor `.exe`) and set it to **High performance**.

**Big hordes:** enemy materials, one body of every enemy type and the common effects are built while the level loads (`level.gd: _warmup`), so the first horde doesn't stutter while textures and shaders are created. Enemies further than 32 m are drawn as one `MultiMeshInstance3D` (`crowd_lod.gd`) instead of individually animated bodies, horde members arrive one every 0.18 s instead of all at once, and tiny details (teeth, claws, veins) stop drawing past 24 m.

## Adding your own character models (Blender)

Export `.glb` files into `assets/models/` with these names: `survivor.glb`, `husk.glb`, `sporer.glb`, `needler.glb`, `stalker.glb`, `screamer.glb`, `behemoth.glb`, `matriarch.glb`. They replace the placeholder bodies automatically. Animations named `idle`, `walk`, `run`, `attack` and `death` play by themselves. See `assets/models/README.md` for the details (scale, facing direction).

## How the code is organized

```
autoload/            Global singletons, loaded before any scene (Project Settings > Autoload)
data/                The game's numbers and story (no logic)
scenes/              menu.tscn, level.tscn, shop.tscn (each is one node plus a script)
scripts/level/       Building and running a chapter
scripts/actors/      Players, enemies, projectiles, the procedural bodies
scripts/weapons/     The first-person weapon models and their animation
scripts/fx/          Materials, particles, light flicker
scripts/net/         Multiplayer helpers
scripts/ui/          HUD, menu, shop, settings
shaders/             Post-processing (film grain, colour grade, damage effects)
tools/               Dev tools (character preview)
assets/              PBR textures, night sky, font, models/ (your Blender exports)
prototypes/          The earlier 2D top-down and 3D arena versions (not used by the game)
```

**Multiplayer model:** the host is the authority. It runs the enemy AI, the director, events, the truck, the helicopter flight and the win/lose checks. Each player's own machine controls their survivor's movement and aiming. Godot's `MultiplayerSpawner` creates players and enemies on every machine, and `MultiplayerSynchronizer` streams their positions. One-off actions travel as `@rpc` calls ("I hit enemy Z12 for 40 damage", "build a barricade here"). The map itself is never sent over the network: every machine builds the same route from the same random seed.

**Godot basics used everywhere:** a game is a tree of *nodes*. A script `extends` a node type and Godot calls its `_ready()` once when it enters the tree, `_process(delta)` every rendered frame and `_physics_process(delta)` every physics tick (60 per second). `delta` is the seconds since the last call, so `position += velocity * delta` moves at the same speed on any frame rate. A recurring trick: `x = lerp(x, target, 1 - exp(-k * delta))` eases x toward a target at the same rate whatever the frame rate (exponential smoothing; bigger k = snappier).

## Every script, explained

### autoload/

**`game.gd` (Game)** holds everything that must survive a scene change: which chapter you're on, money, loadout, settings and the input map (it creates the key bindings in code with `_keys()`). It also moves the game along: menu → chapter → shop → next chapter → ending. The host triggers scene changes with RPCs so all peers switch together. Graphics presets are rows of booleans (shadows, fog, reflections, SSAO, bloom, film, MSAA, aniso, render scale, SSIL) copied into the settings, saved to `user://settings.cfg` with `ConfigFile`. It also parses the dev flags into `Game.cmd`.

**`net.gd` (Net)** handles hosting, joining and the player list. Hosting makes an `ENetMultiplayerPeer` server on port 24680; joining makes a client. Solo play uses `OfflineMultiplayerPeer`, which makes this instance a one-player server, so solo and co-op run exactly the same code. `players` maps peer id → name and colour index. `sender_id()` wraps `multiplayer.get_remote_sender_id()` (it returns 1 for calls you make to yourself) so RPC handlers can check who's asking.

**`platform.gd` (Platform)** is the seam for Steam. The rest of the game asks it for the player name and to unlock achievements. Without the GodotSteam plugin it returns your settings name and does nothing, so adding Steam later only touches this file and `net.gd`.

**`sfx.gd` (Sfx)** makes every sound from maths at startup; there are no audio files. A sound is an array of samples at 22,050 per second, turned into an `AudioStreamWAV`. The building blocks:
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
* `play_3d` creates a temporary `AudioStreamPlayer3D` (volume falls off with distance, pitch slightly randomised so repeats don't sound robotic); `play_ui` plays flat.

### data/

**`catalog.gd`** is pure data: every weapon (damage, fire rate, magazine, spread, range, sound, model kind), the shop, enemy types (health, speed, damage, attack range, scale) and money rewards. Rebalancing means editing numbers here.

**`campaign.gd`** is the story: 7 chapters, each a dictionary with its route (`[{len, turn, side}]` segments), seed, street style, sky/ambient/moon colours, skyline landmarks (`backdrop`), fog, rain, lightning, which special enemies appear (`specials` weights), the opening `cutscene`, the closing `outro` (dialogue in the shelter: the radio, plus the recovered logs of Dr. Ilse Maren from the Saint Veyra, which reveal what the Bloom is a piece at a time), radio lines, and timed events by distance along the route: `line`, `scare`, `boss`, `holdout`, `finale`. Flags turn on the special set pieces: `truck` (escort) and `helicopter` (hospital roof + Kestrel Tower).

### scripts/level/

**`level.gd`** runs one chapter. On every machine it builds the map (via `level_builder.gd`), sky, fog, lighting, rain, skyline, HUD and spawners. On the host it also bakes the navigation mesh, spawns players, runs the director, events, bosses, holdout waves, barricades, the truck and helicopter hooks, projectiles and win/lose checks.
* **Progress along the route:** the route is a polyline of street centre points. `progress_of(path, pos)` projects a position onto each segment AB with `t = clamp(((P-A)·(B-A)) / |B-A|², 0, 1)`, takes the closest projected point, and returns the distance travelled along the polyline up to it. Events fire when the furthest player's progress passes their `at`.
* **Spawn points** must be within a distance band of the nearest player and *not visible*: a raycast from each player's eyes to the point; if nothing blocks it within 35 m, the point is rejected so enemies appear around corners. During the helicopter ride everything counts as visible, so that check is skipped and the band is widened.
* **Lighting:** ambient fill (mostly a cool colour, partly the night sky), a moonlight `DirectionalLight3D` with shadows, ACES tonemapping with exposure × your Brightness setting, volumetric fog that picks up ambient light (`volumetric_fog_ambient_inject`) so it glows faintly instead of swallowing the city, SSAO, SSR, SSIL and glow. Storm chapters flash the moon and ambient for two quick pulses (`_tick_lightning`) and play thunder 0.6-2.2 s later, because sound travels slower than light.
* **`_warmup()`** pre-builds every enemy material and one body of each enemy type 200 m underground, plus an explosion/blood/fire, then deletes them 2 s later. Creating a material generates its noise texture and makes the renderer compile its shader pipeline; doing that at load time instead of mid-horde removes the stutter.
* **Holdout** (`_start_holdout`/`_tick_holdout`) is a small state machine: breather (countdown, kits handed out) → wave (`director.start_horde(8 + 4·wave + 3·players)` plus specials from wave 2) → the wave ends when the queue is empty and ≤ 2 enemies remain (or after 90 s) → breather... After the last wave the shutter slides up with a `Tween` and the navigation is rebaked.
* **Barricades:** `request_barricade` (host) raycasts down to find the ground, refuses spots overlapping another barricade or a player, then `_spawn_barricade.rpc` builds it on every machine. Hits and breaks are RPCs too.
* **Wrecks** (The Run): the fixed crash came from reading a wreck that had already exploded; the code now checks `is_instance_valid` before touching it.
* **Safe zones** (`is_safe`, `nearest_target`, `all_players_safe`): axis-aligned boxes over the helipad roofs. Enemies pick targets with `nearest_target`, which skips anyone inside a zone; a target that steps into one stops being valid; idle wanderers turn back at a zone's edge; the director spawns nothing while every survivor is inside one. Kestrel's zone is removed when its stairwell door opens.
* **Kestrel Tower's loiterers:** when the helicopter gets within 80 m, `on_heli_near_pad_b` spawns idle infected on the stairwell landings, the lobby and the street. No horde comes on landing. Once the door is open, `_tick_lurkers` wakes the one nearest the door every 5-8 s, so they come up a trickle at a time.
* **`waypoint()`** decides what the on-screen marker points at for the local player (see `waymarker.gd`).
* **Outro** (`_play_outro`): after the beacon is lit, a three-shot camera move through the shelter (beacon → squad → overhead) plays the chapter's `outro` dialogue on every machine; the host ends the chapter when it finishes.
* **Navigation bake:** the moving helicopter and Kestrel's stairwell door are left out of the bake (their collision layer is cleared for the moment the geometry is gathered). The navmesh always contains the doorway, and the closed door just blocks bodies, so opening it needs no rebake.

**`level_builder.gd`** builds the map from the chapter data, deterministically from the seed.
* `_layout()` walks the route: each segment gets its own `Node3D` frame where the street runs from z = 0 to z = -len. Between segments the heading turns ±90°: the forward vector is `(-sin(yaw), 0, -cos(yaw))`, an intersection square sits `len + width/2` ahead, and the next segment starts half a width past it.
* Streets get sidewalks, buildings with windows, alleys, cars, barricades, lamps, pickups, spawn points and puddles. Styles change facades and props: residential, downtown, highway, harbor, **industrial** (corrugated iron, shipping containers) and **hospital** (white plaster, ambulances with flashing light bars).
* Windows, puddles and road dashes are collected as transforms and drawn with one `MultiMeshInstance3D` each: one draw call for thousands of objects.
* **`_stair_tower()`** builds Mercy General and Kestrel Tower. Inside is a stairwell with four switchback flights, each rising 3 m over a 5 m run (atan(3/5) ≈ 31°, walkable for players and for the navigation mesh), in two side-by-side lanes joined by landings at each end, up to a 12 m roof with a hole above the last flight, a parapet and a helipad. Each flight is one tilted slab for collision plus 15 visual steps. A guard rail on the lane wall beside the opening stops the navmesh from linking the top of the ramp to a ledge enemies can't climb. Kestrel's version adds a steel door at the foot of the last flight and the loiter points behind it. Each roof is recorded as a safe zone.
* **`_rooftops()`** fills the gap between the two towers with buildings 6-24 m tall, so the pilot has to climb over some. `_hits_district()` converts each block's corners into Kestrel's frame (`_district_xf⁻¹ · p`) and skips any block that would overlap the tower or its street. Before this check, two tall blocks speared straight through Kestrel Tower. **`_landing_district()`** builds Kestrel Tower's walled courtyard street and the shelter. They can only be reached by air. The route polyline is extended through them so progress keeps counting.
* `_shutter()` is Depot 9's gate; `_place_wrecks()` the truck chapter's car piles.

**`director.gd`** (host) decides when and where enemies appear, the core of the pacing.
* Wanderers keep a population ahead of the team.
* A horde comes every ~2 minutes. Its members spawn one every 0.18 s, which spreads the cost over many frames.
* A special enemy comes every 25-45 s, picked from the chapter's weighted `specials` table: add up the weights, roll a number in that range, and walk the table until the running total passes it.
* An `intensity` value rises when survivors get hurt and decays over time. When it's high, the director sets a relax timer and backs off: a simple tension curve.

**`crowd_lod.gd`** is crowd level-of-detail for big hordes. An enemy further than 32 m from the camera hides its real body (`lod_far`), and this one `MultiMeshInstance3D` draws a simple merged silhouette (torso, head, reaching arms, legs combined into one mesh with `SurfaceTool.append_from`) at each far enemy's position. Each frame it writes up to 96 transforms: rotate to the enemy's heading, lean forward, sway `sin(phase·0.5)·0.08`, bob `|sin(phase)|·0.06` with phase advancing with the enemy's speed. Far enemies become one draw call instead of ~40 animated parts each. The enemy switches back to its full body as you approach (checked every ~0.3 s).

**`backdrop.gd`** builds the skyline beyond the map: a ring of 64 dark towers (one MultiMesh) placed at angle `θ = 2π·i/64` and distance `radius + random(10..70)` around the map centre, lit windows facing the city, blinking red beacons, plus the chapter's landmark (crashed ship, Bloom spire, refinery flares, the hospital, the fleet's lights). Glow materials pulse with `0.75 + 0.25·sin(1.3t + phase)`.

**`truck.gd`** is Rook's escort truck in The Run. It's an `AnimatableBody3D`: we move it from code and the physics engine carries everyone standing on the bed. Its state is just `dist`, the distance along the route: position = `point_at(path, dist)`, heading = direction to a point 6 m ahead, smoothed with `lerp_angle`. It drives only when at least half the living players are aboard (bed-box test in the truck's local space), stops at wrecks, loses health while enemies claw it and slowly repairs while driving. The host advances `dist`; other machines get it through a synchronizer and compute the same position.

**`heli.gd`** is the pilotable helicopter. The host simulates the flight from the pilot's controls (sent 60×/s with an unreliable RPC):
* desired velocity `v* = R(yaw)·(strafe·6, climb·5, -forward·10)` m/s (17 with boost): deliberately slow so you can look around and line up landings;
* actual velocity eases toward it, `v = lerp(v, v*, 1 - e^(-1.3·dt))`, which gives the floaty helicopter feel;
* the heading eases toward where the pilot looks (`1 - e^(-1.6·dt)` per tick);
* the nose dips with forward speed and banks with sideways speed and turning.

`test_move()` checks each step against the world. On contact the motion *slides* along the surface (`v - (v·n)·n` removes the part pointing into it), and a short downward test detects landing. Invisible waist-high walls in the doors are only active in the air. Other machines smoothly chase the replicated position, heading and tilt. The nose gun is a host raycast along the pilot's crosshair direction; everyone draws the tracers. The cockpit is built for the view out: a raked windscreen, a chin window, thin pillars, a dash kept below knee height. From the pilot's eye (pushed forward, right behind the glass) nothing solid blocks roughly 55° above to 55° below the horizon. `set_cockpit_view()` hides the glass panes while you look from inside, so there's no haze or glare. `est_vel` estimates velocity from frame-to-frame movement on every machine; the helmet display uses it. The chase camera sits behind and above, and is pulled in by a raycast if a building is in the way. A small autopilot (a proportional-derivative steer toward pad B: aim for the offset, damped by velocity) drives the automated test.

**`barricade.gd`** is the B barricade: a `StaticBody3D` box on the world layer (3.2 × 1.25 m) with planks, posts and a scrap sheet. The navigation mesh is not rebaked when one goes up, so enemies keep pathing straight into it and attack it instead of calmly walking around. Planks fall away as health drops: plank i disappears below `(i+1)/(n+1)` of max health.

**`cutscene.gd`** plays the opening fly-throughs, boss reveals, each shelter's closing dialogue and the ending. It moves the camera between shots: position lerps `from→to` and the look target lerps `look→look_to`, both eased with smoothstep `3t² - 2t³` (starts and ends gently). It draws letterbox bars, subtitles and title cards. `level.cinematic` freezes players and enemies meanwhile.

**`interactable.gd`** is anything you press E on: a `Node3D` marker with an action name, prompt, hold time, radius and a `local_only` flag (handled on your machine, like ammo; otherwise the host decides).

**`props.gd`** holds static builders for cars, lamps, barrels, sandbags, jersey barriers, containers, the boat and pickups. Anything solid gets a `StaticBody3D` on layer 1, which also makes it part of the navigation mesh.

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

**`zombie.gd`** is every enemy. The host runs a state machine (`IDLE, CHASE, STAGGER, WINDUP, LUNGE, RETREAT, DORMANT, CHARGE, DEAD`).
* **Chasing** uses a `NavigationAgent3D`: ask for the next point on the navmesh path and steer toward it.
* **Attacking** needs the target to be within reach sideways *and* roughly level (height difference < 1.6 m × size), so nothing claws you through a floor or ceiling (for example from the stairwell under a roof).
* **Targets** come from `level.nearest_target()`, which ignores anyone in a safe zone; idle wanderers turn around at a zone's edge.
* **Spitters** keep their distance. Their lobbed projectiles use the ballistic formula: flight time `t = horizontal distance / speed`, horizontal velocity `= flat / t`, and vertical velocity `vy = (Δy + ½·g·t²) / t`, which lands exactly on the target under gravity g.
* **Bosses** have special attacks (Behemoth charge, Matriarch brood, Shrieker scream).
* **Barricade check:** each barricade transforms the enemy's position into its own frame (`affine_inverse()`). If the enemy is within its width, less than ~0.9 m from its face, and its target is on the other side (opposite sign of local z), it stops and attacks the barricade.
* **On every machine:** the procedural body, eyes, blood, glowing Bloom growths (cached shared meshes, hidden past 26 m) and the LOD switch.
* `prewarm_materials()` lists every material combination an enemy can roll so they can be built at load.

**`humanoid.gd`** is the procedural body used by players and enemies: capsules and spheres on a joint hierarchy, animated in code. Walking is a sine-wave gait: `phase += dt·(1.5 + 1.9·speed)`, hips swing `±sin(phase)·stride`, knees bend on `max(0, cos(phase))`, with arms opposite to legs. Zombies hunch, reach (shoulders raised plus a slow sway), twitch their heads and gnash a hinged jaw: `0.5 + |sin(14t)|·0.35·sin(attack·π)` during attacks. It builds faces, claws, armour, and drops in Blender models if present. Tiny parts get a 24 m draw distance and no shadows.

**`projectile.gd`** is the enemy projectiles (spore, needle, orb, rock). Every machine simulates its own copy (`velocity.y -= g·dt`, `position += velocity·dt`), so nothing is streamed. Only the host's copy checks hits and tells everyone to remove theirs.

**`throwable.gd`** covers grenades, firebombs, Ripsaw shells and rockets. Same idea: everyone simulates, the host decides where it explodes. Rockets fly straight (no gravity) and explode on contact, near an enemy, or after 4 s.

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
* There are also flat, emissive and glass materials.

**`fx.gd`** has static effect builders: blood, sparks, tracers (a stretched glowing box from muzzle to hit that fades), decals, explosions (particles plus a flash light), fire and gas clouds. Effects are local to each machine.

**`flicker.gd`** makes a light flicker: random dips for a "faulty" bulb, smooth noise for fire.

### scripts/net/

**`net_util.gd`** builds `MultiplayerSynchronizer`s (replicate chosen properties from the authority every N seconds) and `MultiplayerSpawner`s (replicate nodes added under a container using a spawn function, since this project builds nodes from code instead of `.tscn` files).

### scripts/ui/

* **`hud.gd`** draws team health, ammo and weapon, barricade kits, objective, money, prompts, the interaction bar, radio subtitles, centre messages, a countdown timer (holdout breathers), the boss bar, truck armour, the scope overlay and jump-scare flashes.
* **`crosshair.gd`** is a crosshair that spreads with movement, plus hit markers. It is hidden while you fly (the helmet display has its own reticle).
* **`heli_hud.gd`** is the pilot's green helmet display. The pitch ladder rungs are real directions, `flat_forward·cos θ + up·sin θ` for θ = -30°..30°, projected with `Camera3D.unproject_position`; the rung's on-screen direction is taken from projecting a second point 25 m to the side, so the ladder tilts with the bank by itself. Heading = `atan2(f.x, -f.z)` in degrees (north = -Z) on a tape at 5 px per degree, with a diamond at the waypoint's bearing. Speed, altitude and climb rate sit in boxes either side; the flight-path marker is the velocity direction projected 200 m ahead.
* **`waymarker.gd`** draws the objective diamond, label and distance. Off screen (or behind you, where the projection comes out mirrored, so it's flipped) it's pushed from the centre along the direction to the target until it touches the margin box: `k = min(half_w/|dx|, half_h/|dy|)`, edge point = `centre + k·(dx, dy)`, with an arrow pointing on.
* **`menu.gd`** is the main menu: a camera drifting down a rainy street, Solo / Playtest: Helicopter / Host / Join, the lobby and settings. It also handles the command-line shortcuts.
* **`shop.gd`** is the between-chapter shop, with a Ready check for every player.
* **`settings_panel.gd`** builds the sliders and toggles from the settings dictionary.
* **`ui_theme.gd`** is the shared font, panels and buttons.

### shaders/ and tools/

**`post_process.gdshader`** runs on a full-screen quad: film grain (hashed noise per pixel and frame), colour grade, vignette (darkens with distance from the screen centre), and red/green screen effects for damage and spore gas. **`tools/character_preview.gd`** lines up every character placeholder or Blender model for inspection (`--close --shot` for close-up screenshots).

## Porting to Steam later

1. Install [GodotSteam](https://godotsteam.com/) (GDExtension) and add a `steam_appid.txt` with your App ID.
2. `autoload/platform.gd` already detects Steam. Player names and achievements switch over automatically.
3. In `autoload/net.gd`, replace `ENetMultiplayerPeer` with `SteamMultiplayerPeer` and invite friends through Steam lobbies. The comment there marks the place.
4. Export: **Project > Export > Add > Windows Desktop**, then upload the build with Steamworks SteamPipe.

## Credits

* Textures and night sky HDRI: [Poly Haven](https://polyhaven.com/) (CC0)
* Font: [Oswald](https://github.com/googlefonts/OswaldFont), SIL Open Font License (`assets/fonts/OFL.txt`)
* Everything else (models, sounds, ambience, code) is procedurally generated in this project.
