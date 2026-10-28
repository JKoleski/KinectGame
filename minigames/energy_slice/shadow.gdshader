shader_type canvas_item;

uniform int visible_labels = 0;
uniform vec4 shadow_color : source_color = vec4(0.36, 0.52, 0.62, 0.58);

void fragment() {
	int label = int(round(texture(TEXTURE, UV).r * 255.0));
	bool visible = label > 0 && label <= 6 && (visible_labels & (1 << label)) != 0;
	COLOR = vec4(shadow_color.rgb, visible ? shadow_color.a : 0.0);
}
