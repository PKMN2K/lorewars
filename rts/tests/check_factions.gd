# SPDX-License-Identifier: MIT
# Pass Highwater.lorewars after -- to exercise both desktop entry points.
extends SceneTree
const Battle := preload("res://match.gd")
const Catalog := preload("res://catalog.gd")
const Model := preload("res://model.gd")
const MapData := preload("res://scenario.gd")
const Fixture := preload("res://example.gd")
const Factions := preload("res://faction_defs.gd")
const Kit := preload("res://faction_kit.gd")
const Sprites := preload("res://sprites.gd")
const Skills := preload("res://ability_defs.gd")
const SKY := 65547
const IRON := 65554
const BASE := 65548
const HAND := 65549
const PIKE := 65550
const FORGE := 65551
const TANK := 65552
const STEEL := 65553
const DECK := 65536
const SHIP := 65537
const COILS := 65539
var checks := 0
var errors := 0

func check(ok: bool,message: String) -> void:
	checks+=1
	if not ok:
		errors+=1
		push_error(message)

func _initialize() -> void:
	call_deferred("run")

func key(code: Key) -> InputEventKey:
	var e := InputEventKey.new()
	e.keycode=code
	e.pressed=true
	return e

func actor(sim,team: int,kind: int) -> Dictionary:
	for a in sim.actors:
		if a.team==team and a.type==kind and a.hp>0:
			return a
	return {}

func count_units(sim,team: int,kind: int) -> int:
	return sim.actors.filter(func(a): return a.team==team and a.type==kind and a.hp>0).size()

func editor_flow(editor) -> void:
	var before: Dictionary=editor.project.duplicate(true)
	editor._unhandled_key_input(key(KEY_F10))
	var d=editor.faction_dialog
	check(d.visible and d.list.item_count==0,"F10 opens empty editor")
	d.create_race(true)
	var first: int=d.selected.id
	check(d.draft.types.size()==9 and d.draft.upgrades.size()==1,"starter set")
	check(d.draft.assignments==[first,-1] and d.draft.schema==6,"first assignment")
	d.name_field.text="Bastion"
	d.name_field.text_changed.emit("Bastion")
	d.inputs.minerals.value=350
	d.inputs.gas.value=90
	d.inputs.workers.value=4
	check(d.selected.name=="Bastion" and d.selected.workers==4,"rename and starting workers")
	d.duplicate_race()
	var second: int=d.selected.id
	check(first!=second and d.list.item_count==2,"duplicate with fresh ID")
	d.switch_page(1)
	d.rows[65538].count.value=3
	check(d.draft.factions[0].members[2][1]==2 and d.selected.members[2][1]==3,"independent starting squad")
	d.rows[1].check.button_pressed=true
	check(d.rows[1].count.editable,"add member")
	d.rows[1].gate.select(1)
	d.rows[1].gate.item_selected.emit(1)
	check(Factions.member(d.selected,1)[2]==65541,"assign research requirement")
	d.switch_page(2)
	d.rows[65541].check.button_pressed=false
	d.apply_draft()
	check(d.visible and editor.project==before and "needs" in d.status.text,"reject missing technology transactionally")
	d.rows[65541].check.button_pressed=true
	d.switch_page(3)
	d.picker.boxes[1].select(2)
	d.picker.boxes[1].item_selected.emit(2)
	check(d.draft.assignments==[first,second],"save lineup")
	for i in 4:
		d.switch_page(i)
		await process_frame
		check(d.details.get_combined_minimum_size().x<=d.scroll.size.x and d.size.y<=760,"tab fits desktop")
	d.apply_draft()
	check(not d.visible and editor.project.assignments==[first,second] and editor.undo.size()==1,"one undo step")
	var created: Dictionary=editor.project.duplicate(true)
	editor.history(false)
	check(editor.project==before,"undo")
	editor.history(true)
	check(editor.project==created,"redo")
	editor.edit_objects()
	var objects=editor.object_dialog
	objects.switch_page(3)
	objects.remove_object()
	check(objects.draft.upgrades.size()==1 and "F10" in objects.status.text,"F6 protects research link")
	objects.hide()
	editor.edit_factions()
	d.remove_race()
	check(d.draft.assignments==[-1,second],"clear deleted assignment")
	d.remove_race()
	check(d.draft.schema==3 and not d.draft.has("assignments") and d.draft.types.size()==9,"remove last race keeps F6 objects")
	d.hide()
	check(editor.project==created,"cancel draft")
	editor.history(false)
	editor.edit_factions()
	d.create_race(false)
	d.set_role(1,"worker")
	check(d.selected.worker==1 and d.selected.members.size()==4,"choose a worker")
	d.switch_page(1)
	d.rows[2].count.value=12
	d.apply_draft()
	check(d.visible and "supply" in d.status.text,"visible starting supply error")
	d.rows[2].count.value=1
	d.apply_draft()
	check(editor.project.schema==6 and editor.project.types.size()==4,"reuse F6 definitions")
	editor.history(false)
	editor.dirty=false

