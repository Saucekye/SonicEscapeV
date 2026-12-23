extends Node2D
# Boosting feels powerful: a glowing ball of light round you (the game's own trail goes behind),
# rings get pulled in, the screen's speed lines kick in and the meter bar glows hot

const AURA_SIZE := 40.0        # radius of the glow round the character
const AURA_STRETCH := 1.35     # longer along the way you're going
const AURA_BRIGHTNESS := 0.15  # how bright the glow is (0-1)
const MAGNET_RANGE := 230.0    # rings this close fly to you while boosting
const MAGNET_SPEED := 600.0    # ...this much faster than you (lower = they drift in slower)
const LINES_BURST := 0.75      # speed lines this strong as the boost starts...
const LINES_HOLD := 0.4        # ...settling to this while it lasts

# Each character's glow
const COLORS := {
	"Sonic": Color(0.35, 0.65, 1.0), "Tails": Color(1.0, 0.7, 0.3), "Knuckles": Color(1.0, 0.35, 0.35),
	"Amy": Color(1.0, 0.5, 0.75), "Rouge": Color(0.9, 0.75, 1.0), "Blaze": Color(0.75, 0.45, 1.0),
	"Cream": Color(1.0, 0.8, 0.6), "MetalSonic": Color(1.0, 0.3, 0.3), "Silver": Color(0.5, 1.0, 0.95),
	"Sage": Color(0.3, 0.85, 1.0), "Surge": Color(0.6, 0.85, 1.0),
}
const DEFAULT_COLOR := Color(0.6, 0.85, 1.0)

static var _glow_tex: Texture2D
var _fx := {}            # character -> {aura, core, was}
var _lines: CanvasItem   # the HUD's speed lines
var _lines_mat: ShaderMaterial
var _lines_base := 0.355
var _burst := 0.0
var _bar: TextureProgressBar
var _last_meter := -1.0


func _ready() -> void:
	z_index = 40
	if _glow_tex == null:
		var g := Gradient.new()
		g.offsets = PackedFloat32Array([0.0, 0.35, 0.7, 1.0])
		g.colors = PackedColorArray([Color(1, 1, 1, 1), Color(1, 1, 1, 0.55), Color(1, 1, 1, 0.18), Color(1, 1, 1, 0)])
		var t := GradientTexture2D.new()
		t.gradient = g
		t.fill = GradientTexture2D.FILL_RADIAL
		t.fill_from = Vector2(0.5, 0.5)
		t.fill_to = Vector2(0.5, 0.0)
		t.width = 128
		t.height = 128
		_glow_tex = t
	await get_tree().process_frame
	var scene := (Engine.get_main_loop() as SceneTree).current_scene
	_lines = scene.get_node_or_null("CanvasLayer/TextureRect") as CanvasItem
	if _lines and _lines.material is ShaderMaterial:
		_lines_mat = _lines.material
		_lines_base = float(_lines_mat.get_shader_parameter("line_opacity"))
	_bar = scene.get_node_or_null("CanvasLayer/Sprite2D/TextureProgressBar") as TextureProgressBar


static func _add() -> CanvasItemMaterial:
	var m := CanvasItemMaterial.new()
	m.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	return m


func _process(delta: float) -> void:
	var any := false
	for ch in get_tree().get_nodes_in_group("all_characters"):
		if not (ch is CharacterBody2D) or not is_instance_valid(ch):
			continue
		var on: bool = bool(ch.get("is_boosting")) and ch.is_visible_in_tree()
		var f: Dictionary = _fx.get(ch, {})
		if on and f.is_empty():
			f = _make(ch)
			_fx[ch] = f
		if f.is_empty():
			continue
		if on and not f.was and not ch.is_in_group("AICharacters"):
			_burst = 1.0   # the moment the boost starts
		f.was = on
		_update(ch, f, on, delta)
		if on:
			_magnet(ch, delta)
			if not ch.is_in_group("AICharacters"):
				any = true
	for ch in _fx.keys():
		if not is_instance_valid(ch):
			for n in [_fx[ch].aura, _fx[ch].core]:
				if is_instance_valid(n): n.queue_free()
			_fx.erase(ch)
	_speed_lines(any, delta)
	_meter(any, delta)


