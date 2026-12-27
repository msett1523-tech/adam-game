# ADAM Living World — Phase 1 + Phase 2 Package (v3.2)
Branch target: `feat/living-world-foundation` (from `379b90be2487ee211fa732da2d8e1303a7e68102`)

Included:
- Phase 1: `scripts/world/*`, `shaders/tropical_wind.gdshader`, `data/asset_manifest.json`, `tests/test_plant_registry.gd`, `tests/test_foliage_streamer.gd`
- Phase 2: `scripts/ecosystem/*`, `scripts/integration/adam_world_adapter.gd`, `tests/test_animation_mapping.gd`, `tests/test_ecosystem_rules.gd`, `assets/animals/README_ANIMALS.md`

NOT modified: `main`, `project.godot`, `export_presets.cfg`, `.github/workflows/*`, `scripts/adam/*`, `scripts/adam_needs.gd`, `scripts/hud.gd`, `scripts/ui/*`, `scenes/main.tscn`.

Aligned with Claude's locked `INTERFACE_CONTRACT.md`:
- `fox`, `husky`, `shiba_inu`: `category: "unknown"`, `tameable: true`, `tamed: false` -> `"companion"` when tamed.
- `inventory.food`: aggregate feedable count; adapter picks compatible food item and sends `fed: true` if none compatible.
- `tame_attempt` with no compatible food returns `NO_FOOD` silently.
- `mind.needs` read-only via `duplicate()`.
- UI routes `receive_sky_voice` / `push_subconscious_cue` through `AdamWorldAdapter`.

Run headless tests in Godot 4.3:
- `godot --headless --path . --script res://tests/test_plant_registry.gd`
- `godot --headless --path . --script res://tests/test_foliage_streamer.gd`
- `godot --headless --path . --script res://tests/test_animation_mapping.gd`
- `godot --headless --path . --script res://tests/test_ecosystem_rules.gd`