func files(p: Dictionary) -> void:
	check(Model.validate(p)==p and p.schema==6 and p.assignments==[SKY,IRON],"Highwater round trip")
	var path := OS.get_user_data_dir().path_join("race-"+str(Time.get_ticks_usec())+".lorewars")
	check(Model.write_project(path,p) and Model.read_project(path)==p,"disk round trip")
	var cases := [
		func(d): d.schema=5,
		func(d): d.erase("assignments"),
		func(d): d.assignments=[SKY],
		func(d): d.assignments[0]=0,
		func(d): d.factions[0].id=DECK,
		func(d): d.factions[0].name="IRONBOUND",
		func(d): d.factions[0].members.append([1,0,-1]),
		func(d): d.factions[0].members.append([77777,0,-1]),
		func(d): d.factions[0].members[2][1]=1,
		func(d): d.factions[0].members[1][1]=2.5,
		func(d): d.factions[0].members[2][2]=COILS,
		func(d): d.factions[0].members[1][2]=STEEL,
		func(d): d.factions[0].research.append(COILS),
		func(d): d.factions[0].research.erase(COILS),
		func(d): d.factions[0].minerals=-1,
		func(d): d.factions[0].gas=100000,
		func(d): d.factions[0].workers=0,
		func(d): d.factions[0].worker=SHIP,
		func(d): d.factions[0].hq=1,
		func(d): d.factions[1].members.pop_front(),
		func(d): d.factions[1].research.append(COILS),
		func(d): d.abilities[2].unlock=COILS]
	for i in cases.size():
		var bad := p.duplicate(true)
		cases[i].call(bad)
		check(Model.validate(bad).is_empty(),"invalid graph case "+str(i))
		if i==10:
			check(not Model.write_project(path,bad) and Model.read_project(path)==p,"failed write preserves old file")
	DirAccess.remove_absolute(path)
	var basic := Model.fresh(false)
	var f := Kit.add(basic,"Hill")
	check(Model.validate(basic)==basic and basic.schema==6,"race without sprites or abilities")
	Skills.prepare(basic)
	Skills.clean(basic)
	Sprites.assign(basic,Sprites.empty())
	check(basic.schema==6 and Model.validate(basic)==basic,"optional data cleanup")
	var original := basic.duplicate(true)
	var sim := Battle.new(basic,null,null,1,[f.id,f.id])
	check(sim.profiles.size()==2 and basic==original and sim.actors[0].type==f.hq,"temporary picks")
	check(Battle.new(basic).actors[0].type==0,"map defaults")
	for i in basic.tiles.size():
		if i not in [14*Model.W+4,7*Model.W+27]:
			basic.tiles[i]=1
	check(not Battle.new(basic,null,null,1,[f.id,-1]).start_error.is_empty(),"crowded start blocked")

func scenario_flow(editor) -> void:
	editor._demo_chk()
	var m=editor.map
	var raw: PackedByteArray=m.encode()
	editor.edit_factions()
	var d=editor.faction_dialog
	d.create_race(true)
	var f: Dictionary=d.selected
	d.switch_page(3)
	check(d.picker.choices.size()==8 and d.picker.choices[0]==-1,"scenario owner picker")
	d.picker.choose(1,0)
	d.apply_draft()
	var patch: Dictionary=m.changes()
	check(patch.version==8 and m.apply_changes(JSON.parse_string(JSON.stringify(patch))),"v8 patch round trip")
	check(m.encode()==raw and Catalog.has_content(m.objects),"native bytes preserved")
	editor.toggle_test()
	editor.play_lineup()
	check(editor.sim==null and editor.lineup.visible and "start location" in editor.lineup_note.text,"missing scenario anchor explained")
	editor.lineup.hide()
	m.objects.units.append([f.hq,0,5,12])
	var saved: Dictionary=m.current()
	patch=m.changes()
	patch.objects.assignments[0]=1234
	check(not m.apply_changes(patch) and m.current()==saved,"bad lineup is atomic")
	patch=m.changes()
	patch.version=7
	check(not m.apply_changes(patch) and m.current()==saved,"reject downgraded patch")
	editor.toggle_test()
	editor.play_lineup()
	check(editor.sim!=null and count_units(editor.sim,0,f.hq)==1 and count_units(editor.sim,0,f.worker)==3,"placed HQ start")
	check(editor.sim.owns(0,0) and editor.sim.start==5+12*m.width,"native placement kept and custom camera")
	editor.toggle_test()
	m.objects.units.clear()
	m.units.append([144,400,214,0])
	patch=m.changes()
	check(patch.added.size()==1 and m.apply_changes(patch),"v8 native addition")
	var sim := Battle.new({},m)
	check(sim.start_error=="" and sim.owns(0,f.hq),"scenario start marker")
	editor.dirty=false

