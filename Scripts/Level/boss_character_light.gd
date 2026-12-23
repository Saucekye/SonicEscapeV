extends Node2D
# Lights the characters while they're inside a boss arena, and the bosses too, so they sit in it the same way

const CHARACTER_SHADER := preload("res://Shaders/character_light.gdshader")
const BOSS_SHADER := preload("res://Shaders/boss_light.gdshader")   # the same light, plus the bosses' white hit flash
const FLASH_SHADER := preload("res://misc/flashwhite.gdshader")
const SAVED := ["tint", "rim_color", "rim_strength", "light_dir", "under_color", "under_strength", "rim2_color", "rim2_strength", "rim2_dir"]

@export_group("Before the fight (blue)")
@export var tint := Color(0.74, 0.78, 0.94)          ## multiplies the whole sprite
@export var rim_color := Color(0.82, 0.88, 1.0)      ## rim light from above
@export_range(0.0, 1.0) var rim_strength := 0.9
@export var light_from := Vector2(-0.5, -1.0)        ## where the top light comes from
@export_range(0.0, 1.0) var under_strength := 0.85   ## waterline glow on the bottom edges
@export_range(0.0, 1.0) var side_strength := 0.7     ## waterline-coloured rim on the other side
@export var side_from := Vector2(1.0, 0.6)           ## where that side light comes from

@export_group("During the fight (red)")
@export var red_tint := Color(0.86, 0.72, 0.74)
@export var red_rim_color := Color(1.0, 0.82, 0.78)
@export_range(0.0, 1.0) var red_under_strength := 1.0

@export_group("Breathing")
@export_range(0.0, 0.5) var pulse_amount := 0.15     ## how much the waterline glow rises and falls
@export var pulse_speed := 1.6                       ## radians per second

# Set by boss_arena.gd
var arena: Control
var arena_material: ShaderMaterial
var _lit := {}   # character -> its light material
var _time := 0.0
var _boss_sprites := {}   # boss body sprite -> its light material
var _fx_mat: ShaderMaterial    # one shared material for every effect in the arena (attacks, sparks, dust...)
@export_range(0.0, 1.0) var effect_tint := 0.6     ## how much of the arena's colour the effects take
@export_range(0.0, 1.0) var effect_under := 0.6    ## the arena's glow on effects' bottom edges
var _scan := 0.0
const BOSS_SCRIPTS := ["/Boss/", "Kolossos.gd", "fleetway.gd", "SuperSilverFight.gd", "flowerey"]
const NOT_BODY := ["beam", "laser", "warn", "bolt", "flash", "spark", "effect", "shadow", "hit", "trail", "fx", "blast", "aura", "glow", "light", "mark", "bar", "icon", "portrait", "dialog", "ring", "attack"]


func _ready() -> void:
	_fx_mat = ShaderMaterial.new()
	_fx_mat.shader = CHARACTER_SHADER
	get_tree().node_added.connect(_on_node_added)


# New effects in the arena take its light too
func _on_node_added(n: Node) -> void:
	if n is Sprite2D or n is AnimatedSprite2D or n is ColorRect or n is CPUParticles2D:
		_light_effect.call_deferred(n)


func _light_effect(n) -> void:   # (untyped: it can be freed by the time this runs)
	if not is_instance_valid(n) or not is_instance_valid(arena) or not n.is_inside_tree():
		return
	var ci := n as CanvasItem
	if ci.material != null or ci.get_canvas_layer_node() != null:
		return   # glows (additive) keep theirs; screen things (HUD, flashes) aren't in the arena
	if _boss_sprites.has(n) or (n.get_parent() and n.get_parent().is_in_group("all_characters") and n.name == "Sprite2D"):
		return
	if n is Control and (n as Control).size.x > 400.0:
		return   # a big backdrop, not an effect
	var at: Vector2 = (n as Node2D).global_position if n is Node2D else (n as Control).global_position
	if not arena.get_global_rect().grow(200.0).has_point(at):
		return
	ci.material = _fx_mat


