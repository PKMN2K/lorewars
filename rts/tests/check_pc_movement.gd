# SPDX-License-Identifier: MIT
# The real disc columns and movement clips are exercised on small controlled
# maps. No fixture, raw animation program or game artwork is checked in.
extends SceneTree

const PC := preload("res://standalone/pc_map.gd")
const Motion := preload("res://runtime/pc_motion.gd")
const Combat := preload("res://runtime/combat.gd")
const Bank := preload("res://pc_animation.gd")
var checks := 0
var failures := 0
var disc: String
var sim
var field
var art

func check(ok: bool,label: String) -> void:
	checks+=1
	if not ok:
		failures+=1
		push_error(disc+" "+label)

func _initialize() -> void:
	call_deferred("run")

func fresh() -> void:
	field.restart()
	field.paused=true
	sim=field.sim
	sim.ai_enabled=false
	sim.blocked.fill(0)
	sim.motion.paths.masks.fill(65535)
	sim.unbuildable.fill(0)
	sim.vision.fill(1)
	sim.seen.fill(1)

func unit(kind: int,x: int,y: int) -> Dictionary:
	var id: int=sim.spawn(kind,0,sim.cell(Vector2i(x,y)))
	check(id>=0,"spawn "+str(kind))
	return sim.actors[id]

func step(n: int) -> void:
	for i in n:
		sim.step()

func timing() -> void:
	fresh()
	var marine := unit(0,4,4)
	var start := Combat.center(sim,marine)
	var origin: int=marine.cell
	sim.set_order(marine,"move",origin+3)
	step(1)
	check(Combat.center(sim,marine)==start+Vector2i(4*256,0),"first stride without a tile jump")
	check(marine.cell==origin and sim.ground[origin]==marine.id,"reservation stays until boundary")
	check(art.native.actor_pose(marine,sim.tick).state=="move","in-cell walking pose")
	step(3)
	check(marine.cell==origin+1 and sim.ground[origin]==-1 and sim.ground[origin+1]==marine.id,"transfer on boundary")
	step(18)
	check(marine.order=="move" and marine.cell==origin+3,"finish inside destination tile")
	step(3)
	check(marine.order=="idle" and Combat.center(sim,marine)==start+Vector2i(96*256,0),"stop at center")
	sim.set_order(marine,"move",origin+5)
	step(2)
	sim.set_order(marine,"hold")
	var paused_at := Combat.center(sim,marine)
	step(8)
	check(paused_at==start+Vector2i(104*256,0) and Combat.center(sim,marine)==paused_at,"hold without snapping")
	sim.set_order(marine,"move",origin)
	step(1)
	check(Combat.center(sim,marine)==paused_at and marine.body_facing.y!=0,"turn before reversal")
	step(34)
	check(Combat.center(sim,marine)==start,"complete return")
	var ling := unit(37,4,8)
	var z := Combat.center(sim,ling)
	var reaver := unit(83,4,12)
	var p := Combat.center(sim,reaver)
	sim.set_order(ling,"move",ling.cell+18)
	sim.set_order(reaver,"move",reaver.cell+18)
	step(2)
	check(Combat.center(sim,reaver)==p and reaver.stuck==0,"stationary lead-in")
	step(5)
	check(absi(Combat.center(sim,ling).x-z.x-39*256)<32,"seven variable Zergling steps")
	check(Combat.center(sim,reaver)==p+Vector2i(9*256,0),"Reaver walk advances by pose")
	z=Combat.center(sim,ling)
	sim.apply_level(0,sim.upgrades[sim.Book.FIRST+27],1)
	step(7)
	check(absi(Combat.center(sim,ling).x-z.x-39*384)<32,"live Metabolic Boost and stride loop")
	marine.stim_until=sim.tick+6
	sim.set_order(marine,"move",origin-2)
	step(1)
	check(start.x-Combat.center(sim,marine).x==6*256,"stim movement")
	marine.status.ensnared=sim.tick+48
	step(1)
	check(start.x-Combat.center(sim,marine).x==9*256,"ensnare and stim")

