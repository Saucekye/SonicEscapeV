extends Node2D
# Neo Metal Sonic's phase 2: Super Metal Sonic (like the 35th anniversary short).
# When Neo's health runs out he's blown away... then Metal Sonic flies back in, the seven Chaos Emeralds
# circle him and spiral in, and he powers up: lightning all over him, afterimages behind him. His music
# starts on the flash.
# Three moves, each with a clear warning first:
# - Lightning rush: he winds up at one side (his lightning flares, the floor in front of him flickers), then
#   tears across the arena wrapped in lightning with afterimages behind him, leaving it crackling on the
#   floor. Jump him.
# - Golden beam: lines of light gather into him, a band across the screen flickers, then a huge beam
#   fires along it. Low ones: jump. High ones (below half health): stay down.
# - Meteor slam: he's above you, flares, then stomps straight down, the sky hits where he lands and waves of
#   lightning run both ways. Jump them. (His fireballs, in the running part, are the only fire.)
# Between moves he hovers near you: that's when you hit him.
# At half health he goes all out and it becomes a running fight (like Flowery's): you're always running,
# the sky and the floor's neon lines tear by, streaks of light and embers fly past, and he flies ahead:
# throws fireballs back at you (low: jump, high: stay down), fires the beam back along the floor or high,
# and drops right back by you now and then (hit him then). Added by neometalfight.gd.
# Same pixels as the characters (his own sheet, recoloured gold), whole-pixel steps, flat colours.

const StormFx := preload("res://Scripts/Effects/storm_fx.gd")
const DANGER := preload("res://Scripts/Effects/danger_fx.gd")   # aim lines, the red flicker, trails
const SHEET := preload("res://Sprites/Characters/MetalSonic/supermetalsonic-sheet.png")
const PLAIN := preload("res://Sprites/Characters/MetalSonic/metalsonic.png")
const MUSIC := preload("res://Music/Boss/Super Metal Sonic/What I'm Made Of.mp3")
const GOLD_HIT := preload("res://Sprites/Effects/Pack/impact_gold.png")     # 7 frames
const SPARKS := preload("res://Sprites/Effects/Pack/sparks.png")            # 12 frames
const CRACKLE := preload("res://Sprites/Effects/Pack/crackle.png")          # 16 frames: lightning coming off him
const FIRE_BOOST := preload("res://Sprites/Effects/fireboosteffect.png")    # 4 frames: his fireballs (the only fire)
const EXPLODE := preload("res://misc/explode/explode.png")                  # 8 frames
const SPARK_BIG := preload("res://Sprites/Effects/Super/spark_heavy.png")   # 5 frames
const GOLD := Color(1.0, 0.97, 0.62)         # his lightning: yellow-white
const BOLT_WHITE := Color(1.0, 1.0, 0.92)
## His golden aura: pixel art round his own outline, flat colours (inside to out), flame tongues flickering up
const AURA_COLS := [Color8(255, 246, 190), Color8(255, 214, 72), Color8(240, 150, 24)]
const AURA_BANDS := [1, 3, 5]            ## how far out each colour goes, in his pixels
const AURA_FLAMES := 9                   ## longest flame tongue, in his pixels
const AURA_FPS := 12.0
const BOLT_MAT := preload("res://Shaders/bolt_gold.gdshader")
## Now and then a little lightning comes off him (seconds between). He's speed and gold, not a storm (that's Surge)
@export var arc_every := Vector2(0.9, 2.2)
@export var between_phases := 2.5     ## after Neo falls, this long (quiet) before he comes back as Super Metal
@export var hurt_hold := 0.8           ## beaten: he holds his hurt pose this long before he falls
@export var after_defeat_wait := 1.8   ## after he's fallen off screen, this long before the next thing
## His energy: flat gold, yellow, white (the beam, the slam)
const BEAM_COLS := [Color8(240, 168, 32), Color8(255, 226, 96), Color8(255, 252, 228)]

static var _bolt_mat: ShaderMaterial
static func _tint(b: Node) -> void:
	if _bolt_mat == null:
		_bolt_mat = ShaderMaterial.new()
		_bolt_mat.shader = BOLT_MAT
	for c in b.get_children():
		if c is CanvasItem:
			c.material = _bolt_mat
const BOOM_SFX := preload("res://Sounds/SonicSFX/Break Speed.wav")
const CHARGE_SFX := preload("res://Sounds/SonicSFX/rev.MP3")
const EMERALDS := [preload("res://Sprites/Salvage/Emeralds/emerald_1_green.png"), preload("res://Sprites/Salvage/Emeralds/emerald_2_red.png"),
	preload("res://Sprites/Salvage/Emeralds/emerald_3_blue.png"), preload("res://Sprites/Salvage/Emeralds/emerald_4_yellow.png"),
	preload("res://Sprites/Salvage/Emeralds/emerald_5_cyan.png"), preload("res://Sprites/Salvage/Emeralds/emerald_6_purple.png"),
	preload("res://Sprites/Salvage/Emeralds/emerald_7_white.png")]

@export var health_share := 0.65         ## his health, times Neo's (was 0.85)
@export var sfx_db := -10.0             ## his sounds (were 0: too loud)
@export var music_db := -14.0           ## his song (was -8: too loud)
@export var hover_gap := 260.0           ## how far from you he hovers between moves
@export var rest_time := Vector2(1.1, 1.6)   ## between moves (quicker below half health)
@export var hover_zip_every := 0.45      ## between moves he zips round you this often (he's that fast)
@export var rush_windup := 0.7
@export var rush_speed := 2300.0
@export var beam_charge := 1.0
@export var beam_time := 0.55
@export var beam_height := 46.0          ## how thick the beam is
@export var slam_flare := 0.45
@export var wave_speed := 560.0
@export_group("Running (half health)")
@export var run_speed := 700.0           ## how fast the world goes by
@export var sky_scroll := 0.25           ## the sky goes by this much slower
@export var fireballs := 3               ## per volley
@export var fireball_speed := 900.0
@export var catch_up_every := 3          ## he drops back to you after this many moves
@export var catch_up_time := 3.2

const PX := 1.40625       # one of his art pixels, in the world: 1.25x the characters' pixels (a bit bigger than you)
const FEET := 27.0        # from the middle of his frame down to his feet, in art pixels
const F_FLY := [75, 76, 77]
const F_RISE := [61, 62, 63, 64, 65, 66, 67]
const F_REV := [82, 83, 84, 85, 86, 87]
const F_DASH := [48, 49, 50]   # his dash (dark blue, lightning and afterimages round him)
const F_SKID := [78, 79]
const F_SLAM := [59, 60]
const F_READY := [44]
const F_HURT := [69]

var fight: Node2D
var spr: Sprite2D
var cine: Node
var _floor := 0.0
var _left := 0.0
var _right := 0.0
var _anim: Array = F_FLY
var _fps := 10.0
var _t := 0.0
var _once := false
var _then: Array = []
var _busy := true
var _active := false
var _dead := false
var _aura: Array = []
var _music: AudioStreamPlayer
var _sfx: AudioStreamPlayer
var _was_level_music := false


func _ready() -> void:
	add_to_group("hurts_super")   # everything of his gets through Super forms (his touch too, see _touch)
	fight = get_parent()
	spr = fight.get("sprite")
	var touch := spr.get_node_or_null("AttackBox")
	if touch:
		touch.add_to_group("hurts_super")
	cine = preload("res://Scripts/Effects/boss_cine.gd").new()
	add_child(cine)
	_music = AudioStreamPlayer.new()
	_music.stream = MUSIC
	_music.volume_db = music_db
	_music.bus = &"Music"
	add_child(_music)
	_sfx = AudioStreamPlayer.new()
	_sfx.volume_db = sfx_db
	_sfx.bus = &"SFX"
	add_child(_sfx)
	_find_arena()
	_transform()


func _exit_tree() -> void:
	if _running:
		FloweryRun.stop(get_tree())
	if _was_level_music and "stream_paused" in MusicManager:
		MusicManager.stream_paused = false


func _find_arena() -> void:
	var c: Vector2 = fight.get_node("Marker2D3").global_position
	var space := fight.get_world_2d().direct_space_state
	var q := PhysicsRayQueryParameters2D.create(c + Vector2(0, -400), c + Vector2(0, 1500), 4)
	var hit := space.intersect_ray(q)
	_floor = hit.position.y if hit else c.y + 40.0
	_left = fight.get_node("Marker2D1").global_position.x - 120.0
	_right = fight.get_node("Marker2D2").global_position.x + 220.0
	for side in [-1.0, 1.0]:   # the walls, if they're nearer
		var w := space.intersect_ray(PhysicsRayQueryParameters2D.create(Vector2(c.x, _floor - 60.0), Vector2(c.x + side * 2000.0, _floor - 60.0), 4))
		if w:
			if side < 0.0:
				_left = maxf(_left, w.position.x + 50.0)
			else:
				_right = minf(_right, w.position.x - 50.0)


