# SPDX-License-Identifier: MIT
# Pass the path to Stormwatch.lorewars after --.
extends SceneTree

const Battle := preload("res://match.gd")
const Model := preload("res://model.gd")
const Catalog := preload("res://catalog.gd")
const Skills := preload("res://ability_defs.gd")
const Scenario := preload("res://scenario.gd")
const Example := preload("res://example.gd")
const Sprites := preload("res://sprites.gd")
const BOLT := 65542
const FIELD := 65543
const BOOST := 65544
const STORM := 65545
var checks := 0
var errors := 0

func check(ok: bool,what: String) -> void:
	checks+=1
	if not ok:
		errors+=1
		push_error(what)

func _initialize() -> void:
	call_deferred("run")

func key(code: Key) -> InputEventKey:
	var e := InputEventKey.new()
	e.keycode=code
	e.pressed=true
	return e

func author(editor) -> void:
	var original: Dictionary=editor.project.duplicate(true)
	editor._unhandled_key_input(key(KEY_F9))
	var d=editor.object_dialog
	check(d.visible and d.page==4 and d.selected.is_empty(),"open empty library")
	d.add_ability(3)
	d.remove_object()
	check(d.draft.schema==3 and not d.draft.has("abilities"),"remove final ability")
	d.select_row(1)
	d.create_equipped()
	var spell: int=d.selected.id
	check(d.page==4 and d.draft.types[1].slot_z==spell,"create and equip")
	d.inputs.name.text="Ice spark"
	d.inputs.cooldown.value=60
	d.effects.rows[0].amount.value=32
	d.effects.append_step()
	d.effects.rows[2].delay.value=48
	d.effects.move_step(2,-1)
	check(d.effects.rows[1].delay.value==48 and d.effects.rows[2].duration.editable,"reorder and preserve fields")
	d.effects.remove_step(2)
	d.duplicate_object()
	d.effects.rows[0].amount.value=91
	d.remove_object()
	check(d.selected.id==spell and d.selected.steps[0].amount==32,"independent duplicate")
	d.remove_object()
	check(d.draft.abilities.size()==1,"protect equipped ability")
	d.add_ability(2)
	d.equip(1,2)
	d.equip(0,0)
	d.inputs.energy.value=101
	d.apply_draft()
	check(d.visible and editor.project==original and "energy" in d.status.text,"invalid draft remains editable")
	d.inputs.energy.value=30
	d.apply_draft()
	var p: Dictionary=editor.project
	check(p.schema==5 and p.abilities.size()==2 and p.types[0].slot_z==p.types[1].slot_v,"shared on building and unit")
	check(p.abilities[0].cooldown==60 and p.abilities[0].steps[1].delay==48 and p.abilities[0].name=="Ice spark","effect edits applied")
	editor.history(false)
	check(editor.project==original,"ability undo")
	editor.history(true)
	check(editor.project==p,"ability redo")
	var path := OS.get_user_data_dir().path_join("spell-"+str(Time.get_ticks_usec())+".lorewars")
	check(Model.write_project(path,p) and Model.read_project(path)==p,"round trip without artwork")
	var bad := p.duplicate(true)
	bad.abilities[0].steps[0].op=10
	check(not Model.write_project(path,bad) and Model.read_project(path)==p,"invalid save preserves file")
	DirAccess.remove_absolute(path)
	editor.history(false)

