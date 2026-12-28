# SPDX-License-Identifier: MIT
extends SceneTree

const Catalog := preload("res://catalog.gd")
const Model := preload("res://model.gd")
const Scenario := preload("res://scenario.gd")
const Example := preload("res://example.gd")
const Battle := preload("res://match.gd")
const GUN := Catalog.FIRST
const AIR := GUN+1
const BOOST := GUN+2
const PLATE := GUN+3
var base := OS.get_user_data_dir().path_join("editor-"+str(Time.get_ticks_usec()))
var checks := 0
var failures := 0

func check(ok: bool,what: String) -> void:
	checks+=1
	if not ok:
		failures+=1
		push_error(what)

func _initialize() -> void:
	call_deferred("run")

func sample() -> Dictionary:
	var p := Model.fresh()
	var w := Catalog.weapon(GUN)
	w.merge({"name":"Pulse","damage":18,"delay":8,"minimum":1,"splash":2,"range":6},true)
	var air := Catalog.weapon(AIR)
	air.targets=2
	air.damage=11
	p.weapons=[w,air]
	p.types[1].weapon=GUN
	p.types[1].air_weapon=AIR
	p.types[2].weapon=GUN
	var damage := Catalog.upgrade(BOOST,0,GUN)
	damage.merge({"name":"Coils","cost":12,"gas":3,"time":6,"levels":2,"gas_step":4},true)
	var armor := Catalog.upgrade(PLATE,0,1)
	armor.merge({"name":"Plating","effect":1,"amount":4,"after":BOOST,"time":5},true)
	p.upgrades=[armor,damage]
	p.next_id=PLATE+1
	return p

func test_records() -> void:
	var p := sample()
	check(Model.validate(p)==p,"schema 3 validation")
	var legacy := Model.fresh()
	legacy.schema=2
	legacy.erase("weapons")
	legacy.erase("upgrades")
	for row in legacy.types:
		row.erase("weapon")
		row.erase("air_weapon")
	check(Model.validate(legacy)==Model.fresh(),"v2 projects keep inline combat")
	for bad in [["weapons",0,"minimum",6],["weapons",0,"id",PLATE],["weapons",1,"targets",1],
			["types",1,"weapon",BOOST],["types",0,"air_weapon",true],["types",2,"weapon",GUN+50],
			["upgrades",1,"id",GUN],["upgrades",0,"after",PLATE],["upgrades",1,"after",PLATE],
			["upgrades",1,"target",BOOST],["upgrades",1,"effect",1],["upgrades",1,"researcher",1],
			["upgrades",1,"time_step",-1],["upgrades",0,"levels",1.5],["upgrades",1,"amount",0]]:
		var copy := p.duplicate(true)
		copy[bad[0]][bad[1]][bad[2]]=bad[3]
		check(Model.validate(copy).is_empty(),"reject "+str(bad))
	var m := Scenario.new()
	m.load_data(Example.make(),"Test","test")
	var v2 := m.changes()
	v2.version=2
	v2.objects.erase("weapons")
	v2.objects.erase("upgrades")
	check(m.apply_changes(v2) and m.objects==Catalog.empty(),"v2 patch migration")
	m.objects.weapons=[p.weapons[0]]
	m.objects.next_id=GUN+1
	check(not m.save_as(base+".chk",true),"weapon-only patch prevents raw export")
	var before := m.current()
	var invalid := m.changes()
	invalid.objects.weapons[0].targets=0
	invalid.terrain=[[0,9]]
	check(not m.apply_changes(invalid) and m.current()==before,"invalid patch rolls back every layer")
	check(Catalog.in_use(p,GUN) and Catalog.in_use(p,BOOST),"weapon and tech dependencies")

func run_ticks(sim,count: int) -> void:
	for i in count:
		sim.step()

