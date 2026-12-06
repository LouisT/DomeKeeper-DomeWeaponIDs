extends "../mixed_game.gd"


# Select the stock dome requested by the preview or smoke fixture
func configure_loadout(loadout: Loadout) -> void:
	for arg in OS.get_cmdline_args():
		if arg.begins_with("--dk-dome="):
			var dome := loadout.domes.front() as LoadoutDome
			dome.domeId = arg.trim_prefix("--dk-dome=")
			return
