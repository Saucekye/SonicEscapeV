extends Node2D
# Super form looks: a soft gold glow behind him, gold sparkles drifting off, and a burst when he transforms.
# Follows the player it's made for; goes when they stop being super.

@export var glow_size := 150.0            ## the glow behind him, world pixels across
@export var glow_alpha := 0.42
@export var glow_pulse_speed := 6.0
@export var sparkle_amount := 22
@export var sparkle_spread := 30.0        ## how far from him sparkles start
@export var burst_amount := 48            ## sparkles in the transform burst
@export var burst_speed := Vector2(220, 460)
@export var streak := true                ## a long gold streak behind him at high speed
@export var streak_speed := 1300.0        ## faster than this and the streak shows
@export var streak_length := 16           ## how many points it keeps (longer = longer streak)
@export var streak_width := 34.0
const GOLD := Color(1.0, 0.86, 0.25)
# The 7 Chaos Emeralds, for the transformation (the same sprites as in Salvage: 9 spinning frames each)
const EMERALDS := [preload("res://Sprites/Salvage/Emeralds/emerald_1_green.png"), preload("res://Sprites/Salvage/Emeralds/emerald_2_red.png"),
	preload("res://Sprites/Salvage/Emeralds/emerald_3_blue.png"), preload("res://Sprites/Salvage/Emeralds/emerald_4_yellow.png"),
	preload("res://Sprites/Salvage/Emeralds/emerald_5_cyan.png"), preload("res://Sprites/Salvage/Emeralds/emerald_6_purple.png"),
	preload("res://Sprites/Salvage/Emeralds/emerald_7_white.png")]
const EMERALD_FRAMES := 9
@export var emerald_size := 34.0           ## how big the emeralds are in the transformation, world pixels
@export var emerald_spin_fps := 14.0
const WHITE_GOLD := Color(1.0, 0.97, 0.75)
const SPARKLE_COLOR := Color.WHITE        # the sparkles flying around him

var player: Node2D
static var _add_mat: CanvasItemMaterial
static func add_material() -> CanvasItemMaterial:
	if _add_mat == null:
		_add_mat = CanvasItemMaterial.new()
		_add_mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	return _add_mat

# Low graphics (phones, weak computers): fewer sparkles and afterimages, no streak
static func lite() -> bool:
	return Test.display != null and Test.display.low()
static var red := false     # Super Sonic 2: the gold goes red
static var white := false   # Hyper Sonic: the gold goes white
const HYPER_AURA_SIZE := 1.3    # Hyper's rainbow aura, bigger than the gold glow
const HYPER_AURA_TALL := 1.35   # and taller
const HYPER_AURA_ALPHA := 0.85  # and stronger

# a rainbow fading in from the tail end (red at the back, through to violet, white at the head)
static func rainbow(alpha: float) -> Gradient:
	var g := Gradient.new()
	g.set_color(0, Color(1.0, 0.1, 0.1, 0.0))
	g.set_color(1, Color(1.0, 1.0, 1.0, alpha))
	var cols := [Color(1.0, 0.15, 0.1), Color(1.0, 0.6, 0.1), Color(1.0, 1.0, 0.2), Color(0.3, 1.0, 0.3), Color(0.25, 0.6, 1.0), Color(0.7, 0.35, 1.0)]
	for i in cols.size():
		var t := 0.12 + 0.13 * i
		g.add_point(t, Color(cols[i], alpha * clampf(t * 1.6, 0.2, 1.0)))
	return g

# gold to red for Super Sonic 2, white for Hyper Sonic, anything else left alone
static func tint(c: Color) -> Color:
	if not (red or white) or c.s < 0.2 or c.h < 0.05 or c.h > 0.2:
		return c
	if white:
		return Color.from_hsv(c.h, c.s * 0.15, maxf(c.v, 0.95), c.a)
	return Color.from_hsv(0.0, maxf(c.s, 0.75), c.v, c.a)
