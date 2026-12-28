# SPDX-License-Identifier: MIT
# Pass Last-Crossing.lorewars after -- to exercise the editor and player.
extends SceneTree

const Model := preload("res://model.gd")
const Catalog := Model.Catalog
const Defs := Catalog.Triggers
const Battle := preload("res://match.gd")
const Exporter := preload("res://standalone/exporter.gd")
const Scenario := preload("res://scenario.gd")
const Fixture := preload("res://example.gd")
const Features := preload("res://project_features.gd")
var checks := 0
var errors := 0

func check(ok: bool,message: String) -> void:
	checks+=1
	if not ok:
		errors+=1
		push_error(message)

func _initialize() -> void:
	call_deferred("run")

func f12(editor) -> void:
	var key := InputEventKey.new()
	key.pressed=true
	key.keycode=KEY_F12
	editor._unhandled_key_input(key)

func editor_flow(editor) -> void:
	var before: Dictionary=editor.snapshot()
	f12(editor)
	var d=editor.trigger_dialog
	await process_frame
	check(d.visible and d.current<0 and d.mission.rules.is_empty(),"F12 on a new map")
	d.preset.select(1)
	d.new_rule()
	d.inputs.text.text="Defend the bridge."
	d.inputs.text.text_changed.emit("Defend the bridge.")
	check(d.mission.rules[0].actions[0].text=="Defend the bridge.","objective text")
	d.copy_rule()
	d.move_rule(-1)
	d.delete_step()
	check(d.mission.rules[1].actions.size()==2 and d.mission.rules[0].actions.size()==1,"copy isolates step edits")
	d.remove_rule()
	d.preset.select(2)
	d.new_rule()
	await process_frame
	check(d.size.x<=1280 and d.size.y<=720 and d.board.size.y>=160,"wave parameters and map fit")
	check(d.board.visible and d.inputs.has("tx"),"timed wave map")
	var mouse := InputEventMouseButton.new()
	mouse.pressed=true
	mouse.position=d.board.board().get_center()
	mouse.button_index=MOUSE_BUTTON_LEFT
	d.board._gui_input(mouse)
	mouse.button_index=MOUSE_BUTTON_RIGHT
	mouse.position=d.board.board().position+Vector2.ONE
	d.board._gui_input(mouse)
	var wave: Dictionary=d.mission.rules[1].actions[0]
	check(wave.x==16 and wave.y==11 and wave.tx==0 and wave.ty==0,"point picker and destination")
	d.timing.value=2
	d.inputs.count.value=2
	d.add_step("conditions")
	d.edit_step("area")
	d.pick_point(Vector2i(4,14),false)
	d.inputs.radius.value=3
	check(d.mission.rules[1].conditions[0].radius==3 and d.mission.rules[1].seconds==2,"typed timing and area")
	d.add_step("actions")
	d.edit_step("give")
	d.inputs.minerals.value=65
	d.move_step(-1)
	check(d.mission.rules[1].actions[0].minerals==65,"ordered actions")
	d.edit_step("win")
	d.apply_draft()
	check(d.visible and "end" in d.status.text and editor.project==before,"terminal must be last")
	d.move_step(1)
	d.end_mode.select(1)
	d.end_mode.item_selected.emit(1)
	d.apply_draft()
	check(not d.visible and editor.dirty and editor.project.schema==7 and editor.project.mission.scripted,"apply scripted mission")
	var applied: Dictionary=editor.snapshot()
	editor.history(false)
	check(editor.project==before,"undo entire edit")
	editor.history(true)
	check(editor.project==applied,"redo mission")
	f12(editor)
	d.remove_rule()
	d.hide()
	check(editor.project==applied,"cancel does not leak edits")
	f12(editor)
	d.select_rule(1)
	d.remove_rule()
	d.apply_draft()
	check(d.visible and "enabled" in d.status.text,"require scripted end")
	d.remove_rule()
	d.apply_draft()
	check(editor.project==before and not editor.project.has("mission"),"restore original schema")
	f12(editor)
	d.preset.select(0)
	d.new_rule()
	for op in Defs.CONDITIONS:
		if op=="upgrade": continue
		if d.mission.rules[0].conditions.is_empty(): d.add_step("conditions")
		d.edit_step(op)
		check(d.mission.rules[0].conditions[0].op==op,"condition controls "+op)
	d.set_event("edge")
	d.delete_step()
	d.apply_draft()
	check(d.visible and "condition" in d.status.text,"require an edge condition")
	d.set_event("start")
	for op in Defs.ACTIONS:
		d.edit_step(op)
		check(d.mission.rules[0].actions[0].op==op,"action controls "+op)
	d.hide()
	await process_frame

