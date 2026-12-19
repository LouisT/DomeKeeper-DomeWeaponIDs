extends RefCounted

# Index colors by stable lobby slot rather than local device or multiplayer peer
const PLAYER_COLORS: Array[Color] = [
	Color("#ff69b4"), Color("#7ca2ff"), Color("#da8aff"), Color("#95ef60"),
	Color("#47e6ff"), Color("#ffaf4a"), Color("#ffe96c"), Color("#41e5ac"),
]
const TINT: StringName = &"dome_weapon_ids_tint"
const KEEPER_SHADER := preload("keeper_colors.gdshader")
const KEEPER_SUIT := preload("keeper_suit.gdshaderinc")
const WATER_OUTPUT := "COLOR.rgb = mix(output, water_output, water_strength);"
const BEAM_OUTPUT := "COLOR.rgba = output;"
const PALETTE_OUTPUT := "COLOR = output * modulate;"
const TESLA_OUTPUT := "COLOR = output;"
const TESLA_RETICLE_OUTPUT := "COLOR = vec4(texture(palette, vec2(start_r + input.r, start_b+input.b)).rgb, input.a);"

# Use a dedicated shader for the artillery gun guide because it blends additively without a palette
const ADDITIVE_AIM_SHADER := preload("additive_aim.gdshader")
var _shaders: Dictionary = {}
var _custom_colors: Dictionary = {}
var _keeper_materials: Dictionary = {}
var _water_shader: Shader
var _black_aim_shader: Shader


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


# Return the shared override or default color for a valid slot
func color_for_slot(slot: int) -> Color:
	if slot < 1 or slot > PLAYER_COLORS.size():
		return Color.TRANSPARENT
	return _custom_colors.get(slot, PLAYER_COLORS[slot - 1])


# Compare and save colors at the same opaque RGB precision as the hex readout
static func normalize_color(value: Color) -> Color:
	if not is_finite(value.r) or not is_finite(value.g) or not is_finite(value.b):
		return Color.TRANSPARENT
	return Color.from_string(Color(clampf(value.r, 0, 1), clampf(value.g, 0, 1),
		clampf(value.b, 0, 1)).to_html(false), Color.TRANSPARENT)


# Store an opaque slot override only when the visible color changes
func set_slot_color(slot: int, value: Color) -> bool:
	if slot < 1 or slot > PLAYER_COLORS.size():
		return false
	var color := normalize_color(value)
	if color == Color.TRANSPARENT or color_for_slot(slot) == color:
		return false
	# Store only overrides so choosing a default removes the custom entry
	if color == PLAYER_COLORS[slot - 1]:
		_custom_colors.erase(slot)
	else:
		_custom_colors[slot] = color
	# Refresh the shared suit and portrait material without replacing it
	if _keeper_materials.has(slot):
		_keeper_materials[slot].set_shader_parameter(TINT, color)
	return true


# Preserve existing choices and give conflicting joiners an unused default color
func resolve_conflicts(slots: Array[int]) -> bool:
	var taken := {}
	var conflicts: Array[int] = []
	# Reserve every distinct color first so a fallback cannot displace another Keeper
	for slot in slots:
		var color := color_for_slot(slot)
		if taken.has(color):
			conflicts.append(slot)
		taken[color] = true
	for slot in conflicts:
		var replacement := PLAYER_COLORS[slot - 1]
		if taken.has(replacement):
			for candidate in PLAYER_COLORS:
				if not taken.has(candidate):
					replacement = candidate
					break
		set_slot_color(slot, replacement)
		taken[replacement] = true
	return not conflicts.is_empty()


# Reset each override through the setter so existing materials update too
func reset_colors() -> void:
	for slot in _custom_colors.keys():
		set_slot_color(slot, PLAYER_COLORS[slot - 1])


# Build a complete palette in lobby slot order for network updates
func snapshot() -> PackedColorArray:
	var colors := PackedColorArray(PLAYER_COLORS)
	for slot: int in _custom_colors:
		colors[slot - 1] = _custom_colors[slot]
	return colors


