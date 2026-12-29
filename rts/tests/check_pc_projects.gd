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

# The soundtrack prefix is binary. Verify its indexed recordings and inspect
# only the JSON of the new, movie-free map for source paths and credentials.
func project_text(path: String) -> String:
	var file := FileAccess.open(path,FileAccess.READ)
	if file.get_32()==PC.Music.MAGIC:
		if PC.Music.read_bank(file).is_empty():
			return ""
	else:
		file.seek(0)
	var size := file.get_length()-file.get_position()
	if size<=0 or size>PC.LIMIT:
		return ""
	return file.get_buffer(size).get_string_from_utf8()

func check_animation(editor,expansion: bool) -> void:
	var bank=editor.art.native
	check(bank!=null and bank.pictures.size()==228,"PC animations available in editor")
	if bank==null:
		return
	check(bank.missiles.size()==130 and bank.sounds.size()>=50,"PC project embeds missiles and PCM cues")
	check(bank.attack_track(0,false,false).fire[0][0]==3 and bank.attack_track(0,false,true).fire[0][0]==1,"first and repeat release ticks")
	check(bank.attack_track(65,false,false).fire.size()==2,"two melee strikes")
	check(bank.attack_track(32,false,false).fire[2][1]==80,"flame forward offsets")
	check(bank.projectile(0).clips.idle.damage[0]==2 and bank.projectile(66).clips.death.damage[0]==0,"instant and moving impact events")
	check(bank.sounds.has(69) and bank.sounds[69].mix_rate==22050 and bank.sounds[69].data.size()>1000,"rifle PCM is decoded")
	var walk=bank.poses(0,"move",1,8)
	var mirrored=bank.poses(0,"move",1,24)
	check(walk.size()==2 and walk[0].shadow and not walk[1].shadow,"Marine casts a separate moving shadow")
	check(walk[1].index==93 and bank.poses(0,"move",2,8)[1].index==110,"Marine walk uses actual frame banks")
	check(mirrored[1].flip and not walk[1].flip and walk[1].src==mirrored[1].src and mirrored[1].offset.x==-walk[1].offset.x-walk[1].src.size.x,"opposite headings mirror around GRP origin")
	check(bank.poses(0,"move",10,8)[1].index==walk[1].index,"walking loops on PC waits")
	check(bank.poses(0,"death",0,24)[0].index==221 and bank.poses(0,"death",2,8)[0].index==222,"death uses fixed terminal frames")
	check(bank.poses(0,"attack",3,8).back().index==59 and bank.poses(0,"attack",4,8).back().index==42,"rifle firing and recoil")
	check(bank.poses(37,"move",1,0).back().index!=bank.poses(37,"move",2,0).back().index,"Zergling stride")
	check(bank.poses(65,"attack",0,0).back().index!=bank.poses(65,"attack",3,0).back().index,"Zealot attack")
	var tank=bank.poses(5,"idle",5,8,24)
	check(tank.size()==3 and tank[0].shadow and not tank[1].flip and tank[2].flip and not bank.image_for(5).mount.is_empty(),"independent tank turret and shadow")
	check(bank.poses(3,"move",2,16).size()>=3,"Goliath torso")
	check(bank.poses(12,"move",2,0).size()>=3,"Battlecruiser engines")
	if expansion:
		check(bank.supports(34,"cast") and bank.duration(34,"move")==8,"Medic walk and cast")
		check(bank.supports(103,"burrow") and bank.supports(103,"unburrow"),"Lurker transitions")
		check(bank.poses(61,"attack",0,8).back().index!=bank.poses(61,"attack",3,8).back().index,"Dark Templar attack")
		check(bank.poses(60,"move",2,8).size()>=3,"Corsair engine overlay")
	editor.edit_sprites()
	var d=editor.sprite_dialog
	var id:=34 if expansion else 0
	d.target.select(d.target.get_item_index(id))
	d.pick_target(d.target.selected)
	d.state.select(1)
	d.pick_state(1)
	check(d.current.is_empty() and d.preview.current.get("native")==id and d.preview.current.state=="move","F8 original track without a custom sheet")
	d.turn(24)
	d.step_frame(2)
	check(d.preview.heading==24 and d.facing.item_count==32 and d.preview.frame==2 and not d.playing,"F8 turn, pause and step")
	d.toggle()
	d._process(1.0/24)
	check(d.preview.frame==3,"F8 playback clock")
	d.hide()

