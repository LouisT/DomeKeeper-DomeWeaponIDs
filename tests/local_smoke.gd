extends Node

const TINT := &"dome_weapon_ids_tint"
const CYAN := Color("#47e6ff")
const AMBER := Color("#ffaf4a")
const TAG := "DomeWeaponIDsPlayerTag"
const ARTILLERY_AIM_PATHS := ["%GunAimLine", "%MortarAimLine"]


# Defer the local smoke test until the game can start loading the fixture
func _ready() -> void:
	call_deferred("_check_mod")


# Verify the packaged mod across two operators, station swaps, options changes and vacancy
func _check_mod() -> void:
	var mod_id := ""
	var expected := "laser"
	# Read the packaged mod ID and selected weapon from the runner arguments
	for arg in OS.get_cmdline_args():
		if arg.begins_with("--dk-mod-id="):
			mod_id = arg.trim_prefix("--dk-mod-id=")
		elif arg.begins_with("--dk-weapon="):
			expected = arg.trim_prefix("--dk-weapon=")
	if mod_id.is_empty() or not has_node("/root/ModLoader/" + mod_id):
		_finish(false, "Mod Loader did not load the ZIP")
		return

	var dome: Dome
	# Wait until both stations exist and the primary weapon is ready
	for frame in range(900):
		await get_tree().process_frame
		dome = Level.domesByTeamId.get("team1")
		if is_instance_valid(dome) and dome.stations.size() >= 2 \
				and dome.stations[1].visible and not dome.stations[0].getControlledWeapons().is_empty():
			break
	if not Keepers.hasKeeper("player1") or not Keepers.hasKeeper("player2"):
		_finish(false, "Expected two local keeper IDs")
		return
	var first := Keepers.getKeeper("player1")
	var second := Keepers.getKeeper("player2")
	if not is_instance_valid(first) or not is_instance_valid(second) or not is_instance_valid(dome):
		_finish(false, "Expected the local two-keeper fixture")
		return

	if dome.primaryWeapon != expected:
		_finish(false, "Expected %s dome, got %s" % [expected, dome.primaryWeapon])
		return
	Data.apply(dome.teamId + ".dome.secondaryweapon", true)
	var primary := dome.stations[0]
	var secondary := dome.stations[1]
	if primary.getControlledWeapons().size() != 1 or secondary.getControlledWeapons().size() != 1:
		_finish(false, "Expected exactly one weapon at each station")
		return
	var left := primary.getControlledWeapons().front() as PrimaryWeapon
	var right := secondary.getControlledWeapons().front() as PrimaryWeapon
	await _settle()
	if not _has_tag(left, true) or not _has_tag(right, true):
		_finish(false, "The expected tags must start hidden before entry")
		return
	var ring_base := _ring_x(left) if expected == "tesla" else 0.0
	var artillery_state := _aim_line_state(left) if expected == "artillery" else []

	# Occupy both stations and verify that tags and colors identify different keepers
	primary.keeperInStation = first
	secondary.keeperInStation = second
	await _settle()
	if not _check_pair(expected, left, right, CYAN, AMBER):
		_finish(false, "The two weapons did not display different operators")
		return
	var left_tag := left.get_node(TAG) as Label
	var right_tag := right.get_node(TAG) as Label
	if left_tag.get_global_rect().intersects(right_tag.get_global_rect()):
		_finish(false, "Operator tags overlap at the starting mounts")
		return
	# Turn the artillery barrel to check that the tag follows the aiming pivot
	if expected == "artillery":
		var before := left_tag.global_position
		var joint := left.get_node("Ball/Joint3D") as Node2D
		joint.rotation = 0.6
		await _settle()
		if absf(left_tag.global_position.x - before.x) < 4.0:
			_finish(false, "The artillery tag did not follow the aiming barrel")
			return
	if expected == "sword":
		var hilt := left.get_node("Base") as Node2D
		var target := hilt.to_global(Vector2(13.0, -5.0))
		# Compare the tag's bottom center to the sword hilt anchor
		var bottom_center := left_tag.get_global_rect().get_center() + Vector2(0, left_tag.get_global_rect().size.y / 2.0)
		if not bottom_center.is_equal_approx(target):
			_finish(false, "The Sword tag did not stay beside the hilt")
			return
	if expected == "tesla" and (not _ring_x(left) < ring_base or not _ring_x(right) > ring_base):
		_finish(false, "Both colored ring sets must be visible when occupied")
		return

	var rendered := ""
	if expected == "artillery":
		if _aim_line_state(left) != artillery_state:
			_finish(false, "Tinting modified the Artillery guides' points, width, opacity or visibility")
			return
		if DisplayServer.get_name() != "headless":
			if not await _check_rendered_artillery(left, right):
				_finish(false, "Both Artillery guide types must draw both players' colors")
				return
			rendered = "; rendered both Artillery guides"
	if expected == "laser" and DisplayServer.get_name() != "headless":
		if not await _check_rendered_pair(left as LaserWeapon, right as LaserWeapon):
			_finish(false, "Rendered beams did not contain cyan and amber pixels")
			return
		rendered = "; rendered beam colors verified"
	if expected == "tesla":
		# Activate and move both Tesla aiming circles to test tag placement and private materials
		var left_reticle = left.get_node("Reticle")
		var right_reticle = right.get_node("Reticle")
		left_reticle.activate(first.deviceId)
		right_reticle.activate(second.deviceId)
		left_reticle.position = Vector2(-35, -55)
		right_reticle.position = Vector2(35, -55)
		await _settle()
		if not left_tag.get_global_rect().get_center().is_equal_approx(left_reticle.global_position) \
				or not right_tag.get_global_rect().get_center().is_equal_approx(right_reticle.global_position):
			_finish(false, "The Tesla tags were not centered in the aiming circles")
			return
		left_reticle.position = Vector2(-55, -32)
		await _settle()
		if not left_tag.get_global_rect().get_center().is_equal_approx(left_reticle.global_position):
			_finish(false, "The Tesla tag did not follow the moving aiming circle")
			return
		if not _check_live_reticles(left, right, CYAN, AMBER):
			_finish(false, "Active Tesla reticles were not tinted without their charge material being replaced")
			return
	if expected == "tesla" and DisplayServer.get_name() != "headless":
		if not await _check_rendered_rings(left, right):
			_finish(false, "Rendered 3D rings did not contain cyan and amber pixels")
			return
		if not await _check_rendered_live_reticles(left, right):
			_finish(false, "The in-game reticle render did not show both operator colors")
			return
		rendered = "; Tesla rings and active in-game reticles rendered"

	# Swap keepers without rebuilding the weapons so cues must follow the new owners
	primary.keeperInStation = second
	secondary.keeperInStation = first
	await _settle()
	if not _check_pair(expected, left, right, AMBER, CYAN):
		_finish(false, "The colors or tags did not follow the operators after the swap")
		return
	if expected == "tesla" and not _check_live_reticles(left, right, AMBER, CYAN):
		_finish(false, "Active Tesla reticle colors did not follow the swapped operators")
		return
	if expected == "laser":
		# Exercise every laser tier because upgrades can replace the beam sprites
		for variant in range(5):
			(left as LaserWeapon).setLaserVariant(variant)
			(right as LaserWeapon).setLaserVariant(variant)
			await _settle()
			if not _check_pair(expected, left, right, AMBER, CYAN):
				_finish(false, "Color did not follow the operator on laser tier %d" % variant)
				return
		rendered += "; all five laser tiers verified"

	if not await _check_options(first, expected, left, right, mod_id):
		_finish(false, "Pause-menu toggle or connected-player legend did not work")
		return
	# Vacate a station and check that its cues clear and the Tesla rings recenter
	secondary.keeperInStation = null
	await _settle()
	var ok := _check_pair(expected, left, right, AMBER, Color.TRANSPARENT)
	if expected == "tesla":
		ok = ok and is_equal_approx(_ring_x(left), ring_base) and is_equal_approx(_ring_x(right), ring_base)
		ok = ok and _check_live_reticles(left, right, AMBER, Color.TRANSPARENT)
	_finish(ok, "%s: own colors or compact portraits, swapped operators, and vacant station; pause toggle, custom colors and live legend%s" % [expected, rendered])


