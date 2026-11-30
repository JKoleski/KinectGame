shader_type canvas_item;

// The bridge stretches the sensor's player mask to 1280x720 with nearest
// scaling, so raw edges are stair-stepped and change shape every frame. Each
// pixel here takes the share of nearby mask pixels that are on, averaged with
// the two previous frames, and fades its edge over that share.

uniform int visible_labels = 0;
uniform vec4 shadow_color : source_color = vec4(0.36, 0.52, 0.62, 0.58);
// The newest frame, also the node's TEXTURE, which sets the size.
uniform sampler2D current_labels : filter_nearest;
uniform sampler2D previous_labels : filter_nearest;
uniform sampler2D older_labels : filter_nearest;
// 0 with no history yet; how much the two previous frames count.
uniform float history_weight : hint_range(0.0, 1.0) = 0.0;
// Spacing of the edge samples, in label image pixels.
uniform float edge_px = 2.0;

float on(sampler2D labels, vec2 uv) {
	int label = int(round(texture(labels, uv).r * 255.0));
	return (label > 0 && label <= 6 && (visible_labels & (1 << label)) != 0) ? 1.0 : 0.0;
}

float coverage(sampler2D labels, vec2 uv, vec2 step) {
	float sum = on(labels, uv) * 2.0;
	sum += on(labels, uv + vec2(step.x, 0.0)) + on(labels, uv - vec2(step.x, 0.0));
	sum += on(labels, uv + vec2(0.0, step.y)) + on(labels, uv - vec2(0.0, step.y));
	sum += on(labels, uv + step) + on(labels, uv - step);
	sum += on(labels, uv + vec2(step.x, -step.y)) + on(labels, uv + vec2(-step.x, step.y));
	sum += on(labels, uv + vec2(step.x * 2.0, 0.0)) + on(labels, uv - vec2(step.x * 2.0, 0.0));
	sum += on(labels, uv + vec2(0.0, step.y * 2.0)) + on(labels, uv - vec2(0.0, step.y * 2.0));
	return sum / 14.0;
}

float history(sampler2D labels, vec2 uv, vec2 step) {
	float sum = on(labels, uv);
	sum += on(labels, uv + vec2(step.x, 0.0)) + on(labels, uv - vec2(step.x, 0.0));
	sum += on(labels, uv + vec2(0.0, step.y)) + on(labels, uv - vec2(0.0, step.y));
	return sum / 5.0;
}

void fragment() {
	vec2 step = TEXTURE_PIXEL_SIZE * edge_px;
	float now = coverage(current_labels, UV, step);
	float past = history(previous_labels, UV, step) * 0.6 + history(older_labels, UV, step) * 0.4;
	float share = mix(now, past, history_weight);
	COLOR = vec4(shadow_color.rgb, shadow_color.a * smoothstep(0.2, 0.7, share));
}
