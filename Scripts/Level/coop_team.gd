extends Node2D
# Local co-op extras (added by coop.gd):
# - Team throw: on the ground next to your partner, press Trick to pick them up, Trick again to throw them
#   (hold a direction to aim; up throws them high). The one carried can jump off.
# - Team tricks: tricks at the same moment (close together) are a SYNC: meter for both. (The shared chain
#   itself is in player_base.gd: count_tricks / team_chain_alive.)
# - Revive: going down leaves your ghost behind; your partner touches it with enough rings to bring you back.
# - Race: who's ahead, by how many seconds, over each player's head; the floor's winner at the goal.
# - Ring steal: boosting into your partner knocks a few of their rings to you (Settings > Co-op Ring Steal).
# - Floor MVP: at the goal, who did the most tricks, kept the most rings, saved their friend, stole rings.

@export var throw_speed := Vector2(1500, -1000)   ## a normal throw: forward and up
@export var throw_up := 2000.0                    ## holding up: straight up this fast
@export var pick_range := 90.0                    ## how close to pick your partner up
@export var sync_window := 0.35                   ## tricks this close together are a sync
@export var sync_meter := 15.0                    ## meter each for a sync
@export var revive_rings := 10                    ## what bringing your partner back costs
@export var ghost_follow := 900.0                 ## a ghost drifts after you if you get further than this
@export var steal_rings := 3                      ## rings a boost bump knocks out
@export var race_show := 0.5                      ## only shows a gap bigger than this (seconds)

const FONT := preload("res://Fonts/diest64.ttf")
const PX := 1.125
const P_COLORS := [Color(0.35, 0.6, 1.0), Color(1.0, 0.3, 0.3)]
const RING_SOUND := preload("res://Sounds/Obstacles/Rings/ringsfx.MP3")
const SPARKLE := preload("res://Sounds/SonicSFX/sparklesfx.MP3")
const THROW_SOUND := preload("res://Sounds/SonicSFX/SA_113.wav")

var coop: Node
var players: Array = []
var _carrier: CharacterBody2D
var _carried: CharacterBody2D
var _last_anim := {}
var _last_trick := {}
var _ghosts := {}           # downed player -> ghost
var _steal_cool := {}
var _race := {}             # player -> {x bucket -> time it got there}
var _race_labels := {}
var _t := 0.0
var _finished := false
var stats := {}             # player -> {tricks, saves, steals, rings_start}
var _sfx: AudioStreamPlayer


func setup(c: Node) -> void:
	coop = c
	players = [c.p1, c.p2]
	for p in players:
		stats[p] = {"tricks": _tricks_of(p), "saves": 0, "steals": 0, "time": -1.0}
		_race[p] = {}
	_sfx = AudioStreamPlayer.new()
	_sfx.bus = &"SFX" if AudioServer.get_bus_index("SFX") >= 0 else &"Master"
	add_child(_sfx)
	z_index = 60


func _tricks_of(p: Node) -> int:
	return Test.p2_tricks_done if p.input_prefix == "p2_" else Test.tricks_done


func _other(p: Node) -> CharacterBody2D:
	return players[1] if p == players[0] else players[0]


func _play(s: AudioStream, pitch := 1.0, db := -4.0) -> void:
	_sfx.stream = s
	_sfx.pitch_scale = pitch
	_sfx.volume_db = db
	_sfx.play()


func _physics_process(delta: float) -> void:
	_t += delta
	for p in players:
		if not is_instance_valid(p):
			return
	_carry_step()
	for p in players:
		if p.has_meta("downed"):
			continue
		_throw_input(p)
		_sync_check(p)
		_steal_check(p, delta)
		_race_note(p)
	_ghost_step(delta)
	_race_labels_update()
	_goal_check()


# --- Team throw ---

