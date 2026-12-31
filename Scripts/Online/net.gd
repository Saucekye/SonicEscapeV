extends Node
# Online multiplayer, up to 8 players

signal room_created(code: String)
signal joined_room(code: String, id: int)
signal peers_changed
signal lobby_message(msg: Dictionary)
signal net_error(text: String)
signal net_status(text: String)   # "Waking up the online server..." while it retries
signal disconnected
signal rooms_listed(rooms: Array)   # the room list
signal online_counted(count: int)   # how many people are connected to the server
signal chat_received(id: int, text: String)
signal exe_summoned   # someone summoned 2011X

# Relay server address
const DEFAULT_SERVER_URL := "wss://sonic-escape-relay-cf.saucekye.workers.dev"   # the relay on Cloudflare
const SEND_RATE := 20.0            # player updates per second
const GRAB_RADIUS := 60.0          # how close you need to be to grab a flying/gliding player
const FX_SKIP := ["Sprite2D", "Arrow"]   # the body itself is synced separately
const MAX_PLAYERS := 8   # the relay servers allow the same
const TAG_COLORS := [Color(0.25, 0.55, 1.0), Color(1.0, 0.18, 0.18), Color(0.25, 0.9, 0.35), Color(1.0, 0.85, 0.15),
	Color(0.7, 0.35, 1.0), Color(1.0, 0.55, 0.1), Color(0.2, 0.9, 0.95), Color(1.0, 0.45, 0.75)]   # 1P to 8P

var online := false        # true from the moment the host starts the game
var is_host := false
var my_id := 0
var room_code := ""
var peers := {}            # id -> {"char"
var run_seed := 0
var spectating := false
var salvage_seed := 0      # the Salvage mini game's layout, from the host
var last_error := ""       # shown by the lobby

var _ws: WebSocketPeer
var _ws_state := WebSocketPeer.STATE_CLOSED
var _pending: Array = []   # messages to send once connected
# Free servers sleep when unused and take up to a minute to wake
const WAKE_RETRY_SECONDS := 75.0
const RETRY_EVERY := 3.0
var _first_msg := {}       # the host/join request, sent again on each retry
var _retry_until := 0.0    # keep retrying until then
var _retry_at := -1.0      # when to try again
# Lost the server mid-game
const REJOIN_FOR := 18.0
var _rejoin_until := -1.0     # trying to get back in until then
var _rejoin_at := -1.0        # next attempt
# After a crash: the room and seat we were in, kept on disk so the game can get back in
const SEAT_FOR := 600         # seconds a saved seat is worth trying
var _fresh_rejoin := false    # getting back in from the menu (nothing set up yet)
var _run_picks := {}          # host: who's playing what this run, kept when someone drops out
# Some players' Godot builds fail the server's certificate check even though browsers accept it
var _tls_relaxed := false
# "HOST ON MY PC": the relay runs inside the host's game
const LOCAL_RELAY := preload("res://Scripts/Online/local_relay.gd")
var local_relay: Node = null
# Direct connections between players
const P2P := preload("res://Scripts/Online/p2p.gd")
var p2p: Node
# Boss fights the same for everyone
const BOSS_SYNC := preload("res://Scripts/Online/boss_sync.gd")
var boss_sync: Node
var voice: Node             # voice.gd: proximity voice chat
var custom_sync: Node       # custom_sync.gd
var team: Node             # net_team.gd
# Always through the server
const SERVER_ONLY := ["host", "join", "list", "pick", "start", "rtc_sdp", "rtc_ice", "catchup", "resume"]
const CHAT_LENGTH := 120
var room_name := ""        # this room's name and size
var room_max := 8
var chat: CanvasLayer      # text chat
var _session_url := ""     # overrides server_url() while hosting on this PC
var _send_timer := 0.0
var online_now := -1        # people connected to the server, last we heard
var _puppets := {}         # id -> {"node"
var _scene: Node = null
# Reaching the goal online
const GOAL_WAIT := 10.0
var _goal_left := -1.0        # < 0: no countdown running
var _goal_by := 0
var _goal_done := false     # this floor's countdown already ran out
var _at_goal := {}            # player id -> true
# Who is down on this floor
var _down := {}
var _over_shown := false
var _remote_over := false
var _goal_label: Label
# Level objects shared between players
var applying_remote := false
var _gen_cache: Node = null
var _miku_holder := 0         # another player carrying Miku
var _end_allowed := false  # a client may only end a floor when the host says so
var _spectate_cam: Camera2D
var _spectate_saved := {}     # how our player looked before it started spectating (see revive_all)
var _my_tag: Label
const TAG_ABOVE := 54.0    # how far above a player's middle their 1P/2P tag sits
const MIC_SCALE := 4.0      # the talking mic over a player's tag, in pixels per art pixel


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS   # keep talking while paused
	p2p = P2P.new()
	p2p.name = "P2P"
	add_child(p2p)
	p2p.setup(func(m: Dictionary) -> void: _send_server(m))
	boss_sync = BOSS_SYNC.new()
	boss_sync.name = "BossSync"
	add_child(boss_sync)
	boss_sync.setup(self)
	voice = preload("res://Scripts/Online/voice.gd").new()
	voice.name = "Voice"
	add_child(voice)
	team = preload("res://Scripts/Online/net_team.gd").new()   # online team throw, revive, race, ring steal...
	team.name = "Team"
	add_child(team)
	team.setup(self)
	custom_sync = preload("res://Scripts/Online/custom_sync.gd").new()
	custom_sync.name = "CustomSync"
	add_child(custom_sync)
	custom_sync.setup(self)
	custom_sync.arrived.connect(_on_custom_arrived)
	chat = preload("res://Scripts/Online/chat.gd").new()
	chat.name = "Chat"
	add_child(chat)
	# Game over only once every player is down
	GlobalSignals.game_over.connect(func(): if online and not _remote_over: send({"t": "over"}))
	GlobalSignals.complete.connect(func(): if online and is_host: send({"t": "complete"}))
	# Whoever picks Watch Vision at the rest tree, everyone watches it
	GlobalSignals.vision.connect(func():
		_vision_at = _now()
		if online and not _vision_from_net:
			send({"t": "vision"}))


func server_url() -> String:
	if _session_url != "":
		return _session_url
	var env := OS.get_environment("SONIC_RELAY")
	if env != "":
		return env
	var cfg := ConfigFile.new()
	if cfg.load(Test.SETTINGS_PATH) == OK:
		return str(cfg.get_value("online", "server_url", DEFAULT_SERVER_URL))
	return DEFAULT_SERVER_URL


# Use another relay server from now on
func set_server_url(url: String) -> String:
	url = url.strip_edges().trim_suffix("/")
	if url.begins_with("https://"):
		url = "wss://" + url.substr(8)
	elif url.begins_with("http://"):
		url = "ws://" + url.substr(7)
	elif url != "" and not url.begins_with("ws://") and not url.begins_with("wss://") and url.get_slice(":", 0).is_valid_ip_address():
		# Another player's PC
		url = "ws://" + url + ("" if ":" in url else ":%d" % LOCAL_RELAY.PORT)
	elif url != "" and not url.begins_with("ws://") and not url.begins_with("wss://"):
		url = ("ws://" if url.begins_with("localhost") or url.begins_with("127.") else "wss://") + url
	var cfg := ConfigFile.new()
	cfg.load(Test.SETTINGS_PATH)          # keep anything else that's in there
	if url == "" or url == DEFAULT_SERVER_URL:
		if cfg.has_section_key("online", "server_url"):
			cfg.erase_section_key("online", "server_url")
	else:
		cfg.set_value("online", "server_url", url)
	cfg.save(Test.SETTINGS_PATH)
	return server_url()


# CONNECTION

# Player to player
func host_on_my_pc(name := "", max_players := MAX_PLAYERS, public := true) -> String:
	stop_local_relay()
	local_relay = LOCAL_RELAY.new()
	local_relay.name = "LocalRelay"
	add_child(local_relay)
	var err: int = local_relay.start()
	if err != OK:
		stop_local_relay()
		return tr("Couldn't host on this PC: port %d is in use (is another copy hosting?)") % LOCAL_RELAY.PORT
	_session_url = "ws://127.0.0.1:%d" % LOCAL_RELAY.PORT
	host_room(name, max_players, public)
	return ""


func hosting_on_my_pc() -> bool:
	return local_relay != null


func stop_local_relay() -> void:
	_session_url = ""
	if local_relay:
		local_relay.stop()
		local_relay.queue_free()
		local_relay = null


# VERSIONS: everyone in a room has to be on the same version of the game
# (bump Project Settings > Application > Config > Version with each release)
func game_version() -> String:
	return str(ProjectSettings.get_setting("application/config/version", ""))

