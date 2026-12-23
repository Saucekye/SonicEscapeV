extends Node2D
# The final boss should feel like it: Super Silver's psychic power all over the fight.
# Watches the fight (SuperSilverFight.gd) and adds to it, without changing his moves:
# - rocks held up by his power orbit him the whole fight (more in phase 2)
# - his pull: the world darkens round him, the rocks are dragged in, a low rumble
# - his charge: a burst of power, the rocks flung, a shake
# - his phase 2 charge: power gathers (rocks spiral in, the rumble builds), then a flash and a shockwave
# - getting hit: a psychic ripple
# - phase 1 ending: a flash and the rocks blown away; phase 2: an eruption of power and a long quake
# - the end: one burst after another
# Everything at Silver's own pixel size.

const FX_SPEED := 1.5   # every effect animation plays this much faster than its fps
const ROCKS := preload("res://Sprites/Effects/Psychic/rocks.png")      # 4 rocks, 12x9 each, cyan glow
const RING := preload("res://Sprites/Effects/Pack/impact_ring.png")     # 10 frames of 48
const WARP := preload("res://Sprites/Effects/Pack/warp.png")            # 12 frames of 64
const StormFx := preload("res://Scripts/Effects/storm_fx.gd")
const PSY := Color(0.55, 1.0, 0.95)

@export var rocks_phase1 := 10
@export var rocks_phase2 := 18
@export var orbit := Vector2(90, 200)        ## how far out the rocks orbit
@export var rock_size := 2                   ## the rocks' pixels, in his pixels (whole numbers)
@export var thrown_size := 3                 ## a rock he throws at you: bigger, dark, red outline (it's bad)
const DANGER_ROCKS := preload("res://Sprites/Effects/Psychic/rocks_black.png")   # black, red outlined, finer detail: thrown at you
const DANGER := preload("res://Scripts/Effects/danger_fx.gd")   # the aim line, the red flicker, the trail
const CRT := preload("res://Shaders/debris_crt.gdshader")   # his debris gets the screen's look: scanlines, red in phase 3
static func crt(red: float, cyan := 0.0) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = CRT
	m.set_shader_parameter("red", red)
	m.set_shader_parameter("cyan", cyan)
	return m
const THROWN_CYAN := 0.7      # the cyan over the rocks coming at you, so they stand out from the red
var _crt_orbit := crt(0.0)    # the rocks round him (they keep their cyan)
var _crt_black := crt(0.0, THROWN_CYAN)    # the ones coming at you
@export var phase3_flash := 0.7              ## the white flash into phase 3 (seconds to fade)
@export var pull_dim := 0.45                 ## how dark the world goes during his pull
const DIM_Z := 5   # the dark goes at this z: the players (10) are over it; shots get lifted over it while it's dark
@export_group("His power hurts")
@export var pull_throws := Vector2i(2, 4)    ## rocks he hurls at you during his pull (phase 1, phase 2)
@export var hurl_hold := 0.35                ## a rock shakes in place this long before it comes (the warning)
@export var hurl_speed := 950.0
@export var barrage_gap := 0.07              ## his phase 2 charge lets go: every rock at you, this far apart
@export var quake_every := 46.0              ## his charge across rips up the floor behind him, every this many pixels
@export var afterimage_every := 0.05         ## his trail when he charges or rushes you

var fight: Node2D
var _px := 1.25
var _rocks: Array = []       # [sprite, angle, radius, speed, bob]
var _last_anim := ""
var _last_phase := 1
var _dim: ColorRect
var _dim_to := 0.0
var _t := 0.0
var _rumble_t := 0.0
var _charging := 0.0         # building up for the phase 2 charge
var _was_flash := 0.0
var _died := false
var _hum: AudioStreamPlayer
var _trail_t := 0.0


func _ready() -> void:
	fight = get_parent()
	top_level = true
	z_index = 4
	_dim = ColorRect.new()
	_dim.color = Color(0.02, 0.0, 0.06, 0.0)
	_dim.size = Vector2(9000, 6000)
	_dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dim.z_as_relative = false
	add_child(_dim)
	_hum = AudioStreamPlayer.new()
	_hum.stream = preload("res://Sounds/Salvage/hum_electric.wav")
	_hum.volume_db = -30.0
	_hum.pitch_scale = 0.5
	_hum.bus = &"SFX" if AudioServer.get_bus_index("SFX") >= 0 else &"Master"
	add_child(_hum)


