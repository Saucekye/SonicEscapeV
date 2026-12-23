extends Node
# Each character's own look when they play: Sonic the speedster, Knuckles the powerhouse,
# Blaze the fire goddess, Surge the storm, Amy & Rouge's hearts... Added to every player by player_base.
# Hooks: running fast, top speed, boost start, launches (spin dash / peelout), jumps, flying, stomp landing, hits.
# Effects: Sonic Rush rips (Sprites/Effects/Rush) and the Super Pixel Effects Gigapack (Sprites/Effects/Pack,
# Will Tice / unTied Games)

const StormFx := preload("res://Scripts/Effects/storm_fx.gd")

const FAST := 950.0          # running this fast counts as "fast"
const TOP := 1250.0          # ...and this fast is top speed (the shockwave in front of you)
const LAUNCH_JUMP := 450.0   # speed gained in one frame that counts as a launch (spin dash, peelout)
const HITSTOP := true        # freeze frames on big hits (off online)

# Every effect: texture, frames across, fps, bottom (sits on the floor).
# All drawn 1:1 with the character's pixels (never scaled, never rotated except by quarter turns)
const FX := {
	"rush_sparks": [preload("res://Sprites/Effects/Rush/sonic_sparks.png"), 5, 20.0, true],
	"blaze_sparks": [preload("res://Sprites/Effects/Rush/blaze_sparks.png"), 13, 24.0, true],
	"surge_sparks": [preload("res://Sprites/Effects/Rush/surge_sparks.png"), 13, 24.0, true],   # Blaze's, as electricity
	"splash": [preload("res://Sprites/Effects/Rush/sonic_splash.png"), 5, 15.0, true],
	"dome": [preload("res://Sprites/Effects/Rush/blaze_dome.png"), 5, 13.0, true],
	"hearts": [preload("res://Sprites/Effects/Pack/hearts.png"), 23, 24.0, false],
	"pow": [preload("res://Sprites/Effects/Pack/pow.png"), 16, 24.0, false],
	"impact": [preload("res://Sprites/Effects/Pack/impact_dir.png"), 7, 22.0, false],
	"impact_ring": [preload("res://Sprites/Effects/Pack/impact_ring.png"), 10, 22.0, false],
	"impact_gold": [preload("res://Sprites/Effects/Pack/impact_gold.png"), 7, 20.0, false],
	"dust_ring": [preload("res://Sprites/Effects/Pack/dust_ring.png"), 10, 18.0, false],
	"puff": [preload("res://Sprites/Effects/Pack/puff.png"), 21, 30.0, false],
	"sparks": [preload("res://Sprites/Effects/Pack/sparks.png"), 12, 24.0, false],
	"crackle": [preload("res://Sprites/Effects/Pack/crackle.png"), 16, 24.0, false],
	"warp": [preload("res://Sprites/Effects/Pack/warp.png"), 12, 18.0, true],
	"flame": [preload("res://Sprites/Effects/Pack/flame.png"), 15, 15.0, true],
	"boom": [preload("res://Sprites/Effects/smoke attack.png"), 3, 14.0, false],
	"pop": [preload("res://Sprites/Effects/Pack/slash_violet.png"), 6, 20.0, false],
	"zap": [preload("res://Sprites/Effects/Pack/zap_violet.png"), 8, 22.0, false],
	"smoke": [preload("res://Sprites/Effects/Pack/smoke_puff.png"), 21, 30.0, false],
	"dust": [preload("res://misc/runsmoke.png"), 6, 24.0, false],
	"blast": [preload("res://misc/explode/explode.png"), 8, 20.0, false],
	"spark_big": [preload("res://Sprites/Effects/Super/spark_heavy.png"), 5, 24.0, false],
	"scratch": [preload("res://Sprites/Effects/Super/scratch_heavy.png"), 10, 30.0, false],
	"fire_boost": [preload("res://Sprites/Effects/fireboosteffect.png"), 4, 16.0, false],
}
const FX_SPEED := 1.5   # every effect animation plays this much faster than its fps
const SHOCKWAVES := {
	"sonic": preload("res://Sprites/Effects/Rush/sonic_shockwave.png"),
	"blaze": preload("res://Sprites/Effects/Rush/blaze_shockwave.png"),
}
const HEART_POP := [6, 7, 8, 9, 10, 11]   # one heart growing, out of the heart burst

