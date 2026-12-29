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
	var labs: Array=sim.actors.filter(func(a): return not a.research.is_empty() and a.team!=sim.player)
	check(rt.labs_started>0 and not labs.is_empty(),"AI funds a live research job")
	if not labs.is_empty():
		var before: int=rt.labs_started
		sim.cancel(labs[0].id)
		advance(sim,28)
		check(rt.labs_started>before,"AI reissues interrupted research")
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
	check(rt.boarding>0 and sim.actors.any(func(a):return a.type==125 and a.occupied>0),"script fills real bunkers")
	check(sim.level(sim.player,sim.Book.FIRST+13)==2 and sim.type_for(sim.player,65).ground.damage>sim.types[65].ground.damage,"map-provided starting upgrades")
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

# Use the decoded disc bank on a small isolated field. Synthetic price and
# duration settings let us exercise entire jobs without advancing a full map.
func laboratory(scene,expansion: bool) -> void:
	var field=scene.battlefield
	var controller=field.sim.campaign_runtime
	var m := PC.Scenario.new()
	m.width=40
	m.height=36
	m.tiles.resize(m.width*m.height)
	var prices := PackedByteArray()
	var n := 61 if expansion else 46
	prices.resize(794 if expansion else 598)
	prices.fill(1)
	prices[7]=0
	for i in 6:
		prices.encode_u16(n+(n&1)+2*(i*n+7),[60,25,35,10,4,2][i])
	m.game_sections["UPGx" if expansion else "UPGS"]=prices
	field.scenario=m
	field.restart()
	field.paused=true
	var sim=field.sim
	sim.blocked.fill(0)
	sim.ai_enabled=false
	sim.credits[0]=1000
	sim.gas[0]=1000
	var first: int=sim.Book.FIRST
	var tech: int=first+sim.Book.TECH
	check(sim.upgrades.has(tech+32)==expansion,"matching technology edition")
	var lab=sim.actors[sim.spawn(122,0,206)]
	var second=sim.actors[sim.spawn(122,0,212)]
	var marine=sim.actors[sim.spawn(0,0,410)]
	var other=sim.actors[sim.spawn(0,1,1397)]
	var base: int=marine.data.ground.damage
	sim.selected.assign([lab.id])
	check(field.actions().any(func(row):return row[1]=="research" and row[2]==first+7),"engineering bay button")
	field.action("research",first+7)
	check(lab.research.get("left")==4 and sim.credits[0]==940 and sim.gas[0]==965,"map quote and charge")
	check(not sim.research(0,first+7,second.id),"parallel duplicate rejected")
	field.action("cancel")
	check(lab.research.is_empty() and sim.credits[0]==1000 and sim.gas[0]==1000,"full cancel refund")
	field.action("research",first+7)
	advance(sim,3)
	check(marine.data.ground.damage==base and sim.level(0,first+7)==0,"no early upgrade")
	advance(sim,1)
	check(marine.data.ground.damage==base+1 and marine.data.air.damage==base+1,"live infantry weapons")
	check(other.data.ground.damage==base and sim.types[0].ground.damage==base,"team isolation")
	var trained=sim.actors[sim.spawn(0,0,412)]
	check(trained.data.ground.damage==base+1,"future units inherit upgrade")
	check(not sim.research(0,first+7,lab.id),"science prerequisite")
	sim.spawn(116,0,219)
	check(sim.research(0,first+7,lab.id) and lab.research.left==6 and lab.research.cost==85,"scaled next level")
	advance(sim,6)
	check(marine.data.ground.damage==base+2,"second level recomputed from base")
	var academy=sim.actors[sim.spawn(112,0,225)]
	check(not sim.Book.command(sim,marine,0),"stim initially locked")
	check(sim.research(0,tech,academy.id),"technology lab")
	var duration: int=academy.research.get("left",0)
	for i in duration:
		sim.research_tick(academy)
	sim.selected.assign([marine.id])
	var hp: int=marine.hp
	check(field.actions().any(func(row):return row[1]=="technology" and row[2]==0),"stim action unlocked")
	field.action("technology",0)
	check(marine.hp==hp-2560 and sim.speed_of(marine)>marine.data.speed,"stim health and movement")
	var tank=sim.actors[sim.spawn(5,0,507)]
	sim.apply_level(0,sim.upgrades[tech+5],1)
	check(sim.Book.command(sim,tank,5) and tank.type==30 and not tank.data.speed,"siege")
	check(sim.Book.command(sim,tank,5) and tank.type==5 and tank.data.speed>0,"unsiege")
	var ghost=sim.actors[sim.spawn(1,0,510)]
	sim.apply_level(0,sim.upgrades[tech+10],1)
	var energy: int=ghost.energy
	check(sim.Book.command(sim,ghost,10) and ghost.cloak and ghost.energy==energy-sim.upgrades[tech+10].energy,"cloak cost")
	advance(sim,32)
	check(ghost.energy<energy-sim.upgrades[tech+10].energy and sim.Book.command(sim,ghost,10) and not ghost.cloak,"drain and decloak")
	if expansion:
		var hydra=sim.actors[sim.spawn(38,0,514)]
		sim.spawn(131,0,259)
		sim.spawn(42,0,262)
		sim.recount()
		check(not sim.convert(hydra.id,103),"lurker initially locked")
		sim.apply_level(0,sim.upgrades[tech+32],1)
		check(sim.convert(hydra.id,103),"lurker aspect")
		for i in hydra.left:
			sim.construct_tick(hydra)
		check(hydra.type==103 and sim.Book.command(sim,hydra,11) and hydra.burrowed,"lurker burrows")
	var ship=sim.actors[sim.spawn(11,0,508)]
	var tank2=sim.actors[sim.spawn(5,0,509)]
	sim.selected.assign([tank.id,tank2.id])
	sim.command(ship.cell)
	advance(sim,2)
	check(ship.occupied==8 and ship.passengers.size()==2 and tank.hidden,"tank slot widths")
	check(not sim.selected.has(tank.id) and sim.ground[507]<0 and not sim.can_target(other,tank),"remove from grid, selection and targeting")
	check(not sim.Cargo.order(sim,marine.id,ship.id),"no overbooking")
	sim.selected.assign([ship.id])
	sim.command(520,"move")
	advance(sim,24)
	check(ship.cell!=508 and tank.cell==ship.cell,"passenger tracks moving dropship")
	sim.blocked.fill(1)
	field.action("unload")
	check(ship.occupied==8 and tank.hidden,"blocked drop preserves passengers")
	sim.blocked.fill(0)
	field.action("unload")
	check(not ship.occupied and not tank.hidden and tank.cell!=tank2.cell and sim.ground[tank.cell]==tank.id,"unload onto distinct cells")
	var overlord=sim.actors[sim.spawn(42,0,marine.cell)]
	check(not sim.Cargo.order(sim,marine.id,overlord.id),"ventral sacs required")
	sim.apply_level(0,sim.upgrades[first+24],1)
	check(sim.Cargo.order(sim,marine.id,overlord.id),"overlord accepts passenger")
	advance(sim,2)
	sim.remove_actor(overlord)
	check(marine.hp==0 and overlord.passengers.is_empty(),"cargo dies with carrier")
	var bunker=sim.actors[sim.spawn(125,0,821)]
	var guard=sim.actors[sim.spawn(0,0,823)]
	var target=sim.actors[sim.spawn(0,1,825)]
	var worker=sim.actors[sim.spawn(7,0,824)]
	check(not sim.Cargo.order(sim,worker.id,bunker.id),"bunker rejects worker")
	sim.selected.assign([guard.id])
	sim.command(bunker.cell)
	advance(sim,2)
	check(guard.carrier==bunker.id and sim.gun_for(guard,target).range==guard.data.ground.range+32,"bunker occupancy and range")
	advance(sim,28)
	check(guard.fired>=0 and target.hp<target.data.hp*256,"bunker fires from cover")
	sim.remove_actor(bunker)
	check(guard.hp>0 and guard.carrier<0 and not guard.hidden and sim.ground[guard.cell]==guard.id,"surviving garrison")
	field.restart()
	check(scene.sim.level(0,first+7)==0 and scene.sim.actors.is_empty(),"clean restart")

	# Exercise the controller's live orders on the empty field after a restart.
	sim=scene.sim
	sim.blocked.fill(0)
	var silo=sim.actors[sim.spawn(108,1,160)]
	var spotter=sim.actors[sim.spawn(1,1,402)]
	var victim=sim.actors[sim.spawn(0,0,409)]
	var bystander=sim.actors[sim.spawn(0,0,414)]
	silo.warhead=true
	controller.start_strike(sim,spotter.id,victim.cell,silo.id)
	controller.update_strikes(sim)
	check(not silo.warhead and spotter.order=="designate" and sim.last_ping==409,"launch consumes missile and warns")
	sim.set_order(spotter,"hold")
	controller.update_strikes(sim)
	check(controller.strikes.is_empty() and victim.hp>0,"interrupted designation cancels impact")
	silo.warhead=true
	controller.start_strike(sim,spotter.id,victim.cell,silo.id)
	controller.update_strikes(sim)
	sim.tick+=14*24-1
	controller.update_strikes(sim)
	check(victim.hp>0 and not controller.strikes.is_empty(),"no premature detonation")
	sim.tick+=1
	controller.update_strikes(sim)
	check(victim.hp<=0 and bystander.hp>0 and controller.strikes.is_empty(),"impact radius and one-shot cleanup")

