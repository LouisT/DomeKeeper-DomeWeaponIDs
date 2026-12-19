extends Node

const CUSTOM := Color("#fa6291")
const DEFAULT := Color("#ff69b4")
const TINT := &"dome_weapon_ids_tint"
const PREFS := "user://dome_weapon_ids.cfg"


# Schedule the solo test and keep it running while the pause menu is open
func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	# Fail the test if loading or opening the menu stalls
	get_tree().create_timer(60).timeout.connect(func(): _finish(false, "solo test timed out"))
	_check.call_deferred()


# Verify solo customization, persistence and reset through the in-game panel
func _check() -> void:
	# Advance through landing and wait for the game to accept Keeper input
	while not StageManager.isInLevel() or not Level.stage.keeperInputStarted:
		if StageManager.isInLanding() and StageManager.currentStage.allClientsReady():
			StageManager.currentStage.networkStartEndAnimation(true)
		await get_tree().process_frame
	# Require the native offline mode with exactly one Keeper
	if Keepers.getAll().size() != 1 or Network.multiplayer_mode != Network.MultiplayerMode.OFFLINE_SINGLEPLAYER:
		_finish(false, "expected a native single-player run")
		return

	# Occupy the primary station to check the colored guide and hidden operator tag
	var keeper := Keepers.first()
	var dome: Dome = Level.domesByTeamId[keeper.teamId]
	var station := dome.stations[0]
	station.useHit(keeper)
	await get_tree().process_frame
	var weapon := station.getControlledWeapons().front() as LaserWeapon
	if not _matches(keeper, weapon, DEFAULT):
		_finish(false, "expected a colored solo Keeper and weapon with no operator tag")
		return

	# Allow the deferred mod button to appear in the native pause menu
	Level.stage.openPauseMenu(keeper)
	await get_tree().process_frame
	await get_tree().process_frame
	var entry := get_tree().root.find_child("DomeWeaponIDsButton", true, false) as Button
	if entry == null or entry.disabled or not entry.is_visible_in_tree():
		_finish(false, "solo player cannot access the mod menu")
		return
	entry.pressed.emit()
	await get_tree().process_frame
	await get_tree().process_frame
	var panel := get_tree().root.find_child("DomeWeaponIDsOptions", true, false)
	var rows := panel.find_child("ConnectedPlayers", true, false)
	var swatch := rows.get_node_or_null("Slot1/WeaponColor/Swatch") as Button
	var full := panel.find_child("FullColorPicker", true, false) as CheckBox
	# Require one editable swatch for the only active player
	if rows.get_child_count() != 1 or swatch == null or swatch.disabled or not full or full.button_pressed:
		_finish(false, "expected one editable solo color")
		return

	# Navigate the preset list with the same UI actions used by keyboards and controllers
	swatch.grab_focus()
	_press("ui_accept")
	await get_tree().process_frame
	var presets := panel.get_node_or_null("ColorPresets")
	if not presets or not presets.find_child("Hot Pink", true, false).has_focus():
		_finish(false, "the preset list did not focus the current color")
		return
	var grid := presets.find_child("Colors", true, false) as GridContainer
	if grid.columns != 3 or grid.get_child_count() != 24 or not _check_selection(grid, DEFAULT):
		_finish(false, "expected three full columns and a single selection marker")
		return
	# Wrap left to the last column and back without moving the check mark
	_press("ui_left")
	if not grid.get_node("Pink").has_focus() or not _check_selection(grid, DEFAULT):
		_finish(false, "horizontal focus changed the selected color")
		return
	_press("ui_right")
	_press("ui_down")
	await get_tree().process_frame
	if not presets.find_child("Blue", true, false).has_focus():
		_finish(false, "directional input did not select the next preset")
		return
	_press("ui_cancel")
	await get_tree().process_frame
	if not is_instance_valid(panel) or panel.has_node("ColorPresets") or not swatch.has_focus() or not _matches(keeper, weapon, DEFAULT):
		_finish(false, "Back did not cancel the preset without closing settings")
		return
	_press("ui_accept")
	await get_tree().process_frame
	_press("ui_right")
	_press("ui_down")
	_press("ui_accept")
	await get_tree().process_frame
	if not _matches(keeper, weapon, Color("#6065ff")) or not swatch.has_focus():
		_finish(false, "the selected preset did not reach the Keeper and weapon")
		return
	_press("ui_accept")
	await get_tree().process_frame
	grid = panel.get_node("ColorPresets").find_child("Colors", true, false)
	if not _check_selection(grid, Color("#6065ff")) or not grid.get_node("Indigo").has_focus():
		_finish(false, "reopening presets did not mark the newly selected color")
		return
	# Colors belonging to empty slots and the new black preset remain available in solo
	if grid.has_node("Silver") or grid.get_node("Blue").disabled or grid.get_node("Black").color != Color.BLACK:
		_finish(false, "solo colors were blocked or the black preset was missing")
		return
	grid.get_node("Black").pressed.emit()
	await get_tree().process_frame
	if not _matches(keeper, weapon, Color.BLACK):
		_finish(false, "expected a black Keeper and weapon with no operator tag")
		return
	# Switching controls must keep the selected preset until the player chooses a custom color
	full.button_pressed = true
	var native := rows.get_node("Slot1/WeaponColor/Swatch") as ColorPickerButton
	if native == null or native.color != Color.BLACK:
		_finish(false, "the full picker did not inherit the selected preset")
		return
	# Seed a co-op choice that must survive the solo reset
	panel.colors.local_palette.set_slot_color(2, Color.GREEN)
	var picker := native.get_picker()
	picker.color = CUSTOM
	picker.color_changed.emit(CUSTOM)
	if not _matches(keeper, weapon, CUSTOM):
		_finish(false, "solo choice did not reach the Keeper and weapon")
		return
	panel.find_child("Done", true, false).pressed.emit()
	await get_tree().process_frame
	await get_tree().process_frame
	var config := ConfigFile.new()
	# Check the saved RGB value after closing the panel flushes pending changes
	if config.load(PREFS) != OK or not config.get_value("display", "full_picker", false) \
			or not config.get_value("display", "tags_enabled", false) \
			or config.get_value("colors", "player1", Color.TRANSPARENT).to_html(false) != CUSTOM.to_html(false):
		_finish(false, "solo choice did not persist on closing settings")
		return

	# Reopen the menu with only the live Keeper available to build the roster
	Lobby.members.clear()
	entry.pressed.emit()
	await get_tree().process_frame
	await get_tree().process_frame
	panel = get_tree().root.find_child("DomeWeaponIDsOptions", true, false)
	rows = panel.find_child("ConnectedPlayers", true, false)
	swatch = rows.get_node_or_null("Slot1/WeaponColor/Swatch")
	full = panel.find_child("FullColorPicker", true, false)
	var reset := panel.find_child("ResetColors", true, false) as Button
	# Check that the saved color and individual reset remain available without a lobby
	if not full.button_pressed or not swatch is ColorPickerButton or swatch.disabled or swatch.color != CUSTOM or reset.disabled or reset.text != "Reset my color":
		_finish(false, "solo controls unavailable without lobby members")
		return
	# Returning to presets must preserve a custom color even when no preset matches it
	full.button_pressed = false
	swatch = rows.get_node("Slot1/WeaponColor/Swatch")
	swatch.pressed.emit()
	if not _check_selection(panel.get_node("ColorPresets").find_child("Colors", true, false), CUSTOM):
		_finish(false, "a custom color incorrectly marked a preset")
		return
	panel.get_node("ColorPresets").find_child("Cancel", true, false).pressed.emit()
	if swatch.color != CUSTOM or not _matches(keeper, weapon, CUSTOM):
		_finish(false, "canceling the presets replaced the custom color")
		return
	reset.pressed.emit()
	panel.find_child("Done", true, false).pressed.emit()
	await get_tree().process_frame
	await get_tree().process_frame
	var saved := ConfigFile.new()
	# Verify that reset removes only the solo override and restores the default visuals
	var ok: bool = _matches(keeper, weapon, DEFAULT) and saved.load(PREFS) == OK and not saved.get_value("display", "full_picker", true) \
		and not saved.has_section_key("colors", "player1") and saved.get_value("colors", "player2") == Color.GREEN
	_finish(ok, "hidden solo weapon tag, matching colors, preset navigation, saved picker mode and single-slot reset")