# Someone's on another version: they get told to update and leave
func _wrong_version(who: int, ver: String) -> bool:
	if ver == game_version():
		return false
	if who == 1 and not is_host:
		_version_mismatch(ver)   # the host's is different: we leave
	elif is_host:
		send({"t": "badver", "to": who, "ver": game_version()})
	return true

func _version_mismatch(theirs: String) -> void:
	leave()
	net_error.emit(tr("That room is on a different version of the game (%s, you have %s).\nUpdate so you're both on the same one.") % [theirs if theirs != "" else "older", game_version()])


func host_room(name := "", max_players := MAX_PLAYERS, public := true) -> void:
	_start({"t": "host", "name": name, "max": clampi(max_players, 2, MAX_PLAYERS), "public": public})


# Matchmaking: into the fullest open public room
func quick_match(max_players := MAX_PLAYERS) -> void:
	_start({"t": "quick", "name": "Matchmaking", "max": clampi(max_players, 2, MAX_PLAYERS)})


# Ask the server for the open public rooms
func list_rooms() -> void:
	_start({"t": "list"})


# Text chat: to everyone in the room, and shown here too
func say(text: String) -> void:
	text = text.strip_edges().left(CHAT_LENGTH)
	if text == "" or room_code == "":
		return
	send({"t": "chat", "text": text})
	chat_received.emit(my_id, text)


func join_room(code: String) -> void:
	_start({"t": "join", "code": code.strip_edges().to_upper()})


func _start(first: Dictionary) -> void:
	_left_on_purpose = false
	_first_msg = first
	_tls_relaxed = false
	_retry_until = _now() + WAKE_RETRY_SECONDS
	_retry_at = -1.0
	_connect()
	send(first)


# When connecting has failed
var _diagnosed := false
func _diagnose() -> void:
	if _diagnosed:
		return
	_diagnosed = true
	var url := server_url()
	var host := url.get_slice("://", 1).get_slice("/", 0).get_slice(":", 0)
	print("[Net] diagnose: host %s resolves to %s" % [host, IP.resolve_hostname_addresses(host)])
	print("[Net] diagnose: IPv4 only: %s" % [IP.resolve_hostname_addresses(host, IP.TYPE_IPV4)])
	var http := HTTPRequest.new()
	http.timeout = 30.0
	add_child(http)
	var page := ("https://" if url.begins_with("wss://") else "http://") + url.get_slice("://", 1)
	http.request_completed.connect(func(result: int, code: int, _h, body: PackedByteArray) -> void:
		print("[Net] diagnose: plain request to %s -> result %d, HTTP %d, '%s'" % [page, result, code, body.get_string_from_utf8().strip_edges().left(80)])
		http.queue_free())
	var err := http.request(page)
	if err != OK:
		print("[Net] diagnose: plain request couldn't start: %s" % error_string(err))


func _now() -> float:
	return Time.get_ticks_msec() / 1000.0


var _left_on_purpose := false

func leave() -> void:
	_left_on_purpose = true
	clear_seat()
	stop_local_relay()
	_retry_at = -1.0
	_first_msg = {}
	if _ws:
		if _ws.get_ready_state() == WebSocketPeer.STATE_OPEN and room_code != "":
			_ws.send_text(JSON.stringify({"t": "bye"}))
		_ws.close()
	_reset()


func _reset() -> void:
	_rejoin_until = -1.0
	online = false
	is_host = false
	my_id = 0
	room_code = ""
	room_name = ""
	room_max = MAX_PLAYERS
	peers.clear()
	spectating = false
	_spectate_saved = {}
	_pending.clear()
	_clear_puppets()
	if p2p:
		p2p.drop_all()


func _connect() -> void:
	_reset()
	_open_socket()


# A fresh connection to the server
func _open_socket() -> void:
	if _ws:
		_ws.close()
	_ws = WebSocketPeer.new()
	# Hosting services sit behind Cloudflare and the like
	_ws.handshake_headers = PackedStringArray(["User-Agent: SonicEscape/1.0 (Godot)"])
	# A small "still here" every 20 s
	_ws.heartbeat_interval = 20.0
	_ws_state = WebSocketPeer.STATE_CONNECTING
	var url := server_url()
	var err: int
	if _tls_relaxed and url.begins_with("wss://"):
		err = _ws.connect_to_url(url, TLSOptions.client_unsafe())
	else:
		err = _ws.connect_to_url(url)
	print("[Net] connecting to %s%s" % [url, " (skipping the certificate check)" if _tls_relaxed else ""])
	if err != OK:
		print("[Net] connect_to_url(%s) failed: %s" % [server_url(), error_string(err)])
		net_error.emit(tr("Couldn't reach the online server\n%s (%s)") % [server_url(), error_string(err)])
		_ws = null


func send(msg: Dictionary) -> void:
	msg["ts"] = snappedf(_now(), 0.001)   # our clock: the others show us in step
	# In the game, once everyone is directly connected
	if online and not str(msg.get("t", "")) in SERVER_ONLY and p2p.open_to_all(_others()):
		msg["from"] = my_id
		if msg.has("to"):
			p2p.send_to(int(msg.to), msg)
		else:
			for id in _others():
				p2p.send_to(id, msg)
		return
	_send_server(msg)


# The other players in the room
func _others() -> Array:
	var out: Array = []
	for id in peers:
		if int(id) != my_id:
			out.append(int(id))
	return out


# How the direct connections are doing, for the lobby
func direct_status() -> String:
	if p2p == null or not p2p.available or _others().is_empty():
		return ""
	return p2p.summary(_others())


func _send_server(msg: Dictionary) -> void:
	if _ws == null:
		return
	if _ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
		_ws.send_text(JSON.stringify(msg))
	else:
		_pending.append(msg)


const PULL_HOLD := 0.35          # a boss's pull lasts this long after its last message
var _pull_to := Vector2.ZERO
var _pull_strength := 0.0
var _pull_until := -1.0


# The host's boss is pulling us in
func _apply_pull(delta: float) -> void:
	if _pull_until < 0.0:
		return
	if _now() > _pull_until or not online:
		_pull_until = -1.0
		return
	var me := _local_player()
	if me == null:
		return
	var to := _pull_to - me.global_position
	var step := _pull_strength * delta
	me.global_position += to.normalized() * minf(step, to.length())


func _process(delta: float) -> void:
	_apply_pull(delta)
	if _skip_until >= 0.0:
		if _now() > _skip_until:
			_skip_until = -1.0
		else:
			_apply_skip()
	if _rejoin_until >= 0.0 and _ws == null and _now() >= _rejoin_at:
		if _now() > _rejoin_until:
			_rejoin_until = -1.0
			last_error = "Lost connection to the online server"
			net_error.emit(last_error)
			_drop_to_title()
		else:
			_rejoin_at = _now() + 2.0
			_open_socket()
	if _retry_at >= 0.0 and _now() >= _retry_at and _ws == null:
		_retry_at = -1.0
		_connect()
		send(_first_msg)
	if _ws:
		_ws.poll()
		var state := _ws.get_ready_state()
		if state == WebSocketPeer.STATE_OPEN:
			if _ws_state != WebSocketPeer.STATE_OPEN:
				_first_msg = {}   # connected: no more wake-up retries
				print("[Net] connected to %s%s" % [server_url(), " (without the certificate check)" if _tls_relaxed else ""])
				if _rejoin_until >= 0.0:
					_ws.send_text(JSON.stringify({"t": "rejoin", "code": room_code, "id": my_id}))
					_pending = _pending.filter(func(m): return str(m.get("t", "")) in ["pick", "start", "lobby", "chat", "goal", "back_to_lobby", "mode", "salvage"])
				for m in _pending:
					_ws.send_text(JSON.stringify(m))
				_pending.clear()
			while _ws.get_available_packet_count() > 0:
				var data = JSON.parse_string(_ws.get_packet().get_string_from_utf8())
				if data is Dictionary:
					_handle(data)
		elif state == WebSocketPeer.STATE_CLOSED and _ws_state != WebSocketPeer.STATE_CLOSED:
			var was_in_room := room_code != ""
			var why := tr("closed, code %d %s") % [_ws.get_close_code(), _ws.get_close_reason()]
			print("[Net] connection to %s %s (was %s)" % [server_url(), why, ["connecting", "open", "closing", "closed"][_ws_state]])
			_ws = null
			if was_in_room:
				# Try to get back in before giving up
				if _rejoin_until < 0.0:
					_rejoin_until = _now() + REJOIN_FOR
				_rejoin_at = _now() + 0.5
				net_status.emit("Reconnecting...")
				_ws_state = WebSocketPeer.STATE_CLOSED
				return
			elif not _first_msg.is_empty() and _now() < _retry_until:
				# Probably asleep
				_reset()
				_tls_relaxed = not _tls_relaxed
				_retry_at = _now() + RETRY_EVERY
				net_status.emit("Waking up the online server...\n(this can take up to a minute)")
				_ws_state = WebSocketPeer.STATE_CLOSED
				return
			elif _left_on_purpose:
				pass   # we closed it ourselves
			else:
				_first_msg = {}
				_diagnose()
				last_error = tr("Couldn't reach the online server\n%s (%s)") % [server_url(), why]
				net_error.emit(last_error)
			_reset()
			disconnected.emit()
		_ws_state = state
	if p2p:
		for m in p2p.poll():
			_handle(m)
	if online:
		_update_game(delta)