func targeting() -> void:
	fresh()
	var rifle := unit(0,4,4)
	var target := unit(0,10,4)
	# Two 17-pixel bodies, with eight pixels on either side of center.
	check(sim.gap(rifle,target)==176,"initial body separation")
	sim.set_order(rifle,"move",rifle.cell+4)
	step(1)
	check(sim.gap(rifle,target)==172 and sim.gap(target,rifle)==172,"ranged distance within a tile")
	step(10)
	check(sim.gap(rifle,target)>rifle.data.ground.range,"outside range after 44 pixels")
	step(1)
	check(sim.gap(rifle,target)==rifle.data.ground.range,"exact rifle range after 48 pixels")
	rifle.kin.pos.x-=1
	check(sim.gap(rifle,target)>rifle.data.ground.range,"one fixed-point unit outside range")
	rifle.kin.pos.x+=1
	var walker := unit(0,8,16)
	var start := Combat.center(sim,walker)
	sim.set_order(walker,"move",walker.cell+6*(sim.width+1))
	step(10)
	check(absf(Vector2(Combat.center(sim,walker)-start).length()/256.0-40.0)<0.1,"diagonal distance budget")
	fresh()
	var siege := unit(30,6,6)
	target=unit(0,9,6)
	target.team=1
	target.disabled=true
	var edge := Combat.center(sim,target)-Vector2i(9*256,0)
	target.kin={"pos":edge-Vector2i.RIGHT,"cell":target.cell,"goal":-1,"done":false}
	sim.update_zones()
	check(sim.gap(siege,target)<siege.data.ground.min and sim.acquire(siege)==-1,"inside minimum siege range")
	target.kin.pos=edge
	check(sim.gap(siege,target)==siege.data.ground.min and sim.acquire(siege)==target.id,"exact minimum siege range")

func contact() -> void:
	fresh()
	var ling := unit(37,6,6)
	var victim := unit(0,7,6)
	victim.team=1
	victim.disabled=true
	var origin := Combat.center(sim,ling)
	check(sim.gap(ling,victim)==17 and sim.gap(victim,ling)==17,"adjacent tiles outside claw range")
	sim.set_order(ling,"hold")
	step(8)
	check(ling.fired<0 and Combat.center(sim,ling)==origin,"hold cannot strike across a gap")
	sim.set_order(ling,"attack",victim.cell,victim.id)
	step(1)
	check(ling.fired<0 and sim.gap(ling,victim)==15,"close before attacking")
	check(Combat.center(sim,ling)==origin+Vector2i(2*256,0) and sim.ground[ling.cell]==ling.id,"stop inside the reserved tile")
	step(12)
	check(ling.fired>0 and victim.hp<victim.data.hp*256,"land a melee hit")
	# Move the target inside the same tile and require a second approach.
	victim.kin={"pos":Combat.center(sim,victim)+Vector2i(6*256,0),"cell":victim.cell}
	step(10)
	check(Combat.center(sim,ling)==origin+Vector2i(8*256,0),"follow a moving edge without changing cells")
	var at := Combat.center(sim,ling)
	check(Combat.impact_gap(sim,ling,at+Vector2i(0,16*256)).y==5*256,"splash at bottom edge")
	check(Combat.impact_gap(sim,ling,at-Vector2i(0,16*256)).y==12*256,"splash at top edge")
	fresh()
	var zealot := unit(65,6,7)
	victim=unit(0,6,6)
	victim.disabled=true
	victim.team=1
	check(sim.gap(zealot,victim)==17,"asymmetric top edge")
	sim.set_order(zealot,"attack",victim.cell,victim.id)
	step(24)
	check(zealot.fired>0 and sim.gap(zealot,victim)==15,"turn and close vertically")
	fresh()
	var worker := unit(7,6,6)
	victim=unit(0,7,7)
	victim.team=1
	victim.disabled=true
	check(sim.gap(worker,victim)>worker.data.ground.range,"diagonal gap")
	sim.set_order(worker,"attack",victim.cell,victim.id)
	step(24)
	check(worker.fired>0 and sim.gap(worker,victim)<=worker.data.ground.range,"diagonal worker attack")
	fresh()
	ling=unit(37,6,6)
	var depot := unit(109,8,6)
	depot.team=1
	check(sim.gap(ling,depot)==19,"depot body differs from placement footprint")
	sim.set_order(ling,"attack",depot.cell,depot.id)
	step(16)
	check(ling.fired>0 and sim.gap(ling,depot)==15,"approach the edge of a building")
	fresh()
	ling=unit(37,6,6)
	victim=unit(0,7,6)
	# Last stride intersects the last walk column of the attacker's tile.
	sim.motion.paths.masks[ling.cell]=0x7777
	check(sim.motion.contact(sim,ling,victim,ling.cell,15).x<0,"blocked final stride")
	sim.motion.paths.masks[ling.cell]=65535
	check(sim.motion.contact(sim,ling,victim,ling.cell,15).x>=0,"open final stride")