func _throw_input(p: CharacterBody2D) -> void:
	if p == _carried or not p.inp_just_pressed("trick") or p.inp_pressed("ui_up") and p != _carrier:
		return   # (up + trick is the light dash / turning back from Super)
	if p == _carrier:
		_throw(p)
		return
	var o := _other(p)
	if _carrier != null or not p.is_on_floor() or p.held_item != null or o.has_meta("downed") \
			or p.global_position.distance_to(o.global_position) > pick_range:
		return
	_carrier = p
	_carried = o
	o.set_physics_process(false)
	o.velocity = Vector2.ZERO
	o.motion = Vector2.ZERO
	o.ball = true
	o.ap.play("jump")
	_play(SPARKLE, 0.8, -10.0)


func _carry_step() -> void:
	if _carried == null:
		return
	if not is_instance_valid(_carrier) or _carrier.has_meta("downed") or _carrier.get("is_player_dead"):
		_release(Vector2(0, -600))
		return
	_carried.global_position = _carrier.global_position + Vector2(0, -58)
	_carried.sprite.flip_h = _carrier.sprite.flip_h
	if _carried.ap.current_animation != "jump":
		_carried.ap.play("jump")
	if _carried.inp_just_pressed("ui_accept"):
		_release(Vector2(_carrier.motion.x, -900))   # hop off


func _throw(p: CharacterBody2D) -> void:
	var face := -1.0 if p.sprite.flip_h else 1.0
	var v := Vector2(face * throw_speed.x + p.motion.x * 0.5, throw_speed.y)
	if p.inp_pressed("ui_up"):
		v = Vector2(face * 250.0, -throw_up)
	elif p.inp_pressed("ui_down"):
		v = Vector2(face * 300.0, 0.0)   # just put them down
	_play(THROW_SOUND, 1.2)
	_release(v)


func _release(v: Vector2) -> void:
	var o := _carried
	_carried = null
	_carrier = null
	if not is_instance_valid(o):
		return
	o.set_physics_process(true)
	o.motion = v
	o.velocity = v
	o.ball = true
	o.falling = true
	o.has_jumped = true
	o.can_stomp = true
	o.can_dash = true
	o.trail.visible = true
	o.ap.play("jump")


# --- Sync tricks ---

func _sync_check(p: CharacterBody2D) -> void:
	var anim: String = p.ap.current_animation
	var was: String = _last_anim.get(p, "")
	_last_anim[p] = anim
	if not anim.begins_with("trick") or anim == was:
		return
	_last_trick[p] = _t
	var o := _other(p)
	if _t - float(_last_trick.get(o, -9.0)) <= sync_window and p.global_position.distance_to(o.global_position) < 900.0:
		_last_trick[o] = -9.0   # one sync per pair of tricks
		for who in [p, o]:
			who.my_meter += Test.trick_meter(sync_meter, who)
		_pop("SYNC!", (p.global_position + o.global_position) * 0.5 + Vector2(0, -110), Color(1.0, 0.9, 0.35))
		_play(SPARKLE, 1.5, -2.0)


# --- Ring steal ---

func _steal_check(p: CharacterBody2D, delta: float) -> void:
	_steal_cool[p] = maxf(float(_steal_cool.get(p, 0.0)) - delta, 0.0)
	if not Test.coop_ring_steal or not p.is_boosting or _steal_cool[p] > 0.0:
		return
	var o := _other(p)
	if o.has_meta("downed") or o == _carried or o.get("invincible") or p.global_position.distance_to(o.global_position) > 60.0:
		return
	var n := mini(steal_rings, o.my_rings)
	_steal_cool[p] = 1.5
	if n <= 0:
		return
	o.my_rings -= n
	p.my_rings += n
	stats[p].steals += n
	o.motion.x = signf(o.global_position.x - p.global_position.x) * 700.0
	o.motion.y = -400.0
	_pop("-%d" % n, o.global_position + Vector2(0, -90), Color(1.0, 0.85, 0.3))
	_play(RING_SOUND, 0.9)


# --- Revive ---

