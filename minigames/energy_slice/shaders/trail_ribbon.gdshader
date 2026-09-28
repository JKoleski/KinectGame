// The body of a hand trail, drawn on a Line2D whose points run from the
// oldest sample (UV.x = 0) to the hand (UV.x = 1). UV.y runs across the width.
// Normal alpha blending, so the saturated body still reads on a light
// background where additive light would wash out.
shader_type canvas_item;
render_mode blend_mix, unshaded;

uniform vec4 core_color : source_color = vec4(1.0);
uniform vec4 edge_color : source_color = vec4(0.25, 0.55, 1.0, 1.0);
// Higher values fade the tail out sooner.
uniform float fade_power = 1.8;
uniform float opacity = 0.95;

void fragment() {
	float along = clamp(UV.x, 0.0, 1.0);
	float across = abs(UV.y * 2.0 - 1.0);
	float fade = pow(along, fade_power);
	// Soft edges instead of a hard ribbon border.
	float body = 1.0 - smoothstep(0.45, 1.0, across);
	// A white-hot core that narrows and dies away toward the tail.
	float core = (1.0 - smoothstep(0.0, 0.42, across)) * smoothstep(0.25, 1.0, along);
	vec3 colour = mix(edge_color.rgb, core_color.rgb, core);
	COLOR = vec4(colour, body * fade * opacity);
}