func momentum() -> void:
	fresh()
	var ship := unit(11,3,6)
	var accel := 30 if disc=="SC" else 17
	var top := 960 if disc=="SC" else 1133
	var start := Combat.center(sim,ship)
	sim.set_order(ship,"move",ship.cell+36)
	step(10)
	check(Combat.center(sim,ship)==start+Vector2i(55*accel,0),"edition-specific acceleration")
	step(64)
	check(ship.kin.velocity==top,"edition-specific cruise speed")
	var at_speed := Combat.center(sim,ship)
	step(24)
	check(Combat.center(sim,ship)==at_speed+Vector2i(24*top,0),"fractional speed carries between cells")
	var target := Motion.center(sim,ship.goal)
	var braking := false
	var overshoot := false
	for i in 340:
		sim.step()
		if ship.kin.velocity>0 and ship.kin.velocity<top:
			braking=true
		if ship.kin.pos.x>target.x:
			overshoot=true
		if ship.order=="idle":
			break
	check(braking and not overshoot and Combat.center(sim,ship)==target,"brake and stop")
	var overlord := unit(42,2,12)
	sim.set_order(overlord,"move",overlord.cell+30)
	step(20)
	check(overlord.kin.velocity==213,"fractional Overlord cruise")
	sim.apply_level(0,sim.upgrades[sim.Book.FIRST+26],1)
	step(24)
	check(overlord.kin.velocity==853,"Pneumatized Carapace")
	var tank := unit(5,6,19)
	sim.set_order(tank,"move",tank.cell+5)
	step(1)
	check(sim.motion.paths.revision==sim.nav_revision,"ground cache")
	sim.set_order(tank,"hold")
	var landing := Combat.center(sim,tank)
	check(sim.Cargo.order(sim,tank.id,ship.id),"transport order")
	sim.mark(ship,false)
	ship.cell=tank.cell
	sim.mark(ship,true)
	step(2)
	check(tank.carrier==ship.id and tank.kin.is_empty(),"boarding clears old trajectory")
	sim.Cargo.unload(sim,ship.id)
	check(not tank.hidden and Combat.center(sim,tank)!=landing and Combat.center(sim,tank)==Motion.center(sim,tank.cell),"unload uses new position")

func wall(opening: int) -> void:
	for y in sim.height:
		var i: int=sim.cell(Vector2i(12,y))
		# All but one column are open. A majority vote would permit crossing.
		sim.motion.paths.masks[i]=0xdddd if y!=10 else opening
	sim.nav_revision+=1

