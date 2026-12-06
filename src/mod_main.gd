extends Node

const OperatorPalette = preload("operator_palette.gd")
const OperatorTag = preload("operator_tag.gd")
const OptionsPanel = preload("options_panel.gd")
const PopupInput = preload("res://gui/PopupInput.gd")
const PAUSE_SCENE := "res://content/pause/PauseMenu.tscn"
const PREFERENCES := "user://dome_weapon_ids.cfg"
const ARTILLERY_AIM_PATHS := ["%GunAimLine", "%MortarAimLine"]

var _palette := OperatorPalette.new()
var _weapons: Dictionary = {}
var _portraits: Dictionary = {}
var _enabled := true
var _tags_enabled := true
var _save_pending := false


# Load local display preferences and start watching for game nodes
func _ready() -> void:
	# Leave defaults in place when saved preferences are missing or use the wrong type
	var config := ConfigFile.new()
	if config.load(PREFERENCES) == OK:
		var value: Variant = config.get_value("display", "enabled", true)
		_enabled = value if value is bool else true
		var tags: Variant = config.get_value("display", "tags_enabled", true)
		_tags_enabled = tags if tags is bool else true
		for slot in range(1, OperatorPalette.PLAYER_COLORS.size() + 1):
			var custom: Variant = config.get_value("colors", "player%d" % slot, null)
			if custom is Color:
				_palette.set_slot_color(slot, custom)
	get_tree().node_added.connect(_on_node_added)


# Queue setup for dome weapons and native pause menus as they enter the scene
func _on_node_added(node: Node) -> void:
	if node is PrimaryWeapon:
		var container := node.get_parent()
		# Ignore weapons outside a dome's weapon container
		if container.name == &"WeaponContainer" and container.get_parent() is Dome:
			_track.call_deferred(node)

	elif node is CanvasLayer and node.scene_file_path == PAUSE_SCENE:
		_add_pause_entry.call_deferred(node)


# Insert the mod button beside the game's Options button without replacing the pause menu
func _add_pause_entry(menu: CanvasLayer) -> void:
	if not is_instance_valid(menu) or not menu.is_inside_tree():
		return
	var options := menu.get_node_or_null("MenuPanel/VBoxContainer/ButtonOptions") as Button
	# Skip menus without an available Options button or with an existing mod entry
	if options == null or not options.visible or options.get_parent().has_node("DomeWeaponIDsButton"):
		return
	var entry := Button.new()
	entry.name = "DomeWeaponIDsButton"
	entry.text = "Dome Weapon IDs"
	entry.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	entry.custom_minimum_size = options.custom_minimum_size
	entry.focus_neighbor_right = options.focus_neighbor_right
	options.add_sibling(entry)
	options.get_parent().move_child(entry, options.get_index() + 1)
	Style.init(entry)
	entry.pressed.connect(_open_options.bind(menu, entry))
	var sync := _sync_pause_entry.bind(menu, entry, options)
	Keepers.keepers_changed.connect(sync)
	# Drop the roster listener when its pause menu goes away
	entry.tree_exiting.connect(func(): Keepers.keepers_changed.disconnect(sync), CONNECT_ONE_SHOT)
	sync.call()


# Keep the settings entry available only while there is more than one active keeper
func _sync_pause_entry(menu: CanvasLayer, entry: Button, options: Button) -> void:
	var available := Keepers.isMultiplayer()
	if entry.visible == available:
		return
	if not available and entry.has_focus():
		InputSystem.grabFocus(options)
	entry.disabled = not available
	entry.visible = available
	if not available:
		var panel := menu.get_node_or_null("DomeWeaponIDsOptions") as OptionsPanel
		if panel != null:
			panel.closed.emit()


