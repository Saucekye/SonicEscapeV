extends Node
# Online boss fights

const RATE := 20.0                 # snapshots a second
const HIT_GRACE := 0.8             # seconds a local hit isn't undone by an older snapshot
const ATTACK_GROUPS := ["EnemyProjectile", "Enemy", "enemyattack"]

var net: Node
var _arena: Node = null
var _bosses: Array = []            # boss nodes
var _one_hit: Array = []           # bosses beaten by a single hit
var _one_hit_sent := {}            # client: path -> we told the host we hit it
var _timer := 0.0
# Host: attacks spawned during the fight
var _attacks := {}                 # id -> Node2D
var _next_id := 1
# Clients
var _mirrors := {}                 # attack id -> {"node", "target_xf"}
var _boss_state := {}              # boss path -> {"target", "health", "hit_at", "dead"}
var _connected := false
var _snaps: Array = []             # clients: the host's snapshots, oldest first
var _applied = null                # the snapshot shown right now


func setup(net_node: Node) -> void:
	net = net_node


func _scene() -> Node:
	return get_tree().current_scene


# Called every frame by net.gd while online in a level
func update(delta: float) -> void:
	var arena := _find_arena()
	if arena != _arena:
		_start(arena)
	if _arena == null:
		return
	if net.is_host:
		_timer -= delta
		if _timer <= 0.0:
			_timer = 1.0 / RATE
			_send_snapshot()
	else:
		_client_frame(delta)


func _find_arena() -> Node:
	var cs := _scene()
	if cs == null:
		return null
	for a in get_tree().get_nodes_in_group("boss_arena"):
		if is_instance_valid(a) and cs.is_ancestor_of(a) and not _on_screen_layer(a):
			return a
	return null


# Which arena scene this is, so phase 1 and phase 2 snapshots are never mixed up
func _arena_key() -> String:
	var n := _arena
	while n != null and n.scene_file_path == "":
		n = n.get_parent()
	return n.scene_file_path if n != null else ""


func _on_screen_layer(n: Node) -> bool:
	var p := n.get_parent()
	while p:
		if p is CanvasLayer:
			return true
		p = p.get_parent()
	return false


func _start(arena: Node) -> void:
	_arena = arena
	_bosses.clear()
	_attacks.clear()
	_mirrors.clear()
	_boss_state.clear()
	_snaps.clear()
	_applied = null
	_next_id = 1
	if not _connected:
		get_tree().node_added.connect(_on_node_added)
		_connected = true
	if _arena == null:
		return
	_find_bosses()
	for b in _bosses:
		if _is_local(b):
			b.net_setup(self)
		elif not net.is_host:
			_set_brain(b, false)
	if not net.is_host:
		_watch_triggers()
	print("[Net] boss fight: %d boss(es), %s" % [_bosses.size(), "running them (host)" if net.is_host else "showing the host's"])


# The fight starts when someone walks into the boss's trigger
const TRIGGER_METHOD := "_on_area_2d_area_entered"

func _watch_triggers() -> void:
	for n in _arena.find_children("*", "Area2D", true, false):
		var t := n as Area2D
		if t.area_entered.get_connections().any(func(c): return c.callable.get_method() == TRIGGER_METHOD):
			t.area_entered.connect(_client_trigger.bind(t))


func _client_trigger(area: Area2D, trig: Area2D) -> void:
	if trig.has_meta("net_sent") or not area.is_in_group("Player") or not _is_ours(area.get_parent()):
		return
	trig.set_meta("net_sent", true)
	net.send({"t": "barea", "p": str(_arena.get_path_to(trig))})


func _is_ours(p) -> bool:
	if p == null or p.get("is_player") != true:
		return false
	for id in net._puppets:
		if net._puppets[id].get("node") == p:
			return false
	return true


