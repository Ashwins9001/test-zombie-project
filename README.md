# Zombie Survival

An endless first-person zombie shooter made with [Godot 4.8](https://godotengine.org/) and GDScript.
Survive the night: waves keep coming and get bigger, faster and tougher each round.

## How to run

1. Open Godot 4.8. In the Project Manager, click **Import**, choose this folder's `project.godot`, then click **Edit**.
2. Press **F5**, or the ▶ button at the top right, to play.
3. Press **F8**, or close the game window, to stop.

## Controls

| Action | Key |
| --- | --- |
| Move | W A S D |
| Sprint | Shift |
| Jump | Space |
| Look | Mouse |
| Shoot | Left click |
| Reload | R |
| Switch weapon | 1 / 2 / 3, Q or mouse wheel |
| Pause | Esc |
| Restart after dying | Enter or R |

## Gameplay

- **Weapons:** Pistol from the start, SMG from wave 3 (full-auto), Shotgun from wave 5.
- **Zombies:**
  - Walker (green): the basic zombie.
  - Runner (yellow-red): fast but fragile.
  - Tank (big): slow, with lots of HP. Appears from wave 4.
- Headshots do **2× damage**. The crosshair hit marker turns red on a headshot or a kill.
- Zombies sometimes drop a **medkit** (+30 HP). Clearing a wave also heals +25 HP.
- Your high score is saved between sessions.

## Project layout

```
scenes/main.tscn        3D first-person game (main scene)
scripts/fps/            3D game scripts
  main.gd               world building, wave spawner, score
  player.gd             first-person controller, weapons
  zombie.gd             zombie AI, body and animation
  hud.gd, crosshair.gd  UI
  pickup.gd             medkit
scenes/topdown_2d.tscn  bonus: the original 2D top-down prototype
scripts/topdown/        2D prototype scripts
```

All the visuals are built from code out of simple shapes (boxes, spheres and lights), so there are no art assets to manage. To try the 2D prototype, open `scenes/topdown_2d.tscn` in the editor and press **F6** (Run Current Scene).

`addons/godot_ai` is an editor plugin used during development. It isn't needed to play the game.
