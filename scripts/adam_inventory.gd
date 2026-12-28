extends Node
## Deterministic, serializable item and resource inventory owned by Adam.

signal inventory_changed(snapshot: Dictionary)

var _items: Dictionary = {}

func add_item(item_id: String, quantity: int = 1) -> bool:
	var key := item_id.strip_edges().to_lower()
	if key.is_empty() or quantity <= 0:
		return false
	_items[key] = int(_items.get(key, 0)) + quantity
	inventory_changed.emit(get_snapshot())
	return true

func remove_item(item_id: String, quantity: int = 1) -> bool:
	var key := item_id.strip_edges().to_lower()
	if key.is_empty() or quantity <= 0:
		return false
	var current := int(_items.get(key, 0))
	if current < quantity:
		return false
	var remaining := current - quantity
	if remaining == 0:
		_items.erase(key)
	else:
		_items[key] = remaining
	inventory_changed.emit(get_snapshot())
	return true

func has_item(item_id: String, quantity: int = 1) -> bool:
	if quantity <= 0:
		return false
	return int(_items.get(item_id.strip_edges().to_lower(), 0)) >= quantity

func get_item_count(item_id: String) -> int:
	return int(_items.get(item_id.strip_edges().to_lower(), 0))

func get_snapshot() -> Dictionary:
	return _items.duplicate(true)

func capture_state() -> Dictionary:
	return {"items": get_snapshot()}

func restore_state(state: Dictionary) -> bool:
	var raw: Variant = state.get("items", null)
	if not raw is Dictionary:
		return false
	var restored: Dictionary = {}
	for key in raw.keys():
		var item_id := String(key).strip_edges().to_lower()
		var quantity: Variant = raw[key]
		if item_id.is_empty() or not (quantity is int) or int(quantity) < 0:
			return false
		if int(quantity) > 0:
			restored[item_id] = int(quantity)
	_items = restored
	inventory_changed.emit(get_snapshot())
	return true

func clear() -> void:
	_items.clear()
	inventory_changed.emit(get_snapshot())
