extends Node

# Start peers with different colors to detect missing sync and accidental guest saves
const HOST := Color("#f55084")
const LOCAL := Color("#338844")
const GUEST := Color("#ff42ed")
const OVERRIDE := Color("#98edaf")
const HOT_PINK := Color("#ff69b4")

var sync
var panel: Control
var weapon: PrimaryWeapon
var guest_slot := 0
var guest_default: Color
var step := "loading the level"
var guest_done := false
var duplicate_seen := false


# Seed the local palette on each peer before the LAN scenario starts
func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	# Find the mod's live sync node using the ID supplied by the fixture runner
	for arg in OS.get_cmdline_args():
		if arg.begins_with("--dk-mod-id="):
			sync = get_node("/root/ModLoader/" + arg.trim_prefix("--dk-mod-id=") + "/ColorSync")
	# Use the launch role because the multiplayer handshake may still be pending
	sync.local_palette.set_slot_color(1, HOST if "--server" in OS.get_cmdline_args() else LOCAL)
	# Report the active step if either peer stops making progress
	get_tree().create_timer(80).timeout.connect(func(): _finish(false, "timeout " + step))
	_check.call_deferred()


# Exercise color permissions and shared visuals from both sides of a LAN game
func _check() -> void:
	# Finish landing once every client is ready and wait for Keeper input
	while not StageManager.isInLevel() or not Level.stage.keeperInputStarted:
		if StageManager.isInLanding() and StageManager.currentStage.allClientsReady():
			StageManager.currentStage.networkStartEndAnimation(true)
		await get_tree().process_frame

	# Find the guest's primary device without assuming a fixed lobby slot
	for member in Lobby.members:
		if member.peer_id != 1 and member.device_id == 0:
			guest_slot = member.player_id
	if guest_slot <= 1:
		_finish(false, "missing guest lobby slot")
		return
	guest_default = sync.palette.PLAYER_COLORS[guest_slot - 1]
	# Wait for the guest to receive station data before requesting control
	var dome: Dome = Level.domesByTeamId["team1"]
	var station := dome.stations[0]
	step = "waiting for the primary weapon"
	while station.getControlledWeapons().is_empty():
		await get_tree().process_frame
	weapon = station.getControlledWeapons().front()
	var operator := Keepers.getKeeper(Utils.decode_player_id(guest_slot))
	# Let only the guest request the weapon and wait for both peers to see the same operator
	if not multiplayer.is_server():
		station.useHit(operator)
	step = "waiting for the guest to enter the station"
	while station.getKeeperInStation() != operator:
		await get_tree().process_frame
	# Open each pause menu with that peer's primary controller
	var local_member := Lobby.get_member(multiplayer.get_unique_id(), 0)
	var local_keeper := Keepers.getKeeper(Utils.decode_player_id(local_member.player_id))
	Level.stage.openPauseMenu(local_keeper)
	await get_tree().process_frame
	await get_tree().process_frame
	var entry := get_tree().root.find_child("DomeWeaponIDsButton", true, false) as Button
	if entry == null or entry.disabled:
		_finish(false, "missing pause entry")
		return
	entry.pressed.emit()
	panel = get_tree().root.find_child("DomeWeaponIDsOptions", true, false)
	# Check the host's starting colors on both peers before either player edits them
	if not panel or not _matches(1, HOST) or not _matches(guest_slot, guest_default):
		_finish(false, "initial palette, suit or roster did not match the host")
		return
	# Check primary device permissions against every row in the lobby
	var second := Lobby.get_member(multiplayer.get_unique_id(), 1)
	for member in Lobby.members:
		var editable := multiplayer.is_server() or member.player_id == guest_slot
		if _swatch(member.player_id).disabled == editable:
			_finish(false, "incorrect picker permissions for %d" % member.player_id)
			return
		# Restrict a second controller to its own slot even on the host machine
		if second != null and sync.can_edit(member.player_id, 1) != (member.player_id == second.player_id):
			_finish(false, "a split-screen player could edit the wrong slots")
			return
	var reset := panel.find_child("ResetColors", true, false) as Button
	var full := panel.find_child("FullColorPicker", true, false) as CheckBox
	# Observe intermediate updates too so a later valid edit cannot hide an accepted duplicate
	sync.changed.connect(_check_unique)
	if multiplayer.is_server():
		# Use different controls on each machine to check that only the colors are shared
		full.button_pressed = true
		step = "waiting for the guest's selection"
		while sync.palette.color_for_slot(guest_slot) != GUEST:
			await get_tree().process_frame
		# Check that the guest could not recolor a different device on the same peer
		var guest_peer := Lobby.get_member_by_player_id(Utils.decode_player_id(guest_slot)).peer_id
		var other_guest := Lobby.get_member(guest_peer, 1)
		if other_guest != null and sync.palette.color_for_slot(other_guest.player_id) == Color.RED:
			_finish(false, "guest edited another controller's slot")
			return
		if duplicate_seen or not _matches(1, HOST) or not _matches(guest_slot, GUEST):
			_finish(false, "guest changed a foreign slot or failed to change their own")
			return
		# Override the guest's choice and wait for the guest to reset only their slot
		var native := _swatch(guest_slot) as ColorPickerButton
		if not native:
			_finish(false, "host could not enable the full picker")
			return
		native.get_picker().color = OVERRIDE
		native.get_picker().color_changed.emit(OVERRIDE)
		step = "waiting for the guest's reset"
		while sync.palette.color_for_slot(guest_slot) != guest_default:
			await get_tree().process_frame
		if not _matches(1, HOST) or not _matches(guest_slot, guest_default):
			_finish(false, "guest reset affected another player")
			return
		# Keep the server running until the guest sees the full reset
		reset.pressed.emit()
		step = "waiting for the host reset acknowledgement"
		while not guest_done:
			await get_tree().process_frame
		_finish(_matches(1, HOT_PINK), "host received the allowed edit and rejected foreign edits")
	else:
		# Send foreign and invalid slot requests directly to exercise host validation
		sync.request_color.rpc_id(1, 1, 0, Color.RED)
		sync.request_color.rpc_id(1, 9, 0, Color.RED)
		# Try the host's RGB on our own authorized slot without using the disabled preset
		sync.request_color.rpc_id(1, guest_slot, 0, Color(HOST, 0.25))
		if second != null:
			sync.request_color.rpc_id(1, second.player_id, 0, Color.RED)
		# A read-only swatch must never open a preset grid for a foreign slot
		_swatch(1).pressed.emit()
		if full.button_pressed or panel.has_node("ColorPresets"):
			_finish(false, "the guest inherited the host picker or opened another player's presets")
			return
		# Follow the rejected requests with a valid preset on the same reliable channel
		_swatch(guest_slot).pressed.emit()
		panel.get_node("ColorPresets").find_child("Magenta", true, false).pressed.emit()
		step = "waiting for host override"
		while sync.palette.color_for_slot(guest_slot) != OVERRIDE:
			await get_tree().process_frame
		if duplicate_seen or full.button_pressed or not _matches(1, HOST) or not _matches(guest_slot, OVERRIDE):
			_finish(false, "host override did not reach the guest")
			return
		reset.pressed.emit()
		step = "waiting for the host's full reset"
		while sync.palette.color_for_slot(1) != HOT_PINK:
			await get_tree().process_frame
		# Check that the host reset reached the display and spared the guest's saved color
		if not _matches(1, HOT_PINK) or not _matches(guest_slot, guest_default) or sync.local_palette.color_for_slot(1) != LOCAL:
			_finish(false, "guest received an incorrect reset or lost its local palette")
			return
		_confirm.rpc_id(1)
		# Give the acknowledgement time to leave the guest before closing its connection
		await get_tree().create_timer(0.3).timeout
		_finish(true, "guest synced initial colors, host override and both resets")


