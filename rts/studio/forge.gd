# SPDX-License-Identifier: MIT
# The executable must be picked explicitly by the user. No path from an
# imported project, cartridge or patch is ever executed.
extends RefCounted

const Scenario := preload("res://scenario.gd")
var working_file := ""
var launcher := ""
var before := ""

func prepare(data: RefCounted) -> String:
	var folder := OS.get_user_data_dir().path_join("chkforge")
	if DirAccess.make_dir_recursive_absolute(folder)!=OK:
		return "Cannot create a private working folder."
	var path := folder.path_join("scenario-%d-%d.chk" % [Time.get_unix_time_from_system(),Time.get_ticks_usec()])
	if not data.save_as(path,true):
		return "Cannot create a private scenario copy."
	working_file = path
	before = Scenario.fingerprint(data.encode())
	return ""

func launch(path: String) -> String:
	var base := path.get_file().to_lower()
	if base not in ["chkforge.exe","chkforge"] or not FileAccess.file_exists(path) or not path.is_absolute_path():
		return "Select the ChkForge executable."
	if working_file.is_empty():
		return "No working copy is available."
	var pid := OS.create_process(path,["--lorewars-edit",working_file])
	if pid<=0:
		return "ChkForge could not start. Check the executable and its Qt dependencies."
	launcher = path
	return ""

func receive() -> Dictionary:
	var file := FileAccess.open(working_file,FileAccess.READ)
	if file == null or file.get_length()>Scenario.MAX_FILE:
		return {"error":"The working copy is missing or too large."}
	var raw := file.get_buffer(file.get_length())
	if Scenario.fingerprint(raw)==before:
		return {"error":"No changes detected. Save in ChkForge before reloading."}
	var fresh := Scenario.new()
	var error := fresh.load_data(raw,working_file.get_file(),"")
	if not error.is_empty():
		return {"error":"Working copy rejected. "+error}
	return {"map":fresh}
