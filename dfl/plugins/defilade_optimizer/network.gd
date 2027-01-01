extends Node

# Application counters, before transport headers and retransmissions.
const SNAP := 16
const PERIOD := 5000
const SEND_RATE_MIN := 10
const SEND_RATE_MAX := 11
const TARGET_BPS := 1024 * 1024
var settings
var steam
var rates := {}
var pending := {}
var rate_session := 0
const FILE_LIMIT := 4 * 1024 * 1024
var game
var net
var split
var lab
var link
var path: String
var file: FileAccess
var last := {}
var started := 0
var next := 0
var arena_id := 0
var last_ping := {}
var frame_at := 0
var longest_gap := 0
var viewport: Viewport
var previous_scale := 0.0
var previous_zoom := 0.0
var previous_position := Vector3.ZERO
var previous_draws := 0
var slow_frames := 0
var slowest := {}

func setup(main, network, window: bool, core) -> void:
	game = main
	if window and DisplayServer.get_name() != "headless":
		viewport = main.get_viewport()
	net = network
	var plugin = get_parent()
	split = plugin._script(core, "res://scripts/core/mp_split.gd", ["i"])
	settings = plugin.settings
	settings.bandwidth_available = window and settings.bandwidth_available and split != null and net.get_script_constant_map().Role.has("HOST")
	if Engine.has_singleton("Steam"):
		steam = Engine.get_singleton("Steam")
	if settings.bandwidth_available:
		var timer := Timer.new()
		timer.process_mode = Node.PROCESS_MODE_ALWAYS
		add_child(timer)
		timer.timeout.connect(_sync_rates)
		timer.start(0.5)
	if not settings.diagnostics:
		set_process(false)
		return
	link = plugin._script(core, "res://scripts/core/net_link_room.gd", ["held", "passed"])
	if split == null or link == null or not net.get_script_constant_map().Role.has("HOST"):
		core.say("defilade_optimizer", "Network diagnostics disabled: incompatible counters")
		set_process(false)
		return
	if "_prof_on" in game:
		lab = plugin._script(core, "res://scripts/core/perf_lab.gd", [], {"prof_snapshot": 1, "prof_diff": 2})
	path = "user://defilade_optimizer_%s.jsonl" % ("window" if window else "battle")
	process_mode = Node.PROCESS_MODE_ALWAYS

# The split host is a client of its local battle, but owns the outer Steam links.
func _sync_rates() -> void:
	var session = net.session
	if not settings.host_bandwidth or not is_instance_valid(session) or not is_instance_valid(game.arena) or game._menu_backdrop or game.tester_menu != null:
		rates.clear()
		return
	if rate_session != session.get_instance_id():
		rates.clear()
		rate_session = session.get_instance_id()
	if is_instance_valid(split.i) and split.i.get("active") == true and "_links" in split.i:
		_configure_links(split.i.get("_outer"), split.i._links)
	elif net.role == net.Role.HOST and is_instance_valid(session.get("_mp")) and session._mp.has_multiplayer_peer():
		_configure_links(session.get("_peer"), session._mp.get_peers())
	else:
		rates.clear()

func _configure_links(peer, ids) -> void:
	if not is_instance_valid(peer) or not peer.is_class("SteamMultiplayerPeer") or not peer.has_method("get_peer"):
		rates.clear()
		return
	for id in rates.keys():
		if not id in ids:
			rates.erase(id)
	for id in ids:
		var handle := _handle(peer, id)
		if handle == 0:
			rates.erase(id)
			continue
		if rates.has(id) and rates[id].handle == handle:
			continue
		var info: Dictionary = steam.getConnectionRealTimeStatus(handle, 0, true)
		var state = info.get("connection_status")
		if not state is Dictionary or state.get("send_rate", 0) <= 0:
			continue
		var result := _apply_rate(handle, state.send_rate)
		rates[id] = {"handle": handle, "result": result}
		print("[defilade_optimizer] Steam host rate: %s B/s -> target %s B/s: %s" % [state.send_rate, TARGET_BPS, result])

func _apply_rate(handle: int, current: int) -> String:
	if current >= TARGET_BPS:
		return "already_fast"
	if not steam.setConnectionConfigValueInt32(handle, SEND_RATE_MAX, TARGET_BPS):
		return "max_failed"
	if not steam.setConnectionConfigValueInt32(handle, SEND_RATE_MIN, TARGET_BPS):
		return "min_failed"
	return "accepted"

func _handle(peer, id: int) -> int:
	var packet = peer.get_peer(id)
	if not is_instance_valid(packet) or not packet.has_method("get_connection_handle"):
		return 0
	return packet.get_connection_handle()

