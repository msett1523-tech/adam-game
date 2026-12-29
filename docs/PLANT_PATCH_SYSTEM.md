# Plant patch editing foundation

## Scope

This branch adds the data and editing layer for editable plant clusters. It is intentionally kept on a feature branch and does not alter `main`.

A patch is a group of individually addressable `PlantRegistry` records. A new patch contains ten plants by default. The editor API supports selecting a whole patch, copying its relative layout, pasting or duplicating it at another valid terrain location, moving, rotating, deleting, and editing individual members.

## API

```gdscript
var registry := PlantRegistry.new()
var manifest := JSON.parse_string(FileAccess.get_file_as_string("res://data/asset_manifest.json"))
var patches := PlantPatches.new(registry, manifest.plants, WorldMath)

var created: Dictionary = patches.create_patch(center_direction, 1234)
patches.select_patch(created.patch_id)
var copied_layout: Array = patches.copy_selected()
var pasted: Dictionary = patches.paste_selected(other_direction)
var varied: Dictionary = patches.duplicate_selected(third_direction, 9876)
patches.move_selected(fourth_direction)
patches.rotate_selected(0.25)
```

Selection is patch-level: one selected patch means all living member plants are selected. Removed records are filtered out of group operations. `delete_patch` / `delete_selected` tombstone every living member as one transaction.

## Integrity guarantees

- Validate every destination before mutating any registry record.
- Snapshot the registry before multi-record edits; restore it if any write fails.
- Check every `set_transform`, `set_species`, and record insertion result.
- Reject invalid directions, non-finite values, invalid layouts, unsupported species, underwater/cave/steep/unsuitable terrain.
- Keep plant IDs stable when plants cross chunk boundaries; maintain the current chunk mapping separately.
- Save current chunk IDs within the existing 42-byte delta record by using the reserved 16 bits plus three unused flag bits and a marker bit. Legacy records without the marker derive their current chunk from their saved position.
- `reserve()` records a capacity hint only. Godot PackedArrays do not expose capacity-only reservation; resizing them would create fake logical records.

## Validation

Run with Godot 4.3:

```sh
godot --headless --editor --path . --quit
godot --headless --path . --script res://tests/test_plant_registry.gd
godot --headless --path . --script res://tests/test_foliage_streamer.gd
godot --headless --path . --script res://tests/test_plant_patches.gd
```

GitHub Actions workflow: `.github/workflows/plant_patch_tests.yml`.

## Current boundary

This is the tested data/editing foundation. It is **not yet wired into the in-game selection UI or the live vegetation MultiMesh renderer**. Creating or moving a patch updates the registry and chunk membership; a later integration step must connect those records to visible per-chunk instances and expose the selection commands to the game UI. No Android-device visual/performance test has been claimed.