# (Host) someone walked into a trigger
func on_trigger(m: Dictionary) -> void:
	if not net.is_host or _arena == null:
		return
	var trig := _arena.get_node_or_null(NodePath(str(m.get("p", "")))) as Area2D
	if trig == null or trig.has_meta("net_fired"):
		return
	trig.set_meta("net_fired", true)
	var ours: Area2D = null
	for a in get_tree().get_nodes_in_group("Player"):
		if a is Area2D and _is_ours(a.get_parent()):
			ours = a
			break
	if ours == null:
		return
	for c in trig.area_entered.get_connections():
		if c.callable.get_method() == TRIGGER_METHOD and c.callable.is_valid():
			c.callable.call(ours)   # the bosses check they haven't started already


func _find_bosses() -> void:
	_bosses.clear()
	_one_hit.clear()
	for n in _arena.find_children("*", "", true, false):
		if "health" in n and "max_health" in n and not n.is_queued_for_deletion():
			_bosses.append(n)
		elif "death" in n and "max_health" in n and n.has_method("net_hit"):
			_one_hit.append(n)   # a boss beaten in one hit


# Turn a boss's own AI on or off
func _set_brain(boss: Node, on: bool) -> void:
	boss.set_process(on)
	boss.set_physics_process(on)
	for t in boss.find_children("*", "Timer", true, false):
		(t as Timer).paused = not on


# Bosses that run their own script on every machine (they have net_setup)
func _is_local(b: Node) -> bool:
	return b.has_method("net_setup")


# (Client) the host's boss announced something
func on_boss_event(m: Dictionary) -> void:
	if net.is_host or _arena == null:
		return
	var b := _arena.get_node_or_null(NodePath(str(m.get("p", ""))))
	if b and _is_local(b):
		b.net_event(m)


# (Host) a boss tells the others something
func send_boss_event(b: Node, data: Dictionary) -> void:
	if _arena == null or not net.is_host:
		return
	data["t"] = "bfly"
	data["p"] = str(_arena.get_path_to(b))
	net.send(data)


# Any player's boss to everyone else's
func send_boss_message(b: Node, data: Dictionary) -> void:
	if _arena == null:
		return
	data["t"] = "bmsg"
	data["p"] = str(_arena.get_path_to(b))
	net.send(data)


func on_boss_message(m: Dictionary) -> void:
	if _arena == null:
		return
	var b := _arena.get_node_or_null(NodePath(str(m.get("p", ""))))
	if b and _is_local(b):
		b.net_message(m)


# Attacks: what counts, and keeping track
func _is_attack(n: Node) -> bool:
	if not (n is Node2D) or n.scene_file_path == "" or n.has_meta("net_mirror"):
		return false
	if n.is_in_group("jarona_hitbox"):
		return false   # every machine makes its own
	if "health" in n and "max_health" in n:
		return false   # a boss, not an attack
	for g in ATTACK_GROUPS:
		if n.is_in_group(g):
			return true
	for c in n.find_children("*", "Area2D", true, false):
		for g in ATTACK_GROUPS:
			if c.is_in_group(g):
				return true
	return false


func _on_node_added(n: Node) -> void:
	if _arena == null or not net.online:
		return
	_check_added.call_deferred(n)


func _check_added(n) -> void:   # (untyped: it can be freed by the time this runs)
	if not is_instance_valid(n) or not n.is_inside_tree() or _arena == null:
		return
	if "health" in n and "max_health" in n and _arena.is_ancestor_of(n):
		# A boss arriving mid-fight
		if _is_local(n):
			n.net_setup(self)
		elif not net.is_host:
			_set_brain(n, false)
		return
	if not _is_attack(n):
		return
	if not _scene().is_ancestor_of(n):
		return
	if net.is_host:
		var id := _next_id
		_next_id += 1
		_attacks[id] = n
	else:
		# The host's attacks arrive as copies
		n.queue_free()


