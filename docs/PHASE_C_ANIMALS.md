# ADAM Phase C — Animals, Resources, Hunting & Domestication

Status: implemented and CI-validated on `fix/phase-a-terrain-sot`. Android export is validated; physical-device behavior is still pending.

## Runtime systems

- `scripts/animal_agent.gd`: individual animal state, spherical movement, behavior, health, hunger, energy, taming, reproduction, growth, harvesting and checkpoint state.
- `scripts/animal_system.gd`: habitat sampling, initial population, player interactions, population limits, births and population checkpoint capture/restore.
- `scripts/adam_inventory.gd`: item counts and validated inventory checkpoint state.
- `scripts/adam_brain.gd`: harvesting forage also adds berries to Adam's inventory.
- `scripts/hud.gd`: resource display and HUNT, TAME / FEED, BREED and HARVEST controls.

## Species and habitat

| Species | Suitable biomes | Health | Meat yield at full energy |
|---|---|---:|---:|
| Deer | Grassland, forest, foothill | 80 | 28 |
| Boar | Grassland, forest | 115 | 38 |
| Rabbit | Beach, grassland, forest | 34 | 6 |

The main scene seeds a target population of 12 animals and caps the population at 48. Habitat candidates are sampled in batches and assigned only to species whose habitat list includes the sampled biome. Spawn and movement positions are grounded against `WorldMath` surface radius and avoid ocean and cave-clearance areas.

Animal visuals are procedural meshes (not imported concept art or third-party assets). Each animal has its own deterministic random state.

## Living behavior

- Wild animals wander and flee Adam inside a 45 m radius.
- Domesticated animals follow Adam when separated by more than 14 m.
- Animals carry health, energy, hunger, age, sex and species-specific resource yields.
- Animals graze in suitable vegetation when hunger falls below 65, replenishing hunger and energy.
- Movement remains on the spherical terrain and is constrained to each species' habitat biomes.
- Juveniles begin at 35% visual scale and grow to adult size at 300 simulation seconds.

## Player actions

- **HUNT:** approaches the nearest wild animal when distant; within 4 m each action deals 35 damage.
- **TAME / FEED:** consumes one berry per feed. Three successful feeds domesticate the animal; domesticated animals display a collar and follow Adam.
- **BREED:** requires a nearby adult domesticated male/female pair of the same species. A female gestates for 180 simulation seconds before a juvenile is born.
- **HARVEST:** a dead, unharvested carcass within 4 m yields meat, hide and bones. Meat yield scales with the animal's remaining energy. Harvesting also restores some hunger; a carcass can only be harvested once.

The inventory tracks berries, meat, hide and bones. The meat resource remains available after the immediate hunger restoration.

## Checkpoint readiness

`AnimalAgent.capture_state()/restore_state()` records identity, species, sex, life state, age, health, energy, hunger, domestication, owner, pregnancy, gestation, harvest state, world position, movement direction, RNG state and decision timer.

`AnimalSystem.capture_state()/restore_state()` records the population, spawn counter, RNG state, seed and population limits. It validates every animal record before clearing or replacing the live population, so a malformed checkpoint is rejected without destroying the current population.

`AdamInventory.capture_state()/restore_state()` records item quantities and rejects malformed values.

These are Phase D integration hooks; the complete world-wide freeze/save/resume system is not yet implemented.

## Validation

The Phase C workflow runs Godot 4.3 with software OpenGL and verifies:

- Inventory arithmetic and state restore.
- Batched habitat sampling and initial population.
- Animal surface grounding.
- Hunting damage, death and one-time carcass harvesting.
- Taming and berry consumption.
- Wild flee and domesticated follow behavior.
- Compatible breeding, gestation, birth and juvenile growth.
- Grazing energy/hunger recovery.
- Animal and inventory checkpoint round-trips.
- Rejection of non-finite checkpoint values without changing the live population.
- No script/parse/engine errors or ObjectDB leaks.

The real main scene integration test also verifies the 12-animal initial population, 35,000 MEDIUM vegetation instances, and the Phase A/B terrain and vegetation checks.

## Known remaining work

- Robot/bot entities are not part of this animal milestone yet.
- Animal meshes are procedural and do not yet have skeletal/leg animation or collision-driven navigation.
- Android APK export succeeds, but installation, FPS, thermals and touch interaction on a physical Vivo V50/Android device have not yet been tested.
- Phase D still needs to connect the animal and inventory checkpoint hooks to the authoritative simulation clock and whole-world freeze/resume flow.
