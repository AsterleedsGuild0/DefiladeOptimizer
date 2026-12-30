extends RefCounted

const PATH := "user://defilade_optimizer.cfg"
const GROUP := "DefiladeOptimizerOptions"
var basic := true
var extreme := false
var diagnostics := true
var host_vehicle_workers := false
var workers_available := false
var door: LineEdit
var page
var config := ConfigFile.new()

func _init() -> void:
	if config.load(PATH) == OK:
		basic = config.get_value("graphics", "basic", true) == true
		extreme = basic and config.get_value("graphics", "extreme", false) == true
		diagnostics = config.get_value("network", "diagnostics", true) == true
		host_vehicle_workers = config.get_value("experimental", "host_vehicle_workers", false) == true
	elif not FileAccess.file_exists(PATH):
		_save()

func _save() -> void:
	config.set_value("graphics", "basic", basic)
	config.set_value("graphics", "extreme", extreme)
	config.set_value("network", "diagnostics", diagnostics)
	config.set_value("experimental", "host_vehicle_workers", host_vehicle_workers)
	if config.save(PATH) != OK:
		push_warning("Defilade Optimizer: cannot save " + PATH)

func watch(menu) -> void:
	var current = menu.get("_lobby_page")
	if not is_instance_valid(current) or current == page:
		return
	if is_instance_valid(page) and page.has_signal("rebuilt") and page.rebuilt.is_connected(_attach):
		page.rebuilt.disconnect(_attach)
	if is_instance_valid(door):
		door.text_submitted.disconnect(_consume_password_submit)
	door = null
	page = current
	var lobby = page.get("lobby")
	if not is_instance_valid(lobby) or not lobby.has_method("i_am_owner"):
		push_warning("Defilade Optimizer: incompatible lobby; controls and password fix disabled")
		return
	door = page.get("_door_edit") as LineEdit
	if door != null:
		door.text_submitted.connect(_consume_password_submit)
	else:
		push_warning("Defilade Optimizer: password field unavailable; password fix disabled")
	if not page.has_signal("rebuilt") or not lobby.has_method("in_lobby") or not page.get("make_option") is Callable:
		push_warning("Defilade Optimizer: lobby controls unavailable")
		return
	page.rebuilt.connect(_attach, CONNECT_DEFERRED)
	_attach()

func _consume_password_submit(_text: String) -> void:
	# Native submission detaches the field before the menu handles the same Enter.
	if page.lobby.i_am_owner():
		page.get_viewport().set_input_as_handled()

func _attach() -> void:
	if not is_instance_valid(page) or not page.lobby.in_lobby():
		return
	var column = page.get("_match_rows") as Container
	if not is_instance_valid(column) or not page.is_ancestor_of(column) or column.is_queued_for_deletion():
		column = page.get("_body") as Container
	if not is_instance_valid(column) or column.has_node(GROUP):
		return
	var box := VBoxContainer.new()
	box.name = GROUP
	box.add_theme_constant_override("separation", 2)
	column.add_child(box)
	_rows(box)

func _rows(box: VBoxContainer) -> void:
	var zh := OS.get_locale_language() == "zh" or TranslationServer.get_locale().begins_with("zh")
	var values := ["关", "开"] if zh else ["OFF", "ON"]
	var options := [
		["Basic", "基础性能优化（本机）" if zh else "Basic (local)", basic],
		["Extreme", "极致性能模式（本机）" if zh else "Extreme (local)", extreme],
	]
	if workers_available and page.lobby.i_am_owner():
		options.append(["HostVehicles", "房主载具并行（实验）" if zh else "Host vehicle workers (beta)", host_vehicle_workers])
	for i in options.size():
		var option = options[i]
		var row: Button = page.make_option.call(box, option[1], values[int(option[2])], _toggle.bind(box, i))
		row.name = option[0]

func _toggle(box: VBoxContainer, index: int) -> void:
	if index == 0:
		basic = not basic
		extreme = basic and extreme
	elif index == 1:
		extreme = not extreme
		basic = basic or extreme
	elif page.lobby.i_am_owner():
		host_vehicle_workers = not host_vehicle_workers
	else:
		return
	_save()
	var focus: bool = box.get_child(index).has_focus()
	for row in box.get_children():
		box.remove_child(row)
		row.queue_free()
	_rows(box)
	if focus:
		box.get_child(index).grab_focus()
