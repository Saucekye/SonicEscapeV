shader_type canvas_item;
// The game's lightning, all white (no blue outline). Same pixels, flat
void fragment() {
	vec4 c = texture(TEXTURE, UV);
	COLOR = vec4(1.0, 1.0, 1.0, COLOR.a);   // (COLOR already has the texture in it: keep only its alpha)
}
