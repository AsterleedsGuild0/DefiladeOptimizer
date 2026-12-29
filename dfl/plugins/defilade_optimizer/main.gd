extends Node

const ID := "defilade_optimizer"
const DETAIL_PARTS := [^"TripodFootL", ^"TripodFootR", ^"TripodFootF", ^"TripodHead",
	^"PKM/Cover_steel", ^"PKM/Box/Box_brass"]
const SUPPORTS := [^"TripodLegL", ^"TripodLegR", ^"TripodLegF", ^"TripodPost"]
const SCAN_BATCH := 12
var window_tick
var held_tick := false
var reduced_pose := false
var hidden_parts: Array[MeshInstance3D] = []
var scanned := {}
var support_mesh: ArrayMesh
var support_transforms: Array[Transform3D] = []
var support_shapes: Array[Mesh] = []
var supports: Array[Support] = []
var cursor := 0
var game
var net
var soldier
var hull
var arena: Node
var elapsed := 0.0
var settings
var graphics

class Support extends MeshInstance3D:
	var originals: Array[MeshInstance3D] = []

	func matches(transforms: Array[Transform3D]) -> bool:
		for i in originals.size():
			var part := originals[i]
			if not is_instance_valid(part) or part.visible or not part.transform.is_equal_approx(transforms[i]):
				return false
		return true

	func release() -> void:
		for part in originals:
			if is_instance_valid(part):
				part.show()
		hide()
		queue_free()

func needs_match(_lobby) -> bool:
	return false

func start(core) -> void:
	set_process(false)
	var stamp = load("res://scripts/core/build_stamp.gd")
	if stamp == null or stamp.get_script_constant_map().get("VERSION") != "0.1.281":
		core.say(ID, "Unsupported game version; inactive")
		return
	var folder: String = core.dir_of(ID)
	settings = load(folder.path_join("settings.gd")).new()
	game = get_node("/root/Main")
	net = load("res://scripts/core/net.gd")
	if settings.diagnostics:
		var monitor = load(folder.path_join("network.gd")).new()
		add_child(monitor)
		monitor.setup(game, net, core._in_window)
	if not core._in_window and load("res://scripts/core/solo_split.gd").is_child:
		if settings.basic and OS.get_processor_count() >= 4 and _enable_hull():
			core.say(ID, "SoloSplit vehicle workers enabled")
		return
	process_mode = Node.PROCESS_MODE_ALWAYS
	if not core._in_window or DisplayServer.get_name() == "headless":
		set_process(settings.host_vehicle_workers and OS.get_processor_count() >= 4)
		return
	graphics = load(folder.path_join("graphics.gd")).new()
	window_tick = load("res://scripts/core/window_tick.gd")
	soldier = load("res://scripts/units/soldier.gd")
	set_process(true)

func _enable_hull() -> bool:
	var crew = load("res://scripts/core/hull_crew.gd")
	if not crew.on or crew.here or crew.mp_on:
		return false
	hull = crew
	hull.mp_on = true
	return true

func _release_hull() -> void:
	if hull != null:
		hull.mp_on = false
		hull = null

func _sync_host_workers() -> void:
	if not settings.host_vehicle_workers or not is_instance_valid(game.arena) or game.tester_menu != null or game._menu_backdrop or net.role != net.Role.HOST:
		_release_hull()
	elif hull == null and _enable_hull() and not game.arena.tree_exiting.is_connected(_release_hull):
		game.arena.tree_exiting.connect(_release_hull, CONNECT_ONE_SHOT)

