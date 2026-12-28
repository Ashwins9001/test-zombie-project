# Harrow Bay

A co-op, first-person zombie survival campaign made with [Godot 4.8](https://godotengine.org/) and GDScript.
Up to four survivors fight their way through a city across four story chapters. Between chapters you buy weapons and supplies.

> *Day nine. The power died three nights ago. A boat leaves Harrow Bay harbor at dawn. Anyone who reaches the docks gets a seat.*

The gameplay follows classic co-op horde-shooter ideas: safe rooms, an AI director, special infected, reviving downed teammates, shoving, crescendo events and a finale. The story, characters, names and art are all original.

## Running it

1. Open Godot 4.8. In the Project Manager, click **Import**, pick this folder's `project.godot`, then click **Edit**.
2. Press **F5** to play from the main menu.
3. Press **F6** while `scenes/level.tscn` is open to jump straight into chapter 1 for testing.

### Co-op

* **Host Co-op Game** opens a lobby on UDP port 24680. When everyone is in, the host clicks **Start Campaign**.
* **Join Co-op** connects to the host's IP address. `127.0.0.1` means the same PC.
* On a home network, use the host's LAN IP. Over the internet the host currently needs to forward port 24680; Steam networking will remove that step (see below).

To test co-op on one machine, run a second copy from the command line:

```
Godot_v4.8-stable_win64.exe --path . -- --host --autostart=2 --name=Host
Godot_v4.8-stable_win64.exe --path . -- --join=127.0.0.1 --name=Guest
```

Other dev flags (after `--`): `--solo`, `--chapter=N` (0-3), `--autodoor` (opens the first door), `--testhorde` (sends a horde at once), `--debug` (prints state every 5 s). Add `--headless` before `--path` to run without a window.

## Controls

| Action | Key |
| --- | --- |
| Move / sprint / jump | W A S D / Shift / Space |
| Shoot / reload | Left click / R |
| Shove (knock zombies back, break a pin) | Right click or V |
| Use, pick up, revive a teammate (hold) | E |
| Primary / sidearm | 1 / 2 / mouse wheel |
| First aid kit (hold) / painkillers | H / Q |
| Frag grenade / Molotov | G / F |
| Menu / fullscreen | Esc / F11 |

## The campaign

| # | Chapter | What happens |
| - | --- | --- |
| 1 | Lights Out | A rainy residential street. Learn the basics and reach the safe house. |
| 2 | Main Street | Downtown. Start the generator at the army checkpoint, then survive the horde while the gate grinds open. |
| 3 | The Overpass | A wrecked highway. A Brute is waiting. |
| 4 | Last Light | The harbor. Radio the boat and hold the pier for 90 seconds, then get aboard. |

**Infected:** Commons (fast, come in hordes), **Bloaters** (burst into toxic gas that draws a horde), **Leapers** (pounce on and pin a survivor until a shove or a bullet frees them), **Brutes** (huge health, knock you flying).

**Weapons:** Service Pistol, Magnum Revolver, Compact SMG, Pump Shotgun, Assault Rifle, Combat Shotgun, Hunting Rifle. **Items:** First Aid Kit, Painkillers, Frag Grenade, Molotov, Kevlar Vest. You earn cash for kills, for finishing a chapter, and for being alive at the end of it.

If the whole team goes down, the chapter restarts with the cash and gear you had at its start.

## How the code is organized

```
autoload/            Global singletons, loaded before any scene (Project Settings > Autoload)
  platform.gd        Steam wrapper (name, achievements). Does nothing if Steam is absent.
  net.gd             Host / join / solo, the player list, port and max players
  game.gd            Campaign flow (chapter -> shop -> next), money, loadout, settings, input map
  sfx.gd             Generates every sound effect in code at startup; play_3d / play_ui helpers
data/
  campaign.gd        Story: chapters, intro text, radio lines, scripted events
  catalog.gd         Balance numbers: weapons, shop items and prices, enemy stats, rewards
scenes/              menu.tscn, level.tscn, shop.tscn (each is one node plus a script)
scripts/
  level/level.gd     Runs one chapter: world, spawning, events, win/lose checks, network calls
  level/level_builder.gd  Builds the street from the chapter's seed (identical on every PC)
  level/director.gd  AI Director: wanderers, hordes, specials, pacing
  level/props.gd     Cars, lamps, barricades, containers, the boat...
  level/interactable.gd   Anything you press E on
  actors/player.gd   Survivor: movement, guns, items, revive, downed/dead
  actors/zombie.gd   Infected AI (host) plus animation and effects (everyone)
  actors/humanoid.gd Procedural animated body shared by survivors and infected
  actors/throwable.gd Grenades and Molotovs
  weapons/view_model.gd  First-person gun and hands
  fx/                Materials (PBR textures), particles, blood, fire, light flicker
  net/net_util.gd    Helpers for MultiplayerSpawner / MultiplayerSynchronizer
  ui/                HUD, menu, shop, theme, crosshair
shaders/post_process.gdshader   Film grain, color grade, vignette, damage/gas effects
assets/              PBR textures, night sky, font
prototypes/          The earlier 2D top-down and 3D arena versions (not used by the game)
```

**Multiplayer model:** the host is the authority. It runs the zombie AI, the director, events and the win/lose checks. Each player's own machine controls their survivor's movement and aiming. Godot's `MultiplayerSpawner` creates players and zombies on every machine, and `MultiplayerSynchronizer` streams their positions. One-off actions travel as `@rpc` calls, for example "I hit zombie Z12 for 40 damage" or "open the door". The level itself is never sent over the network: every machine builds the same street from the same random seed.

## Porting to Steam later

1. Install [GodotSteam](https://godotsteam.com/) (GDExtension) and add a `steam_appid.txt` with your App ID.
2. `autoload/platform.gd` already detects Steam. Player names and achievements switch over automatically.
3. In `autoload/net.gd`, replace `ENetMultiplayerPeer` with `SteamMultiplayerPeer` and invite friends through Steam lobbies. The comment there marks the place. Nothing else in the game needs to change, because all gameplay code uses Godot's high-level multiplayer API.
4. Export: **Project > Export > Add > Windows Desktop**, then upload the build with Steamworks SteamPipe.

## Credits

* Textures and night sky HDRI: [Poly Haven](https://polyhaven.com/) (CC0)
* Font: [Oswald](https://github.com/googlefonts/OswaldFont), SIL Open Font License (`assets/fonts/OFL.txt`)
* Everything else (models, sounds, ambience, code) is procedurally generated in this project.