# --- His sprite ---

func _process(delta: float) -> void:
	if not is_instance_valid(spr) or (spr.texture != SHEET and spr.texture != PLAIN):
		return   # still Neo
	_t += delta * _fps
	var i := int(_t)
	if i >= _anim.size():
		if _once:
			_once = false
			if not _then.is_empty():
				_anim = _then
			_t = 0.0
			i = 0
		else:
			i %= _anim.size()
	spr.frame = _anim[mini(i, _anim.size() - 1)]
	_aura_frame(delta)
	# the lightning on him follows, flipped with him
	for f in _aura:
		if is_instance_valid(f):
			f.flip_h = spr.flip_h
	if spr.texture != SHEET or _dead:
		return
	# lightning coming off him now and then (the game's lightning, gold)
	_arc_t -= delta
	if _arc_t <= 0.0:
		_arc_t = randf_range(arc_every.x, arc_every.y)
		_arc()
	# afterimages whenever he moves fast
	var moved := spr.global_position.distance_to(_last_pos)
	_last_pos = spr.global_position
	_ghost_t -= delta
	var speed := moved / maxf(delta, 0.001)
	if _ghost_t <= 0.0 and speed > 120.0:
		_ghost_t = 0.035 if speed > 500.0 else 0.09   # a trail of afterimages, thicker the faster he goes
		_ghost()


var _arc_t := 0.0
var _halo: Sprite2D
var _halo_t := 0.0
static var _halo_cache := {}    # frame -> [4 flickers]
static var _sheet_img: Image

func _aura_frame(delta: float) -> void:
	if not is_instance_valid(_halo):
		return
	_halo.visible = spr.texture == SHEET and not _dead
	if not _halo.visible:
		return
	_halo_t += delta * AURA_FPS
	var looks: Array = _halo_looks(spr.frame)
	_halo.texture = looks[int(_halo_t) % looks.size()]
	_halo.flip_h = spr.flip_h
	_halo.offset = spr.offset


# His outline grown out in flat bands, with flames licking up (4 flickers a frame, made once)
func _halo_looks(frame: int) -> Array:
	if _halo_cache.has(frame):
		return _halo_cache[frame]
	if _sheet_img == null:
		_sheet_img = SHEET.get_image()
		if _sheet_img.is_compressed():
			_sheet_img.decompress()
	var fw := SHEET.get_width() / 10
	var fh := SHEET.get_height() / 9
	var pad: int = AURA_BANDS[-1] + AURA_FLAMES
	var w := fw + pad * 2
	var h := fh + pad * 2
	var far := 99
	var d := PackedInt32Array()
	d.resize(w * h)
	d.fill(far)
	var ox := (frame % 10) * fw
	var oy := (frame / 10) * fh
	for y in fh:
		for x in fw:
			if _sheet_img.get_pixel(ox + x, oy + y).a > 0.5:
				d[(y + pad) * w + x + pad] = 0
	# how far each pixel is from him (round, not square)
	for y in h:
		for x in w:
			var i := y * w + x
			if x > 0: d[i] = mini(d[i], d[i - 1] + 2)
			if y > 0:
				d[i] = mini(d[i], d[i - w] + 2)
				if x > 0: d[i] = mini(d[i], d[i - w - 1] + 3)
				if x < w - 1: d[i] = mini(d[i], d[i - w + 1] + 3)
	for y in range(h - 1, -1, -1):
		for x in range(w - 1, -1, -1):
			var i := y * w + x
			if x < w - 1: d[i] = mini(d[i], d[i + 1] + 2)
			if y < h - 1:
				d[i] = mini(d[i], d[i + w] + 2)
				if x < w - 1: d[i] = mini(d[i], d[i + w + 1] + 3)
				if x > 0: d[i] = mini(d[i], d[i + w - 1] + 3)
	var rng := RandomNumberGenerator.new()
	var out: Array = []
	for v in 4:
		rng.seed = frame * 31 + v * 7 + 1
		var tongue := PackedInt32Array()   # each column's flame, in pixels (whole columns, so it stays chunky)
		tongue.resize(w)
		var x0 := 0
		while x0 < w:
			var run := rng.randi_range(2, 3)
			var len := rng.randi_range(0, AURA_FLAMES) if rng.randf() < 0.6 else 0
			for k in run:
				if x0 + k < w:
					tongue[x0 + k] = maxi(len - k, 0)
			x0 += run
		var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
		for y in h:
			for x in w:
				var here := d[y * w + x]
				var band := -1
				if here > 0 and here <= AURA_BANDS[-1] * 2:
					for b in AURA_BANDS.size():
						if here <= AURA_BANDS[b] * 2:
							band = b
							break
				elif here > 0:
					# a flame licking up from the aura below: gold, orange at the tip
					for k in range(1, tongue[x] + 1):
						if y + k < h and d[(y + k) * w + x] <= AURA_BANDS[-1] * 2:
							band = 1 if k * 2 < tongue[x] else 2
							break
				if band < 0:
					continue
				img.set_pixel(x, y, AURA_COLS[band])
		out.append(ImageTexture.create_from_image(img))
	_halo_cache[frame] = out
	return out

var _ghost_t := 0.0
var _last_pos := Vector2.ZERO

func _arc() -> void:
	var b := StormFx.pixel_bolt(self, spr.global_position + Vector2(randf_range(-16, 16), randf_range(-14, 22)) * PX,
			randf_range(30.0, 64.0), randi() % 4, 2 + randi() % 3, randf() < 0.5)
	_tint(b)
	b.z_index = spr.z_index + 1
	StormFx.play_once(b, [2, 3, 4, 5], 0.16)


func _play(frames: Array, fps: float, once := false, then: Array = []) -> void:
	if _anim == frames and not once:
		return
	_anim = frames
	_fps = fps
	_t = 0.0
	_once = once
	_then = then


func _put(at: Vector2) -> void:
	spr.global_position = (at / PX).round() * PX


func _feet_at(x: float, y_feet: float) -> Vector2:
	return Vector2(x, y_feet - FEET * PX)


func _face(x: float) -> void:
	spr.flip_h = x < spr.global_position.x


func _player() -> Node2D:
	return BossTargets.pick(fight)


# --- The transformation ---