# Open the local settings panel and give it focus through the game's popup stack
func _open_options(menu: CanvasLayer, entry: Button) -> void:
	if not Keepers.isMultiplayer() or entry.disabled or menu.has_node("DomeWeaponIDsOptions"):
		return
	var panel := OptionsPanel.new()
	panel.name = "DomeWeaponIDsOptions"
	panel.palette = _palette
	menu.add_child(panel)
	panel.toggle.set_pressed_no_signal(_enabled)
	panel.enabled_changed.connect(_set_enabled)
	panel.tag_toggle.set_pressed_no_signal(_tags_enabled)
	panel.tags_enabled_changed.connect(_set_tags_enabled)
	panel.color_changed.connect(_set_slot_color)
	panel.reset_colors.connect(_reset_colors.bind(panel))
	var native_menu := menu.get_node("MenuPanel") as Control
	native_menu.hide()

	# Use the game's popup input stack so Escape or Back closes only this panel
	var input := PopupInput.new()
	input.deviceId = menu.get("deviceId")
	input.globalInput = true
	input.blockAllKeys = true
	input.blockStickMove = true
	input.popup = panel
	input.focusControlOnLeaf = panel.toggle
	# Flush a pending color save and restore focus to the native menu when the popup closes
	input.onStop.connect(func():
		if _save_pending:
			_save_preferences()
		panel.hide()
		panel.queue_free()
		native_menu.show()
		InputSystem.grabFocus(entry if not entry.disabled else native_menu.get_node("VBoxContainer/ButtonOptions"))
	)
	# Let the color picker handle Back without also closing the parent popup
	panel.picker_visibility_changed.connect(func(open: bool): input.canClose = not open)
	panel.closed.connect(input.desintegrate)
	input.integrate(menu)


# Apply and save the master switch for weapon colors and tags
func _set_enabled(enabled: bool) -> void:
	if _enabled == enabled:
		return
	_enabled = enabled
	_refresh_visuals()
	_save_preferences()


# Apply and save the tag switch independently of weapon colors
func _set_tags_enabled(enabled: bool) -> void:
	if _tags_enabled == enabled:
		return
	_tags_enabled = enabled
	_refresh_visuals()
	_save_preferences()


# Update a slot color immediately and batch preference writes
func _set_slot_color(slot: int, color: Color) -> void:
	if not _palette.set_slot_color(slot, color):
		return
	if _enabled:
		_refresh_visuals()
	# Update weapon colors during the drag but schedule only one preference write at a time
	if not _save_pending:
		_save_pending = true
		get_tree().create_timer(0.2).timeout.connect(_save_preferences)


# Restore the stock palette in the world and in the open settings panel
func _reset_colors(panel: OptionsPanel) -> void:
	_palette.reset_colors()
	if _enabled:
		_refresh_visuals()
	panel.refresh_colors()
	_save_preferences()


# Write the toggle states and save only colors that differ from the defaults
func _save_preferences() -> void:
	_save_pending = false
	var config := ConfigFile.new()
	config.set_value("display", "enabled", _enabled)
	config.set_value("display", "tags_enabled", _tags_enabled)
	for slot in range(1, OperatorPalette.PLAYER_COLORS.size() + 1):
		var color := _palette.color_for_slot(slot)
		if color != OperatorPalette.PLAYER_COLORS[slot - 1]:
			config.set_value("colors", "player%d" % slot, color)
	if config.save(PREFERENCES) != OK:
		push_warning("Dome Weapon IDs could not save the local display preference.")


# Register an eligible weapon and record its visual targets and tag
func _track(weapon: PrimaryWeapon) -> void:
	if not is_instance_valid(weapon) or not weapon.is_inside_tree() or _weapons.has(weapon):
		return
	var tint_items: Array[CanvasItem] = []
	var dome := weapon.get_parent().get_parent() as Dome
	match dome.primaryWeapon:
		"tesla":
			for path in ["Ring/BG/RingBG", "Ring/FG/RingFG"]:
				tint_items.append(weapon.get_node_or_null(path) as CanvasItem)
		"sword":
			for path in ["Base", "Blade/Sprite2D"]:
				tint_items.append(weapon.get_node_or_null(path) as CanvasItem)
		"laser":
			tint_items.append(weapon.get_node_or_null("AimLine") as CanvasItem)

	# Enable tinting only when every target for this weapon is supported
	var can_tint := not tint_items.is_empty()
	for item in tint_items:
		can_tint = can_tint and _palette.supports(item)

	var tag := OperatorTag.new()
	tag.name = "DomeWeaponIDsPlayerTag"
	weapon.add_child(tag)
	_weapons[weapon] = {"tag": tag, "player": "", "color": Color.TRANSPARENT, "beam": 0, "label_key": "",
		"reticle_id": 0, "items": tint_items if can_tint else [], "ring_origins": _ring_origins(dome, tint_items, can_tint)}
	weapon.tree_exiting.connect(_forget.bind(weapon), CONNECT_ONE_SHOT)