# Require unique presets and a check mark only where the active RGB value matches
func _check_selection(grid: GridContainer, expected: Color) -> bool:
	var seen := {}
	for choice in grid.get_children():
		if seen.has(choice.color) or choice.text != choice.name or choice.get_node("Selection").visible != (choice.color == expected):
			return false
		seen[choice.color] = true
	return true


# Deliver a complete action press through the live viewport while paused
func _press(action: StringName) -> void:
	for down in [true, false]:
		var event := InputEventAction.new()
		event.action = action
		event.pressed = down
		get_viewport().push_input(event)


# Require matching suit and weapon colors with neither a portrait nor a fallback name
func _matches(keeper: Keeper, weapon: LaserWeapon, color: Color) -> bool:
	var tag := weapon.get_node("DomeWeaponIDsPlayerTag") as Label
	return keeper.keeper_sprite.material.get_shader_parameter(TINT) == color \
		and weapon.get_node("AimLine").material.get_shader_parameter(TINT) == color \
		and not tag.visible and not tag.get_node("KeeperPortrait").is_visible_in_tree()


# Report the solo result and return the corresponding process exit code
func _finish(passed: bool, detail: String) -> void:
	print("MOD_TEST ", "PASS " if passed else "FAIL ", detail)
	get_tree().quit(0 if passed else 1)
