# SPDX-License-Identifier: MIT
extends SceneTree
const Battle := preload("res://match.gd")
const Model := preload("res://model.gd")
const Catalog := preload("res://catalog.gd")
const Scenario := preload("res://scenario.gd")
const Example := preload("res://example.gd")
const PAD := Catalog.FIRST
const WING := PAD+1
var checks := 0
var failures := 0
var base := OS.get_user_data_dir().path_join("objects-"+str(Time.get_ticks_usec()))

func check(ok: bool,what: String) -> void:
	checks+=1
	if not ok:
		failures+=1
		push_error(what)

func _initialize() -> void:
	call_deferred("run")

func sample() -> Dictionary:
	var p := Model.fresh()
	p.name="Crosswind"
	p.tiles[14*Model.W+8]=5
	p.tiles[7*Model.W+23]=5
	var pad := Catalog.definition(PAD,2,false)
	pad.merge({"name":"Flight Deck","capacity":4,"cost":40,"time":32,"hp":440},true)
	var wing := Catalog.definition(WING,1,false)
	wing.merge({"name":"Kestrel","hp":95,"shield":15,"producer":PAD,"targets":2,"damage":12,
		"hits":2,"cost":30,"time":24,"speed":7,"body":1},true)
	p.types.append_array([pad,wing])
	p.next_id=WING+1
	p.units.append_array([[PAD,0,5,11],[PAD,1,26,10],[WING,0,8,10],[WING,1,23,11]])
	return p

func schemas() -> void:
	var old := Model.fresh()
	old.schema=1
	old.erase("next_id")
	for t in old.types:
		for key in t.keys():
			if key not in Model.KEYS and key!="name":
				t.erase(key)
	check(Model.validate(JSON.parse_string(JSON.stringify(old)))==Model.fresh(),"legacy migration")
	old.types[2].erase("damage")
	check(Model.validate(old).is_empty(),"incomplete legacy row")
	var p := sample()
	check(Model.validate(p)==p,"current schema")
	p.types.reverse()
	check(Model.validate(p)==p and Battle.new(p).types[WING].flying,"stable IDs independent of order")
	for item in [["id",7],["id",PAD],["id",WING+1],["hp",2.5],["speed",0],["role",3],
			["time",0],["requires",123],["producer",1],["producer",false],["targets",4]]:
		var bad := p.duplicate(true)
		bad.types[0][item[0]]=item[1]
		check(Model.validate(bad).is_empty(),"invalid field "+str(item))
	var cyclic := p.duplicate(true)
	cyclic.types[1].requires=0
	Catalog.find(cyclic.types,0).requires=PAD
	check(Model.validate(cyclic).is_empty(),"cycle")
	var missing := p.duplicate(true)
	missing.types.remove_at(1)
	check(Model.validate(missing).is_empty(),"dangling ID")
	check(not Model.paint(p,Vector2i.ZERO,5+WING+1,0),"unknown brush")
	check(Model.paint(p,Vector2i.ZERO,1,0) and Model.paint(p,Vector2i.ZERO,5+WING,0),"custom flight")
	p.types[0].role=0
	check(Model.validate(p).is_empty(),"cannot convert over blocked terrain")
	var many := Model.fresh(false)
	for i in 1800:
		many.types.append(Catalog.definition(many.next_id,0,false))
		many.next_id+=1
	var path := base+".lorewars"
	check(Model.write_project(path,many) and Model.read_project(path)==many,"large project round trip")
	var b := Battle.new(many)
	check(b.trainable(b.actors[0]).size()==1804 and b.produce(0,many.next_id-1),"last type trainable")
	DirAccess.remove_absolute(path)
	var field := Battle.new(Model.fresh(false))
	var ground := PackedInt32Array()
	ground.resize(129*128)
	field.actors.clear()
	field.init_grid(129,128,ground)
	for i in 16385:
		field.spawn(1,0,i)
	check(field.ground[16384]==16384,"actors grow beyond the old session ceiling")