func _transform() -> void:
	# Neo's music stops the moment he's beaten
	if "stream_paused" in MusicManager and not MusicManager.stream_paused:
		MusicManager.stream_paused = true
		_was_level_music = true
	var arena := fight.get_parent() if fight else null
	if arena:
		for a in arena.find_children("*", "AudioStreamPlayer", true, false):
			if a != _music and (a as AudioStreamPlayer).bus == &"Music" and (a as AudioStreamPlayer).playing:
				(a as AudioStreamPlayer).stop()
	# Neo's blown away
	cine.bars(true, 0.25)
	cine.freeze(0.2)
	StormFx.flash(self, 0.6, 0.3)
	StormFx.shake(self, 10.0, 0.4)
	fight.anim.play("death")
	var fall := create_tween()
	fall.tween_property(spr, "global_position", spr.global_position + Vector2(0, 900), 1.0).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	await fall.finished
	fight.anim.stop()
	spr.visible = false
	# quiet for a while: he's gone... then it starts
	await (Engine.get_main_loop() as SceneTree).create_timer(between_phases, false).timeout
	if not is_inside_tree():
		return
	# the arena darkens
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.0)
	dim.size = Vector2(9000, 6000)
	dim.position = Vector2(-4500, -3000)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dim.z_index = 3
	add_child(dim)
	create_tween().tween_property(dim, "color:a", 0.6, 0.6)
	await _wait(0.9)
	# Metal Sonic (himself, not gold yet) flies back in from below
	var centre: Vector2 = fight.get_node("Marker2D6").global_position
	centre.y = clampf(centre.y, _floor - 330.0, _floor - 160.0)
	spr.texture = PLAIN
	spr.hframes = 10
	spr.vframes = 9
	spr.rotation = 0.0
	spr.scale = Vector2.ONE * PX / maxf(absf(fight.global_scale.x), 0.001)
	spr.z_index = 4
	spr.visible = true
	_body()
	_put(centre + Vector2(0, 500))
	_face(centre.x - 1.0)
	_play(F_RISE, 16.0, true, F_FLY)
	var rise := create_tween()
	rise.tween_property(spr, "global_position", centre, 0.8).set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
	await rise.finished
	cine.close_in(true, 1.2, spr)
	await _wait(0.4)
	# the seven emeralds, one by one, circling him
	var gems: Array[Sprite2D] = []
	for i in EMERALDS.size():
		var g := Sprite2D.new()
		g.texture = EMERALDS[i]
		g.hframes = 9
		g.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		g.scale = Vector2.ONE * 18.0 / (EMERALDS[i].get_height() * 0.4)
		g.z_index = 6
		add_child(g)
		var a := TAU * i / 7.0 - PI / 2.0
		g.global_position = centre + Vector2(cos(a), sin(a) * 0.6) * 110.0
		gems.append(g)
		_tone(0.9 + i * 0.1)
		await _wait(0.12)
	# they spin in, faster and closer, and he flickers gold
	var t := 0.0
	var spun := 0.0
	while t < 1.3:
		var d := get_process_delta_time()
		t += d
		var k := t / 1.3
		spun += (1.5 + 10.0 * k * k) * d
		for i in gems.size():
			var a := TAU * i / 7.0 - PI / 2.0 + spun
			gems[i].global_position = centre + Vector2(cos(a), sin(a) * 0.6) * lerpf(110.0, 6.0, k * k)
			gems[i].frame = (int(t * 12.0 * (1.0 + 2.0 * k)) + i) % 9
		spr.texture = SHEET if (int(t * lerpf(5.0, 22.0, k)) % 2 == 1 and k > 0.3) else PLAIN
		await (Engine.get_main_loop() as SceneTree).process_frame
	for g in gems:
		if is_instance_valid(g):   # (may be gone already)
			g.queue_free()
	# the flash: Super Metal Sonic, and his music
	spr.texture = SHEET
	cine.freeze(0.15)
	StormFx.flash(self, 0.95, 0.6, Color(1.0, 0.95, 0.7))
	StormFx.shake(self, 14.0, 0.7)
	_sound(BOOM_SFX, 0.8)
	_music.play()
	_aura_on()
	_fx(GOLD_HIT, 7, centre, 18.0, 2)
	if is_instance_valid(dim):   # (may be gone already)
		dim.queue_free()
	await _wait(0.5)
	fight.max_health = maxi(roundi(fight.max_health * health_share), 1)
	fight.health = fight.max_health
	fight.update_health_bar.emit(fight.health, fight.max_health)
	var display := fight.get_parent().get_node_or_null("BossHPDisplay")
	if display and display.has_method("_set_new_boss"):
		display._set_new_boss(fight, "Super Metal Sonic")
	await _wait(1.6)
	cine.close_in(false, 0.5)
	cine.bars(false, 0.35)
	fight.begin = true   # he can be hit again
	_active = true
	_busy = false
	_loop()


# His hitbox and touch, sized for his sprite (in his pixels)
func _body() -> void:
	var ab0 := spr.get_node_or_null("AttackBox")
	if ab0:
		ab0.add_to_group("hurts_super")
	var hb := spr.get_node_or_null("HitBox") as Area2D
	if hb:
		hb.position = Vector2(0, 4)
		hb.monitoring = true
		hb.monitorable = true
		var cs := hb.get_node_or_null("CollisionShape2D") as CollisionShape2D
		if cs:
			var r := RectangleShape2D.new()
			r.size = Vector2(40, 50)
			cs.shape = r
			cs.position = Vector2.ZERO
	var ab := spr.get_node_or_null("AttackBox") as Area2D
	if ab:
		ab.position = Vector2(0, 4)
		ab.monitorable = false
		ab.monitoring = false
		var cs := ab.get_node_or_null("CollisionShape2D") as CollisionShape2D
		if cs:
			var r := RectangleShape2D.new()
			r.size = Vector2(34, 44)
			cs.shape = r
			cs.position = Vector2.ZERO


func _touch(on: bool, core := false) -> void:
	var ab := spr.get_node_or_null("AttackBox") as Area2D
	if ab:
		ab.monitorable = on
		ab.add_to_group("hurts_super")
		var cs := ab.get_node_or_null("CollisionShape2D") as CollisionShape2D
		if cs and cs.shape is RectangleShape2D:
			# the rush: just the fireball's core, down at his feet (jump it); otherwise his body
			(cs.shape as RectangleShape2D).size = Vector2(30, 22) if core else Vector2(34, 44)
			cs.position = Vector2(0, FEET - 13) if core else Vector2.ZERO


# Lightning crackling over him, and his golden aura behind
func _aura_on() -> void:
	_halo = Sprite2D.new()
	_halo.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_halo.show_behind_parent = true
	spr.add_child(_halo)


func _flare(big: bool) -> void:
	if is_instance_valid(_halo):
		_halo.modulate = Color(1.25, 1.2, 1.05) if big else Color.WHITE   # the aura flares up
	for f in _aura:
		if is_instance_valid(f):
			f.modulate = Color(1.6, 1.4, 1.0) if big else Color.WHITE


# --- The fight ---

func _loop() -> void:
	var order := ["rush", "spread", "beam", "dive", "slam", "angle"]
	var n := 0
	while _active and is_inside_tree():
		if _low():
			await _go_running()
			_run_loop()
			return
		await _hover(randf_range(rest_time.x, rest_time.y) * (0.65 if _low() else 1.0))
		if not _active:
			return
		if _low():
			continue
		match order[n % order.size()]:
			"spread":
				await _spread()
			"dive":
				await _dives()
			"angle":
				await _angle_beam()
				if _low() and _active:
					await _angle_beam()
			"rush":
				await _rush()
				if _low() and _active:
					await _rush()
			"beam":
				await _beam(false)
				if _low() and _active:
					await _beam(true)
			"slam":
				await _slam()
		n += 1


func _low() -> bool:
	return float(fight.health) <= float(fight.max_health) * 0.5


# Hovers near you (your chance to hit him), bobbing a pixel
func _hover(time: float) -> void:
	_play(F_FLY, 10.0)
	_flare(false)
	var t := 0.0
	var next_blink := hover_zip_every
	while t < time and _active:
		var p := _player()
		if p and t >= next_blink:
			next_blink = t + hover_zip_every
			if randf() < hover_blink:   # zips to your other side
				var other := -1.0 if spr.global_position.x >= p.global_position.x else 1.0
				_blink(Vector2(clampf(p.global_position.x + other * hover_gap, _left + 40.0, _right - 40.0), spr.global_position.y))
		if p:
			var side := 1.0 if spr.global_position.x >= p.global_position.x else -1.0
			var x := clampf(p.global_position.x + side * hover_gap, _left + 40.0, _right - 40.0)
			var want := Vector2(x, _floor - FEET * PX - 70.0 + (PX if int(t * 3.0) % 2 == 0 else 0.0))
			_put(spr.global_position.lerp(want, minf(get_process_delta_time() * 2.5, 1.0)))
			_face(p.global_position.x)
		t += get_process_delta_time()
		await (Engine.get_main_loop() as SceneTree).process_frame


# LIGHTNING RUSH: he winds up at one side and goes - but he's so fast it's his afterimage tearing across,
# wrapped in lightning, while he's already somewhere else (hit him there)
func _rush() -> void:
	var p := _player()
	var from_left := p == null or p.global_position.x > (_left + _right) * 0.5
	var start := _feet_at(_left + 30.0 if from_left else _right - 30.0, _floor)
	var goal_x := _right - 30.0 if from_left else _left + 30.0
	await _blink(start)
	spr.flip_h = not from_left
	_play(F_REV, 18.0)
	_flare(true)
	_sound(CHARGE_SFX, 1.3)
	_warning(Rect2(minf(start.x, goal_x), _floor - 60.0, absf(goal_x - start.x), 60.0), rush_windup)
	await _wait(rush_windup)
	if not _active:
		return
	_sound(BOOM_SFX, 1.1)
	StormFx.shake(self, 4.0, 0.2)
	var dir := 1.0 if from_left else -1.0
	# the afterimage goes...
	var ghost := _decoy(F_DASH, 16.0)
	var hit := _hazard(Vector2(34, 40), ghost.global_position)
	# ...and he's already over there, up high
	var px := p.global_position.x if p else (_left + _right) * 0.5
	_blink(Vector2(clampf(px - dir * hover_gap * 0.6, _left + 40.0, _right - 40.0), _floor - FEET * PX - 150.0))
	var last := ghost.global_position.x
	while _active and is_instance_valid(ghost) and (goal_x - ghost.global_position.x) * dir > 4.0:
		var d := get_process_delta_time()
		ghost.global_position.x = move_toward(ghost.global_position.x, goal_x, rush_speed * d)
		hit.global_position = ghost.global_position
		if absf(ghost.global_position.x - last) >= 34.0:
			last = ghost.global_position.x
			var trail := _copy(ghost.global_position, 0.5, 0.22)   # a string of him behind it
			trail.frame = ghost.frame
		if p:
			_face(p.global_position.x)
		await (Engine.get_main_loop() as SceneTree).process_frame
	if is_instance_valid(hit):
		hit.queue_free()
	if is_instance_valid(ghost):
		_fx(SPARKS, 12, ghost.global_position + Vector2(-dir * 10, FEET * PX - 6), 26.0, 1)
		_fade(ghost)
	_play(F_FLY, 10.0)
	_flare(false)
	await _wait(0.45)