func _track_frame(gap: int, now: int) -> void:
	var camera := viewport.get_camera_3d()
	var zoom: float = game.camera_zoom() if camera != null else 0.0
	var position := camera.global_position if camera != null else Vector3.ZERO
	var scale := viewport.scaling_3d_scale
	var draws := int(Performance.get_monitor(Performance.PIPELINE_COMPILATIONS_DRAW))
	if gap >= 100:
		slow_frames += 1
		if gap > longest_gap:
			slowest = {"offset_ms": now - started, "gap_ms": gap,
				"zoom": [previous_zoom, zoom], "move_m": position.distance_to(previous_position),
				"scale": [previous_scale, scale], "draw_compiles": draws - previous_draws,
				"draw_calls": Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)}
	previous_position = position
	previous_zoom = zoom
	previous_scale = scale
	previous_draws = draws

# Session objects only exist during play. Check once per session, not per frame.
func _compatible(session) -> bool:
	if not session.get("_sent") is Dictionary or not session.get("_recv") is Dictionary:
		return false
	for field in ["_peer", "_address", "_mp", "parts_lost", "rtt_ms"]:
		if not field in session:
			return false
	var ng = game.net_game
	if not is_instance_valid(ng) or not is_instance_valid(ng.get("smooth")):
		return false
	for field in ["_seq", "snaps_read", "snaps_misread"]:
		if not field in ng:
			return false
	for field in ["dry_ticks", "corrections", "jumps", "delay_us", "worst_late_ms"]:
		if not field in ng.smooth:
			return false
	return true

func _process(_delta: float) -> void:
	var now := Time.get_ticks_msec()
	var gap := now - frame_at
	if viewport != null and not last.is_empty() and is_instance_valid(game.arena):
		_track_frame(gap, now)
	longest_gap = maxi(longest_gap, gap)
	frame_at = now
	if now < next:
		return
	next = now + 500
	var session = net.session
	if not is_instance_valid(session) or net.role == net.Role.OFF or not is_instance_valid(game.arena) or game._menu_backdrop or game.tester_menu != null:
		last.clear()
		last_ping.clear()
		pending.clear()
		return
	var id: int = game.arena.get_instance_id()
	if last.is_empty() or id != arena_id or last.role != net.role or last.session != session.get_instance_id():
		last_ping.clear()
		pending.clear()
		arena_id = id
		if not _compatible(session):
			push_warning("Defilade Optimizer: incompatible session counters; network diagnostics disabled")
			set_process(false)
			return
		last = _sample(session)
		started = now
		longest_gap = 0
		slow_frames = 0
		slowest = {}
		if viewport != null:
			_track_frame(0, now)
		return
	if now - started < PERIOD:
		return
	var current := _sample(session)
	var seconds := (now - started) * 0.001
	var row := _interval(last, current, seconds)
	row.time = Time.get_unix_time_from_system()
	row.fps = Engine.get_frames_per_second()
	row.max_frame_gap_ms = longest_gap
	if viewport != null:
		row.slow_frames = slow_frames
		if not slowest.is_empty():
			row.slowest = slowest
			slowest = {}
		slow_frames = 0
	longest_gap = 0
	row.hz = Engine.physics_ticks_per_second
	row.role = "host" if net.role == net.Role.HOST else "client"
	row.transport = session._peer.get_class() if is_instance_valid(session._peer) else "none"
	row.split_host = is_instance_valid(split.i) and split.i.get("active") == true
	row.local_session = row.split_host or (session._peer is ENetMultiplayerPeer and session._address in ["127.0.0.1", "localhost", "::1"])
	row.connections = _connections(session, row.split_host)
	if net.puppet():
		row.rtt_ms = session.rtt_ms
		row.interpolation_ms = game.net_game.smooth.delay_us * 0.001
		row.worst_late_ms = game.net_game.smooth.worst_late_ms
	_write(row)
	started = now
	last = current

func _sample(session) -> Dictionary:
	var ng = game.net_game
	var smooth = ng.smooth
	return {"role": net.role, "session": session.get_instance_id(),
		"sent": session._sent.duplicate(), "received": session._recv.duplicate(),
		"counts": {"built": ng._seq, "read": ng.snaps_read, "misread": ng.snaps_misread,
			"held": link.held, "passed": link.passed, "parts_lost": session.parts_lost,
			"dry_ticks": smooth.dry_ticks, "corrections": smooth.corrections, "jumps": smooth.jumps},
		"profile": lab.prof_snapshot(game) if lab != null and game._prof_on else {}}

