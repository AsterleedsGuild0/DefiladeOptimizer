extends RefCounted

const PATH := "user://defilade_optimizer.cfg"
const GROUP := "DefiladeOptimizerOptions"
var basic := true
var extreme := false
var diagnostics := true
var page
var config := ConfigFile.new()

func _init() -> void:
	if config.load(PATH) == OK:
		basic = config.get_value("graphics", "basic", true) == true
		extreme = basic and config.get_value("graphics", "extreme", false) == true
		diagnostics = config.get_value("network", "diagnostics", true) == true
	elif not FileAccess.file_exists(PATH):
		_save()

func _save() -> void:
	config.set_value("graphics", "basic", basic)
	config.set_value("graphics", "extreme", extreme)
	config.set_value("network", "diagnostics", diagnostics)
	if config.save(PATH) != OK:
		push_warning("Defilade Optimizer: cannot save " + PATH)

func watch(menu) -> void:
	var current = menu._lobby_page
	if not is_instance_valid(current) or current == page:
		return
	if is_instance_valid(page):
		page.rebuilt.disconnect(_attach)
	page = current
	page.rebuilt.connect(_attach, CONNECT_DEFERRED)
	_attach()

func _attach() -> void:
	if not is_instance_valid(page) or not page.lobby.in_lobby():
		return
	var column = page._match_rows
	if not is_instance_valid(column) or not page.is_ancestor_of(column) or column.is_queued_for_deletion():
		column = page._body
	if not is_instance_valid(column) or column.has_node(GROUP):
		return
	var box := VBoxContainer.new()
	box.name = GROUP
	box.add_theme_constant_override("separation", 2)
	column.add_child(box)
	_rows(box)

func _rows(box: VBoxContainer) -> void:
	var zh := OS.get_locale_language() == "zh" or TranslationServer.get_locale().begins_with("zh")
	var names := ["基础性能优化（本机）", "极致性能模式（本机）"] if zh else ["Basic (local)", "Extreme (local)"]
	var values := ["关", "开"] if zh else ["OFF", "ON"]
	for i in 2:
		var active := basic if i == 0 else extreme
		var row: Button = page.make_option.call(box, names[i], values[int(active)], _toggle.bind(box, i))
		row.name = "Basic" if i == 0 else "Extreme"

func _toggle(box: VBoxContainer, index: int) -> void:
	if index == 0:
		basic = not basic
		extreme = basic and extreme
	else:
		extreme = not extreme
		basic = basic or extreme
	_save()
	var focus: bool = box.get_child(index).has_focus()
	for row in box.get_children():
		box.remove_child(row)
		row.queue_free()
	_rows(box)
	if focus:
		box.get_child(index).grab_focus()