func terrain() -> void:
	fresh()
	var trapped := unit(37,4,4)
	var diagonal: int=trapped.cell+sim.width+1
	sim.blocked.fill(1)
	sim.blocked[trapped.cell]=0
	sim.blocked[diagonal]=0
	sim.set_order(trapped,"move",diagonal)
	step(24)
	check(sim.point(trapped.cell)==Vector2i(4,4),"no diagonal corner cutting")
	fresh()
	wall(0x0ff0)
	var small := unit(37,6,10)
	var large := unit(39,6,18)
	var fly := unit(8,6,18)
	check(small.data.clearance==Vector2i(2,2) and large.data.clearance==Vector2i(5,4),"unit footprints")
	for a in [small,large,fly]:
		sim.set_order(a,"move",a.cell+12)
	step(110)
	check(sim.point(small.cell).x==18,"two-row passage fits Zergling")
	check(sim.point(large.cell).x==6,"same gap excludes Ultralisk")
	check(sim.point(fly.cell).x==18,"aircraft ignores terrain")
	fresh()
	wall(0xdddd)
	var marine := unit(0,6,10)
	sim.set_order(marine,"move",marine.cell+10)
	step(18)
	check(sim.point(marine.cell).x==6,"blocked column prevents tunneling")
	wall(0xffff)
	step(98)
	check(sim.point(marine.cell).x==16,"reopened route after revision")
	fresh()
	var walker := unit(0,4,10)
	var goal: int=walker.cell+14
	sim.set_order(walker,"move",goal)
	step(12)
	var building := unit(109,10,10)
	var deviation := false
	var collision := false
	for i in 165:
		sim.step()
		if sim.point(walker.cell).y!=10:
			deviation=true
		if sim.footprint(building.type,building.cell).has_point(sim.point(walker.cell)):
			collision=true
	check(deviation and not collision and walker.cell==goal,"replan around a new building")
	fresh()
	var stationary := unit(0,10,10)
	walker=unit(0,4,10)
	sim.set_order(walker,"move",goal)
	step(155)
	check(walker.cell==goal and sim.ground[stationary.cell]==stationary.id,"bypass occupied ground tile")
	var grid=sim.motion.paths.grid_for(sim,walker.data.clearance)
	check(not grid.is_point_solid(Vector2i(42,42)),"temporary reservations released")

func placed(kind: int,at: int,offset: Vector2i) -> Dictionary:
	var p := Motion.center(sim,at)+offset*Motion.FP
	var id: int=sim.spawn(kind,0,at,-1,p)
	check(id>=0 and Motion.position(sim,sim.actors[id])==p,"preserve legal pixel placement "+str(offset))
	return sim.actors[id]

func separated(group: Array) -> bool:
	var layers := [[],[]]
	for a in group:
		var body := Motion.Crowd.bounds(a.data,Motion.position(sim,a))
		var plane: Array=layers[int(a.data.flying)]
		for other in plane:
			if body.intersects(other):
				return false
		plane.append(body)
	return true