func _handle(m: Dictionary) -> void:
	if m.has("ts") and m.has("from"):
		_note_clock(int(m.from), float(m.ts))
	match str(m.get("t", "")):
		"rooms":
			if m.has("online"):
				online_now = int(m.online)
				online_counted.emit(online_now)
			rooms_listed.emit(m.get("rooms", []))
		"chat":
			var who := int(m.get("from", 0))
			if peers.has(who):
				chat_received.emit(who, str(m.get("text", "")).left(CHAT_LENGTH))
		"room":
			room_code = m.code
			room_name = str(m.get("name", ""))
			room_max = int(m.get("max", MAX_PLAYERS))
			my_id = 1
			is_host = true
			peers = {1: {"char": "Sonic"}}
			room_created.emit(room_code)
			peers_changed.emit()
			_save_seat()
		"joined":
			room_code = m.code
			room_name = str(m.get("name", ""))
			room_max = int(m.get("max", MAX_PLAYERS))
			my_id = int(m.id)
			is_host = false
			peers.clear()
			for id in m.ids:
				peers[int(id)] = {"char": "Sonic"}
			joined_room.emit(room_code, my_id)
			peers_changed.emit()
			send(_pick_msg(peers[my_id]["char"]))
			_save_seat()
		"rejoined":
			if _fresh_rejoin:
				_back_from_crash(m)
				return
			_rejoin_until = -1.0
			print("[Net] back in room %s as %dP" % [room_code, my_id])
			net_status.emit("")
			# Anyone the server says is here that we'd lost track of
			for id in m.get("ids", []):
				if not peers.has(int(id)):
					peers[int(id)] = {"char": "Sonic"}
			peers_changed.emit()
		"error":
			last_error = str(m.msg)
			if _fresh_rejoin:
				_fresh_rejoin = false
				clear_seat()   # that seat's gone
				_reset()
			if _rejoin_until >= 0.0:
				_rejoin_until = -1.0
				net_error.emit(last_error)
				_drop_to_title()
				return
			net_error.emit(last_error)
		"peer_join":
			peers[int(m.id)] = {"char": "Sonic"}
			peers_changed.emit()
			p2p.call_peer(int(m.id))   # open a direct connection to the newcomer
			# Tell the newcomer what we picked
			if peers.has(my_id):
				send(_pick_msg(peers[my_id]["char"]))
		"pick":
			var who := int(m.get("from", 0))
			if _wrong_version(who, str(m.get("ver", ""))):
				return
			if peers.has(who):
				var changed: bool = peers[who]["char"] != str(m.char)
				peers[who]["char"] = str(m.char)
				if online:
					_run_picks[who] = str(m.char)
				peers[who]["hs"] = int(m.get("hs", 0))
				peers[who]["deep"] = int(m.get("deep", 0))
				custom_sync.saw(who, str(m.char), str(m.get("base", "")))
				peers_changed.emit()
				if changed:
					_remove_puppet(who)   # mid-game: comes back as their new character
				if is_host and not online and run_mode != "run":
					send({"t": "mode", "m": run_mode, "to": who})   # someone new in the room: what's been picked
		"start":
			if not is_host:
				_begin(int(m.seed), m.picks, str(m.get("mode", "run")))
		"mode":
			run_mode = str(m.get("m", "run"))
			peers_changed.emit()
		"hstart":
			if not is_host:
				_apply_head_start(int(m.level), float(m.frac))
		"badver":
			_version_mismatch(str(m.get("ver", "")))
		"rtc_sdp", "rtc_ice":
			p2p.on_signal(m)
		"peer_left":
			var id := int(m.id)
			p2p.drop(id)
			peers.erase(id)
			_remove_puppet(id)
			peers_changed.emit()
		"host_left":
			clear_seat()
			last_error = "The host left the game"
			net_error.emit(last_error)
			_ws.close()
			_drop_to_title()
		"goal":
			_at_goal[int(m.get("from", 0))] = true
			_start_goal_countdown(int(m.get("from", 0)))
			_check_everyone_at_goal()
		"obj":
			_on_obj(m)
		"miku":
			_on_miku(m)
		"barea":
			boss_sync.on_trigger(m)   # someone walked into a boss's trigger
		"boss":
			boss_sync.on_snapshot(m)
		"bhit":
			boss_sync.on_hit(m)
		"bfly":
			boss_sync.on_boss_event(m)
		"bmsg":
			boss_sync.on_boss_message(m)
		"st":
			team.note_state(m)
			_on_state(m)
		"next":
			_on_next(m)
		"over":
			if online and not _over_shown:
				_over_shown = true
				_remote_over = true
				GlobalSignals.game_over.emit()
				_remote_over = false
		"down":
			_down[int(m.get("from", 0))] = true
			_check_everyone_at_goal()
		"exe":
			if not _exe_called:
				_exe_called = true
				exe_summoned.emit()
		"exec":
			_exe_caught[int(m.get("from", 0))] = true
			_check_everyone_at_goal()
			# The host starts the floor over once it has caught everyone
			if is_host and _all_out():
				Test.fail = true
				Test.end = true
		"complete":
			if online and not is_host:
				GlobalSignals.complete.emit()
		"vision":
			# Someone chose Watch Vision at the rest tree
			if online and _now() - _vision_at > 6.0:
				_vision_from_net = true
				GlobalSignals.vision.emit()
				_vision_from_net = false
				get_tree().create_timer(3.3).timeout.connect(func() -> void:
					if online:
						get_tree().change_scene_to_file("res://FinalCutscene/vision.tscn"))
		"dadv":
			# Someone moved the dialogue on
			var k := str(m.get("k", ""))
			_dlg_seen[k] = [_now(), str(m.get("to", ""))]
			for b in get_tree().get_nodes_in_group("cutscene_balloon"):
				if b.has_method("net_advance"):
					b.net_advance(k, str(m.get("to", "")))
		"catchup":
			_send_catchup(int(m.get("from", 0)))
		"resume":
			_resume(m)
		"goscene":
			# The host went into a cutscene scene
			if online and not is_host:
				Test.level = int(m.get("level", Test.level))
				Test.final = bool(m.get("final", Test.final))
				Test.end = true
				get_tree().change_scene_to_file(str(m.path))
		"cutstart":
			# Someone walked into a boss's cutscene
			if online and _scene:
				for n in _scene.find_children("*", "", true, false):
					if n.has_method("net_start_cutscene"):
						n.net_start_cutscene()
		"cutskip":
			# Someone skipped the cutscene
			if online:
				_skip_until = _now() + 6.0
				_apply_skip()
		"endless":
			# The host picked Continue on the results screen
			if online and not is_host:
				Test.level = int(m.get("level", 24))
				Test.runs_beaten += 1   # emeralds from Super Metal Sonic and Super Silver from here on
				Test.final = false
				Test.end = false
				get_tree().change_scene_to_file("res://Scenes/Level/test3.tscn")
		"vc":
			voice.receive(m)
		"cc_want", "cc_part":
			custom_sync.handle(m)
		"salvage":
			# The host picked Salvage at the rest tree
			if online and not is_host:
				salvage_seed = int(m.seed)
				Test.salvage_danger = bool(m.get("danger", false))   # the host's tree decides
				if Test.salvage_mode and int(m.get("round", 0)) > 0:
					Test.salvage_round = int(m.round)   # Salvage mode: the host's next one
					Test.level = Test.salvage_floor(Test.salvage_round)
				_go_salvage()
		"bpull":
			# The host's boss is pulling everyone in
			_pull_to = Vector2(float(m.get("x", 0.0)), float(m.get("y", 0.0)))
			_pull_strength = float(m.get("s", 800.0))
			_pull_until = _now() + PULL_HOLD
		"sfx":
			# Another player's character made a sound
			var who := int(m.get("from", 0))
			if _scene and _scene.scene_file_path.ends_with("test3.tscn"):
				var pup = _puppets.get(who)
				if pup and is_instance_valid(pup.node):
					for s in m.get("s", []):
						heard_sound(s, pup.node)
			else:
				lobby_message.emit(m)   # Salvage plays them at their sprite
		"up":
			_down.erase(int(m.get("from", 0)))   # brought back by someone
		_:
			if str(m.get("t", "")).begins_with("tm_"):
				team.on_message(m)
				return
			lobby_message.emit(m)