var _glow: Sprite2D
var _sparkles: CPUParticles2D
var _t := 0.0
var _streak: Line2D

func _ready() -> void:
	top_level = true
	z_index = 0
	var add := add_material()
	# Glow
	var g := GradientTexture2D.new()
	g.fill = GradientTexture2D.FILL_RADIAL
	g.fill_from = Vector2(0.5, 0.5)
	g.fill_to = Vector2(1.0, 0.5)
	g.width = 128
	g.height = 128
	var grad := Gradient.new()
	if white:
		# Hyper: a rainbow aura, green in the middle out to red
		grad.set_color(0, Color(0.75, 1.0, 0.7, 0.9))
		grad.set_color(1, Color(1.0, 0.15, 0.1, 0.0))
		grad.add_point(0.35, Color(0.35, 1.0, 0.3, 0.7))
		grad.add_point(0.6, Color(1.0, 0.85, 0.2, 0.45))
		grad.add_point(0.82, Color(1.0, 0.3, 0.15, 0.25))
	else:
		grad.set_color(0, tint(Color(1.0, 0.9, 0.35, 1.0)))
		grad.set_color(1, tint(Color(1.0, 0.7, 0.1, 0.0)))
		grad.add_point(0.45, tint(Color(1.0, 0.8, 0.2, 0.45)))
	g.gradient = grad
	_glow = Sprite2D.new()
	_glow.texture = g
	_glow.material = add
	_glow.scale = Vector2.ONE * glow_size / 128.0
	if white:
		_glow.scale *= HYPER_AURA_SIZE
		_glow.scale.y *= HYPER_AURA_TALL   # taller, like flames
	add_child(_glow)
	# Sparkles
	_sparkles = _make_particles(sparkle_amount / 2 if lite() else sparkle_amount, 0.7, false)
	_sparkles.emission_shape = CPUParticles2D.EMISSION_SHAPE_SPHERE
	_sparkles.emission_sphere_radius = sparkle_spread
	_sparkles.direction = Vector2(0, -1)
	_sparkles.spread = 180.0
	_sparkles.gravity = Vector2(0, -60)
	_sparkles.initial_velocity_min = 10.0
	_sparkles.initial_velocity_max = 50.0
	_sparkles.material = add
	add_child(_sparkles)
	# Streak
	_streak = Line2D.new()
	_streak.top_level = true
	_streak.width = streak_width
	var wc := Curve.new()
	wc.add_point(Vector2(0, 0))
	wc.add_point(Vector2(1, 1))
	_streak.width_curve = wc
	var sg := Gradient.new()
	if white:
		sg = rainbow(0.85)
	else:
		sg.set_color(0, tint(Color(1.0, 0.7, 0.1, 0.0)))
		sg.set_color(1, Color(1.0, 0.97, 0.8, 0.9))
		sg.add_point(0.6, tint(Color(1.0, 0.85, 0.3, 0.6)))
	_streak.gradient = sg
	_streak.material = add
	_streak.joint_mode = Line2D.LINE_JOINT_ROUND
	_streak.z_index = -1
	add_child(_streak)
	_follow()


func _make_particles(amount: int, life: float, one_shot: bool) -> CPUParticles2D:
	var p := CPUParticles2D.new()
	p.amount = amount
	p.lifetime = life
	p.one_shot = one_shot
	p.local_coords = false
	p.texture = _spark_texture()
	p.scale_amount_min = 0.6
	p.scale_amount_max = 1.2
	var ramp := Gradient.new()
	ramp.set_color(0, SPARKLE_COLOR)
	ramp.set_color(1, Color(SPARKLE_COLOR, 0.0))
	p.color_ramp = ramp
	return p


static var _spark_tex: Texture2D

# A little 4-point twinkle
static func _spark_texture() -> Texture2D:
	if _spark_tex:
		return _spark_tex
	var img := Image.create(9, 9, false, Image.FORMAT_RGBA8)
	for i in 9:
		var a := 1.0 - absf(i - 4) / 5.0
		img.set_pixel(i, 4, Color(1, 1, 1, a))
		img.set_pixel(4, i, Color(1, 1, 1, a))
	img.set_pixel(4, 4, Color.WHITE)
	_spark_tex = ImageTexture.create_from_image(img)
	return _spark_tex


