# SPDX-License-Identifier: MIT
# Physical stores and vehicle orders used by PC unit commands.
extends RefCounted
const Combat := preload("res://runtime/combat.gd")
const Rules := preload("res://runtime/rules.gd")
const PAYLOAD := {72:73,82:73,81:85,83:85,108:14}
var launches := []

static func capacity(sim,a: Dictionary) -> int:
	match a.type:
		2,19: return 3
		81: return 10
		82: return 8
		83: return 10 if sim.level(a.team,sim.Book.FIRST+36) else 5
		72: return 8 if sim.level(a.team,sim.Book.FIRST+43) else 4
		108: return 1
	return 0

static func stock(a: Dictionary) -> int:
	return int(a.warhead) if a.type==108 else a.ammo+a.wing.size()

static func silo(sim,team: int) -> int:
	for a in sim.actors:
		if a.type==108 and a.team==team and a.hp>0 and a.warhead and not a.left and not a.disabled and not a.detached and not a.illusion:
			return a.id
	return -1

func launch(sim,a: Dictionary,at: int) -> void:
	var id := silo(sim,a.team)
	sim.actors[id].warhead=false
	sim.recount()
	sim.set_order(a,"designate",at)
	launches.append({"source":a.id,"at":at,"team":a.team,"due":sim.tick+14*24})
	sim.note="Nuclear launch detected"
	sim.last_ping=at
	sim.ping_tick=sim.tick

func update_launches(sim) -> void:
	for i in range(launches.size()-1,-1,-1):
		var job: Dictionary=launches[i]
		var a: Dictionary=sim.actors[job.source]
		if a.hp<=0 or a.team!=job.team or a.hidden or a.disabled or a.order!="designate" or a.goal!=job.at or sim.Powers.blocked(a):
			launches.remove_at(i)
		elif job.due<=sim.tick:
			launches.remove_at(i)
			sim.finish(a)
			sim.powers.flash(sim,job.at,sim.Powers.NUKE,4.0)
			detonate(sim,job.at,job.team)

static func detonate(sim,at: int,team: int) -> void:
	for b in sim.actors:
		if b.hp<=0 or b.hidden or b.resource or b.invulnerable:
			continue
		var d: int=roundi(sim.point(at).distance_to(sim.point(b.cell))*32)
		if d>128:
			continue
		var scale := 1 if d<=64 else 2 if d<=96 else 4
		var power := maxi(500,(b.data.hp+b.data.shield)*2/3)
		Combat.apply_damage(sim,b,power*256,1,scale,team)

static func lift(sim,a: Dictionary,loading:=false) -> bool:
	if not a.queue.is_empty() or not a.research.is_empty() or a.lifted:
		return sim.fail("Finish production and research first.")
	var airborne: Dictionary=a.data.duplicate()
	airborne.flying=true
	airborne.speed=1
	var pos := -Vector2i.ONE
	var at: int=sim.nearby(a.cell,true,3)
	if sim.motion!=null and airborne.has("extent_before"):
		pos=sim.motion.crowd.spot(sim,airborne,sim.Motion.center(sim,a.cell),a.id,{},[],12)
		at=sim.cell(pos/sim.Motion.TILE) if pos.x>=0 else -1
	if at<0:
		return sim.fail("Airspace obstructed.")
	for child in sim.actors:
		if child.parent==a.id and child.hp>0 and child.data.building and child.left:
			return sim.fail("Finish the add-on first.")
	sim.mark(a,false)
	for child in sim.actors:
		if child.parent==a.id and child.data.building:
			child.parent=-1
			child.detached=true
	a.data=airborne
	a.lifted=true
	a.kin={}
	a.move=0
	a.cell=at
	a.prev=at
	if pos.x>=0:
		sim.Motion.place(a,pos)
	if not loading:
		sim.set_order(a,"idle")
	sim.mark(a,true)
	return true