# Exercise the pause panel, live roster, local toggles and custom color persistence
func _check_options(keeper: Keeper, weapon: String, left: PrimaryWeapon, right: PrimaryWeapon, mod_id: String) -> bool:
	# Simulate an active roster change without despawning the keeper or modifying the lobby fixture
	var active_keepers := Keepers.all.keepers.duplicate()
	var other := Keepers.getKeeper("player2")
	Keepers.all.keepers.erase(other)
	Level.stage.openPauseMenu(keeper)
	await _settle()
	var menu: CanvasLayer
	for layer in get_tree().root.find_children("*", "CanvasLayer", true, false):
		if layer.scene_file_path == "res://content/pause/PauseMenu.tscn":
			menu = layer
			break
	var entry := menu.get_node_or_null("MenuPanel/VBoxContainer/DomeWeaponIDsButton") as Button if is_instance_valid(menu) else null
	var hidden_in_solo := entry != null and not entry.visible and entry.disabled
	if entry != null:
		entry.pressed.emit()
	var blocked_in_solo := is_instance_valid(menu) and not menu.has_node("DomeWeaponIDsOptions")
	Keepers.all.keepers.assign(active_keepers)
	Keepers.keepers_changed.emit()
	if not hidden_in_solo or not blocked_in_solo or not entry.is_visible_in_tree() or entry.disabled:
		return false
	entry.pressed.emit()
	await _settle()
	var panel := menu.get_node_or_null("DomeWeaponIDsOptions")
	if panel == null:
		return false
	var rows := panel.find_child("ConnectedPlayers", true, false)
	if rows == null or rows.get_child_count() != 2:
		return false
	for slot in range(1, 3):
		var row := rows.get_node_or_null("Slot%d" % slot)
		var expected := CYAN if slot == 1 else AMBER
		if not _check_player_row(row, expected):
			return false
	if DisplayServer.get_name() != "headless":
		for arg in OS.get_cmdline_args():
			if arg.begins_with("--dk-capture="):
				await RenderingServer.frame_post_draw
				get_viewport().get_texture().get_image().save_png(arg.trim_prefix("--dk-capture="))

	# Populate and restore all eight slots to verify that long names do not break the roster
	var original_roster := Lobby.members.duplicate()
	for slot in range(3, 9):
		var guest := Lobby.Member.new()
		guest.player_id = slot
		guest.platform_user_name = "Guest %d with a long display name that should not shift the color column" % slot
		Lobby.members.append(guest)
	await get_tree().create_timer(0.25).timeout
	var palette = load("res://mods-unpacked/%s/operator_palette.gd" % mod_id)
	var all_slots_ok := rows.get_child_count() == 8
	for slot in range(1, 9):
		all_slots_ok = all_slots_ok and _check_player_row(rows.get_node_or_null("Slot%d" % slot), palette.PLAYER_COLORS[slot - 1])
	Lobby.members.assign(original_roster)
	await get_tree().create_timer(0.25).timeout
	if not all_slots_ok:
		return false

	var toggle := panel.find_child("Enabled", true, false) as CheckBox
	if toggle == null or not toggle.button_pressed:
		return false
	# Check that turning off the mod restores stock visuals and persists the preference
	toggle.button_pressed = false
	await _settle()
	if not _check_pair(weapon, left, right, Color.TRANSPARENT, Color.TRANSPARENT):
		return false
	if weapon == "tesla" and (not _check_live_reticles(left, right, Color.TRANSPARENT, Color.TRANSPARENT)
			or not is_equal_approx(_ring_x(left), _ring_x(right))):
		return false
	var config := ConfigFile.new()
	if config.load("user://dome_weapon_ids.cfg") != OK or config.get_value("display", "enabled", true):
		return false

	# Remove and reinsert a player to verify the open legend updates in place
	var saved := Lobby.members.duplicate()
	for index in range(Lobby.members.size()):
		if Lobby.members[index].player_id == 2:
			Lobby.members.remove_at(index)
			break
	await get_tree().create_timer(0.3).timeout
	var removed := not rows.has_node("Slot2")
	Lobby.members.assign(saved)
	await get_tree().create_timer(0.3).timeout
	if not removed or not rows.has_node("Slot2"):
		return false
	toggle.button_pressed = true
	await _settle()
	if not _check_pair(weapon, left, right, AMBER, CYAN):
		return false
	var tags := panel.find_child("TagsEnabled", true, false) as CheckBox
	if tags == null or not tags.button_pressed:
		return false
	# Turn off tags while verifying the weapon colors remain visible
	tags.button_pressed = false
	await _settle()
	if config.load("user://dome_weapon_ids.cfg") != OK or config.get_value("display", "tags_enabled", true):
		return false
	if not _check_pair(weapon, left, right, AMBER, CYAN, false):
		return false
	tags.button_pressed = true
	await _settle()
	if not _check_pair(weapon, left, right, AMBER, CYAN):
		return false

	var picker := rows.get_node("Slot1/WeaponColor/Swatch") as ColorPickerButton
	var reset := panel.find_child("ResetColors", true, false) as Button
	if picker == null or reset == null or picker.edit_alpha:
		return false
	# Apply a color through the picker and confirm both the world and preference file update
	var custom := Color("#c683f2")
	picker.get_picker().color = custom
	picker.get_picker().color_changed.emit(custom)
	await get_tree().create_timer(0.3).timeout
	if not _check_player_row(rows.get_node("Slot1"), custom) or not _check_pair(weapon, left, right, AMBER, custom):
		return false
	if weapon == "tesla" and not _check_live_reticles(left, right, AMBER, custom):
		return false
	if config.load("user://dome_weapon_ids.cfg") != OK:
		return false
	var persisted: Variant = config.get_value("colors", "player1", null)
	if not persisted is Color or persisted.to_html(false) != custom.to_html(false):
		return false
	# Verify reset restores the default in the UI and removes the saved override
	reset.pressed.emit()
	await _settle()
	var reset_config := ConfigFile.new()
	if not _check_player_row(rows.get_node("Slot1"), CYAN) or not _check_pair(weapon, left, right, AMBER, CYAN) \
			or reset_config.load("user://dome_weapon_ids.cfg") != OK or reset_config.has_section_key("colors", "player1"):
		return false
	var done := panel.find_child("Done", true, false) as Button
	if done == null:
		return false
	done.pressed.emit()
	await _settle()
	if menu.has_node("DomeWeaponIDsOptions") or not entry.is_visible_in_tree():
		return false
	# Losing the last co-op partner closes the panel and disables the entry without reopening the pause menu
	entry.pressed.emit()
	await _settle()
	var opened := menu.has_node("DomeWeaponIDsOptions")
	Keepers.all.keepers.erase(other)
	Keepers.keepers_changed.emit()
	await _settle()
	var closed_for_solo := not menu.has_node("DomeWeaponIDsOptions") and not entry.visible and entry.disabled
	Keepers.all.keepers.assign(active_keepers)
	Keepers.keepers_changed.emit()
	return opened and closed_for_solo and entry.is_visible_in_tree() and not entry.disabled