func _sprite() -> Sprite2D:
	return fight.get("sprite") as Sprite2D


func _center() -> Vector2:
	var s := _sprite()
	return s.global_position if s else fight.global_position


func _fighting() -> bool:
	return bool(fight.get("begin")) and _sprite() != null and _sprite().visible


func _process(delta: float) -> void:
	if not is_instance_valid(fight):
		return
	_t += delta
	var s := _sprite()
	if s:
		_px = absf(s.global_scale.y)
		_dim.z_index = DIM_Z   # over the arena; him, you and anything that can hurt you stay over it
	global_position = Vector2.ZERO
	_dim.global_position = _center() - _dim.size * 0.5
	_dim.color.a = move_toward(_dim.color.a, _dim_to, delta * 1.5)
	_keep_lit()
	var anim: String = fight.anim.current_animation if fight.get("anim") else ""
	if anim != _last_anim:
		_on_anim(anim)
		_last_anim = anim
	var phase: int = int(fight.get("phase"))
	if phase != _last_phase:
		_last_phase = phase
		_phase2()
	if bool(fight.get("dying")) and not _died:
		_died = true
		_finale()
	_hit_check()
	_rocks_step(delta)
	# a trail of him when he's charging or rushing you
	if _last_anim in ["Attack2to", "Attack4"] and _fighting():
		_trail_t -= delta
		if _trail_t <= 0.0:
			_trail_t = afterimage_every
			_afterimage()
	# the charge in phase 2 building up
	if _charging > 0.0:
		_charging += delta
		_rumble_t -= delta
		if _rumble_t <= 0.0:
			_rumble_t = maxf(0.08, 0.35 - _charging * 0.08)
			StormFx.shake(self, 1.5 + _charging * 1.6, 0.12)
			if randf() < 0.5:
				_fx(WARP, 12, _center() + Vector2(randf_range(-40, 40), 50), 24.0, PSY)
		if _charging > 3.25:
			_charging = 0.0
			_launch()
	# phase 2: the ground shakes now and then
	if phase >= 2 and _fighting() and _charging == 0.0 and _dim_to == 0.0:
		_rumble_t -= delta
		if _rumble_t <= 0.0:
			_rumble_t = randf_range(5.0, 9.0)
			StormFx.shake(self, 3.0, 0.6)
			_pulse(1.0)
	_hum.volume_db = move_toward(_hum.volume_db, -14.0 if (_charging > 0.0 or _dim_to > 0.0) else -40.0, delta * 30.0)
	if not _hum.playing and _fighting():
		_hum.play()


func _on_anim(a: String) -> void:
	match a:
		"Attack1", "Attack2":
			_pulse(1.0)   # winding up
			StormFx.shake(self, 2.0, 0.2)
		"Attack1to":
			_dim_to = pull_dim   # the pull: everything else goes dark
			_pulse(1.5)
			StormFx.flash(self, 0.35, 0.3, Color(0.08, 0.0, 0.14))   # the light goes out for a moment
			_pull_throws()
		"Attack1end":
			pass
		"Attack2to":
			_burst(1.0)
			_tear_floor()
		"Attack3":
			_charging = 0.01
			_dim_to = pull_dim
			_pulse(1.5)
		"Attack4":
			_pulse(1.0)
			StormFx.shake(self, 4.0, 0.3)
			StormFx.flash(self, 0.3, 0.25, Color(0.08, 0.0, 0.14))
		"death":
			if int(fight.get("phase")) == 1:
				_burst(2.0)
				StormFx.flash(self, 0.6, 0.4, Color(0.85, 1.0, 1.0))
		"Idle":
			_dim_to = 0.0
	if not a.begins_with("Attack1") and a != "Attack3":
		_dim_to = 0.0


# --- The rocks ---

func _rocks_step(delta: float) -> void:
	var want: int = (rocks_phase2 if int(fight.get("phase")) >= 2 else rocks_phase1) if _fighting() else 0
	while _rocks.size() < want:
		_rocks.append(_new_rock())
	while _rocks.size() > want:
		var r: Array = _rocks.pop_back()
		_fling(r[0])
	var c := _center()
	var pull: bool = _dim_to > 0.0
	for r in _rocks:
		var spr: Sprite2D = r[0]
		var speed: float = r[3] * (3.0 if _charging > 0.0 else (1.8 if pull else 1.0))
		r[1] += speed * delta
		var radius: float = r[2]
		if _charging > 0.0:
			radius = lerpf(r[2], 40.0, clampf(_charging / 3.0, 0.0, 1.0))
		elif pull:
			radius = r[2] * 0.75
		var at := c + Vector2(cos(r[1]), sin(r[1]) * 0.55) * radius + Vector2(0, sin(_t * 2.0 + r[4]) * 10.0)
		spr.global_position = (at / (_px * rock_size)).round() * _px * rock_size
		var sz: int = _sprite().z_index if _sprite() else 0
		spr.z_index = sz + 1 if sin(r[1]) > 0.0 else sz - 1   # round the front and back of him


