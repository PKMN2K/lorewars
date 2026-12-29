# SPDX-License-Identifier: MIT
# Exercise the real command panel, CHK permissions and disc tables in both entry points.
extends SceneTree

const PC := preload("res://standalone/pc_map.gd")
const P := preload("res://runtime/pc_powers.gd")
var checks := 0
var failures := 0
var sim
var field
var first: int
var tech: int
var bw: bool

func check(ok: bool,label: String) -> void:
	checks+=1
	if not ok:
		failures+=1
		push_error(("BW " if bw else "SC ")+label)

func _initialize() -> void:
	call_deferred("run")

func fresh(unlock:=true) -> void:
	field.restart()
	field.paused=true
	sim=field.sim
	sim.blocked.fill(0)
	sim.unbuildable.fill(0)
	sim.vision.fill(1)
	sim.seen.fill(1)
	sim.ai_enabled=false
	sim.credits[0]=50000
	sim.gas[0]=50000
	first=sim.Book.FIRST
	tech=first+sim.Book.TECH
	if unlock:
		for id in sim.upgrades:
			if id>=tech:
				sim.apply_level(0,sim.upgrades[id],1)

func unit(kind: int,x: int,y:=10,team:=0) -> Dictionary:
	var id: int=sim.spawn(kind,team,x+sim.width*y)
	check(id>=0,"place "+str(kind))
	var a: Dictionary=sim.actors[id]
	a.energy=a.data.get("energy_max",0)
	return a

func use(a: Dictionary,k: int,at: int) -> void:
	sim.selected.assign([a.id])
	check(field.actions().any(func(row):return row[1]=="power" and row[2]==k),"button "+str(k))
	field.action("power",k)
	if k!=P.LIFT:
		check(field.mode=="power","targeting "+str(k)+" "+field.message)
		if field.mode=="power":
			field.send_at(at,false)
	check(field.mode=="","cast "+str(k)+" "+sim.last_error)

func step(ticks: int) -> void:
	for i in ticks:
		sim.step()

func later(ticks: int) -> void:
	sim.tick+=ticks
	sim.powers.update(sim)
	for a in sim.actors:
		if a.hp>0:
			sim.powers.status_tick(sim,a)

func research() -> void:
	fresh(false)
	check(sim.powers!=null and sim.player==0 and not sim.actors.size(),"ordinary PC defaults")
	var count := 0
	var labs := {}
	unit(132,39,29)
	unit(133,39,35)
	for id in sim.upgrades:
		var u: Dictionary=sim.upgrades[id]
		if id<tech:
			continue
		count+=1
		check(sim.Book.effect_available(u.pc),"effect "+u.name)
		if u.researcher<0:
			check(sim.level(0,id)==1,"innate "+u.name)
			continue
		if not labs.has(u.researcher):
			labs[u.researcher]=unit(u.researcher,4+(labs.size()%6)*7,4+(labs.size()/6)*5)
		var lab: Dictionary=labs[u.researcher]
		check(not sim.level(0,id),"locked "+u.name)
		check(sim.research(0,id,lab.id),"start "+u.name+" "+sim.last_error)
		if not lab.research.is_empty():
			lab.research.left=1
			sim.research_tick(lab)
		check(sim.level(0,id)==1 and sim.level(1,id)==0,"research "+u.name)
	check(count==(33 if bw else 24),"named technology count "+str(count))
	check(sim.upgrades.has(tech+P.HEAL)==bw,"expansion boundary")
	var ghost := unit(1,4,28)
	var goliath := unit(3,8,28,1)
	ghost.energy=0
	check(not sim.powers.order(sim,ghost.id,P.LOCKDOWN,goliath.cell),"energy gate")
	ghost.energy=200
	var marine := unit(0,6,28,1)
	check(not sim.powers.order(sim,ghost.id,P.LOCKDOWN,marine.cell) and ghost.energy==200,"target gate")
	use(ghost,P.LOCKDOWN,goliath.cell)
	check(P.blocked(goliath) and ghost.energy==100,"lockdown on ground vehicle")
	step(24)
	check(goliath.fired<0,"lockdown prevents firing")
	later(131*8)
	check(not P.blocked(goliath),"lockdown expires")
	fresh(false)
	check(not sim.powers.order(sim,unit(1,4).id,P.LOCKDOWN,unit(3,7,10,1).cell),"restart restores research gates")
	check(sim.powers.clouds.is_empty() and sim.powers.pending.is_empty(),"restart clears timers")
	var n := 44 if bw else 24
	var rules := PackedByteArray()
	rules.resize(n*38)
	rules[12*n+P.LOCKDOWN]=1
	var prices := PackedByteArray()
	prices.resize(n*9)
	prices.fill(1)
	prices[P.LOCKDOWN]=0
	prices.encode_u16(7*n+2*P.LOCKDOWN,37)
	field.scenario.game_sections["PTEx" if bw else "PTEC"]=rules
	field.scenario.game_sections["TECx" if bw else "TECS"]=prices
	fresh(false)
	ghost=unit(1,4)
	use(ghost,P.LOCKDOWN,unit(3,6,10,1).cell)
	check(ghost.energy==163 and not sim.level(1,tech+P.LOCKDOWN),"map starting tech and energy override")
	check(not P.allows(sim,unit(9,4,20),P.MATRIX),"map can lock innate powers")
	field.scenario.game_sections.clear()

