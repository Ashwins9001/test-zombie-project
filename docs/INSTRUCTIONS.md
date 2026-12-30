# Dark Matter: refinement instructions (3.0.2)

All the feedback from this round in one list. Each item says what is wrong or
wanted, what to do, and how to check it. Work top to bottom; tick an item off
(`[x]`) only once its check has passed. The checks are headless (never open a
windowed Godot client): unit tests, the chapter smoke runs and the test robots
in `docs/SMOKE_TEST_FEEDBACK.md`, plus Blender renders for assets.

Rule for every visual change (fault-first review): after the change, look at
the asset front 3/4, rear 3/4, side and close up, and list only the defects
(gaps, clipping, flipped normals, harsh shading). Fix them and look again
before ticking the item.

---

## A. Level bugs (player reports)

- [x] **A1. Ascent ice wall is too bright.** The summit icefall (`_icefall`)
  and the cache's ice seal (`_cave`) glow: emission, a strong rim and backlight
  on a light-blue albedo, under the blizzard's fill light. Do: cut emission
  and rim, darken and saturate the albedo toward deep glacier blue, keep the
  translucency and normal ripple so it still reads as ice. Check: the ice is
  darker than the snow around it, not a light source.
- [x] **A2. The Listener cave entrance looks blocked but is passable.** The
  doorway from the cache chamber into passage A (where the deaf Listeners
  wander) reads as solid rock. Do: run the view probe (`--cavetest`, `deep`
  line) to find what sits across the opening, remove or move it, and light the
  passage mouth so the dark hole reads as a way in (a framed opening, a work
  lamp and a sign at it). Check: the probe lists nothing across the view.
- [x] **A3. Kestrel EVA: no cutscene, no black, immersive.** Remove the
  third-person harness scene, the kick-off scene and every fade to black and
  airlock card. Instead, all in first person and in the world:
  1. At the harness rack (E): the harness clips on and the helmet seals
     (sounds, visor fades in). You keep control.
  2. An airlock booth by the rack opens. Walk in. When the squad is in, the
     inner door shuts, the light goes red, the chamber vents (hiss, frost
     mist), and a panel on the wall counts the pressure down.
  3. The hatch above you unlocks (the wheel spins) and swings open onto open
     space. Climb the ladder out yourself onto the hull.
  4. Coming back: climb down the ladder into the lock. When everyone's in, the
     hatch shuts above you, it repressurises, and the inner door opens back
     into the station.
  - The booth in the station and the lock under the hatch are identical, and
    you are moved between them with the same position and facing inside the
    booth, while the door is shut: nothing on screen jumps.
  - **The hatch must not be blocked by any wall**: the hull deck gets a real
    hole under the hatch, the coaming is a ring (not a solid disc), and nothing
    is overhead. Check by probe: the line up the ladder through the hatch hits
    nothing.
  - Teammates who aren't in the booth after a while are brought in, so co-op
    never soft-locks.
  - Check: `--eva_test` robot reaches the hull by climbing the ladder, welds
    3/3, climbs back in, ends inside with `eva_state=2`, and the log shows no
    camera switch and no fade layer.

## B. Asset clean-up and game-ready prep (Blender, MCP)

- [x] **B1. Audit every model** for triangle count, material slots, loose
  geometry, zero-area faces and back-to-back hidden faces
  (`tools/blender/audit.py`, report in `build/asset_audit.json`). Do: fix the
  real defects found (zero-area faces on the parked cars and the Bloom
  growths), merge by distance only where it doesn't break hard edges, keep the
  silhouettes. Check: the audit reports no zero-area faces.
- [x] **B2. LODs.** Vehicles had Godot's automatic LODs turned off (they
  thinned the tyres), so a road of wrecks is drawn at full detail at any
  distance. Do: make hand LODs in Blender for the vehicles (`_LOD1`-`_LOD3` at
  50/25/12.5% with a collapse decimate, symmetric, keeping the wheels round
  enough), and draw them by distance in Godot (visibility ranges with a fade).
  Check: renders of each LOD at its distance show no holes or missing wheels.
- [x] **B3. Material consolidation.** Many props carry 6-9 material slots,
  one draw call each. Do: give the shared flat materials one shared Godot
  material each (paint, steel, rubber, glass, dark trim), cached, so
  identical surfaces across all props render with the same material and batch
  well; don't lose roughness contrast.

## C. Shader and material direction

- [x] **C1. PBR separation.** Tune metal, roughness and clearcoat so worn
  edges, flat panels, rubber, glass and paint read differently; no uniform
  mid-grey roughness. Vehicle paint gets a clearcoat.