# Host: take everyone into the Salvage mini game
func start_salvage() -> void:
	if not online or not is_host:
		return
	salvage_seed = randi()
	send({"t": "salvage", "seed": salvage_seed, "danger": Test.salvage_danger, "round": Test.salvage_round if Test.salvage_mode else 0})
	_go_salvage()


# WHAT TO PLAY: the host picks in the room: a run, Boss Rush or Salvage mode
const RUN_MODES := ["run", "rush", "salvage"]
const RUN_MODE_NAMES := {"run": "RUN", "rush": "BOSS RUSH", "salvage": "SALVAGE"}
var run_mode := "run"

func set_run_mode(m: String) -> void:
	if not is_host or not m in RUN_MODES:
		return
	run_mode = m
	send({"t": "mode", "m": m})
	peers_changed.emit()


func _go_salvage() -> void:
	# Static, a title card, then in
	preload("res://Scenes/Salvage/salvage_transition.gd").go(get_tree())


func _drop_to_title() -> void:
	# Back to the online menu
	var was_playing := online
	_reset()
	if was_playing:
		get_tree().paused = false
		get_tree().change_scene_to_file("res://Scenes/Menu/online_lobby.tscn")


# REJOIN AFTER A CRASH

func _save_seat() -> void:
	var cfg := ConfigFile.new()
	cfg.load(Test.SETTINGS_PATH)
	cfg.set_value("online", "seat", {"url": server_url(), "code": room_code, "id": my_id,
		"host": is_host, "at": int(Time.get_unix_time_from_system())})
	cfg.save(Test.SETTINGS_PATH)


func clear_seat() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(Test.SETTINGS_PATH) != OK or not cfg.has_section_key("online", "seat"):
		return
	cfg.erase_section_key("online", "seat")
	cfg.save(Test.SETTINGS_PATH)


# The room we were in when the game closed, if it's recent; {} if none.
# The host's seat isn't kept: the run lives on the host's game.
func saved_seat() -> Dictionary:
	var cfg := ConfigFile.new()
	if cfg.load(Test.SETTINGS_PATH) != OK:
		return {}
	var seat = cfg.get_value("online", "seat", {})
	if not (seat is Dictionary) or seat.is_empty() or bool(seat.get("host", false)):
		return {}
	if int(Time.get_unix_time_from_system()) - int(seat.get("at", 0)) > SEAT_FOR:
		return {}
	return seat


# Back into the saved room as the same player
func rejoin_saved() -> bool:
	var seat := saved_seat()
	if seat.is_empty() or online or room_code != "":
		return false
	_session_url = str(seat.url) if str(seat.url) != server_url() else ""
	room_code = str(seat.code)
	my_id = int(seat.id)
	is_host = false
	_fresh_rejoin = true
	_start({"t": "rejoin", "code": room_code, "id": my_id})
	return true


func _back_from_crash(m: Dictionary) -> void:
	_fresh_rejoin = false
	room_code = str(m.get("code", room_code))
	my_id = int(m.get("id", my_id))
	is_host = false
	room_name = str(m.get("name", ""))
	room_max = int(m.get("max", MAX_PLAYERS))
	peers.clear()
	for id in m.get("ids", []):
		peers[int(id)] = {"char": "Sonic"}
	peers[my_id] = {"char": Test.characterone if Test.characterone != "" else "Sonic"}
	print("[Net] back in room %s as %dP after a restart" % [room_code, my_id])
	_save_seat()
	joined_room.emit(room_code, my_id)
	peers_changed.emit()
	if not bool(m.get("started", false)):
		send(_pick_msg(peers[my_id]["char"]))   # mid-run the host tells us who we were
	else:
		net_status.emit("Getting back into the game...")
		send({"t": "catchup", "to": 1})   # the host sends where the run is


# Host: someone's back mid-run; tell them where everyone is
func _send_catchup(who: int) -> void:
	if not is_host or not online or who <= 1:
		return
	var lg = load("res://Scripts/Level/level_generator.gd")
	var picks := {}
	for id in peers:
		picks[str(id)] = _run_picks.get(int(id), peers[id]["char"])
	if peers.has(who) and _run_picks.has(who):
		peers[who]["char"] = _run_picks[who]   # same character as before they dropped
	var path := _scene.scene_file_path if _scene else "res://Scenes/Level/test3.tscn"
	send({"t": "resume", "to": who, "seed": run_seed, "picks": picks, "level": Test.level,
		"rest_done": lg.rest_done_level, "rest": Test.rest, "final": Test.final,
		"rot": Test.boss_rotation_order, "salvage": salvage_seed, "path": path})


# Back into the run where the host is
func _resume(m: Dictionary) -> void:
	if is_host:
		return
	_begin(int(m.seed), m.picks)   # sets up the run (and loads the first floor)
	var lg = load("res://Scripts/Level/level_generator.gd")
	Test.level = int(m.level)
	lg.rest_done_level = int(m.rest_done)
	Test.rest = bool(m.rest)
	Test.final = bool(m.final)
	Test.boss_rotation_order = Array(m.rot)
	salvage_seed = int(m.get("salvage", 0))
	net_status.emit("")
	if peers.has(my_id):
		send(_pick_msg(peers[my_id]["char"]))   # everyone shows us as our character again
	var path := str(m.get("path", "res://Scenes/Level/test3.tscn"))
	if not ResourceLoader.exists(path):
		path = "res://Scenes/Level/test3.tscn"
	get_tree().change_scene_to_file.call_deferred(path)


# STARTING A GAME

# Host: start the run for everyone
func start_game() -> void:
	if not is_host:
		return
	run_seed = randi() % 1000000 + 1
	var picks := {}
	_run_picks.clear()
	for id in peers:
		picks[str(id)] = peers[id]["char"]
		_run_picks[int(id)] = peers[id]["char"]
	send({"t": "start", "seed": run_seed, "picks": picks, "mode": run_mode})
	_begin(run_seed, picks, run_mode)


# Game over: back to the room together, still connected
func back_to_lobby() -> void:
	if not online:
		return
	online = false
	spectating = false
	_clear_puppets()
	if is_host:
		send({"t": "lobby"})   # the room takes new players again
	Test.level = 0
	Test.clear_upgrades()
	get_tree().paused = false
	get_tree().change_scene_to_file("res://Scenes/Menu/online_lobby.tscn")


# Everyone: set up the run and go to the first floor
func _begin(seed_value: int, picks: Dictionary, mode := "run") -> void:
	run_seed = seed_value
	for k in picks:
		if peers.has(int(k)):
			peers[int(k)]["char"] = str(picks[k])
			custom_sync.saw(int(k), str(picks[k]), "")
	online = true
	spectating = false
	Test.characterone = str(peers[my_id]["char"]) if peers.has(my_id) else "Sonic"
	Test.charactertwo = ""
	Test.characterthree = ""
	Test.characterfour = ""
	Test.current_character_index = 0
	Test.rings = 0
	Test.meter = 100
	Test.mikus_saved = 0
	Test.tricks_done = 0
	Test.p2_tricks_done = 0
	Test.p2_mikus_saved = 0
	Test.elapsed_sesion_time = 0.0
	Test.level = 0
	Test.boss_rotation_order = []
	Test.boss_rush = false
	Test.salvage_mode = false
	Test.custom_run = []
	Test.maker_playing = false
	match mode:
		"rush":
			Test.start_boss_rush()   # everyone the same order, from the rest area
		"salvage":
			Test.start_salvage_mode()
			if is_host:
				start_salvage.call_deferred()   # takes everyone down together
			return
	get_tree().change_scene_to_file("res://Scenes/Level/test3.tscn")


# Head Start online: everyone's score added up
func team_score() -> int:
	var total := 0
	for id in peers:
		total += Test.head_start_score() if id == my_id else int(peers[id].get("hs", 0))
	return total

# ...and the deepest floor any of you got to
func team_deepest() -> int:
	var deep := Test.deepest_floor
	for id in peers:
		if id != my_id:
			deep = maxi(deep, int(peers[id].get("deep", 0)))
	return deep