func terran() -> void:
	fresh()
	var vessel := unit(9,5)
	var ally := unit(0,7)
	use(vessel,P.MATRIX,ally.cell)
	P.Combat.apply_damage(sim,ally,100*256,3,1,1)
	check(ally.matrix==150*256 and ally.hp==ally.data.hp*256,"matrix absorbs before armor")
	var templar := unit(67,8,14,1)
	later(8)
	use(vessel,P.EMP,templar.cell)
	check(not templar.shield and not templar.energy,"EMP shields and energy")
	var victim := unit(0,6,15,1)
	var machine := unit(3,7,15,1)
	later(8)
	vessel.energy=200
	use(vessel,P.IRRADIATE,machine.cell)
	later(1)
	check(victim.hp<victim.data.hp*256 and machine.hp==machine.data.hp*256,"irradiation carrier and nearby organic")
	var emp := unit(9,24,28)
	use(emp,P.EMP,emp.cell)
	check(emp.energy==0 and emp.energy_fraction==0,"self EMP does not create negative energy")
	var station := unit(107,8,21)
	var dark := unit(61 if bw else 74,36,30,1)
	dark.cloak=true
	sim.reveal()
	check(not sim.visible(dark),"unseen enemy")
	use(station,P.SCAN,dark.cell)
	check(station.energy==(150 if bw else 125) and sim.visible(dark),"scanner edition cost and detection")
	later(241)
	check(not sim.visible(dark),"scan expires")
	fresh()
	var cruiser := unit(12,4)
	var hull := unit(106,10,10,1)
	use(cruiser,P.YAMATO,hull.cell)
	var hp: int=hull.hp
	later(44)
	check(hull.hp==hp and cruiser.energy==50,"Yamato windup")
	later(1)
	check(hull.hp<hp-200*256,"Yamato resolves")
	var ghost := unit(1,5,24)
	var silo := unit(108,9,30)
	var target := unit(0,12,24,1)
	check(not sim.powers.order(sim,ghost.id,P.NUKE,target.cell),"unarmed silo")
	sim.capacity[0]=400
	check(sim.produce(0,14,silo.id),"queue missile "+sim.last_error)
	if not silo.queue.is_empty():
		silo.queue[0].left=1
		sim.train_tick(silo)
	check(silo.warhead and not sim.produce(0,14,silo.id),"one missile per silo")
	use(ghost,P.NUKE,target.cell)
	check(not silo.warhead and sim.powers.launches.size()==1,"nuclear designation")
	later(336)
	check(target.hp<=0 and ghost.hp>0,"nuclear impact")
	fresh()
	var vulture := unit(2,6)
	use(vulture,P.MINES,vulture.cell+1)
	var mine: Dictionary=sim.actors[-1]
	check(mine.type==13 and vulture.ammo==2,"place mine")
	step(28)
	check(mine.burrowed and mine.cloak,"mine arms and hides")
	var enemy := unit(0,8,10,1)
	step(8)
	check(mine.hp<=0 and enemy.hp<=0,"mine attacks")
	var base := unit(106,24,26)
	use(base,P.LIFT,base.cell)
	check(base.lifted and sim.ground[base.cell]<0 and sim.sky[base.cell]==base.id,"take off")
	use(base,P.LAND,base.cell)
	check(not base.lifted and sim.ground[base.cell]==base.id and sim.sky[base.cell]<0,"land")

