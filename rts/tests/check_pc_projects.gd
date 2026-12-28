# SPDX-License-Identifier: MIT
# Two sibling local ISOs and a test PNG. Optional fourth argument keeps the two
# editable test projects in an empty directory for cross-platform smoke tests.
extends SceneTree

const PC := preload("res://standalone/pc_map.gd")
const Builder := preload("res://pc_builder.gd")
const Exporter := preload("res://standalone/exporter.gd")
const Bundle := preload("res://standalone/bundle.gd")
const Catalog := preload("res://catalog.gd")
const Kit := preload("res://faction_kit.gd")
const Triggers := preload("res://trigger_defs.gd")
var checks := 0
var failures := 0

func check(ok: bool,label: String) -> void:
	checks+=1
	if not ok:
		failures+=1
		push_error(label)

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() not in [3,4]:
		quit(2)
		return
	var keep := args.size()==4
	var dir := args[3] if keep else OS.get_user_data_dir().path_join("pc-project-"+str(Time.get_ticks_usec()))
	if not keep:
		DirAccess.make_dir_recursive_absolute(dir)
	if not DirAccess.get_files_at(dir).is_empty():
		quit(2)
		return
	var editor=load("res://studio.tscn").instantiate()
	root.add_child(editor)
	await process_frame
	var paths := PackedStringArray()
	var docs := []
	for n in 2:
		var era := 0 if n==0 else 6
		var key := "SC" if n==0 else "BW"
		var title := "Cinder Basin" if n==0 else "Frost Line"
		editor.start_scan(args[n],"")
		while editor.scanning:
			await process_frame
		check(editor.picker.visible and editor.pc_new.visible and editor.pc_edition==key,"PC map chooser "+editor.notice)
		if editor.pc_edition!=key:
			quit(1)
			return
		editor.pc_new.pressed.emit()
		await process_frame
		var dialog=editor.pc_builder
		check(dialog.visible and dialog.size.y<=720 and dialog.tileset.item_count==(5 if n==0 else 8),"source-bound tilesets")
		dialog.project_name.text=title
		dialog.tileset.select(era)
		dialog.columns.value=64+32*n
		dialog.rows.value=64
		dialog.submit()
		while editor.scanning:
			await process_frame
		check(editor.map!=null and editor.map.member==key+"-T"+str(era),"create original map "+editor.notice)
		if editor.map==null:
			quit(1)
			return
		var m=editor.map
		check(m.original_units.is_empty() and m.units.size()==18 and not m.game_sections.has("TRIG"),"no source mission")
		check(m.width==64+32*n and m.height==64 and editor.art.frames.size()==228,"dimensions and player artwork")
		editor._palette()
		check(editor.tile_list.item_count>500,"whole terrain palette")
		editor.tiles_dialog.hide()
		editor.race=1 if n==0 else 2
		m.units.append([15*32+16,52*32+16,0,0])
		var with_army := Exporter.Battle.new({},m,editor.art,editor.race)
		check(with_army.melee and with_army.cpu.has(1) and with_army.actors.any(func(a): return a.type==0 and a.team==0),"a PC roster placement keeps starter bases")
		var obj := Catalog.definition(Catalog.FIRST,0,true)
		obj.name="Ridge scout"
		m.objects.next_id+=1
		m.objects.types.append(obj)
		m.objects.units.append([obj.id,0,12,54])
		var rule := Triggers.rule("Defend the ridge")
		rule.actions=[{"op":"objective","slot":1,"text":"Hold the ridge."}]
		m.objects.mission={"scripted":false,"rules":[rule]}
		if n==1:
			var faction := Kit.create(m.objects)
			m.objects.assignments[1]=faction.id
		editor.apply_retail([[0,82,0,2,144,35,0,"Sentinel"]],-1,0)
		editor.apply_objects(m.objects,obj.id,0)
		editor.edit_sprites()
		var sprites=editor.sprite_dialog
		check(sprites.target.get_item_index(0)>=0 and sprites.target.get_selected_id()==obj.id,"native and custom F8 targets")
		sprites.import_files([args[2]])
		var native_id := 7 if n==0 else 64
		sprites.target.select(sprites.target.get_item_index(native_id))
		sprites.pick_target(sprites.target.selected)
		sprites.sheet.select(1)
		sprites.bind_sheet(1)
		sprites.commit()
		check(m.objects.get("sprites",{}).get("clips",[]).size()==2,"custom PNG on original and custom objects")
		editor.save()
		check(editor.dialog.visible and editor.action=="pc_save","Save project")
		editor.dialog.hide()
		var path := dir.path_join(key+".lwpc")
		paths.append(path)
		editor._file_chosen(path)
		check(FileAccess.file_exists(path) and not editor.dirty,"save portable PC project "+editor.notice)
		if not FileAccess.file_exists(path):
			quit(1)
			return
		var text := FileAccess.get_file_as_string(path)
		check(not text.contains(args[n]) and not text.contains(args[2]) and not text.contains("password"),"no source paths or unlock data")
		editor._lock()
		editor.load_file(path)
		check(editor.map!=null and editor.rom=="" and editor.session_key=="" and editor.available_maps.is_empty(),"open without source")
		check(editor.map.encode()==m.encode() and editor.map.objects==m.objects and editor.race==(1 if n==0 else 2),"project round trip")
		editor.map.tiles[0]=editor.map.tiles[1]
		editor.edit_export()
		var d=editor.export_dialog
		check(d.visible and d.entries[0].name==title,"F11 on PC project")
		var doc: Dictionary=d.entries[0]
		docs.append(doc)
		d.hide()
		check(PC.unpack(doc).map.encode()==editor.map.encode(),"unsaved changes")
		var bad := doc.duplicate(true)
		bad.patch.source_sha256="wrong"
		check(PC.unpack(bad).is_empty(),"refuse mismatched map")
		bad=doc.duplicate(true)
		bad.art.frames["7"]=[0,0,99999,1]
		check(PC.unpack(bad).is_empty(),"refuse out-of-bounds sprite")
		bad=doc.duplicate(true)
		bad.art.play.flags=""
		check(PC.unpack(bad).is_empty(),"refuse missing pathing")
		editor.request_pc_map({"entry":m.member,"width":32,"height":48,"starts":false,"name":"Blank","local":true,"reuse":true})
		check(editor.map.units.is_empty() and editor.map.objects.units.is_empty() and not editor.map.objects.has("mission") and editor.map.objects.has("sprites"),"reuse assets without placements or triggers")
		editor.dirty=false
		editor._lock()
	var game_settings := Bundle.settings("Ridge Watch")
	var payload := Exporter.prepare(game_settings,docs)
	check(not payload.has("error"),"preflight "+str(payload.get("error","")))
	if payload.has("error"):
		quit(1)
		return
	var repeat := Exporter.prepare(game_settings,[docs[0],docs[0].merged({"name":"Basin revisited"},true)])
	check(repeat.atlases.size()==1 and repeat.info.maps[0].atlas==repeat.info.maps[1].atlas,"shared tileset written only once")
	var pack := dir.path_join("preview.pck")
	check(Exporter.make_pack(pack,payload)=="" and ProjectSettings.load_resource_pack(pack,false),"pack and mount self-contained data")
	var menu=load("res://standalone/game.tscn").instantiate()
	root.add_child(menu)
	await process_frame
	check(menu.maps.item_count==2 and menu.pc_picker.visible and menu.pc_overview!=null,"PC map menu")
	menu.cycle_pc_race()
	menu.start_match()
	check(menu.game.sim.races[0]==2,"change race before starting")
	menu.game.leave()
	await process_frame
	menu.select_map(1)
	menu.start_match()
	var game=menu.game
	check(game.sim.width==96 and game.sim.height==64 and game.art.tile_pixels==32 and game.sim.melee,"PC gameplay")
	check(game.sim.types[0].hp==82 and game.sim.types[0].name=="Sentinel" and game.sim.types[0].ground.damage==6,"native settings and PC weapon")
	check(game.sim.mission.objectives.size()==1 and game.sim.profiles.has(1),"custom mission and faction")
	check(game.sprites.bindings.has(64) and game.sprites.bindings.has(65536) and game.sim.types.has(65536),"art and roster loaded")
	game.restart()
	check(game.sim.races[0]==2 and game.sim.types[0].hp==82,"restart keeps settings")
	game.leave()
	menu.queue_free()
	await process_frame
	editor.load_file(paths[0])
	editor.edit_export()
	var d=editor.export_dialog
	d.game_title.text="Ridge Watch"
	d.tagline.text="Pick a frontier."
	d.set_accent(2)
	d.add_files([paths[1]])
	var game_file := dir.path_join("Ridge.lwgame")
	check(d.save_game_project(game_file),"save the full game with two editable maps")
	d.hide()
	editor._lock()
	editor.load_file(game_file)
	check(d.visible and d.entries.size()==2 and d.game_title.text=="Ridge Watch" and d.theme_box.selected==2,"Open restores menu and map order")
	d.select_map(1)
	d.edit_requested.emit(1)
	check(not d.visible and editor.map.width==96 and editor.pc_path.is_empty(),"edit saved project map")
	editor.set_unit_field(18*32+16,0)
	editor.save()
	check(not editor.dirty and PC.unpack(Exporter.game_project(game_file).projects[1]).map.units[0][0]==18*32+16,"Ctrl+S updates selected game map")
	check(PC.read(paths[1]).map.units[0][0]!=18*32+16,"source project untouched")
	editor.edit_export()
	check(d.visible and d.current==1 and d.entries.size()==2 and d.tagline.text=="Pick a frontier.","F11 returns to project")
	d.hide()
	editor.load_file(paths[0])
	editor.edit_campaign()
	var campaign=editor.campaign_dialog
	campaign.add_files([paths[1]])
	check(campaign.entries.size()==2 and campaign.routes[0].win==1,"mix PC projects in campaign")
	var save := dir.path_join("Ridge.lwcampaign")
	campaign.files.file_mode=FileDialog.FILE_MODE_SAVE_FILE
	campaign.file_selected(save)
	campaign.files.file_mode=FileDialog.FILE_MODE_OPEN_FILE
	campaign.file_selected(save)
	check(FileAccess.file_exists(save) and campaign.entries[0].pc_version==1,"campaign reload")
	campaign.play()
	check(campaign.preview.pc.map.width==64 and campaign.preview.maps.is_item_disabled(1),"campaign preview and locks")
	campaign.close_preview()
	editor.queue_free()
	await process_frame
	DirAccess.remove_absolute(pack)
	if not keep:
		for path in paths:
			DirAccess.remove_absolute(path)
		DirAccess.remove_absolute(save)
		DirAccess.remove_absolute(game_file)
		DirAccess.remove_absolute(dir)
	print("PC projects ",checks," checks, ",failures," failed. Native RTSScenario = ",ClassDB.class_exists("RTSScenario"))
	quit(1 if failures else 0)