# Verify the swatch uses a literal color and the label shows the same hex code
func _check_player_row(row: Control, expected: Color) -> bool:
	if row == null:
		return false
	var swatch := row.get_node_or_null("WeaponColor/Swatch") as ColorPickerButton
	var hex := row.get_node_or_null("WeaponColor/HexCode") as Label
	return swatch != null and swatch.color == expected and swatch.material == null \
		and hex != null and hex.text == "#" + expected.to_html(false).to_upper()


# Allow deferred updates and layout changes to run before checking node state
func _settle() -> void:
	await get_tree().process_frame
	await get_tree().process_frame


# Verify the tags and supported tint targets for both weapon stations
func _check_pair(weapon: String, left: PrimaryWeapon, right: PrimaryWeapon, a: Color, b: Color, tags_shown := true) -> bool:
	if not _has_tag(left, true, a if tags_shown else Color.TRANSPARENT) \
			or not _has_tag(right, true, b if tags_shown else Color.TRANSPARENT):
		return false
	match weapon:
		"laser":
			return _has_color(left as LaserWeapon, a) and _has_color(right as LaserWeapon, b)
		"tesla", "sword", "artillery":
			var paths: Array
			match weapon:
				"tesla": paths = ["Ring/BG/RingBG", "Ring/FG/RingFG"]
				"sword": paths = ["Base", "Blade/Sprite2D"]
				"artillery": paths = ARTILLERY_AIM_PATHS
			for path in paths:
				if not _has_tint(left.get_node(path), a) or not _has_tint(right.get_node(path), b):
					return false
	return true


