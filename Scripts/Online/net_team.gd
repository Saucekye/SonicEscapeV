extends Node
# Online versions of the co-op extras (local co-op is coop_team.gd). Each machine runs its own player,
# so everything here is messages ("tm_..."):
# - Team throw: next to someone on the ground, Trick picks them up, Trick again throws them.
# - Shared trick chain: while someone close by is in the air (their updates say so), your chain is shared
#   and counts double (player_base.team_chain_alive). Tricks at the same moment are a SYNC.
# - Revive: someone going down leaves a ghost on everyone's screen; touch it with 10 rings to bring them back.
# - Race: who's ahead, over everyone's head. At the goal: the winner and the floor's MVPs.
# - Ring steal: boosting into someone knocks 3 of their rings to you (if both have it on in Settings).

const FONT := preload("res://Fonts/diest64.ttf")
const PX := 1.125
const SPARKLE := preload("res://Sounds/SonicSFX/sparklesfx.MP3")
const RING_SOUND := preload("res://Sounds/Obstacles/Rings/ringsfx.MP3")
const THROW_SOUND := preload("res://Sounds/SonicSFX/SA_113.wav")
const TEAM_RANGE := 900.0
const RACE_STEP := 200.0

var net: Node
var _carrying := 0          # the player id we're holding
var _carried_by := 0        # the player id holding us
var _air := {}              # player id -> in the air, from their updates
var _last_anim := ""
var _my_trick := -9.0
var _their_trick := {}      # player id -> when they last tricked
var _ghosts := {}           # player id -> ghost
var _steal_cool := 0.0
var _race := {}             # player id -> {x bucket -> time}
var _race_labels := {}
var _t := 0.0
var _floor := -1
var _stats := {}            # this floor: saves, steals, tricks at start
var _theirs := {}           # player id -> their floor stats, at the goal
var _splashed := false
var _sfx: AudioStreamPlayer


func setup(n: Node) -> void:
	net = n
	_sfx = AudioStreamPlayer.new()
	_sfx.bus = &"SFX" if AudioServer.get_bus_index("SFX") >= 0 else &"Master"
	add_child(_sfx)


func _play(s: AudioStream, pitch := 1.0, db := -4.0) -> void:
	_sfx.stream = s
	_sfx.pitch_scale = pitch
	_sfx.volume_db = db
	_sfx.play()


func _me() -> CharacterBody2D:
	return net._local_player() as CharacterBody2D if net._scene else null


func _puppet(id: int) -> Node2D:
	var p = net._puppets.get(id)
	return p.node if p and is_instance_valid(p.node) else null


func _in_level() -> bool:
	return net.online and net._scene != null and net._scene.scene_file_path.ends_with("test3.tscn")


# Someone close by is in the air (for the shared chain)
func others_in_air_near(at: Vector2) -> bool:
	for id in _air:
		if _air[id] and not net._down.has(id):
			var p := _puppet(id)
			if p and p.visible and p.global_position.distance_to(at) < TEAM_RANGE:
				return true
	return false


func note_state(m: Dictionary) -> void:
	_air[int(m.get("from", 0))] = bool(m.get("air", false))


func _physics_process(delta: float) -> void:
	if not _in_level():
		_carrying = 0
		_carried_by = 0
		return
	if Test.level != _floor:
		_new_floor()
	_t += delta
	var me := _me()
	if me == null:
		return
	_carry_step(me)
	if not net.spectating and not me.get("is_player_dead"):
		_throw_input(me)
		_trick_watch(me)
		_steal_check(me, delta)
		_ghost_touch(me)
	_ghost_step(delta)
	_race_step(me)
	_goal_step(me)


func _new_floor() -> void:
	_floor = Test.level
	for g in _ghosts.values():
		if is_instance_valid(g):
			g.queue_free()
	_ghosts.clear()
	for l in _race_labels.values():
		if is_instance_valid(l):
			l.queue_free()
	_race_labels.clear()
	_race.clear()
	_theirs.clear()
	_splashed = false
	_t = 0.0
	_carrying = 0
	_carried_by = 0
	_stats = {"saves": 0, "steals": 0, "tricks": Test.tricks_done}


# --- Messages ---