# Host: sending
func _send_snapshot() -> void:
	_find_bosses()
	var bosses: Array = []
	for b in _bosses:
		if not is_instance_valid(b):
			continue
		var anims: Array = []
		for ap in ([] if _is_local(b) else b.find_children("*", "AnimationPlayer", true, false)):
			var a := ap as AnimationPlayer
			anims.append([str(b.get_path_to(a)), str(a.current_animation), snappedf(a.current_animation_position, 0.01), a.is_playing()])
		var sprites: Array = []
		for s in ([] if _is_local(b) else b.find_children("*", "", true, false)):
			if s is Sprite2D or s is AnimatedSprite2D:
				var ci := s as Node2D
				sprites.append([str(b.get_path_to(ci)), int(ci.frame), ci.flip_h, ci.flip_v, ci.visible,
						snappedf(ci.position.x, 0.01), snappedf(ci.position.y, 0.01), snappedf(ci.rotation, 0.01),
						str(ci.animation) if ci is AnimatedSprite2D else ""])
		var n2 := b as Node2D
		bosses.append({"p": str(_arena.get_path_to(b)), "h": float(b.health), "m": float(b.max_health),
				"bg": bool(b.get("begin")) if "begin" in b else true,
				"on": b.process_mode != Node.PROCESS_MODE_DISABLED,
				"x": snappedf(n2.global_position.x, 0.1), "y": snappedf(n2.global_position.y, 0.1),
				"r": snappedf(n2.global_rotation, 0.01), "v": n2.visible, "a": anims, "s": sprites,
				"ph": int(b.get("phase")) if "phase" in b else 1,
				"go": bool(b.net_fight_started()) if _is_local(b) else false,
				"mid": bool(b.net_in_middle()) if _is_local(b) else false,
				"st": b.net_state() if _is_local(b) else {}})
	var atk: Array = []
	for id in _attacks.keys():
		var n = _attacks[id]
		if not is_instance_valid(n) or not n.is_inside_tree():
			_attacks.erase(id)
			continue
		var n2 := n as Node2D
		var spr = _first_sprite(n2)
		atk.append([id, n2.scene_file_path, snappedf(n2.global_position.x, 0.1), snappedf(n2.global_position.y, 0.1),
				snappedf(n2.global_rotation, 0.01), snappedf(n2.global_scale.x, 0.01), snappedf(n2.global_scale.y, 0.01),
				n2.visible, int(spr.frame) if spr else 0, spr.flip_h if spr else false])
	var once: Array = []
	for c in _one_hit:
		if is_instance_valid(c):
			once.append([str(_arena.get_path_to(c)), bool(c.get("death")) or c.has_meta("net_beaten")])
	net.send({"t": "boss", "b": bosses, "k": atk, "c": once, "m": _music_playing(), "ar": _arena_key()})


# BOSS MUSIC: started by the boss's own script, which only runs on the host,
# so the host says which music is playing and everyone else plays the same
const MUSIC_MIN_LENGTH := 20.0   # seconds: longer than this counts as music, not a sound effect

func _music_players() -> Array:
	var out := []
	if _arena == null:
		return out
	for n in _arena.find_children("*", "AudioStreamPlayer", true, false):
		var p := n as AudioStreamPlayer
		if p.stream and _is_music(p) and not _in_local_boss(p):
			out.append(p)
	return out

# On the Music bus, from the Music folder, or long enough to be a song
func _is_music(p: AudioStreamPlayer) -> bool:
	return p.bus == &"Music" or p.stream.resource_path.begins_with("res://Music/") or p.stream.get_length() > MUSIC_MIN_LENGTH

# Bosses that run on every machine play their own music
func _in_local_boss(n: Node) -> bool:
	var a := n.get_parent()
	while a and a != _arena:
		if _is_local(a):
			return true
		a = a.get_parent()
	return false

func _music_playing() -> Array:
	var out := []
	for p in _music_players():
		if p.playing:
			out.append([str(_arena.get_path_to(p)), snappedf(p.get_playback_position(), 0.1)])
	return out

# (Client) match the host's boss music
func _apply_music(list: Array) -> void:
	var want := {}
	for e in list:
		want[str(e[0])] = float(e[1])
	for p in _music_players():
		var path := str(_arena.get_path_to(p))
		p.process_mode = Node.PROCESS_MODE_PAUSABLE   # the boss it sits under is switched off on our side
		if want.has(path) and not p.playing:
			p.play(want[path])
		elif not want.has(path) and p.playing:
			p.stop()


func _first_sprite(n: Node) -> Node2D:
	if n is Sprite2D or n is AnimatedSprite2D:
		return n
	for c in n.find_children("*", "", true, false):
		if c is Sprite2D or c is AnimatedSprite2D:
			return c
	return null


