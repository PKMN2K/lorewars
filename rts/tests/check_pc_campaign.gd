# SPDX-License-Identifier: MIT
# Private integration tests against the temporary build_pc_catalog.py input.
# Drive the same editor/player scenes and mutate units, without forcing outcomes.
extends SceneTree

const PC := preload("res://standalone/pc_map.gd")
var checks := 0
var failures := 0

func check(ok: bool,label: String) -> void:
	checks+=1
	if not ok:
		failures+=1
		push_error(label)

func _initialize() -> void:
	call_deferred("run")

func advance(sim,ticks: int) -> void:
	for i in ticks:
		if sim.winner>=0:
			break
		sim.step()

func wasteland(scene) -> void:
	var sim=scene.sim
	check(sim.credits[sim.player]==40 and sim.campaign_runtime.scripted,"campaign resources and ending")
	var hero=sim.actors.filter(func(a): return a.type==19)[0]
	sim.spawn(0,sim.player,hero.cell)
	advance(sim,24)
	check(hero.team==sim.player and sim.winner<0,"Raynor rescued before victory")
	sim.spawn(111,sim.player,sim.start)
	for j in 10:
		sim.spawn(0,sim.player,sim.start)
	advance(sim,30)
	check(sim.winner==sim.player,"Wasteland win with opposition still present")
	scene.battlefield.restart()
	sim=scene.sim
	check(sim.tick==0 and sim.winner<0,"fresh trigger state on restart")
	for a in sim.actors:
		if a.team==sim.player:
			sim.remove_actor(a)
	advance(sim,31)
	check(sim.winner>=0 and sim.winner!=sim.player,"Wasteland defeat")

func desperate_alliance(scene) -> void:
	var sim=scene.sim
	var rt=sim.campaign_runtime
	check(rt.stats().timer==1800 and rt.stats().scripts>0,"countdown and enemy town script")
	advance(sim,48)
	check(rt.stats().timer==1798 and rt.stats().instructions>10,"AI continuation and running clock")
	# Accelerate the deadline and keep the army to test the original AI
	# release action without running a 30-minute match.
	rt.state[rt.TIMER]=120*24
	advance(sim,30)
	check(rt.stats().attacks>0 and rt.stats().script_errors==0,"scripted suicide wave")
	check(sim.actors.any(func(a): return a.team!=sim.player and a.order=="advance"),"attack orders on the battlefield")

func battle_of_braxis(scene) -> void:
	var sim=scene.sim
	var rt=sim.campaign_runtime
	var hero=sim.actors.filter(func(a): return a.type==88)[0]
	check(hero.team==sim.player and rt.transfers>0,"opening rescue before loss check")
	check(rt.stats().scripts>0 and rt.stats().script_errors==0,"expansion AI dispatch")
	advance(sim,60)
	check(sim.winner<0,"no false hero loss")
	# The five installation areas are independent. The authored Bring
	# conditions set switches, then the following pass checks all five.
	for a in sim.actors:
		if a.team==7 and a.data.building and a.hp>0:
			sim.remove_actor(a)
	advance(sim,90)
	check(sim.winner<0,"the scripted installation sequence is still running")
	advance(sim,780)
	check(sim.winner==sim.player,"location and switch victory")
	scene.battlefield.restart()
	sim=scene.sim
	sim.remove_actor(sim.actors.filter(func(a): return a.type==88)[0])
	advance(sim,35)
	check(sim.winner<0,"defeat waits for the original message")
	advance(sim,60)
	check(sim.winner>=0 and sim.winner!=sim.player,"hero death and delayed defeat")

func run() -> void:
	var args := OS.get_cmdline_user_args()
	var folder := args[0]
	var scene=load("res://player.tscn" if "player" in args else "res://studio.tscn").instantiate()
	root.add_child(scene)
	await process_frame
	for id in ["SC-C0194","SC-C0225","BW-C0124","SC-C0430","SC-C0176","BW-C0704","BW-C0720","BW-C0260"]:
		var m := PC.Scenario.new()
		var raw := FileAccess.get_file_as_bytes(folder.path_join(id+".chk"))
		check(m.load_data(raw,id,id)=="",id+" CHK")
		var art := PC.Atlas.new()
		var path := folder.path_join(id.left(2)+str(m.tileset)+".json")
		check(art.decode(JSON.parse_string(FileAccess.get_file_as_string(path))),id+" art")
		var loaded := PC.unpack(PC.capture(m,art,1))
		scene.begin_match({},loaded.map,loaded.art)
		scene.battlefield.paused=true
		check(scene.sim!=null and scene.sim.campaign_runtime!=null,id+" starts")
		check(scene.sim.winner<0 and scene.sim.campaign_runtime.scripted,id+" scripted ending")
		await process_frame
		match id:
			"SC-C0194": wasteland(scene)
			"SC-C0225": desperate_alliance(scene)
			"BW-C0124": battle_of_braxis(scene)
			"BW-C0260":
				var rt=scene.sim.campaign_runtime
				var choices=[{"group":2,"name":"Terran04 / Test"},{"group":0,"name":"Terran05a"},
					{"group":2,"name":"Terran05a / Test"},{"group":2,"name":"Terran05b / Test"}]
				check(rt.next_scenario.to_lower()=="terran05a.scx","initial expansion route")
				check(rt.follow_up(choices,0)==2,"select branch in the same edition")
				rt.next_scenario="Terran05b.scx"
				check(rt.follow_up(choices,0)==3,"alternate route")
				rt.next_scenario="../Terran05b.scx"
				check(rt.follow_up(choices,0)==-1,"reject external scenario path")
			_:
				advance(scene.sim,96)
				check(scene.sim.winner<0 and scene.sim.start_error.is_empty(),id+" no premature ending")
				if id=="SC-C0176":
					check(scene.sim.campaign_runtime.spawned>=28,"single-unit Create With Properties")
		check(loaded.map.encode()==raw,id+" match leaves the CHK untouched")
		scene.toggle_test()
		await process_frame
	scene.queue_free()
	await process_frame
	print("PC campaign ",args[1]," ",checks," checks, ",failures," failed. Native RTSScenario = ",ClassDB.class_exists("RTSScenario"))
	quit(1 if failures else 0)