static func land(sim,a: Dictionary,at: int) -> bool:
	var issue: String=sim.site_error(a.team,a.type,at,a.team==sim.player,true)
	if issue!="":
		return sim.fail(issue)
	if a.cell!=at:
		sim.set_order(a,"land",at)
		return true
	sim.mark(a,false)
	a.data=sim.type_for(a.team,a.type)
	a.kin={}
	a.move=0
	a.lifted=false
	sim.set_order(a,"idle")
	sim.mark(a,true)
	var socket: int=sim.cell(sim.footprint(a.type,a.cell).end+Vector2i(1,-1))
	for child in sim.actors:
		if child.cell==socket and child.hp>0 and child.team==a.team and child.type in Rules.ADDON.get(a.type,[]):
			child.parent=a.id
			child.detached=false
			break
	return true

# Loaded scarabs travel over ground. Interceptors remain individually
# targetable while attacking, then dock and replenish their shields.
static func deploy(sim,a: Dictionary,b: Dictionary) -> void:
	if a.ammo<=0 or a.illusion:
		return
	var kind: int=PAYLOAD[a.type]
	var id: int=sim.spawn(kind,a.team,a.cell)
	if id<0:
		return
	a.ammo-=1
	var shot: Dictionary=sim.actors[id]
	shot.home=a.id
	shot.target=b.id
	shot.order="payload"
	shot.expires=sim.tick+240 if kind==85 else -1
	if kind==73:
		a.wing.append(id)
		if not a.docked_hp.is_empty():
			shot.hp=a.docked_hp.pop_back()

static func release_wing(sim,a: Dictionary) -> void:
	if a.type==73 and a.home>=0:
		sim.actors[a.home].wing.erase(a.id)
	for id in a.wing.duplicate():
		if sim.live(id):
			sim.remove_actor(sim.actors[id],-1,true,false)

static func burst(sim,a: Dictionary,b: Dictionary) -> void:
	var gun: Dictionary=a.data.ground
	var team: int=a.team
	var cell: int=b.cell
	var impact := Combat.center(sim,b)
	var power: int=sim.damage_of(a,gun)*256
	sim.remove_actor(a,-1,false,false)
	for c in sim.actors:
		if c.hp<=0 or c.team>=8 or c.data.flying or c.hidden or c.invulnerable or c.resource:
			continue
		if gun.effect!=2 and not sim.enemy(team,c.team):
			continue
		var d := Vector2(Combat.impact_gap(sim,c,impact)).length()/Combat.ONE
		var band: Array=gun.radii
		if d<=band[2]:
			Combat.apply_damage(sim,c,power,gun.kind,1 if d<=band[0] else 2 if d<=band[1] else 4,team)
	sim.powers.flash(sim,cell,sim.Powers.MINES,1.8)

static func mine_tick(sim,a: Dictionary) -> void:
	if sim.tick-a.born<24 or a.illusion:
		return
	if not sim.live(a.target) or sim.actors[a.target].hidden or not sim.enemy(a.team,sim.actors[a.target].team):
		a.target=-1
		a.cloak=true
		a.burrowed=true
		if (sim.tick+a.id)%4:
			return
		var best := 10
		for b in sim.actors:
			if b.hp<=0 or b.hidden or not sim.enemy(a.team,b.team) or b.data.flying or b.data.building or b.burrowed or b.invulnerable or b.type in [2,13,19,41,64,81,83,85] or b.status.has("stasis"):
				continue
			var d: int=sim.point(a.cell).distance_squared_to(sim.point(b.cell))
			if d<best:
				a.target=b.id
				best=d
	if sim.live(a.target):
		a.cloak=false
		a.burrowed=false
		var b: Dictionary=sim.actors[a.target]
		var reach: int=a.data.ground.range
		if sim.gap(a,b)<=reach:
			burst(sim,a,b)
		else:
			sim.approach(a,b,reach)

