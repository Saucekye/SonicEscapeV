shader_type canvas_item;

uniform vec4 key_color : source_color = vec4(0.475, 0.902, 0.918, 1.0);
uniform float key_tolerance : hint_range(0.0, 0.5) = 0.06;

void fragment() {
	vec4 c = texture(TEXTURE, UV);
	if (distance(c.rgb, key_color.rgb) < key_tolerance) c.a = 0.0;
	COLOR = c;
}