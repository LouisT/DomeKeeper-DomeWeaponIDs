extends Node


# Schedule preview setup after the local fixture begins loading
func _ready() -> void:
	call_deferred("_prepare_two_weapons")


# Equip two copies of the selected weapon and leave both stations vacant
func _prepare_two_weapons() -> void:
	var expected := "laser"
	for arg in OS.get_cmdline_args():
		if arg.begins_with("--dk-weapon="):
			expected = arg.trim_prefix("--dk-weapon=")

	# Use the normal second-weapon upgrade only after the fixture exposes both stations
	for frame in range(900):
		await get_tree().process_frame
		var dome := Level.domesByTeamId.get("team1") as Dome
		if not is_instance_valid(dome) or dome.stations.size() < 2:
			continue
		var primary := dome.stations[0]
		var secondary := dome.stations[1]
		if primary.getControlledWeapons().is_empty() or not secondary.visible:
			continue
		if dome.primaryWeapon != expected:
			push_error("Dome Weapon IDs preview expected %s, got %s." % [expected, dome.primaryWeapon])
			return
		if secondary.getControlledWeapons().is_empty():
			Data.apply(dome.teamId + ".dome.secondaryweapon", true)
		if secondary.getControlledWeapons().size() == 1:
			print("Dome Weapon IDs preview ready: both weapon stations have %s." % expected)
			return
		push_error("Dome Weapon IDs preview could not equip the second weapon station.")
		return
	push_error("Dome Weapon IDs preview timed out waiting for the two weapon stations.")