# The transformation, like a cutscene: time stops, black bars, the world goes dark round him and the camera
# pushes in; the 7 emeralds appear one by one and circle him, faster and closer, while he flickers between
# his normal and super colours; then a flash, the burst, and everything comes back
@export var cine_dim := 0.72            ## how dark the world goes round him
@export var cine_bars := 0.11           ## black bars, part of the screen height each
@export var cine_push := 1.5            ## camera push-in (rounded to whole pixels)
@export var cine_gem_gap := 0.11        ## seconds between each emerald appearing
@export var cine_spin := 0.85           ## seconds they spin in
@export var cine_radius := 78.0         ## how far round him they start

func transform_show(_duration: float = 0.8, _slow: float = 0.3) -> void:
	var tree := get_tree()
	var spr: Sprite2D = player.get_node("Sprite2D")
	var gold_tex: Texture2D = spr.texture
	var plain_tex = player.get("_texture_before")
	var gold_mat: Material = spr.material
	var plain_mat = player.get("_fx_before").get("sprite", null) if player.get("_fx_before") is Dictionary else null
	player.set("super_showing", true)
	if plain_tex:
		spr.texture = plain_tex   # still himself until the flash
		spr.material = plain_mat
	visible = false
	var frozen := not Net.online
	if frozen:
		Engine.time_scale = 0.0001   # everything stops but the show
	# Bars, the dark, the push-in
	var bars := _cine_bars()
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0)
	dim.size = Vector2(8000, 6000)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dim.z_index = player.z_index - 1
	get_parent().add_child(dim)
	dim.global_position = player.global_position - dim.size * 0.5
	_real(dim.create_tween()).tween_property(dim, "color:a", cine_dim, 0.3)
	var cam := get_viewport().get_camera_2d()
	var zoom_before := cam.zoom if cam else Vector2.ONE
	if cam:
		_real(cam.create_tween()).tween_property(cam, "zoom", _pixel_zoom(cam, cine_push), 0.45).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_tone(0.7)
	await _wait(tree, 0.35)
	# The emeralds, one by one, each with a note
	var gems: Array[Sprite2D] = []
	for i in EMERALDS.size():
		var g := Sprite2D.new()
		g.texture = EMERALDS[i]
		g.hframes = EMERALD_FRAMES
		g.scale = Vector2.ONE * emerald_size / (EMERALDS[i].get_height() * 0.4)
		g.z_index = player.z_index + 2
		get_parent().add_child(g)
		var a := TAU * i / EMERALDS.size() - PI / 2.0
		g.global_position = player.global_position + Vector2(cos(a), sin(a) * 0.6) * cine_radius
		g.modulate.a = 0.0
		_real(g.create_tween()).tween_property(g, "modulate:a", 1.0, 0.08)
		gems.append(g)
		_tone(0.9 + i * 0.1)
		await _wait(tree, cine_gem_gap)
	await _wait(tree, 0.15)
	# Spin in, faster and closer; he flickers between himself and super
	var t := 0.0
	var start := Time.get_ticks_msec()
	var last := start
	var spun := 0.0
	while t < cine_spin and is_instance_valid(player):
		var k := t / cine_spin
		var now := Time.get_ticks_msec()
		spun += (1.5 + 10.0 * k * k) * (now - last) / 1000.0   # real time: the game's is stopped
		last = now
		var radius := lerpf(cine_radius, 6.0, k * k)
		for i in gems.size():
			var a := TAU * i / gems.size() - PI / 2.0 + spun
			gems[i].global_position = player.global_position + Vector2(cos(a), sin(a) * 0.6) * radius
			gems[i].frame = (int(t * emerald_spin_fps * (1.0 + 2.0 * k)) + i) % EMERALD_FRAMES
		if plain_tex:
			var rate := lerpf(5.0, 22.0, k)   # flicker, quicker and quicker
			var on := int(t * rate) % 2 == 1 and k > 0.25
			spr.texture = gold_tex if on else plain_tex
			spr.material = gold_mat if on else plain_mat
		await tree.process_frame
		t = (Time.get_ticks_msec() - start) / 1000.0
	for g in gems:
		if is_instance_valid(g):   # (may be gone already)
			g.queue_free()
	# The flash: he's super
	if is_instance_valid(player):
		spr.texture = gold_tex
		spr.material = gold_mat
	visible = true
	if is_instance_valid(player):
		player.set("super_showing", false)
	_flash()
	_tone(1.0, true)
	if frozen:
		Engine.time_scale = 1.0
	burst()
	vfx("spark", global_position, get_parent(), 1.125)   # same pixels as the characters
	var c := get_viewport().get_camera_2d()
	if c and c.has_method("kick"):
		c.kick(14.0, 0.4)
	# Back to the game
	var out := dim.create_tween()
	out.tween_property(dim, "color:a", 0.0, 0.4)
	out.tween_callback(dim.queue_free)
	if cam and is_instance_valid(cam):
		cam.create_tween().tween_property(cam, "zoom", zoom_before, 0.5).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN_OUT)
	_bars_out(bars)