func test_simulation() -> void:
	var p := sample()
	var sim := Battle.new(p)
	sim.ai_enabled=false
	var lab: Dictionary=sim.actors[0]
	var a: Dictionary=sim.actors[2]
	var b: Dictionary=sim.actors[4]
	var enemy: Dictionary=sim.actors[6]
	check(a.data.ground.damage==18 and a.data.air.damage==11 and b.data.air.damage==18,"independent weapon slots")
	check(a.data.ground.min==32 and a.data.ground.delay==19 and a.data.ground.radii==[0,32,64],"compiled weapon fields")
	check(not sim.research(0,PLATE,0) and sim.last_error.contains("Coils"),"chained prerequisite")
	check(not sim.research(0,BOOST,0) and sim.credits[0]==90,"unaffordable research")
	sim.gas[0]=100
	sim.credits[0]=300
	check(not sim.research(0,BOOST,1) and not sim.research(0,BOOST,2),"wrong owner or site")
	check(sim.produce(0,1,0) and not sim.research(0,BOOST,0) and sim.cancel(0),"training blocks research")
	check(sim.research(0,BOOST,0) and not sim.produce(0,1,0),"research blocks training")
	var other := sim.spawn(0,0,sim.cell(Vector2i(2,10)))
	check(not sim.research(0,BOOST,other) and sim.gas[0]==97 and sim.credits[0]==288,"prevent duplicate research")
	run_ticks(sim,3)
	check(sim.cancel(0) and sim.gas[0]==100 and sim.credits[0]==300 and sim.level(0,BOOST)==0,"refund interrupted upgrade")
	check(sim.research(0,BOOST,other),"start on alternate site")
	sim.remove_actor(sim.actors[other])
	check(sim.research(0,BOOST,0) and sim.gas[0]==94,"destroyed site releases lock without refund")
	run_ticks(sim,5)
	check(a.data.ground.damage==18 and lab.research.left==1,"no early effect")
	run_ticks(sim,1)
	check(a.data.ground.damage==20 and a.data.air.damage==11 and b.data.air.damage==20,"shared weapon effect")
	check(enemy.data.ground.damage==18 and sim.types[1].ground.damage==18 and p==sample(),"opponent and project unchanged")
	check(sim.level(0,BOOST)==1 and not sim.research(0,PLATE,0),"wait for maximum prerequisite level")
	var q := sim.research_quote(0,BOOST)
	check(q.cost==27 and q.gas==7 and q.time==30 and q.level==2,"per-level price and time")
	check(sim.research(0,BOOST),"automatic lab selection")
	run_ticks(sim,30)
	check(not sim.research(0,BOOST) and sim.level(0,BOOST)==2 and a.data.ground.damage==22,"max level")
	check(sim.research(0,PLATE,0),"prerequisite satisfied")
	run_ticks(sim,5)
	check(a.data.armor==4 and b.data.armor==0 and enemy.data.armor==0,"unit-specific armor")
	var recruit: Dictionary=sim.actors[sim.spawn(1,0,sim.start)]
	check(recruit.data.armor==4 and recruit.data.ground.damage==22,"new recruits inherit completed research")
	var foe: Dictionary=sim.actors[sim.spawn(1,1,sim.cell(Vector2i(10,12)))]
	var neighbor: Dictionary=sim.actors[sim.spawn(1,1,sim.cell(Vector2i(11,12)))]
	sim.shoot(a,foe,a.data.ground)
	check(foe.hp<70*256 and neighbor.hp<70*256 and a.hp==70*256,"upgraded splash damages enemies")
	for effect in [2,3,4,5]:
		var d := p.duplicate(true)
		d.upgrades[1].target=1
		d.upgrades[1].effect=effect
		var match_state := Battle.new(d)
		match_state.gas[0]=10
		check(match_state.research(0,BOOST,0),"begin effect "+str(effect))
		run_ticks(match_state,6)
		var t: Dictionary=match_state.actors[2].data
		check({2:t.ground.range==256,3:t.speed==7,4:t.sight==9,5:t.air.delay==10}[effect],"apply effect "+str(effect))

func choose(dialog,key: String,id: int) -> void:
	var option: OptionButton=dialog.inputs[key]
	for i in option.item_count:
		if option.get_item_metadata(i)==id:
			option.select(i)
			option.item_selected.emit(i)
			return
	check(false,"missing option "+key+" "+str(id))