func _new_rock() -> Array:
	var spr := Sprite2D.new()
	spr.texture = ROCKS
	spr.hframes = 4
	spr.material = _crt_orbit
	spr.frame = randi() % 4
	spr.flip_h = randf() < 0.5
	spr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	spr.scale = Vector2.ONE * _px * rock_size
	spr.z_as_relative = false
	add_child(spr)
	spr.modulate.a = 0.0
	spr.create_tween().tween_property(spr, "modulate:a", 1.0, 0.4)
	return [spr, randf() * TAU, randf_range(orbit.x, orbit.y), randf_range(0.6, 1.3) * (1.0 if randf() < 0.5 else -1.0), randf() * TAU]


# Thrown off outward, then gone
func _fling(spr: Sprite2D) -> void:
	if not is_instance_valid(spr):
		return
	var away := (spr.global_position - _center()).normalized()
	var tw := spr.create_tween().set_parallel()
	tw.tween_property(spr, "global_position", spr.global_position + away * randf_range(400, 700) + Vector2(0, 200), 0.6).set_ease(Tween.EASE_OUT)
	tw.tween_property(spr, "modulate:a", 0.0, 0.3).set_delay(0.3)
	tw.chain().tween_callback(spr.queue_free)


# All the rocks flung, then they come back
func _scatter() -> void:
	for r in _rocks:
		_fling(r[0])
	_rocks.clear()


# --- Bursts of power ---

func _fx(tex: Texture2D, frames: int, at: Vector2, fps: float, tint := Color.WHITE, size := 1.0) -> Sprite2D:
	var s := Sprite2D.new()
	s.texture = tex
	s.hframes = frames
	s.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	s.scale = Vector2.ONE * _px * size
	s.modulate = tint
	s.z_index = 5
	add_child(s)
	s.global_position = (at / _px).round() * _px
	var tw := s.create_tween()
	for i in frames:
		tw.tween_callback(s.set.bind("frame", i))
		tw.tween_interval(1.0 / (fps * FX_SPEED))
	tw.tween_callback(s.queue_free)
	return s


# A psychic ripple off him (size 1 or 2: whole pixel sizes only)
func _pulse(size: float) -> void:
	_fx(RING, 10, _center(), 22.0, PSY, roundf(size))


func _burst(power: float) -> void:
	_pulse(2.0)
	_fx(WARP, 12, _center() + Vector2(0, 60), 20.0, PSY)
	StormFx.shake(self, 6.0 * power, 0.3)
	if power >= 2.0:
		_scatter()


# The phase 2 charge lets go
func _launch() -> void:
	_dim_to = 0.0
	StormFx.flash(self, 0.7, 0.35, Color(0.85, 1.0, 1.0))
	_pulse(2.0)
	_pulse(1.0)
	StormFx.shake(self, 14.0, 0.5)
	_barrage()


# Hit: a ripple (his hit flash is our cue)
func _hit_check() -> void:
	var s := _sprite()
	if s == null or not (s.material is ShaderMaterial):
		return
	var f := float((s.material as ShaderMaterial).get_shader_parameter("flash_amount"))
	if f > 0.5 and _was_flash <= 0.5:
		_pulse(1.0)
		StormFx.shake(self, 3.0, 0.15)
	_was_flash = f


# Phase 2: he comes back stronger
func _phase2() -> void:
	if int(fight.get("phase")) == 3:
		StormFx.flash(self, 1.0, phase3_flash, Color.WHITE)   # phase 3: a white flash and straight into the run
	else:
		StormFx.flash(self, 0.85, 0.6, Color(1.0, 0.9, 0.95))
	StormFx.shake(self, 16.0, 1.2)
	for i in 3:
		await (Engine.get_main_loop() as SceneTree).create_timer(0.25 * i, false).timeout
		_pulse(2.0)