func patch_flow(editor) -> void:
	editor._demo_chk()
	var m=editor.map
	var before: PackedByteArray=m.encode()
	f12(editor)
	var d=editor.trigger_dialog
	d.preset.select(2)
	d.new_rule()
	d.timing.value=1
	d.add_step("actions")
	d.edit_step("give")
	d.inputs.team.item_selected.emit(0)
	d.apply_draft()
	var patch: Dictionary=m.changes()
	check(patch.version==9 and Catalog.has_content(m.objects),"patch version and content guard")
	check(m.encode()==before,"base scenario bytes unchanged")
	var copy := Scenario.new()
	check(copy.load_data(Fixture.make(),"Test")=="" and copy.apply_changes(JSON.parse_string(JSON.stringify(patch))),"patch round trip")
	var loaded := copy.current()
	var bad: Dictionary=patch.duplicate(true)
	bad.version=8
	check(not copy.apply_changes(bad) and copy.current()==loaded,"wrong patch version rejected")
	bad=patch.duplicate(true)
	bad.objects.mission.rules[0].actions[0].team=8
	check(not copy.apply_changes(bad) and copy.current()==loaded,"invalid patch owner rejected atomically")
	var b := Battle.new({},copy)
	b.ai_enabled=false
	var money: int=b.credits[b.player]
	for i in Battle.HZ: b.step()
	check(b.mission.spawned==3 and b.credits[b.player]==money+50,"patch wave and dynamic player")
	editor.history(false)
	check(not m.objects.has("mission") and m.changes().version==3,"undo patch")
	editor.history(true)
	check(m.changes()==patch,"redo patch")

func validation(p: Dictionary) -> void:
	check(Model.validate(p)==p and p.schema==7,"project schema")
	var saved := OS.get_user_data_dir().path_join("mission-%d.lorewars"%Time.get_ticks_usec())
	check(Model.write_project(saved,p) and Model.read_project(saved)==p,"disk round trip")
	DirAccess.remove_absolute(saved)
	check(Catalog.in_use(p,65537) and Defs.uses(p,65537),"object reference protection")
	var dirty := p.duplicate(true)
	dirty.mission.path="private"
	dirty.mission.rules[0].actions[0].script="untrusted"
	check(Model.validate(dirty)==p,"discard unrelated fields")
	for change in [{"kind":0},{"kind":123456},{"x":32},{"ty":22},{"team":2},{"count":0},{"count":25},{"advance":2},{"x":1.5},{"op":"execute"}]:
		var bad := p.duplicate(true)
		bad.mission.rules[4].actions[2].merge(change,true)
		check(Model.validate(bad).is_empty(),"invalid spawn "+str(change))
	for change in [{"event":"unknown"},{"enabled":1},{"any":0},{"name":"  "},{"seconds":0},{"seconds":86401},{"actions":[]},{"actions":[{"op":"win"},{"op":"lose"}]}]:
		var bad := p.duplicate(true)
		bad.mission.rules[0].merge(change,true)
		check(Model.validate(bad).is_empty(),"invalid rule "+str(change))
	var bad := p.duplicate(true)
	bad.schema=5
	check(Model.validate(bad).is_empty(),"mission in older schema")
	bad=p.duplicate(true)
	bad.mission.rules[2].conditions[0].radius=-1
	check(Model.validate(bad).is_empty(),"reject invalid radius")
	bad=p.duplicate(true)
	bad.mission.rules[1].enabled=false
	bad.mission.rules.back().enabled=false
	check(Model.validate(bad).is_empty(),"disabled endings")
	bad=p.duplicate(true)
	bad.mission.rules.resize(Defs.MAX_RULES+1)
	check(Model.validate(bad).is_empty(),"rule limit")
	bad=p.duplicate(true)
	bad.mission.rules[0].actions.resize(Defs.MAX_ROWS+1)
	check(Model.validate(bad).is_empty(),"step limit")
	var clean := Model.fresh()
	clean.mission={"scripted":false,"rules":[Defs.rule("Briefing")]}
	Features.refresh(clean)
	Catalog.Factions.prepare(clean)
	Catalog.Factions.clean(clean)
	Catalog.Skills.prepare(clean)
	Catalog.Skills.clean(clean)
	Catalog.Sprites.assign(clean,Catalog.Sprites.empty())
	check(clean.schema==7 and Model.validate(clean)==Model.validate(Model.validate(clean)) and not Model.validate(clean).is_empty(),"coexist with F8, F9 and F10")
	var prepared := Exporter.prepare(Exporter.Bundle.settings("Crossing"),[p])
	check(not prepared.has("error") and Model.validate(JSON.parse_string(prepared.data[0].get_string_from_utf8()))==p,"F11 retains mission")

