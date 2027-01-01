extends Node

const ID := "defilade_optimizer"
const DETAIL_PARTS := [^"TripodFootL", ^"TripodFootR", ^"TripodFootF", ^"TripodHead",
	^"PKM/Cover_steel", ^"PKM/Box/Box_brass"]
const SUPPORTS := [^"TripodLegL", ^"TripodLegR", ^"TripodLegF", ^"TripodPost"]
const SCAN_BATCH := 12
var crew
var lobby_ui := false
var distant_view := false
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
var warm_cursor := 0
var warmed_body := false
var game
var net
var soldier
var hull
var arena: Node
var elapsed := 0.0
var settings
var graphics
var far_photo
var paced_photo
var mid_photo
var paced_mid
var world_photo
var world_prefetch := false
var next_prefetch := 0
var warm_stage := 0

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

# Probe after DFL has installed overrides. Loading game scripts in early() breaks them.
func _script(core, path: String, fields: Array, methods := {}) -> Script:
	var script := load(path) as Script if ResourceLoader.exists(path) else null
	if script == null or not script.can_instantiate():
		core.say(ID, "Skipping unavailable script: " + path)
		return null
	for field in fields:
		if not field in script:
			core.say(ID, "Missing %s: %s" % [path, field])
			return null
	if not methods.is_empty():
		var missing := methods.duplicate()
		for method in script.get_script_method_list():
			var count: int = missing.get(method.name, -1)
			if count <= method.args.size() and count >= method.args.size() - method.default_args.size():
				missing.erase(method.name)
		if not missing.is_empty():
			core.say(ID, "Incompatible %s: %s" % [path, missing.keys()])
			return null
	return script

func start(core) -> void:
	set_process(false)
	game = get_node_or_null("/root/Main")
	if game == null:
		core.say(ID, "Missing Main; inactive")
		return
	var folder: String = core.dir_of(ID)
	settings = load(folder.path_join("settings.gd")).new()
	net = _script(core, "res://scripts/core/net.gd", ["role"], {"puppet": 0})
	var roles = net.get_script_constant_map().get("Role") if net != null else null
	var battle: bool = "arena" in game and "tester_menu" in game and "_menu_backdrop" in game
	if core._in_window and Engine.has_singleton("Steam"):
		var api = Engine.get_singleton("Steam")
		settings.bandwidth_available = api.has_method("setConnectionConfigValueInt32") and api.has_method("getConnectionRealTimeStatus")
	if settings.diagnostics or settings.bandwidth_available:
		if battle and roles is Dictionary and roles.has("OFF") and "session" in net and "net_game" in game and game.has_method("camera_zoom"):
			var monitor = load(folder.path_join("network.gd")).new()
			add_child(monitor)
			monitor.setup(game, net, core._in_window, core)
		else:
			settings.bandwidth_available = false
			core.say(ID, "Network features disabled: missing game or network interface")
	crew = _script(core, "res://scripts/core/hull_crew.gd", ["on", "here", "mp_on"])
	if not core._in_window:
		var solo = _script(core, "res://scripts/core/solo_split.gd", ["is_child"])
		if solo == null:
			return
		if solo.is_child:
			if settings.basic and OS.get_processor_count() >= 4 and _enable_hull():
				core.say(ID, "SoloSplit vehicle workers enabled")
			return
	settings.workers_available = crew != null and battle and roles is Dictionary and roles.has("HOST") and OS.get_processor_count() >= 4
	process_mode = Node.PROCESS_MODE_ALWAYS
	if not core._in_window or DisplayServer.get_name() == "headless":
		set_process(settings.workers_available and settings.host_vehicle_workers)
		return
	lobby_ui = "tester_menu" in game
	if not lobby_ui:
		core.say(ID, "Lobby controls disabled: missing tester_menu")
	if not battle or not "bokeh" in game or not "turn_blur" in game:
		core.say(ID, "Graphics disabled: incompatible scene interface")
		set_process(lobby_ui or settings.workers_available)
		return
	graphics = load(folder.path_join("graphics.gd")).new()
	far_photo = _script(core, "res://scripts/core/far_photo.gd", ["on", "photo", "_boxes"],
		{"renderer_ok": 0, "_begin": 1, "_mark": 3, "_moves": 1, "_under_still": 3, "_live_bits": 0,
			"_let_go": 0, "_walk_some": 1, "_give_back_some": 1, "release": 1})
	if far_photo != null:
		paced_photo = load(folder.path_join("far_photo.gd"))
		if paced_photo == null or not paced_photo.can_instantiate():
			core.say(ID, "Far photography disabled: incompatible renderer")
			paced_photo = null
	mid_photo = _script(core, "res://scripts/core/mid_photo.gd", ["on", "photo", "warming"],
		{"renderer_ok": 0, "_shoot": 0, "release": 1})
	if mid_photo != null:
		paced_mid = load(folder.path_join("mid_photo.gd"))
	world_photo = _script(core, "res://scripts/core/world_photo.gd", ["photo", "warming", "early", "OWED_MS", "EARLY_MS"])
	soldier = _script(core, "res://scripts/units/soldier.gd", ["lab_pose_every"])
	distant_view = net != null and soldier != null and "soldiers" in game and game.has_method("camera_zoom")
	if distant_view:
		window_tick = _script(core, "res://scripts/core/window_tick.gd", ["hold"])
	else:
		core.say(ID, "Distant units disabled: incompatible camera, soldier or network interface")
	set_process(true)