# Per character:
# ghost: afterimage colour at speed (alpha 0 = none). run: effect at your feet when fast. shock: shockwave
# in front at top speed. hit / stomp / jump / fly / boost: effects for those moments. tint: colour on them.
# hit_shake / hit_stop / stomp_shake / boost_shake: how heavy it feels. trail: an effect now and then at speed.
# trick: on every trick (Amy: girly pop, pink crown + hearts; Rouge: bad girl, dark violet zap, a shadow, a dark heart)
# Extras: embers (while boosting), quake (rocks), crackle (while boosting).
# Kept to one clear effect a moment, like the official games: afterimages only while boosting.
const KITS := {
	"Sonic": {ghost = Color(0.35, 0.6, 1.0, 0.45), ghost_every = 0.05,
		hit = ["impact"], hit_stop = 0.03, stomp = ["splash"], stomp_shake = 3.0},
	"Knuckles": {quake = true,
		hit = ["spark_big"], hit_shake = 4.0, hit_stop = 0.06, stomp = ["dust_ring"], stomp_shake = 8.0},
	"Blaze": {ghost = Color(1.0, 0.45, 0.12, 0.45), ghost_every = 0.05, run = "blaze_sparks", embers = true,
		hit = ["blast"], hit_stop = 0.03, stomp = ["dome"], stomp_shake = 4.0},
	"Surge": {ghost = Color(0.7, 0.9, 1.0, 0.4), ghost_every = 0.05, crackle = true, run = "surge_sparks",
		hit = ["crackle"], hit_stop = 0.03},
	"Silver": {ghost = Color(0.45, 1.0, 0.9, 0.4), ghost_every = 0.06, tint = Color(0.6, 1.0, 0.95),
		hit = ["impact_ring"], hit_stop = 0.03, stomp = ["warp"], stomp_shake = 3.0},
	"MetalSonic": {ghost = Color(1.0, 0.25, 0.25, 0.4), ghost_every = 0.05,
		hit = ["sparks"], hit_stop = 0.03, stomp = ["dust_ring"], stomp_shake = 3.0},
	"Amy": {trick = ["pop", "hearts"],
		hit = ["spark_big", "heart"], hit_shake = 3.0, hit_stop = 0.05, stomp = ["dust_ring"], stomp_shake = 6.0},
	"Rouge": {ghost = Color(0.85, 0.6, 1.0, 0.4), ghost_every = 0.06, tint = Color(1.0, 0.7, 1.0),
		trick = ["shadow", "zap_dark", "kiss"],
		hit = ["impact", "heart"], hit_stop = 0.03, stomp = ["dust_ring"], stomp_shake = 3.0},
	"Tails": {ghost = Color(1.0, 0.75, 0.35, 0.35), ghost_every = 0.06,
		hit = ["impact"], hit_stop = 0.02, stomp = ["dust_ring"], stomp_shake = 2.0},
	"Cream": {ghost = Color(1.0, 0.8, 0.6, 0.3), ghost_every = 0.07,
		hit = ["impact_ring"], hit_stop = 0.02, stomp = ["dust_ring"], stomp_shake = 2.0},
	"Sage": {ghost = Color(0.3, 0.85, 1.0, 0.4), ghost_every = 0.05, tint = Color(0.5, 0.9, 1.0),
		hit = ["impact_ring"], hit_stop = 0.03, stomp = ["warp"], stomp_shake = 3.0},
}

var player: CharacterBody2D
var kit: Dictionary
var _ghost_t := 0.0
var _run_t := 0.0
var _ember_t := 0.0
var _trail_t := 0.0
var _fly_t := 0.0
var _crackle_t := 0.0
var _was_boost := false
var _was_floor := true
var _last_anim := ""
var _behind := false
var _stomping := false
var _last_speed := 0.0
var _hit_cool := 0.0
var _shock: Sprite2D          # the shockwave in front at top speed
var _shock_t := 0.0
static var _stops := 0


func _ready() -> void:
	player = get_parent() as CharacterBody2D
	var id: String = str(player.get_meta("character_id", player.get("character_id")))
	kit = KITS.get(id, {})
	if kit.is_empty() or not player.get("is_player"):
		set_physics_process(false)
		return
	if player.has_signal("enemy_hit"):
		player.enemy_hit.connect(_on_hit)