func runtime_flow(p: Dictionary) -> void:
	var small := Model.fresh()
	var r := Defs.rule("Grant")
	r.actions=[{"op":"give","team":0,"minerals":100,"gas":15},{"op":"switch","slot":3,"state":1}]
	var once := Defs.rule("Research bonus")
	once.event="when"
	once.conditions=[{"op":"flag","slot":3,"state":1},{"op":"gas","team":0,"cmp":1,"amount":15}]
	once.actions=[{"op":"give","team":0,"minerals":2,"gas":0}]
	var edge := Defs.rule("Gate")
	edge.event="edge"
	edge.any=true
	edge.conditions=[{"op":"minerals","team":0,"cmp":0,"amount":190},{"op":"gas","team":0,"cmp":0,"amount":300}]
	var periodic := Defs.rule("Pay")
	periodic.event="every"
	periodic.seconds=2
	periodic.actions=[{"op":"give","team":0,"minerals":20,"gas":2}]
	var missed := Defs.rule("Deadline")
	missed.event="after"
	missed.seconds=1
	missed.conditions=[{"op":"gas","team":0,"cmp":0,"amount":9999}]
	var off := Defs.rule("Disabled")
	off.actions=[{"op":"lose"}]
	off.enabled=false
	small.mission={"scripted":false,"rules":[r,once,edge,periodic,missed,off]}
	Features.refresh(small)
	var b := Battle.new(Model.validate(small))
	var m := b.mission
	check(b.credits[0]==192 and b.gas[0]==15 and m.fired==PackedInt32Array([1,1,1,0,0,0]),"tick zero, rule order, all and any")
	check(m.matches(b,{"op":"elapsed","seconds":0,"cmp":1}),"elapsed time")
	check(m.matches(b,{"op":"units","team":0,"kind":-4,"count":1,"cmp":1}),"headquarters group")
	check(m.matches(b,{"op":"units","team":0,"kind":-3,"count":1,"cmp":1}),"structures group")
	b.ai_enabled=false
	b.step()
	check(m.fired[2]==1,"edge waits for false")
	b.credits[0]=0
	b.step()
	b.gas[0]=300
	b.step()
	check(m.fired[2]==2 and m.fired[1]==1,"edge rearms, once does not")
	while b.tick<47: b.step()
	check(m.fired[3]==0 and m.fired[4]==0,"no early event")
	b.step()
	check(m.fired[3]==1 and b.gas[0]==302,"period measured in seconds")
	b.gas[0]=10000
	while b.tick<144: b.step()
	check(m.fired[3]==3 and m.fired[4]==0 and m.notices.is_empty(),"interval repeats, missed time and message expiry")
	b.remove_actor(b.actors[1])
	check(m.matches(b,{"op":"lost","team":1,"kind":0,"count":1,"cmp":0}),"count losses")
	b.step()
	check(b.winner==0,"ordinary victory retained")
	var h := Battle.new(p)
	var u: int=p.upgrades[0].id
	h.levels[0]={u:2}
	check(h.mission.matches(h,{"op":"upgrade","level":2,"tech":u,"team":0,"cmp":1}),"upgrade condition")
	h.remove_actor(h.actors[1])
	h.step()
	check(h.winner==-1,"scripted ending replaces building elimination")
	var reinforcement: Dictionary=p.mission.rules[4].actions[2].duplicate(true)
	var before := h.actors.size()
	var used: int=h.used[1]
	h.mission.execute(h,reinforcement)
	h.recount()
	check(h.actors.size()==before+3 and h.used[1]>used,"spawned squad and supply")
	check(h.actors.back().goal==4+14*32 and h.actors.back().order=="advance","reinforcement order")
	check(h.actors[before].cell!=h.actors[before+1].cell and h.actors[before+1].cell!=h.actors[before+2].cell,"no overlap")
	h.blocked.fill(1)
	h.mission.execute(h,reinforcement)
	check(h.mission.skipped==3 and h.actors.size()==before+3,"blocked wave")
	h.mission.spawned=Defs.MAX_SPAWNS
	h.mission.execute(h,reinforcement)
	check(h.mission.skipped==6 and h.actors.size()==before+3,"reinforcement budget")
	h.mission.execute(h,{"op":"lose"})
	h.mission.evaluate(h)
	var tick := h.tick
	h.step()
	check(h.winner==1 and h.tick==tick,"terminal freezes time")

