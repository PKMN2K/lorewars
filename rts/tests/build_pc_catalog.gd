# SPDX-License-Identifier: MIT
# Local integration build for a complete pair of PC sources. The catalog is
# deliberately distinct from editable projects and branching campaigns.
extends SceneTree

const Export := preload("res://standalone/exporter.gd")
const Bundle := Export.Bundle
const PC := Export.PC
const GROUPS := ["SC-C","SC-M","BW-C","BW-M"]

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size()!=3:
		quit(1)
		return
	var error := build(args[0],args[1],args[2])
	if error!="":
		push_error(error)
	quit(0 if error.is_empty() else 1)

func build(folder: String,template: String,output: String) -> String:
	var windows := template.get_extension().to_lower()=="exe"
	var error := Export.template_error(template,0 if windows else 1)
	if error!="":
		return error
	if Export.exists(output):
		return "Choose a new destination."
	var info := Bundle.settings("LoreWars • PC Playtest")
	info.tagline="Campaign missions use imported triggers and AI. Some scripted events are approximate."
	info.format=4
	info.atlases=[]
	info.maps=[]
	var atlases := []
	var ids := {}
	var records := []
	var rows: Variant=JSON.parse_string(FileAccess.get_file_as_string(folder.path_join("maps.json")))
	if not rows is Array or rows.is_empty() or rows.size()>Bundle.MAX_CATALOG_MAPS:
		return "Invalid scenario index."
	var total := 0
	for row in rows:
		var uid: String=row.entry
		var group := GROUPS.find(uid.left(4))
		if not PC.is_pc(uid) or group<0 or not Bundle.valid_text(row.name,40):
			return "Invalid scenario entry."
		var m := PC.Scenario.new()
		var chk := FileAccess.get_file_as_bytes(folder.path_join(uid+".chk"))
		error=m.load_data(chk,row.name,uid)
		if error!="":
			return uid+" "+error
		var key := uid.left(2)+str(m.tileset)
		if not ids.has(key):
			var bytes := FileAccess.get_file_as_bytes(folder.path_join(key+".json"))
			var art := PC.Atlas.new()
			if bytes.size()>PC.LIMIT or not art.decode(JSON.parse_string(bytes.get_string_from_utf8())) or art.native==null:
				return "Invalid artwork for "+key
			ids[key]=atlases.size()
			atlases.append(bytes)
			info.atlases.append({"bytes":bytes.size(),"sha256":Bundle.digest(bytes)})
			total+=bytes.size()
		var doc := {"pc_version":1,"entry":uid,"name":row.name,"race":1,
			"chk":Marshalls.raw_to_base64(chk),"patch":m.changes()}
		var intro_path := folder.path_join(uid+".intro")
		if FileAccess.file_exists(intro_path):
			doc.first_intro=FileAccess.get_file_as_string(intro_path)
			if not PC.valid_intro(m,doc.first_intro):
				return "Invalid recovered briefing for "+uid
		var portrait_path := folder.path_join(uid+".portraits")
		if FileAccess.file_exists(portrait_path):
			doc.portraits=JSON.parse_string(FileAccess.get_file_as_string(portrait_path))
			if not m.portraits.install(doc.portraits):
				return "Invalid portraits for "+uid
		var audio_path := folder.path_join(uid+".audio")
		if FileAccess.file_exists(audio_path):
			var audio: Variant=JSON.parse_string(FileAccess.get_file_as_string(audio_path))
			if not audio is Dictionary:
				return "Invalid audio for "+uid
			doc.audio=PC.Audio.encode(audio)
			if doc.audio.size()!=audio.size() or not PC.Audio.install(m,doc.audio):
				return "Invalid clips for "+uid
		elif FileAccess.file_exists(audio_path+".ima"):
			# Reuse a local encoded packet when rebuilding the private catalog.
			var packet: Variant=JSON.parse_string(FileAccess.get_file_as_string(audio_path+".ima"))
			if not PC.Audio.install(m,packet):
				return "Invalid encoded audio for "+uid
			doc.audio=packet
		var raw := JSON.stringify(doc).to_utf8_buffer()
		total+=raw.size()
		if raw.size()>PC.LIMIT or total>Bundle.MAX_CATALOG_BYTES:
			return "The catalog exceeds the player limit."
		records.append(raw)
		info.maps.append({"name":row.name,"entry":uid,"bytes":raw.size(),"sha256":Bundle.digest(raw),"atlas":ids[key],"group":group})
	var movies := {}
	var directory := folder.path_join("movies")
	if DirAccess.dir_exists_absolute(directory):
		for clip in PC.Movies.index().clips:
			var src := directory.path_join(clip+".smk")
			if FileAccess.get_sha256(src)!=PC.Movies.index().clips[clip].sha256:
				return "Missing or changed campaign movie "+clip
			movies[clip]=src
	var music := {}
	directory=folder.path_join("music")
	if DirAccess.dir_exists_absolute(directory):
		for id in PC.Music.index():
			var src := directory.path_join(id+".pcm")
			if FileAccess.get_sha256(src)!=PC.Music.index()[id].sha256:
				return "Missing or changed music "+id
			music[id]=src
	var pck := folder.path_join("catalog.pck")
	error=Export.make_pack(pck,{"info":info,"data":records,"atlases":atlases,"movie_paths":movies,"music_paths":music})
	records.clear()
	atlases.clear()
	var stage := folder.path_join("catalog.tmp")
	if error=="":
		error=Export.embed(stage,template,pck)
	DirAccess.remove_absolute(pck)
	if error=="" and not windows and FileAccess.set_unix_permissions(stage,0x1ed)!=OK:
		error="Could not mark the game executable."
	if error=="" and (Export.exists(output) or DirAccess.rename_absolute(stage,output)!=OK):
		error="Could not publish the game."
	if error!="":
		DirAccess.remove_absolute(stage)
		return error
	print("Private catalog built with %d maps and %d atlases"%[info.maps.size(),info.atlases.size()])
	return ""