# Apply a full palette and report whether any slot changed
func apply_snapshot(colors: PackedColorArray) -> bool:
	if colors.size() != PLAYER_COLORS.size():
		return false
	# Validate every color before changing any slot to avoid partial updates
	for color in colors:
		if not is_finite(color.r) or not is_finite(color.g) or not is_finite(color.b):
			return false
	var changed := false
	# Shift array indices to one-based player slots and process every change
	for i in colors.size():
		if set_slot_color(i + 1, colors[i]):
			changed = true
	return changed


# Share one material per slot between the Keeper and its station portrait
func keeper_material(slot: int, texture: Texture2D) -> ShaderMaterial:
	if not _keeper_materials.has(slot):
		var material := ShaderMaterial.new()
		material.shader = KEEPER_SHADER
		material.set_shader_parameter(TINT, color_for_slot(slot))
		_keeper_materials[slot] = material
	var result: ShaderMaterial = _keeper_materials[slot]
	# Refresh the cached material when the world palette changes
	if result.get_shader_parameter("palette") != texture:
		result.set_shader_parameter("palette", texture)
	return result


# Give the artillery portrait a private material before the water animation starts
func prepare_station_sprite(sprite: AnimatedSprite2D) -> void:
	var original := sprite.material as ShaderMaterial
	# Skip patched shaders and shaders without the expected water blend
	if original == null or original.shader == null or original.shader == _water_shader \
			or not original.shader.code.contains("void fragment()") or not original.shader.code.contains(WATER_OUTPUT):
		return
	if _water_shader == null:
		_water_shader = Shader.new()
		# Recolor the suit before mixing in the water so submersion still affects it
		_water_shader.code = original.shader.code.replace("void fragment()", KEEPER_SUIT.code + "\nvoid fragment()") \
			.replace(WATER_OUTPUT, "output = suit_color(texture(TEXTURE, UV).rb, output);\n" + WATER_OUTPUT)
	sprite.material = _with_shader(original, _water_shader, false)


# Identify station materials that already include the suit and water effects
func is_water_material(material: Material) -> bool:
	return _water_shader != null and material is ShaderMaterial and material.shader == _water_shader


# Check whether a canvas item has a recognized or previously patched shader
func supports(item: CanvasItem) -> bool:
	if item == null or not item.material is ShaderMaterial:
		return false
	var shader := (item.material as ShaderMaterial).shader
	# Accept both cached variants and stock shaders with a known output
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
	var own_material := _with_shader(original, shader, material_is_private)
	own_material.set_shader_parameter(TINT, color)
	item.material = own_material


# Swap the shader while preserving the game's textures and animation settings
func _with_shader(original: ShaderMaterial, shader: Shader, material_is_private: bool) -> ShaderMaterial:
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
	return own_material


# Use alpha blending for black because adding zero RGB leaves the background unchanged
func _guide_shader(color: Color) -> Shader:
	if color != Color.BLACK:
		return ADDITIVE_AIM_SHADER
	if _black_aim_shader == null:
		_black_aim_shader = Shader.new()
		_black_aim_shader.code = ADDITIVE_AIM_SHADER.code.replace("blend_add", "blend_mix")
	return _black_aim_shader


# Tint the artillery guides and restore additive blending when black is cleared
func apply_aim_line(line: Line2D, color: Color) -> void:
	if line == null:
		return
	# Replace only a stock additive guide and leave unsupported material modes untouched
	if line.material is CanvasItemMaterial:
		var original := line.material as CanvasItemMaterial
		# Skip transparent tints and blend or lighting modes the replacement cannot reproduce
		if color.a == 0.0 or original.blend_mode != CanvasItemMaterial.BLEND_MODE_ADD \
				or original.light_mode != CanvasItemMaterial.LIGHT_MODE_NORMAL:
			return
		var material := ShaderMaterial.new()
		material.shader = _guide_shader(color)
		material.set_shader_parameter(TINT, color)
		line.material = material
	# Reuse the patched guide when a new player takes the controls
	elif line.material is ShaderMaterial and line.material.shader != null \
			and (line.material.shader == ADDITIVE_AIM_SHADER or line.material.shader == _black_aim_shader):
		line.material.shader = _guide_shader(color)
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
