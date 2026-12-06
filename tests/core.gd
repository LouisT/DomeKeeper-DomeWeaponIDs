extends SceneTree

const Palette = preload("../operator_palette.gd")


# Run the palette assertions and return their result as the process exit code
func _initialize() -> void:
	var passed := _check()
	print("Operator palette ", "PASS" if passed else "FAIL")
	quit(0 if passed else 1)


# Verify default and custom colors, shared shader reuse and independent material uniforms
func _check() -> bool:
	var seen := {}
	for slot in range(1, 9):
		var color := Palette.player_color("player%d" % slot)
		if color.a != 1.0 or seen.has(color):
			return false
		seen[color] = true
	for id in ["", "player0", "player9", "playerX", "3"]:
		if Palette.player_color(id).a != 0.0:
			return false

	# Start two sprites on one stock material to detect accidental cross-player changes
	var original := ShaderMaterial.new()
	original.shader = Shader.new()
	original.shader.code = """shader_type canvas_item;
uniform float speed = 1.0;
void fragment() { vec4 output = vec4(speed); COLOR.rgba = output; }"""
	original.set_shader_parameter("speed", 0.5)
	var one := Sprite2D.new()
	var two := Sprite2D.new()
	one.material = original
	two.material = original
	var palette := Palette.new()
	var cyan := Palette.player_color("player1")
	var amber := Palette.player_color("player2")
	if not palette.set_slot_color(1, Color("#123456aa")) \
			or palette.color_for_slot(1) != Color("#123456") or palette.color_for_slot(2) != amber \
			or palette.set_slot_color(9, Color.WHITE):
		return false
	palette.reset_colors()
	if palette.color_for_slot(1) != cyan:
		return false
	palette.apply(one, cyan)
	palette.apply(two, amber)
	var first := one.material as ShaderMaterial
	var second := two.material as ShaderMaterial
	# Require separate material instances backed by one cached shader with the original speed uniform
	var passed: bool = first != second and first != original and second != original \
		and first.shader == second.shader and first.shader != original.shader \
		and first.get_shader_parameter(Palette.TINT) == cyan \
		and second.get_shader_parameter(Palette.TINT) == amber \
		and first.get_shader_parameter("speed") == 0.5
	# Clear only the first player's tint without changing the other sprite
	palette.apply(one, Color.TRANSPARENT)
	passed = passed and one.material == first \
		and first.get_shader_parameter(Palette.TINT) == Color.TRANSPARENT \
		and second.get_shader_parameter(Palette.TINT) == amber
	one.free()
	two.free()
	return passed
