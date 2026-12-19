extends Node

const OperatorPalette = preload("operator_palette.gd")
const ColorSync = preload("color_sync.gd")
const OperatorTag = preload("operator_tag.gd")
const OptionsPanel = preload("options_panel.gd")
const PopupInput = preload("res://gui/PopupInput.gd")
const PAUSE_SCENE := "res://content/pause/PauseMenu.tscn"
const PREFERENCES := "user://dome_weapon_ids.cfg"
const ARTILLERY_AIM_PATHS := ["%GunAimLine", "%MortarAimLine"]

var _colors := ColorSync.new()
var _palette: OperatorPalette:
	# Read the active palette on demand so joining a host switches the displayed colors
	get:
		return _colors.palette
var _keeper_sprites: Dictionary = {}
var _weapons: Dictionary = {}
var _portraits: Dictionary = {}
var _enabled := true
var _tags_enabled := true
var _keepers_enabled := true
var _full_picker := false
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
		var suits: Variant = config.get_value("display", "keepers_enabled", true)
		_keepers_enabled = suits if suits is bool else true
		var picker: Variant = config.get_value("display", "full_picker", false)
		_full_picker = picker if picker is bool else false
		# Restore local slot overrides even when this session will use a remote palette
		for slot in range(1, OperatorPalette.PLAYER_COLORS.size() + 1):
			var custom: Variant = config.get_value("colors", "player%d" % slot, null)
			if custom is Color:
				_colors.local_palette.set_slot_color(slot, custom)
	# Give the RPC node the same path on every peer
	_colors.name = "ColorSync"
	add_child(_colors)
	_colors.changed.connect(_colors_changed)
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
	elif node is AnimatedSprite2D and node.name == &"KeeperSprite" and node.get_parent() is DomeStation:
		# Prepare the station copy before its animation starts changing the material
		_palette.prepare_station_sprite(node)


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


# Open the local settings panel and give it focus through the game's popup stack
func _open_options(menu: CanvasLayer, entry: Button) -> void:
	if menu.has_node("DomeWeaponIDsOptions"):
		return
	var panel := OptionsPanel.new()
	panel.name = "DomeWeaponIDsOptions"
	panel.colors = _colors
	# Tie edit permissions to the device that opened the pause menu
	panel.device_id = menu.get("deviceId")
	# Choose the swatch controls before the panel builds its first roster
	panel.full_picker_toggle.set_pressed_no_signal(_full_picker)
	panel.full_picker_changed.connect(_set_full_picker)
	menu.add_child(panel)
	# Initialize the switches without triggering preference writes
	panel.toggle.set_pressed_no_signal(_enabled)
	panel.enabled_changed.connect(_set_enabled)
	panel.tag_toggle.set_pressed_no_signal(_tags_enabled)
	panel.tags_enabled_changed.connect(_set_tags_enabled)
	panel.keeper_toggle.set_pressed_no_signal(_keepers_enabled)
	panel.keepers_enabled_changed.connect(_set_keepers_enabled)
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
		InputSystem.grabFocus(entry)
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


# Refresh suits and portraits together and save the local display choice
func _set_keepers_enabled(enabled: bool) -> void:
	_keepers_enabled = enabled
	_refresh_visuals()
	_save_preferences()


# Save the local choice of controls independently of the shared colors
func _set_full_picker(enabled: bool) -> void:
	_full_picker = enabled
	_save_preferences()


# Apply accepted colors immediately even while the game is paused
func _colors_changed() -> void:
	if _enabled:
		_refresh_visuals()
	# Group rapid edits into one save and keep guest palettes off disk
	if multiplayer.is_server() and not _save_pending:
		_save_pending = true
		get_tree().create_timer(0.2).timeout.connect(_save_preferences)


# Write the toggle states and save only colors that differ from the defaults
func _save_preferences() -> void:
	_save_pending = false
	var config := ConfigFile.new()
	config.set_value("display", "enabled", _enabled)
	config.set_value("display", "tags_enabled", _tags_enabled)
	config.set_value("display", "keepers_enabled", _keepers_enabled)
	config.set_value("display", "full_picker", _full_picker)
	# Read local overrides so joining a host never changes the saved colors
	for slot in range(1, OperatorPalette.PLAYER_COLORS.size() + 1):
		var color := _colors.local_palette.color_for_slot(slot)
		if color != OperatorPalette.PLAYER_COLORS[slot - 1]:
			config.set_value("colors", "player%d" % slot, color)
	if config.save(PREFERENCES) != OK:
		push_warning("Dome Weapon IDs could not save the local display preference.")


# Register an eligible weapon and record its visual targets and tag
func _track(weapon: PrimaryWeapon) -> void:
	# Deferred setup can run after a weapon leaves the tree or registers elsewhere
	if not is_instance_valid(weapon) or not weapon.is_inside_tree() or _weapons.has(weapon):
		return
	var tint_items: Array[CanvasItem] = []
	var dome := weapon.get_parent().get_parent() as Dome
	# Collect the persistent sprite layers for each supported weapon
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
	# Cache ownership and effect identities so unchanged weapons can skip tint updates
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