func crowds() -> void:
	fresh()
	var at: int=sim.cell(Vector2i(7,9))
	var group := []
	for offset in [Vector2i(-8,-12),Vector2i(8,-12),Vector2i(-8,4),Vector2i(8,4)]:
		group.append(placed(37,at,offset))
	check(sim.occupants(at).size()==4 and separated(group),"four touching bodies share a cell")
	var caster := unit(46,4,8)
	for a in group:
		var aim := Motion.position(sim,a)
		check(sim.who(at,true,aim)==a.id,"pick each co-resident")
		check(sim.powers.target_at(sim,caster,sim.Powers.CONSUME,at,aim)==a.id,"target each co-resident")
		check(sim.motion.crowd.fits(sim,a.data,aim,a.id),"edge contact allowed")
		check(not sim.motion.crowd.fits(sim,a.data,aim+Vector2i.RIGHT*(1 if a.id in [0,2] else -1),a.id),"one subpixel of overlap rejected")
	var picked := Motion.position(sim,group[3])
	sim.select_box(Rect2i(sim.point(at),Vector2i.ONE),-1,false,Rect2i(picked,Vector2i.ONE))
	check(sim.selected==[group[3].id],"drag-select within one tile")
	var large := unit(39,7,9)
	check(large.cell!=at and separated(group+[large]),"displace a larger body")
	var air := unit(8,7,9)
	check(air.cell==at and sim.sky[at]==air.id and sim.occupants(at).size()==5,"independent air traffic")
	sim.remove_actor(group[0])
	check(sim.ground[at]==group[1].id and group[0].id not in sim.occupants(at),"remove one resident")
	sim.set_order(group[1],"move",at+3)
	step(42)
	check(group[1].cell!=at and sim.ground[at]==group[2].id and sim.sky[at]==air.id,"depart without clearing neighbors")
	fresh()
	var left := placed(73,at,Vector2i(-8,0))
	var right := placed(73,at,Vector2i(8,0))
	check(sim.occupants(at).size()==2 and separated([left,right]),"two aircraft in one tile")
	check(sim.motion.crowd.blocker(sim,left,Motion.position(sim,left),Motion.position(sim,right))==right.id,"air collision in tile")
	sim.remove_actor(left)
	check(sim.sky[at]==right.id,"air occupant survives neighbor removal")
	fresh()
	var edge := placed(37,at,Vector2i(14,0))
	var next := Motion.center(sim,at+1)
	check(sim.who(at+1,true,next-Vector2i.RIGHT*14*Motion.FP)==edge.id,"pick across tile boundary")
	check(sim.site_error(0,109,at+2,false)!="","adjacent body obstructs building footprint")
	var start := Motion.position(sim,edge)-Vector2i.RIGHT*32*Motion.FP
	check(sim.motion.crowd.blocker(sim,unit(37,4,9),start,start+Vector2i.RIGHT*64*Motion.FP)==edge.id,"fast sweep cannot tunnel")
	check(sim.motion.crowd.blocker(sim,unit(8,4,9),start,start+Vector2i.RIGHT*64*Motion.FP)<0,"air can fly over body")

func formations() -> void:
	fresh()
	var group := [unit(37,5,9),unit(37,6,9),unit(37,5,10),unit(37,6,10)]
	var at: int=sim.cell(Vector2i(18,10))
	var goal := Motion.center(sim,at)+Vector2i(0,-4)*Motion.FP
	sim.selected.assign([3,2,1,0])
	sim.command(at,"move",false,goal)
	var orders := []
	for a in group:
		check(a.goal==at,"compact order targets shared tile")
		orders.append(a.goal_pos)
	sim.selected.reverse()
	sim.command(at,"move",false,goal)
	for a in group:
		check(a.goal_pos==orders[a.id],"formation independent of selection order")
	var clear := true
	for i in 170:
		sim.step()
		clear=clear and separated(group)
	check(clear,"no overlaps while closing formation")
	for a in group:
		check(a.order=="idle" and Motion.position(sim,a)==orders[a.id],"formation slot reached "+str(a.id))
	check(sim.occupants(at).size()==4,"all four occupy destination")
	sim.command(at+5,"attack")
	var first: Vector2i=group[0].goal_pos
	check(group[0].order=="advance","attack move uses formation")
	sim.command(at+8,"move",true)
	var final_pos: Vector2i=group[0].orders[0][3]
	step(140)
	check(first!=final_pos and Motion.position(sim,group[0])==final_pos,"queued precise destination")

func order_flow() -> void:
	fresh()
	var a := unit(37,9,9)
	sim.selected.assign([a.id])
	var start := Motion.position(sim,a)
	var dest := start+Vector2i(7,3)*Motion.FP
	sim.command(a.cell,"move",false,dest)
	step(12)
	check(Motion.position(sim,a)==dest and a.order=="idle","same cell move")
	sim.command(a.cell,"patrol",false,start)
	var there := false
	var back := false
	for i in 40:
		sim.step()
		if Motion.position(sim,a)==start:
			there=true
		if there and Motion.position(sim,a)==dest:
			back=true
	check(there and back and a.order=="patrol","same cell patrol keeps both endpoints")
	sim.command(a.cell,"hold")
	var held := Motion.position(sim,a)
	step(12)
	check(Motion.position(sim,a)==held,"hold preserves position")