func patches(p: Dictionary) -> void:
	var m := Scenario.new()
	var raw := Example.make()
	m.load_data(raw,"Test","test")
	var slot := Catalog.FIRST
	var doc := Catalog.empty()
	doc.next_id=slot+2
	doc.types.append(Catalog.definition(slot,0,true))
	doc.units=[[slot,0,1,2]]
	Skills.prepare(doc)
	doc.abilities.append(Skills.definition(slot+1,2))
	doc.types[0].slot_v=slot+1
	m.objects=doc
	var saved := m.current()
	var patch := m.changes()
	check(patch.version==7 and m.apply_changes(JSON.parse_string(JSON.stringify(patch))) and m.current()==saved,"v7 overlay round trip")
	check(m.encode()==raw and Catalog.has_content(m.objects),"original CHK remains unchanged")
	var sim := Battle.new({},m)
	var caster: Dictionary=sim.actors.filter(func(a): return a.type==slot)[0]
	check(sim.cast(caster.id,slot+1) and caster.energy==70,"cast from overlay")
	patch.objects.abilities[0].steps.clear()
	check(not m.apply_changes(patch) and m.current()==saved,"invalid patch is atomic")
	patch=m.changes()
	patch.version=6
	check(not m.apply_changes(patch) and m.current()==saved,"reject downgraded patch")

	var clip: Dictionary=Sprites.clip(p.sprites,BOOST,"buff").duplicate()
	clip.object=slot+1
	m.objects.sprites={"sheets":[p.sprites.sheets[3]],"clips":[clip]}
	m.units.append([32,64,7,0])
	var changes := m.changes()
	check(changes.has("added") and changes.version==7 and m.apply_changes(JSON.parse_string(JSON.stringify(changes))),"v7 includes placement and art")
	check(m.objects.sprites.clips[0]==clip and m.units.back()[2]==7,"added rows survive")

func interactions(p: Dictionary) -> void:
	var sim := Battle.new(p)
	var a: Dictionary=sim.actors[2]
	var ship: Dictionary=sim.actors[12]
	var b: Dictionary=sim.actors[14]
	var other: Dictionary=sim.actors[6]
	var power: Dictionary=sim.abilities[BOOST]
	var spell: Dictionary=sim.abilities[BOLT]
	sim.ai_enabled=false
	for unit in sim.actors:
		unit.order="hold"
		unit.wait=999
	a.left=1
	check(not sim.cast(2,BOOST) and a.energy==100,"incomplete caster")
	a.left=0
	a.disabled=true
	check(not sim.cast(2,BOOST) and a.energy==100,"unpowered caster")
	a.disabled=false
	power.cooldown=1
	sim.cast(2,BOOST)
	sim.step()
	sim.cast(2,BOOST)
	check(a.buffs.size()==2 and sim.speed_of(a)==8 and a.energy==40,"same effects refresh")
	var heal: Dictionary=sim.abilities[FIELD]
	heal.steps=[Skills.step(5,2),Skills.step(3,999),Skills.step(4,5),Skills.step(8,3)]
	check(sim.cast(10,FIELD,a.cell) and sim.speed_of(a)==10 and sim.armor_of(a)==2,"other effects stack")
	check(a.energy==100 and a.energy_fraction==0,"restore energy cap")
	var health: int=a.hp
	sim.hit(a,6*256,3)
	check(a.hp==health-4*256,"buffed armor in combat")
	ship.shield=0
	power.steps=[Skills.step(2,999,1)]
	check(sim.cast(ship.id,BOOST) and ship.shield==ship.data.shield*256,"shield cap")
	sim.mark(other,false)
	other.cell=b.cell-1
	sim.mark(other,true)
	sim.reveal()
	spell.projectile=0
	spell.steps=[Skills.step(9,23),Skills.step(7,8)]
	check(sim.cast(a.id,BOLT,other.cell) and other.energy==77 and sim.speed_of(other)==1,"drain and minimum speed")
	var hp: int=other.hp
	sim.shoot(a,other,a.data.ground)
	check(other.hp==hp-17*256,"damage buff on weapon hit")
	for i in 96: sim.step()
	check(sim.speed_of(a)==5 and sim.speed_of(other)==5 and a.buffs.is_empty(),"stack cleanup")
	b.cloak=true
	check(not sim.cast(2,BOLT,b.cell),"cloak without detection")
	b.cloak=false
	var flyer: int=sim.spawn(65537,1,b.cell)
	spell.layer=0
	spell.projectile=12
	spell.steps=[Skills.step(0,100)]
	check(sim.cast(2,BOLT,b.cell) and sim.pending_casts[0].target==b.id and sim.actors[flyer].cell==b.cell,"ground target under aircraft")
	b.team=sim.player
	var before: int=b.hp
	for i in 16: sim.step()
	check(b.hp==before and sim.pending_casts.is_empty(),"ownership changed in flight")