func _ghost_step(delta: float) -> void:
	for p in players:
		if p.has_meta("downed") and not _ghosts.has(p):
			_ghosts[p] = _make_ghost(p)
	for p in _ghosts.keys():
		var g: Node2D = _ghosts[p]
		if not p.has_meta("downed") or not is_instance_valid(g):
			if is_instance_valid(g):
				g.queue_free()
			_ghosts.erase(p)
			continue
		var o := _other(p)
		var home: Vector2 = g.get_meta("home")
		# drifts after your partner if they run on, so they can always come back for you
		var d := o.global_position - home
		if d.length() > ghost_follow:
			home += d.normalized() * minf(400.0 * delta, d.length() - ghost_follow)
		g.set_meta("home", home)
		g.global_position = (home + Vector2(0, -60 + sin(_t * 3.0) * 6.0)).round()
		var label: Label = g.get_node("Need")
		var can: bool = o.my_rings >= revive_rings
		label.add_theme_color_override("font_color", Color(1, 1, 1) if can else Color(1.0, 0.45, 0.45))
		if o.global_position.distance_to(g.global_position + Vector2(0, 40)) < 70.0 and not o.has_meta("downed"):
			if can:
				o.my_rings -= revive_rings
				stats[o].saves += 1
				p.coop_revive(g.global_position + Vector2(0, 30))
				_pop("SAVED!", g.global_position + Vector2(0, -40), Color(0.5, 1.0, 0.7))
				_play(SPARKLE, 1.2, 0.0)
				g.queue_free()
				_ghosts.erase(p)


func _make_ghost(p: CharacterBody2D) -> Node2D:
	var g := Node2D.new()
	g.z_index = 40
	var spr := Sprite2D.new()
	var src: Sprite2D = p.sprite
	spr.texture = src.texture
	spr.hframes = src.hframes
	spr.vframes = src.vframes
	spr.frame = src.frame
	spr.offset = src.offset
	spr.scale = src.global_scale
	spr.flip_h = src.flip_h
	spr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	spr.modulate = Color(0.7, 0.85, 1.0, 0.55)
	g.add_child(spr)
	var label := Label.new()
	label.name = "Need"
	label.text = "%d rings" % revive_rings
	label.add_theme_font_override("font", FONT)
	label.add_theme_font_size_override("font_size", 8)
	label.add_theme_color_override("font_outline_color", Color(0.05, 0.05, 0.1))
	label.add_theme_constant_override("outline_size", 2)
	label.scale = Vector2.ONE * PX
	label.position = Vector2(-18, 30) * PX
	g.add_child(label)
	var home: Vector2 = p.get_meta("down_at", p.global_position)
	g.set_meta("home", home)
	get_parent().add_child(g)
	g.global_position = home
	return g


# --- Race ---

const RACE_STEP := 200.0   # a mark every this far along

func _race_note(p: CharacterBody2D) -> void:
	var b := int(floor(p.global_position.x / RACE_STEP))
	if not _race[p].has(b):
		_race[p][b] = _t


func _race_labels_update() -> void:
	var a: CharacterBody2D = players[0]
	var b: CharacterBody2D = players[1]
	if a.has_meta("downed") or b.has_meta("downed") or not _racing() or Test.floor_done:
		for l in _race_labels.values():
			l.visible = false
		return
	var lead: CharacterBody2D = a if a.global_position.x >= b.global_position.x else b
	var back := _other(lead)
	# when did the leader pass where the other one is now?
	var mark := int(floor(back.global_position.x / RACE_STEP))
	var gap := _t - float(_race[lead].get(mark, _t))
	for p in players:
		if not _race_labels.has(p):
			_race_labels[p] = _make_race_label(p)
		var l: Label = _race_labels[p]
		l.visible = gap > race_show
		l.text = ("+%.1f" if p == lead else "-%.1f") % gap
		l.add_theme_color_override("font_color", Color(0.5, 1.0, 0.6) if p == lead else Color(1.0, 0.5, 0.45))
		var top: float = p.global_position.y - 100.0
		if coop.has_method("_sprite_top"):
			top = coop._sprite_top(p) - 64.0
		l.global_position = (Vector2(p.global_position.x - 16.0 * PX, top) / PX).round() * PX