func simulation() -> void:
	var p := sample()
	p.units=Model.fresh(false).units
	var wing := Catalog.find(p.types,WING)
	wing.requires=PAD
	wing.gas=4
	var b := Battle.new(p)
	b.ai_enabled=false
	var worker: int=b.actors.filter(func(a):return a.team==0 and a.data.worker)[0].id
	check(PAD in b.buildable(b.actors[worker]),"custom building menu")
	check(not b.produce(0,WING) and b.last_error.contains("Flight Deck"),"prerequisite")
	var at := b.cell(Vector2i(5,11))
	check(b.build(worker,PAD,at) and b.credits[0]==50,"reserve construction")
	for n in 150:
		b.step()
	check(b.owns(0,PAD) and b.capacity[0]==28,"completed structure supplies team")
	var deck: int=b.ground[at]
	if deck<0:
		return
	check(b.trainable(b.actors[deck])==[WING],"custom producer")
	check(not b.produce(0,WING,deck) and b.credits[0]==50,"gas check")
	b.gas[0]=4
	check(b.produce(0,WING,deck) and b.used[0]==4 and b.gas[0]==0 and b.credits[0]==20,"pay and reserve supply")
	check(b.cancel(deck) and b.used[0]==2 and b.gas[0]==4 and b.credits[0]==50,"queue refund")
	check(b.produce(0,WING,deck),"requeue")
	for n in 24:
		b.step()
	var a: Dictionary=b.actors.back()
	check(a.type==WING and a.shield==15*256 and b.sky[a.cell]==a.id,"custom aircraft completion")
	var foe: Dictionary=b.actors[b.spawn(WING,1,b.cell(Vector2i(7,11)))]
	check(b.can_target(a,foe) and not b.can_target(a,b.actors[1]),"air-only targeting")
	b.shoot(a,foe,a.data.air)
	check(foe.hp==86*256 and foe.shield==0,"two-hit shield absorption")
	b.remove_actor(b.actors[0])
	b.step()
	check(b.winner==-1,"custom building keeps team alive")
	b.remove_actor(b.actors[deck])
	b.step()
	check(b.winner==1,"defeat after last building")
	var gas_map := Model.fresh(false)
	check(Model.paint(gas_map,Vector2i(8,14),Model.GAS_BRUSH,0),"gas brush")
	var refinery := Battle.new(gas_map)
	refinery.ai_enabled=false
	refinery.credits[0]=100
	refinery.types[110].time=12
	var gas_site := refinery.cell(Vector2i(8,14))
	var builder := refinery.nearest_builder(0,110,gas_site)
	check(refinery.build(builder,110,gas_site),"reserve a project gas well")
	for n in 100:
		refinery.step()
	refinery.selected=[builder]
	refinery.command(gas_site)
	for n in 180:
		refinery.step()
	check(refinery.gas[0]>=8,"supply custom gas costs in a project")
	var other := Battle.new(Model.fresh(false))
	check(not other.types.has(WING) and PAD not in other.buildable(other.actors[2]),"per-match definitions")

func patches() -> void:
	var m := Scenario.new()
	var data := Example.make()
	m.load_data(data,"Test","test")
	var v1 := m.changes()
	v1.erase("objects")
	v1.version=1
	check(m.apply_changes(v1),"v1 patch")
	var t := Catalog.definition(WING,1,true)
	m.objects={"weapons":[],"upgrades":[],"next_id":WING+1,"types":[t],"units":[[WING,0,1,2]]}
	var saved := m.current()
	var patch := m.changes()
	check(m.apply_changes(JSON.parse_string(JSON.stringify(patch))) and m.current()==saved,"current patch")
	check(m.encode()==data and not m.save_as(base+".chk",true),"raw export protection")
	m.game_sections.PUNI=PackedByteArray()
	m.game_sections.PUNI.resize(5700)
	var b := Battle.new({},m)
	check(b.qualified(0,WING) and not b.qualified(0,0),"native permissions stay in bounds")
	check(WING in b.trainable({"type":106}),"native producer extension")
	patch.objects.units[0][1]=8
	check(not m.apply_changes(patch) and m.current()==saved,"atomic invalid owner rejection")
	patch=m.changes()
	patch.objects.types[0].id=65535
	check(not m.apply_changes(patch) and m.current()==saved,"reserved CHK range")
	check(m.apply_changes(v1) and m.objects==Catalog.empty(),"reset overlay on older patch")