static func _lite() -> bool:
	return Test.display != null and Test.display.low()


func _supered() -> bool:
	return bool(player.get("is_super")) or player.is_in_group("super_form")


func _every(t: float) -> float:
	return t * (2.0 if _lite() else 1.0)


func _physics_process(delta: float) -> void:
	_hit_cool -= delta
	var drill := player.get_node_or_null("Drill")
	if drill and drill.active:
		_stomping = false
		return   # the drill has its own look
	if not player.is_visible_in_tree() or player.get("is_player_dead") or _supered():
		_was_boost = false
		_stomping = false
		_show_shock(false, delta)
		return
	var spd: float = absf(player.motion.x)
	var floor: bool = player.is_on_floor()
	var boost: bool = bool(player.get("is_boosting"))
	var fast: bool = spd > FAST or boost
	var ap: AnimationPlayer = player.get("ap")
	var anim: String = ap.current_animation if ap else ""

	# Boost start / launch out of a spin dash or peelout
	if boost and not _was_boost:
		_power_up()
	elif floor and spd - _last_speed > LAUNCH_JUMP:
		_power_up()
	_was_boost = boost
	_last_speed = spd

	# Tricks
	if anim.begins_with("trick") and anim != _last_anim:
		_behind = true   # trick flair frames her, behind the sprite
		_play_list(kit.get("trick", []), _center())
		_behind = false
	_last_anim = anim

	# Jumps
	if _was_floor and not floor and minf(player.motion.y, player.velocity.y) < -100.0:
		_play_list(kit.get("jump", []), _center() + Vector2(0, -14) * _px())
	_was_floor = floor

	# Shockwave in front at top speed
	_show_shock(kit.has("shock") and floor and spd > TOP, delta)

	# Afterimages
	var ghost: Color = kit.get("ghost", Color(0, 0, 0, 0))
	if boost and ghost.a > 0.0:
		_ghost_t -= delta
		if _ghost_t <= 0.0:
			_ghost_t = _every(kit.get("ghost_every", 0.05))
			_ghost(ghost)

	# Sparks / dust off your feet
	if fast and floor and kit.has("run"):
		_run_t -= delta
		if _run_t <= 0.0:
			var heavy: bool = kit.get("heavy", false)
			_run_t = _every(0.09 if heavy else 0.06)
			if kit.run == "dust":
				_dust(_feet(), 1.3 if heavy else 1.0, -signf(player.motion.x))
			else:
				_fx(kit.run, _feet() + Vector2(-signf(player.motion.x) * randi_range(0, 6), 0) * _px(), 0, player.motion.x > 0.0)

	# Something now and then at speed (Amy's hearts)
	if fast and kit.has("trail"):
		_trail_t -= delta
		if _trail_t <= 0.0:
			_trail_t = _every(kit.get("trail_every", 0.3))
			_play_list([kit.trail], _center() + Vector2(randi_range(-12, 12), randi_range(-16, 4)) * _px())

	# Flying / gliding
	if kit.has("fly") and not floor and anim == "fly":
		_fly_t -= delta
		if _fly_t <= 0.0:
			_fly_t = _every(kit.get("fly_every", 0.15))
			var at := _center() + Vector2(-signf(player.motion.x) * 10.0, 12.0) * _px()
			if kit.fly == "puff":
				_fx("puff", at, 1, false, player.motion.x < 0.0)   # blown down out of the tails / ears
			else:
				_play_list([kit.fly], at)

	# Blaze: embers come off her, more the faster she goes
	if kit.get("embers", false) and boost:
		_ember_t -= delta
		if _ember_t <= 0.0:
			_ember_t = _every(0.05)
			_ember(true)

	# Surge: lightning crackles round her at speed
	if kit.get("crackle", false) and boost:
		_crackle_t -= delta
		if _crackle_t <= 0.0:
			_crackle_t = _every(0.35)
			_fx("crackle", _center() + Vector2(randi_range(-6, 6), randi_range(-6, 6)) * _px(), 0, randf() < 0.5, randf() < 0.5)

	# Stomp landings
	if not floor and anim == "stomp":
		_stomping = true
	elif floor and _stomping:
		_stomping = false
		_stomp_land()
	elif not floor and anim != "stomp":
		_stomping = false