# Remove a departing weapon and free its tag
func _forget(weapon: PrimaryWeapon) -> void:
	var tag: OperatorTag = _weapons[weapon]["tag"]
	if is_instance_valid(tag):
		tag.queue_free()
	_weapons.erase(weapon)


# Keep enabled visuals in sync with weapon ownership and movement
func _process(_delta: float) -> void:
	if _enabled:
		_refresh_visuals()


# Update weapon colors on ownership changes and reposition visible tags each frame
func _refresh_visuals() -> void:
	var tags_by_dome: Dictionary = {}
	for weapon: PrimaryWeapon in _weapons:
		var dome := weapon.get_parent().get_parent() as Dome
		var station_index := _station_index(dome, weapon)
		# Use the game's station lookup to resolve both direct and remote occupancy
		var keeper: Keeper = dome.stations[station_index].getKeeperInStation() if _enabled and station_index >= 0 else null
		var player_id := keeper.playerId if is_instance_valid(keeper) else ""
		var state: Dictionary = _weapons[weapon]
		var color := _palette.color_for_slot(OperatorPalette.player_slot(player_id))
		var cue_changed: bool = state["player"] != player_id or state["color"] != color
		# Update persistent targets only when the keeper or color changes
		if cue_changed:
			state["player"] = player_id
			state["color"] = color
			state["label_key"] = ""
			for item: CanvasItem in state["items"]:
				_palette.apply(item, color)
			state["beam"] = 0
			if weapon is Artillery:
				for path in ARTILLERY_AIM_PATHS:
					_palette.apply_aim_line(weapon.get_node_or_null(path) as Line2D, color)
		# Retint the beam sprites when a laser upgrade replaces the beam instance
		var laser_weapon := weapon as LaserWeapon
		if laser_weapon != null and not state["items"].is_empty() and is_instance_valid(laser_weapon.laser):
			var beam_id := laser_weapon.laser.get_instance_id()
			if state["beam"] != beam_id:
				state["beam"] = beam_id
				for child in laser_weapon.laser.get_children():
					if child is Sprite2D or child is AnimatedSprite2D:
						_palette.apply(child, color)

		var ring_offset := 0.0
		if not state["ring_origins"].is_empty():
			ring_offset = _place_rings(dome, station_index, state["items"], state["ring_origins"], color.a > 0.0)
			_tint_tesla_reticle(weapon, color, cue_changed, state)

		var tag: OperatorTag = state["tag"]
		_update_tag(keeper if _tags_enabled else null, tag, color, state)
		if tag.visible:
			if not tags_by_dome.has(dome):
				tags_by_dome[dome] = []
			var placed: Array = tags_by_dome[dome]
			tag.follow(_tag_anchor(dome, weapon, station_index, ring_offset), dome.primaryWeapon == "tesla")
			_separate_tag(tag, placed)
			placed.append(tag.get_global_rect())


# Find which dome station controls the weapon or return minus one
func _station_index(dome: Dome, weapon: PrimaryWeapon) -> int:
	for index in range(dome.stations.size()):
		if dome.stations[index].getControlledWeapons().has(weapon):
			return index
	return -1


# Show the current keeper and cache portraits to avoid reloading the same icon
func _update_tag(keeper: Keeper, tag: OperatorTag, color: Color, state: Dictionary) -> void:
	if not is_instance_valid(keeper):
		state["label_key"] = ""
		tag.hide()
		return
	var portrait_key := "%s-%s-%s" % [keeper.techId, keeper.skinId, keeper.colorId]
	var display_name := keeper.playerName.strip_edges().replace("\n", " ").replace("\r", " ")
	if display_name.is_empty():
		display_name = "P" + keeper.playerId.trim_prefix("player")
	# Avoid updating the tag unless the keeper, name or portrait changes
	var label_key := "%s|%s|%s" % [keeper.playerId, display_name, portrait_key]
	if state["label_key"] == label_key:
		return
	state["label_key"] = label_key
	# Cache missing textures too so a keeper without an icon does not trigger repeated lookups
	if not _portraits.has(portrait_key):
		var path := "res://content/icons/loadout_%s.png" % portrait_key
		_portraits[portrait_key] = load(path) if ResourceLoader.exists(path, "Texture2D") else null
	tag.show_operator(display_name, _portraits[portrait_key], Style.spriteShader, color)