func on_message(m: Dictionary) -> void:
	var from := int(m.get("from", 0))
	var me := _me()
	match str(m.t):
		"tm_grab":
			if me and _carrying == 0 and not net.spectating:
				_carried_by = from
				me.set_physics_process(false)
				me.velocity = Vector2.ZERO
				me.motion = Vector2.ZERO
				me.ball = true
				me.ap.play("jump")
		"tm_throw":
			if me and _carried_by == from:
				_release(me, Vector2(float(m.vx), float(m.vy)))
		"tm_hop":
			if _carrying == from:
				_carrying = 0
		"tm_trick":
			_their_trick[from] = _t
			_check_sync(from)
		"tm_bump":
			if me and Test.coop_ring_steal and not me.get("invincible"):
				var n := mini(3, me.my_rings)
				if n > 0:
					me.my_rings -= n
					net.send({"t": "tm_rings", "to": from, "n": n})
					var p := _puppet(from)
					var away := signf(me.global_position.x - (p.global_position.x if p else me.global_position.x - 1.0))
					me.motion = Vector2(away * 700.0, -400.0)
					_pop("-%d" % n, me.global_position + Vector2(0, -90), Color(1.0, 0.85, 0.3))
					_play(RING_SOUND, 0.9)
		"tm_rings":
			if me:
				var n := int(m.n)
				me.my_rings += n
				_stats.steals += n
				_play(RING_SOUND, 1.1)
		"tm_revive":
			if net.spectating and me:
				net.revive_me(Vector2(float(m.x), float(m.y)))
		"tm_ghostgone":
			_remove_ghost(int(m.id))
		"tm_stats":
			_theirs[from] = m


# --- Team throw ---

func _throw_input(me: CharacterBody2D) -> void:
	if _carried_by != 0 or not me.inp_just_pressed("trick"):
		return
	if _carrying != 0:
		var face := -1.0 if me.sprite.flip_h else 1.0
		var v := Vector2(face * 1500.0 + me.motion.x * 0.5, -1000.0)
		if me.inp_pressed("ui_up"):
			v = Vector2(face * 250.0, -2000.0)
		elif me.inp_pressed("ui_down"):
			v = Vector2(face * 300.0, 0.0)
		net.send({"t": "tm_throw", "to": _carrying, "vx": v.x, "vy": v.y})
		_carrying = 0
		_play(THROW_SOUND, 1.2)
		return
	if me.inp_pressed("ui_up") or not me.is_on_floor() or me.held_item != null:
		return   # (up + trick is the light dash / turning back from Super)
	for id in net._puppets:
		var p := _puppet(id)
		if p and p.visible and not net._down.has(id) and p.global_position.distance_to(me.global_position) < 90.0:
			_carrying = id
			net.send({"t": "tm_grab", "to": id})
			_play(SPARKLE, 0.8, -10.0)
			return


func _carry_step(me: CharacterBody2D) -> void:
	if _carrying != 0 and _puppet(_carrying) == null:
		_carrying = 0
	if _carried_by == 0:
		return
	var by := _puppet(_carried_by)
	if by == null or not by.visible:
		_release(me, Vector2(0, -600))
		return
	me.global_position = by.global_position + Vector2(0, -58)
	if me.ap.current_animation != "jump":
		me.ap.play("jump")
	if me.inp_just_pressed("ui_accept"):
		net.send({"t": "tm_hop", "to": _carried_by})
		_release(me, Vector2(0, -900))


func _release(me: CharacterBody2D, v: Vector2) -> void:
	_carried_by = 0
	me.set_physics_process(true)
	me.motion = v
	me.velocity = v
	me.ball = true
	me.falling = true
	me.has_jumped = true
	me.can_stomp = true
	me.can_dash = true
	me.trail.visible = true
	me.ap.play("jump")


# --- Tricks: sync ---

func _trick_watch(me: CharacterBody2D) -> void:
	var anim: String = me.ap.current_animation
	if anim.begins_with("trick") and anim != _last_anim:
		_my_trick = _t
		net.send({"t": "tm_trick"})
		for id in _their_trick.keys():
			_check_sync(id)
	_last_anim = anim


func _check_sync(id: int) -> void:
	var me := _me()
	var p := _puppet(id)
	if me == null or p == null:
		return
	if absf(_my_trick - float(_their_trick.get(id, -9.0))) <= 0.35 and p.global_position.distance_to(me.global_position) < TEAM_RANGE:
		_their_trick[id] = -9.0
		_my_trick = -9.0
		me.my_meter += Test.trick_meter(15.0, me)
		_pop("SYNC!", (me.global_position + p.global_position) * 0.5 + Vector2(0, -110), Color(1.0, 0.9, 0.35))
		_play(SPARKLE, 1.5, -2.0)