# GOLDEN BEAM: the light gathers into him, a band flickers - and halfway through charging he's gone,
# his afterimage still charging there and firing it, him somewhere else
func _beam(high: bool) -> void:
	var p := _player()
	var on_left := p != null and p.global_position.x > (_left + _right) * 0.5
	var x := _left + 40.0 if on_left else _right - 40.0
	var band_y := _floor - (150.0 if high else 26.0)
	var stand_y := band_y if high else _floor - FEET * PX   # low: on the floor, firing along it
	await _blink(Vector2(x, stand_y))
	spr.flip_h = not on_left
	_play(F_REV, 14.0)
	_flare(true)
	_sound(CHARGE_SFX, 0.8)
	var dir := 1.0 if on_left else -1.0
	var far := _screen_edge(1.0 if on_left else -1.0)   # right across the screen
	var band := Rect2(minf(x, far), band_y - beam_height * 0.5, absf(far - x), beam_height)
	_warning(band, beam_charge)
	var origin := spr.global_position
	var ghost: Sprite2D = null
	var t := 0.0
	while t < beam_charge and _active:
		if ghost == null and t >= beam_charge * 0.45:
			# he's not there any more: it's his afterimage charging
			ghost = _decoy(F_REV, 14.0)
			var other_y := _floor - FEET * PX - (40.0 if high else 170.0)
			_blink(Vector2(clampf((p.global_position.x if p else x) + dir * hover_gap * 0.5, _left + 40.0, _right - 40.0), other_y))
		if randf() < 0.6:
			_gather(origin + Vector2(dir * 18.0, 0))
		if p and ghost:
			_face(p.global_position.x)
		t += get_process_delta_time()
		await (Engine.get_main_loop() as SceneTree).process_frame
	if not _active:
		if ghost:
			if is_instance_valid(ghost):   # (may be gone already)
				ghost.queue_free()
		return
	_play(F_FLY, 10.0)
	await _fire_beam(band, origin)
	if ghost:
		_fade(ghost)
	_flare(false)
	await _wait(0.3)


# Somewhere you can see, a little in from the edges (he used to blink up off the top and seem gone)
func _on_screen(at: Vector2) -> Vector2:
	var view: Rect2 = get_viewport().get_canvas_transform().affine_inverse() * get_viewport().get_visible_rect()
	view = view.grow(-70.0)
	return Vector2(clampf(at.x, view.position.x, view.end.x), clampf(at.y, view.position.y + 40.0, view.end.y))


# The edge of what you can see (and a bit past it), so beams go right across the screen, never stop short
func _screen_edge(dir: float) -> float:
	var view: Rect2 = get_viewport().get_canvas_transform().affine_inverse() * get_viewport().get_visible_rect()
	return (view.end.x + 1500.0) if dir > 0.0 else (view.position.x - 1500.0)   # far past it: the camera moves while it fires


func _beam_from(x: float, band_y: float, dir: float) -> void:
	_play(F_REV, 14.0)
	_flare(true)
	_sound(CHARGE_SFX, 0.8)
	var far := _screen_edge(dir)
	var band := Rect2(minf(x, far), band_y - beam_height * 0.5, absf(far - x), beam_height)
	_warning(band, beam_charge * 0.8)
	var t := 0.0
	while t < beam_charge * 0.8 and _active:
		if randf() < 0.6:
			_gather(spr.global_position + Vector2(dir * 18.0, 0))
		t += get_process_delta_time()
		await (Engine.get_main_loop() as SceneTree).process_frame
	if _active:
		await _fire_beam(band)
	_flare(false)


func _fire_beam(band: Rect2, from := Vector2.INF) -> void:
	if from == Vector2.INF:
		from = spr.global_position
	# the beam: solid gold energy, flat bands (gold, yellow, a white core), flickering a pixel at a time
	_sound(BOOM_SFX, 0.7)
	StormFx.flash(self, 0.45, 0.25, Color(1.0, 0.95, 0.7))
	StormFx.shake(self, 9.0, beam_time)
	var b := _hazard(band.size, band.get_center())
	var toward_left := from.x > band.get_center().x
	var start_x := band.position.x if toward_left else band.end.x   # the far end: where it hits
	var beam := Node2D.new()
	beam.z_index = 5
	add_child(beam)
	var near_x := from.x + (-14.0 if toward_left else 14.0)
	beam.global_position = (Vector2((near_x + start_x) * 0.5, band.get_center().y) / PX).round() * PX
	var length := absf(start_x - near_x)
	var layers: Array = []
	for k in 3:
		layers.append(_rect(beam, Vector2(length, beam_height * [1.0, 0.62, 0.28][k]), BEAM_COLS[k]))
	_fx(SPARK_BIG, 5, from + Vector2(-18.0 if toward_left else 18.0, 0), 20.0, 1)
	_fx(EXPLODE, 8, Vector2(start_x, band.get_center().y), 18.0, 1)
	var t2 := 0.0
	var fr := 0
	while t2 < beam_time and is_instance_valid(b):
		fr += 1
		for k in 3:   # each band a pixel thicker or thinner every other frame
			var hgt: float = beam_height * [1.0, 0.62, 0.28][k] + (PX * 2.0 if (fr / 2 + k) % 2 == 0 else 0.0)
			var r: ColorRect = layers[k]
			r.size.y = roundf(hgt / PX) * PX
			r.position.y = -roundf(r.size.y / PX * 0.5) * PX
		t2 += get_process_delta_time()
		await (Engine.get_main_loop() as SceneTree).process_frame
	if is_instance_valid(b):
		(b.get_child(0) as CollisionShape2D).set_deferred("disabled", true)
	# and it thins out in steps
	for k in [0.5, 0.25]:
		if not is_instance_valid(beam):
			break
		for i in 3:
			var r: ColorRect = layers[i]
			r.size.y = maxf(roundf(beam_height * [1.0, 0.62, 0.28][i] * k / PX), 1.0) * PX
			r.position.y = -roundf(r.size.y / PX * 0.5) * PX
		await _wait(0.06)
	if is_instance_valid(beam):
		beam.queue_free()
	if is_instance_valid(b):
		b.queue_free()


# METEOR SLAM: over you, a flare, then down - his afterimage drops, he's already over you again,
# and the real one comes down a beat later. Lightning runs both ways each time
func _slam() -> void:
	var p := _player()
	var x: float = clampf(p.global_position.x if p else (_left + _right) * 0.5, _left + 40.0, _right - 40.0)
	await _blink(Vector2(x, _floor - FEET * PX - 260.0))
	_play(F_RISE, 16.0, true, [F_RISE[-1]])
	_flare(true)
	_warning(Rect2(x - 40.0, _floor - 50.0, 80.0, 50.0), slam_flare)
	await _wait(slam_flare)
	if not _active:
		return
	# the afterimage drops...
	_play(F_SLAM, 14.0)
	var ghost := _decoy(F_SLAM, 14.0)
	var hit := _hazard(Vector2(34, 44), ghost.global_position)
	# ...and he's over where you are now
	p = _player()
	var x2: float = clampf(p.global_position.x if p else x, _left + 40.0, _right - 40.0)
	if absf(x2 - x) < 90.0:
		x2 = clampf(x + (90.0 if randf() < 0.5 else -90.0), _left + 40.0, _right - 40.0)
	_blink(Vector2(x2, _floor - FEET * PX - 240.0))
	_play(F_RISE, 16.0, true, [F_RISE[-1]])
	_warning(Rect2(x2 - 40.0, _floor - 50.0, 80.0, 50.0), slam_flare)
	await _drop(ghost, hit)
	await _wait(maxf(slam_flare - 0.25, 0.1))
	if not _active:
		return
	# the real one
	_play(F_SLAM, 14.0)
	_touch(true)
	await _drop(spr, null)
	_touch(false)
	_play(F_READY, 1.0)
	_flare(false)
	await _wait(0.6)   # landed: a moment to hit him