# Record the stock Tesla ring positions and register those layers with the game style callbacks
func _ring_origins(dome: Dome, items: Array[CanvasItem], can_tint: bool) -> Array[Vector2]:
	var origins: Array[Vector2] = []
	if dome.primaryWeapon == "tesla" and can_tint:
		for item in items:
			origins.append((item as Control).position)
			item.add_to_group("styleShaderCallback")
	return origins


# Offset Tesla's visual rings only when both are occupied so neither color hides the other
func _place_rings(dome: Dome, station_index: int, items: Array, origins: Array, occupied: bool) -> float:
	# Move only the rendered ring layers so the weapon's aim and effects stay in place
	var offset := 0.0
	if occupied and station_index >= 0:
		for index in range(dome.stations.size()):
			var other := dome.stations[index]
			# Keep the original ring positions unless the other armed station has a keeper
			if index != station_index and not other.getControlledWeapons().is_empty() and is_instance_valid(other.getKeeperInStation()):
				offset = -16.0 if station_index == 0 else 16.0
				break
	for i in range(items.size()):
		var ring := items[i] as Control
		var target: Vector2 = origins[i] + Vector2(offset, 0)
		if ring.position != target:
			ring.position = target
	return offset


# Recolor the active aiming effect when its owner or sprite instance changes
func _tint_tesla_reticle(weapon: PrimaryWeapon, color: Color, owner_changed: bool, state: Dictionary) -> void:
	var reticle := weapon.get_node_or_null("Reticle")
	if reticle == null:
		return
	var effect := reticle.get("polarFx") as Sprite2D
	if not is_instance_valid(effect):
		state["reticle_id"] = 0
		return
	# Track the reticle sprite separately because the game can create or replace it later
	var effect_id := effect.get_instance_id()
	if owner_changed or state["reticle_id"] != effect_id:
		state["reticle_id"] = effect_id
		# Preserve the game's private material so its charge animation keeps updating
		_palette.apply(effect, color, effect.get("mat") == effect.material)


# Choose a weapon-specific point that follows its mount or active aiming effect
func _tag_anchor(dome: Dome, weapon: PrimaryWeapon, station_index: int, ring_offset: float) -> Vector2:
	match dome.primaryWeapon:
		"tesla":
			var reticle := weapon.get_node_or_null("Reticle") as Node2D
			# Center the tag in the live Tesla reticle and fall back to the idle ring center
			if reticle != null and reticle.get("active") == true:
				return reticle.global_position
			var crystal := weapon.get_node_or_null("%CrystalCenter") as Node2D
			if crystal != null:
				return crystal.global_position + Vector2(ring_offset, 0.0)
		"sword":
			var hilt := weapon.get_node_or_null("Base") as Node2D
			if hilt != null:
				return hilt.to_global(Vector2(13.0, -5.0))
		"laser":
			# Place the tag beside the muzzle without covering the beam
			return weapon.to_global(Vector2(13.0, -17.0))
		"artillery":
			var barrel_pivot := weapon.get_node_or_null("Ball/Joint3D") as Node2D
			if barrel_pivot != null:
				return barrel_pivot.to_global(Vector2(0, -19)) + Vector2(0, -5)
		"turrets":
			return dome.global_position + Vector2(-12 if station_index == 0 else 12, -58)
	return weapon.global_position + Vector2(0, -20)


# Move a tag upward until it clears the previously placed tags
func _separate_tag(tag: Label, placed: Array) -> void:
	# Recheck after shifting because the tag can move into another occupied row
	for attempt in range(placed.size()):
		var rect := tag.get_global_rect()
		var top := rect.position.y
		for other: Rect2 in placed:
			# Reserve a two-pixel gap above any tag that overlaps
			if rect.intersects(other.grow(2)):
				top = minf(top, other.position.y - rect.size.y - 2.0)
		if is_equal_approx(top, rect.position.y):
			break
		tag.global_position.y += top - rect.position.y
