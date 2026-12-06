shader_type canvas_item;
render_mode blend_add;

uniform vec4 dome_weapon_ids_tint = vec4(0.0);

// Recolor the artillery guide without changing its additive blend or vertex and texture alpha
void fragment() {
	if (dome_weapon_ids_tint.a > 0.0) {
		// Derive brightness from the original strongest color channel
		float intensity = max(COLOR.r, max(COLOR.g, COLOR.b));
		COLOR.rgb = dome_weapon_ids_tint.rgb * intensity;
	}
}
