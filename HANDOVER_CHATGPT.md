# ADAM delivery for integration (never run in Godot)

## Added by Claude
scripts/persistence/{atomic_store,simulation_state}.gd, scripts/ecosystem/animal_behavior.gd,
scripts/adam/*.gd (incl. legacy_needs_bridge), data/adam_personality.json, tests/test_adam_brain.gd, tests/test_persistence.gd,
INTERFACE_CONTRACT.md, this file.
## Changed vs the P1/P2 ZIP
ecosystem_manager.gd (birth, growth, move_animal, species_spec, rename check), foliage_streamer.gd (queue dupes, pop_front type),
adam_world_adapter.gd (rewritten). Other files are copied unchanged. Diff against the repo before overwriting anything.

## Wiring (one scene script, owner: integrator)
```gdscript
var sim = preload("res://scripts/persistence/simulation_state.gd").new()
sim.world = world; sim.ecosystem = eco; sim.adapter = adapter
sim.behavior = preload("res://scripts/ecosystem/animal_behavior.gd").new()
for pair in [["world", world], ["plants", world.registry], ["water", world.water], ["streamer", world.streamer],
		["eco", eco], ["behavior", sim.behavior], ["adapter", adapter], ["body", adam_body]]:
	sim.register(pair[0], pair[1])
add_child(sim)          # sibling of simulation nodes, never their parent
if not sim.load_now(): _new_world()
```
- adam_body MUST implement capture_state() -> Dictionary (transform, velocity, activity, timers) and restore_state(d).
- Body: every second set sim.behavior.adam_position, call adapter.tick_mind(pos, up), then adapter.execute_action.
- Freeze contract (for Gemini): APPLICATION_PAUSED / close / back -> tree paused + checkpoint. No offline time, no events to the mind.
- Any new node with its own timers or RNG must be registered, or it will not be restored.

## Save schema v1
Two slots user://adam_world.a/.b: "ADWS", u32 version, u64 generation, u32 size, sha256(generation+payload), var_to_bytes payload
{sim_clock, since_behavior, sections{id: Dictionary}}. Unreadable saves block writing (save_blocked).
This is a resume checkpoint. It does not replace the 42/86/32-byte formats; Owner to decide whether that is acceptable.
Renaming a script variable breaks old checkpoints for generically captured objects.

## Legacy (not inspected: adam.gd, adam_brain.gd, adam_needs.gd, adam.tscn, world_math.gd)
legacy_needs_bridge.gd needs full_is_urgent stated per key after reading adam_needs.gd. Do not run adam_brain.gd and AdamMind on the same body.

## Unfinished
No plant generation/lifecycle/regrowth, no plant perception, no water or animal spawning, no visuals/pooling/animation,
Adam cannot initiate breeding (pair_animals unused), no animal load() for the 86B format, no freshwater ID lookup,
grazing is a placeholder, most mind event types are not yet produced, no model assets, no APK or performance test.
Animals move once per second: visuals must interpolate.

## Test
godot --headless --path . --import
godot --headless --path . --script res://tests/test_adam_brain.gd
godot --headless --path . --script res://tests/test_persistence.gd
(plus the four package tests)