# Host: another player hit a boss
func on_hit(m: Dictionary) -> void:
	if not net.is_host or _arena == null:
		return
	var b := _arena.get_node_or_null(NodePath(str(m.get("p", ""))))
	if b and m.get("c", false):
		_beat_one_hit(b)
		return
	if b == null or not ("health" in b) or float(b.health) <= 0.0:
		return
	var amount := float(m.get("n", 1))
	if b.has_method("take_damage"):
		b.take_damage(int(amount) if typeof(b.health) == TYPE_INT else amount)
	else:
		b.health = b.health - (int(amount) if typeof(b.health) == TYPE_INT else amount)
		if b.has_signal("update_health_bar"):
			b.emit_signal("update_health_bar", b.health, b.max_health)
		_start_death(b)


# A one-hit boss was hit on some player's screen
func _beat_one_hit(c: Node) -> void:
	if c.has_meta("net_beaten") or bool(c.get("death")):
		c.set_meta("net_beaten", true)
		return
	c.set_meta("net_beaten", true)
	c.net_hit()


# Some bosses only start dying inside their own hit code
func _start_death(b: Node) -> void:
	if float(b.health) <= 0.0 and b.has_method("start_death") and not bool(b.get("dying")):
		b.start_death()


# Clients: showing the host's fight
func on_snapshot(m: Dictionary) -> void:
	if net.is_host or _arena == null:
		return
	if m.has("ar") and str(m.ar) != _arena_key():
		return   # from the other phase's arena (one machine swapped to phase 2 a moment before the other)
	if m.has("m"):
		_apply_music(m.m)   # straight away, not smoothed
	if not m.has("ts"):
		_apply_snapshot(m)
		return
	# Where everything was in it, to move between snapshots smoothly
	var bp := {}
	for bd in m.get("b", []):
		bp[str(bd.p)] = Vector2(float(bd.x), float(bd.y))
	var kx := {}
	for k in m.get("k", []):
		kx[int(k[0])] = Transform2D(float(k[4]), Vector2(float(k[5]), float(k[6])), 0.0, Vector2(float(k[2]), float(k[3])))
	m["_bp"] = bp
	m["_kx"] = kx
	net.buffer_add(_snaps, m)