# Snapshot the guide geometry, opacity and visibility for comparison after applying tint
func _aim_line_state(weapon: PrimaryWeapon) -> Array:
	var result := []
	for path in ARTILLERY_AIM_PATHS:
		var guide := weapon.get_node(path) as Line2D
		result.append([guide.points, guide.width, guide.modulate.a, guide.visible])
	return result


# Check that both artillery guide types draw both player colors in isolation
func _check_rendered_artillery(left: PrimaryWeapon, right: PrimaryWeapon) -> bool:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(112, 64)
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(viewport)
	var background := ColorRect.new()
	background.size = Vector2(112, 64)
	background.color = Color.BLACK
	viewport.add_child(background)
	var band := 0
	for path in ARTILLERY_AIM_PATHS:
		for weapon in [left, right]:
			var source := weapon.get_node(path) as Line2D
			var guide := Line2D.new()
			guide.position = Vector2(8, 8 + 16 * band)
			guide.points = PackedVector2Array([Vector2.ZERO, Vector2(96, 0)])
			guide.material = source.material
			guide.width = source.width
			guide.texture = source.texture
			guide.texture_mode = source.texture_mode
			guide.texture_repeat = source.texture_repeat
			guide.default_color = source.default_color
			# Draw every guide at full opacity here because the main smoke test checks live opacity separately
			guide.modulate = Color(source.modulate, 1.0)
			viewport.add_child(guide)
			band += 1
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var image := viewport.get_texture().get_image()
	var counts := [0, 0, 0, 0]
	for row in range(image.get_height()):
		for col in range(image.get_width()):
			var color := image.get_pixel(col, row)
			# Test alternating cyan and amber bands with channel comparisons rather than exact RGB
			var index := floori(row / 16.0)
			if index % 2 == 0 and minf(color.g, color.b) > color.r + 0.025:
				counts[index] += 1
			elif index % 2 == 1 and color.r > color.g + 0.025 and color.g > color.b + 0.025:
				counts[index] += 1
	viewport.queue_free()
	return counts.min() >= 10


