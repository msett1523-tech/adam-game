extends SceneTree
## Boots the actual game scene and exercises the visible plant-patch editing path.

var failures := 0

func _init() -> void:
	call_deferred("_run")

func _check(value: bool, label: String) -> void:
	if value:
		print("PASS: " + label)
	else:
		failures += 1
		push_error("FAIL: " + label)

func _run() -> void:
	var packed: PackedScene = load("res://scenes/main.tscn")
	_check(packed != null, "Main scene loads")
	if packed == null:
		quit(1)
		return
	var main := packed.instantiate()
	var animals := main.get_node_or_null("AnimalSystem")
	if animals:
		animals.visible = false
		animals.process_mode = Node.PROCESS_MODE_DISABLED
	root.add_child(main)
	current_scene = main
	await process_frame
	var editor: Node = main.get_node_or_null("PlantPatchRuntime")
	var hud: Node = main.get_node_or_null("HUD")
	_check(editor != null and hud != null, "Live plant editor and HUD are part of the main scene")
	if editor == null:
		main.queue_free()
		await process_frame
		quit(1)
		return
	_check(editor.has_method("create_patch") and editor.has_method("duplicate_selected"), "Runtime exposes group editing actions")
	var created: Dictionary = editor.call("create_patch")
	_check(bool(created.get("ok", false)), "NEW CLUSTER creates a valid 10-plant patch (%s)" % String(created.get("error_code", &"")))
	_check(int(editor.call("get_selected_count")) == 10, "New cluster is selected as a complete group")
	var visuals := 0
	for species_id in ["canopy_tree", "fruit_tree", "tropical_bush", "wild_flower", "grass_clump"]:
		var node: MultiMeshInstance3D = editor.get_node_or_null("Editable_" + species_id)
		if node and node.multimesh:
			visuals += node.multimesh.instance_count
	_check(visuals == 10, "Created registry records appear in live MultiMesh visuals")
	_check(bool(editor.call("copy_selected")), "COPY stores the selected cluster layout")
	var pasted: Dictionary = editor.call("paste_selected")
	_check(bool(pasted.get("ok", false)) and int(editor.call("get_selected_count")) == 10, "PASTE creates and selects a second cluster")
	var rotated: Dictionary = editor.call("rotate_selected")
	_check(bool(rotated.get("ok", false)), "ROTATE edits the selected cluster")
	var moved: Dictionary = editor.call("move_selected")
	_check(bool(moved.get("ok", false)), "MOVE edits the selected cluster")
	var deleted: Dictionary = editor.call("delete_selected")
	_check(bool(deleted.get("ok", false)) and int(editor.call("get_selected_count")) == 0, "DELETE removes the selected cluster as a group")
	main.queue_free()
	current_scene = null
	await process_frame
	if failures == 0:
		print("ALL MAIN SCENE PLANT EDITOR CHECKS PASSED.")
		quit(0)
	else:
		push_error("Main scene plant editor validation failed: %d" % failures)
		quit(1)