func zerg() -> void:
	fresh()
	var queen := unit(45,3)
	var target := unit(3,6,10,1)
	use(queen,P.PARASITE,target.cell)
	check(target.parasites==1 and queen.energy==(125 if bw else 150),"parasite grants vision and honors disc cost")
	check(sim.vision[target.cell+target.data.sight]==1,"shared sight on edge")
	later(8)
	var speed: int=sim.speed_of(target)
	target.cloak=true
	use(queen,P.ENSNARE,target.cell)
	check(sim.speed_of(target)<speed and sim.visible(target),"ensnare slows and exposes")
	later(8)
	queen.energy=200
	check(not sim.powers.order(sim,queen.id,P.BROOD,unit(83,5,12,1).cell),"robot immunity")
	use(queen,P.BROOD,target.cell)
	var children: Array=sim.actors.filter(func(a):return a.type==40)
	check(target.hp<=0 and children.size()==2 and children[0].team==0,"broodlings")
	later(180*24)
	check(children.size()==2 and not sim.live(children[1].id),"temporary broodlings")
	fresh()
	queen=unit(45,6)
	var cc := unit(106,8,10,1)
	check(not sim.powers.order(sim,queen.id,P.INFEST,cc.cell),"healthy command center")
	cc.hp=200*256
	use(queen,P.INFEST,cc.cell)
	later(60)
	check(cc.type==130 and cc.team==0 and cc.hp==cc.data.hp*256 and 50 in sim.trainable(cc),"infestation changes owner and production")
	fresh()
	var defiler := unit(46,5)
	var food := unit(37,6)
	defiler.energy=50
	use(defiler,P.CONSUME,food.cell)
	check(defiler.energy==100 and not sim.live(food.id),"consume restores energy")
	later(8)
	var marine := unit(0,8,10,1)
	use(defiler,P.SWARM,marine.cell)
	check(sim.powers.misses(sim,marine,marine.data.ground) and not sim.powers.misses(sim,marine,food.data.ground),"swarm permits melee")
	later(8)
	defiler.energy=200
	use(defiler,P.PLAGUE,marine.cell)
	for i in 75:
		later(1 if i==0 else 8)
	check(marine.hp==256,"plague stops at one HP")
	later(901)
	check(not marine.status.has("plague") and not sim.powers.misses(sim,marine,marine.data.ground),"swarm and plague end")
	if bw:
		fresh()
		var hydra := unit(38,6)
		sim.capacity[0]=40
		sim.selected.assign([hydra.id])
		check(field.actions().any(func(row):return row[1]=="convert" and row[2]==103),"lurker action")
		check(sim.convert(hydra.id,103),"Lurker Aspect")
		hydra.left=1
		sim.construct_tick(hydra)
		check(hydra.type==103 and sim.Book.command(sim,hydra,P.BURROW) and hydra.burrowed,"morph and burrow")
		var devourer := unit(62,20)
		var air := unit(12,23,10,1)
		sim.shoot(devourer,air,devourer.data.air)
		step(45)
		check(not air.spores.is_empty(),"acid spores on impact")
		for i in 12:
			sim.powers.corrosion(sim,0,air.cell)
		check(air.spores.size()==9,"spore cap")
		later(600)
		check(air.spores.is_empty(),"spore expiration")

