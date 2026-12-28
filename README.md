# Harrow Bay

A gritty sci-fi co-op shooter made with [Godot 4.8](https://godotengine.org/) and GDScript. Up to four players fight through a quarantined colony city across five story chapters. Between chapters you buy weapons and supplies.

> *Tethys Colony. Nine days ago the research ship Saint Veyra fell out of orbit onto Harrow Bay. Whatever it carried grows in the dark, and it glows. The quarantine fleet fires on the city at dawn. The evac hydrofoil Marigold is waiting at Pier Six.*

The tone mixes an arcade feel (fast movement, slide-cancelling, score popups, kill combos, big special weapons) with creeping horror: lights that die, things at windows, enemies hiding in the dark. The story, characters, names and art are all original.

## Running it

1. Open Godot 4.8. In the Project Manager, click **Import**, pick this folder's `project.godot`, then click **Edit**.
2. Press **F5** to play from the main menu.
3. Press **F6** while `scenes/level.tscn` is open to jump straight into chapter 1 for testing.
4. `tools/character_preview.tscn` (F6) shows the character placeholders, or your own models, side by side.

### Co-op

* **Host Co-op Game** opens a lobby on UDP port 24680. When everyone is in, the host clicks **Start Campaign**.
* **Join Co-op** connects to the host's IP address. `127.0.0.1` means the same PC.
* On a home network, use the host's LAN IP. Over the internet, use Tailscale/ZeroTier or forward port 24680.

To test co-op on one machine, run a second copy from the command line:

```
Godot_v4.8-stable_win64.exe --path . -- --host --autostart=2 --name=Host
Godot_v4.8-stable_win64.exe --path . -- --join=127.0.0.1 --name=Guest
```

Dev flags (after `--`): `--solo`, `--chapter=N` (0-3), `--start_at=M` (start M metres along the route, e.g. right before a boss), `--autodoor`, `--testhorde`, `--skipcutscene`, `--debug` (prints state every 5 s), `--weapon=ID` (start holding a weapon), `--shot=C:/x.png --shot_delay=S --shot_quit` (save a screenshot), `--shot_tp` (third person). Add `--headless` before `--path` to run without a window.

## Controls

| Action | Key |
| --- | --- |
| Move / sprint (uses stamina) / jump | W A S D / Shift / Space |
| Crouch, or **slide** while running | C or Ctrl (pressing it just before landing also works) |
| Slide-cancel (keep your speed) | Jump during a slide (speed boost), or crouch / sprint |
| Shoot / aim down sights | Left click / Right click |
| **Melee** / reload | Tap R / hold R (guns also reload themselves when empty) |
| First / third person | T |
| Flashlight on / off | L |
| Shove | V |
| Use, pick up, revive a teammate (hold) | E |
| Primary / sidearm / special weapon | 1 / 2 / 3 / mouse wheel |
| Trauma kit (hold) / combat stim | H / Q |
| Frag grenade / firebomb | G / F |
| Menu (settings, graphics) / fullscreen | Esc / F11 |

Health slowly regenerates up to 60 when you avoid damage for a few seconds. Trauma kits heal the rest. Stims give +40 health and 6 seconds of unlimited stamina.

## The campaign

Each map is a route of streets joined by intersections where the road turns. The side street you don't take is either walled off or a dead end hiding a special weapon crate or supplies (and usually something waiting).

| # | Chapter | What happens |
| - | --- | --- |
| 1 | Lights Out | Rainy residential streets. Pick a gun from the shelter rack. **The Shrieker** waits halfway: its screams call the horde. |
| 2 | The Nest | Downtown. A wall of Bloom blocks the road: kill **the Matriarch** to dissolve it. She drops the Breaker Blade. |
| 3 | The Overpass | A jammed highway. **The Behemoth** charges in straight lines. Make it hit a wall, then unload. |
| 4 | The Run | Ride in the back of Rook's armoured truck and keep it alive. When wrecks block the road, hop off and plant a breaching charge while the horde swarms. |
| 5 | Pier Six | Restart three pumps on the pier while everything in the city comes for you, then board the Marigold. |

Chapters open with a camera fly-through cutscene (Space skips it in solo), and bosses get an intro shot. To finish a chapter, get everyone into the shelter and **light the beacon** (hold E).

**Enemies (the Bloomed):** Husks (the horde), **Sporers** (lob spore sacs that splash and leave a cloud), **Needlers** (fire volleys of bone needles), **Stalkers** (lunge, hit hard, retreat), **Wisps** (floating, shoot slow orbs), **Screamers** (hide dormant in dark corners, burst out shrieking and call the horde). Bosses: the Shrieker, the Matriarch and the Behemoth.

**Heavy starter weapons** (on the chapter 1 rack, and in the shop): **Revenant Chainsword** (greatsword: click to cleave, hold right click to rev the chain), **Hellfire Projector** (flamethrower, refuel at ammo piles), **Helion Charge Laser** (hold to charge, release a piercing beam), **Grimhammer Rocket Launcher**.

**Weapons:** VK-9 Sidearm, Hammer Magnum, Wasp PDW, Breacher Shotgun, AR-77 Pulse Carbine, Riot Cannon and the Longwatch Rail Rifle (scoped). All guns can aim down sights.
**Special weapons** (found in the world, limited ammo, slot 3): **Lumen Lance** (piercing laser beam), **Ripsaw** (grenade launcher with a chainsaw on right click), **Furnace** (flamethrower that sets enemies alight), **Breaker Blade** (hold to charge, release to launch enemies across the street).

If the whole team goes down, the chapter restarts with the cash and gear you had at its start.

## Settings and graphics

**Esc > Settings & Graphics** (also on the main menu) has: field of view (70-120°, default 95), render scale (FSR upscaling, the biggest speed-up), brightness (the night is meant to be dark; raise it if you can't see), a quality preset, and toggles for shadows, volumetric fog, reflections, ambient occlusion, bloom, film effects (grain/vignette), anti-aliasing and texture filtering. The game has no motion blur. The settings screen shows which graphics card is in use.

**NVIDIA / AMD vs Intel graphics:** Godot already asks Windows for the high-performance GPU on laptops with two GPUs, and its Vulkan renderer prefers dedicated cards. The console prints the chosen card at startup (`[Game] GPU: ...`). If it ever shows Intel, open Windows **Settings > System > Display > Graphics**, add the game's `.exe` (or the Godot editor `.exe`) and set it to **High performance**.

## Adding your own character models (Blender)

Export `.glb` files into `assets/models/` with these names: `survivor.glb`, `husk.glb`, `sporer.glb`, `needler.glb`, `stalker.glb`, `screamer.glb`, `behemoth.glb`, `matriarch.glb`. They replace the placeholder bodies automatically. Animations named `idle`, `walk`, `run`, `attack` and `death` play by themselves. See `assets/models/README.md` for the details (scale, facing direction).

## How the code is organized

```
autoload/            Global singletons, loaded before any scene (Project Settings > Autoload)
  platform.gd        Steam wrapper (name, achievements). Does nothing if Steam is absent.
  net.gd             Host / join / solo, the player list, port and max players
  game.gd            Campaign flow, money, loadout, settings + graphics presets, input map
  sfx.gd             Generates every sound effect in code at startup; play_3d / play_ui helpers
data/
  campaign.gd        Story: chapters, routes, cutscene lines, radio lines, scares, bosses
  catalog.gd         Balance numbers: weapons, specials, shop, enemies, projectiles, rewards
scenes/              menu.tscn, level.tscn, shop.tscn (each is one node plus a script)
scripts/
  level/level.gd     Runs one chapter: world, spawning, events, bosses, scares, finale, network calls
  level/level_builder.gd  Builds the route (streets, intersections, side streets, shelters)
  level/director.gd  AI Director: wanderers, hordes, specials, pacing
  level/cutscene.gd  Camera shots, letterbox, subtitles, title cards
  level/truck.gd     Rook's escort truck (chapter 4): driving, boarding, armour
  level/props.gd     Cars, lamps, barricades, containers, the boat...
  level/interactable.gd   Anything you press E on
  actors/player.gd   Movement (stamina, crouch, slide), guns, ADS, specials, items, revive
  actors/zombie.gd   Enemy AI for every type and both bosses (host) plus visuals (everyone)
  actors/projectile.gd    Enemy spores, needles, orbs and rocks
  actors/humanoid.gd Procedural animated body, armour kit, Bloom details, model drop-in
  actors/throwable.gd Grenades, firebombs and Ripsaw shells
  weapons/view_model.gd  First-person weapons, hands and their animations
  fx/                Materials (PBR textures), particles, blood, fire, light flicker
  net/net_util.gd    Helpers for MultiplayerSpawner / MultiplayerSynchronizer
  ui/                HUD, menu, shop, settings panel, theme, crosshair
shaders/post_process.gdshader   Film grain, color grade, vignette, damage/gas effects
tools/               Dev tools (character preview)
assets/              PBR textures, night sky, font, models/ (your Blender exports)
prototypes/          The earlier 2D top-down and 3D arena versions (not used by the game)
```

**Multiplayer model:** the host is the authority. It runs the enemy AI, the director, events and the win/lose checks. Each player's own machine controls their survivor's movement and aiming. Godot's `MultiplayerSpawner` creates players and enemies on every machine, and `MultiplayerSynchronizer` streams their positions. One-off actions travel as `@rpc` calls, for example "I hit enemy Z12 for 40 damage" or "spawn a spore projectile here". The map itself is never sent over the network: every machine builds the same route from the same random seed.

## Porting to Steam later

1. Install [GodotSteam](https://godotsteam.com/) (GDExtension) and add a `steam_appid.txt` with your App ID.
2. `autoload/platform.gd` already detects Steam. Player names and achievements switch over automatically.
3. In `autoload/net.gd`, replace `ENetMultiplayerPeer` with `SteamMultiplayerPeer` and invite friends through Steam lobbies. The comment there marks the place.
4. Export: **Project > Export > Add > Windows Desktop**, then upload the build with Steamworks SteamPipe.

## Credits

* Textures and night sky HDRI: [Poly Haven](https://polyhaven.com/) (CC0)
* Font: [Oswald](https://github.com/googlefonts/OswaldFont), SIL Open Font License (`assets/fonts/OFL.txt`)
* Everything else (models, sounds, ambience, code) is procedurally generated in this project.