# Host picked a floor: everyone pays their share and goes
func head_start(floor_level: int, cost: int) -> void:
	if not is_host:
		return
	var frac := clampf(float(cost) / maxf(team_score(), 1.0), 0.0, 1.0)
	send({"t": "hstart", "level": floor_level, "frac": frac})
	_apply_head_start(floor_level, frac)

func _apply_head_start(floor_level: int, frac: float) -> void:
	Test.last_score = maxi(Test.last_score - roundi(Test.head_start_score() * frac), 0)
	Test.save_progress()
	Test.level = floor_level
	load("res://Scripts/Level/level_generator.gd").rest_done_level = -1
	get_tree().change_scene_to_file("res://Scenes/Level/test3.tscn")


# Seed for this floor
func floor_seed() -> int:
	var lg = load("res://Scripts/Level/level_generator.gd")
	var rest_visit := 1 if lg.rest_done_level != Test.level else 0
	return run_seed * 1000 + Test.level * 2 + rest_visit


# Change our character in the lobby
func pick(char_name: String) -> void:
	if peers.has(my_id):
		peers[my_id]["char"] = char_name
		peers_changed.emit()
	send(_pick_msg(char_name))


# a custom character says whose moves it has, to show until it's been sent
func _pick_msg(char_name: String) -> Dictionary:
	var e := Content.character(char_name)
	return {"t": "pick", "char": char_name, "base": e.base_id if e and e.base_id != "" else "",
			"hs": Test.head_start_score(), "deep": Test.deepest_floor, "ver": game_version()}


# Mid-game
func change_character(char_name: String) -> void:
	if not peers.has(my_id) or peers[my_id]["char"] == char_name:
		return
	pick(char_name)
	Test.characterone = char_name
	var scene := get_tree().current_scene
	var pc := scene.find_child("PlayerController", true, false) if scene else null
	if pc == null or not pc.has_method("swap_character"):
		return
	for a in get_tree().get_nodes_in_group("boss_arena"):
		if scene.is_ancestor_of(a):
			return   # mid boss fight
	pc.swap_character(char_name)


# FLOOR CHANGES

# Random numbers that come out the same for every player on this floor, e.g
func shared_rng(what: String) -> RandomNumberGenerator:
	var r := RandomNumberGenerator.new()
	if online:
		r.seed = hash([floor_seed(), what])
	else:
		r.randomize()
	return r


# The host chose Continue on the results screen
func endless_continue() -> void:
	if online and is_host:
		send({"t": "endless", "level": Test.level})


# CUTSCENES: everyone watches them together

var _dlg_seen := {}               # dialogue line key -> [when someone moved it on, where to]


# We moved a line of dialogue on
func dialogue_advanced(key: String, next_id := "") -> void:
	if online and key != "":
		send({"t": "dadv", "k": key, "to": next_id})


# Has someone already moved this line on
func dialogue_heard(key: String):
	var seen = _dlg_seen.get(key)
	if seen == null or _now() - float(seen[0]) > 90.0:
		return null
	return seen[1]


# The host takes everyone into a cutscene scene
func host_goes_to(path: String) -> void:
	if online and is_host:
		send({"t": "goscene", "path": path, "level": Test.level, "final": Test.final})


var _vision_at := -100.0          # when the rest tree's vision last started here
var _vision_from_net := false
var _skip_until := -1.0           # another player skipped a cutscene
var _skip_from_net := false


# A cutscene's SKIP button was pressed here
func cutscene_skipped() -> void:
	if online and not _skip_from_net:
		send({"t": "cutskip"})


# Press this screen's SKIP button for them, if there's one up
func _apply_skip() -> bool:
	for b in get_tree().get_nodes_in_group("cutscene_balloon"):
		var button := b.get_node_or_null("Button") as Button
		if button and button.is_visible_in_tree() and not button.disabled:
			_skip_until = -1.0
			_skip_from_net = true
			button.pressed.emit()
			_skip_from_net = false
			return true
	return false


# SOUNDS: what our character plays, the others hear from where it is

var _snd_root: Node = null
var _snd_nodes: Array = []
var _snd_scan := 0.0
var _snd_state := {}          # player node -> [was playing, where it was]
var _snd_cache := {}          # path -> AudioStream

# Called every frame with our character
func watch_sounds(root: Node, delta: float) -> void:
	if not online or root == null or not is_instance_valid(root):
		return
	_snd_scan -= delta
	if root != _snd_root or _snd_scan <= 0.0:
		_snd_root = root
		_snd_scan = 1.0
		_snd_nodes = root.find_children("*", "AudioStreamPlayer", true, false) \
				+ root.find_children("*", "AudioStreamPlayer2D", true, false) \
				+ root.find_children("*", "AudioStreamPlayer3D", true, false)
	var out := []
	for n in _snd_nodes:
		if not is_instance_valid(n) or n.has_meta("local_only"):
			continue
		var was: Array = _snd_state.get(n, [false, 0.0])
		var playing: bool = n.playing
		var at: float = n.get_playback_position() if playing else 0.0
		var path: String = (n.stream.resource_path if n.stream.resource_path != "" else str(n.stream.get_meta("cc_path", ""))) if n.stream else ""
		if playing and path != "" and (not was[0] or at + 0.05 < float(was[1])):
			out.append([path, snappedf(n.pitch_scale, 0.01), snappedf(n.volume_db, 0.1), str(n.bus)])
		_snd_state[n] = [playing, at]
	if not out.is_empty():
		send({"t": "sfx", "s": out.slice(0, 6)})


# A sound someone else's character made
func heard_sound(s: Array, player_node: Node) -> Node:
	var path := str(s[0])
	if path.begins_with("cc:"):
		_snd_cache[path] = CustomCharacters.sound(path)   # a custom character's voice line
	elif not _snd_cache.has(path):
		_snd_cache[path] = load(path) if ResourceLoader.exists(path) else null
	if _snd_cache[path] == null:
		return null
	var p: Node
	if player_node is Node3D:
		var p3 := AudioStreamPlayer3D.new()
		p3.unit_size = 6.0
		p3.max_distance = 45.0
		p = p3
	else:
		var p2 := AudioStreamPlayer2D.new()
		p2.max_distance = 5000.0   # the others are heard from well off screen
		p2.attenuation = 0.5       # and fade gently with distance
		p = p2
	p.stream = _snd_cache[path]
	p.pitch_scale = maxf(float(s[1]), 0.01)
	p.volume_db = float(s[2])
	p.bus = str(s[3]) if AudioServer.get_bus_index(str(s[3])) != -1 else "Master"
	p.set_meta("local_only", true)   # never sent back out
	player_node.add_child(p)
	p.play()
	p.finished.connect(p.queue_free)
	return p


# IN STEP: every message carries the sender's clock

const SHOW_BEHIND_MIN := 0.07   # seconds behind the newest update we keep, at least
const SHOW_BEHIND_MAX := 0.3
var _clock := {}                # player id -> {"off"


# Every message from another player
func _note_clock(id: int, ts: float) -> void:
	var gap := _now() - ts
	if not _clock.has(id):
		_clock[id] = {"off": gap, "jit": 0.02}
		return
	var c: Dictionary = _clock[id]
	if gap < c.off:
		c.off = gap
	else:
		c.off += (gap - c.off) * 0.002
	c.jit = lerpf(c.jit, gap - c.off, 0.05)


# The moment of theirs to show now, on their clock
func show_time(id: int) -> float:
	if not _clock.has(id):
		return -1.0
	var c: Dictionary = _clock[id]
	var behind := clampf(1.0 / SEND_RATE + 0.02 + c.jit * 2.0, SHOW_BEHIND_MIN, SHOW_BEHIND_MAX)
	return _now() - c.off - behind


# Keep an update in a list of them, oldest first
static func buffer_add(buf: Array, m: Dictionary) -> void:
	var ts := float(m.get("ts", 0.0))
	var i := buf.size()
	while i > 0 and float(buf[i - 1].ts) > ts:
		i -= 1
	if i > 0 and is_equal_approx(float(buf[i - 1].ts), ts):
		return
	buf.insert(i, m)
	while buf.size() > 40:
		buf.pop_front()


# The two updates either side of time t, and how far between them
static func buffer_at(buf: Array, t: float) -> Array:
	if buf.is_empty():
		return []
	# Drop the ones we're well past
	while buf.size() > 2 and float(buf[1].ts) <= t:
		buf.pop_front()
	var a: Dictionary = buf[0]
	if t <= float(a.ts) or buf.size() == 1:
		return [a, a, 0.0]
	var b: Dictionary = buf[1]
	var span := maxf(float(b.ts) - float(a.ts), 0.001)
	var f := (t - float(a.ts)) / span
	if f > 1.0:
		f = minf(f, 1.0 + 0.1 / span)   # up to a tenth of a second ahead
	return [a, b, f]