# Reconcile Keeper sprites each frame because slot changes can occur without a roster signal
func _refresh_keepers(active: bool) -> void:
	if not active and _keeper_sprites.is_empty():
		return
	var current := {}
	if active:
		for keeper: Keeper in Keepers.getAll():
			if not is_instance_valid(keeper):
				continue
			var slot := OperatorPalette.player_slot(keeper.playerId)
			if slot == 0:
				continue
			_color_sprite(keeper.keeper_sprite, slot, current)
			# Several stations hide the free-moving sprite and draw their own copy
			if is_instance_valid(keeper._station):
				_color_sprite(keeper._station.get_node_or_null("KeeperSprite") as AnimatedSprite2D, slot, current)
	# Release unused sprites only while they still have the material we assigned
	for sprite in _keeper_sprites:
		if is_instance_valid(sprite) and not current.has(sprite) and sprite.material == _keeper_sprites[sprite]:
			# Restore the stock shader on regular sprites and clear only the tint on water effects
			if sprite.material.shader == OperatorPalette.KEEPER_SHADER:
				sprite.material = Style.spriteShader
			else:
				sprite.material.set_shader_parameter(OperatorPalette.TINT, Color.TRANSPARENT)
	_keeper_sprites = current


# Tint a supported Keeper sprite and track its material for later cleanup
func _color_sprite(sprite: AnimatedSprite2D, slot: int, current: Dictionary) -> void:
	if not is_instance_valid(sprite):
		return
	# Keep the animated water material in place and update its tint directly
	if _palette.is_water_material(sprite.material):
		var color := _palette.color_for_slot(slot)
		if sprite.material.get_shader_parameter(OperatorPalette.TINT) != color:
			sprite.material.set_shader_parameter(OperatorPalette.TINT, color)
	elif sprite.material == Style.spriteShader or (sprite.material is ShaderMaterial \
			and sprite.material.shader == OperatorPalette.KEEPER_SHADER):
		# Share the slot material only with stock sprites or ones we already recolored
		var material := _palette.keeper_material(slot, Style.palette)
		if sprite.material != material:
			sprite.material = material
	else:
		return
	current[sprite] = sprite.material


# Update weapon colors on ownership changes and reposition visible tags each frame
func _refresh_visuals() -> void:
	_refresh_keepers(_enabled and _keepers_enabled)
	# Hide the whole operator tag in solo without changing the saved multiplayer preference
	var show_tags := _tags_enabled and Network.multiplayer_mode != Network.MultiplayerMode.OFFLINE_SINGLEPLAYER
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
			# Force the existing laser beam to pick up a new operator or color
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
		# Carry the ring offset into the idle Tesla tag and update the active reticle separately
		if not state["ring_origins"].is_empty():
			ring_offset = _place_rings(dome, station_index, state["items"], state["ring_origins"], color.a > 0.0)
			_tint_tesla_reticle(weapon, color, cue_changed, state)

		var tag: OperatorTag = state["tag"]
		_update_tag(keeper if show_tags else null, tag, color, state)
		# Resolve overlaps only among visible tags on the same dome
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
	# Include the skin and stock color in the portrait cache key
	var portrait_key := "%s-%s-%s" % [keeper.techId, keeper.skinId, keeper.colorId]
	# Flatten player names for the single-line fallback tag
	var display_name := keeper.playerName.strip_edges().replace("\n", " ").replace("\r", " ")
	if display_name.is_empty():
		display_name = "P" + keeper.playerId.trim_prefix("player")
	# Avoid updating the tag unless the keeper, name or portrait changes
	var label_key := "%s|%s|%s|%s" % [keeper.playerId, display_name, portrait_key, _keepers_enabled]
	if state["label_key"] == label_key:
		return
	state["label_key"] = label_key
	# Cache missing textures too so a keeper without an icon does not trigger repeated lookups
	if not _portraits.has(portrait_key):
		var path := "res://content/icons/loadout_%s.png" % portrait_key
		_portraits[portrait_key] = load(path) if ResourceLoader.exists(path, "Texture2D") else null
	var material: ShaderMaterial = Style.spriteShader
	# Use the suit material on the portrait only while Keeper matching is active
	if _keepers_enabled and color.a > 0.0:
		material = _palette.keeper_material(OperatorPalette.player_slot(keeper.playerId), Style.palette)
	tag.show_operator(display_name, _portraits[portrait_key], material, color)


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
	# Apply offsets from the saved origins so the rings never drift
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
				# Rotate the barrel offset with the pivot and keep the final gap vertical
				return barrel_pivot.to_global(Vector2(0, -19)) + Vector2(0, -5)
		"turrets":
			# Separate the two station labels horizontally above the turret dome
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
