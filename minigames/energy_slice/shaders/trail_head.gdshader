// The comet head on the hand: a white-hot centre inside a coloured halo, on a
// quad centred on the hand. Normal alpha blending so it reads on any
// background; trail_glow adds the bloom on top.
shader_type canvas_item;
render_mode blend_mix, unshaded;

uniform vec4 core_color : source_color = vec4(1.0);
uniform vec4 halo_color : source_color = vec4(0.25, 0.55, 1.0, 1.0);

void fragment() {
	float d = clamp(length(UV - vec2(0.5)) * 2.0, 0.0, 1.0);
	float core = 1.0 - smoothstep(0.16, 0.34, d);
	float halo = pow(1.0 - d, 1.8);
	vec3 colour = mix(halo_color.rgb, core_color.rgb, core);
	COLOR = vec4(colour, clamp(core + halo * 0.75, 0.0, 1.0));
}
