// Soft glow around a 3D prop: an inverted hull drawn on the back faces of a
// copy of the mesh pushed out along welded, averaged normals, so hard edges
// do not crack. Additive, and fades to nothing at the hull's outer edge.
shader_type spatial;
// world_vertex_coords puts NORMAL through the normal matrix, so a cut piece's
// squashed x scale still gets an even outline width.
render_mode unshaded, cull_front, depth_draw_never, blend_add, world_vertex_coords, shadows_disabled;

uniform vec4 glow_color : source_color = vec4(1.0, 0.54, 0.16, 1.0);
// World units. The stage is 16 units wide, so 0.06 is about 7 px at 1920.
uniform float width = 0.06;
uniform float strength = 0.9;
// Facing below which the glow fades out toward the silhouette.
uniform float softness = 0.55;

void vertex() {
	VERTEX += normalize(NORMAL) * width;
}

void fragment() {
	float facing = abs(dot(NORMAL, VIEW));
	float glow = smoothstep(0.0, softness, facing) * strength;
	ALBEDO = glow_color.rgb;
	ALPHA = clamp(glow, 0.0, 1.0);
}
