# Character models (drop-in)

Put Blender exports (`.glb`) here and they replace the placeholder bodies automatically:

| File | Replaces |
|------|----------|
| `survivor.glb` | the player characters |
| `husk.glb`, `sporer.glb`, `needler.glb`, `stalker.glb`, `screamer.glb` | the enemy types |
| `behemoth.glb`, `matriarch.glb` | the bosses |

Rules for a model to fit:
- Feet at the origin, facing **-Z** (Blender: export with "+Y Up"; the model should face -Y in Blender, which becomes -Z in Godot).
- About 1.8 m tall (the game scales bosses itself).
- Optional: an AnimationPlayer with clips named `idle`, `walk`, `run`, `attack`, `death`. They play automatically.

The procedural skeleton still runs invisibly underneath, so hit detection and gameplay don't change.