# Tweens that run while time is stopped
func _real(tw: Tween) -> Tween:
	tw.set_ignore_time_scale(true)
	return tw


func _wait(tree: SceneTree, time: float) -> Signal:
	return tree.create_timer(time, true, false, true).timeout


# The camera pushed in by about "by", landing on whole screen pixels per art pixel
func _pixel_zoom(cam: Camera2D, by: float) -> Vector2:
	var apws: float = cam.get("art_pixel_world_size") if cam.get("art_pixel_world_size") else 1.125
	var stretch: float = cam.call("_screen_stretch") if cam.has_method("_screen_stretch") else 1.0
	var n: float = maxf(1.0, roundf(cam.zoom.x * apws * stretch))
	var n2: float = maxf(n + 1.0, roundf(n * by))
	return Vector2.ONE * n2 / (apws * stretch)


func _cine_bars() -> CanvasLayer:
	var layer := CanvasLayer.new()
	layer.layer = 85
	for top in [true, false]:
		var r := ColorRect.new()
		r.color = Color.BLACK
		r.mouse_filter = Control.MOUSE_FILTER_IGNORE
		r.anchor_right = 1.0
		r.anchor_top = 0.0 if top else 1.0
		r.anchor_bottom = r.anchor_top
		r.offset_top = 0.0
		r.offset_bottom = 0.0
		r.set_meta("top", top)
		layer.add_child(r)
	get_tree().current_scene.add_child(layer)
	var h: float = get_viewport().get_visible_rect().size.y * cine_bars
	for r in layer.get_children():
		var tw := _real(r.create_tween())
		if r.get_meta("top"):
			tw.tween_property(r, "offset_bottom", h, 0.3).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		else:
			tw.tween_property(r, "offset_top", -h, 0.3).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	return layer


func _bars_out(layer: CanvasLayer) -> void:
	for r in layer.get_children():
		var tw := r.create_tween()
		tw.tween_property(r, "offset_bottom" if r.get_meta("top") else "offset_top", 0.0, 0.35).set_delay(0.25)
	var done := layer.create_tween()
	done.tween_interval(0.7)
	done.tween_callback(layer.queue_free)


# Whole screen flash: gold, red for Super 2, white then the rainbow for Hyper
func _flash() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 90
	var r := ColorRect.new()
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	r.color = Color(1, 1, 1, 0.95) if white else tint(Color(1.0, 0.93, 0.6, 0.9))
	layer.add_child(r)
	get_tree().current_scene.add_child(layer)
	var tw := r.create_tween()
	if white:
		for c in [Color(0.6, 1.0, 0.6, 0.6), Color(1.0, 0.9, 0.4, 0.5), Color(1.0, 0.45, 0.4, 0.4), Color(0.6, 0.7, 1.0, 0.3)]:
			tw.tween_property(r, "color", c, 0.07)
	tw.tween_property(r, "color:a", 0.0, 0.45)
	tw.tween_callback(layer.queue_free)