func exercise(view) -> void:
	view.paused=true
	var s=view.sim
	s.ai_enabled=false
	var base := actor(s,0,BASE)
	var hand := actor(s,0,HAND)
	var guard := actor(s,0,PIKE)
	check(s.profiles[0].name=="Ironbound" and s.profiles[1].name=="Skyguard","lineup applied")
	check(base.data.depot and hand.data.worker and not s.types[HAND].worker,"team-local worker and HQ")
	check(s.credits[0]==240 and s.used[0]==10 and s.capacity[0]==28 and s.gas[0]==0,"starting resources and supply")
	check(count_units(s,0,HAND)==3 and count_units(s,0,PIKE)==2 and s.selected.size()==2,"starting troops")
	check(s.trainable(base)==[PIKE,HAND] and s.buildable(hand)==[FORGE,109,110],"production menus")
	check(s.trainable(actor(s,1,0))==[1,7] and DECK in s.buildable(actor(s,1,7)),"opponent menus")
	view.master=true
	var ids: Array=view.actions().map(func(a): return a[2])
	check(PIKE in ids and FORGE in ids and 1 not in ids and DECK not in ids,"master menu")
	view.master=false
	check(not s.produce(0,1,base.id) and not s.research(0,COILS) and not s.build(hand.id,DECK,hand.cell+1) and s.credits[0]==240,"forbidden orders free")
	view._input(key(KEY_Q))
	check(base.queue[0].kind==PIKE and s.credits[0]==200,"Q uses race HQ")
	check(s.cancel(base.id) and s.credits[0]==240,"cancel refund")
	check(s.cast(guard.id,65544) and s.speed_of(guard)==guard.data.speed+3,"starter ability")
	var site: int=base.cell+3
	check(s.build(hand.id,FORGE,site),"custom worker dispatched")
	for i in 200: s.step()
	var lab := actor(s,0,FORGE)
	check(not lab.is_empty() and lab.left==0 and s.credits[0]>180,"custom construction and income")
	check(s.research_menu(lab)==[STEEL] and s.trainable(lab)==[TANK],"tech menu")
	var balance: int=s.credits[0]
	check(not s.produce(0,TANK,lab.id) and "Tempering" in s.last_error and s.credits[0]==balance,"research lock")
	check(s.research(0,STEEL,lab.id),"start research")
	for i in 72: s.step()
	check(s.level(0,STEEL)==1 and s.level(1,STEEL)==0 and guard.data.ground.damage==15,"team-local research")
	check(s.produce(0,TANK,lab.id),"unlock troop")
	for i in 120: s.step()
	check(s.owns(0,TANK) and s.owns(0,HAND),"unlocked troop spawned")

func opponent(p: Dictionary) -> void:
	for picks in [[SKY,IRON],[IRON,SKY]]:
		var s := Battle.new(p,null,null,1,picks)
		var iron: bool=picks[1]==IRON
		for i in 1056:
			s.step()
		check(s.owns(1,FORGE if iron else DECK) and s.level(1,STEEL if iron else COILS)>0,"computer builds and researches")
		check(s.owns(1,TANK if iron else SHIP),"computer trains advanced unit")
	var mirror := Battle.new(p,null,null,1,[IRON,IRON])
	check(mirror.profiles[0]==mirror.profiles[1] and mirror.research(0,STEEL)==false,"mirror starts without a lab")
	var lab := mirror.spawn(FORGE,0,mirror.start+4)
	mirror.research(0,STEEL,lab)
	mirror.actors[lab].research.left=1
	mirror.research_tick(mirror.actors[lab])
	check(actor(mirror,0,PIKE).data.ground.damage==15 and actor(mirror,1,PIKE).data.ground.damage==12,"mirror research isolation")

func run() -> void:
	var editor=load("res://studio.tscn").instantiate()
	root.add_child(editor)
	await process_frame
	await editor_flow(editor)
	scenario_flow(editor)
	var player=load("res://player.tscn").instantiate()
	root.add_child(player)
	editor.load_file(OS.get_cmdline_user_args()[0])
	await process_frame
	if not editor.project.has("factions") or not player.lineup.visible:
		push_error("Highwater failed to open")
		quit(1)
		return
	var p: Dictionary=editor.project.duplicate(true)
	files(p)
	opponent(p)
	for app in [player,editor]:
		if app==editor:
			editor.toggle_test()
		check(app.lineup.visible and app.match_picker.choices==[SKY,IRON] and app.sim==null,"default lineup")
		app.match_picker.choose(2,0)
		app.match_picker.choose(1,1)
		app.play_lineup()
		check(app.project==p and not app.lineup.visible,"match leaves document immutable")
		exercise(app.battlefield)
	await process_frame
	check(editor.sim.actors==player.sim.actors and editor.sim.credits==player.sim.credits,"editor and player parity")
	for app in [editor,player]:
		app.battlefield.restart()
		check(app.sim.races[0]==IRON and not app.sim.owns(0,FORGE) and app.sim.credits[0]==240,"restart keeps chosen lineup")
		app.toggle_test()
		app.toggle_test()
		check(app.match_picker.choices==[SKY,IRON],"new match restores saved defaults")
		app.lineup.hide()
		app.queue_free()
	await process_frame
	print("Custom races ",checks," checks, ",errors," failed. Native RTSScenario = ",ClassDB.class_exists("RTSScenario"))
	quit(1 if errors else 0)