func protoss() -> void:
	fresh()
	var mage := unit(67,5)
	var marine := unit(0,8,10,1)
	use(mage,P.STORM,marine.cell)
	var other := unit(67,5,12)
	use(other,P.STORM,marine.cell)
	step(1)
	check(marine.hp==(marine.data.hp-sim.powers.damage[84])*256,"overlapping storms deal one pulse")
	step(64)
	check(marine.hp<=0 and sim.powers.clouds.is_empty(),"storm pulses and expires")
	var zealot := unit(65,7)
	use(mage,P.HALLUCINATION,zealot.cell)
	var fakes: Array=sim.actors.filter(func(a):return a.illusion)
	check(fakes.size()==2,"two hallucinations")
	if not fakes.is_empty():
		var fake: Dictionary=fakes[0]
		var shield: int=fake.shield
		P.Combat.apply_damage(sim,fake,2560,3,1)
		check(fake.shield==shield-5120,"double damage")
		var enemy := unit(0,8,12,1)
		sim.shoot(fake,enemy,fake.data.ground)
		check(sim.combat.shots.is_empty(),"illusion cannot damage")
		later(135*24)
		check(not sim.live(fake.id),"illusion times out")
	fresh()
	var arbiter := unit(71,4)
	var ally := unit(66,6)
	var target := unit(0,10,10,1)
	sim.reveal()
	check(P.concealed(ally) and not P.concealed(arbiter),"arbiter cloak field")
	use(arbiter,P.STASIS,target.cell)
	P.Combat.apply_damage(sim,target,500*256,1,1)
	check(sim.live(target.id) and P.blocked(target),"stasis freezes and protects")
	later(8)
	arbiter.energy=200
	var distant := unit(0,35,30)
	use(arbiter,P.RECALL,distant.cell)
	later(22)
	check(sim.distance(arbiter.cell,distant)<5 and sim.ground[distant.cell]==distant.id,"recall moves occupancy")
	var battery := unit(172,8,13)
	ally.shield=0
	use(battery,P.BATTERY,ally.cell)
	check(ally.shield==2560 and battery.energy==195,"battery transfers charge")
	for kind in [67,61] if bw else [67]:
		fresh()
		var one := unit(kind,5)
		var two := unit(kind,6)
		sim.selected.assign([one.id,two.id])
		var k := P.ARCHON if kind==67 else P.DARK_ARCHON
		field.action("power",k)
		check(P.blocked(one) and not sim.live(two.id),"meld begins")
		later(sim.types[68 if kind==67 else 63].time)
		check(one.type==(68 if kind==67 else 63) and not P.blocked(one) and not one.cloak,"meld completes")
	fresh()
	var carrier := unit(72,5)
	var reaver := unit(83,6,20)
	for host in [carrier,reaver]:
		var kind: int=P.PAYLOAD[host.type]
		var capacity: int=P.capacity(sim,host)
		sim.selected.assign([host.id])
		check(field.actions().any(func(row):return row[1]=="train" and row[2]==kind),"build subunit")
		host.ammo=capacity-1
		check(sim.produce(0,kind,host.id),"order subunit "+sim.last_error)
		check(not sim.produce(0,kind,host.id),"reserve capacity at order")
		if not host.queue.is_empty():
			host.queue[0].left=1
			sim.train_tick(host)
		check(host.ammo==capacity,"store trained subunit")
		sim.apply_level(0,sim.upgrades[first+(36 if kind==85 else 43)],1)
		check(P.capacity(sim,host)==capacity*2,"capacity upgrade")
	var foe := unit(106,11,10,1)
	var ground := unit(106,11,20,1)
	sim.set_order(carrier,"attack",foe.cell,foe.id)
	sim.set_order(reaver,"attack",ground.cell,ground.id)
	step(120)
	check(foe.hp<foe.data.hp*256 and not carrier.wing.is_empty(),"interceptors attack")
	check(ground.hp<ground.data.hp*256 and reaver.ammo<5,"scarabs travel and detonate")
	sim.remove_actor(foe)
	step(120)
	check(carrier.wing.is_empty() and carrier.ammo==4,"interceptors dock")