# One of the host's snapshots, as it was on their screen
func _apply_snapshot(m: Dictionary) -> void:
	var now := Time.get_ticks_msec() / 1000.0
	for cd in m.get("c", []):
		var c := _arena.get_node_or_null(NodePath(str(cd[0])))
		if c and bool(cd[1]):
			_beat_one_hit(c)   # beaten on the host's game
	for bd in m.get("b", []):
		var path := str(bd.p)
		var b := _arena.get_node_or_null(NodePath(path))
		if b == null:
			continue
		var st: Dictionary = _boss_state.get(path, {"health": float(bd.h), "hit_at": -10.0, "dead": false})
		_boss_state[path] = st
		if st.dead:
			continue
		var n2 := b as Node2D
		# The fight has started on the host's game
		if bool(bd.get("on", true)) and b.process_mode == Node.PROCESS_MODE_DISABLED:
			b.process_mode = Node.PROCESS_MODE_INHERIT
			if not _is_local(b):
				_set_brain(b, false)
		if _is_local(b):
			# It runs itself here: only take the host's health, start and middle point
			st["local"] = true
			_check_our_hits(path, b, st)
			if st.dead:
				continue
			if bool(bd.get("go", false)):
				b.begin_fight()   # only the first call counts
			b.set("phase", int(bd.get("ph", 0)))
			var h := int(bd.h)
			if now - float(st.hit_at) > HIT_GRACE or h < int(b.health):
				st.health = float(h)
				if h != int(b.health):
					b.net_set_health(h)
			if bool(bd.get("mid", false)):
				b.net_start_middle()
			else:
				b.net_apply_state(bd.get("st", {}))
			continue
		if not st.has("brain_off"):
			st["brain_off"] = true
			_set_brain(b, false)
		st["target"] = Vector2(float(bd.x), float(bd.y))
		n2.global_rotation = float(bd.r)
		n2.visible = bool(bd.v)
		# Health: the host's, unless one of our own hits is still on its way to them
		_check_our_hits(path, b, st)
		if st.dead:
			continue
		if "phase" in b:
			b.set("phase", int(bd.get("ph", 1)))   # bosses with more than one phase: the host's
		var host_h := float(bd.h)
		if now - float(st.hit_at) > HIT_GRACE or host_h < float(b.health):
			if not is_equal_approx(float(b.health), host_h):
				b.health = int(host_h) if typeof(b.health) == TYPE_INT else host_h
				if b.has_signal("update_health_bar"):
					b.emit_signal("update_health_bar", b.health, b.max_health)
			st.health = host_h
		if host_h <= 0.0 and _more_phases(b):
			continue   # only the end of a phase: the host starts the next
		if host_h <= 0.0:
			# The host's boss is beaten
			b.health = 0 if typeof(b.health) == TYPE_INT else 0.0
			_die(path, b)
			continue
		# Its intro is over on the host's game
		if "begin" in b and bool(bd.get("bg", true)) and not bool(b.get("begin")):
			b.set("begin", true)
		# ...and its health bar shows here too
		if bool(bd.get("on", true)) and bool(bd.get("bg", true)) and not st.has("ui"):
			st["ui"] = true
			GlobalSignals.disable_boss_ui.emit(false)
			if b.has_signal("update_health_bar"):
				b.emit_signal("update_health_bar", b.health, b.max_health)
		for a in bd.get("a", []):
			var ap := b.get_node_or_null(NodePath(str(a[0]))) as AnimationPlayer
			if ap == null:
				continue
			var anim_name := str(a[1])
			if anim_name == "" or not bool(a[3]):
				if ap.is_playing():
					ap.pause()
				continue
			if not ap.has_animation(anim_name):
				continue
			if ap.current_animation != anim_name or not ap.is_playing():
				ap.play(anim_name)
			if absf(ap.current_animation_position - float(a[2])) > 0.15:
				ap.seek(float(a[2]), true)
		for s in bd.get("s", []):
			var spr := b.get_node_or_null(NodePath(str(s[0]))) as Node2D
			if spr == null:
				continue
			if spr is AnimatedSprite2D and str(s[8]) != "" and (spr as AnimatedSprite2D).sprite_frames \
					and (spr as AnimatedSprite2D).sprite_frames.has_animation(str(s[8])) and str((spr as AnimatedSprite2D).animation) != str(s[8]):
				(spr as AnimatedSprite2D).animation = str(s[8])
			spr.set("frame", int(s[1]))
			spr.set("flip_h", bool(s[2]))
			spr.set("flip_v", bool(s[3]))
			spr.visible = bool(s[4])
			spr.position = Vector2(float(s[5]), float(s[6]))
			spr.rotation = float(s[7])
	if _all_dead():
		return   # the fight's over here
	# Attacks: make, move and remove the copies
	var seen := {}
	for k in m.get("k", []):
		var id := int(k[0])
		seen[id] = true
		var xf := Transform2D(float(k[4]), Vector2(float(k[5]), float(k[6])), 0.0, Vector2(float(k[2]), float(k[3])))
		if not _mirrors.has(id):
			var copy := _make_copy(str(k[1]))
			if copy == null:
				continue
			copy.global_transform = xf
			_mirrors[id] = {"node": copy, "target_xf": xf}
		var mi: Dictionary = _mirrors[id]
		mi.target_xf = xf
		var node: Node2D = mi.node
		if is_instance_valid(node):
			node.visible = bool(k[7])
			var spr = _first_sprite(node)
			if spr:
				spr.set("frame", int(k[8]))
				spr.set("flip_h", bool(k[9]))
	for id in _mirrors.keys():
		if not seen.has(id):
			var node = _mirrors[id].node
			if is_instance_valid(node):
				node.queue_free()
			_mirrors.erase(id)


# Our hits: tell the host
func _check_our_hits(path: String, b: Node, st: Dictionary) -> void:
	if st.dead:
		return
	if float(b.health) < float(st.health) - 0.001:
		var amount := float(st.health) - float(b.health)
		net.send({"t": "bhit", "p": path, "n": amount})
		st.health = float(b.health)
		st.hit_at = Time.get_ticks_msec() / 1000.0
	if float(b.health) <= 0.0 and not _more_phases(b):
		_die(path, b)   # we landed the last hit


