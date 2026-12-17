shader_type canvas_item;

// --- Vines (base) ---
uniform sampler2D vine_atlas : source_color, filter_nearest, repeat_disable;
uniform vec4 vine_rect = vec4(0.0);       // pixels: x, y, w, h. All zeros = whole texture

// --- Vines (Depth), optional multiply layer ---
uniform sampler2D depth_atlas : source_color, filter_nearest, repeat_disable;
uniform vec4 depth_rect = vec4(0.0);
uniform float depth_strength : hint_range(0.0, 1.0) = 0.6;
uniform bool use_depth = false;

// --- Decor (one image, random positions) ---
uniform sampler2D decor_atlas : source_color, filter_nearest, repeat_disable;
uniform vec4 decor_rect = vec4(0.0);          // the one frame to use. Zeros = whole texture
uniform bool use_decor = false;
uniform vec2 decor_grid = vec2(6.0, 3.0);     // cells around the circumference x down the height
uniform float decor_density : hint_range(0.0, 1.0) = 0.7;   // chance a cell gets a decal
uniform float decor_scale : hint_range(0.1, 1.0) = 0.6;     // decal size as a fraction of a cell
uniform float decor_jitter : hint_range(0.0, 1.0) = 1.0;    // how far it can wander inside its cell
uniform int decor_seed = 1;                                 // change for a different layout

// --- Transparency key (the cyan in the sheet) ---
uniform vec4 key_color : source_color = vec4(0.475, 0.902, 0.918, 1.0);
uniform float key_tolerance : hint_range(0.0, 0.5) = 0.06;

// --- Cylinder ---
uniform float tiles_around = 3.0;   // whole number so the vines loop seamlessly
uniform float tiles_vertical = 1.0;
uniform float spin_speed = 0.15;    // turns per second
uniform float manual_rotation = 0.0;// if driven from code, pass the UNWRAPPED turns (no fmod)
uniform float shading_strength : hint_range(0.0, 1.0) = 0.7;

vec4 sample_region(sampler2D tex, vec4 rect, vec2 t) {
	vec2 sz = vec2(textureSize(tex, 0));
	vec4 r = rect.z <= 0.0 ? vec4(0.0, 0.0, sz.x, sz.y) : rect;
	vec2 px = clamp(t * r.zw, vec2(0.5), r.zw - vec2(0.5));
	return texture(tex, (r.xy + px) / sz);
}

vec4 key_out(vec4 c) {
	if (distance(c.rgb, key_color.rgb) < key_tolerance) c.a = 0.0;
	return c;
}

uint hash_u(uint x) {
	x ^= x >> 16u;
	x *= 0x7feb352du;
	x ^= x >> 15u;
	x *= 0x846ca68bu;
	x ^= x >> 16u;
	return x;
}

float rand(ivec2 cell, uint salt) {
	uint h = hash_u(uint(cell.x) * 73856093u ^ uint(cell.y) * 19349663u
			^ uint(decor_seed) * 83492791u ^ salt * 2654435761u);
	return float(h) / 4294967295.0;
}

void fragment() {
	float c = clamp(UV.x * 2.0 - 1.0, -1.0, 1.0);
	float angle = asin(c);

	// Unbounded turn count: never wraps, so each lap lands on fresh cells
	float turns = angle / TAU + TIME * spin_speed + manual_rotation;

	// Vines (wrapped so they tile)
	vec2 cyl = vec2(turns * tiles_around, UV.y * tiles_vertical);
	vec4 col = key_out(sample_region(vine_atlas, vine_rect, fract(cyl)));

	if (use_depth) {
		vec4 d = sample_region(depth_atlas, depth_rect, fract(cyl));
		col.rgb *= mix(vec3(1.0), d.rgb, depth_strength);
	}

	// Decor with random positions
	if (use_decor) {
		vec2 g = vec2(turns * decor_grid.x, UV.y * decor_grid.y);
		ivec2 cell = ivec2(floor(g));
		vec2 f = fract(g);

		if (rand(cell, 1u) < decor_density) {
			// wander, but stay inside the cell so neighbors never clip it
			float max_off = max(0.5 - 0.5 * decor_scale, 0.0) * decor_jitter;
			vec2 off = (vec2(rand(cell, 2u), rand(cell, 3u)) * 2.0 - 1.0) * max_off;
			vec2 local = (f - 0.5 - off) / decor_scale + 0.5;

			if (local.x >= 0.0 && local.x <= 1.0 && local.y >= 0.0 && local.y <= 1.0) {
				vec4 dec = key_out(sample_region(decor_atlas, decor_rect, local));
				float a = dec.a + col.a * (1.0 - dec.a);
				col.rgb = (dec.rgb * dec.a + col.rgb * col.a * (1.0 - dec.a)) / max(a, 0.0001);
				col.a = a;
			}
		}
	}

	col.rgb *= mix(1.0, cos(angle), shading_strength);
	COLOR = col;
}