func _process(delta: float) -> void:
	if arena != null:
		if cursor < game.soldiers.size():
			_scan_batch()
		# Tripods can unfold independently. Return those rigs to native animation.
		for i in range(supports.size() - 1, -1, -1):
			var support := supports[i]
			if is_instance_valid(support):
				if support.matches(support_transforms):
					continue
				support.release()
			supports[i] = supports.back()
			supports.pop_back()
	elapsed += delta
	if elapsed < 0.25:
		return
	elapsed = 0.0
	if hull != null or (settings.host_vehicle_workers and OS.get_processor_count() >= 4):
		_sync_host_workers()
	if graphics == null:
		return
	if game.tester_menu != null:
		settings.watch(game.tester_menu)
	if not settings.basic or not is_instance_valid(game.arena) or game.tester_menu != null or game._menu_backdrop:
		_restore_view()
		graphics.stop()
		return
	graphics.begin(game, settings.extreme)
	if not net.puppet():
		_restore_view()
		return
	# Separate entry and exit thresholds avoid flicker while scrolling.
	if arena != null:
		if game.camera_zoom() < 95.0 or game.soldiers.size() < 80:
			_restore_view()
		else:
			graphics.adapt()
			if cursor >= game.soldiers.size():
				cursor = 0
		return
	if game.soldiers.size() < 120 or game.camera_zoom() < 115.0:
		return
	arena = game.arena
	arena.tree_exiting.connect(_restore_view, CONNECT_ONE_SHOT)
	if soldier.lab_pose_every == 1:
		soldier.lab_pose_every = 2
		reduced_pose = true
	# Match snapshot cadence on the viewing window only. Leave forced rates alone.
	if window_tick.hold == 0 and Engine.physics_ticks_per_second == 30:
		window_tick.hold = 20
		held_tick = true

func _scan_batch() -> void:
	# Spread skeleton searches across frames; respawns get new instance IDs.
	var end := mini(cursor + SCAN_BATCH, game.soldiers.size())
	while cursor < end:
		var man = game.soldiers[cursor]
		cursor += 1
		if not is_instance_valid(man) or man.dead:
			continue
		var id: int = man.get_instance_id()
		if scanned.has(id):
			continue
		scanned[id] = true
		graphics.distant(man)
		var rifle = man.find_child("Rifle", true, false)
		if rifle == null or not rifle.has_node(^"TripodHead"):
			continue
		for path in DETAIL_PARTS:
			var part = rifle.get_node_or_null(path)
			if part is MeshInstance3D and part.visible:
				part.hide()
				hidden_parts.append(part)
		_batch_supports(rifle)

# Bake in rifle space, never in world space. The skeleton and the game's
# interpolation still move the entire assembly as one object.
func _batch_supports(rifle: Node3D) -> void:
	var parts: Array[MeshInstance3D] = []
	var material: StandardMaterial3D
	for i in SUPPORTS.size():
		var part := rifle.get_node_or_null(SUPPORTS[i]) as MeshInstance3D
		if part == null or not part.visible or not part.mesh is CylinderMesh:
			return
		if part.layers != 1 or part.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
			return
		if part.material_overlay != null or part.transparency != 0.0:
			return
		if i == 0:
			material = part.get_active_material(0) as StandardMaterial3D
		if material == null or part.get_active_material(0) != material:
			return
		if support_mesh != null and (support_shapes[i] != part.mesh or not support_transforms[i].is_equal_approx(part.transform)):
			return
		parts.append(part)
	if support_mesh == null:
		var surface := SurfaceTool.new()
		surface.begin(Mesh.PRIMITIVE_TRIANGLES)
		for part in parts:
			support_shapes.append(part.mesh)
			support_transforms.append(part.transform)
			# The distant supports are only a few pixels across.
			var shape := part.mesh.duplicate() as CylinderMesh
			shape.radial_segments = 6
			shape.rings = 0
			surface.append_from(shape, 0, part.transform)
		support_mesh = surface.commit()
	var combined := Support.new()
	combined.originals = parts
	combined.mesh = support_mesh
	combined.material_override = material
	combined.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	rifle.add_child(combined)
	supports.append(combined)
	for part in parts:
		part.hide()

func _restore_view() -> void:
	if arena == null:
		return
	if arena.tree_exiting.is_connected(_restore_view):
		arena.tree_exiting.disconnect(_restore_view)
	arena = null
	graphics.near()
	if reduced_pose and soldier.lab_pose_every == 2:
		soldier.lab_pose_every = 1
	reduced_pose = false
	if held_tick and window_tick.hold == 20:
		window_tick.hold = 0
	held_tick = false
	for part in hidden_parts:
		if is_instance_valid(part):
			part.show()
	for combined in supports:
		if is_instance_valid(combined):
			combined.release()
	supports.clear()
	support_shapes.clear()
	support_transforms.clear()
	support_mesh = null
	hidden_parts.clear()
	scanned.clear()
	cursor = 0

func _exit_tree() -> void:
	_restore_view()
	if graphics != null:
		graphics.stop()
	_release_hull()