func expansion() -> void:
	fresh()
	var medic := unit(34,6)
	var friend := unit(0,8)
	friend.hp-=5*256
	use(medic,P.HEAL,friend.cell)
	check(friend.hp==(friend.data.hp-3)*256 and medic.energy==199,"healing ticks")
	step(12)
	check(friend.hp==friend.data.hp*256 and medic.energy==197,"healing reaches full")
	friend.hp-=2*256
	step(8)
	check(friend.hp==friend.data.hp*256,"automatic healing")
	var enemy := unit(9,10,10,1)
	use(medic,P.FLARE,enemy.cell)
	check(enemy.status.has("blind"),"blind detector")
	later(8)
	enemy.status.plague=sim.tick+300
	enemy.status.lockdown=sim.tick+300
	enemy.parasites=1
	enemy.status.parasite=-1
	use(medic,P.RESTORE,enemy.cell)
	check(enemy.status.is_empty() and not enemy.parasites,"restoration removes harmful statuses")
	fresh()
	var corsair := unit(60,4)
	var gun := unit(0,7,10,1)
	use(corsair,P.WEB,gun.cell)
	step(32)
	check(gun.fired<0 and not sim.powers.under(sim,corsair,P.WEB),"web prevents ground fire")
	later(361)
	step(8)
	check(gun.fired>0,"ground fire resumes")
	fresh()
	var dark := unit(63,4)
	var ghost := unit(1,9,10,1)
	use(dark,P.FEEDBACK,ghost.cell)
	check(ghost.hp<=0 and not ghost.energy and dark.energy==150,"feedback")
	var air := unit(11,8,10,1)
	var cargo := unit(0,8,10,1)
	check(sim.Cargo.order(sim,cargo.id,air.id),"board hostile dropship")
	step(8)
	check(cargo.carrier==air.id,"cargo ready")
	use(dark,P.CONTROL,air.cell)
	check(air.team==0 and cargo.team==0 and not dark.shield and not dark.energy,"mind control transfers cargo")
	later(8)
	dark.energy=200
	var organic := unit(37,8,14,1)
	var mech := unit(2,9,14,1)
	use(dark,P.MAELSTROM,organic.cell)
	check(P.blocked(organic) and not P.blocked(mech),"organic maelstrom")
	later(176)
	check(not P.blocked(organic),"maelstrom expires")