# Called by the level-end fade when a floor ends
func floor_ended() -> bool:
	if not online:
		return true
	if is_host:
		var lg = load("res://Scripts/Level/level_generator.gd")
		send({"t": "next", "level": Test.level, "rest_done": lg.rest_done_level,
				"rest": Test.rest, "final": Test.final, "rot": Test.boss_rotation_order})
		return true
	if _end_allowed:
		_end_allowed = false
		return true
	return false


func _on_next(m: Dictionary) -> void:
	if not online or is_host:
		return
	var lg = load("res://Scripts/Level/level_generator.gd")
	Test.level = int(m.level)
	lg.rest_done_level = int(m.rest_done)
	Test.rest = bool(m.rest)
	Test.final = bool(m.final)
	Test.boss_rotation_order = Array(m.rot)
	_end_allowed = true
	Test.end = true
	_stop_music_for_rest()


# IN GAME: SENDING OUR PLAYER, SHOWING THE OTHERS

# Voice chat in the levels
func voice_volume(id: int) -> float:
	if _scene == null or not _scene.scene_file_path.ends_with("test3.tscn") or not _puppets.has(id):
		return 1.0
	var me := _local_player()
	var them: Node2D = _puppets[id].node
	if me == null or not is_instance_valid(them):
		return 1.0
	return 1.0 - smoothstep(350.0, 2600.0, me.global_position.distance_to(them.global_position))


func _local_player() -> Node2D:
	var pc := _scene.find_child("PlayerController", true, false) if _scene else null
	if pc and pc.get("current_character"):
		return pc.current_character
	return null


func _update_game(delta: float) -> void:
	var cs := get_tree().current_scene
	if cs != _scene:
		_scene = cs
		_puppets.clear()   # the old scene freed them
		_goal_left = -1.0
		_goal_done = false
		_at_goal.clear()
		_down.clear()
		_exe_caught.clear()
		_exe_called = false
		_over_shown = false
		_goal_label = null
		_gen_cache = null
		_miku_holder = 0
		_spectate_cam = null
		_spectate_saved = {}
		_my_tag = null
		spectating = false
	if _scene == null or not _scene.scene_file_path.ends_with("test3.tscn"):
		return
	var me := _local_player()
	# Our own tag, so you can tell which character is you
	if me:
		if _my_tag == null or not is_instance_valid(_my_tag):
			_my_tag = _new_tag(my_id)
		_my_tag.visible = me.visible and not spectating
		_my_tag.global_position = me.global_position + Vector2(-_my_tag.size.x * 0.5, -TAG_ABOVE)
		_show_mic(_my_tag, my_id)
	# Send our player
	_send_timer -= delta
	if me and _send_timer <= 0.0:
		_send_timer = 1.0 / SEND_RATE
		var sp := me.get_node_or_null("Sprite2D") as Sprite2D
		if sp and sp.texture:
			var st := {"t": "st", "l": Test.level, "x": snappedf(me.global_position.x, 0.1), "y": snappedf(me.global_position.y, 0.1),
					"r": snappedf(me.rotation, 0.01), "tx": sp.texture.resource_path, "h": sp.hframes, "v": sp.vframes,
					"f": sp.frame, "fh": sp.flip_h, "px": sp.position.x, "py": sp.position.y, "sx": sp.scale.x, "sy": sp.scale.y,
					"sr": snappedf(sp.rotation, 0.01), "vis": me.visible and (not spectating or bool(me.get("_down_dying"))), "fx": _visible_effects(me),
					"fl": bool(me.get("flying")),   # flying or gliding
					"air": me is CharacterBody2D and not (me as CharacterBody2D).is_on_floor()}   # for the shared trick chain
			# The death moves the picture by its offset and flashes it red, so those go too (only when used)
			if sp.offset != Vector2.ZERO:
				st.ox = snappedf(sp.offset.x, 0.1)
				st.oy = snappedf(sp.offset.y, 0.1)
			if sp.modulate != Color.WHITE:
				st.md = sp.modulate.to_html(false)
			send(st)
	watch_sounds(me, delta)
	_update_goal_countdown(delta)
	_update_carried_miku()
	boss_sync.update(delta)
	# Move the puppets smoothly towards their latest positions
	for id in _puppets:
		var p: Dictionary = _puppets[id]
		var node: Node2D = p.node
		if not is_instance_valid(node):
			continue
		var at := buffer_at(p.get("buf", []), show_time(id))
		if not at.is_empty():
			# Exactly where they were a moment ago, between two of their updates
			var a: Dictionary = at[0]
			var b: Dictionary = at[1]
			var f: float = at[2]
			p.target = Vector2(float(a.x), float(a.y)).lerp(Vector2(float(b.x), float(b.y)), f)
			if Vector2(float(a.x), float(a.y)).distance_to(Vector2(float(b.x), float(b.y))) > 600.0:
				p.target = Vector2(float(b.x), float(b.y)) if f >= 0.5 else Vector2(float(a.x), float(a.y))   # a jump across the map
			node.global_position = p.target
			_show_state(p, a if f < 0.5 else b)
			node.rotation = lerp_angle(float(a.r), float(b.r), clampf(f, 0.0, 1.0))
			# The picture's own spin and offset in between too, so a death fall looks smooth
			var psp := node.get_node_or_null("Sprite2D") as Sprite2D
			if psp and a.get("tx") == b.get("tx"):
				var fc := clampf(f, 0.0, 1.0)
				psp.rotation = lerp_angle(float(a.get("sr", 0.0)), float(b.get("sr", 0.0)), fc)
				psp.offset = Vector2(float(a.get("ox", 0.0)), float(a.get("oy", 0.0))).lerp(Vector2(float(b.get("ox", 0.0)), float(b.get("oy", 0.0))), fc)
		else:
			node.global_position = node.global_position.lerp(p.target, clampf(delta * 15.0, 0.0, 1.0))
			if node.global_position.distance_to(p.target) > 600.0:
				node.global_position = p.target
		if p.has("grab") and is_instance_valid(p.grab):
			p.grab.global_position = node.global_position
		var tag: Label = p.tag
		tag.visible = node.visible
		tag.global_position = node.global_position + Vector2(-tag.size.x * 0.5, -TAG_ABOVE)
		_show_mic(tag, id)
	# Spectating: the camera follows the host
	if spectating and _spectate_cam:
		var watch := _watch_target()
		if watch:
			_spectate_cam.global_position = watch.global_position


# The character's effect sprites showing right now, as [name, frame, alpha]
func _visible_effects(me: Node2D) -> Array:
	var out := []
	for c in _effect_nodes(me):
		var ci := c as CanvasItem
		if ci.is_visible_in_tree() and ci.modulate.a * ci.self_modulate.a > 0.05:
			out.append([str(me.get_path_to(c)), int(c.get("frame")), snappedf(ci.modulate.a, 0.05)])
	return out


# A character's effect sprites
func _effect_nodes(character: Node) -> Array:
	var out := []
	for c in character.get_children():
		if (c is Sprite2D or c is AnimatedSprite2D) and not c.name in FX_SKIP:
			out.append(c)
	var body := character.get_node_or_null("Sprite2D")
	if body:
		for c in body.get_children():
			if c is Sprite2D or c is AnimatedSprite2D:
				out.append(c)
	return out


func _on_state(m: Dictionary) -> void:
	if not online or _scene == null or not _scene.scene_file_path.ends_with("test3.tscn"):
		return
	var id := int(m.from)
	if int(m.get("l", -1)) != Test.level:
		_remove_puppet(id)   # they're on another floor
		return
	if not _puppets.has(id):
		if not _make_puppet(id):
			return
	var p: Dictionary = _puppets[id]
	if m.has("ts"):
		if not p.has("buf"):
			p.buf = []
		buffer_add(p.buf, m)
		return
	p.target = Vector2(float(m.x), float(m.y))
	_show_state(p, m)