func _enable_hull() -> bool:
	if crew == null or not crew.on or crew.here or crew.mp_on:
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
	if (warm_stage < 2 or world_prefetch) and graphics != null and graphics.extreme and is_instance_valid(graphics.arena) and graphics.arena == game.arena:
		if warm_stage < 2:
			_warm_map()
		if world_prefetch:
			_prefetch_world(delta)
	if arena == null and graphics != null and graphics.arena != null:
		if not supports.is_empty() or not hidden_parts.is_empty() or not graphics.far_changes.is_empty():
			_restore_batch(SCAN_BATCH)
		elif distant_view and (support_mesh == null or not warmed_body):
			_warm_units()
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
	if hull != null or (settings.host_vehicle_workers and settings.workers_available):
		_sync_host_workers()
	if lobby_ui and game.tester_menu != null:
		settings.watch(game.tester_menu)
	if graphics == null:
		return
	if not settings.basic or not is_instance_valid(game.arena) or game.tester_menu != null or game._menu_backdrop:
		_stop_view()
		graphics.stop()
		return
	if graphics.arena != game.arena:
		_stop_view()
		graphics.begin(game, settings.extreme)
		game.arena.tree_exiting.connect(_stop_view, CONNECT_ONE_SHOT)
		# Install before FarWarm starts. Never take over a running photograph.
		if settings.extreme:
			world_prefetch = world_photo != null and world_photo.early
			if paced_photo != null and far_photo.on and far_photo.renderer_ok() and far_photo.photo == null:
				far_photo.photo = paced_photo.new(game)
			if paced_mid != null and paced_mid.can_instantiate() and mid_photo.on and mid_photo.renderer_ok() and mid_photo.photo == null:
				mid_photo.photo = paced_mid.new(game)
	if not distant_view or not net.puppet():
		_restore_view()
		return
	# Separate entry and exit thresholds avoid flicker while scrolling.
	if arena != null:
		if game.camera_zoom() < 95.0 or game.soldiers.size() < 80:
			_restore_view()
		else:
			if cursor >= game.soldiers.size():
				cursor = 0
		return
	if game.soldiers.size() < 120 or game.camera_zoom() < 115.0:
		return
	if not supports.is_empty() or not hidden_parts.is_empty() or not graphics.far_changes.is_empty():
		return
	arena = game.arena
	if soldier.lab_pose_every == 1:
		soldier.lab_pose_every = 2
		reduced_pose = true
	# Match snapshot cadence on the viewing window only. Leave forced rates alone.
	if window_tick != null and window_tick.hold == 0 and Engine.physics_ticks_per_second == 30:
		window_tick.hold = 20
		held_tick = true

# WorldPhoto creates its own atlas before the arena is settled. Advance only
# its background deadline: the game still owns visible tiles, damage and copies.
func _prefetch_world(delta: float) -> void:
	var now := Time.get_ticks_msec()
	if now < next_prefetch or world_photo.warming:
		return
	var p = world_photo.photo
	var loading: bool = game.has_node(^"Loading")
	if p == null:
		world_prefetch = loading
		return
	if not "_low_ms" in p or not "_left" in p or not "_laid" in p or not "arena" in p:
		world_prefetch = false
		return
	if p.arena != graphics.arena or not p._laid:
		return
	if p._left <= 0:
		print("[defilade_optimizer] world map ready, loading=", loading)
		world_prefetch = false
		return
	if not loading and delta > 0.0167:
		return
	if next_prefetch == 0:
		print("[defilade_optimizer] world map prefetch: ", p._left, " tiles left")
	p._low_ms = mini(p._low_ms, now - maxi(world_photo.OWED_MS, world_photo.EARLY_MS) - 1)
	next_prefetch = now + (1 if loading else 50)