# --- Moments ---

func _power_up() -> void:
	var k: float = kit.get("boost_shake", 0.0)
	if k > 0.0:
		StormFx.shake(player, k, 0.2)
	if kit.get("boom", false):
		_boom(0.8)
	if kit.get("heavy", false):
		_dust(_feet(), 1.8, -1.0)
		_dust(_feet(), 1.8, 1.0)
	if kit.get("glitch", false):
		for i in 3:
			_ghost(kit.ghost, Vector2(randi_range(-14, 14), 0) * _px())
	_play_list(kit.get("boost", []), _center())


func _on_hit(at: Vector2) -> void:
	if _hit_cool > 0.0 or _supered():
		return
	_hit_cool = 0.08
	_play_list(kit.get("hit", []), at)
	var k: float = kit.get("hit_shake", 0.0)
	if k > 0.0:
		StormFx.shake(player, k, 0.15)
	_hitstop(kit.get("hit_stop", 0.0))


func _stomp_land() -> void:
	var feet := _feet()
	var k: float = kit.get("stomp_shake", 0.0)
	if k > 0.0:
		StormFx.shake(player, k, 0.25)
	_play_list(kit.get("stomp", []), feet)
	if kit.get("quake", false) or kit.get("heavy", false):
		_dust(feet, 1.6, -1.0)
		_dust(feet, 1.6, 1.0)
		_debris(feet, 6, Color(0.55, 0.5, 0.45))
		_hitstop(0.06)
	if kit.get("fire_wave", false):
		_fire_wave(feet, -1.0)
		_fire_wave(feet, 1.0)


# Plays a list of effect names at a spot
func _play_list(list: Array, at: Vector2) -> void:
	var dir := signf(player.motion.x) if player.motion.x != 0.0 else (-1.0 if player.sprite.flip_h else 1.0)
	for n in list:
		match n:
			"impact":
				_fx("impact", at, 0, dir < 0.0)
			"heart":
				_heart(at)
			"shadow":
				_ghost(Color(0.35, 0.12, 0.45, 0.75), Vector2(-dir * 6, 0) * _px())
				_ghost(Color(0.35, 0.12, 0.45, 0.45), Vector2(-dir * 14, 0) * _px())
			"zap_dark":
				var z := _fx("zap", at, 0, randf() < 0.5)
				z.modulate = Color(0.75, 0.4, 0.95)
			"kiss":
				var hd: Array = FX.hearts
				var k := _anim(hd[0], hd[1], at + Vector2(dir * 14, -10) * _px(), 20.0, 0, false, HEART_POP + [11, 11, 11])
				k.modulate = Color(0.75, 0.15, 0.4)   # a dark heart, blown off her
				var kt := k.create_tween()
				kt.tween_property(k, "global_position", _snap(k.global_position + Vector2(dir * 30, -14) * _px()), 0.45).set_ease(Tween.EASE_OUT)
			"pop":
				_fx("pop", at + Vector2(0, -16) * _px(), 0, randf() < 0.5)
			"hearts":
				_fx("hearts", at + (Vector2(0, -16) * _px() if at == _feet() else Vector2.ZERO))
			"fire_burst":
				_flame_burst(at, 1.4)
			"psychic":
				var c: Color = kit.get("ring", kit.get("tint", Color.WHITE))
				_fx("impact_ring", at + Vector2(0, -12) * _px())
				_debris(at, 8, c, true)
			"bolt":
				pass
			"crackle":
				_fx("crackle", at, 0, randf() < 0.5, randf() < 0.5)
			"scratch":
				_fx("scratch", at, 0, dir < 0.0)
			"spark_big", "sparks", "impact_gold", "impact_ring":
				_fx(n, at, 0, randf() < 0.5, randf() < 0.5)
			_:
				if FX.has(n):
					_fx(n, at)


# --- Effects ---

func _px() -> float:
	return absf(player.sprite.global_scale.y)   # one pixel of the character, in the world


func _feet() -> Vector2:
	return player.sprite.global_position + Vector2(0, 24.0) * _px()


func _center() -> Vector2:
	return player.sprite.global_position


func _world() -> Node:
	return player.get_parent()


