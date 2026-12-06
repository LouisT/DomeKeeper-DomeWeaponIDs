extends ColorRect

signal enabled_changed(enabled: bool)
signal tags_enabled_changed(enabled: bool)
signal closed
signal color_changed(slot: int, color: Color)
signal reset_colors
signal picker_visibility_changed(open: bool)

const OperatorPalette = preload("operator_palette.gd")
const FRAME := preload("res://gui/panels/panel_outside.tres")
const INSET := preload("res://gui/panels/panel_inside_dark.tres")
const HEADING := preload("res://gui/fontsettings/HeadingFontSettings.tres")
const SMALL := preload("res://gui/fontsettings/SmallFontSettings.tres")
const COLOR_WIDTH := 174.0

var palette: OperatorPalette
var toggle := CheckBox.new()
var tag_toggle := CheckBox.new()
var _reset := Button.new()
var _done := Button.new()
var _pickers: Dictionary = {}
var _count: Label
var _rows := VBoxContainer.new()
var _last_roster: Array = []
var _refresh_in := 0.0


# Build the options overlay with native controls and a live roster
func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	color = Style.OVERLAY_COLOR_IN
	mouse_filter = Control.MOUSE_FILTER_STOP

	var center := CenterContainer.new()
	add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel := _add_panel(center, FRAME)
	panel.theme = Style.theme
	panel.custom_minimum_size.x = 620
	var body := _add_column(panel, 16)
	var title := _add_label(body, "DOME WEAPON IDs", 42)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_override("font", HEADING.font)

	toggle.name = "Enabled"
	toggle.text = "Enable Dome Weapon IDs"
	toggle.add_theme_font_size_override("font_size", 24)
	# Relay changes to the mod rather than writing the master preference from the panel
	toggle.toggled.connect(func(value: bool): enabled_changed.emit(value))
	body.add_child(toggle)
	tag_toggle.name = "TagsEnabled"
	tag_toggle.text = "Show player tags"
	tag_toggle.add_theme_font_size_override("font_size", 24)
	# Relay tag visibility changes separately from the master switch
	tag_toggle.toggled.connect(func(value: bool): tags_enabled_changed.emit(value))
	body.add_child(tag_toggle)

	var roster := _add_column(_add_panel(body, INSET), 8)
	var summary := HBoxContainer.new()
	roster.add_child(summary)
	_add_label(summary, "Connected players", 24).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_count = _add_label(summary, "", 18)
	_count.label_settings = SMALL

	var columns := _add_row(roster)
	_add_label(columns, "PLAYER", 18).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_add_label(columns, "WEAPON COLOR", 18).custom_minimum_size.x = COLOR_WIDTH
	var divider := HSeparator.new()
	divider.add_theme_constant_override("separation", 8)
	roster.add_child(divider)
	_rows.name = "ConnectedPlayers"
	_rows.add_theme_constant_override("separation", 5)
	roster.add_child(_rows)

	var footer := _add_row(body)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	footer.add_child(spacer)
	_reset.name = "ResetColors"
	_reset.text = "Reset colors"
	# Ask the mod to reset and persist the shared palette
	_reset.pressed.connect(func(): reset_colors.emit())
	footer.add_child(_reset)
	_done.name = "Done"
	_done.text = "Done"
	_done.custom_minimum_size.x = 132
	# Close through the popup controller so native navigation is restored
	_done.pressed.connect(func(): closed.emit())
	footer.add_child(_done)

	# Style the native frames and controls before adding swatches so their colors stay literal
	Style.init(panel)
	_refresh_roster(true)


# Poll the lobby at intervals so roster updates do not require a rebuild every frame
func _process(delta: float) -> void:
	_refresh_in -= delta
	if _refresh_in <= 0.0:
		_refresh_in = 0.2
		_refresh_roster()


# Refresh the editable player rows only when their slot or name changes
func _refresh_roster(force := false) -> void:
	# Read a fresh roster snapshot because remote updates can replace the lobby without separate join or leave signals
	var member_names := {}
	for member in Lobby.members:
		var slot: int = member.player_id
		if slot >= 1 and slot <= OperatorPalette.PLAYER_COLORS.size():
			var id := Utils.decode_player_id(slot)
			var keeper := Keepers.getKeeper(id) if Keepers.hasKeeper(id) else null
			var display_name: String = keeper.playerName if keeper != null else member.platform_user_name
			member_names[slot] = _plain_name(display_name)
	# Read active keepers when a local game has no lobby members to list
	if member_names.is_empty() and Network.is_offline_mode():
		for keeper: Keeper in Keepers.getAll():
			var slot := Utils.encode_player_id(keeper.playerId)
			if slot >= 1 and slot <= OperatorPalette.PLAYER_COLORS.size():
				member_names[slot] = _plain_name(keeper.playerName)
	# Build rows in slot order regardless of the order the lobby reports players
	var roster: Array = []
	for slot in range(1, OperatorPalette.PLAYER_COLORS.size() + 1):
		if member_names.has(slot):
			roster.append([slot, member_names[slot]])
	if not force and roster == _last_roster:
		return
	_last_roster = roster
	_count.text = str(roster.size())

	# Close popup windows before replacing their rows so they cannot retain input
	for picker: ColorPickerButton in _pickers.values():
		var popup := picker.get_popup()
		if popup.visible:
			popup.hide()
	_pickers.clear()
	for child in _rows.get_children():
		_rows.remove_child(child)
		child.queue_free()
	if roster.is_empty():
		_add_label(_rows, "No players connected.", 18)
	for entry in roster:
		_add_player(entry[0], entry[1])
	_wire_focus()


