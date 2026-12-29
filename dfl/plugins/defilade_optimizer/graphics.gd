extends RefCounted

var arena: Node
var viewport: Viewport
var extreme := false
var changes := []
var far_changes := []
var original_scale := 0.0
var applied_scale := 0.0
var next_scale_check := 0

# Never undo a later change made by the game or another plugin.
func _set_for(list: Array, target: Object, key: StringName, value: Variant) -> void:
	var before = target.get(key)
	if before == value:
		return
	target.set(key, value)
	list.append([target, key, before, target.get(key)])

func _restore(list: Array) -> void:
	for entry in list:
		if is_instance_valid(entry[0]) and entry[0].get(entry[1]) == entry[3]:
			entry[0].set(entry[1], entry[2])
	list.clear()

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

func adapt() -> void:
	var now := Time.get_ticks_msec()
	if not extreme or now < next_scale_check or not viewport.get_window().has_focus():
		return
	next_scale_check = now + 2000
	var scale := viewport.scaling_3d_scale
	if applied_scale != scale:
		original_scale = scale
		applied_scale = 0.0
	var fps := Engine.get_frames_per_second()
	var target := scale
	if fps > 0 and fps < 55 and scale > 0.60:
		target = maxf(0.60, scale - 0.05)
	elif fps > 68 and applied_scale != 0.0:
		target = minf(original_scale, scale + 0.05)
	if target != scale:
		viewport.scaling_3d_scale = target
		applied_scale = viewport.scaling_3d_scale

func near() -> void:
	_restore(far_changes)
	if applied_scale != 0.0 and is_instance_valid(viewport) and viewport.scaling_3d_scale == applied_scale:
		viewport.scaling_3d_scale = original_scale
	applied_scale = 0.0

func stop() -> void:
	if is_instance_valid(arena) and arena.tree_exiting.is_connected(stop):
		arena.tree_exiting.disconnect(stop)
	arena = null
	near()
	_restore(changes)