# One of the FX, played once (bottom ones stand on "at"). Flips, and quarter turns only, keep the pixels clean
func _fx(n: String, at: Vector2, quarter := 0, flip := false, flip_v := false, frame_list: Array = []) -> Sprite2D:
	var d: Array = FX[n]
	var s := _anim(d[0], d[1], at, d[2], quarter, flip, frame_list)
	s.flip_v = flip_v
	if d[3]:
		s.centered = false
		s.offset = Vector2(-d[0].get_width() / d[1] / 2, -d[0].get_height())
	if kit.has("tint") and n in ["hearts", "impact_ring", "warp", "impact"]:
		s.modulate = kit.tint
	if n == "crackle" and kit.get("crackle", false):
		StormFx.whiten(s)   # Surge's lightning: white, no blue outline
	return s


# A sprite sheet played once, pixels the same size as the character's
func _anim(tex: Texture2D, frames: int, at: Vector2, fps := 20.0, quarter := 0, flip := false, frame_list: Array = []) -> Sprite2D:
	var s := Sprite2D.new()
	s.texture = tex
	s.hframes = frames
	s.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	s.z_index = player.z_index + (-1 if _behind else 1)
	s.rotation = quarter * PI / 2.0
	s.flip_h = flip
	_world().add_child(s)
	s.global_position = _snap(at)
	s.scale = Vector2.ONE * _px()
	var list: Array = frame_list if not frame_list.is_empty() else range(frames)
	s.frame = list[0]
	var tw := s.create_tween()
	for i in list.size():
		tw.tween_callback(s.set.bind("frame", list[i]))
		tw.tween_interval(1.0 / (fps * FX_SPEED))
	tw.tween_callback(s.queue_free)
	return s


# On the character's pixel grid
func _snap(at: Vector2) -> Vector2:
	var px := _px()
	return (at / px).round() * px


# A flat square, a whole number of pixels
func _bit(at: Vector2, pixels: int, colour: Color, z: int) -> ColorRect:
	var b := ColorRect.new()
	b.size = Vector2.ONE * pixels * _px()
	b.color = colour
	b.z_index = z
	b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_world().add_child(b)
	b.global_position = _snap(at)
	return b


# One heart pops up and floats off
func _heart(at: Vector2) -> void:
	var d: Array = FX.hearts
	var s := _anim(d[0], d[1], at, 20.0, 0, false, HEART_POP + [11, 11, 11, 11])
	if kit.has("tint"):
		s.modulate = kit.tint
	var tw := s.create_tween().set_parallel()
	tw.tween_property(s, "global_position", _snap(at + Vector2(randi_range(-8, 8), -40) * _px()), 0.5).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_SINE)
	tw.tween_property(s, "modulate:a", 0.0, 0.2).set_delay(0.3)


func _show_shock(on: bool, delta: float) -> void:
	if not on:
		if _shock:
			_shock.visible = false
		return
	if _shock == null:
		_shock = Sprite2D.new()
		_shock.texture = SHOCKWAVES[kit.shock]
		_shock.hframes = 4
		_shock.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		_shock.z_index = 1
		_shock.modulate = kit.get("shock_tint", Color.WHITE)
		player.add_child(_shock)
	_shock.visible = true
	_shock_t += delta
	_shock.frame = int(_shock_t * 15.0) % 4
	var dir := signf(player.motion.x)
	var spr: Sprite2D = player.sprite
	# just ahead of you, same pixels as you (it's a child of the player, so use the sprite's own scale)
	_shock.scale = spr.scale
	_shock.flip_h = dir < 0.0
	_shock.position = spr.position + Vector2(dir * 26.0, 2.0) * absf(spr.scale.y)
	_shock.rotation = spr.rotation


func _ghost(colour: Color, shift := Vector2.ZERO) -> void:
	var spr: Sprite2D = player.sprite
	if spr.texture == null:
		return
	var g := Sprite2D.new()
	g.texture = spr.texture
	g.hframes = spr.hframes
	g.vframes = spr.vframes
	g.frame = spr.frame
	g.flip_h = spr.flip_h
	g.centered = spr.centered
	g.offset = spr.offset
	g.region_enabled = spr.region_enabled
	g.region_rect = spr.region_rect
	g.texture_filter = spr.texture_filter
	g.modulate = colour   # flat tint, like the game's own afterimages
	g.z_index = player.z_index - 1
	_world().add_child(g)
	g.global_transform = spr.global_transform
	g.global_position += shift
	var tw := g.create_tween()
	tw.tween_property(g, "modulate:a", 0.0, 0.25)
	tw.tween_callback(g.queue_free)


