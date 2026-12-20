// A solid outline round the sprite (Super Sonic 2's red one)
shader_type canvas_item;

uniform vec4 outline_color : source_color = vec4(0.9, 0.05, 0.05, 1.0);
uniform float width = 1.0;   // in texture pixels

varying vec4 tint;   // the modulate, without the texture in it
void vertex() {
	tint = COLOR;
}

void fragment() {
	vec4 c = texture(TEXTURE, UV);
	if (c.a < 0.5) {
		vec2 px = TEXTURE_PIXEL_SIZE * width;
		float a = texture(TEXTURE, UV + vec2(px.x, 0.0)).a;
		a = max(a, texture(TEXTURE, UV - vec2(px.x, 0.0)).a);
		a = max(a, texture(TEXTURE, UV + vec2(0.0, px.y)).a);
		a = max(a, texture(TEXTURE, UV - vec2(0.0, px.y)).a);
		if (a > 0.5) {
			c = outline_color;
		}
	}
	COLOR = c * tint;
}