# Something of his falling straight down onto the floor (him, or his afterimage), and the strike when it lands
func _drop(who: Node2D, hit: Area2D) -> void:
	var y := who.global_position.y
	var vy := 300.0
	while _active and is_instance_valid(who) and y < _floor - FEET * PX:
		var d := get_process_delta_time()
		vy += 5200.0 * d
		y = minf(y + vy * d, _floor - FEET * PX)
		if who == spr:
			_put(Vector2(spr.global_position.x, y))
		else:
			who.global_position.y = y
		if hit:
			hit.global_position = who.global_position
		await (Engine.get_main_loop() as SceneTree).process_frame
	if not is_instance_valid(who):
		return
	var at := who.global_position.x
	_sound(BOOM_SFX, 0.9)
	StormFx.shake(self, 10.0, 0.35)
	_fx(EXPLODE, 8, Vector2(at, _floor - 24.0), 18.0, 2)   # a golden blast where it lands
	_fx(GOLD_HIT, 7, Vector2(at, _floor - 20.0), 18.0, 2)
	for side in [-1.0, 1.0]:
		_wave(at, side)
	if hit:
		if is_instance_valid(hit):   # (may be gone already)
			hit.queue_free()
	if who != spr:
		_fade(who)


# --- Faster than you can see: he's just somewhere else ---

@export_group("Teleport speed")
@export var blink_trail := 8             ## afterimages strung along the way when he zips somewhere
@export var hover_blink := 0.8           ## chance, every so often while hovering, he zips to your other side

# He's gone - a string of him along the way - and he's there
func _blink(to: Vector2) -> void:
	to = _on_screen(to)   # never somewhere you can't see him
	var from := spr.global_position
	if from.distance_to(to) < 8.0:
		_put(to)
		return
	# he's so fast he's just there: copies of him all the way along (the newest brightest), and a streak
	for k in blink_trail + 1:
		var f := float(k) / float(blink_trail + 1)
		_copy(from.lerp(to, f), 0.25 + 0.55 * f, 0.05 + 0.12 * f)
	_put(to)   # just afterimages (no dots)


# A line of gold squares where he went, gone in a few steps
func _zip_line(a: Vector2, b: Vector2) -> void:
	var w := Node2D.new()
	w.z_index = spr.z_index - 1
	add_child(w)
	var n := clampi(int(a.distance_to(b) / (PX * 6.0)), 1, 80)
	for i in n:
		var r := ColorRect.new()
		r.size = Vector2.ONE * PX * 3.0
		r.mouse_filter = Control.MOUSE_FILTER_IGNORE
		r.color = AURA_COLS[1] if i % 2 == 0 else AURA_COLS[2]
		w.add_child(r)
		r.global_position = (a.lerp(b, float(i) / float(n)) / PX).round() * PX + Vector2(0, randi_range(-2, 2)) * PX
	var tw := w.create_tween()
	for k in [0.6, 0.3]:
		tw.tween_interval(0.05)
		tw.tween_callback(w.set.bind("modulate", Color(1, 1, 1, k)))
	tw.tween_interval(0.05)
	tw.tween_callback(w.queue_free)


# A flat gold copy of him, still, for a moment
func _copy(at: Vector2, alpha: float, life: float) -> Sprite2D:
	var g := Sprite2D.new()
	g.texture = spr.texture
	g.hframes = spr.hframes
	g.vframes = spr.vframes
	g.frame = spr.frame
	g.flip_h = spr.flip_h
	g.offset = spr.offset
	g.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	g.modulate = Color(1.0, 0.8, 0.25, maxf(alpha, 0.15))
	g.z_index = spr.z_index - 1
	add_child(g)
	g.global_scale = spr.global_scale
	g.global_position = (at / PX).round() * PX
	var tw := g.create_tween()
	tw.tween_interval(life)
	tw.tween_callback(g.queue_free)
	return g


# His afterimage left where he is, still moving (it does the attack); free it with _fade
func _decoy(frames: Array, fps: float) -> Sprite2D:
	var g := Sprite2D.new()
	g.texture = SHEET
	g.hframes = spr.hframes
	g.vframes = spr.vframes
	g.frame = frames[0]
	g.flip_h = spr.flip_h
	g.offset = spr.offset
	g.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	g.modulate = Color(1.0, 0.86, 0.45, 0.8)
	g.z_index = spr.z_index - 1
	add_child(g)
	g.global_scale = spr.global_scale
	g.global_position = spr.global_position
	var tw := g.create_tween().set_loops()
	for f in frames:
		tw.tween_callback(g.set.bind("frame", f))
		tw.tween_interval(1.0 / fps)
	return g


func _fade(g: Node2D) -> void:
	if not is_instance_valid(g):
		return
	var tw := g.create_tween()
	for k in 4:   # flickers out
		tw.tween_callback(g.set.bind("visible", k % 2 == 1))
		tw.tween_interval(1.0 / 15.0)
	tw.tween_callback(g.queue_free)


# --- Half health: the running fight ---

var _running := false
var _streak_t := 0.0
var _tick_t := 0.0
var _speed := 0.0
var _home := Vector2.ZERO
var _catching: Tween
var _wind: Node2D
@export var wind_push := 370.0          ## running fight: his power pushes you back toward the wall this fast (like Super Silver's)
@export var gust_push := 1.8            ## a gust pushes this many times harder
const WIND_COLS := [Color(1.0, 0.92, 0.55, 0.85), Color(1.0, 1.0, 0.9, 0.7), Color(0.95, 0.75, 0.3, 0.75)]

func _go_running() -> void:
	_busy = true
	# he goes all out: a frozen beat, a roar, his lightning flaring
	cine.bars(true, 0.2)
	cine.close_in(true, 0.35, spr)
	cine.freeze(0.2)
	StormFx.flash(self, 0.9, 0.5, Color(1.0, 0.9, 0.6))
	StormFx.shake(self, 16.0, 1.0)
	_sound(BOOM_SFX, 0.6)
	_play(F_REV, 20.0)
	_flare(true)
	for i in 3:
		_fx(GOLD_HIT, 7, spr.global_position + Vector2(randf_range(-30, 30), randf_range(-30, 20)), 18.0, 2)
		await _wait(0.15)
	await _wait(0.5)
	# and he's off: the world starts tearing by
	_home = Vector2(_right - 160.0, _floor - FEET * PX - 110.0)
	var go := create_tween()
	go.tween_property(spr, "global_position", _home, 0.5).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_running = true
	# a gale of gold pushing you back (Super Silver's wind, his colours)
	_wind = preload("res://Scenes/LevelChunks/psychic_wind.gd").new()
	_wind.px = 1.125
	_wind.cols = WIND_COLS
	add_child(_wind)
	cine.close_in(false, 0.4)
	cine.bars(false, 0.15)
	await go.finished
	_busy = false


func _physics_process(delta: float) -> void:
	if not _running:
		return
	if _dead or not _active:
		_speed = move_toward(_speed, 0.0, delta * 1500.0)
		if _speed <= 0.0:
			_running = false
			FloweryRun.stop(get_tree())
			return
	if (_dead or not _active) and is_instance_valid(_wind):
		_wind.queue_free()
	else:
		_speed = move_toward(_speed, run_speed, delta * 900.0)
	FloweryRun.run(BossTargets.ours(get_tree()), _speed, delta)
	# his wind shoves you back toward the wall (hard steps for gusts, never through the wall)
	if is_instance_valid(_wind):
		# (it eases off while he's dropped back to you, so you can get your hits in)
		var calm := 0.3 if _catching and _catching.is_valid() and _catching.is_running() else 1.0
		_wind.push(BossTargets.ours(get_tree()), wind_push, gust_push, delta, calm)
	# the sky goes by
	for pl in get_tree().current_scene.find_children("*", "ParallaxLayer", true, false):
		pl.motion_offset.x -= _speed * sky_scroll * (pl.motion_scale.x / 0.15) * delta   # nearer layers faster
	# the floor's neon lines, streaks of light and embers fly past
	_tick_t -= delta * _speed
	if _tick_t <= 0.0:
		_tick_t = 90.0
		_floor_tick()
	_streak_t -= delta
	if _streak_t <= 0.0:
		_streak_t = randf_range(0.02, 0.05)
		_streak()
		if randf() < 0.5:
			_ember()


const FloweryRun := preload("res://Scenes/Boss/flowery/flowery_run.gd")