func passage() -> void:
	fresh()
	wall(0x0ff0)
	var group := []
	for y in range(9,12):
		for x in [5,6]:
			var a := unit(37,x,y)
			group.append(a)
			sim.selected.append(a.id)
	sim.command(sim.cell(Vector2i(18,10)),"move")
	var clear := true
	var slots := []
	for a in group:
		slots.append(a.goal_pos)
	for i in 300:
		sim.step()
		clear=clear and separated(group)
	check(clear,"no overlap through single-file passage")
	for a in group:
		check(Motion.position(sim,a)==slots[a.id],"exit passage and regroup "+str(a.id))

# Exercise a full selection in the open and at an entrance only one
# ground body wide. Interleave all three races and both movement planes.
func traffic() -> void:
	for kind in [37,0,65,8,39,-1]:
		for narrow in [false,true]:
			fresh()
			if narrow:
				wall(0x0ff0 if kind==37 else 0xffff)
			var group := []
			for y in [8,10,12]:
				for x in range(1,7):
					var a := unit(kind if kind>=0 else [37,65,0,39,8,73][x-1],x,y)
					sim.selected.append(a.id)
					group.append(a)
			sim.command(sim.cell(Vector2i(21,10)),"move")
			var slots := []
			for a in group:
				slots.append(a.goal_pos)
			var clear := true
			for i in 550:
				sim.step()
				clear=clear and separated(group)
				if group.all(func(a):return a.order=="idle"):
					break
			var label := "full group %d, narrow %s "%[kind,str(narrow)]
			check(clear,label+"no overlap")
			for a in group:
				check(a.order=="idle" and Motion.position(sim,a)==slots[a.id],label+"slot "+str(a.id))

# Seven tiles of single-file terrain between open staging areas.
func corridor(vertical: bool,small: bool) -> void:
	for y in sim.height:
		for x in sim.width:
			var along: int=y if vertical else x
			var across: int=x if vertical else y
			if along>=14 and along<21:
				var i: int=sim.cell(Vector2i(x,y))
				sim.blocked[i]=int(across!=15)
				if across==15 and small:
					sim.motion.paths.masks[i]=0x6666 if vertical else 0x0ff0
	sim.nav_revision+=1

func crossing(kind: int,count: int,vertical: bool,inside:=false) -> void:
	fresh()
	corridor(vertical,kind==37)
	var group := []
	var goals := []
	for direction in [1,-1]:
		sim.selected.clear()
		for i in count:
			var along: int=17-direction*((2 if inside else 7)+i%6)
			var across: int=[15,14,16][i/6]
			var a := unit(kind,across if vertical else along,along if vertical else across)
			group.append(a)
			sim.selected.append(a.id)
		var at := Vector2i(15,17+direction*8) if vertical else Vector2i(17+direction*8,15)
		sim.command(sim.cell(at),"move")
	for a in group:
		goals.append(a.goal_pos)
	var clear := true
	var waited := false
	for tick in 1100:
		sim.step()
		waited=waited or not sim.motion.traffic.waiting.is_empty()
		clear=clear and separated(group)
		if group.all(func(a):return a.order=="idle"):
			break
	var label := "head-on type %d size %d vertical %s inside %s "%[kind,count,str(vertical),str(inside)]
	check(waited and clear,label+"wait without overlap")
	for a in group:
		check(a.order=="idle" and Motion.position(sim,a)==goals[a.id],label+"destination "+str(a.id))
	check(sim.motion.traffic.claims.is_empty() and sim.motion.traffic.waiting.is_empty(),label+"release passage")