# Check that a tag is absent, hidden or showing the expected compact portrait
func _has_tag(weapon: PrimaryWeapon, expected: bool, color := Color.TRANSPARENT) -> bool:
	var tag := weapon.get_node_or_null(TAG) as Label
	if not expected:
		return tag == null
	if not is_instance_valid(tag) or tag.visible != (color.a > 0.0):
		return false
	if color.a == 0.0:
		return true
	var portrait := tag.get_node("KeeperPortrait") as TextureRect
	return portrait.visible and portrait.texture != null and tag.text.is_empty() \
		and tag.get_theme_color("font_color") == color and tag.get_global_rect().size.x <= 14.0


# Read the shader tint to check the expected color or transparent reset
func _has_tint(node: CanvasItem, color: Color) -> bool:
	var material := node.material as ShaderMaterial
	return material != null and material.get_shader_parameter(TINT) == color


# Read the foreground Tesla ring position for spacing and reset checks
func _ring_x(weapon: PrimaryWeapon) -> float:
	return (weapon.get_node("Ring/FG/RingFG") as Control).position.x


# Verify the aiming effect color without allowing replacement of its charge material
func _check_live_reticles(left: PrimaryWeapon, right: PrimaryWeapon, a: Color, b: Color) -> bool:
	for weapon in [left, right]:
		var effect = weapon.get_node("Reticle").get("polarFx")
		if not is_instance_valid(effect) or effect.mat != effect.material:
			return false
		if not _has_tint(effect, a if weapon == left else b):
			return false
	return true


