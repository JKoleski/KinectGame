// Warm flame glow licking up from the bottom edge of the screen while a combo
// burns. Value noise scrolls slowly upward; calm = 1 freezes it for reduced motion.
shader_type canvas_item;
render_mode blend_add, unshaded;

uniform float heat : hint_range(0.0, 1.0) = 0.0;
uniform float calm : hint_range(0.0, 1.0) = 0.0;
uniform vec4 tip_color : source_color = vec4(1.0, 0.30, 0.05, 1.0);
uniform vec4 core_color : source_color = vec4(1.0, 0.72, 0.28, 1.0);

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash(i);
	float b = hash(i + vec2(1.0, 0.0));
	float c = hash(i + vec2(0.0, 1.0));
	float d = hash(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

void fragment() {
	// 0 at the bottom edge, 1 at the top of the glow strip.
	float up = 1.0 - UV.y;
	float t = TIME * (1.0 - calm);
	vec2 q = vec2(UV.x * 7.0, up * 2.2 - t * 0.55);
	float n = noise(q) * 0.65 + noise(q * 2.3 + vec2(3.1, -t * 0.4)) * 0.35;
	float tongues = mix(0.5, n, 1.0 - calm);
	float reach = 0.2 + 0.8 * heat;
	float body = clamp(1.0 - up / reach + (tongues - 0.5) * 0.6, 0.0, 1.0);
	float alpha = body * body * heat * 0.6;
	COLOR = vec4(mix(tip_color.rgb, core_color.rgb, body), alpha);
}