- [x] **C2. Wear and storytelling.** Edge wear on raised edges, grime in
  crevices and along the bottoms, faint micro-scratches, on vehicles, props
  and the station, without changing silhouettes. Procedural (models have no
  UVs): object-space triplanar noise, plus curvature from the bevelled edges.

## D. Lighting, atmosphere and post-processing

- [x] **D1. Frame-cost list first.** Write down the cost of shadow cascades,
  volumetric fog, SSR, SSAO/SSIL and glow before changing any of them (in this
  file, below). Gameplay stays untouched.
- [x] **D2. Sky and bounce.** Shaded faces should pick up a cool fill from the
  sky instead of crushing to black: sky-driven ambient and reflections with a
  low sun angle by day.
- [x] **D3. Depth and bloom.** Distance fog for depth, and keep emissive bloom
  tight on lamps and signs (higher glow threshold, smaller spread) so
  highlights don't blow out the detail around them.

### D1. Frame cost of the expensive effects (before changing anything)

Typical GPU cost at 1080p on a mid-range card (GTX 1660 / RX 5600 class),
Forward+. These are representative figures for these features, not
measurements from this game: headless runs can't time the GPU. The in-game
auto-performance governor (`perf_governor.gd`) already sheds them in this
order when the frame rate stays under 45: SSIL, volumetric fog, SSAO, then
85% render scale.

| Effect | Setting here | Cost | Notes |
| --- | --- | --- | --- |
| Directional shadows | 4 splits, blended, 80 m (night) / 120 m (day), soft (medium quality) | 1.0-3.0 ms | Scales with the number of casters per split. Every part of an enemy body is a caster: the new 16 m+ no-shadow tier cuts most of it in a horde. |
| Omni/spot shadows | flashlights, a few lamps | 0.3-1.0 ms each | Most lamps don't cast. |
| Volumetric fog | on, 70-120 m | 1.0-2.0 ms | Froxel grid, fixed cost. Shed second by the governor. |
| SSR | 48-64 steps | 0.8-2.0 ms | Wet streets. Settings toggle. |
| SSAO | radius 1.2, detail 0.8 | 0.5-1.0 ms | Shed third. |
| SSIL | settings toggle | 1.5-3.0 ms | The dearest. Shed first. |
| Glow | 5 levels | 0.3-0.6 ms | Unchanged cost. The levels were re-weighted, not added. |
| SMAA | when MSAA is off | ~0.3 ms | |
| Weathered shader | about 7 texture reads a pixel on props | ~0.2-0.5 ms | Paid back by the merged draw calls (2-5 per prop instead of 6-9). |

Gameplay is untouched by the lighting changes (D2, D3).

## E. Performance: big hordes without freezes

- [x] **E1. Pooling.** Building an enemy (body, materials, nav agent) on the
  spot costs a few milliseconds each. Do: keep finished bodies, not just
  materials: a pool of pre-built enemy bodies made while the level loads,
  handed to new enemies instead of building from scratch, and returned when
  they're freed.
- [x] **E2. Staggered spawning.** The director already spreads horde members
  (2 per 0.08 s, 1 when frames are slow). Do: route every other burst (office
  population, swarms, final stands, arena waves) through the same queue, so
  nothing spawns 10-40 enemies in one frame.
- [x] **E3. Animation and physics budgets.** Far enemies: no shadows, slower
  animation and physics ticks, a capsule collider only (already capsules).
- [x] **E4. MultiMesh.** Far enemies already draw as one MultiMesh
  (`crowd_lod.gd`). Keep it; check it still covers the horde caps.
- [x] **E5. Load times between rounds.** Restarting a chapter (retry after a
  wipe) re-reads the scene. Do: start the level load in the background
  (`ResourceLoader.load_threaded_request`) behind the transition screen, and
  keep heavy shared assets (enemy materials, model meshes, sounds, effect
  textures) cached in autoloads across rounds instead of rebuilding them.
- [x] **E6. Shader warm-up.** The warm-up builds one of each enemy and a few
  effects 200 m underground. Do: put them in front of the camera behind the
  loading cover for a frame so their pipelines are definitely built, and add
  the effects it misses (muzzle flash, tracers, impacts, decals, grenades,
  ability effects, weld sparks).
- [x] **E7. Texture sizes.** Check every imported texture: VRAM-compressed,
  mipmapped, and nothing over 2K on small things (1K for enemies).

## F. Verification

- [x] Unit tests pass (`tests/run_tests.gd`).
- [x] All six chapters load headless with no script errors.
- [x] Robots pass: autodrive, EVA, climb, end tests, ability and melee.
- [x] Changelog, README, version bump; commit and push.
