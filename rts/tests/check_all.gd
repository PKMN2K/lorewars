# SPDX-License-Identifier: MIT
# Optional read-only scenario round trips. Accept a directory of flat CHK files.
extends SceneTree

const Scenario := preload("res://scenario.gd")

func _initialize() -> void:
	var path := OS.get_cmdline_user_args()[0]
	var checks := 0
	var failures := 0
	var eras := {}
	for name in DirAccess.get_files_at(path):
		if not name.to_lower().ends_with(".chk"):
			continue
		var data := FileAccess.get_file_as_bytes(path.path_join(name))
		var scene := Scenario.new()
		var problem := scene.load_data(data,name,name.get_basename())
		checks += 1
		if problem!="" or scene.encode()!=data:
			failures+=1
			push_error(name+" round trip "+problem)
			continue
		eras[scene.tileset]=true
		scene.tiles[0] = (scene.tiles[0]+1)%65536
		var other := Scenario.new()
		if other.load_data(data,name,name.get_basename())!="" or not other.apply_changes(scene.changes()) or other.encode()!=scene.encode():
			failures+=1
			push_error(name+" terrain edit")
	print("PC maps ",checks," checked, ",eras.size()," tilesets, ",failures," failed. Native RTSScenario = ",ClassDB.class_exists("RTSScenario"))
	quit(1 if failures or not checks else 0)
