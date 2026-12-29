extends Node

# v0.1.281 application counters, before transport headers and retransmissions.
const SNAP := 16
const PERIOD := 5000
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

func setup(main, network, window: bool) -> void:
	game = main
	net = network
	split = load("res://scripts/core/mp_split.gd")
	lab = load("res://scripts/core/perf_lab.gd")
	link = load("res://scripts/core/net_link_room.gd")
	path = "user://defilade_optimizer_%s.jsonl" % ("window" if window else "battle")
	process_mode = Node.PROCESS_MODE_ALWAYS

func _process(_delta: float) -> void:
	var now := Time.get_ticks_msec()
	longest_gap = maxi(longest_gap, now - frame_at)
	frame_at = now
	if now < next:
		return
	next = now + 500
	var session = net.session
	if not is_instance_valid(session) or net.role == net.Role.OFF or not is_instance_valid(game.arena) or game._menu_backdrop or game.tester_menu != null:
		last.clear()
		last_ping.clear()
		return
	var id: int = game.arena.get_instance_id()
	if last.is_empty() or id != arena_id or last.role != net.role or last.session != session.get_instance_id():
		last_ping.clear()
		arena_id = id
		last = _sample(session)
		started = now
		longest_gap = 0
		return
	if now - started < PERIOD:
		return
	var current := _sample(session)
	var seconds := (now - started) * 0.001
	var row := _interval(last, current, seconds)
	row.time = Time.get_unix_time_from_system()
	row.fps = Engine.get_frames_per_second()
	row.max_frame_gap_ms = longest_gap
	longest_gap = 0
	row.hz = Engine.physics_ticks_per_second
	row.role = "host" if net.is_host() else "client"
	row.transport = session._peer.get_class() if is_instance_valid(session._peer) else "none"
	row.split_host = is_instance_valid(split.i) and split.i.active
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
		"profile": lab.prof_snapshot(game) if game._prof_on else {}}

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
		var outer = split.i._outer
		if is_instance_valid(outer) and outer.is_class("SteamMultiplayerPeer"):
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
	if not Engine.has_singleton("Steam"):
		return
	var packet = peer.get_peer(id)
	if not is_instance_valid(packet):
		return
	var api = Engine.get_singleton("Steam")
	var info: Dictionary = api.getConnectionRealTimeStatus(packet.get_connection_handle(), 0, true)
	var state = info.get("connection_status")
	if not state is Dictionary or state.is_empty():
		return
	var row := {"type":"Steam"}
	for key in ["local_quality", "remote_quality", "bytes_in_per_second", "bytes_out_per_second", "pending_reliable", "pending_unreliable", "queue_time", "send_rate"]:
		if state.has(key):
			row[key] = state[key]
	var ping: int = state.get("ping", -1)
	if ping >= 0:
		row.ping_ms = ping
		if last_ping.has(id):
			row.ping_change_ms = absi(ping - last_ping[id])
		last_ping[id] = ping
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
