extends SceneTree

const Palette = preload("../operator_palette.gd")


# Run the palette assertions and return their result as the process exit code
func _initialize() -> void:
	var passed := _check() and _check_sync() and _check_conflicts()
	print("Operator palette ", "PASS" if passed else "FAIL")
	quit(0 if passed else 1)


# Verify default and custom colors, shared shader reuse and independent material uniforms
func _check() -> bool:
	var seen := {}
	# Require a distinct opaque default for every supported slot
	for slot in range(1, 9):
		var color := Palette.player_color("player%d" % slot)
		if color.a != 1.0 or seen.has(color):
			return false
		seen[color] = true
	# Treat malformed and out-of-range player IDs as unoccupied
	for id in ["", "player0", "player9", "playerX", "3"]:
		if Palette.player_color(id).a != 0.0:
			return false

	# Start two sprites on one stock material to detect accidental cross-player changes
	var original := ShaderMaterial.new()
	original.shader = Shader.new()
	# Use a minimal fragment shader with a stock beam output and a tunable speed
	original.shader.code = """shader_type canvas_item;
uniform float speed = 1.0;
void fragment() { vec4 output = vec4(speed); COLOR.rgba = output; }"""
	original.set_shader_parameter("speed", 0.5)
	var one := Sprite2D.new()
	var two := Sprite2D.new()
	one.material = original
	two.material = original
	var palette := Palette.new()
	var hot_pink := Palette.player_color("player1")
	var blue := Palette.player_color("player2")
	# Verify that edits discard alpha, leave other slots alone and reject unknown slots
	if not palette.set_slot_color(1, Color("#123456aa")) \
			or palette.color_for_slot(1) != Color("#123456") or palette.color_for_slot(2) != blue \
			or palette.set_slot_color(9, Color.WHITE):
		return false
	palette.reset_colors()
	if palette.color_for_slot(1) != hot_pink:
		return false
	palette.apply(one, hot_pink)
	palette.apply(two, blue)
	var first := one.material as ShaderMaterial
	var second := two.material as ShaderMaterial
	# Require separate material instances backed by one cached shader with the original speed uniform
	var passed: bool = first != second and first != original and second != original \
		and first.shader == second.shader and first.shader != original.shader \
		and first.get_shader_parameter(Palette.TINT) == hot_pink \
		and second.get_shader_parameter(Palette.TINT) == blue \
		and first.get_shader_parameter("speed") == 0.5
	# Clear only the first player's tint without changing the other sprite
	palette.apply(one, Color.TRANSPARENT)
	passed = passed and one.material == first \
		and first.get_shader_parameter(Palette.TINT) == Color.TRANSPARENT \
		and second.get_shader_parameter(Palette.TINT) == blue
	one.free()
	two.free()
	return passed


# Preserve occupied colors when a saved override collides with a newly active slot
func _check_conflicts() -> bool:
	var palette := Palette.new()
	if palette.color_for_slot(1) != Color("#ff69b4") or palette.color_for_slot(2) != Color("#7ca2ff"):
		return false
	# A solo Keeper may use any preset even when it is a future guest's default
	var blue := palette.color_for_slot(2)
	palette.set_slot_color(1, blue)
	if palette.resolve_conflicts([1]) or palette.color_for_slot(1) != blue:
		return false
	# Reserve later players' unique colors before choosing a fallback for the guest
	palette.set_slot_color(3, Palette.PLAYER_COLORS[0])
	var slots: Array[int] = [1, 2, 3, 4, 5, 6, 7, 8]
	if not palette.resolve_conflicts(slots) or palette.resolve_conflicts(slots):
		return false
	if palette.color_for_slot(1) != blue or palette.color_for_slot(2) != Palette.PLAYER_COLORS[2]:
		return false
	# Join order takes precedence over slot number for duplicate saved custom colors
	palette.set_slot_color(2, Color.BLACK)
	palette.set_slot_color(1, Color.BLACK)
	return palette.resolve_conflicts([2, 1]) and palette.color_for_slot(2) == Color.BLACK \
		and palette.color_for_slot(1) == Palette.PLAYER_COLORS[0]


# Round-trip the entire palette and check that existing suits update in place
func _check_sync() -> bool:
	var host := Palette.new()
	var guest := Palette.new()
	var texture := GradientTexture1D.new()
	var first := guest.keeper_material(1, texture)
	var second := guest.keeper_material(2, texture)
	var custom := Color("#4455ab")
	# Share the suit shader but keep the material and its tint private to each slot
	if first == second or first.shader != second.shader or first.get_shader_parameter("palette") != texture:
		return false
	# Reject nonfinite channels and invalid slots before publishing
	if host.set_slot_color(1, Color(NAN, 0, 0)) or host.set_slot_color(0, custom):
		return false
	host.set_slot_color(1, Color(custom, 0.3))
	host.set_slot_color(8, Color.RED)
	var snapshot := host.snapshot()
	# Apply the same snapshot twice to detect redundant updates and tint leakage
	if not guest.apply_snapshot(snapshot) or guest.apply_snapshot(snapshot) \
			or guest.snapshot() != snapshot or first.get_shader_parameter(Palette.TINT) != custom \
			or second.get_shader_parameter(Palette.TINT) != Palette.PLAYER_COLORS[1]:
		return false
	# Reject the entire snapshot even when only the final color is invalid
	var invalid := host.snapshot()
	invalid[0] = Color.GREEN
	invalid[7] = Color(0, INF, 0)
	if guest.apply_snapshot(invalid) or guest.apply_snapshot(invalid.slice(0, 2)) or guest.snapshot() != snapshot:
		return false
	# Replace the world texture without replacing the material held by the sprite
	var replacement := GradientTexture1D.new()
	if guest.keeper_material(1, replacement) != first or first.get_shader_parameter("palette") != replacement:
		return false
	# Check that a host reset restores both the guest palette and the live suit
	host.reset_colors()
	return guest.apply_snapshot(host.snapshot()) and guest.snapshot() == PackedColorArray(Palette.PLAYER_COLORS) \
		and first.get_shader_parameter(Palette.TINT) == Palette.PLAYER_COLORS[0]