func play_flow(editor,p: Dictionary) -> void:
	editor.load_file(OS.get_cmdline_user_args()[0])
	editor.toggle_test()
	var player=load("res://player.tscn").instantiate()
	root.add_child(player)
	for app in [editor,player]:
		app.battlefield.paused=true
		check(app.sim.mission.objectives.size()==2 and app.sim.mission.notices.size()==1 and app.sim.tick==0,"briefing before time advances")
		app.battlefield.action("objectives")
		check(not app.battlefield.show_objectives,"toggle mission panel")
		app.battlefield.action("objectives")
		app.sim.command(14+15*32,"attack")
	await process_frame
	for app in [editor,player]:
		var b=app.sim
		for i in 1440: b.step()
		check(b.mission.objectives[2].complete and b.mission.switches.has(1),"bridge objective completed")
		check(b.mission.fired[2]==1 and b.mission.fired[3]==6,"single bridge reward and regular income")
		check(b.mission.spawned==16 and b.mission.skipped==0,"three enemy waves and air support")
		check(b.winner==0 and b.tick==1440 and b.mission.objectives[1].complete,"scripted victory at 60s")
		check(app.project==p and b.project==p,"runtime leaves the draft untouched")
	check(editor.sim.actors==player.sim.actors and editor.sim.mission.fired==player.sim.mission.fired,"F5 and player parity")
	editor.battlefield.restart()
	var b=editor.sim
	check(b.tick==0 and b.mission.spawned==0 and b.mission.switches.is_empty() and not b.mission.objectives[1].complete,"restart resets mission")
	for i in 1440: b.step()
	check(b.winner==1 and b.tick<1440 and b.mission.fired[1]==1 and b.mission.fired[7]==0,"unattended Outpost falls first")
	editor.battlefield.leave()
	player.battlefield.leave()
	player.queue_free()
	await process_frame

func deployment(p: Dictionary) -> void:
	if OS.get_name()!="Linux" or OS.has_feature("editor") or not ClassDB.class_exists("RTSScenario"):
		return
	var dir := OS.get_user_data_dir().path_join("mission-export-%d-%d"%[OS.get_process_id(),Time.get_ticks_usec()])
	check(DirAccess.make_dir_absolute(dir)==OK,"new export destination")
	var out := Exporter.build(dir,1,Exporter.default_template(1),Exporter.Bundle.settings("Crossing"),[p])
	check(out.has("path"),"export game with triggers")
	if out.has("path"):
		var output := []
		var rc := OS.execute(out.path,["--headless","--","--verify-game","--ticks=1440"],output,true)
		var log := "".join(output)
		check(rc==0 and "ERROR:" not in log and "Verified standalone game" in log,"exported mission launched")
		check('"winner":1' in log and '"last":"Outpost lost"' in log and '"spawned":10' in log,"export reaches scripted defeat")
		DirAccess.remove_absolute(out.path)
	DirAccess.remove_absolute(dir)

func run() -> void:
	var editor=load("res://studio.tscn").instantiate()
	root.add_child(editor)
	await process_frame
	var p := Model.read_project(OS.get_cmdline_user_args()[0])
	validation(p)
	deployment(p)
	await editor_flow(editor)
	patch_flow(editor)
	runtime_flow(p)
	await play_flow(editor,p)
	editor.queue_free()
	await process_frame
	print("Mission triggers ",checks," checks, ",errors," failed. Native RTSScenario = ",ClassDB.class_exists("RTSScenario"))
	quit(1 if errors else 0)