# Sample the two active Tesla reticles from the actual game viewport
func _check_rendered_live_reticles(left: PrimaryWeapon, right: PrimaryWeapon) -> bool:
	var positions: Array[Vector2] = []
	var effects: Array[Sprite2D] = []
	for weapon in [left, right]:
		var reticle := weapon.get_node("Reticle") as Node2D
		reticle.position = Vector2(-35 if weapon == left else 35, -55)
		effects.append(reticle.get("polarFx"))
	# Allow the stock activation fade to finish before sampling the live viewport
	await get_tree().create_timer(0.35).timeout
	await RenderingServer.frame_post_draw
	for effect in effects:
		positions.append(effect.get_global_transform_with_canvas().origin)
	var image := effects[0].get_viewport().get_texture().get_image()
	var colors := [0, 0]
	for i in range(2):
		var center := Vector2i(positions[i])
		var rect := Rect2i(center - Vector2i(15, 15), Vector2i(30, 30))
		# Clip each search region to the captured viewport before reading pixels
		rect = rect.intersection(Rect2i(Vector2i.ZERO, image.get_size()))
		for y in range(rect.position.y, rect.end.y):
			for x in range(rect.position.x, rect.end.x):
				var pixel := image.get_pixel(x, y)
				if i == 0 and minf(pixel.g, pixel.b) > pixel.r + 0.2:
					colors[i] += 1
				elif i == 1 and pixel.r > pixel.g + 0.1 and pixel.g > pixel.b + 0.2:
					colors[i] += 1
	return colors.min() >= 10


# Composite the real Tesla ring textures and check for visible pixels in both player colors
func _check_rendered_rings(left: PrimaryWeapon, right: PrimaryWeapon) -> bool:
	var target := SubViewport.new()
	target.size = Vector2i(240, 270)
	target.transparent_bg = true
	target.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(target)
	# Composite the live front and back textures with their installed materials and in-game spacing
	for layer in ["BG", "FG"]:
		for weapon in [left, right]:
			var path := "Ring/%s/Ring%s" % [layer, layer]
			var ring := weapon.get_node(path) as SubViewportContainer
			var rect := TextureRect.new()
			rect.texture = (ring.get_node("SubViewport") as SubViewport).get_texture()
			rect.material = ring.material
			rect.position = Vector2(ring.position.x + 120.0, 10.0)
			target.add_child(rect)
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var image := target.get_texture().get_image()
	var cyan := 0
	var amber := 0
	for row in range(image.get_height()):
		for col in range(image.get_width()):
			var pixel := image.get_pixel(col, row)
			# Ignore faint pixels so low-opacity edges cannot satisfy the ring color check
			if pixel.a < 0.45:
				continue
			if pixel.b > pixel.r + 0.15 and pixel.g > pixel.r + 0.15:
				cyan += 1
			if pixel.r > pixel.g and pixel.g > pixel.b + 0.15:
				amber += 1
	target.queue_free()
	return cyan > 20 and amber > 20


# Render loaded laser beam materials to confirm the expected colors reach the screen
func _check_rendered_pair(left: LaserWeapon, right: LaserWeapon) -> bool:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(112, 72)
	viewport.transparent_bg = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(viewport)
	var y := 18
	for weapon in [left, right]:
		for node in weapon.laser.get_children():
			if node is Sprite2D:
				var copy := node.duplicate(0) as Sprite2D
				copy.position = Vector2(4, y)
				copy.rotation = 0.0
				copy.visible = true
				copy.region_rect.size.x = 100
				viewport.add_child(copy)
				break
		y += 36
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var image := viewport.get_texture().get_image()
	var cyan_pixels := 0
	var amber_pixels := 0
	for row in range(image.get_height()):
		for column in range(image.get_width()):
			var color := image.get_pixel(column, row)
			# Require visible colored pixels in each beam's half of the test viewport
			if color.a < 0.5:
				continue
			if row < 36 and color.b > color.r + 0.2 and color.g > color.r + 0.2:
				cyan_pixels += 1
			if row >= 36 and color.r > color.g and color.g > color.b + 0.2:
				amber_pixels += 1
	viewport.queue_free()
	return cyan_pixels > 20 and amber_pixels > 20


# Verify all laser sprites and the aim line have the expected tint
func _has_color(weapon: LaserWeapon, expected: Color) -> bool:
	var count := 0
	for node in weapon.laser.get_children():
		if node is Sprite2D or node is AnimatedSprite2D:
			if not node.material is ShaderMaterial or node.material.get_shader_parameter(TINT) != expected:
				return false
			count += 1
	var aim := weapon.get_node("AimLine") as Line2D
	return count > 0 and aim.material is ShaderMaterial and aim.material.get_shader_parameter(TINT) == expected


# Print the smoke runner result marker and exit with a matching status
func _finish(passed: bool, detail: String) -> void:
	print("MOD_TEST ", "PASS " if passed else "FAIL ", detail)
	get_tree().quit(0 if passed else 1)