func _dust(at: Vector2, size: float, dir: float) -> void:
	var s := _fx("dust", at + Vector2(0, -26) * _px(), 0, dir > 0.0)
	var tw := s.create_tween()
	tw.tween_property(s, "global_position", s.global_position + Vector2(dir * 18.0, -4.0) * _px() * size, 0.25)


# Sonic boom: the vapour cone, facing the way you go
func _boom(size: float) -> void:
	var dir := signf(player.motion.x) if player.motion.x != 0.0 else (-1.0 if player.sprite.flip_h else 1.0)
	var at := _center() + Vector2(dir * 10.0, 0) * _px()
	_fx("boom", at, 0, dir > 0.0)


# Little square bits (rocks, psychic debris) flung up: whole pixels, flat colours
func _debris(at: Vector2, count: int, colour: Color, float_up := false) -> void:
	if _lite():
		count = count / 2
	for i in count:
		var b := _bit(at + Vector2(randi_range(-12, 12), -2) * _px(), 1 if randf() < 0.6 else 2, colour.darkened(0.3 * (randi() % 2)), player.z_index + 1)
		var to := b.global_position + Vector2(randi_range(-40, 40), randi_range(-45, -20)) * _px()
		var tw := b.create_tween()
		if float_up:
			tw.tween_property(b, "global_position", to + Vector2(0, -20) * _px(), 0.6).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_SINE)
			tw.parallel().tween_property(b, "modulate:a", 0.0, 0.1).set_delay(0.5)
		else:
			tw.tween_property(b, "global_position", to, 0.22).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
			tw.tween_property(b, "global_position", Vector2(to.x + (to.x - at.x) * 0.3, at.y), 0.28).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
		tw.tween_callback(b.queue_free)


# --- Fire ---

func _flame_burst(at: Vector2, size: float) -> void:
	_fx("fire_boost", at, -1)
	_fx("blast", at, 0, false, false, [0, 1])


func _ember(fast: bool) -> void:
	# a pixel or two of fire, going through the flame colours as it rises
	var cols := [Color(1.0, 0.94, 0.55), Color(1.0, 0.62, 0.15), Color(0.9, 0.22, 0.1), Color(0.45, 0.12, 0.35)]
	var e := _bit(_center() + Vector2(randi_range(-10, 10), randi_range(-12, 18)) * _px(), 1 if randf() < 0.7 else 2, cols[0], player.z_index + (1 if randf() < 0.5 else -1))
	var drift := Vector2(-signf(player.motion.x) * randi_range(20, 50) if fast else randi_range(-8, 8), randi_range(-40, -20)) * _px()
	var tw := e.create_tween().set_parallel()
	tw.tween_property(e, "global_position", e.global_position + drift, 0.6)
	var steps := e.create_tween()
	for c in cols.slice(1):
		steps.tween_interval(0.15)
		steps.tween_callback(e.set.bind("color", c))
	steps.tween_interval(0.15)
	steps.tween_callback(e.queue_free)


# A row of flames racing out along the floor, burning for a moment
func _fire_wave(feet: Vector2, dir: float) -> void:
	var tree := get_tree()
	for i in (3 if _lite() else 5):
		if not is_instance_valid(player):
			return
		var f := _fx("flame", feet + Vector2(dir * (22 + i * 20), 0) * _px(), 0, randf() < 0.5, false,
			[0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 0, 1, 2, 3, 4, 5, 6])
		var tw := f.create_tween()
		tw.tween_property(f, "modulate:a", 0.0, 0.4).set_delay(1.1)
		await tree.create_timer(0.05).timeout


# --- Freeze frames ---

static func _hitstop_on() -> bool:
	return HITSTOP and not Net.online and Engine.time_scale == 1.0


func _hitstop(time: float) -> void:
	if time <= 0.0 or (_stops == 0 and not _hitstop_on()):
		return
	var tree := get_tree()
	_stops += 1
	Engine.time_scale = 0.05
	await tree.create_timer(time, true, false, true).timeout
	_stops -= 1
	if _stops <= 0:
		_stops = 0
		Engine.time_scale = 1.0
