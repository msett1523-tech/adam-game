# AdamMind interface contract (Godot 4.3)

## Attach
```gdscript
const MindScript := preload("res://scripts/adam/adam_mind.gd")
var mind := MindScript.new()
add_child(mind)
mind.action_decided.connect(_on_action)
var command: Dictionary = mind.tick(world_context)  # call once per second
```

## WorldContext (input)
| key | type | notes |
|---|---|---|
| time | float | world seconds, always increasing |
| day_phase | String | dawn, day, dusk, night |
| position | Vector3 | Adam's position |
| up | Vector3 | planet surface normal at Adam |
| sheltered | bool | inside cave or cover |
| inventory | Dictionary | `{"food": int}` |
| weather.sky | String | clear, cloudy, dark_clouds, rain, storm |
| weather.wind | float | 0..1 |
| weather.temperature | float | 0 freezing .. 1 hot |
| weather.temp_trend | float | negative = falling |
| entities | Array[Dictionary] | what Adam can perceive now |
| events | Array[Dictionary] | what happened since the last tick; send each once |

**Entity:** `id` String, `kind` String, `category` String (predator, prey, plant, water, shelter, companion, landmark, sign, unknown), `position` Vector3, `distance` float (metres). Companions may add `weak`, `fed`, `adult` (bool) and `sex` (String). Prey may add `tamed` (bool). Animals that can be tamed but must not be hunted (fox, husky, shiba_inu) use `category: "unknown"`, `tameable: true`, `tamed: false`, then `category: "companion"` once tamed. Signs use kinds such as hoof_tracks, droppings, grazed_grass.

**Event:** `type` String, `subject` String (a kind), `intensity` float 0..1 (0.7 or more is learned at once), optional `position` Vector3.

| type | extra keys |
|---|---|
| ate | `valence` float, negative = made him ill |
| poisoned, attacked, predator_sighted | |
| storm_caught, rain_started | |
| approach | `stance` (walk, run, crouch), `success` bool |
| prey_found | links recent signs to a herd |
| tested | `valence`; **send this when a hypothesis test finishes**, or he keeps testing |
| drank, found_water, found_shelter, slept, fed, bonded, tamed | |

## ActionCommand (output)
| key | type | notes |
|---|---|---|
| intent | String | explore, seek_water, forage, hunt_stalk, hunt_strike, flee, return_to_cave, sleep, warm_up, observe, test_hypothesis, tame_attempt, feed_animal, guide_companion, breed_pair, reflect |
| animation_hint | String | idle, walk, run, crouch, eat, attack, pet, sleep |
| target_id | String | empty if none |
| target_position | Vector3 | equals position when only a heading is given |
| move_direction | Vector3 | unit tangent to the planet, may be zero |
| speed | float | 0..1 |
| urgency | float | 0..1 |
| method | String | smell_and_touch for tests, else empty |
| mood | String | content, curious, afraid, hungry, weary, lonely |
| thought | String | empty when he has nothing new to say |

The body decides when it has arrived and reports the result as an event. For warm_up, sleep and return_to_cave, switch to idle or sleep animation on arrival.

## Needs and traits
All needs are pressure: **1.0 = urgent** (so `warmth` 1.0 means very cold, `safety` 1.0 means very unsafe). Traits are 0..1.

## Integration rules
- `inventory.food` is the count of items any animal can be fed. The adapter picks the compatible item. If none suits a companion, send that companion with `fed: true` so he does not keep trying.
- `tame_attempt` can still pick an animal with no compatible food; the adapter reports nothing and plays no success.
- AdamMind owns needs. Others may read `mind.needs.duplicate()`, never write.
- UI calls go through the adapter, which forwards to `receive_sky_voice` / `push_subconscious_cue` on the main thread and relays signals back.

## On-screen text
- `thought_updated` fires only on a real change: same thought at most once per 120 s, 6 s between ordinary thoughts (danger and new lessons skip the gap), 20 s between voice replies.
- UI shows one bubble, replaces instead of stacking, fades it after about 4 s. Debug panel is closed by default.

## Signals
- `thought_updated(thought_text: String, mood: String, intent: String, confidence: float)`
- `rule_learned(rule_summary: String, confidence: float, shot_count: int)`
- `action_decided(command: Dictionary)`

## Public methods
- `tick(context: Dictionary) -> Dictionary`
- `get_debug_snapshot(max_rules: int = 8) -> Dictionary`: copy with `clock`, `intent`, `mood`, `top_scores` [{intent, score}], `needs`, `trust_in_voice`, `danger`, `threat`, `storm`, `rules`, `rule_count`, `pending_count`, `place_count`, `recent_events`. Read once per tick. Developer view only; never show it as Adam's speech.
- `receive_sky_voice(text: String, tone: String)`; tones warning, urgent, command weigh more. It understands simple English keywords only.
- `push_subconscious_cue(cue: String, intensity: float)`
- `set_slow_brain(brain: Object)`
- `save_state() -> Dictionary` (JSON-safe), `load_state(data: Dictionary)`

## Slow brain (optional)
The object implements `request_thought(context: Dictionary, reply: Callable) -> void`. It must return immediately, run inference on its own thread, then call `reply.call(text)`. Lines with forbidden words are dropped. Only one request is open at a time, so always reply, even with an empty string.

## Test
`godot --headless --path . --script res://tests/test_adam_brain.gd` (exit code 0 = pass)
