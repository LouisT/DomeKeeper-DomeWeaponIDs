extends ColorRect

signal enabled_changed(enabled: bool)
signal tags_enabled_changed(enabled: bool)
signal keepers_enabled_changed(enabled: bool)
signal full_picker_changed(enabled: bool)
signal closed
signal picker_visibility_changed(open: bool)

const OperatorPalette = preload("operator_palette.gd")
const ColorSync = preload("color_sync.gd")
const FRAME := preload("res://gui/panels/panel_outside.tres")
const INSET := preload("res://gui/panels/panel_inside_dark.tres")
const HEADING := preload("res://gui/fontsettings/HeadingFontSettings.tres")
const SMALL := preload("res://gui/fontsettings/SmallFontSettings.tres")
const COLOR_WIDTH := 174.0
const PRESET_COLUMNS := 3
# Keep the default slot colors in the first column beside vivid and lighter alternatives
const PRESETS := [
	["Hot Pink", OperatorPalette.PLAYER_COLORS[0]], ["Red", Color("#ff3939")], ["Pink", Color("#ffacdf")],
	["Blue", OperatorPalette.PLAYER_COLORS[1]], ["Indigo", Color("#6065ff")], ["Sky", Color("#9ad8ff")],
	["Violet", OperatorPalette.PLAYER_COLORS[2]], ["Purple", Color("#a154ff")], ["Lavender", Color("#ded0ff")],
	["Lime", OperatorPalette.PLAYER_COLORS[3]], ["Green", Color("#28d750")], ["Sage", Color("#b3d79b")],
	["Cyan", OperatorPalette.PLAYER_COLORS[4]], ["Teal", Color("#09b4b7")], ["Ice", Color("#bff6ff")],
	["Amber", OperatorPalette.PLAYER_COLORS[5]], ["Orange", Color("#ff702d")], ["Peach", Color("#ffc3a1")],
	["Yellow", OperatorPalette.PLAYER_COLORS[6]], ["Magenta", Color("#ff42ed")], ["White", Color("#ffffff")],
	["Mint", OperatorPalette.PLAYER_COLORS[7]], ["Emerald", Color("#07ae72")], ["Black", Color.BLACK],
]


class SelectionMark extends Control:
	# Draw the saved color inside the native focus border so navigation stays independent
	func _draw() -> void:
		var tint: Color = get_parent().color
		# Use a light outline and check mark for black against the dark menu
		if tint == Color.BLACK:
			tint = Color.WHITE
		draw_rect(Rect2(Vector2(5, 5), size - Vector2(10, 10)), tint, false, 3.0)
		var center := Vector2(size.x - 32, size.y * 0.5)
		draw_polyline(PackedVector2Array([center + Vector2(-10, 0), center + Vector2(-3, 7),
			center + Vector2(10, -7)]), tint, 4.0)


class PresetButton extends Button:
	var _sample := ColorRect.new()
	var selection: SelectionMark
	var color: Color:
		# Expose the same color property as the full picker
		get:
			return _sample.color
		# Change only the sample so the text and frame keep their native style
		set(value):
			_sample.color = value

	# Fill a roster swatch or place a color sample beside a named menu option
	func _ready() -> void:
		_sample.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_sample.add_to_group("unstyled")
		add_child(_sample)
		if text.is_empty():
			_sample.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			_sample.offset_left = 5
			_sample.offset_right = -5
			_sample.offset_top = 4
			_sample.offset_bottom = -4
		else:
			_sample.size = Vector2(44, 26)
			_sample.set_anchors_and_offsets_preset(Control.PRESET_CENTER_LEFT, Control.PRESET_MODE_KEEP_SIZE, 20)
			# Draw the selection separately to keep the game's palette shader off the check mark
			selection = SelectionMark.new()
			selection.name = "Selection"
			selection.mouse_filter = Control.MOUSE_FILTER_IGNORE
			add_child(selection)
			selection.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