# Track any duplicate shared between the two primary Keepers during the test
func _check_unique() -> void:
	if sync.palette.color_for_slot(1) == sync.palette.color_for_slot(guest_slot):
		duplicate_seen = true


# Tell the host that the guest verified the final palette
@rpc("any_peer", "reliable")
func _confirm() -> void:
	guest_done = true


# Find the swatch by lobby slot regardless of roster order
func _swatch(slot: int) -> Button:
	return panel.find_child("Slot%d" % slot, true, false).get_node("WeaponColor/Swatch")


# Compare the palette, picker and visible Keeper colors for a slot
func _matches(slot: int, value: Color) -> bool:
	var keeper := Keepers.getKeeper(Utils.decode_player_id(slot))
	var swatch := _swatch(slot)
	# Only the seated guest should control the weapon tag and aiming effects
	if slot == guest_slot:
		var tag := weapon.get_node("DomeWeaponIDsPlayerTag") as Label
		if not tag.visible or tag.get_theme_color("font_color") != value:
			return false
		# Check the station's copy of the Keeper when the weapon provides one
		var seated := keeper._station.get_node_or_null("KeeperSprite") as AnimatedSprite2D
		if seated != null and seated.material.get_shader_parameter("dome_weapon_ids_tint") != value:
			return false
		# Check the laser guide separately because other weapons use different aiming effects
		if weapon is LaserWeapon and weapon.get_node("AimLine").material.get_shader_parameter("dome_weapon_ids_tint") != value:
			return false
	# Require the numeric readout and the live suit to match the shared swatch
	return sync.palette.color_for_slot(slot) == value and swatch.color == value \
		and swatch.get_node("../HexCode").text == "#" + value.to_html(false).to_upper() \
		and keeper.keeper_sprite.material.get_shader_parameter("dome_weapon_ids_tint") == value


# Report the LAN result and return the corresponding process exit code
func _finish(passed: bool, detail: String) -> void:
	print("MOD_TEST ", "PASS " if passed else "FAIL ", detail)
	get_tree().quit(0 if passed else 1)