# The end: one burst after another
func _finale() -> void:
	_charging = 0.0
	_dim_to = 0.0
	for i in 6:
		if not is_instance_valid(fight) or not is_inside_tree():
			return
		_pulse(2.0 if i % 2 == 0 else 1.0)
		_fx(WARP, 12, _center() + Vector2(randf_range(-60, 60), randf_range(-20, 60)), 22.0, PSY)
		StormFx.flash(self, 0.25 + i * 0.08, 0.2, Color(0.85, 1.0, 1.0))
		StormFx.shake(self, 6.0 + i * 2.0, 0.3)
		await (Engine.get_main_loop() as SceneTree).create_timer(0.22, true, false, true).timeout
	_scatter()
	StormFx.flash(self, 0.9, 0.8, Color.WHITE)


# --- His power hurts: the rocks are weapons ---

func _target() -> Node2D:
	var t = BossTargets.pick(fight)
	return t if t is Node2D else null


# A rock out of his orbit: it shakes in place (you've a moment), then comes straight at you
func _hurl(hold := -1.0) -> void:
	if _rocks.is_empty() or not _fighting():
		return
	var r: Array = _rocks.pop_at(randi() % _rocks.size())
	var spr: Sprite2D = r[0]
	if not is_instance_valid(spr):
		return
	var hit := Area2D.new()
	hit.add_to_group("enemyattack")
	hit.add_to_group("hurts_super")   # his power gets through Super forms too
	hit.monitoring = false
	var shape := CollisionShape2D.new()
	var c := CircleShape2D.new()
	c.radius = 5.0 * _px * thrown_size
	shape.shape = c
	shape.disabled = true
	hit.add_child(shape)
	add_child(hit)
	hit.global_position = spr.global_position
	hit.set_meta("psychic_ok", true)   # Silver can grab it and throw it back
	hit.add_to_group("psychic_ok")
	spr.reparent(hit)
	spr.position = Vector2.ZERO
	spr.z_index = 6
	_dangerous(spr)
	# the warning: it shakes a pixel side to side, and a dotted line shows where it's going
	var held := 0.0
	var wait := hurl_hold if hold < 0.0 else hold
	var home := hit.global_position
	DANGER.aim_line(self, hit, func() -> Vector2:
		var w := _target()
		return w.global_position if w else home + Vector2(0, 300), wait, 1.125)
	while held < wait and is_instance_valid(hit) and not hit.has_meta("psychic"):
		hit.global_position = home + Vector2((_px * rock_size) * (1.0 if int(held * 30.0) % 2 == 0 else -1.0), 0)
		held += get_process_delta_time()
		await (Engine.get_main_loop() as SceneTree).process_frame
	if not is_instance_valid(hit) or hit.has_meta("psychic"):
		return   # (Silver has it now)
	var who := _target()
	var dir := ((who.global_position if who else home + Vector2(0, 300)) - home).normalized()
	shape.disabled = false
	_fx(RING, 10, home, 26.0, PSY, 1.0)
	var life := 0.0
	var spin := 0.0
	while is_instance_valid(hit) and life < 2.5 and not hit.has_meta("psychic"):
		var d := get_process_delta_time()
		life += d
		hit.global_position += dir * hurl_speed * d
		spin += d * 14.0
		spr.rotation = floorf(spin) * PI * 0.5   # tumbling: quarter turns only
		DANGER.in_flight(hit, spr, life, 1.125)   # flickers red, a trail behind it
		await (Engine.get_main_loop() as SceneTree).process_frame
	if is_instance_valid(hit) and not hit.has_meta("psychic"):
		hit.queue_free()


# During his pull he throws a few of them at you too
func _pull_throws() -> void:
	var n: int = pull_throws.y if int(fight.get("phase")) >= 2 else pull_throws.x
	for i in n:
		await (Engine.get_main_loop() as SceneTree).create_timer(0.45, false).timeout
		if not is_instance_valid(fight) or not String(_last_anim).begins_with("Attack1"):
			return
		_hurl()


# His phase 2 charge lets go: every rock he's holding comes at you, one after another
func _barrage() -> void:
	var n := _rocks.size()
	for i in n:
		if not is_instance_valid(fight):
			return
		_hurl(0.15)
		await (Engine.get_main_loop() as SceneTree).create_timer(barrage_gap, false).timeout


