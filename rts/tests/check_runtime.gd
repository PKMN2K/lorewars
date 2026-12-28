# SPDX-License-Identifier: MIT
extends SceneTree
const Battle := preload("res://match.gd")
const Model := preload("res://model.gd")
const Example := preload("res://example.gd")
const Rules := preload("res://runtime/rules.gd")
var checks := 0
var failures := 0

func check(ok: bool,what: String) -> void:
	checks+=1
	if not ok:
		failures+=1
		push_error(what)

func _initialize() -> void:
	call_deferred("run")

func find(b,kind: int,team:=0) -> int:
	for a in b.actors:
		if a.hp>0 and a.team==team and a.type==kind:
			return a.id
	return -1

func count(b,kind: int,team:=0) -> int:
	var total := 0
	for a in b.actors:
		if a.hp>0 and a.team==team and a.type==kind:
			total+=1
	return total

func play(b,n: int) -> void:
	for i in n:
		b.step()

func field(race:=1):
	var b := Battle.new({},null,null,race)
	b.ai_enabled=false
	return b

func check_harvesting() -> void:
	var b=field()
	var worker: int=find(b,7)
	check(b.actors[worker].order=="mine","automatic harvesting")
	play(b,70)
	check(b.credits[0]==50,"no passive income or payment before unloading")
	play(b,180)
	check(b.credits[0]>50 and (b.credits[0]-50)%8==0,"delivered minerals")
	var patch: int=find(b,176,11)
	for a in b.actors:
		if a.team==0 and a.data.worker:
			b.set_order(a,"idle")
			a.cargo=0
	b.actors[patch].stock=5
	b.set_order(b.actors[worker],"mine",-1,patch)
	var start: int=b.credits[0]
	play(b,200)
	check(not b.live(patch) and b.credits[0]==start+5,"last partial load and exhaustion")
	check(b.actors[worker].mine!=patch,"switch resource after depletion")
	var gas: int=find(b,188,11)
	var geyser: int=b.actors[gas].cell
	check(not b.harvestable(b.actors[worker],b.actors[gas]),"gas requires structure")
	b.credits[0]=300
	b.types[110].time=25
	check(b.build(worker,110,geyser),"build refinery on geyser")
	play(b,160)
	var refinery := find(b,110)
	check(refinery>=0 and b.actors[refinery].left==0,"refinery completes")
	if refinery>=0:
		b.actors[refinery].stock=0
		b.set_order(b.actors[worker],"mine",-1,refinery)
		play(b,150)
		check(b.gas[0]>=2,"depleted geyser still delivers reduced gas")
		b.remove_actor(b.actors[refinery])
		check(b.actors[b.ground[geyser]].type==188,"restore underlying geyser")

func check_queues() -> void:
	var b=field()
	var base := find(b,106)
	b.credits[0]=800
	for i in 5:
		check(b.produce(0,7,base),"queue slot "+str(i))
	check(not b.produce(0,7,base) and b.credits[0]==550,"sixth rejected without charge")
	check(b.cancel(base) and b.credits[0]==600 and b.used[0]==16,"refund and release supply")
	var rally := b.cell(Vector2i(12,16))
	b.selected=[base]
	b.command(rally)
	play(b,299)
	check(count(b,7)==4,"no early spawn")
	play(b,1)
	check(count(b,7)==5 and b.actors[-1].goal==rally,"timed spawn and rally")
	b.credits[0]=800
	var new_base: int=b.spawn(106,0,b.cell(Vector2i(12,9)))
	b.recount()
	check(b.produce(0,7,base) and b.produce(0,7,base),"refill")
	check(b.global_train(7,b.start) and b.actors[new_base].queue.size()==1,"master build uses next producer")
	b.capacity[0]=b.used[0]
	var money: int=b.credits[0]
	check(not b.produce(0,7,new_base) and b.credits[0]==money,"supply cap")
	check(not b.produce(0,7,find(b,154,1)),"cannot use an opposing structure")
	check(not b.produce(0,0,base),"invalid producer")
	b=field(0)
	var hatchery := find(b,131)
	check(count(b,35)==3 and not b.produce(0,37,hatchery),"larva cap and tech prerequisite")
	b.spawn(142,0,b.cell(Vector2i(12,19)))
	check(b.produce(0,37,hatchery) and b.used[0]==10,"paired egg supply reservation")
	play(b,420)
	check(count(b,37)==2 and count(b,35)==3 and b.used[0]==10,"paired hatch and larva regeneration")

