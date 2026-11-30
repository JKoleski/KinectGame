// Flames along the bottom edge of the screen while a combo burns, under a warm
// light that reaches higher. Premultiplied so a flame's body covers the
// background on every style while its light only adds. calm = 1 leaves only
// the still light, for reduced motion.
shader_type canvas_item;
render_mode blend_premul_alpha, unshaded;

uniform float heat : hint_range(0.0, 1.0) = 0.0;
uniform float calm : hint_range(0.0, 1.0) = 0.0;
// Fed from the game rather than TIME, so a pause holds the flames.
uniform float clock = 0.0;
// The share of the screen height this quad covers.
uniform float strip_share = 0.6;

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

vec3 fire_ramp(float t) {
	vec3 deep = vec3(0.62, 0.06, 0.02);
	vec3 orange = vec3(1.0, 0.36, 0.04);
	vec3 gold = vec3(1.0, 0.72, 0.18);
	vec3 white = vec3(1.0, 0.95, 0.74);
	vec3 low = mix(deep, orange, smoothstep(0.0, 0.3, t));
	vec3 high = mix(gold, white, smoothstep(0.62, 1.0, t));
	return mix(low, high, smoothstep(0.26, 0.6, t));
}

void fragment() {
	// 0 at the bottom edge, 1 at the top of the quad.
	float up = 1.0 - UV.y;
	float light = pow(1.0 - up, 2.6) * heat * 0.34;
	vec3 colour = vec3(1.0, 0.42, 0.12) * light;
	float cover = 0.0;
	// In shares of the screen height, so the flames keep their size in any window.
	float rise = up * strip_share;
	float reach = mix(0.03, 0.12, heat);
	// The tallest a flame can get is reach * 1.9; above that only the light remains.
	if (calm < 0.5 && rise < reach * 1.9) {
		float across = UV.x * SCREEN_PIXEL_SIZE.y / SCREEN_PIXEL_SIZE.x;
		float sway = noise(vec2(across * 3.0, rise * 7.0 - clock * 1.2)) - 0.5;
		// Stretched upward and scrolled, so narrow tongues climb and lean.
		vec2 q = vec2(across * 15.0 + sway * (0.4 + rise * 16.0), rise * 5.0 - clock * 2.4);
		float n = noise(q) * 0.58 + noise(q * vec2(2.3, 1.7) + vec2(3.1, -clock * 1.5)) * 0.42;
		// Each column's height follows the noise, which cuts the strip into tongues.
		float body = clamp(1.0 - rise / (reach * (0.12 + 1.78 * smoothstep(0.15, 0.85, n))), 0.0, 1.0);
		float behind = clamp(1.0 - rise / (reach * (0.75 + 0.9 * (1.0 - n))), 0.0, 1.0);
		float presence = smoothstep(0.0, 0.2, heat);
		float back_alpha = smoothstep(0.0, 0.35, behind) * 0.55 * presence;
		float alpha = smoothstep(0.0, 0.14, body) * presence;
		vec3 flame = mix(fire_ramp(behind * 0.3) * back_alpha, fire_ramp(0.16 + body * 0.82), alpha);
		cover = mix(back_alpha, 1.0, alpha) * 0.9;
		colour = colour * (1.0 - cover) + flame * 0.95;
	}
	COLOR = vec4(colour, cover);
}