# His charge across tears up the floor behind him: rocks burst up out of it (and hurt a moment)
func _tear_floor() -> void:
	var y := _floor_y()
	var last := INF
	var t := 0.0
	await (Engine.get_main_loop() as SceneTree).process_frame   # (the charge has properly started)
	while is_instance_valid(fight) and _last_anim == "Attack2to" and t < 1.5:
		var x := _center().x
		if absf(x - last) >= quake_every:
			last = x
			_erupt(Vector2(x, y))
		t += get_process_delta_time()
		await (Engine.get_main_loop() as SceneTree).process_frame


func _erupt(at: Vector2) -> void:
	var hit := Area2D.new()
	hit.add_to_group("enemyattack")
	hit.add_to_group("hurts_super")
	hit.monitoring = false
	var shape := CollisionShape2D.new()
	var box := RectangleShape2D.new()
	box.size = Vector2(36, 46)
	shape.shape = box
	shape.position = Vector2(0, -23)
	hit.add_child(shape)
	add_child(hit)
	hit.global_position = at
	StormFx.shake(self, 3.0, 0.12)
	_fx(WARP, 12, at + Vector2(0, -20), 24.0, PSY)
	for k in 3:   # chunks thrown up out of the floor
		var r := Sprite2D.new()
		r.texture = DANGER_ROCKS
		r.hframes = 4
		r.material = _crt_black
		r.frame = randi() % 4
		r.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		r.scale = Vector2.ONE * _px   # (finer art: not blown up)
		r.z_index = 6
		add_child(r)
		r.global_position = (at / _px).round() * _px
		var up := Vector2(randf_range(-60, 60), -randf_range(90, 170))
		var tw := r.create_tween()
		tw.tween_property(r, "global_position", r.global_position + up, 0.22).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
		tw.tween_property(r, "global_position", r.global_position + Vector2(up.x * 1.6, 30), 0.28).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
		tw.tween_callback(r.queue_free)
	var end := hit.create_tween()
	end.tween_interval(0.3)
	end.tween_callback(hit.queue_free)


func _floor_y() -> float:
	var arena := fight.get_parent()
	var start := arena.get_node_or_null("Start") as Node2D if arena else null
	if start:
		return start.global_position.y
	var m := arena.get_node_or_null("Marker2D") as Node2D if arena else null
	return (m.global_position.y + 230.0) if m else _center().y + 200.0


# A flat copy of him left behind, fading out in steps
func _afterimage() -> void:
	var src := _sprite()
	if src == null or src.texture == null:
		return
	var g := Sprite2D.new()
	g.texture = src.texture
	g.hframes = src.hframes
	g.vframes = src.vframes
	g.frame = src.frame
	g.region_enabled = src.region_enabled
	g.region_rect = src.region_rect
	g.flip_h = src.flip_h
	g.offset = src.offset
	g.centered = src.centered
	g.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	g.modulate = Color(PSY, 0.5)
	g.z_as_relative = false
	g.z_index = src.z_index - 1
	add_child(g)
	g.global_transform = src.global_transform
	var tw := g.create_tween()
	for a in [0.3, 0.12]:
		tw.tween_interval(0.05)
		tw.tween_callback(g.set.bind("modulate", Color(PSY, a)))
	tw.tween_interval(0.05)
	tw.tween_callback(g.queue_free)


# A rock that's coming at you: bigger, dark, with a red outline, so you know it's bad
func _dangerous(spr: Sprite2D) -> void:
	spr.texture = DANGER_ROCKS
	spr.hframes = 4
	spr.modulate = Color.WHITE
	spr.material = _crt_black
	spr.scale = Vector2.ONE * _px   # (finer art: not blown up)


# While it's dark, everything that can hurt you, and every player, stays bright (over the dark)
func _keep_lit() -> void:
	var dark := _dim.color.a > 0.01
	var things: Array = get_tree().get_nodes_in_group("EnemyProjectile") + get_tree().get_nodes_in_group("enemyattack") \
		+ get_tree().get_nodes_in_group("psychic_ok") + get_tree().get_nodes_in_group("Player")
	for n in things:
		var c := n as CanvasItem
		if c == null or not is_instance_valid(c) or c == _dim:
			continue
		if dark and not c.has_meta("lit_z_was") and c.z_index <= DIM_Z:
			c.set_meta("lit_z_was", [c.z_index, c.z_as_relative])
			c.z_as_relative = false
			c.z_index = DIM_Z + 2
		elif not dark and c.has_meta("lit_z_was"):
			var was: Array = c.get_meta("lit_z_was")
			c.z_index = was[0]
			c.z_as_relative = was[1]
			c.remove_meta("lit_z_was")