func _make(ch: Node2D) -> Dictionary:
	var col: Color = COLORS.get(str(ch.get("character_id")), DEFAULT_COLOR)
	var aura := Sprite2D.new()
	aura.texture = _glow_tex
	aura.modulate = Color(col.r, col.g, col.b, 0.0)
	aura.material = _add()
	add_child(aura)
	var core := Sprite2D.new()
	core.texture = _glow_tex
	core.modulate = Color(1, 1, 1, 0.0)
	core.material = _add()
	add_child(core)
	return {"aura": aura, "core": core, "was": false, "a": 0.0}


func _update(ch: Node2D, f: Dictionary, on: bool, delta: float) -> void:
	f.a = move_toward(f.a, 1.0 if on else 0.0, delta * (8.0 if on else 4.0))
	var vel: Vector2 = ch.velocity if "velocity" in ch else Vector2.ZERO
	var dir := vel.normalized() if vel.length() > 50.0 else Vector2(-1.0 if (ch.get_node_or_null("Sprite2D") and ch.get_node("Sprite2D").flip_h) else 1.0, 0.0)
	var centre := _sprite_centre(ch) + dir * 6.0
	var pulse := 1.0 + 0.06 * sin(Time.get_ticks_msec() * 0.025)
	var r := AURA_SIZE * pulse / (_glow_tex.get_width() * 0.5)
	for s in [f.aura, f.core]:
		s.global_position = centre
		s.rotation = dir.angle()
	f.aura.scale = Vector2(AURA_STRETCH, 1.0) * r
	f.aura.modulate.a = AURA_BRIGHTNESS * f.a
	f.core.scale = Vector2(AURA_STRETCH, 1.0) * r * 0.4
	f.core.modulate.a = AURA_BRIGHTNESS * 0.5 * f.a


# The middle of the character's picture
func _sprite_centre(ch: Node2D) -> Vector2:
	var sp := ch.get_node_or_null("Sprite2D") as Sprite2D
	if sp == null or sp.texture == null:
		return ch.global_position
	return sp.get_global_transform() * sp.get_rect().get_center()


# Rings close by fly to you (and keep up, however fast you're going)
func _magnet(ch: Node2D, delta: float) -> void:
	var me := _sprite_centre(ch)
	var speed: float = MAGNET_SPEED + (ch.velocity.length() if "velocity" in ch else 0.0)
	var catcher: Area2D = null
	for area in get_tree().get_nodes_in_group("Rings"):
		var ring := area.get_parent() as Node2D
		if ring == null or ring.get("_collected") or ring.get("loss"):
			continue
		var d := me - ring.global_position
		var dist := d.length()
		if dist > MAGNET_RANGE:
			continue
		var k := 1.0 - dist / MAGNET_RANGE
		ring.global_position += d / maxf(dist, 0.001) * minf(speed * (0.35 + k) * delta, dist)
		if ring.global_position.distance_to(me) < 24.0 and ring.has_method("_on_node_2d_area_entered"):
			if catcher == null:
				catcher = _player_area(ch)
			if catcher:
				ring._on_node_2d_area_entered(catcher)   # caught


func _player_area(ch: Node) -> Area2D:
	for c in ch.find_children("*", "Area2D", true, false):
		if c.is_in_group("Player"):
			return c
	return null


# The HUD's speed lines: a burst as the boost starts, then held while it lasts
func _speed_lines(on: bool, delta: float) -> void:
	_burst = maxf(_burst - delta * 2.5, 0.0)
	if _lines_mat == null:
		return
	var want := lerpf(LINES_HOLD, LINES_BURST, _burst) if on else _lines_base
	_lines_mat.set_shader_parameter("line_opacity", want)


# The meter bar glows hot while it drains
func _meter(on: bool, delta: float) -> void:
	if _bar == null:
		return
	var m := float(Test.meter)
	var draining := on and _last_meter >= 0.0 and m <= _last_meter
	_last_meter = m
	var want := Color(1.35, 1.35, 1.5) if draining else Color.WHITE
	_bar.self_modulate = _bar.self_modulate.lerp(want, minf(delta * 10.0, 1.0))
