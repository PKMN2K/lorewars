# SPDX-License-Identifier: MIT
# Build a small text-source PCK. Do not include imported drafts or local data.
extends SceneTree

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var pack := PCKPacker.new()
	if args.size() not in [1,2] or pack.pck_start(args[0])!=OK:
		quit(1)
		return
	var index := ProjectSettings.globalize_path("res://").path_join("../backend/pcmovies.json").simplify_path()
	if pack.add_file("res://pcmovies.json",index)!=OK:
		quit(1)
		return
	var music := preload("res://runtime/music_bank.gd")
	if pack.add_file(music.INDEX,music.index_path())!=OK:
		quit(1)
		return
	var sources := ["project.godot","studio.tscn","studio.gd","atlas.gd","pc_animation.gd",
		"runtime/combat.gd","runtime/campaign_runtime.gd","runtime/native/hashes.gd","runtime/native/dll.bin","runtime/native/so.bin","bridge.gd","standalone/pc_map.gd","pc_builder.gd",
		"standalone/campaign.gd","standalone/game.tscn","standalone/game.gd","standalone/bundle.gd","standalone/campaign_dialog.gd","standalone/export_dialog.gd","standalone/exporter.gd",
		"cartridge.gd","chk_layout.gd","example.gd","forge.gd","match.gd","catalog.gd","object_dialog.gd","object_templates.gd","project_features.gd","trigger_defs.gd","trigger_dialog.gd","trigger_map.gd","runtime/mission.gd","runtime/first_strike.gd","model.gd","scenario.gd","retail.gd","retail_units.gd",
		"harvest_defs.gd","race_extensions.gd","faction_defs.gd","faction_kit.gd","faction_picker.gd","faction_dialog.gd",
		"ability_defs.gd","effect_list.gd","runtime/abilities.gd","runtime/factions.gd","sprites.gd","sprite_dialog.gd","sprite_preview.gd",
		"player.gd","player.tscn","runtime/field.gd","runtime/rules.gd","runtime/economy.gd","runtime/research.gd","runtime/briefing_panel.gd","runtime/mission_audio.gd","runtime/pc_portraits.gd","runtime/music_bank.gd","runtime/music.gd","runtime/movie_bank.gd","runtime/cinematic.gd","runtime/pc_research.gd","runtime/pc_ordnance.gd","runtime/pc_powers.gd","runtime/pc_motion.gd","runtime/pc_path.gd","runtime/pc_crowd.gd","runtime/pc_traffic.gd","runtime/transport.gd","runtime/battlefield.gd"]
	var player := args.size()==2 and args[1]=="--player"
	if args.size()==2 and args[1]=="--test":
		sources.append_array(["runner.gd","runner.tscn"])
	var cache: String = get_script().resource_path.get_base_dir().path_join("empty_classes.cfg")
	if pack.add_file("res://.godot/global_script_class_cache.cfg",cache)!=OK:
		quit(1)
		return
	var base: String=get_script().resource_path.get_base_dir()
	for leaf in preload("res://standalone/bundle.gd").NOTICES:
		var path := base.path_join("chkforge/" if leaf.begins_with("Mapping") else "../").path_join(leaf).simplify_path()
		if pack.add_file("res://notices/"+leaf,path)!=OK:
			quit(1)
			return
	for path in sources:
		var file: String = "res://"+path
		# Both templates start studio.tscn. For the player the root is a game lobby.
		var input := "res://player.tscn" if player and path=="studio.tscn" else file
		if pack.add_file(file, ProjectSettings.globalize_path(input))!=OK:
			quit(1)
			return
	quit(0 if pack.flush()==OK else 1)