func run() -> void:
	test_records()
	test_simulation()
	var editor=load("res://studio.tscn").instantiate()
	var player=load("res://player.tscn").instantiate()
	root.add_child(editor)
	root.add_child(player)
	await process_frame
	var key := InputEventKey.new()
	key.pressed=true
	key.keycode=KEY_F6
	editor._unhandled_key_input(key)
	var dialog=editor.object_dialog
	await process_frame
	check(dialog.visible and dialog.tabs.size()==5 and dialog.selected.id==1,"F6 opens selected unit")
	check(dialog.size.x<=1280 and dialog.size.y<=760 and dialog.details.size.x<=dialog.scroll.size.x,"editor fits viewport")
	dialog.search.text="Rover"
	dialog.filter_rows("Rover")
	check(dialog.entries.size()==1 and dialog.selected.id==1,"filter by name")
	dialog.context_action()
	check(dialog.page==2 and dialog.draft.types[1].weapon==GUN and dialog.selected.damage==9,"extract attack")
	dialog.inputs.damage.value=17
	check(dialog.preview.text.contains("17 damage"),"live damage preview")
	dialog.inputs.name.text="Ripple"
	dialog.remove_object()
	check(dialog.draft.weapons.size()==1,"protect assigned weapon")
	dialog.tech_button.pressed.emit()
	check(dialog.page==3 and dialog.selected.target==GUN,"create upgrade from weapon")
	dialog.preview_level.value=3
	check(dialog.preview.text.contains("70 minerals") and dialog.preview.text.contains("+6 damage"),"level cost preview")
	dialog.inputs.name.text="Focus"
	dialog.inputs.time.value=8
	dialog.inputs.amount.value=5
	dialog.switch_page(1)
	check(dialog.selected.id==0 and dialog.inputs.has("capacity"),"building fields")
	choose(dialog,"weapon",GUN)
	dialog.switch_page(0)
	dialog.select_row(2)
	choose(dialog,"weapon",GUN)
	dialog.switch_page(2)
	dialog.duplicate_object()
	check(dialog.selected.id==BOOST and dialog.selected.damage==17,"duplicate weapon")
	dialog.remove_object()
	dialog.apply_draft()
	check(editor.project.upgrades[0].name=="Focus" and editor.project.weapons[0].name=="Ripple","commit all tabs")
	check(not editor.fields.damage.editable and editor.fields.damage.value==17,"linked sidebar follows weapon")
	editor.history(false)
	check(editor.project.weapons.is_empty() and editor.project.upgrades.is_empty(),"undo whole draft")
	editor.history(true)
	editor.edit_objects()
	dialog.switch_page(2)
	dialog.inputs.damage.value=3
	dialog.revert_object()
	check(dialog.inputs.damage.value==17,"revert selected object")
	dialog.switch_page(3)
	dialog.duplicate_object()
	check(dialog.draft.upgrades.size()==2 and dialog.selected.target==GUN,"duplicate upgrade")
	dialog.hide()
	check(editor.project.upgrades.size()==1,"cancel discards edits")
	var path := base+".lorewars"
	editor.save_project(path)
	check(Model.read_project(path)==editor.project,"v3 project round trip")
	editor.toggle_test()
	player.load_file(path)
	for app in [editor,player]:
		var sim=app.sim
		var view=app.battlefield
		view.paused=true
		sim.selected=[0]
		check(view.actions().any(func(a):return a[1]=="research" and a[2]==AIR),"research command")
		view.action("research",AIR)
		run_ticks(sim,8)
		check(sim.actors[0].data.ground.damage==22 and sim.actors[4].data.air.damage==22,"research via UI")
	check(editor.sim.actors==player.sim.actors and editor.sim.levels==player.sim.levels,"identical project effects")
	editor.battlefield.restart()
	check(editor.sim.levels.is_empty() and editor.sim.actors[2].data.ground.damage==17,"restart clears research")
	DirAccess.remove_absolute(path)
	editor.toggle_test()
	player.battlefield.leave()
	editor._demo_chk()
	editor.edit_objects()
	dialog.switch_page(0)
	check(dialog.selected.id<0 and not dialog.inputs.hp.editable,"read-only scenario templates")
	dialog.duplicate_object()
	dialog.inputs.name.text="Watch"
	dialog.extra_button.pressed.emit()
	dialog.tech_button.pressed.emit()
	dialog.inputs.cost.value=5
	dialog.inputs.time.value=4
	dialog.apply_draft()
	check(editor.map.objects.upgrades.size()==1 and editor.map.objects.weapons.size()==1,"scenario edit")
	editor.place_overlay(Vector2i(9,8),false)
	var patch := base+".lwpatch"
	check(editor.map.save_as(patch,false),"save patch")
	player._demo_chk()
	player._load_patch(patch)
	editor.toggle_test()
	for app in [editor,player]:
		var sim=app.sim
		var view=app.battlefield
		view.paused=true
		var id: int=sim.spawn(106,sim.player,sim.cell(Vector2i(12,13)))
		view.master=true
		check(view.actions().any(func(a):return a[1]=="research" and a[2]==BOOST),"master research from native building")
		view.action("research",BOOST)
		run_ticks(sim,4)
		check(sim.level(sim.player,BOOST)==1 and sim.actors[id].research.is_empty(),"scenario upgrade")
	check(editor.sim.actors==player.sim.actors and editor.map.encode()==editor.map.source,"patch effects and source immunity")
	DirAccess.remove_absolute(patch)
	editor.queue_free()
	player.queue_free()
	await process_frame
	print("Object Editor: ",checks," checks, ",failures," failed. Native RTSScenario = ",ClassDB.class_exists("RTSScenario"))
	quit(1 if failures else 0)
