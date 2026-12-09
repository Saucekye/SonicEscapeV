extends Node2D
# White afterimages behind anyone boosting

const EVERY := 0.045       # seconds between copies
const LIFE := 0.2          # how long each copy takes to fade
const START_ALPHA := 0.55

const WHITE := """
shader_type canvas_item;
void fragment() {
	vec4 c = texture(TEXTURE, UV);
	COLOR = vec4(mix(c.rgb, vec3(1.0), 0.85), c.a * COLOR.a);
}
"""
static var _mat: ShaderMaterial
var _timers := {}


func _ready() -> void:
	if _mat == null:
		var sh := Shader.new()
		sh.code = WHITE
		_mat = ShaderMaterial.new()
		_mat.shader = sh


func _process(delta: float) -> void:
	for ch in get_tree().get_nodes_in_group("all_characters"):
		if not (ch is CharacterBody2D) or not ch.get("is_boosting"):
			_timers.erase(ch)
			continue
		var t: float = _timers.get(ch, 0.0) - delta
		if t > 0.0:
			_timers[ch] = t
			continue
		_timers[ch] = EVERY
		var sprite := ch.get_node_or_null("Sprite2D") as Sprite2D
		if sprite == null or not sprite.is_visible_in_tree() or sprite.texture == null:
			continue
		var ghost := Sprite2D.new()
		ghost.texture = sprite.texture
		ghost.hframes = sprite.hframes
		ghost.vframes = sprite.vframes
		ghost.frame = sprite.frame
		ghost.region_enabled = sprite.region_enabled
		ghost.region_rect = sprite.region_rect
		ghost.flip_h = sprite.flip_h
		ghost.offset = sprite.offset
		ghost.centered = sprite.centered
		ghost.material = _mat
		ghost.modulate.a = START_ALPHA
		ghost.z_index = sprite.z_index - 1
		ghost.z_as_relative = false
		add_child(ghost)
		ghost.global_transform = sprite.global_transform
		var tw := ghost.create_tween()
		tw.tween_property(ghost, "modulate:a", 0.0, LIFE)
		tw.tween_callback(ghost.queue_free)
