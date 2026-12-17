shader_type canvas_item;

uniform vec4 region = vec4(0.0);               // pixels on the sheet: x, y, w, h (zeros = whole texture)
uniform vec2 scroll_speed = vec2(0.02, 0.0);   // region-widths per second
uniform vec4 key_color : source_color = vec4(0.475, 0.902, 0.918, 1.0);
uniform float key_tolerance : hint_range(0.0, 0.5) = 0.06;

void fragment() {
	vec2 sheet = vec2(textureSize(TEXTURE, 0));
	vec4 r = region.z <= 0.0 ? vec4(0.0, 0.0, sheet.x, sheet.y) : region;

	// wrap inside the region only
	vec2 local = fract(UV + scroll_speed * TIME);
	vec2 px = min(local * r.zw, r.zw - vec2(0.5));

	vec4 c = texture(TEXTURE, (r.xy + px) / sheet);
	if (distance(c.rgb, key_color.rgb) < key_tolerance) c.a = 0.0;
	COLOR = c;
}