var colors: ColorSync
var device_id: int
var toggle := CheckBox.new()
var keeper_toggle := CheckBox.new()
var tag_toggle := CheckBox.new()
var full_picker_toggle := CheckBox.new()
var _preset_menu: ColorRect
var _preset_slot := 0
var _cancel_presets: Button
var _choices: Array[PresetButton] = []
var _notice: Label
var _reset := Button.new()
var _done := Button.new()
var _pickers: Dictionary = {}
var _count: Label
var _rows := VBoxContainer.new()
var _last_roster: Array = []
var _player_names: Dictionary = {}
var _refresh_in := 0.0


# Build the options overlay with native controls and a live roster
func _ready() -> void:
	# Keep roster changes and picker input active while the game is paused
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
	keeper_toggle.name = "KeepersEnabled"
	keeper_toggle.text = "Match Keeper colors to weapons"
	keeper_toggle.add_theme_font_size_override("font_size", 24)
	# Relay the local suit preference independently of the shared colors
	keeper_toggle.toggled.connect(func(value: bool): keepers_enabled_changed.emit(value))
	body.add_child(keeper_toggle)
	tag_toggle.name = "TagsEnabled"
	tag_toggle.text = "Show player tags in multiplayer"
	tag_toggle.add_theme_font_size_override("font_size", 24)
	# Relay tag visibility changes separately from the master switch
	tag_toggle.toggled.connect(func(value: bool): tags_enabled_changed.emit(value))
	body.add_child(tag_toggle)
	full_picker_toggle.name = "FullColorPicker"
	full_picker_toggle.text = "Use full color picker"
	full_picker_toggle.add_theme_font_size_override("font_size", 24)
	full_picker_toggle.toggled.connect(_switch_picker)
	body.add_child(full_picker_toggle)

	var roster := _add_column(_add_panel(body, INSET), 8)
	var summary := HBoxContainer.new()
	roster.add_child(summary)
	_add_label(summary, "Players", 24).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_count = _add_label(summary, "", 18)
	_count.label_settings = SMALL

	var columns := _add_row(roster)
	_add_label(columns, "PLAYER", 18).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_add_label(columns, "KEEPER COLOR", 18).custom_minimum_size.x = COLOR_WIDTH
	var divider := HSeparator.new()
	divider.add_theme_constant_override("separation", 8)
	roster.add_child(divider)
	_rows.name = "ConnectedPlayers"
	_rows.add_theme_constant_override("separation", 5)
	roster.add_child(_rows)

	var footer := _add_row(body)
	_notice = _add_label(footer, "", 18)
	_notice.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_notice.clip_text = true
	_reset.name = "ResetColors"
	# Apply the reset rights of the device that opened the panel
	_reset.pressed.connect(colors.reset_colors.bind(device_id))
	footer.add_child(_reset)
	_done.name = "Done"
	_done.text = "Done"
	_done.custom_minimum_size.x = 132
	# Close through the popup controller so native navigation is restored
	_done.pressed.connect(func(): closed.emit())
	footer.add_child(_done)

	# Style the native frames and controls before adding swatches so their colors stay literal
	Style.init(panel)
	colors.changed.connect(refresh_colors)
	_refresh_roster(true)


# Poll the lobby at intervals so roster updates do not require a rebuild every frame
func _process(delta: float) -> void:
	_refresh_in -= delta
	if _refresh_in <= 0.0:
		_refresh_in = 0.2
		_refresh_roster()


# Rebuild just the swatches and rows without changing any player's color
func _switch_picker(enabled: bool) -> void:
	_refresh_roster(true)
	full_picker_changed.emit(enabled)