func check_builders() -> void:
	var b=field()
	var w := find(b,7)
	b.credits[0]=500
	var pos: int=b.cell(Vector2i(12,18))
	check(not b.build(w,109,b.start) and b.credits[0]==500,"overlap rejected")
	check(b.build(w,109,pos),"valid build site")
	check(not b.build(w+1,109,pos),"reserve walking worker site")
	check(b.cancel(w) and b.credits[0]==500 and b.sites.is_empty(),"cancel before foundation")
	b.build(w,109,pos)
	play(b,120)
	var id := find(b,109)
	check(id>=0 and b.actors[id].left>0,"SCV starts foundation")
	if id>=0:
		b.selected=[w]
		b.command(b.start,"stop")
		var left: int=b.actors[id].left
		play(b,48)
		check(b.actors[id].left==left,"SCV leaving pauses construction")
		b.command(pos)
		play(b,left+5)
		check(b.actors[id].left==0 and b.capacity[0]==36,"SCV resumes and supply activated")
		b.actors[id].hp-=100*256
		b.command(pos)
		play(b,150)
		check(b.actors[id].hp==b.actors[id].data.hp*256,"mechanical repair")
	b=field(2)
	w=find(b,64)
	b.credits[0]=500
	check(not b.build(w,160,pos),"unpowered Gateway denied")
	b.types[156].time=90
	check(b.build(w,156,pos),"pylon outside power field")
	play(b,75)
	check(find(b,156)>=0 and b.actors[w].order!="construct","probe leaves warp-in")
	play(b,90)
	check(b.build(w,160,b.cell(Vector2i(11,14))),"powered Gateway allowed")
	b=field(0)
	w=find(b,41)
	b.credits[0]=500
	check(b.site_error(0,142,b.cell(Vector2i(19,18)),false)!="","creep gate")
	check(b.build(w,142,pos),"pool allowed on creep")
	play(b,130)
	id=find(b,142)
	check(not b.live(w) and id>=0 and b.used[0]==6,"drone consumed")
	if id>=0:
		check(b.cancel(id) and count(b,41)==4 and b.used[0]==8,"cancel mutation returns drone")

func check_orders() -> void:
	var b=field()
	var id: int=b.spawn(0,0,b.cell(Vector2i(17,12)))
	var enemy: int=b.spawn(0,1,b.cell(Vector2i(18,13)))
	var a: Dictionary=b.actors[id]
	var victim: Dictionary=b.actors[enemy]
	b.reveal()
	b.selected=[id]
	b.command(b.cell(Vector2i(17,7)),"move")
	b.command(b.cell(Vector2i(19,7)),"move",true)
	play(b,54)
	check(a.cell==b.cell(Vector2i(19,7)) and victim.hp==40*256,"plain move bypasses combat and follows waypoints")
	b.command(b.cell(Vector2i(25,7)),"move")
	play(b,160)
	check(b.point(a.cell).x>=23,"path crosses bridge")
	var air: int=b.spawn(42,0,b.cell(Vector2i(21,13)))
	check(b.actors[air].cell==b.cell(Vector2i(21,13)) and b.blocked[b.actors[air].cell],"flight over water")
	check(b.gun_for(b.actors[find(b,7)],b.actors[air]).is_empty(),"ground-only weapon")
	b=field()
	id=b.spawn(0,0,b.cell(Vector2i(15,8)))
	enemy=b.spawn(0,1,b.cell(Vector2i(18,8)))
	b.reveal()
	b.selected=[id]
	b.command(b.actors[enemy].cell)
	play(b,1)
	check(b.actors[enemy].hp==34*256,"focus fire")
	play(b,14)
	check(b.actors[enemy].hp==34*256,"cooldown")
	play(b,1)
	check(b.actors[enemy].hp==28*256,"next shot")
	var shielded: Dictionary=b.actors[b.spawn(65,1,b.cell(Vector2i(20,13)))]
	b.hit(shielded,10*256,1)
	check(shielded.shield==50*256 and shielded.hp==100*256,"shields absorb damage before armor")
	shielded.shield=0
	b.hit(shielded,11*256,1)
	check(shielded.hp==95*256,"armor then explosive size scaling")
	b.hit(shielded,256,3)
	check(shielded.hp==95*256-128,"half point minimum")
	for i in 23:
		b.spawn(0,0,b.cell(Vector2i(11,8)))
	b.select_box(Rect2i(0,0,b.width,b.height),0)
	check(b.selected.size()==18,"N64 group size")
	b.control_group(0,true)
	b.remove_actor(b.actors[b.selected[0]])
	b.selected.clear()
	b.control_group(0,false)
	check(b.selected.size()==17,"recall skips casualties")
	b.remove_actor(b.actors[find(b,154,1)])
	b.step()
	check(b.winner==0,"last opposing building destroyed")

func check_opponents() -> void:
	for race in 3:
		var sim := Battle.new({},null,null,race)
		var other: int=sim.races[1]
		play(sim,5600)
		check(count(sim,Rules.BARRACKS[other],1)>0,"CPU production building for race "+str(other))
		check(count(sim,Rules.SOLDIER[other],1)>0 or sim.winner==1,"CPU can train combat units for race "+str(other))