func persistence(p: Dictionary) -> void:
	check(p.schema==5 and Model.validate(p)==p,"schema 5 with artwork")
	for change in [
		func(d): d.types[1].slot_z=12345,
		func(d): d.types[1].slot_x=BOLT,
		func(d): d.types[0].energy_start=101,
		func(d): d.abilities[0].id=d.upgrades[0].id,
		func(d): d.abilities[0].unlock=BOLT,
		func(d): d.abilities[0].steps[0].delay=-1,
		func(d): d.abilities[0].steps[1].duration=0,
		func(d): d.abilities[0].steps.resize(9),
		func(d): d.abilities[3].steps[0].who=0,
		func(d): d.schema=4]:
		var bad := p.duplicate(true)
		change.call(bad)
		check(Model.validate(bad).is_empty(),"invalid definition rejected")
	var plain := p.duplicate(true)
	Sprites.assign(plain,Sprites.empty())
	check(plain.schema==5 and Model.validate(plain)==plain,"remove sprites without losing abilities")
	plain.abilities[0].unlock=65539
	var sim := Battle.new(plain)
	var a: Dictionary=sim.actors[2]
	check(not sim.cast(2,BOLT,sim.actors[14].cell) and "Research" in sim.last_error and a.energy==100,"locked by upgrade")
	sim.credits[0]=999
	check(sim.research(0,65539,10),"research available")
	sim.actors[10].research.left=1
	sim.research_tick(sim.actors[10])
	check(sim.cast(2,BOLT,sim.actors[14].cell),"research unlock")
	sim.remove_actor(sim.actors[14])
	for i in 16: sim.step()
	check(sim.pending_casts.is_empty() and a.energy==82,"despawned target dissipates projectile")

func exercise(view) -> void:
	view.paused=true
	var sim=view.sim
	sim.ai_enabled=false
	for unit in sim.actors:
		unit.wait=999
		unit.order="hold"
	sim.selected.assign([2])
	var a: Dictionary=sim.actors[2]
	var b: Dictionary=sim.actors[14]
	var lab: Dictionary=sim.actors[10]
	var ship: Dictionary=sim.actors[12]
	var hp: int=b.hp
	var spells: Array=view.actions().filter(func(item): return item[1]=="cast")
	check(spells.size()==3 and spells[0][2]==BOLT,"action panel")
	check(view.sprites.get_clip(BOLT,"projectile").count>0,"projectile assigned")
	view._input(key(KEY_Z))
	check(view.mode=="cast" and view.cast_source==2,"Z aims")
	view._input(key(KEY_ESCAPE))
	check(view.mode=="" and a.energy==100,"cancel without payment")
	view.action("cast",BOLT)
	view.send_at(a.cell,false)
	check(view.mode=="cast" and a.energy==100 and a.cooldowns.is_empty(),"wrong team")
	check(not sim.cast(2,BOLT,sim.actors[6].cell) and "visible" in sim.last_error,"fog")
	sim.abilities[BOLT].reach=5
	check(not sim.cast(2,BOLT,b.cell) and "range" in sim.last_error,"range")
	sim.abilities[BOLT].reach=7
	sim.abilities[BOLT].layer=1
	check(not sim.cast(2,BOLT,b.cell) and a.energy==100,"layer")
	sim.abilities[BOLT].layer=2
	view.send_at(b.cell,false)
	check(view.mode=="" and a.energy==80 and sim.remaining(a,BOLT)==48,"accepted cast")
	check(sim.pending_casts.size()==1 and sim.pending_casts[0].impact-sim.tick==16 and b.hp==hp,"travel time")
	check(view.effects.back().clip.state=="cast","cast animation")
	check(not sim.cast(2,BOLT,b.cell) and a.energy==80 and sim.remaining(sim.actors[3],BOLT)==0,"individual cooldown")
	check(not sim.cast(6,BOLT,a.cell) and not sim.cast(2,STORM,b.cell),"ownership and loadout")
	view._input(key(KEY_V))
	check(sim.speed_of(a)==8 and sim.damage_of(a,a.data.ground)==17 and a.energy==50,"self buffs")
	check(sim.speed_of(sim.actors[3])==5 and a.data.speed==5,"no shared buff")
	for i in 15: sim.step()
	check(b.hp==hp and a.energy==52,"travel and fractional regeneration")
	sim.step()
	check(b.hp==hp-24*256 and b.buffs.size()==1 and view.effects.back().clip.state=="impact","on arrival")
	a.hp-=35*256
	check(sim.cast(lab.id,FIELD,a.cell) and a.hp==55*256 and sim.armor_of(a)==3,"building heal and armor")
	check(sim.armor_of(sim.actors[3])==3 and sim.armor_of(b)==0,"friendly area boundary")
	check(sim.cast(ship.id,STORM,b.cell),"point cast")
	for i in 22: sim.step()
	check(b.hp==hp-39*256 and sim.actors[15].hp==hp-15*256 and a.hp==55*256,"point impact")
	for i in 2: sim.step()
	check(a.hp==65*256,"delayed healing")
	for i in 22: sim.step()
	check(b.hp==hp-54*256 and sim.pending_casts.is_empty(),"delayed damage")
	for i in 34: sim.step()
	check(sim.speed_of(a)==5 and sim.damage_of(a,a.data.ground)==9 and sim.armor_of(a)==3 and b.buffs.is_empty(),"independent expiry")
	for i in 16: sim.step()
	check(sim.armor_of(a)==0 and a.energy==68 and sim.remaining(a,BOLT)==0,"armor and cooldown expire")
	a.energy=19
	check(not sim.cast(2,BOLT,b.cell) and a.energy==19 and sim.remaining(a,BOLT)==0,"insufficient energy")
	view.queue_redraw()

