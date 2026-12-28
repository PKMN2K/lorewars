# SPDX-License-Identifier: MIT
extends SceneTree
const Model := preload("res://model.gd")
const Harvest := Model.Catalog.Harvest
const Battle := preload("res://match.gd")
const Exporter := preload("res://standalone/exporter.gd")
const AMBER := 65546
const BEACON := 65537
const WORKER := 65538
const LANTERN := 65539
const SIPHON := 65540
const FOUNDRY := 65541
const WARDEN := 65542
const TECH := 65545
var errors := 0
var checks := 0

func check(ok: bool,why: String) -> void:
	checks+=1
	if not ok:
		errors+=1
		push_error(why)

func _initialize() -> void:
	call_deferred("run")

func actor(b,kind: int,team:=0) -> Dictionary:
	for a in b.actors:
		if a.type==kind and a.team==team and a.hp>0:
			return a
	return {}

func move_to(b,a: Dictionary,at: int) -> void:
	b.mark(a,false)
	a.cell=at
	b.mark(a,true)

func check_rules(doc: Dictionary) -> void:
	var p := doc.duplicate(true)
	p.erase("mission")
	p.factions.append(p.factions[0].duplicate(true))
	p.factions[1].name="Dusk"
	p.factions[1].id=p.next_id
	p.next_id+=1
	p.assignments[1]=p.factions[1].id
	p.factions[1].harvest[0].load=0
	p.factions[1].harvest[2].start=350
	p.factions[1].harvest[2].auto=0
	p.factions[0].harvest[2].costs.append([LANTERN,10])
	for r in p.factions[0].harvest:
		r.auto=0
	var b := Battle.new(p)
	b.ai_enabled=false
	check(b.start_error=="" and b.balance(0,AMBER)==0 and b.balance(1,AMBER)==350,"isolated accounts")
	var worker := actor(b,WORKER)
	var ore := actor(b,176,11)
	var custom := actor(b,AMBER,11)
	check(worker.mine<0 and b.harvestable(worker,ore),"manual only")
	check(not b.harvestable(actor(b,WORKER,1),ore),"disabled for one race")
	check(ore.stock==1800 and custom.stock==600 and actor(b,188,11).stock==4200,"map stock")
	var at: int=b.cell(Vector2i(5,16))
	move_to(b,worker,at)
	ore=b.actors[b.ground[b.cell(Vector2i(5,17))]]
	b.set_order(worker,"mine",-1,ore.id)
	for i in 63: b.mine_tick(worker)
	check(worker.progress==63 and worker.cargo==0 and ore.stock==1800,"mining delay")
	b.mine_tick(worker)
	check(worker.cargo==10 and ore.stock==1790 and b.credits[0]==180,"no income before return")
	b.set_order(worker,"mine",-1,custom.id)
	check(worker.order=="return" and worker.cargo_id==0,"retarget keeps cargo type")
	move_to(b,worker,b.cell(Vector2i(5,15)))
	b.mine_tick(worker)
	check(b.credits[0]==190 and b.balance(0,AMBER)==0,"ore delivered once")
	custom.stock=3
	move_to(b,worker,b.cell(Vector2i(6,15)))
	for i in 48: b.mine_tick(worker)
	check(worker.cargo==3 and worker.cargo_id==AMBER and not b.live(custom.id),"partial custom load and exhaustion")
	move_to(b,worker,b.cell(Vector2i(5,15)))
	b.mine_tick(worker)
	check(b.balance(0,AMBER)==3 and b.credits[0]==190,"custom deposit credited")
	var vent := actor(b,188,11)
	check(not b.harvestable(worker,vent),"raw gas inaccessible")
	b.remove_actor(vent)
	var rig: Dictionary=b.actors[b.spawn(SIPHON,0,vent.cell,7)]
	move_to(b,worker,vent.cell-1)
	b.set_order(worker,"mine",-1,rig.id)
	for i in 31: b.mine_tick(worker)
	check(worker.hidden and worker.cargo==0,"gas harvest timing")
	b.mine_tick(worker)
	check(worker.cargo==6 and rig.stock==1 and not worker.hidden,"gas load")
	move_to(b,worker,b.cell(Vector2i(5,15)))
	b.mine_tick(worker)
	check(b.gas[0]==6,"gas delivered")
	move_to(b,worker,vent.cell-1)
	for i in 32: b.mine_tick(worker)
	check(worker.cargo==1 and rig.stock==0,"last gas load")
	worker.cargo=0
	b.set_order(worker,"mine",-1,rig.id)
	for i in 32: b.mine_tick(worker)
	check(worker.cargo==1 and rig.stock==0,"depleted gas yield")
	b.gathering(0,1).tail=0
	check(not b.harvestable(worker,rig),"finite gas")
	b.remove_actor(rig)
	check(b.actors[b.ground[vent.cell]].type==188 and b.actors[b.ground[vent.cell]].stock==0,"empty geyser survives destruction")
	b.set_order(worker,"idle")
	var site: int=b.cell(Vector2i(6,14))
	var funds: int=b.credits[0]
	check(not b.build(worker.id,LANTERN,site) and b.credits[0]==funds and "Amber" in b.last_error,"construction payment atomic")
	b.grant(0,AMBER,30)
	check(b.build(worker.id,LANTERN,site) and b.balance(0,AMBER)==23,"build charge")
	check(b.cancel(worker.id) and b.balance(0,AMBER)==33,"site refund")
	b.spawn(LANTERN,0,site)
	var lab: int=b.spawn(FOUNDRY,0,site+1)
	b.spawn(SIPHON,0,b.cell(Vector2i(7,12)))
	b.gas[0]=100
	check(b.research(0,TECH,lab) and b.balance(0,AMBER)==27,"research charge")
	check(b.cancel(lab) and b.gas[0]==100 and b.balance(0,AMBER)==33,"research refund")
	check(b.produce(0,WARDEN,lab) and b.balance(0,AMBER)==30,"training charge")
	check(b.cancel(lab) and b.balance(0,AMBER)==33,"training refund")