# Rebuild player rows when slots, names or edit permissions change
func _refresh_roster(force := false) -> void:
	# Read a fresh roster snapshot because remote updates can replace the lobby without separate join or leave signals
	var member_names := {}
	for member in Lobby.members:
		var slot: int = member.player_id
		if slot >= 1 and slot <= OperatorPalette.PLAYER_COLORS.size():
			# Use the lobby name until the corresponding Keeper has spawned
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
			# Include permissions in the snapshot so a device change can unlock a swatch
			roster.append([slot, member_names[slot], colors.can_edit(slot, device_id)])
	if not force and roster == _last_roster:
		return
	# Some roster replacements arrive without an individual join signal
	colors.reconcile_roster()
	_last_roster = roster
	_player_names = member_names
	_count.text = str(roster.size())

	# Close popup windows before replacing their rows so they cannot retain input
	if _preset_menu != null:
		_close_presets()
		InputSystem.grabFocus(full_picker_toggle)
	for picker: Button in _pickers.values():
		if picker is ColorPickerButton and picker.get_popup().visible:
			picker.get_popup().hide()
	_pickers.clear()
	for child in _rows.get_children():
		_rows.remove_child(child)
		child.queue_free()
	if roster.is_empty():
		_add_label(_rows, "No players connected.", 18)
	# Match the reset label and availability to the caller's permissions
	_reset.text = "Reset all colors" if colors.can_edit_all(device_id) else "Reset my color"
	_reset.disabled = not colors.can_reset(device_id)
	_reset.tooltip_text = "Default color in use" if _reset.disabled else ""
	_notice.text = ""
	for entry in roster:
		_add_player(entry[0], entry[2])
	_wire_focus()


# Use the same name for a roster row and any preset owned by that slot
func _player_name(slot: int) -> String:
	var display_name: String = _player_names.get(slot, "")
	return display_name if not display_name.is_empty() else "Player %d" % slot


# Add an elided player name and a color picker with a hexadecimal readout
func _add_player(slot: int, editable: bool) -> void:
	var row := _add_row(_rows)
	row.name = "Slot%d" % slot
	row.custom_minimum_size.y = 31
	var display_name := _player_name(slot)
	var label := display_name
	# Mark the caller's row when they can only edit their own slot
	if editable and not colors.can_edit_all(device_id):
		label += " (you)"
	var player := _add_label(row, label, 22)
	player.name = "PlayerName"
	player.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	player.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	player.clip_text = true
	player.tooltip_text = display_name

	var cue := _add_row(row)
	cue.name = "WeaponColor"
	cue.custom_minimum_size.x = COLOR_WIDTH
	# Create the native editor only when the player has opted into it
	var picker: Button = ColorPickerButton.new() if full_picker_toggle.button_pressed else PresetButton.new()
	picker.name = "Swatch"
	var current := colors.palette.color_for_slot(slot)
	picker.color = current
	if picker is ColorPickerButton:
		picker.edit_alpha = false
	picker.disabled = not editable
	# Skip read-only swatches during controller navigation
	if not editable:
		picker.focus_mode = Control.FOCUS_NONE
	picker.custom_minimum_size = Vector2(47, 28)
	picker.tooltip_text = "Change this player's color" if editable else "Only this player and the host can change this color"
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
	picker.add_theme_stylebox_override("disabled", frame)
	picker.add_theme_stylebox_override("hover", active_frame)
	picker.add_theme_stylebox_override("pressed", active_frame)
	picker.add_theme_stylebox_override("focus", focus)
	cue.add_child(picker)
	_pickers[slot] = picker
	var hex := _add_label(cue, "#" + current.to_html(false).to_upper(), 18)
	hex.name = "HexCode"
	if not editable:
		return
	if picker is PresetButton:
		picker.pressed.connect(_open_presets.bind(slot, label))
		return
	# Send online changes on release to avoid flooding the reliable channel
	picker.get_picker().deferred_mode = not Network.is_offline_mode()
	picker.color_changed.connect(_choose_custom.bind(slot))
	# Restore parent navigation when the native color picker closes
	picker.popup_closed.connect(func(): picker_visibility_changed.emit(false))
	# Block parent dismissal while the picker handles its own controls
	picker.get_popup().about_to_popup.connect(func(): picker_visibility_changed.emit(true))