func briefing(field,id: String) -> void:
	var rt=field.sim.campaign_runtime
	check(field.intro.active and rt.intro_ms>60000,id+" native briefing")
	var key := InputEventKey.new()
	key.pressed=true
	key.keycode=KEY_RIGHT
	field._input(key)
	field._process(0.12)
	check(field.intro.elapsed>0 and field.intro.speaker>=0 and not field.intro.line.is_empty(),id+" speaking slot and subtitles")
	check(not field.dialogue.is_empty() and field.dialogue[0].playing and field.dialogue[0].stream.get_length()>0,id+" voice playback")
	key.keycode=KEY_SPACE
	field._input(key)
	var now: float=field.intro.elapsed
	field._process(1.0)
	check(field.paused and field.intro.elapsed==now and field.sim.tick==0,id+" paused timeline")
	key.keycode=KEY_R
	field._input(key)
	check(field.intro.active and field.intro.elapsed==0 and not field.paused,id+" replay")
	key.keycode=KEY_ENTER
	field._input(key)
	check(not field.intro.active and field.sim.tick==0 and not field.paused,id+" briefing exits at tick zero")
	field.process_dialogue()
	if id=="SC-C0194":
		check(rt.cues.is_empty() and field.dialogue.size()>=2 and field.dialogue[1].playing,id+" opening sound effect after briefing")
	field.paused=true