# A note for each emerald (the sparkle sound, pitched)
func _tone(pitch: float, big := false) -> void:
	if not is_instance_valid(player):
		return
	var a := AudioStreamPlayer.new()
	a.stream = preload("res://Sounds/SonicSFX/sparklesfx.MP3")
	a.pitch_scale = pitch
	a.volume_db = 0.0 if big else -8.0
	a.bus = &"SFX" if AudioServer.get_bus_index("SFX") >= 0 else &"Master"
	a.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(a)
	a.play()
	a.finished.connect(a.queue_free)


func burst() -> void:
	var b := _make_particles(burst_amount / 2 if lite() else burst_amount, 0.6, true)
	b.explosiveness = 1.0
	b.direction = Vector2(1, 0)
	b.spread = 180.0
	b.gravity = Vector2.ZERO
	b.initial_velocity_min = burst_speed.x
	b.initial_velocity_max = burst_speed.y
	b.damping_min = 300.0
	b.damping_max = 500.0
	b.scale_amount_min = 1.2
	b.scale_amount_max = 2.2
	var add := add_material()
	b.material = add
	get_parent().add_child(b)
	b.global_position = global_position
	b.emitting = true
	b.finished.connect(b.queue_free)
	# and the glow swells for a moment
	_glow.scale = Vector2.ONE * glow_size * 2.2 / 128.0
	create_tween().tween_property(_glow, "scale", Vector2.ONE * glow_size / 128.0, 0.4).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


func _process(delta: float) -> void:
	if not is_instance_valid(player) or not player.get("is_super"):
		queue_free()
		return
	_t += delta
	_follow()
	var pulse := 0.5 + 0.5 * sin(_t * glow_pulse_speed)
	_glow.modulate.a = (HYPER_AURA_ALPHA if white else glow_alpha) * (0.75 + 0.25 * pulse)
	# more sparkles the faster he goes
	var speed: float = (player.get("motion") as Vector2).length() if player.get("motion") is Vector2 else 0.0
	_sparkles.speed_scale = 1.0 + clampf(speed / 1500.0, 0.0, 1.5)
	# the streak: grows behind him when he's really going, fades when he slows
	if streak and speed > streak_speed and visible and not lite():
		_streak.add_point(global_position)
		while _streak.get_point_count() > streak_length:
			_streak.remove_point(0)
	elif _streak.get_point_count() > 0:
		_streak.remove_point(0)


func _follow() -> void:
	if is_instance_valid(player):
		var spr := player.get_node_or_null("Sprite2D") as Node2D
		global_position = spr.global_position if spr else player.global_position
		visible = player.is_visible_in_tree()


# --- The transformation's shockwave: a beat of stillness, a gold ring, the screen shakes ---
const IMPACT_STOP := 0.05        # real seconds of freeze
const IMPACT_RING := 140.0       # shockwave size, world pixels
static var _stops := 0

static func impact(at: Vector2, parent: Node) -> void:
	if parent == null or not parent.is_inside_tree():
		return
	var tree := parent.get_tree()
	var ring := Line2D.new()
	var pts := PackedVector2Array()
	for i in 33:
		pts.append(Vector2.RIGHT.rotated(TAU * i / 32.0) * 10.0)
	ring.points = pts
	ring.width = 6.0
	ring.default_color = tint(Color(1.0, 0.9, 0.4, 0.9))
	var add := add_material()
	ring.material = add
	ring.z_index = 5
	parent.add_child(ring)
	ring.global_position = at
	var tw := ring.create_tween().set_parallel()
	tw.set_ignore_time_scale(true)
	tw.tween_property(ring, "scale", Vector2.ONE * IMPACT_RING / 10.0, 0.28).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(ring, "modulate:a", 0.0, 0.28)
	tw.chain().tween_callback(ring.queue_free)
	GlobalSignals.emit_signal("camerashake")
	_stops += 1
	Engine.time_scale = 0.05
	await tree.create_timer(IMPACT_STOP, true, false, true).timeout
	_stops -= 1
	if _stops <= 0:
		_stops = 0
		Engine.time_scale = 1.0