# Restore the last accepted color in both native controls when a custom RGB value is taken
func _choose_custom(value: Color, slot: int) -> void:
	_notice.text = ""
	if not colors.set_color(slot, value, device_id):
		var picker: ColorPickerButton = _pickers[slot]
		picker.color = colors.palette.color_for_slot(slot)
		picker.get_picker().color = picker.color
		_notice.text = "Color in use"


# Open the preset grid for the player whose swatch was selected
func _open_presets(slot: int, player_name: String) -> void:
	if _preset_menu != null or not colors.can_edit(slot, device_id):
		return
	_preset_slot = slot
	_preset_menu = ColorRect.new()
	_preset_menu.name = "ColorPresets"
	_preset_menu.color = Style.OVERLAY_COLOR_IN
	add_child(_preset_menu)
	_preset_menu.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var center := CenterContainer.new()
	_preset_menu.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var frame := _add_panel(center, FRAME)
	frame.theme = Style.theme
	var body := _add_column(frame, 14)
	var title := _add_label(body, "KEEPER COLOR", 36)
	title.add_theme_font_override("font", HEADING.font)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var player := _add_label(body, player_name, 22)
	player.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	player.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	player.clip_text = true
	var grid := GridContainer.new()
	grid.name = "Colors"
	grid.columns = PRESET_COLUMNS
	grid.add_theme_constant_override("h_separation", 16)
	grid.add_theme_constant_override("v_separation", 10)
	body.add_child(grid)
	# Use fixed presets even when other players have customized their slots
	for preset in PRESETS:
		var choice := PresetButton.new()
		choice.name = preset[0]
		choice.text = preset[0]
		choice.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		choice.color = preset[1]
		choice.custom_minimum_size = Vector2(300, 54)
		choice.pressed.connect(_select_preset.bind(choice.color))
		grid.add_child(choice)
		# Reserve the right edge for the owner without letting long names cover the color
		var taken := _add_label(choice, "", 17)
		taken.name = "Taken"
		taken.mouse_filter = Control.MOUSE_FILTER_IGNORE
		taken.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		taken.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		taken.clip_text = true
		taken.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		taken.set_anchors_and_offsets_preset(Control.PRESET_RIGHT_WIDE)
		taken.offset_left = -96
		taken.offset_right = -14
		_choices.append(choice)
	_cancel_presets = Button.new()
	_cancel_presets.name = "Cancel"
	_cancel_presets.text = "Cancel"
	_cancel_presets.custom_minimum_size.x = 300
	_cancel_presets.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_cancel_presets.pressed.connect(_close_presets)
	body.add_child(_cancel_presets)
	Style.init(frame)
	picker_visibility_changed.emit(true)
	_refresh_presets(true)


# Link only available presets so a blocked color never traps controller focus
func _wire_presets() -> void:
	var controls: Array[Control] = []
	var rows := []
	var columns := []
	for column in PRESET_COLUMNS:
		columns.append([])
	# Keep the visual rows and columns intact while skipping unavailable buttons
	for i in _choices.size():
		if i % PRESET_COLUMNS == 0:
			rows.append([])
		if not _choices[i].disabled:
			controls.append(_choices[i])
			rows.back().append(_choices[i])
			columns[i % PRESET_COLUMNS].append(_choices[i])
	controls.append(_cancel_presets)
	_wrap_focus(controls)
	for row in rows:
		for i in row.size():
			var button: Button = row[i]
			button.focus_neighbor_left = button.get_path_to(row[i - 1])
			button.focus_neighbor_right = button.get_path_to(row[(i + 1) % row.size()])
	# Vertical navigation runs through Cancel at the ends of each column
	for column in columns:
		for i in column.size():
			var button: Button = column[i]
			button.focus_neighbor_top = button.get_path_to(column[i - 1] if i > 0 else _cancel_presets)
			button.focus_neighbor_bottom = button.get_path_to(column[i + 1] if i + 1 < column.size() else _cancel_presets)
	_cancel_presets.focus_neighbor_top = _cancel_presets.get_path_to(columns[1].back())
	_cancel_presets.focus_neighbor_bottom = _cancel_presets.get_path_to(columns[1].front())


