shader_type canvas_item;
#include "keeper_suit.gdshaderinc"

uniform sampler2D palette : source_color;
varying flat vec4 sprite_modulate;

// Save the sprite modulation before Godot multiplies it by the texture
void vertex() {
	sprite_modulate = COLOR;
}

// Apply the suit tint while preserving texture alpha and sprite modulation
void fragment() {
	vec2 encoded = texture(TEXTURE, UV).rb;
	// Sample the center of the encoded cell in the 32 by 12 world palette
	vec3 rgb = texture(palette, encoded + 0.5 / vec2(32.0, 12.0)).rgb;
	COLOR = vec4(suit_color(encoded, rgb), COLOR.a) * sprite_modulate;
}