# --- Ring steal ---

func _steal_check(me: CharacterBody2D, delta: float) -> void:
	_steal_cool = maxf(_steal_cool - delta, 0.0)
	if not Test.coop_ring_steal or not me.is_boosting or _steal_cool > 0.0:
		return
	for id in net._puppets:
		var p := _puppet(id)
		if p and p.visible and not net._down.has(id) and p.global_position.distance_to(me.global_position) < 60.0:
			_steal_cool = 1.5
			net.send({"t": "tm_bump", "to": id})
			return


# --- Revive ---

func _ghost_step(delta: float) -> void:
	# Somebody down: their ghost where they fell
	for id in net._down:
		if int(id) == net.my_id or _ghosts.has(int(id)):
			continue
		var p := _puppet(int(id))
		if p:
			_ghosts[int(id)] = _make_ghost(p)
	for id in _ghosts.keys():
		var g: Node2D = _ghosts[id]
		if not net._down.has(id) or not is_instance_valid(g):
			_remove_ghost(id)
			continue
		var home: Vector2 = g.get_meta("home")
		var me := _me()
		if me and not net.spectating:
			var d := me.global_position - home
			if d.length() > 900.0:
				home += d.normalized() * minf(400.0 * delta, d.length() - 900.0)
		g.set_meta("home", home)
		g.global_position = (home + Vector2(0, -60 + sin(_t * 3.0) * 6.0)).round()
		var label: Label = g.get_node("Need")
		label.add_theme_color_override("font_color", Color.WHITE if me and me.my_rings >= 10 else Color(1.0, 0.45, 0.45))


func _ghost_touch(me: CharacterBody2D) -> void:
	for id in _ghosts.keys():
		var g: Node2D = _ghosts[id]
		if is_instance_valid(g) and me.my_rings >= 10 and me.global_position.distance_to(g.global_position + Vector2(0, 40)) < 70.0:
			me.my_rings -= 10
			_stats.saves += 1
			var at := g.global_position + Vector2(0, 30)
			net.send({"t": "tm_revive", "to": id, "x": at.x, "y": at.y})
			net.send({"t": "tm_ghostgone", "id": id})
			_pop("SAVED!", g.global_position + Vector2(0, -40), Color(0.5, 1.0, 0.7))
			_play(SPARKLE, 1.2, 0.0)
			_remove_ghost(id)
			return


func _remove_ghost(id: int) -> void:
	if _ghosts.has(id):
		if is_instance_valid(_ghosts[id]):
			_ghosts[id].queue_free()
		_ghosts.erase(id)


func _make_ghost(p: Node2D) -> Node2D:
	var g := Node2D.new()
	g.z_index = 40
	var src := p.get_node_or_null("Sprite2D") as Sprite2D
	if src:
		var spr := Sprite2D.new()
		spr.texture = src.texture
		spr.hframes = src.hframes
		spr.vframes = src.vframes
		spr.frame = src.frame
		spr.scale = src.global_scale
		spr.flip_h = src.flip_h
		spr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		spr.modulate = Color(0.7, 0.85, 1.0, 0.55)
		g.add_child(spr)
	var label := _small_label("10 rings")
	label.name = "Need"
	label.position = Vector2(-18, 30) * PX
	g.add_child(label)
	g.set_meta("home", p.global_position)
	net._scene.add_child(g)
	g.global_position = p.global_position
	return g


# --- Race ---

func _race_step(me: CharacterBody2D) -> void:
	var who := {net.my_id: me}
	for id in net._puppets:
		var p := _puppet(id)
		if p and p.visible and not net._down.has(id):
			who[id] = p
	if who.size() < 2 or Test.in_rest_area or (Test.level > 0 and Test.level % 4 == 0) or Test.floor_done or net.spectating:
		for l in _race_labels.values():
			l.visible = false
		return
	var lead_id = net.my_id
	for id in who:
		if not _race.has(id):
			_race[id] = {}
		var b := int(floor(who[id].global_position.x / RACE_STEP))
		if not _race[id].has(b):
			_race[id][b] = _t
		if who[id].global_position.x > who[lead_id].global_position.x:
			lead_id = id
	for id in who:
		if not _race_labels.has(id):
			_race_labels[id] = _small_label("")
			_race_labels[id].z_index = 110
			_race_labels[id].z_as_relative = false
			net._scene.add_child(_race_labels[id])
		var l: Label = _race_labels[id]
		var gap := 0.0
		if id == lead_id:
			# how far ahead of the next one
			var best := INF
			for o in who:
				if o != id:
					var mark := int(floor(who[o].global_position.x / RACE_STEP))
					best = minf(best, _t - float(_race[id].get(mark, _t)))
			gap = best
		else:
			var mark := int(floor(who[id].global_position.x / RACE_STEP))
			gap = _t - float(_race[lead_id].get(mark, _t))
		l.visible = gap > 0.5
		l.text = ("+%.1f" if id == lead_id else "-%.1f") % gap
		l.add_theme_color_override("font_color", Color(0.5, 1.0, 0.6) if id == lead_id else Color(1.0, 0.5, 0.45))
		l.global_position = (Vector2(who[id].global_position.x - 16.0 * PX, who[id].global_position.y - 120.0) / PX).round() * PX