# --- Touching an enemy as Super: it goes flying, then gold afterimages of him barrage it (like Sonic Frontiers) before it blows up ---
const CHASE_FLY := 0.1           # seconds it flies before the barrage catches it (kept short so it stays on screen)
const CHASE_HITS := 10           # afterimage strikes in the barrage
const CHASE_GAP := 0.07          # seconds between strikes
const CHASE_DART := 0.09         # seconds each strike takes to pass through it
const CHASE_REACH := 220.0       # how far out each afterimage comes from
const CHASE_FRAMES := [48, 49, 50, 36, 37, 38, 39]   # top speed + airspin frames they strike with
const CHASE_SPARK := 26.0        # hit spark size

static func chase(player: Node2D, target: Node2D, _over: float) -> void:
	if not is_instance_valid(player) or not is_instance_valid(target):
		return
	var spr := player.get_node_or_null("Sprite2D") as Sprite2D
	var parent := target.get_parent()
	if spr == null or parent == null:
		return
	var tree := parent.get_tree()
	var add := add_material()
	await tree.create_timer(CHASE_FLY).timeout
	if not is_instance_valid(target):
		return
	# hold it in the air while it gets hit
	target.set_physics_process(false)
	var spin_from := target.rotation
	for i in CHASE_HITS:
		if not is_instance_valid(target) or not is_instance_valid(spr):
			return
		var at: Vector2 = target.global_position
		var dir := Vector2.RIGHT.rotated(randf() * TAU)
		var fr: int = CHASE_FRAMES[i % CHASE_FRAMES.size()]
		_strike_ghost(spr, parent, at, dir, fr, i == CHASE_HITS - 1)
		# a zip line back to the real him, so it reads as him doing it
		if i % 2 == 0 and is_instance_valid(player):
			_zip_line(player.get_node("Sprite2D").global_position, at, parent)
		# knocked about by each hit
		target.global_position = at + dir * 10.0
		target.rotation = spin_from + randf_range(-0.6, 0.6)
		await tree.create_timer(CHASE_GAP).timeout
	if is_instance_valid(target):
		target.set_physics_process(true)
		GlobalSignals.emit_signal("camerashake")


# --- Hit effects (Fakemon Starter VFX pack, recoloured gold) ---
const VFX := {
	"scratch": [preload("res://Sprites/Effects/Super/scratch_heavy.png"), 10],
	"slash": [preload("res://Sprites/Effects/Super/scratch_light.png"), 3],
	"spark": [preload("res://Sprites/Effects/Super/spark_heavy.png"), 5],
}
const VFX_FPS := 16.0             # the pack's own speed (60 ms a frame)
const VFX_HIT_SIZE := 1.6         # scale of the barrage scratches
const VFX_FINAL_SIZE := 2.6       # scale of the last hit's spark
const VFX_TRANSFORM_SIZE := 3.2   # scale of the spark when he transforms
const VFX_STROKE_SIZE := 1.5      # scale of the spark when he boosts in flight
static var _vfx_frames := {}

