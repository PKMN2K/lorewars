# SPDX-License-Identifier: MIT
# Optional local integration test. Pass two sibling ISOs or two Data ZIPs (password via stdin), SC then BW.
extends SceneTree

const Scenario := preload("res://scenario.gd")
const PC := preload("res://standalone/pc_map.gd")
const Rules := preload("res://runtime/rules.gd")
var failures := 0
var checks := 0

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)

func run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size()<2:
		quit(2)
		return
	var packed := args[0].get_extension().to_lower() in ["zip","001"]
	var phrase := OS.read_string_from_stdin().strip_edges() if packed else ""
	var scene = load("res://studio.tscn").instantiate()
	root.add_child(scene)
	await process_frame
	scene.choose("iso")
	await process_frame
	check(scene.dialog.visible and scene.action=="iso","visible ISO picker")
	scene.dialog.hide()
	for n in 2:
		var path: String = args[n]
		if n==0:
			scene._file_chosen(path)
		else:
			scene._drop(PackedStringArray([path]))
		if packed:
			check(scene.unlock.visible and scene.password_field.secret,"local password prompt")
			scene.unlock.hide()
			scene.password_field.text=phrase
			scene._unlock()
			check(not scene.downloading and scene.password_field.text.is_empty(),"no online fetch or retained input")
		while scene.scanning:
			await process_frame
		var count: int = scene.available_maps.size()
		check(count in ([96,97] if n==0 else [180]),"PC inventory "+str(count)+" "+scene.notice)
		if count==0:
			break
		var multi := -1
		for j in count:
			var row: Dictionary = scene.available_maps[j]
			if row.id.contains("-M") and (n==0 or row.path.ends_with(".scx")):
				multi=j
				break
		check(multi>0,"both map types found")
		# Raw ISO tests need no password. The dedicated First Strike test
		# exercises the separately locked recovery entry.
		var campaign := 1 if scene.available_maps[0].get("needs_password",false) else 0
		if not packed:
			# Include a large expansion voice bank, exceeding the old bridge limit.
			for j in count:
				if scene.available_maps[j].id==["SC-C0194","BW-C0349"][n]:
					campaign=j
		for i in [campaign,multi]:
			scene.catalog_list.select(i)
			scene.picker.hide()
			scene._open_member()
			while scene.scanning:
				await process_frame
			var row: Dictionary=scene.available_maps[i]
			check(scene.map!=null and scene.art!=null and scene.map.member==row.id,"selected PC map "+scene.notice)
			if scene.map==null or scene.art==null:
				continue
			var art = scene.art
			var m = scene.map
			check(m.encode()==m.source and m.digest==row.sha256,"unmodified bytes")
			check(art.tile_pixels==32 and art.tile(m.tiles[0]).size==Vector2(32,32),"PC terrain")
			check(art.frames.size()==228 and art.labels[0]=="Terran Marine","unit frames")
			var units := Rules.from_tables(art)
			check(units[0].hp==40 and units[0].ground.damage==6 and units[106].building,"PC statistics")
			scene._show_build_dialog()
			check(not scene.build_dialog.visible,"disallow cartridge export")
			scene._palette()
			await process_frame
			check(scene.tile_list.item_count>1,"terrain palette")
			scene.tiles_dialog.hide()
			scene._map_mode("Units")
			scene.set_unit_field((int(m.units[0][3])+1)%8,3)
			check(m.encode()!=m.source,"unit owner edit")
			var duplicate := Scenario.new()
			var stem := OS.get_user_data_dir().path_join("checkpc-"+str(Time.get_ticks_usec()))
			check(m.save_as(stem+".lwpatch",false) and m.save_as(stem+".chk",true),"save patch and scenario")
			var captured := PC.capture(m,art,2)
			var restored := PC.unpack(PC.Movies.decode(PC.Movies.encode(captured,PC.LIMIT),PC.LIMIT))
			if row.id=="SC-C0194" and not packed:
				check(m.films.has("starintr") and restored.get("map")!=null and restored.map.films==m.films,"retain opening in portable mission")
				scene.pc_action(8)
				check(scene.cinema!=null and scene.cinema.clip=="starintr","editor opens the cinematic")
				if scene.cinema!=null:
					scene.cinema.close()
			check(not restored.is_empty() and restored.map.member==m.member and restored.map.encode()==m.encode() and restored.art.frames.size()==228,"portable disc map retains identity, changes and artwork")
			if i==campaign and not packed:
				var sounds: int=m.audio_streams.size()
				check(sounds>0 and restored.map.audio_streams.size()==sounds,"campaign voice bank in PC project")
				var faces: Dictionary=m.portraits.packet
				check(not faces.is_empty() and restored.map.portraits.packet==faces,"campaign portraits in PC project")
				# Release the second atlas before reading a full disc bank again.
				restored={}
				captured={}
				var changed: PackedByteArray=m.encode()
				m.portraits.install({})
				m.films={}
				PC.Audio.install(m,{})
				scene.action="animate"
				scene._file_chosen(path)
				while scene.scanning:
					await process_frame
				check(scene.map==m and m.encode()==changed and m.audio_streams.size()==sounds,"restore sounds without losing edits "+scene.notice)
				check(scene.map.portraits.packet==faces,"refresh original portraits without losing edits")
				if row.id=="SC-C0194":
					check(m.films.has("starintr"),"restore opening without losing edits")
			if i==multi:
				check(not captured.has("portraits"),"no campaign portraits on a skirmish")
			var delta = JSON.parse_string(FileAccess.get_file_as_string(stem+".lwpatch"))
			check(duplicate.load_data(m.source,m.title,m.member)=="" and duplicate.apply_changes(delta) and duplicate.encode()==FileAccess.get_file_as_bytes(stem+".chk"),"reload patch matches CHK")
			DirAccess.remove_absolute(stem+".lwpatch")
			DirAccess.remove_absolute(stem+".chk")
			scene.history(false)
			check(m.encode()==m.source,"undo exact")
			scene.dirty=false
			if i==multi:
				scene.begin_match({},m,art)
				await process_frame
				check(scene.sim!=null,"skirmish start "+scene.notice)
				if scene.sim!=null:
					scene.toggle_test()
			await process_frame
			print("PC check ",row.id," ",row.width,"x",row.height)
	if packed:
		scene._lock()
		check(scene.session_key.is_empty() and scene.art==null and scene.map==null,"clear PC session")
	scene.queue_free()
	await process_frame
	print("PC Data ZIP " if packed else "PC ISO ",checks," checks, ",failures," failed. Native RTSScenario = ",ClassDB.class_exists("RTSScenario"))
	quit(1 if failures else 0)
