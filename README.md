# ADAM — Spherical Living World (Godot 4.3)

Offline-first Godot 4.3 project for Android. The project is developed and validated on the feature branch `fix/phase-a-terrain-sot`; `main` is not modified by this work.

## World

- Spherical planet with a 30,000 m reference radius.
- Main continent target area: approximately 600 km², plus six outer islands and an ocean-majority world.
- Cubed-sphere terrain with biome-aware elevation, normals, slope and surface radius supplied by the `WorldMath` autoload.
- Touch/mouse God camera, orbit and pinch zoom.
- Day/night sun cycle and procedural sky.
- Graphics presets: LOW / MEDIUM / HIGH.

## Implemented systems

### Phase A — Terrain and grounding
- `WorldMath` is the single source of truth for land/ocean, elevation, surface radius, normal, slope and biome queries.
- Adam movement queries the destination terrain radius before grounding.
- Cave clearance and vegetation placement use shared spherical-world rules.
- Non-finite terrain values are rejected before reaching transforms.

### Phase B — Natural vegetation
- Clustered, biome-aware vegetation with exclusion zones for landmarks and gameplay areas.
- LOW / MEDIUM / HIGH targets: 10,000 / 35,000 / 100,000 vegetation instances.
- Forageable plants feed Adam's needs and add berries to inventory.
- Generation and exclusion checks are validated in the main-scene integration test.

### Phase C — Animals and resources
- Deer, boar and rabbit populations spawn in suitable habitats.
- Animals have health, energy, hunger, age, flee/wander/graze behavior and spherical terrain grounding.
- Adam can hunt animals, harvest meat/hide/bones, tame them with berries, and breed domesticated pairs.
- Juveniles grow into adults; inventory and animal systems expose validated checkpoint capture/restore hooks.
- Detailed behavior and validation: [Phase C animal system](docs/PHASE_C_ANIMALS.md).

## Validation status

- Phase A terrain tests: passing on Godot 4.3.
- Phase B vegetation and actual main-scene integration: passing, including MEDIUM generation and initial animal population.
- Phase C animal lifecycle tests: passing with software OpenGL; test checks inventory, habitat sampling, hunting, one-time harvesting, taming, follow/flee behavior, breeding, gestation, juvenile growth, grazing, checkpoint restore and malformed-checkpoint rejection.
- Headless Godot 4.3 may emit the known Mesh Null teardown error with the dummy renderer; the dedicated software OpenGL validation does not reproduce it.
- Android APK export is automated through GitHub Actions. Physical installation, touch behavior, FPS, thermals and memory use on a Vivo V50/other Android device are not yet verified.

## Remaining roadmap

1. **Phase D:** authoritative simulation clock, exact world freeze on exit, complete durable checkpoint, and exact resume with no offline time progression.
2. **Phase E:** integrated QA, Android device validation and performance tuning.
3. **Bot entities:** separate from the current animal milestone; not implemented yet.

## Build without a PC

GitHub Actions builds the Android APK from the feature branch:

1. Open the repository's **Actions** tab.
2. Wait for **Build ADAM Android APK** to complete.
3. Download the `adam-stage1-apk` artifact, unzip it and install the APK on an Android device.

No paid cloud build service is required by the workflow. The exported APK still needs physical-device testing before it can be considered device-verified.