# How a player looked in one of their updates
func _show_state(p: Dictionary, m: Dictionary) -> void:
	if is_same(p.get("shown", null), m):
		return
	p.shown = m
	var node: Node2D = p.node
	# Flying or gliding
	node.set("flying", bool(m.get("fl", false)) and bool(m.vis))
	node.rotation = float(m.r)
	node.visible = bool(m.vis)
	var sp := node.get_node_or_null("Sprite2D") as Sprite2D
	if sp:
		var tex_path := str(m.tx)
		if sp.texture == null or sp.texture.resource_path != tex_path:
			if ResourceLoader.exists(tex_path):
				sp.texture = load(tex_path)
		sp.hframes = maxi(1, int(m.h))
		sp.vframes = maxi(1, int(m.v))
		sp.frame = clampi(int(m.f), 0, sp.hframes * sp.vframes - 1)
		sp.flip_h = bool(m.fh)
		sp.position = Vector2(float(m.px), float(m.py))
		sp.scale = Vector2(float(m.sx), float(m.sy))
		sp.rotation = float(m.sr)
		sp.offset = Vector2(float(m.get("ox", 0.0)), float(m.get("oy", 0.0)))
		sp.modulate = Color.html(str(m.md)) if m.has("md") else Color.WHITE
	# Effect sprites
	var shown := {}
	for e in m.get("fx", []):
		shown[str(e[0])] = e
	for c in _effect_nodes(node):
		var ci := c as CanvasItem
		var key := str(node.get_path_to(c))
		if shown.has(key):
			var e: Array = shown[key]
			ci.visible = true
			ci.modulate.a = float(e[2])
			c.set("frame", int(e[1]))
		else:
			ci.visible = false


func _make_puppet(id: int) -> bool:
	var char_name: String = peers[id]["char"] if peers.has(id) else "Sonic"
	var scene := Content.character_scene(char_name)
	if scene == null:
		scene = Content.characters()[0].scene
	var node := scene.instantiate() as Node2D
	# Just for show
	node.process_mode = Node.PROCESS_MODE_DISABLED
	if node is CollisionObject2D:
		(node as CollisionObject2D).collision_layer = 0
		(node as CollisionObject2D).collision_mask = 0
	for g in node.get_groups():
		node.remove_from_group(g)
	# Nothing but the character itself until the player's updates say otherwise
	for c in node.find_children("*", "CanvasItem", true, false):
		if c.name != "Sprite2D" or c.get_parent() != node:
			(c as CanvasItem).visible = false
	node.scale = Vector2(125, 125)
	node.z_index = 5
	node.name = "OnlinePlayer%d" % id
	_scene.add_child(node)
	var tag := _new_tag(id)
	# Something to grab when they fly or glide
	var grab := Area2D.new()
	grab.name = "OnlineGrab%d" % id
	grab.add_to_group("net_grab")
	grab.set_meta("puppet", node)
	grab.monitoring = false
	grab.monitorable = true
	var shape := CollisionShape2D.new()
	var circle := CircleShape2D.new()
	circle.radius = GRAB_RADIUS
	shape.shape = circle
	grab.add_child(shape)
	_scene.add_child(grab)
	_puppets[id] = {"node": node, "tag": tag, "target": Vector2.ZERO, "grab": grab}
	return true


# A custom character reached us
func _on_custom_arrived(char_id: String) -> void:
	for id in peers:
		if str(peers[id].get("char", "")) == char_id:
			_remove_puppet(int(id))   # made again as it with their next update
	peers_changed.emit()


func _remove_puppet(id: int) -> void:
	if not _puppets.has(id):
		return
	var p: Dictionary = _puppets[id]
	if is_instance_valid(p.node):
		p.node.queue_free()
	if is_instance_valid(p.tag):
		p.tag.queue_free()
	if p.has("grab") and is_instance_valid(p.grab):
		p.grab.queue_free()
	_puppets.erase(id)


func _clear_puppets() -> void:
	for id in _puppets.keys():
		_remove_puppet(id)


# A coloured "1P".."4P" label over a character A mic over the player tag
func _show_mic(tag: Label, id: int) -> void:
	var mic := tag.get_node_or_null("Mic") as TextureRect
	if mic == null:
		mic = TextureRect.new()
		mic.name = "Mic"
		mic.texture = voice.mic_texture()
		mic.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		mic.stretch_mode = TextureRect.STRETCH_SCALE
		mic.size = Vector2(9, 13) * MIC_SCALE
		mic.position = Vector2((tag.size.x - mic.size.x) * 0.5, -mic.size.y - 2.0)
		mic.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tag.add_child(mic)
	mic.visible = tag.visible and voice.is_speaking(id)


func _new_tag(id: int) -> Label:
	var tag := Label.new()
	tag.text = "%dP" % id
	tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tag.add_theme_font_size_override("font_size", 40)
	tag.add_theme_color_override("font_color", TAG_COLORS[clampi(id - 1, 0, TAG_COLORS.size() - 1)])
	tag.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	tag.add_theme_constant_override("outline_size", 12)
	tag.size = Vector2(120, 56)
	tag.z_index = 110
	tag.z_as_relative = false
	tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_scene.add_child(tag)
	return tag


# SPECTATING

# Called by player_base.gd instead of a game over
func player_died(player: Node2D) -> bool:
	if not online:
		return false
	_down[my_id] = true
	send({"t": "down"})
	if _all_down():
		_over_shown = true
		return false   # everyone's down
	_watch_others(player)
	return true


# 2011X online: summoned by anyone, it comes for everyone
var _exe_caught := {}
var _exe_called := false


# We summoned it
func call_exe() -> void:
	if online and not _exe_called:
		_exe_called = true
		send({"t": "exe"})


# It caught our player
func exe_caught(player: Node2D) -> bool:
	if not online:
		return false
	_exe_caught[my_id] = true
	send({"t": "exec"})
	if _all_out():
		return false
	_watch_others(player)
	return true


# Everyone caught by it or down
func _all_out() -> bool:
	for id in peers:
		if not _down.has(int(id)) and not _exe_caught.has(int(id)):
			return false
	return true


# Out of play for the rest of the floor
func _watch_others(player: Node2D) -> void:
	spectating = true
	_check_everyone_at_goal()
	# Remember how the player was, so revive_all() can put it back
	var saved := {"player": player}
	if player is CollisionObject2D:
		saved["layer"] = (player as CollisionObject2D).collision_layer
	if not player.get("_down_dying"):
		player.visible = false   # (a death plays first, then it hides itself)
	player.set_physics_process(false)
	if player is CollisionObject2D:
		(player as CollisionObject2D).collision_layer = 0
	# Take the camera away from our character and follow the host
	var cam := player.get_node_or_null("Camera2D") as Camera2D
	if cam == null:
		for c in player.get_children():
			if c is Camera2D:
				cam = c
	if cam:
		saved["cam"] = cam
		saved["cam_pos"] = cam.position   # local to the player, before it is reparented
		saved["cam_mode"] = cam.process_mode
		var gp := cam.global_position
		cam.reparent(_scene)
		cam.global_position = gp
		cam.process_mode = Node.PROCESS_MODE_ALWAYS
		_spectate_cam = cam
	_spectate_saved = saved


# Everyone who was down comes back (used when Flowery's phase 2 starts).
# Every machine calls this at the same moment, so each one revives its own player and forgets who was down.
func revive_all() -> void:
	if not online:
		return
	_down.clear()
	_exe_caught.clear()
	var saved := _spectate_saved
	_spectate_saved = {}
	var was_spectating := spectating
	spectating = false
	_spectate_cam = null
	if not was_spectating:
		return
	var player = saved.get("player")
	if player == null or not is_instance_valid(player):
		return
	# The camera goes back on the player. It is not made current: the arena camera stays in charge.
	var cam = saved.get("cam")
	if cam != null and is_instance_valid(cam):
		cam.reparent(player)
		cam.position = saved.get("cam_pos", Vector2.ZERO)
		cam.process_mode = saved.get("cam_mode", Node.PROCESS_MODE_INHERIT)
	player.visible = true
	player.set_physics_process(true)
	if player is CollisionObject2D and saved.has("layer"):
		(player as CollisionObject2D).collision_layer = int(saved["layer"])
	if player.get("_down_dying") != null:
		player.set("_down_dying", false)
	# Hook for the player's own script (health, death flags, animation)
	if player.has_method("net_revive"):
		player.net_revive()
	elif player.has_method("revive"):
		player.revive()


# Someone brought just us back (net_team.gd): back in the game where they found our ghost
func revive_me(at: Vector2) -> void:
	if not online or not spectating:
		return
	_down.erase(my_id)
	send({"t": "up"})
	var saved := _spectate_saved
	_spectate_saved = {}
	spectating = false
	_spectate_cam = null
	var player = saved.get("player")
	if player == null or not is_instance_valid(player):
		return
	var cam = saved.get("cam")
	if cam != null and is_instance_valid(cam):
		cam.reparent(player)
		cam.position = saved.get("cam_pos", Vector2.ZERO)
		cam.process_mode = saved.get("cam_mode", Node.PROCESS_MODE_INHERIT)
		if cam is Camera2D:
			(cam as Camera2D).make_current()
	player.visible = true
	if player is CollisionObject2D and saved.has("layer"):
		(player as CollisionObject2D).collision_layer = int(saved["layer"])
	if player.has_method("net_revive_at"):
		player.net_revive_at(at)