func _run_loop() -> void:
	var n := 0
	while _active and is_inside_tree():
		await _run_hover(randf_range(1.1, 1.6))
		if not _active:
			return
		n += 1
		if n % (catch_up_every + 1) == 0:
			await _drop_back()
			continue
		match n % 4:
			0:
				await _fireballs()
			1:
				await _run_beam(randf() < 0.5)
			2:
				await _fan(spr.global_position, spread_shots, spread_arc)   # a fan back at you
				await _wait(0.5)
			3:
				await _fireballs()


# Flies ahead of you, bobbing, looking back
func _run_hover(time: float) -> void:
	_play(F_FLY, 14.0)
	_flare(false)
	var t := 0.0
	while t < time and _active:
		var want := _home + Vector2(0, PX * 2.0 if int(t * 4.0) % 2 == 0 else 0.0)
		_put(spr.global_position.lerp(want, minf(get_process_delta_time() * 3.0, 1.0)))
		spr.flip_h = true
		t += get_process_delta_time()
		await (Engine.get_main_loop() as SceneTree).process_frame


# Fireballs thrown back at you, low and high
func _fireballs() -> void:
	_play(F_REV, 18.0)
	_flare(true)
	for i in fireballs + (1 if float(fight.health) <= float(fight.max_health) * 0.25 else 0):
		if not _active:
			return
		var low := i % 2 == 0
		var y := _floor - (24.0 if low else 120.0)
		var edge := _screen_edge(-1.0)
		_warning(Rect2(edge, y - 22.0, spr.global_position.x - edge, 44.0), 0.35)   # right across the screen
		await _wait(0.35)
		_sound(BOOM_SFX, 1.4)
		_fireball(Vector2(spr.global_position.x - 20.0, y))
		await _wait(0.25)
	_flare(false)


func _fireball(at: Vector2) -> void:
	var h := _hazard(Vector2(40, 34), at)
	h.set_meta("psychic_ok", true)   # Silver can grab it and throw it back
	h.add_to_group("fire_attack")     # fire: Blaze doesn't burn
	h.add_to_group("psychic_ok")
	var f := Sprite2D.new()   # a ball of his fire (the fire boost), flying left
	f.texture = FIRE_BOOST
	f.hframes = 4
	f.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	f.scale = Vector2.ONE * StormFx.PX * 2.0   # big (whole pixels: two of his)
	f.flip_h = true
	h.add_child(f)
	(h.get_child(0) as CollisionShape2D).shape.size = Vector2(70, 56)   # and it hits as big as it looks
	var spin := f.create_tween().set_loops()
	for k in 4:
		spin.tween_callback(f.set.bind("frame", k))
		spin.tween_interval(1.0 / 16.0)
	var t := 0.0
	while is_instance_valid(h) and t < 3.0 and not h.has_meta("psychic"):
		var d := get_physics_process_delta_time()
		h.global_position.x -= (fireball_speed + _speed * 0.5) * d
		t += d
		if h.global_position.x < _left - 200.0:
			break
		if int(t * 30.0) % 3 == 0:
			_ghost_at(h.global_position)
		DANGER.in_flight(h, f, t, StormFx.PX)   # flickers red, a trail behind it
		await (Engine.get_main_loop() as SceneTree).physics_frame
	if is_instance_valid(h) and not h.has_meta("psychic"):
		h.queue_free()


# The beam fired back along the floor (jump) or high (stay down)
func _run_beam(high: bool) -> void:
	var band_y := _floor - (150.0 if high else 26.0)
	await _blink(Vector2(_home.x, band_y if high else _floor - FEET * PX))
	await _beam_from(spr.global_position.x, band_y, -1.0)
	await _blink(_home)


# He drops back right by you (bigger hitbox): hit him
func _drop_back() -> void:
	var p := _player()
	if p == null:
		return
	_play(F_FLY, 10.0)
	_flare(false)
	var hb := spr.get_node_or_null("HitBox/CollisionShape2D") as Node2D
	_catching = FloweryRun.catch_up(fight, spr, _home, p, catch_up_time, 120.0, 0.8, hb, 1.8)
	if _catching:
		await _catching.finished


func _floor_tick() -> void:
	# a neon line on the floor (like the short's red grid), going by at running speed
	var r := ColorRect.new()
	r.color = Color(1.0, 0.25, 0.35)
	r.size = Vector2(3, 7) * PX
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r.z_index = 2
	add_child(r)
	r.global_position = (Vector2(_right + 200.0, _floor - 7.0 * PX) / PX).round() * PX
	var tw := r.create_tween()
	tw.tween_property(r, "global_position:x", _left - 200.0, (_right - _left + 400.0) / maxf(_speed, 1.0))
	tw.tween_callback(r.queue_free)


func _streak() -> void:
	# a streak of light flying past (flat, a pixel tall)
	var r := ColorRect.new()
	r.color = Color(1.0, 0.9, 0.55, 0.9) if randf() < 0.5 else Color(1.0, 1.0, 1.0, 0.75)
	r.size = Vector2(randi_range(16, 56), 1) * PX
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r.z_index = -1
	add_child(r)
	r.global_position = (Vector2(_right + 100.0, randf_range(_floor - 420.0, _floor - 10.0)) / PX).round() * PX
	var tw := r.create_tween()
	tw.tween_property(r, "global_position:x", _left - 300.0, (_right - _left + 400.0) / maxf(_speed * 2.2, 1.0))
	tw.tween_callback(r.queue_free)


func _ember() -> void:
	# a spark off his power, rising and blown back
	var r := ColorRect.new()
	r.color = Color(1.0, 0.75, 0.2) if randf() < 0.7 else Color(1.0, 0.95, 0.7)
	r.size = Vector2.ONE * PX * (2 if randf() < 0.3 else 1)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r.z_index = 5
	add_child(r)
	var from := spr.global_position + Vector2(randf_range(-14, 14), randf_range(-10, 20)) * PX
	r.global_position = (from / PX).round() * PX
	var tw := r.create_tween()
	tw.tween_property(r, "global_position", from + Vector2(-randf_range(150, 300), -randf_range(20, 80)), 0.6)
	tw.tween_callback(r.queue_free)


func _ghost_at(at: Vector2) -> void:
	var r := ColorRect.new()
	r.color = Color(1.0, 0.7, 0.15, 0.6)
	r.size = Vector2(2, 2) * PX
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r.z_index = 4
	add_child(r)
	r.global_position = ((at + Vector2(16, randf_range(-8, 8))) / PX).round() * PX
	var tw := r.create_tween()
	tw.tween_interval(0.12)
	tw.tween_callback(r.queue_free)


# --- Pieces ---

# A flickering band where something's about to come through (flat, hard-edged)
func _warning(r: Rect2, time: float) -> void:
	# a flat gold band blinking where it's coming (top and bottom edges, a pixel thick), no lightning
	var w := Node2D.new()
	w.z_index = 2
	add_child(w)
	w.global_position = (r.get_center() / PX).round() * PX
	var horizontal := r.size.x >= r.size.y
	for side in [-1.0, 1.0]:
		var edge := _rect(w, Vector2(r.size.x, PX) if horizontal else Vector2(PX, r.size.y), Color(1.0, 0.82, 0.25))
		if horizontal:
			edge.position.y = roundf(side * r.size.y * 0.5 / PX) * PX
		else:
			edge.position.x = roundf(side * r.size.x * 0.5 / PX) * PX
	var fill := _rect(w, r.size, Color(1.0, 0.8, 0.2, 0.12))
	var t := 0.0
	while t < time and is_instance_valid(w):
		w.visible = int(t * 12.0) % 2 == 0
		t += get_process_delta_time()
		await (Engine.get_main_loop() as SceneTree).process_frame
	if is_instance_valid(w):
		w.queue_free()


func _hazard(size: Vector2, at: Vector2) -> Area2D:
	var h := Area2D.new()
	h.add_to_group("enemyattack")
	h.add_to_group("hurts_super")
	h.monitoring = false
	var cs := CollisionShape2D.new()
	var r := RectangleShape2D.new()
	r.size = size
	cs.shape = r
	h.add_child(cs)
	h.z_index = 5
	add_child(h)
	h.global_position = at
	return h


func _rect(host: Node, size: Vector2, c: Color) -> ColorRect:
	var r := ColorRect.new()
	r.color = c
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r.size = (size / PX).round() * PX
	r.position = -r.size * 0.5
	host.add_child(r)
	return r


