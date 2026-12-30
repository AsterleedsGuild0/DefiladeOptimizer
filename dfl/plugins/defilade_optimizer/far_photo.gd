extends "res://scripts/core/far_photo.gd"

# Keep render targets, not their contents. Native release still unmarks the world,
# and the next _lay_out clears the atlas before photographing the current map.
const RETAIN_MS := 90000
const SLICE_US := 1200
var _primed := false
var _last_work_frame := -1
var _last_tile_frame := -1

func _init(g) -> void:
	super(g)

func _loading() -> bool:
	var card = game.get_node_or_null(^"Loading")
	return card is CanvasLayer and card.visible and not card.is_queued_for_deletion()

func _put_up() -> void:
	super._put_up()
	if _primed or not _loading():
		return
	_primed = true
	# The tile camera normally sees only static geometry. Render the live world
	# and the marked map together once, without moving the player's camera.
	var view := SubViewport.new()
	view.size = Vector2i(_tw, _th)
	view.msaa_3d = _vp.msaa_3d
	view.mesh_lod_threshold = _vp.mesh_lod_threshold
	view.render_target_update_mode = SubViewport.UPDATE_ONCE
	view.gui_disable_input = true
	var wide := Camera3D.new()
	wide.projection = Camera3D.PROJECTION_ORTHOGONAL
	wide.size = _whole
	wide.cull_mask = _live_bits() | LAYER
	wide.environment = game.camera.environment
	wide.far = _whole * 4.0
	wide.transform = Transform3D(_basis, _c + _basis.z * (_whole * 2.0))
	view.add_child(wide)
	game.add_child(view)
	RenderingServer.frame_post_draw.connect(view.queue_free, CONNECT_ONE_SHOT)
	print("[defilade_optimizer] warming live far view under Loading, zoom ", _whole)

func _let_go() -> void:
	var keep := state == State.ON and is_instance_valid(_vp)
	super._let_go()
	if keep:
		_off_since += RETAIN_MS - KEEP_MS

# Both idle work and the camera's fallback can ask for a slice in one frame.
# Negative budgets are synchronous teardown and must never be deferred.
func _slice(us: int) -> int:
	if us < 0 or _loading():
		return us
	var frame := Engine.get_process_frames()
	if frame == _last_work_frame:
		return 0
	_last_work_frame = frame
	return mini(us, SLICE_US)

func _walk_some(us: int) -> void:
	var budget := _slice(us)
	if budget != 0:
		super._walk_some(budget)

func _give_back_some(us: int) -> void:
	var budget := _slice(us)
	if budget != 0:
		super._give_back_some(budget)

func _shoot_step(take: bool) -> void:
	if take and state == State.SHOOT and not _loading():
		var frame := Engine.get_process_frames()
		# A copy-only frame drains the pending tile even when we skip a shot.
		if frame == _last_tile_frame + 1 and game.get_process_delta_time() > 0.0167:
			take = false
		else:
			_last_tile_frame = frame
	super._shoot_step(take)
