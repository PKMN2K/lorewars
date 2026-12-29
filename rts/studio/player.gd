# SPDX-License-Identifier: MIT
# Reuse the editor's read-only ROM/ZIP/ISO scanner, map picker and local file handlers.
# The standalone entry point exposes no map editing or write commands.
extends "studio.gd"

func _ready() -> void:
	standalone=true
	notice="Open a PC disc or place it in Game Assets / Source Files for automatic campaign selection."
	get_window().title="StarCraft 64X"
	super._ready()
	var args := OS.get_cmdline_user_args()
	for arg in args:
		match arg:
			"--terran": race=1
			"--zerg": race=0
			"--protoss": race=2
			"--vesper": race=3
	rebuild()
	for arg in args:
		if arg=="--training":
			practice()
			return
		if FileAccess.file_exists(arg):
			_drop(PackedStringArray([arg]))
			return
	var local := Bridge.default_source(Bridge.pc_sources())
	if local!="":
		_pc_file(local)

func current_mission() -> int:
	if sim==null or sim.campaign_runtime==null or catalog_rom=="" or rom!=catalog_rom or map==null or battlefield.scenario!=map:
		return -1
	return available_maps.find_custom(func(row): return row.id==map.member)

func _sync_match() -> void:
	super._sync_match()
	var index := current_mission()
	if index>=0:
		catalog_target=index
		var target: int=sim.campaign_runtime.tutorial_target(available_maps,index)
		if target>=0:
			battlefield.tutorial_action=_skip_tutorial.bind(battlefield,target)

func _skip_tutorial(source: Battlefield,target: int) -> void:
	if battlefield==source and source.intro.active:
		source.leave()
		start_scan(catalog_rom,available_maps[target].id)

func _end_match() -> void:
	var index := current_mission()
	var next := -1
	if index>=0 and sim.winner==sim.player:
		next=sim.campaign_runtime.follow_up(available_maps,index)
	super._end_match()
	if next>=0:
		catalog_target=next
		_show_catalog()

func practice() -> void:
	begin_match({},null,null)

func rebuild() -> void:
	for child in controls.get_children():
		controls.remove_child(child)
		child.queue_free()
	if sim==null and not scanning:
		for i in 4:
			put_button(["Zerg","Terran","Protoss","Vesper"][i],104+i*117,299,111,choose_race.bind(i),race==i,41)
		put_button("Start training match",104,365,462,practice,true,50)
		put_button("Open Game Assets",713,250,433,_assets,true,45)
		put_button("Choose ROM or ZIP",713,310,212,func(): choose("rom"),false,45)
		put_button("Open PC ISO",934,310,212,func(): choose("iso"),false,45)
		put_button("Open project or CHK",713,370,433,func(): choose("open"),false,45)
		if map==null and project.has("factions"):
			put_button("Play project again",713,432,230,toggle_test)
		if map!=null:
			put_button("Replay",713,432,113,toggle_test)
			if not map.films.is_empty():
				put_button("Watch cinematic",713,488,259,preview_cinematic)
			put_button("Play patch",834,432,138,func(): choose("patch"))
		if not available_maps.is_empty():
			put_button("Choose map",980,432,166,_show_catalog)
		if not session_key.is_empty():
			put_button("Lock",1030,650,116,_lock)
	queue_redraw()

func choose_race(value: int) -> void:
	race=value
	rebuild()

func _gui_input(_event: InputEvent) -> void:
	pass

func _unhandled_key_input(_event: InputEvent) -> void:
	pass

func _load_patch(path: String) -> void:
	var file := FileAccess.open(path,FileAccess.READ)
	if map==null or file==null or file.get_length()>8*1024*1024:
		report("Load the original scenario first, then choose its patch.",RED)
		return
	if not map.apply_changes(JSON.parse_string(file.get_as_text())):
		report("That patch doesn't match the loaded map.",RED)
		return
	toggle_test()


func _draw() -> void:
	if sim!=null:
		return
	box(0,0,1280,760,INSET)
	box(0,0,1280,5,BRAND)
	txt("LOREWARS    /    SKIRMISH",82,73,14,BRAND)
	txt("StarCraft 64X",80,140,52,WHITE)
	box(80,181,512,302,PANEL)
	box(689,181,481,302,PANEL)
	txt("Frontier Basin",104,226,25,WHITE)
	txt("Training field    ·    1 vs CPU    ·    Basic roster",104,264,16,MUTED)
	txt("Your maps",713,226,25,WHITE)
	txt("Workers gather nearby resources automatically.",104,456,15,MUTED)
	txt("PLAYING A SKIRMISH",82,540,14,BRAND)
	txt("Drag to select. Right-click to move, gather or attack. Press B to build and Space to pause.",82,578,17,WHITE,1120)
	txt("Open a PC campaign map to play its briefing, scripted events and available cinematics.",82,609,16,MUTED,1120)
	txt(notice,82,676,15,GOLD if scanning else hint_color,926)