func _all_down() -> bool:
	for id in peers:
		if not _down.has(int(id)) and not _exe_caught.has(int(id)):
			return false
	return not _down.is_empty()


# While down: the first player still playing
func _watch_target() -> Node2D:
	var ids := _puppets.keys()
	ids.sort()
	for id in ids:
		if not _down.has(int(id)) and is_instance_valid(_puppets[id].node):
			return _puppets[id].node
	for id in ids:
		if is_instance_valid(_puppets[id].node):
			return _puppets[id].node
	return null


func _show_banner(text: String) -> void:
	var layer := CanvasLayer.new()
	layer.layer = 20
	_scene.add_child(layer)
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 32)
	l.add_theme_color_override("font_color", Color(1, 1, 1))
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	l.add_theme_constant_override("outline_size", 10)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.size = Vector2(1600, 60)
	l.position = Vector2(0, 600)
	layer.add_child(l)


# SHARED LEVEL OBJECTS: RINGS, ENEMIES, MIKU

func _level_gen() -> Node:
	if _gen_cache and is_instance_valid(_gen_cache):
		return _gen_cache
	if _scene == null:
		return null
	for n in _scene.find_children("*", "Node2D", true, false):
		var sc: Script = n.get_script()
		if sc and sc.resource_path.ends_with("level_generator.gd"):
			_gen_cache = n
			return n
	return null


# A name for a level object that's the same on every player's machine
func obj_id(node: Node) -> String:
	var gen := _level_gen()
	if gen and "chunks" in gen:
		var chunks: Array = gen.chunks
		for i in chunks.size():
			var c = chunks[i]
			if is_instance_valid(c) and c.is_ancestor_of(node):
				return "c%d:%s" % [i, c.get_path_to(node)]
	return "s:%s" % _scene.get_path_to(node) if _scene else ""


func _obj(id: String) -> Node:
	if _scene == null:
		return null
	if id.begins_with("c"):
		var gen := _level_gen()
		if gen == null or not "chunks" in gen:
			return null
		var i := int(id.substr(1, id.find(":") - 1))
		var chunks: Array = gen.chunks
		if i < 0 or i >= chunks.size() or not is_instance_valid(chunks[i]):
			return null
		return chunks[i].get_node_or_null(NodePath(id.substr(id.find(":") + 1)))
	return _scene.get_node_or_null(NodePath(id.substr(2)))


# This machine collected a ring / defeated an enemy
func obj_gone(node: Node, kind: String) -> void:
	if not online or applying_remote or not is_instance_valid(node):
		return
	send({"t": "obj", "k": kind, "id": obj_id(node)})


func _on_obj(m: Dictionary) -> void:
	var n := _obj(str(m.get("id", "")))
	if n and n.has_method("net_remove"):
		applying_remote = true
		n.net_remove(str(m.get("k", "")))
		applying_remote = false


# Miku: picked up, thrown, dropped, saved or knocked off on this machine
func miku_event(miku: Node2D, e: String, extra: Dictionary = {}) -> void:
	if not online or applying_remote or not is_instance_valid(miku):
		return
	if miku.has_meta("net_remote_throw"):
		miku.remove_meta("net_remote_throw")   # ours now
	var msg := {"t": "miku", "e": e, "x": snappedf(miku.global_position.x, 0.1), "y": snappedf(miku.global_position.y, 0.1)}
	msg.merge(extra)
	send(msg)


func _miku_node() -> Node2D:
	if _scene == null:
		return null
	var saved := preload("res://Scripts/Effects/miku_saved.gd")
	for n in get_tree().get_nodes_in_group("item") + get_tree().get_nodes_in_group("Miku"):
		if n is Node2D and saved.is_rescue(n) and "is_being_held" in n and not n.is_queued_for_deletion():
			return n
	var gen := _level_gen()
	if gen:
		for n in gen.get_children():
			if n is Node2D and saved.is_rescue(n) and "is_being_held" in n and not n.is_queued_for_deletion():
				return n
	return null


func _on_miku(m: Dictionary) -> void:
	var miku := _miku_node()
	if miku == null:
		return
	applying_remote = true
	match str(m.get("e", "")):
		"held":
			_miku_holder = int(m.get("from", 0))
			if miku.has_meta("net_remote_throw"):
				miku.remove_meta("net_remote_throw")
			miku.set("is_being_held", true)
			miku.set("velocity", Vector2.ZERO)
			miku.set("is_spinning", false)
			miku.rotation = 0.0
			if miku.has_method("set_item_group"):
				miku.set_item_group(false)   # nobody else can pick her up while she's carried
		"free", "throw":
			_miku_holder = 0
			miku.global_position = Vector2(float(m.x), float(m.y))
			if miku.has_method("enable_physics"):
				miku.enable_physics()
			if str(m.e) == "throw":
				# Another player threw her
				miku.set_meta("net_remote_throw", true)
				miku.velocity = Vector2(float(m.get("vx", 0)), float(m.get("vy", 0)))
				if miku.has_method("start_spinning"):
					miku.start_spinning(Vector2(float(m.get("dx", 1)), float(m.get("dy", 0))))
		"saved":
			_miku_holder = 0
			preload("res://Scripts/Effects/miku_saved.gd").save(miku)
		"lost":
			_miku_holder = 0
			if miku.has_method("knock_off"):
				miku.set("spawn_safe", 0.0)
				miku.knock_off(float(m.get("d", 1)))
	applying_remote = false


# Another player is carrying Miku
func _update_carried_miku() -> void:
	if _miku_holder == 0 or not _puppets.has(_miku_holder):
		return
	var miku := _miku_node()
	var holder = _puppets[_miku_holder].node
	if miku and is_instance_valid(holder):
		miku.global_position = holder.global_position + Vector2(0, -30)


# A player on this machine touched the goal
func goal_reached() -> bool:
	if not online:
		return false
	if not _at_goal.has(my_id) and not _goal_done:
		_at_goal[my_id] = true
		_start_goal_countdown(my_id)
		send({"t": "goal"})
		_check_everyone_at_goal()
	return true


# Everyone still playing has reached the goal
func _check_everyone_at_goal() -> void:
	if _goal_left < 0.0 or _goal_done:
		return
	for id in peers:
		if not _at_goal.has(int(id)) and not _down.has(int(id)) and not _exe_caught.has(int(id)):
			return
	_goal_left = 0.0
	_update_goal_countdown(0.0)


func _start_goal_countdown(by: int) -> void:
	if _goal_left >= 0.0 or _goal_done or _scene == null:
		return
	_goal_left = GOAL_WAIT
	_goal_by = by
	var layer := CanvasLayer.new()
	layer.layer = 20
	layer.name = "NetGoalCountdown"
	_scene.add_child(layer)
	_goal_label = Label.new()
	_goal_label.add_theme_font_size_override("font_size", 36)
	_goal_label.add_theme_color_override("font_color", Color(1, 1, 1))
	_goal_label.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	_goal_label.add_theme_constant_override("outline_size", 10)
	_goal_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_goal_label.size = Vector2(1600, 120)
	_goal_label.position = Vector2(0, 560)
	layer.add_child(_goal_label)
	_update_goal_countdown(0.0)


func _update_goal_countdown(delta: float) -> void:
	if _goal_left < 0.0:
		return
	_goal_left -= delta
	if is_instance_valid(_goal_label):
		_goal_label.add_theme_color_override("font_color", TAG_COLORS[(_goal_by - 1) % TAG_COLORS.size()] if _goal_by > 0 else Color.WHITE)
		_goal_label.text = str(maxi(ceili(_goal_left), 0))   # just the count, in their colour
	if _goal_left <= 0.0:
		_goal_left = -1.0
		_goal_done = true
		if is_instance_valid(_goal_label):
			_goal_label.text = ""
		if is_host:
			_finish_floor()


# Host: the countdown ran out, end the floor
func _finish_floor() -> void:
	for g in get_tree().get_nodes_in_group("goal"):
		if g.has_method("finish_level"):
			g.finish_level()
			return
	Test.end = true
	if not Test.rest and not Test.final:
		Test.level += 1
	_stop_music_for_rest()


# Heading to a rest area / boss floor
func _stop_music_for_rest() -> void:
	if Test.level % 4 != 0 or not MusicManager.playing:
		return
	var tween := create_tween()
	tween.tween_property(MusicManager, "volume_db", -80.0, 1.0).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	await tween.finished
	MusicManager.stop()
	Test.musicplaying = false


# Shown when a client reaches the goal before the host
func show_waiting() -> void:
	if _scene and not _scene.has_node("NetWaiting"):
		_show_banner("")
		_scene.get_child(_scene.get_child_count() - 1).name = "NetWaiting"
