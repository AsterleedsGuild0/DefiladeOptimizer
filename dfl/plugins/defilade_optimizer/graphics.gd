extends RefCounted

var arena: Node
var viewport: Viewport
var extreme := false
var changes := []
var far_changes := []
var preview: SubViewport

# Never undo a later change made by the game or another plugin.
func _set_for(list: Array, target: Object, key: StringName, value: Variant) -> void:
	var before = target.get(key)
	if before == value:
		return
	target.set(key, value)
	list.append([target, key, before, target.get(key)])

func _restore(list: Array, budget := 2147483647) -> void:
	for i in mini(list.size(), budget):
		var entry = list.pop_back()
		if is_instance_valid(entry[0]) and entry[0].get(entry[1]) == entry[3]:
			entry[0].set(entry[1], entry[2])

func begin(game, aggressive: bool) -> void:
	if arena == game.arena:
		return
	stop()
	arena = game.arena
	arena.tree_exiting.connect(stop, CONNECT_ONE_SHOT)
	viewport = game.get_viewport()
	extreme = aggressive
	_set_for(changes, viewport, &"mesh_lod_threshold", maxf(viewport.mesh_lod_threshold, 3.0 if extreme else 1.0))
	if viewport.screen_space_aa != Viewport.SCREEN_SPACE_AA_DISABLED or extreme:
		_set_for(changes, viewport, &"msaa_3d", Viewport.MSAA_DISABLED)
	for effect in [game.bokeh, game.turn_blur]:
		if effect is CanvasItem or effect is CanvasLayer:
			_set_for(changes, effect, &"visible", false)
	var env := viewport.world_3d.environment
	if extreme and env != null:
		for key in [&"glow_enabled", &"ssao_enabled", &"ssil_enabled", &"ssr_enabled", &"sdfgi_enabled"]:
			_set_for(changes, env, key, false)
	# Battle effects are pooled. Inspect them once, never walk the tree per frame.
	for node in game.find_children("*", "GPUParticles3D", true, false):
		var source := String(node.get_parent().name).rstrip("0123456789")
		if source in ["Explosions", "BlastSmoke", "TreeBlast", "Snowfall"]:
			_set_for(changes, node, &"cast_shadow", GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
			if extreme and source != "BlastSmoke":
				_set_for(changes, node, &"amount_ratio", minf(node.amount_ratio, 0.4))
	for lamp in game.find_children("*", "OmniLight3D", true, false):
		if lamp.get_parent().name in [&"MuzzleLights", &"Explosions"]:
			_set_for(changes, lamp, &"shadow_enabled", false)
	if extreme:
		for node in game.find_children("*", "MultiMeshInstance3D", true, false):
			var label := String(node.name).to_lower()
			if label.begins_with("grass") or label.begins_with("farplanting_grass_") or label == "fragmentshadows":
				_set_for(changes, node, &"visible", false)

func distant(man: Node) -> void:
	if not extreme:
		return
	var body := man.find_child("Body", true, false) as MeshInstance3D
	if body != null:
		_set_for(far_changes, body, &"cast_shadow", GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)

# Draw only shared mesh resources, never duplicate unit scripts or move the live camera.
func warm(mesh: Mesh, material: Material) -> void:
	if preview == null:
		preview = SubViewport.new()
		preview.size = Vector2i(32, 32)
		preview.own_world_3d = true
		preview.msaa_3d = viewport.msaa_3d
		preview.render_target_update_mode = SubViewport.UPDATE_ONCE
		preview.add_child(Camera3D.new())
		arena.add_child(preview)
		RenderingServer.frame_post_draw.connect(_finish_warm, CONNECT_ONE_SHOT)
	var sample := MeshInstance3D.new()
	sample.mesh = mesh
	sample.material_override = material
	sample.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var bounds := mesh.get_aabb()
	sample.position = Vector3(0, 0, -maxf(1.0, bounds.size.length())) - bounds.get_center()
	preview.add_child(sample)

func _finish_warm() -> void:
	if is_instance_valid(preview):
		preview.queue_free()
	preview = null

func near(budget := 2147483647) -> void:
	_restore(far_changes, budget)

func stop() -> void:
	if RenderingServer.frame_post_draw.is_connected(_finish_warm):
		RenderingServer.frame_post_draw.disconnect(_finish_warm)
	_finish_warm()
	if is_instance_valid(arena) and arena.tree_exiting.is_connected(stop):
		arena.tree_exiting.disconnect(stop)
	arena = null
	near()
	_restore(changes)