func check_combat(game) -> void:
	var sim=game.sim
	var bank=game.native
	check(sim.combat!=null and ClassDB.class_exists("LoreWarsCombat"),"native PC C++ extension")
	var a=sim.actors[sim.spawn(0,0,sim.cell(Vector2i(18,20)))]
	var target=sim.actors[sim.spawn(0,1,sim.cell(Vector2i(19,20)))]
	var before: int=target.hp
	var releases := []
	sim.combat.sound.connect(func(id,_at): releases.append(id))
	sim.shoot(a,target,sim.gun_for(a,target))
	check(target.hp==before and a.flash==0,"damage waits for IScript instead of a generic tracer")
	for frame in 6:
		sim.combat.step(sim)
		check((target.hp==before)==(frame<5),"rifle impact tick "+str(frame))
		check(releases.has(69)==(frame>=3),"rifle cue tick "+str(frame))
		sim.tick+=1
	check(sim.combat.launched==1 and sim.combat.hits==1 and not sim.combat.impacts.is_empty(),"one projectile and one hit")
	var gunner=sim.actors[sim.spawn(66,0,sim.cell(Vector2i(14,18)))]
	var old: int=target.hp
	sim.shoot(gunner,target,sim.gun_for(gunner,target))
	for frame in 9:
		sim.combat.step(sim)
		sim.tick+=1
	check(sim.combat.shots.size()==1 and sim.combat.shots[0].values[0]==1 and target.hp==old,"Dragoon launch is delayed and enters flight")
	sim.remove_actor(gunner)
	for frame in 48:
		sim.combat.step(sim)
		sim.tick+=1
	check(target.hp<old and sim.combat.shots.is_empty(),"released projectile outlives its shooter")
	sim.shoot(a,target,sim.gun_for(a,target))
	check(bank.actor_pose(a,sim.tick).state=="attack" and bank.actor_pose(a,sim.tick+9).state=="recover","combat switches to attack and recovery")
	var flyer=sim.actors[sim.spawn(42,1,sim.cell(Vector2i(20,20)))]
	sim.shoot(a,flyer,sim.gun_for(a,flyer))
	check(bank.actor_pose(a,sim.tick).state=="air","air attack follows the target")
	var walker=sim.actors[sim.spawn(0,0,sim.cell(Vector2i(25,20)))]
	sim.set_order(walker,"move",sim.cell(Vector2i(33,20)))
	for _i in 13:
		sim.step()
	var pose=bank.actor_pose(walker,sim.tick)
	check(pose.state=="move" and pose.tick==12,"successive cells retain walk phase")
	sim.remove_actor(walker)
	check(game.effects.any(func(e): return e.get("native")==0 and e.end>sim.tick),"death survives removal from the match")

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
		check_animation(editor,n==1)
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
		var text := project_text(path)
		check(not text.is_empty() and not text.contains(args[n]) and not text.contains(args[2]) and not text.contains("password"),"no source paths or unlock data")
		editor._lock()
		editor.load_file(path)
		check(editor.map!=null and editor.rom=="" and editor.session_key=="" and editor.available_maps.is_empty(),"open without source")
		check(editor.map.encode()==m.encode() and editor.map.objects==m.objects and editor.race==(1 if n==0 else 2),"project round trip")
		if n==0:
			var legacy=editor.art.packet.duplicate()
			legacy.erase("animations")
			var old := PC.Atlas.new()
			check(old.decode(legacy) and old.native==null,"original static project stays readable")
			editor.art=old
			editor.pc_action(7)
			editor.dialog.hide()
			editor._file_chosen(args[0])
			while editor.scanning:
				await process_frame
			check(editor.art.native!=null and editor.dirty and editor.map.objects==m.objects and editor.map.encode()==m.encode(),"upgrade old project without replacing its edits")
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
		bad=doc.duplicate(true)
		var record=bad.art.animations
		record.images[str(int(record.pictures[0]))].clips.idle.keys[0][1]=99999
		check(PC.unpack(bad).is_empty(),"reject invalid animation frame")
		var clip=record.images[str(int(record.pictures[0]))].clips.attack
		var count: int=editor.art.native.image_for(0).sheet.count
		clip.fire=[[9999,-1]]
		check(not editor.art.native.valid_track(clip,count,record.images,editor.art.native.sounds),"reject events after the track")
		clip.fire=[[3,-1]]
		clip.sounds=[[0,[99999]]]
		check(not editor.art.native.valid_track(clip,count,record.images,editor.art.native.sounds),"reject invalid cue ID")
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
	repeat={}
	docs.clear()
	var pack := dir.path_join("preview.pck")
	check(Exporter.make_pack(pack,payload)=="" and ProjectSettings.load_resource_pack(pack,false),"pack and mount self-contained data")
	payload={}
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
	check(game.native!=null and game.native.supports(34,"cast"),"standalone reads the expansion animations")
	check(game.sim.motion!=null and game.sim.types[37].has("strides"),"exported PC movement data")
	check_combat(game)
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