func validation(p: Dictionary) -> void:
	check(Model.validate(p)==p,"schema 9 round trip")
	var basic := Model.fresh()
	var trigger := Model.Catalog.Triggers.rule("Starter gas")
	trigger.actions=[{"op":"grant","resource":1,"team":0,"amount":9}]
	basic.mission={"scripted":false,"rules":[trigger]}
	preload("res://project_features.gd").refresh(basic)
	check(basic.schema==9 and Model.validate(basic)==basic and Battle.new(basic).gas[0]==9,"resource trigger without custom rules")
	basic.schema=7
	check(Model.validate(basic).is_empty(),"reject downgrade of resource trigger")
	for change in [{"id":WORKER},{"name":"Gas"},{"tint":8},{"stock":0},{"nodes":[[7,15],[7,15]]},{"nodes":[[4,14]]},{"nodes":[[33,0]]}]:
		var bad := p.duplicate(true)
		bad.economy.extra[0].merge(change,true)
		check(Model.validate(bad).is_empty(),"invalid resource "+str(change))
	for change in [{"auto":-1},{"load":2.5},{"ticks":0},{"start":-5},{"id":0},{"costs":[[100,1]]},{"costs":[[TECH,1],[TECH,1]]}]:
		var bad := p.duplicate(true)
		bad.factions[0].harvest[2].merge(change,true)
		check(Model.validate(bad).is_empty(),"invalid rule "+str(change))
	var dirty := p.duplicate(true)
	dirty.schema=8
	check(Model.validate(dirty).is_empty(),"reject downgrade")
	dirty=p.duplicate(true)
	dirty.mission.rules[1].conditions[0].resource=9
	check(Model.validate(dirty).is_empty(),"reject missing trigger reference")
	dirty=p.duplicate(true)
	check(not Model.paint(dirty,Vector2i(7,15),6,0),"no overlapping units")
	check(Model.paint(dirty,Vector2i(7,15),0,0,true) and Model.validate(dirty)==dirty,"erase deposit")
	var path := OS.get_user_data_dir().path_join("resource-%d.lorewars"%Time.get_ticks_usec())
	check(Model.write_project(path,p) and Model.read_project(path)==p,"save and reopen")
	DirAccess.remove_absolute(path)
	var options := Exporter.Bundle.settings("Amber Ford")
	options.campaign=[Exporter.Bundle.Campaign.chapter()]
	var payload := Exporter.prepare(options,[p])
	check(payload.has("info") and payload.info.format==2 and Model.validate(JSON.parse_string(payload.data[0].get_string_from_utf8()))==p,"campaign export")