# Lightning left crackling on the floor (hurts for a moment): the game's lightning, gold
func _fire(at: Vector2, time: float) -> void:
	var h := _hazard(Vector2(40, 36), at + Vector2(0, -18))
	var b := StormFx.pixel_bolt(h, at, 64.0, 0, 5, randf() < 0.5)
	b.modulate = GOLD
	StormFx.play_once(b, [5, 6, 7, 6, 5, 6, 7, 8], time)
	var tw := h.create_tween()
	tw.tween_interval(time)
	tw.tween_callback(h.queue_free)


# A wave of golden blasts running along the floor (his slam)
func _wave(x: float, dir: float) -> void:
	var h := _hazard(Vector2(34, 44), Vector2(x, _floor - 22.0))
	var b := _loop_fx(GOLD_HIT, 7, h, Vector2(0, 0), 18.0)
	b.position = Vector2(0, 2)
	b.flip_h = dir < 0.0
	var goal := (_right + 120.0) if dir > 0.0 else (_left - 120.0)
	var tw := h.create_tween()
	tw.tween_property(h, "global_position:x", goal, absf(goal - x) / wave_speed)
	tw.tween_callback(h.queue_free)


# A short streak of light running into his hand (the beam charging)
func _gather(to: Vector2) -> void:
	var a := randf() * TAU
	var from := to + Vector2(cos(a), sin(a)) * randf_range(90.0, 150.0)
	var r := ColorRect.new()
	r.color = Color(1.0, 0.9, 0.4) if randf() < 0.7 else Color.WHITE
	r.size = Vector2(2, 2) * PX
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r.z_index = 6
	add_child(r)
	r.global_position = (from / PX).round() * PX
	var tw := r.create_tween()
	for k in 4:   # in hard steps
		tw.tween_callback(func() -> void:
			if is_instance_valid(r):
				r.global_position = ((from.lerp(to, (k + 1) / 4.0)) / PX).round() * PX)
		tw.tween_interval(0.05)
	tw.tween_callback(r.queue_free)


# A flat gold copy of him left behind (the rush)
func _ghost() -> void:
	var g := Sprite2D.new()
	g.texture = spr.texture
	g.hframes = spr.hframes
	g.vframes = spr.vframes
	g.frame = spr.frame
	g.flip_h = spr.flip_h
	g.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	g.modulate = Color(1.0, 0.8, 0.25, 0.55)
	g.z_index = spr.z_index - 1
	add_child(g)
	g.global_scale = spr.global_scale
	g.global_position = spr.global_position
	var tw := g.create_tween()
	for a in [0.35, 0.15]:
		tw.tween_interval(0.06)
		tw.tween_callback(g.set.bind("modulate", Color(1.0, 0.8, 0.25, a)))
	tw.tween_interval(0.06)
	tw.tween_callback(g.queue_free)


# An effect playing round and round on someone (freed by whoever made it)
func _loop_fx(tex: Texture2D, frames: int, host: Node2D, at: Vector2, fps: float) -> Sprite2D:
	var s := Sprite2D.new()
	s.texture = tex
	s.hframes = frames
	s.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	s.z_index = 1
	host.add_child(s)
	s.position = at
	s.scale = Vector2.ONE * StormFx.PX / maxf(absf(host.global_scale.x), 0.001)   # 1:1 with the characters' pixels
	var tw := s.create_tween().set_loops()
	for k in frames:
		tw.tween_callback(s.set.bind("frame", k))
		tw.tween_interval(1.0 / fps)
	return s


func _fx(tex: Texture2D, frames: int, at: Vector2, fps: float, size := 1) -> void:
	var s := Sprite2D.new()
	s.texture = tex
	s.hframes = frames
	s.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	s.scale = Vector2.ONE * PX * size
	s.z_index = 6
	add_child(s)
	s.global_position = (at / PX).round() * PX
	var tw := s.create_tween()
	for k in frames:
		tw.tween_callback(s.set.bind("frame", k))
		tw.tween_interval(1.0 / (fps * 1.5))
	tw.tween_callback(s.queue_free)


func _sound(s: AudioStream, pitch := 1.0) -> void:
	_sfx.stream = s
	_sfx.pitch_scale = pitch
	_sfx.play()


func _tone(pitch: float) -> void:
	var a := AudioStreamPlayer.new()
	a.stream = preload("res://Sounds/SonicSFX/sparklesfx.MP3")
	a.pitch_scale = pitch
	a.volume_db = sfx_db - 6.0
	a.bus = &"SFX"
	add_child(a)
	a.play()
	a.finished.connect(a.queue_free)


func _wait(t: float) -> Signal:
	return get_tree().create_timer(t, false).timeout


# --- The end: the power leaves him ---

func defeat() -> void:
	if _dead:
		return
	_dead = true
	_active = false
	_touch(false)
	if _catching and _catching.is_valid():
		_catching.kill()
	cine.freeze(0.25)
	cine.bars(true, 0.2)
	cine.close_in(true, 0.5, spr)
	_music.stop()
	StormFx.flash(self, 0.8, 0.5, Color(1.0, 0.95, 0.7))
	StormFx.shake(self, 14.0, 0.8)
	_play(F_HURT, 1.0)
	# he flickers back to himself, the emeralds burst out of him
	for i in 8:
		spr.texture = PLAIN if i % 2 == 0 else SHEET
		await (Engine.get_main_loop() as SceneTree).create_timer(0.07, true, false, true).timeout
	spr.texture = PLAIN
	# his hurt pose, held: shaking a pixel
	var ht := 0.0
	var home := spr.global_position
	while ht < hurt_hold and is_inside_tree():
		spr.frame = F_HURT[0]
		spr.global_position = home + Vector2(PX if int(ht * 30.0) % 2 == 0 else -PX, 0)
		ht += get_process_delta_time()
		await (Engine.get_main_loop() as SceneTree).process_frame
	spr.global_position = home
	for f in _aura:
		if is_instance_valid(f):
			f.queue_free()
	_aura.clear()
	var at := spr.global_position
	for i in EMERALDS.size():
		var g := Sprite2D.new()
		g.texture = EMERALDS[i]
		g.hframes = 9
		g.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		g.scale = Vector2.ONE * 18.0 / (EMERALDS[i].get_height() * 0.4)
		g.z_index = 6
		add_child(g)
		g.global_position = at
		var a := TAU * i / 7.0
		var tw := g.create_tween()
		tw.tween_property(g, "global_position", at + Vector2(cos(a), sin(a)) * 900.0, 1.2).set_ease(Tween.EASE_OUT)
		tw.tween_callback(g.queue_free)
	_fx(GOLD_HIT, 7, at, 16.0, 3)
	# and falls, a quarter turn at a time
	var vel := Vector2(randf_range(-150, 150), -500)
	var t := 0.0
	while t < 1.6 and is_inside_tree():
		var d := get_process_delta_time()
		t += d
		vel.y += 1300.0 * d
		spr.global_position += vel * d
		spr.rotation = floorf(t * 8.0) * PI * 0.5
		await (Engine.get_main_loop() as SceneTree).process_frame
	cine.close_in(false, 0.0)
	cine.bars(false, 0.2)
	if not is_inside_tree():
		return
	# he's gone: a moment of quiet before whatever's next
	await (Engine.get_main_loop() as SceneTree).create_timer(after_defeat_wait, false).timeout
	if not is_inside_tree():
		return
	var end_anim := fight.get_node_or_null("TextureRect/AnimationPlayer") as AnimationPlayer
	if end_anim and end_anim.has_animation("end"):
		end_anim.play("end")
	GlobalCanvasLayer.tricks += 10
	Test.award_emerald(get_tree())   # after beating the run: an emerald
	fight.emit_signal("end")
	if is_instance_valid(fight):   # (may be gone already)
		fight.queue_free()



# --- Coming at you from every angle ---

@export_group("Angles")
@export var spread_shots := 5          ## orbs in a fan
@export var spread_arc := 70.0         ## degrees the fan covers, aimed at you
@export var spread_speed := 640.0
@export var dive_count := 3            ## diagonal dives in a row (his afterimages, from the top corners)
@export var dive_speed := 1900.0
@export var angle_beam_width := 26.0
@export var angle_beam_charge := 0.75

static var _orb_tex: Texture2D
static func _orb() -> Texture2D:
	if _orb_tex:
		return _orb_tex
	var img := Image.create(13, 13, false, Image.FORMAT_RGBA8)
	for y in 13:
		for x in 13:
			var d := Vector2(x - 6, y - 6).length()
			if d <= 6.2:
				img.set_pixel(x, y, Color8(150, 70, 10) if d > 5.3 else (BEAM_COLS[0] if d > 4.0 else (BEAM_COLS[1] if d > 2.2 else BEAM_COLS[2])))
	_orb_tex = ImageTexture.create_from_image(img)
	return _orb_tex


