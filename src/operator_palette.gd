extends RefCounted

# Index colors by stable lobby slot rather than local device or multiplayer peer
const PLAYER_COLORS: Array[Color] = [
	Color("#47e6ff"), Color("#ffaf4a"), Color("#da8aff"), Color("#95ef60"),
	Color("#ff6d92"), Color("#7ca2ff"), Color("#ffe96c"), Color("#41e5ac"),
]
const TINT: StringName = &"dome_weapon_ids_tint"
const BEAM_OUTPUT := "COLOR.rgba = output;"
const PALETTE_OUTPUT := "COLOR = output * modulate;"
const TESLA_OUTPUT := "COLOR = output;"
const TESLA_RETICLE_OUTPUT := "COLOR = vec4(texture(palette, vec2(start_r + input.r, start_b+input.b)).rgb, input.a);"

# Use a dedicated shader for the artillery gun guide because it blends additively without a palette
const ADDITIVE_AIM_SHADER := preload("additive_aim.gdshader")
var _shaders: Dictionary = {}
var _custom_colors: Dictionary = {}


# Decode a supported lobby slot from a keeper ID or return zero
static func player_slot(player_id: String) -> int:
	var suffix := player_id.trim_prefix("player")
	if suffix == player_id or not suffix.is_valid_int():
		return 0
	var slot := suffix.to_int()
	return slot if slot >= 1 and slot <= PLAYER_COLORS.size() else 0


# Return the default keeper color or transparent when the ID is invalid
static func player_color(player_id: String) -> Color:
	var slot := player_slot(player_id)
	return PLAYER_COLORS[slot - 1] if slot != 0 else Color.TRANSPARENT


# Return the local override or default color for a valid slot
func color_for_slot(slot: int) -> Color:
	if slot < 1 or slot > PLAYER_COLORS.size():
		return Color.TRANSPARENT
	return _custom_colors.get(slot, PLAYER_COLORS[slot - 1])


# Normalize and store an opaque slot override only when the visible color changes
func set_slot_color(slot: int, value: Color) -> bool:
	# Reject invalid slots and nonfinite colors before quantizing to opaque eight-bit RGB
	if slot < 1 or slot > PLAYER_COLORS.size() \
			or not is_finite(value.r) or not is_finite(value.g) or not is_finite(value.b):
		return false
	var color := Color.from_string(Color(clampf(value.r, 0, 1), clampf(value.g, 0, 1),
		clampf(value.b, 0, 1)).to_html(false), PLAYER_COLORS[slot - 1])
	if color_for_slot(slot) == color:
		return false
	# Store only overrides so choosing a default removes the custom entry
	if color == PLAYER_COLORS[slot - 1]:
		_custom_colors.erase(slot)
	else:
		_custom_colors[slot] = color
	return true


# Clear all local overrides to restore the default palette
func reset_colors() -> void:
	_custom_colors.clear()


# Check whether a canvas item has a recognized or previously patched shader
func supports(item: CanvasItem) -> bool:
	if item == null or not item.material is ShaderMaterial:
		return false
	var shader := (item.material as ShaderMaterial).shader
	return shader != null and (shader in _shaders.values() or not _output_for(shader.code).is_empty())


# Apply an operator tint while preserving the sprite material's existing uniforms
func apply(item: CanvasItem, color: Color, material_is_private := false) -> void:
	if item == null or not item.material is ShaderMaterial:
		return
	var original := item.material as ShaderMaterial
	if original.shader == null:
		return
	# Reuse an already tinted material when an operator changes or vacates the weapon
	if original.shader in _shaders.values():
		original.set_shader_parameter(TINT, color)
		return
	if color.a == 0.0:
		return
	var shader := _tint_shader(original.shader)
	if shader == null:
		return
	# Capture stock uniform values before swapping shaders so textures and animation settings survive
	var parameters := {}
	for uniform in original.shader.get_shader_uniform_list():
		var name: StringName = uniform.name
		var value: Variant = original.get_shader_parameter(name)
		if value != null:
			parameters[name] = value
	# Keep material identity only when the game already owns a private animated instance
	var own_material := original if material_is_private else original.duplicate() as ShaderMaterial
	own_material.shader = shader
	for name in parameters:
		own_material.set_shader_parameter(name, parameters[name])
	own_material.set_shader_parameter(TINT, color)
	item.material = own_material


# Tint either artillery guide while retaining its original blend behavior
func apply_aim_line(line: Line2D, color: Color) -> void:
	if line == null:
		return
	# Replace only a stock additive guide and leave unsupported material modes untouched
	if line.material is CanvasItemMaterial:
		var original := line.material as CanvasItemMaterial
		if color.a == 0.0 or original.blend_mode != CanvasItemMaterial.BLEND_MODE_ADD \
				or original.light_mode != CanvasItemMaterial.LIGHT_MODE_NORMAL:
			return
		var material := ShaderMaterial.new()
		material.shader = ADDITIVE_AIM_SHADER
		material.set_shader_parameter(TINT, color)
		line.material = material
	elif line.material is ShaderMaterial and line.material.shader == ADDITIVE_AIM_SHADER:
		line.material.set_shader_parameter(TINT, color)
	else:
		apply(line, color)


# Cache a shader variant that recolors RGB after the stock fragment output
func _tint_shader(original: Shader) -> Shader:
	if _shaders.has(original):
		return _shaders[original]
	var code := original.code
	var output := _output_for(code)
	if output.is_empty():
		return null

	var shader := Shader.new()
	# Append the tint after the original output so the palette, brightness and alpha still drive the effect
	shader.code = code.replace("void fragment()", """
uniform vec4 dome_weapon_ids_tint = vec4(0.0);

void fragment()""").replace(output, output + """
	if (dome_weapon_ids_tint.a > 0.0) {
		float intensity = max(COLOR.r, max(COLOR.g, COLOR.b));
		COLOR.rgb = mix(dome_weapon_ids_tint.rgb * 0.25, dome_weapon_ids_tint.rgb, intensity);
	}
""")
	_shaders[original] = shader
	return shader


# Recognize the fragment output patterns that can be patched safely
static func _output_for(code: String) -> String:
	if not code.contains("void fragment()"):
		return ""
	for output in [BEAM_OUTPUT, PALETTE_OUTPUT, TESLA_OUTPUT, TESLA_RETICLE_OUTPUT]:
		if code.contains(output):
			return output
	return ""