# A boss beaten in phase 1 that comes back (Super Silver)
func _more_phases(b: Node) -> bool:
	return b.has_method("net_more_phases") and b.net_more_phases()


func _all_dead() -> bool:
	if _boss_state.is_empty():
		return false
	for path in _boss_state:
		if not _boss_state[path].dead:
			return false
	return true


func _die(path: String, b: Node) -> void:
	var st: Dictionary = _boss_state[path]
	if st.dead:
		return
	st.dead = true
	_set_brain(b, true)
	_start_death(b)
	for id in _mirrors:   # its attacks go with it
		if is_instance_valid(_mirrors[id].node):
			_mirrors[id].node.queue_free()
	_mirrors.clear()


func _make_copy(scene_path: String) -> Node2D:
	if not ResourceLoader.exists(scene_path):
		return null
	var copy := (load(scene_path) as PackedScene).instantiate() as Node2D
	if copy == null:
		return null
	copy.set_meta("net_mirror", true)
	# Just a copy: its own script doesn't run, but its hitboxes stay
	copy.process_mode = Node.PROCESS_MODE_DISABLED
	var cos: Array = copy.find_children("*", "CollisionObject2D", true, false)
	if copy is CollisionObject2D:
		cos.append(copy)
	for co in cos:
		(co as CollisionObject2D).disable_mode = CollisionObject2D.DISABLE_MODE_KEEP_ACTIVE
	_scene().add_child(copy)
	return copy


func _client_frame(delta: float) -> void:
	var k := clampf(delta * 14.0, 0.0, 1.0)
	# The fight exactly as it was on the host's screen a moment ago
	var at: Array = net.buffer_at(_snaps, net.show_time(1)) if not _snaps.is_empty() else []
	if not at.is_empty():
		var a: Dictionary = at[0]
		var b: Dictionary = at[1]
		var f: float = at[2]
		var near: Dictionary = a if f < 0.5 else b
		if not is_same(near, _applied):
			_applied = near
			_apply_snapshot(near)
		for path in _boss_state:
			var st: Dictionary = _boss_state[path]
			if a._bp.has(path) and b._bp.has(path):
				st.target = (a._bp[path] as Vector2).lerp(b._bp[path], f)
		for id in _mirrors:
			var mi: Dictionary = _mirrors[id]
			if a._kx.has(id) and b._kx.has(id):
				var xa: Transform2D = a._kx[id]
				var xb: Transform2D = b._kx[id]
				var xf := xa.interpolate_with(xb, clampf(f, 0.0, 1.0))
				xf.origin = xa.origin.lerp(xb.origin, f)
				mi.target_xf = xf
		k = 1.0   # right there, not catching up
	# A one-hit boss we beat here
	for c in _one_hit:
		if is_instance_valid(c) and bool(c.get("death")) and not c.has_meta("net_beaten"):
			c.set_meta("net_beaten", true)
			net.send({"t": "bhit", "p": str(_arena.get_path_to(c)), "c": true})
	for path in _boss_state:
		var st: Dictionary = _boss_state[path]
		if st.has("local"):
			var own := _arena.get_node_or_null(NodePath(path))
			if own and not st.dead:
				_check_our_hits(path, own, st)
			continue   # never moved from here
		if st.dead or not st.has("target"):
			continue
		var b := _arena.get_node_or_null(NodePath(path)) as Node2D
		if b == null:
			continue
		var target: Vector2 = st.target
		b.global_position = target if b.global_position.distance_to(target) > 800.0 else b.global_position.lerp(target, k)
		_check_our_hits(path, b, st)
	for id in _mirrors:
		var mi: Dictionary = _mirrors[id]
		var node = mi.node
		if is_instance_valid(node):
			var xf: Transform2D = mi.target_xf
			if node.global_position.distance_to(xf.origin) > 600.0:
				node.global_transform = xf
			else:
				node.global_transform = node.global_transform.interpolate_with(xf, k)