func _interval(before: Dictionary, after: Dictionary, seconds: float) -> Dictionary:
	var row := {"seconds": seconds}
	for key in after.counts:
		var diff: int = after.counts[key] - before.counts[key]
		row[key] = diff if diff >= 0 else null
	for direction in ["sent", "received"]:
		var total := 0
		var snap_bytes := 0
		var reset := false
		for kind in before[direction]:
			if after[direction].get(kind, 0) < before[direction][kind]:
				reset = true
				break
		if reset:
			continue
		for kind in after[direction]:
			var bytes: int = after[direction][kind] - before[direction].get(kind, 0)
			total += bytes
			if kind == SNAP:
				snap_bytes = bytes
		row[direction + "_Bps"] = roundi(total / seconds)
		row[direction + "_snap_bytes"] = snap_bytes
	if row.read != null and row.read > 0 and row.has("received_snap_bytes"):
		row.mean_received_snap_bytes = roundi(float(row.received_snap_bytes) / row.read)
	if not before.profile.is_empty() and not after.profile.is_empty():
		var diff: Dictionary = lab.prof_diff(after.profile, before.profile)
		for key in ["net", "net_join", "nj_read", "nj_men"]:
			if diff.get(key, 0) > 0:
				row[key + "_ms"] = diff[key] * 0.001
	return row

func _connections(session, relay: bool) -> Array:
	var rows := []
	if relay:
		# The host window's own session goes to localhost, not the Steam guests.
		var outer = split.i.get("_outer")
		if is_instance_valid(outer) and outer.is_class("SteamMultiplayerPeer") and "_links" in split.i:
			for id in split.i._links:
				_steam(rows, outer, id)
		return rows
	var peer = session._peer
	if not is_instance_valid(peer) or not is_instance_valid(session._mp) or not session._mp.has_multiplayer_peer():
		return rows
	for id in session._mp.get_peers():
		if peer is ENetMultiplayerPeer:
			var packet: ENetPacketPeer = peer.get_peer(id)
			if packet != null:
				rows.append({"type":"ENet", "loopback":packet.get_remote_address() in ["127.0.0.1", "::1", "::ffff:127.0.0.1"],
					"ping_ms":packet.get_statistic(ENetPacketPeer.PEER_ROUND_TRIP_TIME),
					"rtt_variation_ms":packet.get_statistic(ENetPacketPeer.PEER_ROUND_TRIP_TIME_VARIANCE),
					"loss_ratio":packet.get_statistic(ENetPacketPeer.PEER_PACKET_LOSS) / ENetPacketPeer.PACKET_LOSS_SCALE})
		elif peer.is_class("SteamMultiplayerPeer"):
			_steam(rows, peer, id)
	return rows

func _steam(rows: Array, peer, id: int) -> void:
	if steam == null or not steam.has_method("getConnectionRealTimeStatus") or not peer.has_method("get_peer"):
		return
	var handle := _handle(peer, id)
	if handle == 0:
		return
	var info: Dictionary = steam.getConnectionRealTimeStatus(handle, 0, true)
	var state = info.get("connection_status")
	if not state is Dictionary or state.is_empty():
		return
	var row := {"type":"Steam"}
	for key in ["local_quality", "remote_quality", "bytes_in_per_second", "bytes_out_per_second", "pending_reliable", "pending_unreliable", "queue_time", "send_rate"]:
		if state.has(key):
			row[key] = state[key]
	if rates.has(id) and rates[id].handle == handle:
		row.rate_config = rates[id].result
		row.target_Bps = TARGET_BPS
	if state.has("pending_reliable") and state.has("pending_unreliable"):
		var queued: int = state.pending_reliable + state.pending_unreliable
		if pending.has(handle):
			row.pending_delta_bytes = queued - pending[handle]
		pending[handle] = queued
		if state.get("send_rate", 0) > 0:
			row.estimated_queue_ms = roundi(1000.0 * queued / state.send_rate)
	var ping: int = state.get("ping", -1)
	if ping >= 0:
		row.ping_ms = ping
		if last_ping.has(handle):
			row.ping_change_ms = absi(ping - last_ping[handle])
		last_ping[handle] = ping
	rows.append(row)

func _write(row: Dictionary) -> void:
	if file == null or file.get_position() >= FILE_LIMIT:
		file = null
		var mode := FileAccess.WRITE
		if FileAccess.file_exists(path):
			var existing := FileAccess.open(path, FileAccess.READ)
			if existing != null and existing.get_length() < FILE_LIMIT:
				mode = FileAccess.READ_WRITE
		file = FileAccess.open(path, mode)
		if file == null:
			push_warning("Defilade Optimizer: cannot write " + path)
			set_process(false)
			return
		file.seek_end()
	file.store_line(JSON.stringify(row))
	file.flush()