func _process(delta: float) -> void:
	if not is_instance_valid(arena) or arena_material == null:
		return
	_time += delta
	var area := arena.get_global_rect()
	var floor_line: Color = arena_material.get_shader_parameter("floor_line")
	if floor_line == null:
		floor_line = Color(0.47, 1.0, 0.92)
	# 0 = the blue arena, 1 = fully red
	var red := clampf((floor_line.r - 0.47) / (1.0 - 0.47), 0.0, 1.0)
	var pulse := 1.0 + sin(_time * pulse_speed) * pulse_amount
	for character in get_tree().get_nodes_in_group("all_characters"):
		if not is_instance_valid(character) or not character is Node2D:
			continue
		var sprite := character.get_node_or_null("Sprite2D") as Sprite2D
		if sprite == null:
			continue
		var inside := area.has_point((character as Node2D).global_position)
		if inside:
			var m := _material_for(character, sprite)
			if m == null:
				continue
			m.set_shader_parameter("tint", tint.lerp(red_tint, red))
			m.set_shader_parameter("rim_color", rim_color.lerp(red_rim_color, red))
			m.set_shader_parameter("rim_strength", rim_strength)
			m.set_shader_parameter("light_dir", light_from)
			m.set_shader_parameter("under_color", floor_line)
			m.set_shader_parameter("under_strength", clampf(lerpf(under_strength, red_under_strength, red) * pulse, 0.0, 1.0))
			m.set_shader_parameter("rim2_color", floor_line)
			m.set_shader_parameter("rim2_strength", clampf(side_strength * pulse, 0.0, 1.0))
			m.set_shader_parameter("rim2_dir", side_from)
			m.set_shader_parameter("flip", -1.0 if sprite.flip_h else 1.0)
		elif _lit.has(character):
			_restore(character)
	for character in _lit.keys():
		if not is_instance_valid(character):
			_lit.erase(character)
	# The effects: the arena's colour and the glow from below, no rim (they're light themselves)
	_fx_mat.set_shader_parameter("tint", Color.WHITE.lerp(tint.lerp(red_tint, red), effect_tint))
	_fx_mat.set_shader_parameter("under_color", floor_line)
	_fx_mat.set_shader_parameter("under_strength", clampf(effect_under * pulse, 0.0, 1.0))
	# The bosses
	_scan -= delta
	if _scan <= 0.0:
		_scan = 0.5
		_find_boss_sprites()
	for spr in _boss_sprites.keys():
		if not is_instance_valid(spr):
			_boss_sprites.erase(spr)
			continue
		var m: ShaderMaterial = _boss_sprites[spr]
		m.set_shader_parameter("tint", tint.lerp(red_tint, red))
		m.set_shader_parameter("rim_color", rim_color.lerp(red_rim_color, red))
		m.set_shader_parameter("rim_strength", rim_strength)
		m.set_shader_parameter("light_dir", light_from)
		m.set_shader_parameter("under_color", floor_line)
		m.set_shader_parameter("under_strength", clampf(lerpf(under_strength, red_under_strength, red) * pulse, 0.0, 1.0))
		m.set_shader_parameter("rim2_color", floor_line)
		m.set_shader_parameter("rim2_strength", clampf(side_strength * pulse, 0.0, 1.0))
		m.set_shader_parameter("rim2_dir", side_from)
		m.set_shader_parameter("flip", -1.0 if spr.get("flip_h") else 1.0)


# The bosses' own body sprites (not their attacks or effects), lit like the characters
func _find_boss_sprites() -> void:
	var area := arena.get_global_rect()
	for n in get_tree().current_scene.find_children("*", "Node2D", true, false):
		var sc = n.get_script()
		if sc == null or not (n is Node2D) or n.is_in_group("all_characters"):
			continue
		var path: String = sc.resource_path
		var boss := false
		for b in BOSS_SCRIPTS:
			if path.contains(b):
				boss = true
				break
		if not boss:
			continue
		var bodies: Array = [n] if (n is Sprite2D or n is AnimatedSprite2D) else []
		bodies.append_array(n.find_children("*", "Sprite2D", true, false))
		bodies.append_array(n.find_children("*", "AnimatedSprite2D", true, false))
		for spr in bodies:
			if _boss_sprites.has(spr) or spr.is_in_group("enemyattack") or spr.get_parent().is_in_group("enemyattack"):
				continue
			var had := spr.material as ShaderMaterial
			if spr.material != null and not (had and (had.shader == FLASH_SHADER or had.shader == BOSS_SHADER)):
				continue   # something of its own
			var lname := String(spr.name).to_lower()
			var skip := false
			for w in NOT_BODY:
				if lname.contains(w):
					skip = true
					break
			if skip:
				if spr.material == null:
					spr.material = _fx_mat   # its attacks and effects take the arena's light like other effects
				continue
			# its hit-flash material keeps working (the boss holds on to it): just the shader changes
			var m: ShaderMaterial = had if had else ShaderMaterial.new()
			m.shader = BOSS_SHADER
			spr.material = m
			_boss_sprites[spr] = m
			# and its effects: afterimages, dust, dashes, landings (boss_fx.gd), on its main body
			if spr.get_parent() == n and not n.has_node("BossFx"):
				var fx := preload("res://Scripts/Effects/boss_fx.gd").new()
				fx.name = "BossFx"
				fx.setup(spr, path)
				n.add_child(fx)


# The character's lighting material
func _material_for(character: Node, sprite: Sprite2D) -> ShaderMaterial:
	if _lit.has(character):
		return _lit[character].material
	var m := sprite.material as ShaderMaterial
	var saved = null
	if m != null and m.shader == CHARACTER_SHADER:
		saved = {}
		for key in SAVED:
			saved[key] = m.get_shader_parameter(key)
	elif sprite.material == null:
		m = ShaderMaterial.new()
		m.shader = CHARACTER_SHADER
		sprite.material = m
	else:
		return null
	_lit[character] = {"material": m, "saved": saved}
	return m


func _restore(character: Node) -> void:
	var entry: Dictionary = _lit[character]
	_lit.erase(character)
	var m: ShaderMaterial = entry.material
	if entry.saved == null:
		# It had no material before
		var sprite := character.get_node_or_null("Sprite2D") as Sprite2D
		if sprite and sprite.material == m:
			sprite.material = null
		return
	for key in entry.saved:
		m.set_shader_parameter(key, entry.saved[key])
	m.set_shader_parameter("under_strength", 0.0)
	m.set_shader_parameter("rim2_strength", 0.0)


func _exit_tree() -> void:
	if get_tree().node_added.is_connected(_on_node_added):
		get_tree().node_added.disconnect(_on_node_added)
	for spr in _boss_sprites.keys():
		var m: ShaderMaterial = _boss_sprites[spr]
		if m.shader == BOSS_SHADER:
			m.shader = FLASH_SHADER   # back to just the flash
	for character in _lit.keys():
		if is_instance_valid(character):
			_restore(character)
