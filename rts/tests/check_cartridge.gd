# SPDX-License-Identifier: MIT
extends SceneTree

const Atlas := preload("res://atlas.gd")
const MapData := preload("res://scenario.gd")
const Catalog := preload("res://catalog.gd")
const Kit := preload("res://faction_kit.gd")
const Battle := preload("res://match.gd")

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var chunks := PackedStringArray()
	for i in int(OS.read_string_from_stdin()):
		chunks.append(OS.read_string_from_stdin().trim_suffix("\n"))
	var input = JSON.parse_string("".join(chunks))
	var sheets := {}
	if not input is Dictionary:
		push_error("Invalid map test input.")
		quit(1)
		return
	var checks := 0
	var skirmishes := 0
	var custom_starts := 0
	var placements := 0
	var skipped := 0
	var no_army := 0
	var standby := 0
	var valid := true
	for key in input.assets:
		var art := Atlas.new()
		if not art.decode(input.assets[key]):
			push_error("Rejected cartridge tables for terrain "+key)
			quit(1)
			return
		sheets[int(key)]=art
	for row in input.maps:
		var m := MapData.new()
		var data := Marshalls.base64_to_raw(row[2])
		if m.load_data(data,"Local",row[0])!="":
			push_error("Scenario failed to load.")
			quit(1)
			return
		var battle := Battle.new({},m,sheets[int(row[1])])
		placements+=m.units.size()
		skipped+=battle.ignored
		if battle.melee:
			skirmishes+=1
			var f := Kit.add(m.objects,"Ironbound")
			m.objects.assignments[battle.player]=f.id
			var custom_match := Battle.new({},m,sheets[int(row[1])])
			if custom_match.start_error=="" and custom_match.owns(battle.player,f.hq) and custom_match.owns(battle.player,f.worker):
				custom_starts+=1
			m.objects=Catalog.empty()
		if battle.generated_start:
			standby+=1
		if battle.player not in battle.participants:
			print("Empty player slot on ",row[0])
			no_army+=1
		if row[0]=="008/00A":
			valid=valid and battle.player==1 and battle.types[0].hp==40 and battle.types[0].ground.damage==6
			valid=valid and battle.types[5].ground.damage==30 and battle.types[106].w==4
			valid=valid and battle.types[7].worker and battle.types[65].shield==80
		for i in (480 if row[0]=="008/04B" else 48):
			battle.step()
		if row[0]=="008/04B":
			valid=valid and battle.melee and battle.credits[battle.player]>50
		valid=valid and m.encode()==data
		checks+=1
	var editor=load("res://studio.tscn").instantiate()
	var player=load("res://player.tscn").instantiate()
	root.add_child(editor)
	root.add_child(player)
	await process_frame
	var image := OS.get_cmdline_user_args()[0]
	editor.start_scan(image,"008/04B")
	# The player recognizes the ROM command-line argument and opens its catalog.
	while player.scanning:
		await process_frame
	var index: int=player.available_maps.find_custom(func(item): return item.id=="008/04B")
	if index<0:
		push_error("Local catalog did not open. "+player.notice)
		quit(1)
		return
	player.catalog_list.select(index)
	player.picker.hide()
	player._open_member()
	while editor.scanning or player.scanning:
		await process_frame
	if editor.map==null or player.sim==null:
		push_error("Local map start failed. "+editor.notice+" / "+player.notice)
		quit(1)
		return
	# A project-local aircraft on a real map must not touch the cartridge
	# table, CHK records, stock production menu entries or native placement IDs.
	var first: int=Catalog.FIRST
	var custom := Catalog.definition(first,1,true)
	custom.name="Lookout"
	custom.weapon=first+1
	var gun := Catalog.weapon(first+1)
	var tech := Catalog.upgrade(first+2,Battle.Rules.BASE[player.sim.races[player.sim.player]],gun.id)
	tech.time=12
	tech.cost=5
	editor.edit_objects()
	valid=valid and editor.object_dialog.templates.size()>100
	editor.object_dialog.hide()
	var at: Vector2i=player.sim.point(player.sim.nearby(player.sim.start,true))
	var owner: int=player.sim.player
	editor.map.objects={"weapons":[gun],"upgrades":[tech],"types":[custom],"next_id":first+3,"units":[[first,owner,at.x,at.y]]}
	var path := OS.get_user_data_dir().path_join("objects-"+str(Time.get_ticks_usec())+".lwpatch")
	if not editor.map.save_as(path,false):
		push_error("Could not write test overlay")
		quit(1)
		return
	player.battlefield.leave()
	player._load_patch(path)
	DirAccess.remove_absolute(path)
	if player.sim==null:
		push_error("Standalone player rejected the local overlay")
		quit(1)
		return
	editor.toggle_test()
	for view in [editor.battlefield,player.battlefield]:
		view.restart()
		view.paused=true
		var started: bool=view.sim.research(owner,tech.id)
		valid=valid and started
	await process_frame
	for i in 96:
		editor.sim.step()
		player.sim.step()
	valid=valid and editor.sim.actors==player.sim.actors and editor.sim.credits==player.sim.credits
	valid=valid and editor.map.encode()==player.map.encode() and player.map.encode()==player.map.source
	valid=valid and editor.sim.types[first].flying and editor.sim.types[0].hp==40
	valid=valid and player.sim.level(owner,tech.id)==1 and editor.sim.levels==player.sim.levels
	valid=valid and player.sim.actors.any(func(a): return a.type==first and a.team==owner and a.data.air.damage==gun.damage+tech.amount)
	# Verify that the same programs can apply a native variant without overlay objects.
	player.battlefield.leave()
	editor.battlefield.leave()
	editor.map.objects=Catalog.empty()
	var problem: String=editor.map.set_retail([[20,275,0,4,390,95,25,"Vanguard"]])
	var variant := OS.get_user_data_dir().path_join("native-"+str(Time.get_ticks_usec())+".lwpatch")
	if not problem.is_empty() or not editor.map.save_as(variant,false):
		push_error("Could not write native variant")
		quit(1)
		return
	player._load_patch(variant)
	DirAccess.remove_absolute(variant)
	editor.toggle_test()
	valid=valid and player.sim!=null and editor.sim.types[20]==player.sim.types[20]
	valid=valid and player.sim.types[20].name=="Vanguard" and player.sim.types[20].hp==275
	valid=valid and editor.map.encode()==player.map.encode() and editor.map.encode()!=editor.map.source
	# Race selection through both programs on a real melee map, with a retail edit.
	editor.battlefield.leave()
	player.battlefield.leave()
	var race := Kit.add(editor.map.objects,"Ironbound")
	editor.map.objects.assignments[owner]=race.id
	if not editor.map.save_as(path,false):
		push_error("Could not save race overlay")
		quit(1)
		return
	player._load_patch(path)
	DirAccess.remove_absolute(path)
	for app in [player,editor]:
		if app==editor:
			editor.toggle_test()
		if not app.lineup.visible:
			push_error("Missing race selection")
			quit(1)
			return
		app.play_lineup()
		if app.sim==null or not app.sim.owns(owner,race.hq):
			push_error("Failed to deploy custom base")
			quit(1)
			return
		app.battlefield.paused=true
		for i in 320:
			app.sim.step()
	valid=valid and editor.sim.actors==player.sim.actors and editor.sim.credits==player.sim.credits
	valid=valid and player.sim.types[20].hp==275 and editor.map.encode()==player.map.encode()
	valid=valid and custom_starts==skirmishes
	print("Custom starts ",custom_starts," / ",skirmishes," melee maps")
	editor.queue_free()
	player.queue_free()
	await process_frame
	print("Local cartridge: ",checks," maps, ",sheets.size()," tilesets, ",placements,
		" placements, ",skirmishes," melee, ",skipped," skipped records, ",no_army," without starting army, ",standby," stand-in squads.")
	print("Table, economy and immutability checks: ",valid,". Native RTSScenario = ",ClassDB.class_exists("RTSScenario"))
	quit(0 if valid and checks==96 and no_army==0 else 1)