func check_combat_and_power() -> void:
	var b=field(2)
	var py: int=b.spawn(156,0,b.cell(Vector2i(12,18)))
	var gate: int=b.spawn(160,0,b.cell(Vector2i(12,14)))
	b.credits[0]=500
	b.step()
	check(b.produce(0,65,gate),"train at powered structure")
	b.remove_actor(b.actors[py])
	play(b,12)
	var left: int=b.actors[gate].queue[0].left
	play(b,36)
	check(b.actors[gate].disabled and b.actors[gate].queue[0].left==left,"power loss suspends training")
	b.spawn(156,0,b.cell(Vector2i(12,18)))
	play(b,24)
	check(not b.actors[gate].disabled and b.actors[gate].queue[0].left<left,"power restoration resumes training")
	var ally: int=b.spawn(0,0,b.cell(Vector2i(15,8)))
	var foe: int=b.spawn(0,1,b.cell(Vector2i(19,8)))
	b.reveal()
	b.selected=[ally]
	b.command(b.cell(Vector2i(25,8)),"attack")
	play(b,14) # Finish the first diagonal step before firing.
	check(b.actors[foe].hp<40*256,"attack move engages enemies")
	b.actors[foe].cloak=true
	b.reveal()
	check(not b.visible(b.actors[foe]) and not b.can_target(b.actors[ally],b.actors[foe]),"cloak hides target")
	b.spawn(42,0,b.cell(Vector2i(16,8)))
	b.reveal()
	check(b.visible(b.actors[foe]) and b.can_target(b.actors[ally],b.actors[foe]),"detector restores target")
	b.command(b.start,"hold")
	var location: int=b.actors[ally].cell
	play(b,15)
	check(b.actors[ally].cell==location,"hold position")
	var splash := Rules.gun(8,128,18)
	splash.effect=3
	splash.radii=[10,32,64]
	var neighbor: int=b.spawn(0,1,b.cell(Vector2i(18,8)))
	b.shoot(b.actors[ally],b.actors[foe],splash)
	check(b.actors[neighbor].hp<40*256,"splash damage")

func run() -> void:
	check_combat_and_power()
	check_opponents()
	check_harvesting()
	check_queues()
	check_builders()
	check_orders()
	var editor=load("res://studio.tscn").instantiate()
	var player=load("res://player.tscn").instantiate()
	root.add_child(editor)
	root.add_child(player)
	await process_frame
	editor._demo_chk()
	editor.set_unit_field(7,2)
	var original=editor.map.encode()
	editor.toggle_test()
	player.begin_match({},editor.map,null)
	editor.battlefield.paused=true
	player.battlefield.paused=true
	await process_frame
	await process_frame
	check(editor.sim!=null and player.sim!=null and editor.sim.actors==player.sim.actors,"both front ends load same edited CHK")
	check(editor.sim.actors[0].type==7,"unsaved unit edits active in F5")
	check(editor.battlefield.buttons.size()>5 and player.battlefield.buttons.size()>5,"headless HUD commands")
	for b in [editor.sim,player.sim]:
		b.selected=[0]
		b.command(430)
		play(b,80)
	check(editor.sim.actors==player.sim.actors and editor.sim.tick==player.sim.tick,"same command stream and ticks")
	editor.battlefield.restart()
	check(editor.sim.tick==0 and editor.sim!=player.sim,"restart resets private session")
	editor.toggle_test()
	check(editor.map.encode()==original and editor.dirty,"preserve edited draft after test")
	player.battlefield.leave()
	var patch := OS.get_user_data_dir().path_join("test-"+str(Time.get_ticks_usec())+".lwpatch")
	check(editor.map.save_as(patch,false),"export test patch")
	player._demo_chk()
	player._load_patch(patch)
	check(player.sim!=null and player.sim.actors[0].type==7 and not player.dirty,"standalone patch starts on the correct source")
	DirAccess.remove_absolute(patch)
	player.battlefield.leave()
	player.practice()
	check(player.sim.melee and player.standalone,"player training launch")
	player.battlefield.paused=true
	var field_view=player.battlefield
	var w := find(player.sim,7)
	var click := InputEventMouseButton.new()
	click.button_index=MOUSE_BUTTON_LEFT
	click.pressed=true
	click.position=field_view.pos_at(player.sim.actors[w].cell)
	field_view._input(click)
	click.pressed=false
	field_view._input(click)
	check(player.sim.selected==[w],"select worker from field")
	field_view.action("master")
	check(field_view.actions().any(func(option):return option[1]=="build"),"master construction menu")
	var old_tick: int=player.sim.tick
	field_view._process(0.125)
	check(player.sim.tick==old_tick,"pause freezes clock")
	field_view.action("pause")
	field_view._process(0.125)
	check(player.sim.tick==old_tick+3,"fixed clock advances three frames")
	var path := OS.get_user_data_dir().path_join("runtime-"+str(Time.get_ticks_usec())+".lorewars")
	var sample := Model.fresh()
	sample.types[1].damage=27
	check(Model.write_project(path,sample),"prepare local project")
	player.battlefield.leave()
	player.load_file(path)
	check(player.sim.sandbox and player.sim.types[1].ground.damage==27,"player accepts editor statistics")
	DirAccess.remove_absolute(path)
	editor.queue_free()
	player.queue_free()
	await process_frame
	print("Gameplay: ",checks," checks, ",failures," failed. Native RTSScenario = ",ClassDB.class_exists("RTSScenario"))
	quit(1 if failures else 0)
