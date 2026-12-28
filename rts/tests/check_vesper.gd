# SPDX-License-Identifier: MIT
extends SceneTree
const Model := preload("res://model.gd")
const Battle := preload("res://match.gd")
const Kit := preload("res://faction_kit.gd")
var checks := 0
var errors := 0

func check(ok: bool,message: String) -> void:
	checks+=1
	if not ok:
		errors+=1
		push_error(message)

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var doc := Model.read_project(OS.get_cmdline_user_args()[0])
	var f: Dictionary=doc.factions[0]
	check(doc.schema==8 and Model.validate(doc)==doc,"Vesper round trip")
	var legacy := doc.duplicate(true)
	legacy.schema=4
	legacy.races=[{"id":f.id,"name":f.name,"hq":f.hq,"worker":f.worker,"workers":4,"method":1,"terrain":1,
		"cap":160,"supply":f.rules.supply,"gas":f.rules.refinery,"soldier":f.rules.soldier}]
	legacy.slots=legacy.assignments
	legacy.erase("assignments")
	legacy.erase("factions")
	for t in legacy.types:
		if t.id>=65536 and t.role==2:
			t.producer=f.worker
		if t.name=="Moth":
			t.unlock=65545
	check(Model.validate(JSON.parse_string(JSON.stringify(legacy)))==doc,"review migration")
	var s := Battle.new(doc)
	check(s.profiles.size()==2 and s.site_error(0,65541,12,false).contains("Lantern"),"power gate")
	for i in 4800:
		s.step()
	check(s.level(1,65545)==1 and s.owns(1,65540),"AI gas and upgrade")
	check(s.actors.any(func(a): return a.team==1 and a.type==65543),"CPU trained Moth")
	check(Battle.new({},null,null,3).profiles[0].name=="Vesper","training")
	for method in 3:
		var p := doc.duplicate(true)
		var opts: Dictionary=p.factions[0].rules
		opts.method=method
		opts.terrain=2 if method==2 else 0
		opts.cap=9
		var b := Battle.new(p)
		b.ai_enabled=false
		var w: Dictionary=b.actors.filter(func(a): return a.type==f.worker and a.team==0)[0]
		var at := b.cell(Vector2i(7,14))
		if method==2:
			check("creep" in b.site_error(0,65539,12,false),"creep range")
		check(b.build(w.id,65539,at),"worker starts")
		for n in 100:
			b.step()
			if b.ground[at]>=0: break
		var site: Dictionary=b.actors[b.ground[at]]
		check(site.type==65539 and (w.order=="construct" if method==0 else w.hp==0 if method==2 else w.order=="idle"),"builder method")
		if method==2:
			check(b.cancel(site.id) and b.used[0]==8,"worker restored")
		else:
			for n in 140: b.step()
			check(b.owns(0,65539) and b.capacity[0]==18,"cap")
	var mobile := doc.duplicate(true)
	var unit: Dictionary=Model.Catalog.find(mobile.types,65539)
	unit.role=1
	unit.producer=f.hq
	Model.Catalog.find(mobile.types,65541).requires=-1
	mobile.factions[0].rules.terrain=0
	check(Model.validate(mobile)==mobile and Battle.new(mobile).produce(0,65539),"mobile supply")
	for change in [{"cap":1},{"method":4},{"supply":f.hq},{"refinery":65542},{"soldier":65539}]:
		var bad := doc.duplicate(true)
		bad.factions[0].rules.merge(change,true)
		check(Model.validate(bad).is_empty(),"reject invalid roles")
	var editor=load("res://studio.tscn").instantiate()
	root.add_child(editor)
	await process_frame
	editor.edit_factions()
	var d=editor.faction_dialog
	d.add_vesper()
	d.copy_tree()
	check(d.selected.rules.supply!=65539 and Model.validate(d.draft)==d.draft,"deep copy")
	d.inputs.cap.value=140
	d.apply_draft()
	check(editor.project.schema==8 and editor.project.factions[1].rules.cap==140,"F10 construction")
	editor._demo_chk()
	editor.edit_factions()
	d.add_vesper()
	d.apply_draft()
	var patch: Dictionary=editor.map.changes()
	check(patch.version==10 and editor.map.apply_changes(JSON.parse_string(JSON.stringify(patch))),"scenario patch")
	editor.queue_free()
	await process_frame
	print("Vesper ",checks," checks, ",errors," failed. Native RTSScenario = ",ClassDB.class_exists("RTSScenario"))
	quit(int(errors>0))