# One gold orb flying that way (Silver can grab it)
func _shot(from: Vector2, dir: Vector2, speed: float) -> void:
	var h := _hazard(Vector2(20, 20), from)
	h.set_meta("psychic_ok", true)
	h.add_to_group("psychic_ok")
	var s := Sprite2D.new()
	s.texture = _orb()
	s.scale = Vector2.ONE * StormFx.PX
	s.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	h.add_child(s)
	var t := 0.0
	while is_instance_valid(h) and t < 3.0 and not h.has_meta("psychic") and _active:
		var d := get_physics_process_delta_time()
		h.global_position += dir * speed * d
		s.global_position = (h.global_position / StormFx.PX).round() * StormFx.PX   # on the pixel grid
		t += d
		DANGER.in_flight(h, s, t, StormFx.PX)   # flickers red, a trail behind it
		await (Engine.get_main_loop() as SceneTree).physics_frame
	if is_instance_valid(h) and not h.has_meta("psychic"):
		h.queue_free()


# A fan of orbs aimed at you
func _fan(from: Vector2, count: int, arc: float) -> void:
	var p := _player()
	var aim: Vector2 = ((p.global_position + Vector2(0, -20)) if p else from + Vector2(-300, 200)) - from
	var base := aim.angle()
	# where they're going: a dotted line down the middle of the fan first
	DANGER.aim_line(self, spr, func() -> Vector2: return from + Vector2.from_angle(base) * 1600.0, 0.3, StormFx.PX)
	await _wait(0.3)
	if not _active:
		return
	for i in count:
		var a := base + deg_to_rad(lerpf(-arc * 0.5, arc * 0.5, float(i) / float(maxi(count - 1, 1))))
		_shot(from, Vector2.from_angle(a), spread_speed)
	_sound(BOOM_SFX, 1.5)
	StormFx.shake(self, 3.0, 0.15)


# ENERGY FAN: he zips up over you and lets a fan of gold orbs go at you (two when he's hurt)
func _spread() -> void:
	var p := _player()
	var x := clampf((p.global_position.x if p else (_left + _right) * 0.5) + (hover_gap if randf() < 0.5 else -hover_gap), _left + 40.0, _right - 40.0)
	await _blink(Vector2(x, _floor - FEET * PX - 220.0))
	_play(F_REV, 18.0)
	_flare(true)
	_sound(CHARGE_SFX, 1.2)
	await _wait(0.45)
	for v in (2 if _low() else 1):
		if not _active:
			return
		await _fan(spr.global_position, spread_shots, spread_arc)
		await _wait(0.45)
	_play(F_FLY, 10.0)
	_flare(false)
	await _wait(0.3)


# A dotted pixel line where something's coming, blinking
func _warn_line(a: Vector2, b: Vector2, time: float) -> void:
	var w := Node2D.new()
	w.z_index = 2
	add_child(w)
	var steps := int(a.distance_to(b) / 22.0)
	for i in steps + 1:
		var at := a.lerp(b, float(i) / float(maxi(steps, 1)))
		var r := _rect(w, Vector2.ONE * StormFx.PX * 2.0, Color(1.0, 0.82, 0.25, 0.85))
		r.global_position = (at / StormFx.PX).round() * StormFx.PX
	var t := 0.0
	while t < time and is_instance_valid(w):
		w.visible = int(t * 12.0) % 2 == 0
		t += get_process_delta_time()
		await (Engine.get_main_loop() as SceneTree).process_frame
	if is_instance_valid(w):
		w.queue_free()


# DIAGONAL DIVES: up top, then his afterimages come swooping down at you from the top corners,
# one side then the other
func _dives() -> void:
	await _blink(Vector2((_left + _right) * 0.5, _floor - FEET * PX - 300.0))
	_play(F_FLY, 10.0)
	_flare(true)
	for i in dive_count + (1 if _low() else 0):
		if not _active:
			return
		var p := _player()
		var tx: float = p.global_position.x if p else (_left + _right) * 0.5
		var from_left := i % 2 == 0
		var start := Vector2((_left - 40.0) if from_left else (_right + 40.0), _floor - 430.0)
		var target := Vector2(tx, _floor - 20.0)
		var dir := (target - start).normalized()
		await _warn_line(start, target, 0.38)
		if not _active:
			return
		var ghost := _decoy(F_DASH, 16.0)
		ghost.global_position = start
		ghost.flip_h = not from_left
		var hit := _hazard(Vector2(32, 32), start)
		_sound(BOOM_SFX, 1.3)
		var last := start
		while _active and is_instance_valid(ghost) and ghost.global_position.y < target.y:
			var d := get_process_delta_time()
			ghost.global_position += dir * dive_speed * d
			hit.global_position = ghost.global_position
			if ghost.global_position.distance_to(last) > 30.0:
				last = ghost.global_position
				var trail := _copy(ghost.global_position, 0.5, 0.2)
				trail.frame = ghost.frame
				trail.flip_h = ghost.flip_h
			await (Engine.get_main_loop() as SceneTree).process_frame
		if is_instance_valid(hit):
			hit.queue_free()
		if is_instance_valid(ghost):
			_fx(GOLD_HIT, 7, Vector2(ghost.global_position.x, _floor - 20.0), 18.0, 1)
			StormFx.shake(self, 5.0, 0.15)
			_fade(ghost)
		await _wait(0.12)
	_flare(false)
	await _wait(0.4)


# ANGLED BEAM: from up in a corner he aims the beam at you - a dotted line first, then solid gold energy
# along it (drawn in square pixels, stepped, like the rest)
func _angle_beam() -> void:
	var p := _player()
	var px_: float = p.global_position.x if p else (_left + _right) * 0.5
	var from_left := px_ > (_left + _right) * 0.5
	await _blink(Vector2((_left + 50.0) if from_left else (_right - 50.0), _floor - FEET * PX - 320.0))
	spr.flip_h = not from_left
	_play(F_REV, 14.0)
	_flare(true)
	_sound(CHARGE_SFX, 0.9)
	p = _player()
	var origin := spr.global_position
	var aim: Vector2 = ((p.global_position + Vector2(0, -16)) if p else origin + Vector2(300, 300)) - origin
	var dir := aim.normalized()
	var far := origin + dir * 3200.0   # past the screen
	await _warn_line(origin, far, angle_beam_charge)   # the whole way, like the beam
	if not _active:
		return
	_play(F_FLY, 10.0)
	_sound(BOOM_SFX, 0.7)
	StormFx.flash(self, 0.4, 0.2, Color(1.0, 0.95, 0.7))
	StormFx.shake(self, 8.0, beam_time)
	# the hit: a long box turned along the beam
	var hit := Area2D.new()
	hit.add_to_group("enemyattack")
	hit.add_to_group("hurts_super")
	hit.monitoring = false
	var cs := CollisionShape2D.new()
	var r := RectangleShape2D.new()
	r.size = Vector2(origin.distance_to(far), angle_beam_width)
	cs.shape = r
	hit.add_child(cs)
	add_child(hit)
	hit.global_position = (origin + far) * 0.5
	hit.rotation = dir.angle()
	# the look: square pixels stepped along the line, three flat bands
	var beam := Node2D.new()
	beam.z_index = 5
	add_child(beam)
	var fr := [0]
	beam.draw.connect(func():
		var step: float = StormFx.PX * 2.0
		var n := int(origin.distance_to(far) / step)
		var widths := [angle_beam_width, angle_beam_width * 0.62, angle_beam_width * 0.28]
		for band in 3:
			var wdt: float = roundf((widths[band] + (StormFx.PX * 2.0 if (fr[0] / 2 + band) % 2 == 0 else 0.0)) / StormFx.PX) * StormFx.PX
			for i in n:
				var at: Vector2 = ((origin + dir * step * i) / StormFx.PX).round() * StormFx.PX
				beam.draw_rect(Rect2(beam.to_local(at) - Vector2.ONE * wdt * 0.5, Vector2.ONE * wdt), BEAM_COLS[band]))
	var t := 0.0
	while t < beam_time and _active:
		fr[0] += 1
		beam.queue_redraw()
		t += get_process_delta_time()
		await (Engine.get_main_loop() as SceneTree).process_frame
	if is_instance_valid(hit):   # (may be gone already)
		hit.queue_free()
	if is_instance_valid(beam):   # (may be gone already)
		beam.queue_free()
	_flare(false)
	await _wait(0.35)