func run() -> void:
	var editor=load("res://studio.tscn").instantiate()
	root.add_child(editor)
	await process_frame
	author(editor)
	var player=load("res://player.tscn").instantiate()
	root.add_child(player)
	editor.load_file(OS.get_cmdline_user_args()[0])
	if not editor.project.has("abilities") or player.sim==null:
		push_error("Stormwatch failed to open")
		quit(1)
		return
	patches(editor.project)
	persistence(editor.project)
	interactions(editor.project)
	editor._unhandled_key_input(key(KEY_F9))
	var d=editor.object_dialog
	d.refresh(BOLT)
	d.edit_artwork()
	check(d.art_dialog.state.item_count==5 and d.art_dialog.current.object==BOLT,"ability clips in artwork manager")
	d.art_dialog.hide()
	d.hide()
	editor.toggle_test()
	exercise(editor.battlefield)
	exercise(player.battlefield)
	await process_frame
	check(editor.sim.actors==player.sim.actors and editor.battlefield.effects==player.battlefield.effects,"matching editor and standalone")
	var view=editor.battlefield
	view.sim.actors[2].energy=100
	view._input(key(KEY_Z))
	view.cursor=view.pos_at(view.sim.actors[14].cell)
	await process_frame
	var click := InputEventMouseButton.new()
	click.pressed=true
	click.position=view.cursor
	click.button_index=MOUSE_BUTTON_RIGHT
	view._input(click)
	check(view.mode=="" and view.sim.actors[2].energy==100,"right click cancels aim")
	view._input(key(KEY_Z))
	click.button_index=MOUSE_BUTTON_LEFT
	view._input(click)
	check(view.mode=="" and view.sim.pending_casts.size()==1,"click launches projectile")
	await process_frame
	view.restart()
	check(editor.sim.pending_casts.is_empty() and editor.sim.actors[2].energy==100 and editor.sim.actors[2].buffs.is_empty(),"restart")
	editor.queue_free()
	player.queue_free()
	await process_frame
	print("Abilities ",checks," checks, ",errors," failed. Native RTSScenario = ",ClassDB.class_exists("RTSScenario"))
	quit(1 if errors else 0)
