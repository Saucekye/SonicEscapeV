shader_type canvas_item;
// The game's lightning, recoloured flat: its white stays (warm), its blue goes gold. No blending, same pixels
uniform vec4 hi : source_color = vec4(1.0, 1.0, 0.88, 1.0);
uniform vec4 mid : source_color = vec4(1.0, 0.84, 0.28, 1.0);
void fragment() {
	vec4 c = texture(TEXTURE, UV);
	vec3 o = c.r > 0.5 ? hi.rgb : mid.rgb;
	COLOR = vec4(o, COLOR.a);   // (COLOR already has the texture in it: keep only its alpha)
}