# Add an elided player name and a color picker with a hexadecimal readout
func _add_player(slot: int, display_name: String) -> void:
	var row := _add_row(_rows)
	row.name = "Slot%d" % slot
	row.custom_minimum_size.y = 31
	var player := _add_label(row, display_name if not display_name.is_empty() else "Player %d" % slot, 22)
	player.name = "PlayerName"
	player.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	player.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	player.clip_text = true
	player.tooltip_text = display_name

	var cue := _add_row(row)
	cue.name = "WeaponColor"
	cue.custom_minimum_size.x = COLOR_WIDTH
	var picker := ColorPickerButton.new()
	picker.name = "Swatch"
	picker.color = palette.color_for_slot(slot)
	picker.edit_alpha = false
	picker.custom_minimum_size = Vector2(47, 28)
	picker.tooltip_text = "Change this player's weapon color"
	# Match the game's frame styling without remapping the chosen color through a shader
	var frame := StyleBoxFlat.new()
	frame.bg_color = Style.STRUCT_DARK.darkened(0.6)
	frame.border_color = Style.STRUCT_BRIGHT
	frame.set_border_width_all(1)
	frame.content_margin_left = 5
	frame.content_margin_right = 5
	frame.content_margin_top = 4
	frame.content_margin_bottom = 4
	var active_frame := frame.duplicate() as StyleBoxFlat
	active_frame.border_color = Style.LIVE
	var focus := active_frame.duplicate() as StyleBoxFlat
	focus.draw_center = false
	picker.add_theme_stylebox_override("normal", frame)
	picker.add_theme_stylebox_override("hover", active_frame)
	picker.add_theme_stylebox_override("pressed", active_frame)
	picker.add_theme_stylebox_override("focus", focus)
	cue.add_child(picker)
	_pickers[slot] = picker
	var hex := _add_label(cue, "#" + picker.color.to_html(false).to_upper(), 18)
	hex.name = "HexCode"
	picker.color_changed.connect(_pick_color.bind(slot, picker, hex))
	# Restore parent navigation when the native color picker closes
	picker.popup_closed.connect(func(): picker_visibility_changed.emit(false))
	# Block parent dismissal while the picker handles its own controls
	picker.get_popup().about_to_popup.connect(func(): picker_visibility_changed.emit(true))


# Apply the chosen color and show the normalized value returned by the palette
func _pick_color(color: Color, slot: int, picker: ColorPickerButton, hex: Label) -> void:
	color_changed.emit(slot, color)
	picker.color = palette.color_for_slot(slot)
	hex.text = "#" + picker.color.to_html(false).to_upper()


# Sync the existing swatches and readouts with the current palette
func refresh_colors() -> void:
	for slot: int in _pickers:
		var picker: ColorPickerButton = _pickers[slot]
		picker.color = palette.color_for_slot(slot)
		picker.get_node("../HexCode").text = "#" + picker.color.to_html(false).to_upper()


# Connect the toggles, current swatches and footer into a wrapping focus order
func _wire_focus() -> void:
	var controls: Array[Control] = [toggle, tag_toggle]
	for picker: ColorPickerButton in _pickers.values():
		controls.append(picker)
	controls.append(_reset)
	controls.append(_done)
	for i in range(controls.size()):
		var control := controls[i]
		control.focus_neighbor_top = control.get_path_to(controls[posmod(i - 1, controls.size())])
		control.focus_neighbor_bottom = control.get_path_to(controls[(i + 1) % controls.size()])
		control.focus_neighbor_left = NodePath(".")
		control.focus_neighbor_right = NodePath(".")
		control.focus_previous = control.focus_neighbor_top
		control.focus_next = control.focus_neighbor_bottom
	_reset.focus_neighbor_right = _reset.get_path_to(_done)
	_done.focus_neighbor_left = _done.get_path_to(_reset)


# Attach a panel with the supplied background style
func _add_panel(parent: Node, style: StyleBox) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", style)
	parent.add_child(panel)
	return panel


# Attach a vertical container with the requested spacing
func _add_column(parent: Node, gap: int) -> VBoxContainer:
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", gap)
	parent.add_child(column)
	return column


# Attach a horizontal container with the standard row spacing
func _add_row(parent: Node) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	parent.add_child(row)
	return row


# Attach a sized label without translating player names or literal UI text
func _add_label(parent: Node, value: String, font_size: int) -> Label:
	var label := Label.new()
	label.text = value
	label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	label.add_theme_font_size_override("font_size", font_size)
	parent.add_child(label)
	return label


# Replace line breaks and trim whitespace for a single-line roster name
func _plain_name(value: String) -> String:
	return value.replace("\n", " ").replace("\r", " ").strip_edges()
