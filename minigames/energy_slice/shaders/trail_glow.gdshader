// Coloured bloom around a hand trail or its head. Additive, so it only ever
// brightens: on the dark backgrounds it gives the comet its glow, and on the
// light one it fades to nothing while trail_ribbon keeps the shape readable.
//
// shape 0: ribbon on a Line2D (UV.x along the trail, UV.y across it).
// shape 1: round bloom on a quad centred on the hand.
shader_type canvas_item;
render_mode blend_add, unshaded;

uniform vec4 glow_color : source_color = vec4(0.25, 0.55, 1.0, 1.0);
uniform float intensity = 0.6;
uniform int shape = 0;
uniform float fade_power = 1.4;

void fragment() {
	float strength;
	if (shape == 0) {
		float across = abs(UV.y * 2.0 - 1.0);
		strength = pow(1.0 - across, 2.0) * pow(clamp(UV.x, 0.0, 1.0), fade_power);
	} else {
		float d = clamp(length(UV - vec2(0.5)) * 2.0, 0.0, 1.0);
		strength = pow(1.0 - d, 2.6);
	}
	COLOR = vec4(glow_color.rgb * strength * intensity, strength * intensity);
}
