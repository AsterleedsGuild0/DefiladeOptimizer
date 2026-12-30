extends "res://scripts/core/far_photo.gd"

const RETAIN_MS := 90000
var _last_work_frame := -1
var _candidates: Array[VisualInstance3D] = []
var _strip_flags := PackedByteArray()
var _indices := {}
var _cached := false
var _recording := false
var _replaying := false
var _cursor := 0
var _supply: Node
var _effects: Node

func _init(g) -> void:
	super(g)
	g.get_tree().node_added.connect(_watch_addition)
	g.get_tree().node_removed.connect(_watch_removal)

# Keep a flat index, not baked visibility or transforms. During a replay native
# _take_added handles fresh nodes, including any swapped behind our cursor.
func _remember(n: VisualInstance3D, strip: bool) -> void:
	var id := n.get_instance_id()
	if _indices.has(id):
		return
	_indices[id] = _candidates.size()
	_candidates.append(n)
	_strip_flags.append(int(strip))

func _watch_addition(n: Node) -> void:
	if not (_cached or _recording) or not (n is GeometryInstance3D or n is Decal) or _moves(n):
		return
	var root := _under_still(n, _supply, _effects)
	if root == 1 or (root == 2 and n is Decal):
		_remember(n, true)

func _watch_removal(n: Node) -> void:
	if not n is VisualInstance3D:
		return
	var id := n.get_instance_id()
	var i: int = _indices.get(id, -1)
	if i < 0:
		return
	_indices.erase(id)
	var last := _candidates.size() - 1
	if i != last:
		var moved := _candidates[last]
		_candidates[i] = moved
		_strip_flags[i] = _strip_flags[last]
		_indices[moved.get_instance_id()] = i
		if _replaying and i < _cursor and last >= _cursor:
			_added.append(moved)
	_candidates.pop_back()
	_strip_flags.resize(last)

func _begin(b: Basis) -> void:
	super._begin(b)
	var supply := game.get("supply") as Node
	var effects := game.get("_fx") as Node
	_cached = _cached and supply == _supply and effects == _effects
	_supply = supply
	_effects = effects
	_replaying = _cached
	_recording = not _cached
	_cursor = 0
	if _recording:
		_candidates.clear()
		_strip_flags.clear()
		_indices.clear()

func _mark(n: VisualInstance3D, live: int, strip: bool) -> bool:
	if _recording:
		_remember(n, strip)
	return super._mark(n, live, strip)

func _let_go() -> void:
	_recording = false
	_replaying = false
	var keep := state == State.ON and is_instance_valid(_vp)
	super._let_go()
	if keep:
		_off_since += RETAIN_MS - KEEP_MS

# The native idle and fallback paths may request work in the same frame.
func _slice(us: int) -> int:
	if us < 0 or game.has_node(^"Loading"):
		return us
	var frame := Engine.get_process_frames()
	if frame == _last_work_frame:
		return 0
	_last_work_frame = frame
	return mini(us, 1800 if game.get_process_delta_time() > 0.033 else 2500)

func _walk_some(us: int) -> void:
	var budget := _slice(us)
	if budget == 0:
		return
	if not _replaying:
		super._walk_some(budget)
		if _walk.is_empty() and _recording:
			_recording = false
			_cached = true
		return
	# Keep the native root stack nonempty until all candidates have been processed.
	var start := Time.get_ticks_usec()
	var live := _live_bits()
	_idle_views = 0
	while _cursor < _candidates.size():
		var i := _cursor
		_cursor += 1
		var n := _candidates[i]
		if is_instance_valid(n) and n.is_inside_tree() and not _moves(n):
			super._mark(n, live, _strip_flags[i] != 0)
		if budget > 0 and (_cursor & 15) == 0 and Time.get_ticks_usec() - start >= budget:
			break
	walk_slices += 1
	walk_us += Time.get_ticks_usec() - start
	if _cursor >= _candidates.size():
		_walk.clear()
		_replaying = false
		print("[defilade_optimizer] far candidates reused: ", _cursor)

func _give_back_some(us: int) -> void:
	var budget := _slice(us)
	if budget != 0:
		super._give_back_some(budget)
