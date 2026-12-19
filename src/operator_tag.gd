extends Label

var _background := StyleBoxFlat.new()
var _portrait := TextureRect.new()


# Build a compact tag that draws upright above the weapon and ignores input
func _ready() -> void:
	# Detach the tag transform so barrel rotation does not rotate the portrait
	top_level = true
	z_as_relative = false
	z_index = 95
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	scale = Vector2(0.65, 0.65)
	add_theme_font_size_override("font_size", 13)
	_background.bg_color = Color("#131823dc")
	_background.border_width_bottom = 2
	_background.set_corner_radius_all(3)
	_background.content_margin_left = 3
	_background.content_margin_right = 3
	add_theme_stylebox_override("normal", _background)

	_portrait.name = "KeeperPortrait"
	_portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_portrait.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	add_child(_portrait)
	_portrait.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_portrait.offset_top = 1.0
	_portrait.offset_bottom = -2.0
	hide()


# Show the keeper portrait or a short name with the assigned color
func show_operator(display_name: String, portrait: Texture2D, portrait_material: Material, color: Color) -> void:
	visible = color.a > 0.0
	if not visible:
		return
	_portrait.texture = portrait
	_portrait.material = portrait_material
	_portrait.visible = portrait != null
	# Use a short plain-text name only when the keeper has no portrait
	text = "" if portrait != null else display_name.left(10)
	custom_minimum_size = Vector2(16, 17) if portrait != null else Vector2.ZERO
	add_theme_color_override("font_color", color)
	_background.border_color = color
	reset_size()


# Align the scaled tag to an anchor by its center or bottom edge
func follow(anchor: Vector2, centered := false) -> void:
	var extent := size * scale
	# Center Tesla tags on the reticle and align other tags above the mount
	global_position = anchor - Vector2(extent.x * 0.5, extent.y * (0.5 if centered else 1.0))
