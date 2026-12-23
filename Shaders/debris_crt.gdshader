shader_type canvas_item;
// Super Silver's debris, like the screen in his fight: scanlines, the colours split a little, red in phase 3
uniform float red : hint_range(0.0, 1.0) = 0.0;     // how far it goes red
uniform float lines : hint_range(0.0, 1.0) = 0.35;  // how dark the scanlines are
uniform float line_every = 3.0;                     // screen pixels per scanline
uniform float split = 1.0;                          // the colours split by this many texels
uniform vec3 cyan_col = vec3(0.45, 1.0, 0.95);
uniform float cyan : hint_range(0.0, 1.0) = 0.0;    // a cyan overlay (Silver's power), so it stands out from the red

varying vec4 tint;

void vertex() {
	tint = COLOR;   // the sprite's modulate
}

void fragment() {
	vec2 o = vec2(TEXTURE_PIXEL_SIZE.x * split, 0.0);
	vec4 c = texture(TEXTURE, UV);
	float a = c.a;
	c.r = texture(TEXTURE, UV - o).r;
	c.b = texture(TEXTURE, UV + o).b;
	c *= tint;
	float l = dot(c.rgb, vec3(0.3, 0.59, 0.11));
	c.rgb = mix(c.rgb, vec3(l * 1.4 + 0.05, l * 0.2, l * 0.25), red);
	float outline = step(0.5, c.r) * step(c.g, 0.25);   // the red outline stays red
	c.rgb = mix(c.rgb, cyan_col * (0.62 + l * 1.5), cyan * (1.0 - outline));
	if (mod(floor(FRAGCOORD.y), line_every) < 1.0) {
		c.rgb *= 1.0 - lines;
	}
	COLOR = vec4(c.rgb, a * tint.a);
}