# --- At the goal: winner and MVPs ---

func _goal_step(me: CharacterBody2D) -> void:
	if _splashed or not Test.floor_done or Test.in_rest_area or (Test.level > 0 and Test.level % 4 == 0):
		return
	_splashed = true
	var mine := {"t": "tm_stats", "tricks": Test.tricks_done - int(_stats.tricks), "rings": me.my_rings, "saves": _stats.saves, "steals": _stats.steals}
	net.send(mine)
	await get_tree().create_timer(1.2).timeout   # everyone's numbers
	if not _in_level():
		return
	var all := _theirs.duplicate()
	all[net.my_id] = mine
	var lines := []
	var winner: int = net._goal_by if net._goal_by > 0 else net.my_id
	lines.append(["%dP WINS THE RACE!" % winner, net.TAG_COLORS[(winner - 1) % net.TAG_COLORS.size()]])
	for k in [["tricks", "Most Tricks: %dP (%d)"], ["rings", "Ring Hoarder: %dP (%d)"]]:
		var best := -1
		var best_n := 0
		for id in all:
			var n := int(all[id].get(k[0], 0))
			if n > best_n:
				best_n = n
				best = int(id)
		if best > 0:
			lines.append([k[1] % [best, best_n], Color.WHITE])
	for id in all:
		if int(all[id].get("saves", 0)) > 0:
			lines.append([tr("Saved Your Friend: %dP") % int(id), Color(0.5, 1.0, 0.7)])
		if int(all[id].get("steals", 0)) > 0:
			lines.append([tr("Ring Thief: %dP (%d)") % [int(id), int(all[id].steals)], Color(1.0, 0.85, 0.3)])
	_splash(lines)


func _splash(lines: Array) -> void:
	var layer := CanvasLayer.new()
	layer.layer = 30
	net._scene.add_child(layer)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	box.anchor_right = 1.0
	box.offset_top = 150
	layer.add_child(box)
	for i in lines.size():
		var l := Label.new()
		l.text = lines[i][0]
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.add_theme_font_override("font", FONT)
		l.add_theme_font_size_override("font_size", 40 if i == 0 else 24)
		l.add_theme_color_override("font_color", lines[i][1])
		l.add_theme_color_override("font_outline_color", Color.BLACK)
		l.add_theme_constant_override("outline_size", 10)
		l.modulate.a = 0.0
		box.add_child(l)
		var tw := l.create_tween()
		tw.tween_interval(0.15 * i)
		tw.tween_property(l, "modulate:a", 1.0, 0.2)
	_play(SPARKLE, 1.0, 0.0)


# --- Bits ---

func _small_label(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", FONT)
	l.add_theme_font_size_override("font_size", 8)
	l.add_theme_color_override("font_outline_color", Color(0.05, 0.05, 0.1))
	l.add_theme_constant_override("outline_size", 2)
	l.scale = Vector2.ONE * PX
	return l


func _pop(text: String, at: Vector2, col: Color) -> void:
	var l := _small_label(text)
	l.add_theme_font_size_override("font_size", 16)
	l.add_theme_color_override("font_color", col)
	l.add_theme_constant_override("outline_size", 4)
	l.z_index = 120
	l.z_as_relative = false
	net._scene.add_child(l)
	l.global_position = ((at - Vector2(text.length() * 8.0 * PX, 0)) / PX).round() * PX
	var tw := l.create_tween()
	tw.tween_property(l, "global_position:y", l.global_position.y - 40.0, 0.7).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(l, "modulate:a", 0.0, 0.25).set_delay(0.45)
	tw.tween_callback(l.queue_free)