# FarPhoto is disabled at dawn and on WorldPhoto maps. Follow the loading camera
# instead, drawing the live layers with the arena's actual lighting at both scales.
func _warm_map() -> void:
	var card := game.get_node_or_null(^"Loading") as CanvasLayer
	if card == null or not card.visible or card.is_queued_for_deletion():
		warm_stage = 2
		return
	var vp := game.get_viewport() as Viewport
	var cam := vp.get_camera_3d()
	if cam == null or cam.projection != Camera3D.PROJECTION_ORTHOGONAL or not game.has_method("zoom_max"):
		return
	var span: float = game.zoom_max()
	if span < 300.0 or cam.size < minf(200.0, span * 0.5):
		return
	var view := SubViewport.new()
	view.size = Vector2i(512, 320)
	view.msaa_3d = vp.msaa_3d
	view.mesh_lod_threshold = vp.mesh_lod_threshold
	view.render_target_update_mode = SubViewport.UPDATE_ONCE
	view.gui_disable_input = true
	var wide := Camera3D.new()
	wide.projection = Camera3D.PROJECTION_ORTHOGONAL
	wide.size = span * (0.5 if warm_stage == 0 else 1.0)
	wide.cull_mask = cam.cull_mask
	wide.environment = cam.environment
	wide.far = span * 4.0
	var basis := cam.global_basis.orthonormalized()
	wide.transform = Transform3D(basis, game.arena.global_position + basis.z * (span * 2.0))
	view.add_child(wide)
	game.add_child(view)
	RenderingServer.frame_post_draw.connect(view.queue_free, CONNECT_ONE_SHOT)
	warm_stage += 1
	print("[defilade_optimizer] live map warm: ", wide.size)

func _warm_units() -> void:
	if not net.puppet():
		return
	for i in mini(2, game.soldiers.size() - warm_cursor):
		var man = game.soldiers[warm_cursor]
		warm_cursor += 1
		if not is_instance_valid(man) or man.dead:
			continue
		if not warmed_body:
			var body := man.find_child("Body", true, false) as MeshInstance3D
			if body != null and body.mesh != null and body.mesh.get_surface_count() > 0:
				graphics.warm(body.mesh, body.get_active_material(0))
				warmed_body = true
		if support_mesh == null:
			var rifle = man.find_child("Rifle", true, false)
			if rifle != null and rifle.has_node(^"TripodHead"):
				_batch_supports(rifle, true)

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
			_hide_detail(rifle.get_node_or_null(path))
		if graphics.extreme:
			_hide_detail(rifle.get_node_or_null(^"PKM/Box/Box_olive"))
		_batch_supports(rifle)

func _hide_detail(part: Node) -> void:
	if part is MeshInstance3D and part.visible:
		part.hide()
		hidden_parts.append(part)

# Bake in rifle space, never in world space. The skeleton and the game's
# interpolation still move the entire assembly as one object.
func _batch_supports(rifle: Node3D, warm_only := false) -> void:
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
	if warm_only:
		graphics.warm(support_mesh, material)
		return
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
	arena = null
	if reduced_pose and soldier.lab_pose_every == 2:
		soldier.lab_pose_every = 1
	reduced_pose = false
	if held_tick and window_tick.hold == 20:
		window_tick.hold = 0
	held_tick = false
	scanned.clear()
	cursor = 0

func _restore_batch(budget: int) -> void:
	graphics.near(budget)
	for i in mini(hidden_parts.size(), budget * (DETAIL_PARTS.size() + 1)):
		var part = hidden_parts.pop_back()
		if is_instance_valid(part):
			part.show()
	for i in mini(supports.size(), budget):
		var combined = supports.pop_back()
		if is_instance_valid(combined):
			combined.release()

func _stop_view() -> void:
	warm_stage = 0
	if paced_mid != null and mid_photo.photo != null and mid_photo.photo.get_script() == paced_mid:
		mid_photo.photo.release(true)
		mid_photo.photo = null
	world_prefetch = false
	next_prefetch = 0
	if paced_photo != null and far_photo.photo != null and far_photo.photo.get_script() == paced_photo:
		far_photo.photo.release(true)
		far_photo.photo = null
		far_photo._boxes.clear()
	if is_instance_valid(graphics.arena) and graphics.arena.tree_exiting.is_connected(_stop_view):
		graphics.arena.tree_exiting.disconnect(_stop_view)
	_restore_view()
	_restore_batch(2147483647)
	support_shapes.clear()
	support_transforms.clear()
	support_mesh = null
	warm_cursor = 0
	warmed_body = false

func _exit_tree() -> void:
	if graphics != null:
		_stop_view()
		graphics.stop()
	_release_hull()