func _make_race_label(p: Node) -> Label:
	var l := Label.new()
	l.add_theme_font_override("font", FONT)
	l.add_theme_font_size_override("font_size", 8)
	l.add_theme_color_override("font_outline_color", Color(0.05, 0.05, 0.1))
	l.add_theme_constant_override("outline_size", 2)
	l.scale = Vector2.ONE * PX
	l.z_index = 110
	l.z_as_relative = false
	add_child(l)
	return l


# --- At the goal: the race winner and the floor's MVPs ---

func _racing() -> bool:
	return not Test.in_rest_area and not (Test.level > 0 and Test.level % 4 == 0)   # not rest areas or bosses


func _goal_check() -> void:
	if _finished or not _racing():
		return
	for p in players:
		if stats[p].time < 0.0 and Test.floor_done:
			stats[p].time = _t
	if not Test.floor_done:
		return
	_finished = true
	var lines := []
	var a: CharacterBody2D = players[0]
	var b: CharacterBody2D = players[1]
	# whoever's further along got there first
	var winner: CharacterBody2D = a if a.global_position.x >= b.global_position.x else b
	if a.has_meta("downed"):
		winner = b
	elif b.has_meta("downed"):
		winner = a
	lines.append(["%s WINS THE RACE!" % _tag(winner), P_COLORS[players.find(winner)]])
	var t1: int = _tricks_of(a) - stats[a].tricks
	var t2: int = _tricks_of(b) - stats[b].tricks
	if t1 != t2:
		lines.append([tr("Most Tricks: %s (%d)") % [_tag(a if t1 > t2 else b), maxi(t1, t2)], Color.WHITE])
	if a.my_rings != b.my_rings:
		lines.append([tr("Ring Hoarder: %s (%d)") % [_tag(a if a.my_rings > b.my_rings else b), maxi(a.my_rings, b.my_rings)], Color.WHITE])
	for p in players:
		if stats[p].saves > 0:
			lines.append([tr("Saved Your Friend: %s") % _tag(p), Color(0.5, 1.0, 0.7)])
		if stats[p].steals > 0:
			lines.append([tr("Ring Thief: %s (%d)") % [_tag(p), stats[p].steals], Color(1.0, 0.85, 0.3)])
	# the run's totals for the results screen
	var run: Dictionary = Test.get_meta("coop_mvp", {})
	for i in 2:
		var p: CharacterBody2D = players[i]
		var key := "p%d" % (i + 1)
		var r: Dictionary = run.get(key, {"wins": 0, "saves": 0, "steals": 0})
		r.wins += 1 if p == winner else 0
		r.saves += stats[p].saves
		r.steals += stats[p].steals
		run[key] = r
	Test.set_meta("coop_mvp", run)
	_splash(lines)


func _tag(p: Node) -> String:
	return "1P" if p == players[0] else "2P"


func _splash(lines: Array) -> void:
	var layer := CanvasLayer.new()
	layer.layer = 30
	add_child(layer)
	var box := VBoxContainer.new()
	box.alignment = BoxContainer.ALIGNMENT_CENTER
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

# A word that pops up and floats off (pixel font, the characters' pixel size)
func _pop(text: String, at: Vector2, col: Color) -> void:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", FONT)
	l.add_theme_font_size_override("font_size", 16)
	l.add_theme_color_override("font_color", col)
	l.add_theme_color_override("font_outline_color", Color(0.05, 0.05, 0.1))
	l.add_theme_constant_override("outline_size", 4)
	l.scale = Vector2.ONE * PX
	l.z_index = 120
	l.z_as_relative = false
	get_parent().add_child(l)
	l.global_position = ((at - Vector2(text.length() * 8.0 * PX, 0)) / PX).round() * PX
	var tw := l.create_tween()
	tw.tween_property(l, "global_position:y", l.global_position.y - 40.0, 0.7).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(l, "modulate:a", 0.0, 0.25).set_delay(0.45)
	tw.tween_callback(l.queue_free)