func interrupted_crossing() -> void:
	for stop in ["hold","remove","reroute"]:
		fresh()
		corridor(false,true)
		var first := unit(37,10,15)
		var second := unit(37,24,15)
		var end: int=sim.cell(Vector2i(8,15))
		sim.set_order(first,"move",second.cell+2)
		sim.set_order(second,"move",end)
		step(6)
		check(sim.motion.traffic.waiting.has(second.id),"opposing traffic waits before "+stop)
		if stop=="hold":
			sim.set_order(first,"hold")
		elif stop=="remove":
			sim.remove_actor(first)
		else:
			sim.set_order(first,"move",sim.cell(Vector2i(10,11)))
		check(not sim.motion.traffic.claims.has(first.id),"release on "+stop)
		step(210)
		check(second.order=="idle" and Motion.position(sim,second)==Motion.center(sim,end),"clear lane after "+stop)
	fresh()
	corridor(false,true)
	var leader := unit(37,10,15)
	var waiting := unit(37,24,15)
	sim.set_order(leader,"move",waiting.cell+2)
	sim.set_order(waiting,"move",leader.cell-2)
	step(6)
	sim.set_order(waiting,"hold")
	var held := Motion.position(sim,waiting)
	step(120)
	check(Motion.position(sim,waiting)==held and waiting.order=="hold","stop while yielding cancels return")
	check(not sim.motion.traffic.waiting.has(waiting.id),"canceled wait removed")

func crossing_orders() -> void:
	fresh()
	corridor(false,true)
	var leader := unit(37,10,15)
	var follower := unit(37,24,15)
	var end: int=sim.cell(Vector2i(8,15))
	var next: int=sim.cell(Vector2i(8,18))
	sim.set_order(leader,"move",follower.cell+2)
	sim.set_order(follower,"advance",end)
	sim.set_order(follower,"move",next,-1,true)
	step(6)
	check(sim.motion.traffic.waiting.has(follower.id) and follower.orders.size()==1,"attack-move waits with queued order")
	step(300)
	check(follower.order=="idle" and Motion.position(sim,follower)==Motion.center(sim,next),"resume queued order after yielding")

	fresh()
	corridor(false,true)
	leader=unit(37,10,15)
	follower=unit(37,24,15)
	follower.team=1
	sim.relations[1]=false
	sim.relations[8]=false
	sim.set_order(leader,"move",follower.cell+2)
	sim.set_order(follower,"move",leader.cell-2)
	step(6)
	check(sim.motion.traffic.waiting.is_empty() and sim.motion.traffic.claims.size()==2,"enemies do not coordinate routes")

func validation() -> void:
	var clip := {"keys":[[1,0,0,0,0]],"loop":0,"layers":[]}
	check(Bank.valid_track(clip,1,{}),"legacy clip remains valid")
	for bad in [[],[2,3],[0.5],[-1],[256],"string"]:
		clip.stride=bad
		check(not Bank.valid_track(clip,1,{}),"reject invalid stride "+str(bad))

func run() -> void:
	var args := OS.get_cmdline_user_args()
	var scene=load("res://player.tscn" if "player" in args else "res://studio.tscn").instantiate()
	root.add_child(scene)
	await process_frame
	for edition in ["SC","BW"]:
		if args.size()>2 and edition not in args:
			continue
		disc=edition
		var m := PC.Scenario.new()
		m.width=48
		m.height=40
		m.tiles.resize(m.width*m.height)
		art=PC.Atlas.new()
		check(art.decode(JSON.parse_string(FileAccess.get_file_as_string(args[0].path_join(disc+"0.json")))),"disc atlas")
		scene.begin_match({},m,art)
		field=scene.battlefield
		field.set_process(false)
		check(field.sim.motion!=null,"default movement")
		validation()
		timing()
		targeting()
		contact()
		momentum()
		terrain()
		crowds()
		formations()
		order_flow()
		passage()
		traffic()
		for kind in [37,0,65]:
			for vertical in [false,true]:
				for count in [1,3,6,12,18]:
					crossing(kind,count,vertical)
				crossing(kind,1,vertical,true)
				crossing(kind,3,vertical,true)
		interrupted_crossing()
		crossing_orders()
		field.queue_redraw()
		await process_frame
		scene.toggle_test()
		await process_frame
	scene.queue_free()
	await process_frame
	print("PC movement ",args[1]," ",checks," checks, ",failures," failed. Native RTSScenario = ",ClassDB.class_exists("RTSScenario"))
	quit(int(failures>0))
