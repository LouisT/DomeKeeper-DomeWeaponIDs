uniform vec4 dome_weapon_ids_tint = vec4(0.0);

// Replace the two suit shades while keeping the original equipment and visor colors
vec3 suit_color(vec2 encoded, vec3 original) {
	// Decode the palette column and row from the red and blue channel steps
	ivec2 cell = ivec2(round(encoded * vec2(255.0 / 8.0, 255.0 / 20.0)));
	// A transparent tint disables recoloring and only row two contains suit colors
	if (dome_weapon_ids_tint.a > 0.0 && cell.y == 2) {
		// Darken the shadow cell for each Keeper design
		if (cell.x == 1 || cell.x == 12 || cell.x == 14 || cell.x == 16) {
			return dome_weapon_ids_tint.rgb * 0.55;
		}
		// Use the full player color for the matching light cells
		if (cell.x == 2 || cell.x == 13 || cell.x == 15 || cell.x == 17) {
			return dome_weapon_ids_tint.rgb;
		}
	}
	return original;
}