func editor_flow(editor) -> void:
	var before: Dictionary=editor.project.duplicate(true)
	editor.edit_factions()
	var d=editor.faction_dialog
	d.edit_standard()
	d.inputs.load.value=17
	d.inputs.start.value=240
	d.new_resource()
	var token: int=d.resource_id
	d.inputs.start.value=10
	d.select_cost(1)
	d.inputs.price.value=8
	d.new_resource()
	var second: int=d.resource_id
	d.select_cost(1)
	d.inputs.price.value=4
	for i in 3: d.new_resource()
	check(d.draft.economy.extra.size()==4,"four custom resources maximum")
	d.remove_resource()
	check(d.draft.economy.extra.size()==3,"remove unreferenced resource")
	d.apply_draft()
	var ordinary := Battle.new(editor.project)
	check(not editor.project.has("factions") and ordinary.gathering(0,0).load==17 and ordinary.credits[0]==240,"map worker rates without custom races")
	check(not ordinary.produce(0,1) and ordinary.balance(0,token)==10 and ordinary.credits[0]==240,"no partial payment across resources")
	ordinary.grant(0,second,6)
	check(ordinary.produce(0,1) and ordinary.balance(0,token)==2 and ordinary.balance(0,second)==2,"map worker prices")
	check(Model.validate(editor.project)==editor.project,"map defaults round trip")
	editor.history(false)
	editor.edit_factions()
	d.add_vesper()
	d.switch_page(5)
	d.inputs.load.value=11
	d.inputs.ticks.value=40
	d.inputs.stock.value=900
	d.choose_resource(1)
	d.inputs.tail.value=0
	d.inputs.start.value=42
	d.new_resource()
	var id: int=d.resource_id
	d.inputs.resource_name.text="Spice"
	d.inputs.resource_name.text_changed.emit("Spice")
	d.inputs.start.value=12
	d.select_cost(TECH)
	d.inputs.price.value=5
	d.place_nodes()
	d.paint_node(Vector2i(4,14),false)
	check(d.pending.economy.extra[0].nodes.is_empty(),"protect occupied tile")
	d.paint_node(Vector2i(6,15),false)
	d.placement.hide()
	check(d.draft.economy.extra[0].nodes.is_empty(),"cancel placements")
	d.place_nodes()
	d.paint_node(Vector2i(6,15),false)
	d.keep_nodes()
	d.placement.hide()
	await process_frame
	check(d.details.get_combined_minimum_size().x<=d.scroll.size.x and d.size.x<=1280,"controls fit")
	d.copy_tree()
	check(d.selected.harvest[2].costs[0][0]==d.selected.research[0],"copy remaps research price")
	d.apply_draft()
	check(editor.project.get("schema")==9 and editor.project.factions[0].gas==42 and not d.visible,"F10 apply")
	var changed: Dictionary=editor.project.duplicate(true)
	editor.history(false)
	check(editor.project==before,"atomic undo")
	editor.history(true)
	check(editor.project==changed,"atomic redo")
	editor.edit_triggers()
	var t=editor.trigger_dialog
	t.new_rule()
	t.edit_step("grant")
	t.inputs.resource.item_selected.emit(2)
	t.inputs.amount.value=7
	t.apply_draft()
	check(Battle.new(editor.project).balance(0,id)==19,"F12 grant")
	editor.edit_factions()
	d.choose_resource(id)
	d.confirm_removal()
	check("F12" in d.status.text and not d.removal.visible,"protect referenced resources")
	d.hide()
	editor._demo_chk()
	var raw: PackedByteArray=editor.map.encode()
	editor.edit_factions()
	d.add_vesper()
	d.switch_page(5)
	d.new_resource()
	d.place_nodes()
	d.paint_node(Vector2i(2,2),false)
	d.keep_nodes()
	d.placement.hide()
	d.apply_draft()
	var patch: Dictionary=editor.map.changes()
	check(patch.version==11 and editor.map.apply_changes(JSON.parse_string(JSON.stringify(patch))),"scenario round trip")
	check(editor.map.encode()==raw and Battle.new({},editor.map).deposits.size()==1,"CHK bytes unchanged")

func run() -> void:
	var p := Model.read_project(OS.get_cmdline_user_args()[0])
	if p.is_empty():
		push_error("Empty sample")
		quit(1)
		return
	validation(p)
	check_rules(p)
	var sim := Battle.new(p)
	for i in 1200: sim.step()
	check(sim.mission.objectives[1].complete and sim.balance(0,AMBER)>=30,"automatic income and trigger reward")
	check(sim.balance(1,AMBER)>0,"CPU gathers Amber")
	var editor=load("res://studio.tscn").instantiate()
	root.add_child(editor)
	await process_frame
	await editor_flow(editor)
	editor.queue_free()
	await process_frame
	print("Harvesting ",checks," checks, ",errors," failed. Native RTSScenario = ",ClassDB.class_exists("RTSScenario"))
	quit(int(errors>0))