func run() -> void:
	schemas()
	simulation()
	patches()
	var editor=load("res://studio.tscn").instantiate()
	var player=load("res://player.tscn").instantiate()
	root.add_child(editor)
	root.add_child(player)
	await process_frame
	editor.edit_objects()
	var dialog=editor.object_dialog
	await process_frame
	dialog.add_object(2)
	dialog.inputs.name.text="Platform"
	dialog.add_object(1)
	dialog.inputs.name.text="Courier"
	dialog.inputs.hp.value=101
	dialog.inputs.producer.select(2)
	dialog.apply_draft()
	check(editor.kind==WING and editor.project.types.size()==6 and editor.brush==5+WING,"apply and select")
	check(editor.object_index[PAD].hp==300 and editor.object_index[PAD].supply==0,"building keeps its own stats")
	check(editor.object_index[WING].producer==PAD and editor.object_index[WING].hp==101,"dialog fields")
	editor.history(false)
	check(editor.project.types.size()==4 and editor.kind==0,"undo and reset brush")
	editor.history(true)
	check(editor.project.types.size()==6,"redo")
	editor.edit_objects()
	dialog.select_row(4)
	dialog.remove_object()
	check(dialog.draft.types.size()==6,"cannot remove producer")
	dialog.select_row(5)
	dialog.duplicate_object()
	dialog.remove_object()
	dialog.add_object(0)
	check(dialog.draft.types.back().id==WING+2,"deleted IDs not recycled")
	dialog.hide()
	check(editor.project.types.size()==6,"cancel discards edits")
	var path := base+".lorewars"
	editor.reset_project(sample(),"")
	editor.save_project(path)
	player.load_file(path)
	editor.toggle_test()
	player.battlefield.paused=true
	editor.battlefield.paused=true
	await process_frame
	for view in [editor,player]:
		var sim=view.sim
		var second: int=sim.spawn(PAD,0,sim.cell(Vector2i(2,11)))
		sim.selected=[second]
		view.battlefield.action("train",WING)
		check(sim.actors[second].queue.size()==1 and sim.cancel(second),"queue at the selected factory")
		view.battlefield.master=true
		check(view.battlefield.actions().any(func(option):return option[2]==WING),"master build")
		check(view.sim.produce(0,WING),"produce from loaded project")
		for n in 96:
			view.sim.step()
	check(player.sim.actors==editor.sim.actors and player.sim.types==editor.sim.types,"shared project simulation")
	DirAccess.remove_absolute(path)
	editor.toggle_test()
	player.battlefield.leave()
	editor._demo_chk()
	editor._map_mode("Units")
	editor.edit_objects()
	dialog.add_object(0)
	dialog.owner_box.select(1)
	dialog.apply_draft()
	editor.place_overlay(Vector2i(8,8),false)
	check(editor.map.objects.units==[[PAD,1,8,8]],"place overlay")
	editor.place_overlay(Vector2i(8,8),true)
	check(editor.map.objects.units.is_empty(),"erase overlay")
	editor.history(false)
	var patch := base+".lwpatch"
	check(editor.map.save_as(patch,false),"save overlay")
	player._demo_chk()
	player._load_patch(patch)
	editor.toggle_test()
	player.battlefield.paused=true
	editor.battlefield.paused=true
	await process_frame
	check(editor.sim.actors==player.sim.actors and player.sim.actors.back().type==PAD,"standalone patch parity")
	DirAccess.remove_absolute(patch)
	editor.queue_free()
	player.queue_free()
	await process_frame
	print("Objects: ",checks," checks, ",failures," failed. Native RTSScenario = ",ClassDB.class_exists("RTSScenario"))
	quit(1 if failures else 0)