func approaches() -> void:
	fresh()
	var wraith := unit(8,8)
	sim.selected.assign([wraith.id])
	field.action("technology",P.WRAITH_CLOAK)
	check(wraith.cloak and wraith.energy==175,"Wraith cloak")
	field.action("technology",P.WRAITH_CLOAK)
	check(not wraith.cloak,"decloak")
	var marine := unit(0,5)
	sim.selected.assign([marine.id])
	field.action("technology",P.STIM)
	check(marine.stim_until>sim.tick and marine.hp==(marine.data.hp-10)*256,"stim")
	var ling := unit(37,12)
	sim.selected.assign([ling.id])
	field.action("technology",P.BURROW)
	check(ling.burrowed and P.concealed(ling),"burrow")
	field.action("technology",P.BURROW)
	check(not ling.burrowed and not ling.cloak,"unburrow")
	var home: int=ling.cell
	field.action("patrol")
	field.send_at(home+3,false)
	step(25)
	check(ling.order=="patrol" and ling.goal==home,"patrol returns to starting point")
	sim.command(home,"stop")
	check(ling.order=="idle","stop cancels patrol")
	fresh()
	var mage := unit(67,4)
	use(mage,P.STORM,mage.cell+11)
	check(mage.order=="pc_cast" and mage.energy==200,"approach first")
	sim.command(mage.cell,"stop")
	step(32)
	check(mage.energy==200 and sim.powers.clouds.is_empty(),"cancel costs nothing")
	use(mage,P.STORM,mage.cell+11)
	step(36)
	check(mage.energy==125 and sim.powers.clouds.size()==1,"cast on arrival")
	fresh()
	var duke := unit(23,6)
	check(sim.Book.command(sim,duke,P.SIEGE) and duke.type==25,"Duke siege")
	check(sim.Book.command(sim,duke,P.SIEGE) and duke.type==23,"Duke unsiege")
	var kerrigan := unit(16,10)
	check(sim.Book.command(sim,kerrigan,P.GHOST_CLOAK) and kerrigan.cloak,"campaign cloak")
	var charge: int=kerrigan.energy
	step(10)
	check(kerrigan.energy<charge,"hero cloak drain")


func interactions() -> void:
	fresh()
	var tank := unit(5,5)
	var ghost := unit(1,9,10,1)
	sim.ai_enabled=true
	sim.cpu[1]=true
	sim.last_error="preserve"
	step(24)
	check(not P.blocked(tank),"computer respects research")
	sim.apply_level(1,sim.upgrades[tech+P.LOCKDOWN],1)
	ghost.hp=ghost.data.hp*256
	step(24)
	check(P.blocked(tank) and ghost.energy==100 and sim.last_error=="preserve","computer casts without overwriting player feedback")
	fresh()
	var base := unit(106,6)
	unit(112,6,20)
	check(sim.convert(base.id,107),"build add-on")
	var comsat: Dictionary=sim.actors[-1]
	check(not sim.powers.order(sim,base.id,P.LIFT,base.cell),"incomplete attachment blocks flight")
	comsat.left=0
	comsat.energy=200
	use(base,P.LIFT,base.cell)
	check(comsat.detached and not sim.powers.order(sim,comsat.id,P.SCAN,base.cell),"detached Comsat cannot scan")
	use(base,P.LAND,base.cell)
	check(not comsat.detached and comsat.parent==base.id,"reconnect add-on")
	var worker := unit(7,18)
	worker.illusion=true
	check(not sim.build(worker.id,109,worker.cell+5),"illusory worker cannot build")
	var battery := unit(172,24)
	unit(156,24,14)
	var dragoon := unit(66,30)
	dragoon.shield=0
	sim.selected.assign([dragoon.id])
	sim.command(battery.cell)
	step(50)
	check(dragoon.shield>60*256 and battery.energy<200,"right-click shield recharge")
	fresh()
	var source := unit(134,5)
	var hatch := unit(131,34,26)
	check(not sim.powers.order(sim,source.id,P.EXIT,source.cell+9),"exit requires creep")
	use(source,P.EXIT,hatch.cell+4)
	check(sim.live(source.tunnel),"paired canal")
	if sim.live(source.tunnel):
		var exit_node: Dictionary=sim.actors[source.tunnel]
		exit_node.left=1
		sim.construct_tick(exit_node)
		var ling := unit(37,7)
		sim.selected.assign([ling.id])
		sim.command(source.cell)
		step(32)
		check(sim.distance(ling.cell,exit_node)<4 and sim.ground[ling.cell]==ling.id,"Nydus passage")
		sim.remove_actor(source)
		check(exit_node.hp<=0 and ling.hp>0,"paired canal destruction")
	var carrier := unit(72,5)
	P.add_hangar(sim,carrier,20)
	check(P.stock(carrier)==4,"campaign hangar cap")
	P.add_hangar(sim,carrier,-1)
	check(P.stock(carrier)==3,"campaign hangar removal")


