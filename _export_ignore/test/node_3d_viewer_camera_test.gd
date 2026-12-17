extends RefCounted

const Node3DViewer = preload("res://addons/_lib/resource_view/src/node_3d_viewer/node_3d_viewer.gd")

static var _checks: int
static var _failures: Array[String]


static func run_tests() -> Dictionary:
	_checks = 0
	_failures = []
	await _test_camera_panel_and_focus()
	var output: Array = ["ResourceView Node3DViewer camera: %d checks, %d failures" % [_checks, _failures.size()]]
	output.append_array(_failures)
	return {"result": _failures.size(), "output": output, "completed": true}


static func _test_camera_panel_and_focus() -> void:
	var scene_tree := Engine.get_main_loop() as SceneTree
	var line_edit := LineEdit.new()
	var viewer := Node3DViewer.new()
	scene_tree.root.add_child(line_edit)
	scene_tree.root.add_child(viewer)
	await _settle()

	# Avoid writing test values into the user's real config file.
	if viewer.camera_panel.settings_changed.is_connected(viewer._on_camera_settings_changed):
		viewer.camera_panel.settings_changed.disconnect(viewer._on_camera_settings_changed)

	# Loading legacy settings without fly_speed falls back to default 5.0.
	viewer.camera_panel.load_settings({"rot": 6.0, "zoom": 4.0, "pan": 3.0})
	_check("legacy settings default fly_speed to 5.0", is_equal_approx(viewer.controller.fly_speed, 5.0))
	_check("get_settings includes fly_speed", is_equal_approx(viewer.camera_panel.get_settings().get("fly_speed", -1.0), 5.0))

	# Loading explicit fly_speed updates controller and slider.
	viewer.camera_panel.load_settings({"rot": 5.0, "zoom": 5.0, "pan": 5.0, "fly_speed": 12.0})
	_check("explicit fly_speed applies to controller", is_equal_approx(viewer.controller.fly_speed, 12.0))
	_check("explicit fly_speed applies to slider", is_equal_approx(viewer.camera_panel.camera_fly_speed.get_value(), 12.0))

	# Right-clicking mouse_detector grabs focus away from LineEdit and enters freelook.
	line_edit.grab_focus()
	_check("line_edit starts focused", line_edit.has_focus())

	var emit_count := [0]
	viewer.camera_panel.settings_changed.connect(func(): emit_count[0] += 1)

	var rmb_down := InputEventMouseButton.new()
	rmb_down.button_index = MOUSE_BUTTON_RIGHT
	rmb_down.pressed = true
	viewer._on_mouse_detector_gui_input(rmb_down)
	_check("RMB on mouse_detector grabs focus", viewer.mouse_detector.has_focus() and not line_edit.has_focus())
	_check("RMB on mouse_detector enters freelook", viewer.controller.is_freelooking())

	# Wheel up while freelooking syncs slider live and defers settings_changed until RMB release.
	var wheel_up := InputEventMouseButton.new()
	wheel_up.button_index = MOUSE_BUTTON_WHEEL_UP
	wheel_up.pressed = true
	scene_tree.root.push_input(wheel_up)
	scene_tree.root.push_input(wheel_up)
	await _settle()
	_check("wheel during freelook updates slider live", viewer.camera_panel.camera_fly_speed.get_value() > 12.0)
	_check("settings_changed deferred while still freelooking", emit_count[0] == 0)

	# Typing W while freelooking does not go to line_edit.
	var w_key := InputEventKey.new()
	w_key.keycode = KEY_W
	w_key.physical_keycode = KEY_W
	w_key.unicode = "w".unicode_at(0)
	w_key.pressed = true
	scene_tree.root.push_input(w_key)
	await _settle()
	_check("W key during freelook never types into LineEdit", line_edit.text.is_empty())

	# Releasing RMB exits freelook and flushes settings_changed once.
	var rmb_up := InputEventMouseButton.new()
	rmb_up.button_index = MOUSE_BUTTON_RIGHT
	rmb_up.pressed = false
	scene_tree.root.push_input(rmb_up)
	await _settle()
	_check("RMB release exits freelook", not viewer.controller.is_freelooking())
	_check("settings_changed emitted once after freelook speed change", emit_count[0] == 1)

	viewer.free()
	line_edit.free()
	await _settle()


static func _settle() -> void:
	var scene_tree := Engine.get_main_loop() as SceneTree
	await scene_tree.process_frame
	await scene_tree.process_frame


static func _check(label: String, ok: bool) -> void:
	_checks += 1
	if not ok:
		_failures.append("FAIL: %s" % label)