func run() -> void:
	var args := OS.get_cmdline_user_args()
	var folder := args[0]
	var scene=load("res://player.tscn" if "player" in args else "res://studio.tscn").instantiate()
	root.add_child(scene)
	await process_frame
	for id in ["SC-C0409","SC-C0194","SC-C0225","BW-C0124","SC-C0430","SC-C0176","BW-C0704","BW-C0720","BW-C0260"]:
		if args.size()>2 and id not in args:
			continue
		var m := PC.Scenario.new()
		var raw := FileAccess.get_file_as_bytes(folder.path_join(id+".chk"))
		check(m.load_data(raw,id,id)=="",id+" CHK")
		var art := PC.Atlas.new()
		var path := folder.path_join(id.left(2)+str(m.tileset)+".json")
		check(art.decode(JSON.parse_string(FileAccess.get_file_as_string(path))),id+" art")
		var audio_path := folder.path_join(id+".audio")
		var voiced: bool=id in ["SC-C0194","BW-C0124","SC-C0409"] and (FileAccess.file_exists(audio_path) or FileAccess.file_exists(audio_path+".ima"))
		if voiced and not FileAccess.file_exists(audio_path):
			check(PC.Audio.install(m,JSON.parse_string(FileAccess.get_file_as_string(audio_path+".ima"))),id+" local audio bank")
		elif voiced:
			var audio: Dictionary=JSON.parse_string(FileAccess.get_file_as_string(audio_path))
			var packet := PC.Audio.encode(audio)
			check(packet.size()==audio.size() and PC.Audio.install(m,packet),id+" encode mission sounds")
			check(not PC.Audio.install(m,{"1":[48000,"AAAA"]}) and m.audio_streams.size()==audio.size(),id+" atomic audio validation")
		# The catalog shares a validated atlas between maps of the same terrain.
		var loaded := PC.unpack(PC.capture(m,art,1),art)
		scene.begin_match({},loaded.map,loaded.art)
		scene.battlefield.paused=true
		check(scene.sim!=null and scene.sim.campaign_runtime!=null,id+" starts")
		check(scene.sim.winner<0 and scene.sim.campaign_runtime.scripted,id+" scripted ending")
		await process_frame
		if voiced:
			check(loaded.map.audio_streams.size()==m.audio_streams.size(),id+" PC project audio round trip")
			briefing(scene.battlefield,id)
		match id:
			"SC-C0409":
				var rt=scene.sim.campaign_runtime
				check(rt.can_skip_tutorial and rt.intro.filter(func(c): return c.op==8).size()==6,"skip option keeps all six tutorial lines")
				var choices=[{"group":0,"name":"Terran tutorial"},{"group":2,"name":"Terran01"},{"group":0,"name":"Terran01 / First mission"}]
				choices=JSON.parse_string(JSON.stringify(choices))
				check(rt.tutorial_target(choices,0)==2 and rt.tutorial_target(choices.slice(0,2),0)==-1,"tutorial only routes to matching campaign")
			"SC-C0194": wasteland(scene)
			"SC-C0225": desperate_alliance(scene)
			"BW-C0124": battle_of_braxis(scene)
			"BW-C0260":
				var rt=scene.sim.campaign_runtime
				var choices=[{"group":2,"name":"Terran04 / Test"},{"group":0,"name":"Terran05a"},
					{"group":2,"name":"Terran05a / Test"},{"group":2,"name":"Terran05b / Test"}]
				choices=JSON.parse_string(JSON.stringify(choices))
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
		if id in ["SC-C0225","BW-C0124"]:
			laboratory(scene,id.begins_with("BW"))
		scene.toggle_test()
		await process_frame
		print("Verified ",id," ",checks," checks")
	scene.queue_free()
	await process_frame
	print("PC campaign ",args[1]," ",checks," checks, ",failures," failed. Native RTSScenario = ",ClassDB.class_exists("RTSScenario"))
	quit(1 if failures else 0)
