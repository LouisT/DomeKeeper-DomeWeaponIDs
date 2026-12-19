extends Node

signal changed

const OperatorPalette = preload("operator_palette.gd")

# Keep the saved solo and host colors separate from the current server's palette
var local_palette := OperatorPalette.new()
var _remote_palette := OperatorPalette.new()
var palette: OperatorPalette:
	# Use the host's palette for the duration of a client session
	get:
		return local_palette if multiplayer.is_server() else _remote_palette


# Clear stale remote colors on reconnect and defer the game signal hooks
func _ready() -> void:
	multiplayer.connected_to_server.connect(_remote_palette.reset_colors)
	# Lobby and Network start after the Mod Loader
	_connect_game.call_deferred()


# Send the current colors when a peer joins or finishes loading
func _connect_game() -> void:
	Lobby.member_added.connect(_member_added)
	Keepers.keepers_changed.connect(reconcile_roster)
	Network.client_ready.connect(_send_palette)
	reconcile_roster()


# Resolve saved color conflicts before sending a joining peer its first palette
func _member_added(member) -> void:
	reconcile_roster()
	_send_palette(member.peer_id)


# Collect occupied slots in join order without reserving colors for absent players
func _active_slots() -> Array[int]:
	var slots: Array[int] = []
	for member in Lobby.members:
		var slot: int = member.player_id
		if slot >= 1 and slot <= OperatorPalette.PLAYER_COLORS.size() and not slots.has(slot):
			slots.append(slot)
	# Native solo runs can start without a lobby
	if slots.is_empty() and Network.is_offline_mode():
		for keeper: Keeper in Keepers.getAll():
			var slot := OperatorPalette.player_slot(keeper.playerId)
			if slot != 0 and not slots.has(slot):
				slots.append(slot)
	return slots


# Repair conflicting saved choices on the host and send one consistent snapshot
func reconcile_roster() -> void:
	if multiplayer.is_server() and local_palette.resolve_conflicts(_active_slots()):
		_publish()


# Map other active Keepers' RGB colors to the slots that own them
func occupied_colors(except_slot: int) -> Dictionary:
	var occupied := {}
	for slot in _active_slots():
		if slot != except_slot:
			occupied[palette.color_for_slot(slot)] = slot
	return occupied


# Reject invalid colors and duplicates even when the input differs only in alpha or rounding
func is_available(slot: int, value: Color) -> bool:
	var color := OperatorPalette.normalize_color(value)
	return color != Color.TRANSPARENT and not occupied_colors(slot).has(color)


# Allow only the host's primary device to edit the whole multiplayer palette
func can_edit_all(device_id: int) -> bool:
	# Limit solo resets to the active slot even when there is no lobby
	var count := Lobby.members.size() if not Lobby.members.is_empty() else Keepers.getAll().size()
	# Check for a local Keeper before reading the primary device during roster changes
	return count > 1 and multiplayer.is_server() and Keepers.local.getCount() > 0 and Keepers.first().deviceId == device_id


# Resolve a local device to a palette slot or return zero if it has no player
func _local_slot(device_id: int) -> int:
	var member := Lobby.get_member(multiplayer.get_unique_id(), device_id)
	if member != null:
		return member.player_id
	# Solo games can create the Keeper without a lobby member
	if Network.is_offline_mode() and Lobby.members.is_empty():
		var keeper := Keepers.getLocalKeeperByDeviceId(device_id)
		if keeper != null:
			return OperatorPalette.player_slot(keeper.playerId)
	return 0


# Check slot bounds before granting host or individual edit rights
func can_edit(slot: int, device_id: int) -> bool:
	if slot < 1 or slot > OperatorPalette.PLAYER_COLORS.size():
		return false
	return can_edit_all(device_id) or _local_slot(device_id) == slot


# Apply host edits locally and send guest choices to the host for approval
func set_color(slot: int, color: Color, device_id: int) -> bool:
	if not can_edit(slot, device_id) or not is_available(slot, color):
		return false
	if multiplayer.is_server():
		_set_host_color(slot, color)
	else:
		request_color.rpc_id(1, slot, device_id, color)
	return true


# An individual reset can only restore a default that no other Keeper has claimed
func can_reset(device_id: int) -> bool:
	if can_edit_all(device_id):
		return true
	var slot := _local_slot(device_id)
	return slot >= 1 and slot <= OperatorPalette.PLAYER_COLORS.size() and is_available(slot, OperatorPalette.PLAYER_COLORS[slot - 1])


# Restore all defaults for the host or just the caller's color for individual resets
func reset_colors(device_id: int) -> void:
	if can_edit_all(device_id):
		local_palette.reset_colors()
		_publish()
		return
	var slot := _local_slot(device_id)
	if slot >= 1 and slot <= OperatorPalette.PLAYER_COLORS.size():
		# Convert the one-based lobby slot to a default color index
		set_color(slot, OperatorPalette.PLAYER_COLORS[slot - 1], device_id)


# Verify the sender against the current roster on each color request
@rpc("any_peer", "reliable")
func request_color(slot: int, device_id: int, color: Color) -> void:
	# Only the server can accept requests and decode a supported slot
	if not multiplayer.is_server() or slot < 1 or slot > OperatorPalette.PLAYER_COLORS.size():
		return
	var sender := multiplayer.get_remote_sender_id()
	var id := Utils.decode_player_id(slot)
	var member := Lobby.get_member_by_player_id(id)
	# Match both peer and device because split-screen players share a connection
	if sender <= 1 or member == null or member.peer_id != sender or member.device_id != device_id:
		return
	# Check the live Keeper too when the game has already spawned one
	if Keepers.hasKeeper(id):
		var keeper := Keepers.getKeeper(id)
		if not is_instance_valid(keeper) or keeper.peerId != sender:
			return
	# A competing edit may have claimed this color while the request was in flight
	if not is_available(slot, color):
		_send_palette(sender)
		return
	_set_host_color(slot, color)


# Publish an accepted edit only if it changes the visible color
func _set_host_color(slot: int, color: Color) -> void:
	if local_palette.set_slot_color(slot, color):
		_publish()


# Broadcast all eight colors together so a reset needs only one message
func _publish() -> void:
	changed.emit()
	if not multiplayer.get_peers().is_empty():
		receive_palette.rpc(local_palette.snapshot())


# Send a snapshot only to a guest that is still connected
func _send_palette(peer: int) -> void:
	# Peer one is the host and roster signals can outlive a guest connection
	if multiplayer.is_server() and peer > 1 and peer in multiplayer.get_peers():
		receive_palette.rpc_id(peer, local_palette.snapshot())


# Restore the authoritative swatch even when a rejected edit leaves the palette unchanged
@rpc("authority", "reliable")
func receive_palette(colors: PackedColorArray) -> void:
	if multiplayer.get_remote_sender_id() == 1 and (_remote_palette.apply_snapshot(colors) or colors == _remote_palette.snapshot()):
		changed.emit()
