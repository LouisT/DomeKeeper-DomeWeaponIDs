extends Node


# Schedule preview setup after the local fixture begins loading
func _ready() -> void:
	_prepare_weapons.call_deferred()


# Validate the primary loadout and equip a second station only in multiplayer
func _prepare_weapons() -> void:
	var solo := "--dk-players=1" in OS.get_cmdline_args()
	var expected := "laser"
	for arg in OS.get_cmdline_args():
		if arg.begins_with("--dk-weapon="):
			expected = arg.trim_prefix("--dk-weapon=")

	# Wait up to 900 frames for the requested loadout to finish spawning
	for frame in range(900):
		await get_tree().process_frame
		var dome := Level.domesByTeamId.get("team1") as Dome
		# The dome can appear before its first station receives a weapon
		if not is_instance_valid(dome) or dome.stations.is_empty() or dome.stations[0].getControlledWeapons().is_empty():
			continue
		if dome.primaryWeapon != expected:
			push_error("Dome Weapon IDs preview expected %s, got %s." % [expected, dome.primaryWeapon])
			return
		# A solo preview is ready once the only Keeper and primary weapon are present
		if solo:
			if Keepers.getAll().size() != 1:
				continue
			print("Dome Weapon IDs solo preview ready with %s and %s." % [Keepers.first().techId, expected])
			return
		# Wait for a visible second station before applying the normal weapon upgrade
		if dome.stations.size() < 2 or not dome.stations[1].visible:
			continue
		var secondary := dome.stations[1]
		if secondary.getControlledWeapons().is_empty():
			Data.apply(dome.teamId + ".dome.secondaryweapon", true)
		if secondary.getControlledWeapons().size() == 1:
			print("Dome Weapon IDs preview ready: both weapon stations have %s." % expected)
			return
		push_error("Dome Weapon IDs preview could not equip the second weapon station.")
		return
	push_error("Dome Weapon IDs preview timed out waiting for the requested loadout.")