# A representative live statistic per real upgrade. Empty labels and the
# unused Burst Lasers slot have no research action on either disc.
const UPGRADE_UNITS := [0,2,8,37,43,65,70,0,2,8,37,38,43,65,70,65,
	0,2,-1,9,1,1,8,12,42,42,42,37,37,38,38,45,46,66,65,85,83,69,84,84,67,
	70,70,72,71,-1,-1,60,-1,63,-1,34,39,39,3]

func stat(a: Dictionary,slot: int) -> int:
	var t: Dictionary=a.data
	match slot:
		0,1,2,3,4,5,6,52: return t.armor
		7,8,9,10,11,12,13,14,35: return t.ground.damage
		15: return t.get("plating",0)
		16,30,33: return t.ground.range
		17,26,27,29,34,37,39,42,53: return t.speed
		19,21,22,23,31,32,40,44,47,49,51: return t.energy_max
		20,25,38,41: return t.sight
		24: return int(sim.Cargo.enabled(sim,a))
		28: return -t.ground.delay
		36,43: return P.capacity(sim,a)
		54: return t.air.range
	return -1

func upgrades() -> void:
	fresh(false)
	unit(133,38,34)
	var labs := {}
	var n := 0
	for id in sim.upgrades:
		if id>=tech:
			continue
		var u: Dictionary=sim.upgrades[id]
		var slot: int=u.pc
		check(u.researcher>=0 and sim.Book.effect_available(slot),"upgrade with lab "+u.name)
		if not labs.has(u.researcher):
			labs[u.researcher]=unit(u.researcher,4+(labs.size()%6)*7,4+(labs.size()/6)*5)
		var lab: Dictionary=labs[u.researcher]
		var a := unit(UPGRADE_UNITS[slot],5+n%36,24+n/36)
		var before := stat(a,slot)
		check(sim.research(0,id,lab.id),"start "+u.name+" "+sim.last_error)
		if not lab.research.is_empty():
			lab.research.left=1
			sim.research_tick(lab)
		check(stat(a,slot)>before and not sim.level(1,id),"upgrade effect "+u.name+" on "+a.data.name)
		n+=1
	check(n==(50 if bw else 44),"researchable upgrade count "+str(n))


func run() -> void:
	var args := OS.get_cmdline_user_args()
	var scene=load("res://player.tscn" if "player" in args else "res://studio.tscn").instantiate()
	root.add_child(scene)
	await process_frame
	for disc in ["SC","BW"]:
		if args.size()>2 and disc not in args:
			continue
		bw=disc=="BW"
		var m := PC.Scenario.new()
		m.width=48
		m.height=40
		m.tiles.resize(m.width*m.height)
		var art := PC.Atlas.new()
		check(art.decode(JSON.parse_string(FileAccess.get_file_as_string(args[0].path_join(disc+"0.json")))),disc+" atlas")
		scene.begin_match({},m,art)
		field=scene.battlefield
		field.set_process(false)
		research()
		upgrades()
		terran()
		zerg()
		protoss()
		approaches()
		interactions()
		if bw:
			expansion()
		# Leave a persistent area and the targeting preview active for a redraw.
		fresh()
		var vessel := unit(9,6)
		use(unit(46,8),P.SWARM,vessel.cell+2)
		sim.selected.assign([vessel.id])
		field.action("power",P.EMP)
		field.queue_redraw()
		await process_frame
		check(field.mode=="power","targeting survives redraw")
		scene.toggle_test()
		await process_frame
		print(disc," powers checked")
	scene.queue_free()
	await process_frame
	print("PC powers ",args[1]," ",checks," checks, ",failures," failed. Native RTSScenario = ",ClassDB.class_exists("RTSScenario"))
	quit(int(failures>0))
