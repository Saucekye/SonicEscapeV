// Hyper Sonic's boost: the effect's own shading, in a moving rainbow
shader_type canvas_item;

uniform float speed = 0.8;      // how fast the colours move
uniform float spread = 1.2;     // how many rainbows across it

varying vec4 tint;
void vertex() {
	tint = COLOR;
}

vec3 hsv2rgb(vec3 c) {
	vec4 K = vec4(1.0, 2.0 / 3.0, 1.0 / 3.0, 3.0);
	vec3 p = abs(fract(c.xxx + K.xyz) * 6.0 - K.www);
	return c.z * mix(K.xxx, clamp(p - K.xxx, 0.0, 1.0), c.y);
}

void fragment() {
	vec4 c = texture(TEXTURE, UV);
	float v = max(c.r, max(c.g, c.b));
	float h = fract((UV.x + UV.y * 0.5) * spread - TIME * speed);
	COLOR = vec4(hsv2rgb(vec3(h, 0.7, v)), c.a) * tint;
}
