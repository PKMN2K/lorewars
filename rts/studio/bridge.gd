# SPDX-License-Identifier: MIT
extends RefCounted

const Music := preload("res://runtime/music_bank.gd")
const Movies := preload("res://runtime/movie_bank.gd")
const Cart := preload("res://cartridge.gd")
# Up to 24 MiB mono PCM and 2 MiB of portraits before base64, plus the normal map/atlas budget.
const MAX_RESPONSE := (18 + 32 + 3) * 1024 * 1024

static func script_path() -> String:
	if OS.has_feature("editor"):
		return ProjectSettings.globalize_path("res://").path_join("../backend/cartridge.py").simplify_path()
	return OS.get_executable_path().get_base_dir().path_join("backend/cartridge.py")

static func asset_folder() -> String:
	var base := OS.get_executable_path().get_base_dir()
	if OS.has_feature("editor"):
		base = ProjectSettings.globalize_path("res://").path_join("../..").simplify_path()
	return base.path_join("Game Assets")

static func source_files() -> String:
	var folder := asset_folder().path_join("Source Files")
	for name in ["source-01.zip.001","source-02.zip.001","source-01.zip","source-02.zip"]:
		if FileAccess.file_exists(folder.path_join(name)):
			return folder
	return ""

static func local_assets() -> String:
	var local := asset_folder()
	if FileAccess.file_exists(local.path_join("Catalog.zip")):
		return local
	return OS.get_user_data_dir().path_join("Game Assets").path_join("v1")

static func run(rom: String, member: String, script: String, password := "", download := false, build := {}) -> Dictionary:
	if not FileAccess.file_exists(script):
		return {"error":"Keep the backend folder beside the editor."}
	var action := "catalog" if member.is_empty() else "read"
	if not build.is_empty():
		action = "build"
	elif download:
		action = "download"
	elif not password.is_empty():
		action = "assets" if member.is_empty() else "scenario"
	var args := ["-I","-B",script,action,rom]
	if not member.is_empty():
		args.append(member)
	if rom.get_extension().to_lower() in ["iso","001","zip"] and action!="build":
		args.append_array(["--cache",local_assets()])
	if action=="build":
		args.append_array(["--target",build.target,"--output",build.path])
	var cinema := action in ["read","scenario"] and not Movies.route(member).is_empty()
	if cinema:
		args.append("--cinema")
	var music := action in ["catalog","assets","read","scenario"] and rom.get_extension().to_lower() in ["iso","001","zip"]
	if music:
		args.append("--music")
	var max_output := MAX_RESPONSE+(Movies.MAX_SCENE+8 if cinema else 0)
	var interpreters := ["python3"]
	if OS.get_name()=="Windows":
		var embedded := script.get_base_dir().path_join("python/python.exe")
		interpreters = [embedded] if FileAccess.file_exists(embedded) else ["py","python"]
	for interpreter in interpreters:
		var argv := args.duplicate()
		if interpreter == "py":
			argv.push_front("-3")
		# Use a direct process and anonymous pipe. No shell, command-line
		# password, environment variables, temporary files or log output.
		var child := OS.execute_with_pipe(interpreter,PackedStringArray(argv),true)
		if child.is_empty():
			continue
		var pipe: FileAccess = child.stdio
		if action=="build":
			pipe.store_buffer((JSON.stringify(build.patch)+"\n").to_utf8_buffer())
		elif not download and not password.is_empty():
			pipe.store_buffer((password+"\n").to_utf8_buffer())
		var output := PackedByteArray()
		var tracks := {}
		if music:
			output=Music.take(pipe,4)
			if output.size()==4 and output.decode_u32(0)==Music.MAGIC:
				tracks=Music.read_bank(pipe,true)
				output.clear()
				if tracks.is_empty():
					pipe.close()
					child.stderr.close()
					OS.kill(child.pid)
					return {"error":"Music transfer was incomplete or damaged."}
		while output.size() <= max_output:
			var chunk := pipe.get_buffer(65536)
			if chunk.is_empty():
				break
			output.append_array(chunk)
		pipe.close()
		child.stderr.close()
		if output.size() > max_output:
			OS.kill(child.pid)
			return {"error":"Reader output exceeded the editor limit."}
		while OS.is_process_running(child.pid):
			OS.delay_msec(5)
		if output.is_empty():
			continue
		var packet = Movies.decode(output,MAX_RESPONSE) if cinema else JSON.parse_string(output.get_string_from_utf8())
		if cinema and packet.is_empty():
			return {"error":"The campaign media was incomplete or did not match the mission."}
		if packet is Dictionary and packet.has("error"):
			return packet
		if not packet is Dictionary:
			continue
		packet.erase("music")
		if not tracks.is_empty():
			var revision: String=packet.get("revision","")
			for id in tracks:
				if not Music.allowed(revision.right(2),id):
					return {"error":"The soundtrack does not match this disc."}
			packet.music=tracks
		if action in ["read","catalog","scenario"] and rom.get_extension().to_lower()=="iso":
			if packet.get("order")=="pc" and packet.get("revision") in ["pc-iso-v1-SC","pc-iso-v1-BW"]:
				return packet
		elif action in ["assets","scenario"] and rom.get_extension().to_lower() in ["zip","001"]:
			if packet.get("order")=="pc" and packet.get("revision") in ["pc-data-v1-SC","pc-data-v1-BW","pc-source-v1-SC","pc-source-v1-BW"]:
				return packet
		elif packet.get("revision") == Cart.USA:
			return packet
	return {"error":"The reader could not start. Check Python 3.10+ and the backend folder."}
