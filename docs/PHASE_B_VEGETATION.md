# ADAM Phase B — Natural Vegetation

## Status

Phase B implementation is on `fix/phase-a-terrain-sot`. It is not merged or published.

## World rules

- `WorldMath` owns the terrain-derived vegetation biome classification and suitability checks.
- Biomes are Ocean, Beach, Grassland, Forest, Foothill, Mountain, and Alpine.
- Ocean, cave clearance, invalid terrain, and unsuitable slopes reject vegetation.
- Trees strongly prefer Forest; grass dominates Grassland; Beach receives only sparse grass and shrubs; Mountain receives very sparse low vegetation; Alpine receives none.
- Vegetation positions are sampled within the known main-continent and island land-region bounds rather than wasting attempts over the open ocean.
- Sampling is deterministic for a fixed seed and groups instances into spatial clusters.

## Population and quality

| Quality | Trees | Bushes | Grass clumps | Total |
|---|---:|---:|---:|---:|
| LOW | 900 | 2,100 | 7,000 | 10,000 |
| MEDIUM (default) | 3,000 | 7,000 | 25,000 | 35,000 |
| HIGH | 9,000 | 18,000 | 73,000 | 100,000 |

Instances are rendered through three MultiMeshInstance3D groups. Generation yields between batches so the whole population is not built in one uninterrupted frame. HIGH is an optional quality level; MEDIUM remains the default.

## Exclusion zones

The `VegetationExclusions` autoload accepts geodesic zones. Any registered category is respected, including:

- `road`
- `trail`
- `settlement`
- `gameplay`
- `water`

Example:

```gdscript
VegetationExclusions.register_zone(
    "road_main_01",
    "road",
    road_center_direction,
    6.0
)
```

The radius is measured in metres along the planet surface. Updating or removing zones emits `zones_changed`, which causes NaturalVegetation to rebuild using the current quality. Cave clearance is excluded directly through WorldMath. The current scene registers the initial Adam spawn, landmark trees, and forage plants. Roads and settlements do not yet exist in the project; their systems must register their zones when implemented.

## Visual assets

The project currently has no imported tree, bush, or grass asset files in the scanned asset folders. The game therefore uses procedural fallback meshes: a multi-lobed broadleaf canopy, multi-lobed shrubs, and seven-blade grass clumps. Instance colors vary by biome. These are actual runtime meshes, not concept-art substitutes.

## Validation

- `tests/test_phase_b_vegetation.gd` checks biome suitability, ocean/cave rejection, geodesic road/trail exclusion, deterministic clustering, biome tinting, and a full 100,000-instance HIGH build.
- `tests/test_main_scene_vegetation.gd` boots the actual main scene and verifies the default 35,000-instance MEDIUM build and registered gameplay exclusions.
- The Phase A workflow runs both test scripts with software OpenGL.
- Android APK export is checked separately. A successful APK export does not mean the APK has been installed or tested on a physical Android device.