# Keep the selected preset available and dim colors claimed by other active Keepers
func _refresh_presets(opening := false) -> void:
	var current := colors.palette.color_for_slot(_preset_slot)
	var occupied := colors.occupied_colors(_preset_slot)
	var target: PresetButton
	var move_focus := opening
	for choice in _choices:
		var owner_slot: int = occupied.get(choice.color, 0)
		var taken := owner_slot != 0
		move_focus = move_focus or (taken and choice.has_focus())
		choice.disabled = taken
		choice.focus_mode = Control.FOCUS_NONE if taken else Control.FOCUS_ALL
		choice.modulate.a = 0.65 if taken else 1.0
		# Move the owner label and its full name tooltip whenever a shared color changes
		var owner_label := choice.get_node("Taken") as Label
		owner_label.text = _player_name(owner_slot) if taken else ""
		owner_label.visible = taken
		choice.tooltip_text = owner_label.text
		choice.selection.visible = choice.color == current
		if not taken and (target == null or choice.selection.visible):
			target = choice
	_wire_presets()
	# Keep navigation stable unless a remote edit takes the focused color
	if move_focus:
		InputSystem.grabFocus(target)


# Send presets through the same permission and sync checks as custom colors
func _select_preset(value: Color) -> void:
	if colors.set_color(_preset_slot, value, device_id):
		_close_presets()
	else:
		_refresh_presets()


# Dismiss the list and return navigation to the swatch that opened it
func _close_presets() -> void:
	_preset_menu.hide()
	_preset_menu.queue_free()
	_preset_menu = null
	_cancel_presets = null
	_choices.clear()
	picker_visibility_changed.emit(false)
	InputSystem.grabFocus(_pickers[_preset_slot])
	_preset_slot = 0


# Consume Back before the pause menu can close the parent settings panel
func _input(event: InputEvent) -> void:
	if _preset_menu != null and (event.is_action_pressed("ui_cancel") or event.is_action_pressed("escape")):
		get_viewport().set_input_as_handled()
		_close_presets()


# Sync the existing swatches and readouts with the current palette
func refresh_colors() -> void:
	_notice.text = ""
	for slot: int in _pickers:
		var picker: Button = _pickers[slot]
		var current := colors.palette.color_for_slot(slot)
		picker.color = current
		picker.get_node("../HexCode").text = "#" + current.to_html(false).to_upper()
	if _preset_menu != null:
		_refresh_presets()
	# Reconnect the footer if another player claims or releases the caller's default
	var disabled := not colors.can_reset(device_id)
	if _reset.disabled != disabled:
		_reset.disabled = disabled
		_reset.tooltip_text = "Default color in use" if disabled else ""
		_wire_focus()


# Connect the toggles, current swatches and footer into a wrapping focus order
func _wire_focus() -> void:
	var controls: Array[Control] = [toggle, keeper_toggle, tag_toggle, full_picker_toggle]
	for picker: Button in _pickers.values():
		if not picker.disabled:
			controls.append(picker)
	if not _reset.disabled:
		controls.append(_reset)
	controls.append(_done)
	_wrap_focus(controls)
	# Allow horizontal navigation only between the two active footer buttons
	if not _reset.disabled:
		_reset.focus_neighbor_right = _reset.get_path_to(_done)
		_done.focus_neighbor_left = _done.get_path_to(_reset)


# Keep directional and tab navigation inside the active list of controls
func _wrap_focus(controls: Array[Control]) -> void:
	for i in range(controls.size()):
		var control := controls[i]
		# Wrap both ends of the focus list even when the previous index is negative
		control.focus_neighbor_top = control.get_path_to(controls[posmod(i - 1, controls.size())])
		control.focus_neighbor_bottom = control.get_path_to(controls[(i + 1) % controls.size()])
		control.focus_neighbor_left = NodePath(".")
		control.focus_neighbor_right = NodePath(".")
		control.focus_previous = control.focus_neighbor_top
		control.focus_next = control.focus_neighbor_bottom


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
