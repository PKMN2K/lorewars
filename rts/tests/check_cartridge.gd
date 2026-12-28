# SPDX-License-Identifier: MIT
extends SceneTree

const Atlas := preload("res://atlas.gd")
const MapData := preload("res://scenario.gd")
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
	editor.toggle_test()
	for view in [editor.battlefield,player.battlefield]:
		view.restart()
		view.paused=true
	await process_frame
	for i in 96:
		editor.sim.step()
		player.sim.step()
	valid=valid and editor.sim.actors==player.sim.actors and editor.sim.credits==player.sim.credits
	valid=valid and editor.map.encode()==player.map.encode()
	editor.queue_free()
	player.queue_free()
	await process_frame
	print("Local cartridge: ",checks," maps, ",sheets.size()," tilesets, ",placements,
		" placements, ",skirmishes," melee, ",skipped," skipped records, ",no_army," without starting army, ",standby," stand-in squads.")
	print("Table, economy and immutability checks: ",valid,". Native RTSScenario = ",ClassDB.class_exists("RTSScenario"))
	quit(0 if valid and checks==96 and no_army==0 else 1)