static func payload_tick(sim,a: Dictionary) -> void:
	if a.type==85:
		if not sim.live(a.target) or sim.actors[a.target].hidden or a.stuck>15:
			sim.remove_actor(a,-1,true,false)
			return
		var target: Dictionary=sim.actors[a.target]
		if sim.distance(a.cell,target)<=1:
			burst(sim,a,target)
		else:
			sim.approach(a,target)
		return
	if not sim.live(a.home):
		sim.remove_actor(a,-1,true,false)
		return
	var home: Dictionary=sim.actors[a.home]
	if sim.live(home.target) and sim.can_target(a,sim.actors[home.target]) and a.shield>a.data.shield*64 and sim.gap(home,sim.actors[home.target])<=11*32 and not sim.Powers.blocked(home):
		var target: Dictionary=sim.actors[home.target]
		a.target=target.id
		var gun: Dictionary=sim.gun_for(a,target)
		if sim.gap(a,target)>gun.range:
			sim.approach(a,target)
		elif not a.wait and not a.move:
			sim.shoot(a,target,gun)
		elif a.wait>5 and a.wait<gun.delay-3 and not a.move:
			var direction: Vector2i=(sim.point(a.cell)-sim.point(target.cell)).sign()
			var next: int=sim.cell(sim.point(a.cell)+Vector2i(-direction.y,direction.x))
			if next>=0:
				sim.walk(a,next)
		return
	# The carrier can cover all neighboring cell centers. Seek a legal
	# position against its hull, and dock on edge distance.
	if sim.gap(a,home)>16:
		sim.walk(a,home.cell)
	else:
		home.ammo+=1
		home.docked_hp.append(a.hp)
		sim.remove_actor(a,-1,true,false)

# Both starting UNIT records and Create Unit With Properties use the same
# flags. Hangar changes apply to stored ammunition, never deployed fighters.
static func configure(sim,a: Dictionary,state: int,count: int) -> void:
	if count>=0:
		if a.type==108:
			a.warhead=count>0
		else:
			a.ammo=mini(count,capacity(sim,a))
	if state&4 and a.data.get("liftable",false):
		lift(sim,a,true)
	if state&8:
		a.illusion=true
		a.expires=sim.tick+135*sim.HZ

static func add_hangar(sim,a: Dictionary,count: int) -> void:
	if a.type in [72,81,82,83]:
		var room := maxi(0,capacity(sim,a)-a.wing.size()-a.queue.size())
		a.ammo=clampi(a.ammo+count,0,room)
		if a.docked_hp.size()>a.ammo:
			a.docked_hp.resize(a.ammo)

static func grow_exit(sim,a: Dictionary,at: int) -> bool:
	var issue: String=sim.site_error(a.team,134,at,a.team==sim.player)
	if issue!="":
		return sim.fail(issue)
	var id: int=sim.spawn(134,a.team,at)
	if id<0:
		return sim.fail("No room for the canal exit.")
	var b: Dictionary=sim.actors[id]
	a.tunnel=id
	b.tunnel=a.id
	b.hp=b.data.hp*256/10
	b.left=b.data.time
	return true

static func tunnel_order(sim,a: Dictionary,door: Dictionary,append: bool) -> bool:
	if a.data.flying or a.data.building or not a.data.speed or a.burrowed or a.data.race!=Rules.ZERG:
		return false
	if door.left or door.disabled or not sim.live(door.tunnel) or sim.actors[door.tunnel].left:
		return sim.fail("The Nydus Canal needs a completed exit.")
	sim.set_order(a,"tunnel",door.cell,door.id,append)
	return true

static func traverse(sim,a: Dictionary) -> void:
	if not sim.live(a.target) or a.stuck>16:
		sim.finish(a)
		return
	var door: Dictionary=sim.actors[a.target]
	if not sim.live(door.tunnel) or door.disabled or door.team!=a.team:
		sim.finish(a)
		return
	if not sim.approach(a,door):
		return
	var exit_node: Dictionary=sim.actors[door.tunnel]
	var dest: int=sim.nearby(exit_node.cell,false,4,a.id)
	if dest<0 or exit_node.left or exit_node.disabled:
		return
	sim.mark(a,false)
	a.kin={}
	a.cell=dest
	a.prev=dest
	a.move=0
	a.travel_end=sim.tick
	sim.mark(a,true)
	sim.finish(a)