static func vfx(kind: String, at: Vector2, parent: Node, size: float = 1.0, rot: float = 0.0, flip := false) -> void:
	if parent == null or not is_instance_valid(parent) or not VFX.has(kind):
		return
	if not _vfx_frames.has(kind):
		var tex: Texture2D = VFX[kind][0]
		var n: int = VFX[kind][1]
		var w := tex.get_width() / n
		var sf := SpriteFrames.new()
		sf.set_animation_loop("default", false)
		sf.set_animation_speed("default", VFX_FPS)
		for i in n:
			var at_tex := AtlasTexture.new()
			at_tex.atlas = tex
			at_tex.region = Rect2(i * w, 0, w, tex.get_height())
			sf.add_frame("default", at_tex)
		_vfx_frames[kind] = sf
	var a := AnimatedSprite2D.new()
	a.sprite_frames = _vfx_frames[kind]
	a.z_index = 6
	a.flip_h = flip
	parent.add_child(a)
	a.global_position = at
	a.global_rotation = rot
	a.global_scale = Vector2.ONE * size
	if red:
		var m := ShaderMaterial.new()
		m.shader = preload("res://Shaders/super_recolor.gdshader")
		m.set_shader_parameter("hue", 0.0)
		a.material = m
	a.animation_finished.connect(a.queue_free)
	a.play("default")


const GHOST_ALPHA := 0.9          # how solid the afterimages are
const GHOST_ECHOES := 3           # faded copies trailing each one
const GHOST_HOLD := 0.04          # each one pauses on the hit for this long
const GHOST_FADE := 0.22          # seconds they take to fade after the hit

static func _strike_ghost(spr: Sprite2D, parent: Node, at: Vector2, dir: Vector2, fr: int, last: bool) -> void:
	for e in (1 if lite() else GHOST_ECHOES) + 1:
		var g := Sprite2D.new()
		g.texture = spr.texture
		g.hframes = spr.hframes
		g.vframes = spr.vframes
		g.frame = fr if spr.hframes * spr.vframes > fr else spr.frame
		var a := GHOST_ALPHA * (1.0 - float(e) / float(GHOST_ECHOES + 1))
		g.modulate = tint(Color(1.0, 0.95, 0.6, a) if e == 0 else Color(1.0, 0.8, 0.3, a * 0.7))
		g.z_index = 5 - e
		parent.add_child(g)
		g.global_scale = spr.global_scale
		g.flip_h = dir.x < 0.0
		g.global_rotation = dir.angle() - (PI if g.flip_h else 0.0)
		var lag := e * 0.012
		g.global_position = at - dir * CHASE_REACH
		var tw := g.create_tween()
		if lag > 0.0:
			tw.tween_interval(lag)
		tw.tween_property(g, "global_position", at - dir * (e * 18.0), CHASE_DART * 0.5).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		if e == 0:
			tw.tween_callback(_strike_fx.bind(at, parent, dir, last))
		tw.tween_interval(GHOST_HOLD)
		tw.tween_property(g, "global_position", at + dir * CHASE_REACH * 0.6, CHASE_DART * 0.5).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw.parallel().tween_property(g, "modulate:a", 0.0, GHOST_FADE)
		tw.tween_callback(g.queue_free)


static func _zip_line(from: Vector2, to: Vector2, parent: Node) -> void:
	var l := Line2D.new()
	l.points = PackedVector2Array([from, to])
	l.width = 9.0
	l.default_color = tint(Color(1.0, 0.92, 0.5, 0.9))
	var add := add_material()
	l.material = add
	l.z_index = 3
	parent.add_child(l)
	l.global_position = Vector2.ZERO
	var tw := l.create_tween().set_parallel()
	tw.tween_property(l, "width", 0.0, 0.15)
	tw.tween_property(l, "modulate:a", 0.0, 0.15)
	tw.chain().tween_callback(l.queue_free)


static func _strike_fx(at: Vector2, parent: Node, dir: Vector2, last: bool) -> void:
	# the claw art slashes down-right, so turn it to the way the strike goes
	var rot := dir.angle() - PI / 4.0
	if last:
		vfx("spark", at, parent, VFX_FINAL_SIZE)
		vfx("scratch", at, parent, VFX_HIT_SIZE * 1.3, rot)
	elif randf() < 0.5:
		vfx("scratch", at, parent, VFX_HIT_SIZE, rot)
	else:
		vfx("slash", at, parent, VFX_HIT_SIZE * 1.4, rot)
