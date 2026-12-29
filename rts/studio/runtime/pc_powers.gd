# SPDX-License-Identifier: MIT
# Original CHK technology numbers. Each battlefield owns its timers, areas,
# targeting state and ammunition. Projects keep their separate ability IDs.
extends "pc_ordnance.gd"

enum { STIM, LOCKDOWN, EMP, MINES, SCAN, SIEGE, MATRIX, IRRADIATE, YAMATO,
	WRAITH_CLOAK, GHOST_CLOAK, BURROW, INFEST, BROOD, SWARM, PLAGUE, CONSUME,
	ENSNARE, PARASITE, STORM, HALLUCINATION, RECALL, STASIS, ARCHON, RESTORE,
	WEB, UNUSED, CONTROL, DARK_ARCHON, FEEDBACK, FLARE, MAELSTROM, LURKER,
	UNUSED_33, HEAL, NUKE, BATTERY, LIFT, LAND, EXIT }

# Unit IDs include the corresponding campaign heroes. An absent DAT slot
# (e.g. a Medic ability on a base game disc) can never be unlocked.
const CASTERS := {
	1:[LOCKDOWN,NUKE], 2:[MINES], 9:[MATRIX,EMP,IRRADIATE], 12:[YAMATO],
	16:[LOCKDOWN,NUKE], 19:[MINES], 22:[MATRIX,EMP,IRRADIATE],
	27:[YAMATO], 28:[YAMATO], 29:[YAMATO], 34:[HEAL,RESTORE,FLARE],
	45:[INFEST,BROOD,ENSNARE,PARASITE], 46:[SWARM,PLAGUE,CONSUME],
	49:[INFEST,BROOD,ENSNARE,PARASITE], 51:[CONSUME,ENSNARE,STORM],
	52:[SWARM,PLAGUE,CONSUME], 60:[WEB], 61:[DARK_ARCHON],
	63:[FEEDBACK,CONTROL,MAELSTROM], 67:[STORM,HALLUCINATION,ARCHON],
	71:[RECALL,STASIS], 79:[STORM,HALLUCINATION], 86:[RECALL,STASIS],
	87:[STORM,HALLUCINATION], 98:[WEB], 99:[LOCKDOWN,NUKE], 100:[LOCKDOWN,NUKE],
	102:[YAMATO], 104:[LOCKDOWN,NUKE], 107:[SCAN], 134:[EXIT], 172:[BATTERY]
}
const RANGE := {LOCKDOWN:8,EMP:8,MINES:1,SCAN:0,MATRIX:10,IRRADIATE:9,YAMATO:10,
	INFEST:1,BROOD:9,SWARM:9,PLAGUE:9,CONSUME:1,ENSNARE:9,PARASITE:12,
	STORM:9,HALLUCINATION:7,RECALL:0,STASIS:9,ARCHON:1,RESTORE:6,WEB:9,
	CONTROL:8,DARK_ARCHON:1,FEEDBACK:10,FLARE:9,MAELSTROM:10,HEAL:2,
	NUKE:8,BATTERY:4,LIFT:0,LAND:0,EXIT:0}
const RADIUS := {EMP:2,SCAN:10,SWARM:3,PLAGUE:2,ENSNARE:2,STORM:1.5,
	RECALL:2.5,STASIS:1.5,WEB:1.5,MAELSTROM:1.5,NUKE:4}
const POINT := [EMP,MINES,SCAN,SWARM,PLAGUE,ENSNARE,STORM,RECALL,STASIS,WEB,MAELSTROM,NUKE,LAND,EXIT]
const EXTRA := {NUKE:"Nuclear Strike",BATTERY:"Recharge Shields",LIFT:"Lift Off",LAND:"Land",EXIT:"Build Exit"}
const CLEANSE := ["lockdown","irradiated","plague","ensnared","parasite","blind","maelstrom","spores"]
const COLORS := {SCAN:0x65eaff,SWARM:0xf3a332,STORM:0x8baeff,WEB:0xb28aff,
	EMP:0x73d5ff,ENSNARE:0x31e595,PLAGUE:0xdb4236,STASIS:0x7ac8ff,
	MAELSTROM:0xf171b3,NUKE:0xff453d,RECALL:0xc8faff}
var clouds := []
var pending := []
var pulses := []
var damage := {}
var arbiters := []

func _init(weapons: PackedByteArray,sections: Dictionary) -> void:
	var custom: PackedByteArray=sections.get("UNIx",sections.get("UNIS",PackedByteArray()))
	for k in [30,34,60,84]:
		damage[k]=weapons.decode_u16(3640+2*k)
		var owner: int={30:12,34:9,60:46,84:67}[k]
		if custom.size() in [4048,4168] and not custom[owner]:
			damage[k]=custom.decode_u16(3648+2*k)

static func organic(a: Dictionary) -> bool:
	return a.data.get("organic",false)

static func blocked(a: Dictionary) -> bool:
	if a.status.is_empty():
		return false
	return a.status.has("lockdown") or a.status.has("stasis") or a.status.has("maelstrom") or a.status.has("merging") or a.status.has("infesting")

static func exposed(a: Dictionary) -> bool:
	return a.status.has("ensnared") or a.status.has("plague") or a.status.has("spores")

static func concealed(a: Dictionary) -> bool:
	return (a.cloak or a.aura) and not exposed(a)

static func allows(sim,a: Dictionary,k: int) -> bool:
	if a.team>=8 or sim.profiles.has(a.team) or a.illusion or a.type>=228:
		return false
	if k==EXIT:
		return a.type==134 and not sim.live(a.tunnel)
	if k==LIFT or k==LAND:
		return a.data.get("liftable",false) and a.lifted==(k==LAND)
	if k not in CASTERS.get(a.type,[]):
		return false
	if EXTRA.has(k):
		return true
	var id: int=sim.Book.FIRST+sim.Book.TECH+k
	if not sim.upgrades.has(id):
		return false
	return sim.level(a.team,id)>0 or (a.data.get("hero",false) and sim.upgrades[id].caps[a.team]>0)

static func title(sim,k: int) -> String:
	return EXTRA[k] if EXTRA.has(k) else sim.upgrades[sim.Book.FIRST+sim.Book.TECH+k].name

static func cost(sim,k: int) -> int:
	if k in [ARCHON,DARK_ARCHON,INFEST,CONSUME,MINES]:
		return 0
	if EXTRA.has(k):
		return int(k==BATTERY)
	return sim.upgrades[sim.Book.FIRST+sim.Book.TECH+k].energy

static func reach(a: Dictionary,k: int) -> int:
	return maxi(1,a.data.sight-1) if k==NUKE else RANGE[k]

func menu(sim,a: Dictionary,items: Array) -> void:
	if a.illusion or sim.profiles.has(a.team):
		return
	var options: Array=CASTERS.get(a.type,[])
	if a.data.get("liftable",false):
		options=[LAND if a.lifted else LIFT]
	for k in options:
		if not allows(sim,a,k):
			continue
		var price := cost(sim,k)
		var hint := "%d energy"%price if price else "Choose a target"
		if k==EXIT:
			hint="Choose a site on creep"
		elif k==MINES:
			hint="%d remaining"%a.ammo
		elif k==NUKE:
			hint="Silo ready" if silo(sim,a.team)>=0 else "Needs a loaded silo"
		elif k in [ARCHON,DARK_ARCHON]:
			hint="Two templars"
		elif k==LIFT:
			hint="Detach and take off"
		elif k==LAND:
			hint="Choose clear ground"
		elif blocked(a) or a.disabled or a.left:
			hint="Unavailable"
		elif a.energy<price:
			hint="Need %d energy"%price
		items.append([title(sim,k),"power",k,hint])

func error(sim,a: Dictionary,k: int) -> String:
	if not allows(sim,a,k):
		return "This unit cannot use that ability."
	if sim.winner>=0 or a.hp<=0 or a.hidden or a.disabled or a.detached or a.left or a.burrowed or blocked(a):
		return "Caster unavailable."
	if a.next_spell>sim.tick:
		return "Ability recovering."
	if a.energy<cost(sim,k):
		return "Need %d energy."%cost(sim,k)
	if k==MINES and not a.ammo:
		return "No spider mines left."
	if k==NUKE and silo(sim,a.team)<0:
		return "Arm a Nuclear Silo first."
	return ""

static func accepts(sim,a: Dictionary,b: Dictionary,k: int) -> bool:
	if b.hp<=0 or b.resource or b.team>=8 or b.hidden or b.invulnerable or b.status.has("stasis") or b.status.has("merging"):
		return false
	if k==INFEST:
		return b.type==106 and not b.left and not b.lifted and b.hp*2<b.data.hp*256 and sim.enemy(a.team,b.team)
	if b.data.building:
		return k==YAMATO
	var ally: bool=sim.allied(a.team,b.team)
	match k:
		LOCKDOWN: return b.data.machine and not b.status.has("lockdown")
		MATRIX: return not b.status.has("matrix")
		IRRADIATE: return not b.status.has("irradiated")
		YAMATO: return b.id!=a.id
		BROOD: return not b.data.flying and not b.data.get("robot",false) and not b.data.get("psionic",false) and b.type not in [13,35,36,59,97]
		CONSUME: return b.team==a.team and b.data.race==0 and b.id!=a.id and b.type not in [35,36,59,97] and not b.illusion
		PARASITE: return b.team!=a.team and not (b.parasites & (1<<a.team))
		HALLUCINATION: return not b.illusion and b.type not in [13,14,73,85]
		ARCHON,DARK_ARCHON: return a.id!=b.id and a.type==b.type and a.team==b.team and not b.illusion and not blocked(b) and not b.left
		RESTORE: return not b.status.is_empty() and CLEANSE.any(func(s):return b.status.has(s))
		CONTROL: return b.team!=a.team and b.type not in [13,14,35,36,59,73,85,97]
		FEEDBACK: return b.data.get("energy_max",0)>0 and b.energy>0 and a.id!=b.id
		FLARE: return not b.status.has("blind")
		HEAL: return a.id!=b.id and organic(b) and not b.data.flying and ally and b.hp<b.data.hp*256 and not b.illusion
		BATTERY: return b.team==a.team and b.data.shield>0 and b.shield<b.data.shield*256 and not b.illusion
	return false

func target_at(sim,a: Dictionary,k: int,at: int,aim:=-Vector2i.ONE) -> int:
	if sim.valid(at):
		for id in sim.occupants(at,aim):
			if sim.live(id) and sim.visible(sim.actors[id]) and accepts(sim,a,sim.actors[id],k):
				return id
	return -1

func in_range(sim,a: Dictionary,k: int,at: int,target: int) -> bool:
	var r := reach(a,k)
	if r==0:
		return true
	if target>=0 and sim.actors[target].data.building:
		return sim.distance(a.cell,sim.actors[target])<=r
	return sim.point(a.cell).distance_squared_to(sim.point(at))<=r*r

# Both human commands and tactical orders go through this path. Recheck
# each requirement on arrival. Walking into range never spends energy.
func order(sim,id: int,k: int,at: int,target:=-1,automatic:=false,aim:=-Vector2i.ONE) -> bool:
	if not sim.live(id) or not sim.valid(at):
		return sim.fail("Choose a map location.")
	var a: Dictionary=sim.actors[id]
	if not automatic and a.team!=sim.player:
		return sim.fail("Select one of your units.")
	var issue := error(sim,a,k)
	if issue!="":
		return sim.fail(issue)
	if k==LIFT:
		return lift(sim,a)
	if k==LAND:
		return land(sim,a,at)
	if k==EXIT:
		return grow_exit(sim,a,at)
	if k not in POINT:
		if target<0:
			target=target_at(sim,a,k,at,aim)
		if not sim.live(target) or not accepts(sim,a,sim.actors[target],k):
			return sim.fail("Choose a valid unit for "+title(sim,k)+".")
		var b: Dictionary=sim.actors[target]
		if not automatic and not sim.visible(b):
			return sim.fail("Target is out of sight.")
		at=b.cell
	else:
		target=-1
	if not in_range(sim,a,k,at,target):
		if automatic or not a.data.speed:
			return sim.fail("Target out of range.")
		sim.set_order(a,"pc_cast",at,target)
		a.pc_cast=k
		return true
	if not automatic:
		sim.set_order(a,"idle")
	return cast(sim,a,k,at,target)

func walk_to_cast(sim,a: Dictionary) -> void:
	var k: int=a.pc_cast
	var target: int=a.target
	if error(sim,a,k)!="" or a.stuck>16:
		sim.finish(a)
		return
	if target>=0:
		if not sim.live(target) or not accepts(sim,a,sim.actors[target],k) or (a.team==sim.player and not sim.visible(sim.actors[target])):
			sim.finish(a)
			return
		a.goal=sim.actors[target].cell
	if in_range(sim,a,k,a.goal,target):
		var at: int=a.goal
		sim.finish(a)
		cast(sim,a,k,at,target)
	elif a.move<=0:
		sim.walk(a,a.goal)

func flash(sim,at: int,k: int,radius:=0.65) -> void:
	if sim.valid(at) and sim.vision[at]:
		pulses.append({"at":at,"kind":k,"radius":radius,"end":sim.tick+12})

func cast(sim,a: Dictionary,k: int,at: int,target: int) -> bool:
	var b: Dictionary=sim.actors[target] if target>=0 else {}
	if k==MINES:
		if sim.blocked[at] or sim.ground[at] not in [-1,a.id] or sim.sites.has(at):
			return sim.fail("Choose clear ground.")
		var mine: int=sim.spawn(13,a.team,at)
		if mine<0:
			return sim.fail("No room for the mine.")
		a.ammo-=1
	elif k==NUKE:
		launch(sim,a,at)
	elif k==YAMATO:
		sim.set_order(a,"yamato",at,target)
		pending.append({"kind":k,"source":a.id,"team":a.team,"at":at,"target":target,"due":sim.tick+45})
	elif k==RECALL:
		pending.append({"kind":k,"source":a.id,"team":a.team,"at":at,"due":sim.tick+22})
	elif k in [SWARM,STORM,SCAN,WEB]:
		var length: int={SWARM:900,STORM:64,SCAN:240,WEB:360}[k]
		clouds.append({"kind":k,"at":at,"team":a.team,"start":sim.tick,"end":sim.tick+length})
		if k==SCAN:
			sim.reveal()
	elif k in [EMP,PLAGUE,ENSNARE,STASIS,MAELSTROM]:
		area(sim,a,k,at)
	elif k in [ARCHON,DARK_ARCHON]:
		merge(sim,a,b,k)
	elif k==INFEST:
		sim.set_order(a,"idle")
		a.status.infesting=sim.tick+60
		pending.append({"kind":k,"source":a.id,"team":a.team,"at":at,"target":target,"due":sim.tick+60})
	elif k in [HEAL,BATTERY]:
		sim.set_order(a,"heal",at,target)
		restore_points(sim,a,b,k)
		return true
	elif b.illusion:
		sim.remove_actor(b,-1,false,false)
	else:
		match k:
			LOCKDOWN: b.status.lockdown=sim.tick+131*8
			MATRIX:
				b.status.matrix=sim.tick+168*8
				b.matrix=250*256
			IRRADIATE:
				b.status.irradiated=sim.tick+75*8
				b.radiator=a.team
			BROOD:
				sim.remove_actor(b,a.team)
				for i in 2:
					var child: int=sim.spawn(40,a.team,at)
					if child>=0:
						sim.actors[child].expires=sim.tick+180*sim.HZ
			CONSUME:
				sim.remove_actor(b)
				a.energy=mini(a.data.energy_max,a.energy+50)
			PARASITE:
				b.parasites|=1<<a.team
				b.status.parasite=-1
				sim.reveal()
			HALLUCINATION:
				for i in 2:
					var copy: int=sim.spawn(b.type,a.team,b.cell)
					if copy<0:
						if i==0:
							return sim.fail("No room for a hallucination.")
						break
					var fake: Dictionary=sim.actors[copy]
					fake.illusion=true
					fake.energy=0
					fake.expires=sim.tick+135*sim.HZ
			RESTORE:
				for s in CLEANSE:
					b.status.erase(s)
				b.parasites=0
				b.spores.clear()
				sim.reveal()
			CONTROL:
				transfer(sim,b,a.team)
				a.shield=0
			FEEDBACK:
				var power: int=b.energy*256+b.energy_fraction
				b.energy=0
				b.energy_fraction=0
				Combat.apply_damage(sim,b,power,4,1,a.team)
			FLARE:
				b.status.blind=-1
				sim.reveal()
			_: return sim.fail("Unknown command.")
	a.energy=maxi(0,a.energy-cost(sim,k))
	a.cast_tick=sim.tick
	a.next_spell=sim.tick+8
	a.facing=sim.point(at)-sim.point(a.cell)
	flash(sim,at,k,RADIUS.get(k,0.65))
	return true

func area(sim,a: Dictionary,k: int,at: int) -> void:
	var center: Vector2i=sim.point(at)
	var r: float=RADIUS[k]
	for b in sim.actors:
		if b.hp<=0 or b.resource or b.hidden or b.invulnerable or b.status.has("stasis") or b.team>=8:
			continue
		if center.distance_squared_to(sim.point(b.cell))>r*r:
			continue
		if b.data.building and k not in [EMP,PLAGUE]:
			continue
		if k==MAELSTROM and not organic(b):
			continue
		if b.illusion:
			sim.remove_actor(b,-1,false,false)
			continue
		match k:
			EMP:
				b.shield=0
				b.energy=0
				b.energy_fraction=0
			PLAGUE: b.status.plague=sim.tick+75*8
			ENSNARE: b.status.ensnared=sim.tick+75*8
			STASIS: b.status.stasis=sim.tick+131*8
			MAELSTROM: b.status.maelstrom=sim.tick+22*8
	sim.reveal()

func merge(sim,a: Dictionary,b: Dictionary,k: int) -> void:
	var kind := 68 if k==ARCHON else 63
	var duration := maxi(1,sim.types[kind].time)
	sim.set_order(a,"idle")
	sim.set_order(b,"idle")
	sim.remove_actor(b,-1,true,false)
	a.status.merging=sim.tick+duration
	pending.append({"kind":k,"source":a.id,"team":a.team,"due":sim.tick+duration,"result":kind})
	sim.recount()

func transfer(sim,b: Dictionary,team: int) -> void:
	sim.selected.erase(b.id)
	if b.carrier<0:
		sim.set_order(b,"idle")
	b.team=team
	b.data=sim.type_for(team,b.type)
	b.energy=mini(b.energy,b.data.get("energy_max",0))
	for id in b.passengers:
		if sim.live(id):
			transfer(sim,sim.actors[id],team)
	for id in b.wing:
		if sim.live(id):
			transfer(sim,sim.actors[id],team)
	sim.recount()
	sim.reveal()

func recall(sim,a: Dictionary,at: int) -> void:
	var center: Vector2i=sim.point(at)
	for b in sim.actors:
		if b.hp<=0 or b.hidden or b.team!=a.team or b.data.building or b.id==a.id or b.burrowed or b.left or b.status.has("stasis") or b.type in [13,14,35,36,73,85,97]:
			continue
		if center.distance_squared_to(sim.point(b.cell))>6.25:
			continue
		var dest: int=sim.nearby(a.cell,b.data.flying,5,b.id)
		if dest<0:
			continue
		sim.set_order(b,"idle")
		sim.mark(b,false)
		b.kin={}
		b.move=0
		b.cell=dest
		b.prev=dest
		b.travel_end=sim.tick
		sim.mark(b,true)
		sim.Cargo.sync(sim,b)
	flash(sim,a.cell,RECALL,2.5)
	sim.reveal()

func complete(sim,job: Dictionary) -> void:
	if not sim.live(job.source):
		return
	var a: Dictionary=sim.actors[job.source]
	if a.team!=job.team or a.hidden:
		return
	match job.kind:
		ARCHON,DARK_ARCHON:
			a.status.erase("merging")
			sim.mark(a,false)
			a.type=job.result
			a.data=sim.type_for(a.team,a.type)
			sim.mark(a,true)
			a.hp=a.data.hp*256
			a.shield=a.data.shield*256
			a.energy=a.data.get("energy_start",0)
			a.energy_fraction=0
			a.cloak=a.data.cloak
			a.next_spell=0
			sim.recount()
			flash(sim,a.cell,job.kind)
		INFEST:
			a.status.erase("infesting")
			if not sim.live(job.target) or blocked(a):
				return
			var b: Dictionary=sim.actors[job.target]
			if not accepts(sim,a,b,INFEST) or sim.distance(a.cell,b)>1:
				return
			sim.mark(b,false)
			for child in sim.actors:
				if child.parent==b.id:
					child.parent=-1
					child.detached=true
			b.type=130
			b.queue.clear()
			b.research={}
			transfer(sim,b,a.team)
			b.hp=b.data.hp*256
			sim.mark(b,true)
			sim.recount()
		RECALL:
			if not blocked(a):
				recall(sim,a,job.at)
		YAMATO:
			if a.order!="yamato" or a.target!=job.target or a.cast_tick+45!=job.due:
				return
			sim.finish(a)
			if not blocked(a) and sim.live(job.target):
				var b: Dictionary=sim.actors[job.target]
				if not b.hidden:
					flash(sim,b.cell,YAMATO,1.25)
					Combat.apply_damage(sim,b,damage[30]*256,1,1,a.team)

func scan_vision(sim) -> void:
	for cloud in clouds:
		if cloud.kind!=SCAN or not sim.shares_sight(cloud.team):
			continue
		var p: Vector2i=sim.point(cloud.at)
		for i in sim.cells(Rect2i(p-Vector2i(10,10),Vector2i(21,21))):
			if p.distance_squared_to(sim.point(i))<=100:
				sim.vision[i]=1
				sim.seen[i]=1
				sim.detectors[i]=1

func scanned(sim,team: int,cell: int) -> bool:
	for cloud in clouds:
		if cloud.kind==SCAN and cloud.team==team and sim.point(cloud.at).distance_squared_to(sim.point(cell))<=100:
			return true
	return false

func update_fields(sim) -> void:
	arbiters.clear()
	for a in sim.actors:
		if a.hp>0 and a.type in [71,86] and not a.hidden and not a.illusion and not blocked(a) and not a.disabled:
			arbiters.append(a)
	for b in sim.actors:
		b.aura=false
		if b.hp<=0 or b.hidden or b.data.building or b.type in [71,86,14,33] or b.resource:
			continue
		for a in arbiters:
			if a.team==b.team and sim.point(a.cell).distance_squared_to(sim.point(b.cell))<=16:
				b.aura=true
				break

func under(sim,b: Dictionary,k: int) -> bool:
	if clouds.is_empty() or b.data.flying:
		return false
	for cloud in clouds:
		if cloud.kind==k:
			var delta: Vector2i=(sim.point(cloud.at)-sim.point(b.cell)).abs()
			if maxi(delta.x,delta.y)<RADIUS[k]:
				return true
	return false

func misses(sim,b: Dictionary,gun: Dictionary) -> bool:
	# Melee, line attacks and splash can still hurt units under a swarm.
	return not b.data.building and gun.range>32 and gun.index not in [25,26,70,71,82,109] and under(sim,b,SWARM)

func corrosion(sim,team: int,at: int) -> void:
	for b in sim.actors:
		if b.hp<=0 or b.hidden or not b.data.flying or b.invulnerable or not sim.enemy(team,b.team) or b.status.has("stasis"):
			continue
		if sim.point(at).distance_squared_to(sim.point(b.cell))<=4:
			if b.spores.size()==9:
				b.spores.pop_front()
			b.spores.append(sim.tick+600)
			b.status.spores=sim.tick+600

func update(sim) -> void:
	for i in range(pulses.size()-1,-1,-1):
		if pulses[i].end<=sim.tick:
			pulses.remove_at(i)
	for i in range(pending.size()-1,-1,-1):
		var job: Dictionary=pending[i]
		if job.due<=sim.tick:
			pending.remove_at(i)
			complete(sim,job)
	var refresh := false
	for i in range(clouds.size()-1,-1,-1):
		var c: Dictionary=clouds[i]
		if sim.tick>=c.end:
			clouds.remove_at(i)
			refresh=refresh or c.kind==SCAN
		elif c.kind==STORM and (sim.tick-c.start)%8==1:
			for b in sim.actors:
				if b.hp<=0 or b.hidden or b.resource or b.data.building or b.invulnerable or b.storm_until>sim.tick:
					continue
				if sim.point(c.at).distance_squared_to(sim.point(b.cell))<=2.25:
					b.storm_until=sim.tick+8
					Combat.apply_damage(sim,b,damage[84]*256,4,1,c.team)
	if refresh:
		sim.reveal()
	update_launches(sim)

func status_tick(sim,a: Dictionary) -> void:
	if a.expires>=0 and sim.tick>=a.expires:
		sim.remove_actor(a,-1,false,false)
		return
	if a.status.is_empty():
		return
	while not a.spores.is_empty() and a.spores[0]<=sim.tick:
		a.spores.pop_front()
	for s in a.status.keys():
		if a.status[s]>=0 and a.status[s]<=sim.tick:
			a.status.erase(s)
			if s=="matrix":
				a.matrix=0
	if a.status.has("stasis"):
		return
	if a.status.has("plague") and (a.status.plague-sim.tick)%8==7:
		a.hp=mini(a.hp,maxi(256,a.hp-damage[60]*256/75))
	if a.status.has("irradiated") and (a.status.irradiated-sim.tick)%8==7:
		for b in sim.actors:
			if b.hp<=0 or b.data.building or not organic(b) or b.type in [35,36,97]:
				continue
			if b.id!=a.id and (a.burrowed or b.burrowed or a.carrier!=b.carrier or (a.carrier<0 and sim.point(a.cell).distance_squared_to(sim.point(b.cell))>1)):
				continue
			Combat.apply_damage(sim,b,damage[34]*256/75,4,1,a.radiator)

func restore_points(sim,a: Dictionary,b: Dictionary,k: int) -> void:
	var rate := cost(sim,k)
	if a.energy<rate or b.healed_at==sim.tick or not accepts(sim,a,b,k):
		return
	var room: int=(b.data.hp*256-b.hp) if k==HEAL else (b.data.shield*256-b.shield)
	var charges := 1 if k==HEAL else mini(5,mini(a.energy,ceili(room/512.0)))
	if k==HEAL:
		b.hp+=mini(room,2*256)
	else:
		b.shield+=mini(room,charges*512)
	a.energy-=rate*charges
	b.healed_at=sim.tick
	a.cast_tick=sim.tick
	a.next_spell=sim.tick+(3 if k==HEAL else 2)
	flash(sim,b.cell,k,0.4)

func healing(sim,a: Dictionary) -> bool:
	var k := BATTERY if a.type==172 else HEAL
	if a.next_spell>sim.tick:
		return a.order=="heal"
	if a.order=="heal":
		if not sim.live(a.target) or a.energy<cost(sim,k) or not accepts(sim,a,sim.actors[a.target],k):
			sim.finish(a)
			return false
		var b: Dictionary=sim.actors[a.target]
		if in_range(sim,a,k,b.cell,b.id):
			restore_points(sim,a,b,k)
		elif k==HEAL:
			sim.walk(a,b.cell)
		else:
			sim.finish(a)
		return true
	if k!=HEAL or a.order not in ["idle","hold","advance"] or (a.id+sim.tick)%4 or not allows(sim,a,HEAL) or a.energy<cost(sim,HEAL):
		return false
	for b in sim.actors:
		if accepts(sim,a,b,k) and b.healed_at!=sim.tick and in_range(sim,a,k,b.cell,b.id):
			restore_points(sim,a,b,k)
			return true
	return false

func recharge(sim,a: Dictionary) -> void:
	if not sim.live(a.target) or a.stuck>16:
		sim.finish(a)
		return
	var battery: Dictionary=sim.actors[a.target]
	if battery.left or battery.disabled or not battery.energy or not allows(sim,battery,BATTERY) or not accepts(sim,battery,a,BATTERY):
		sim.finish(a)
		return
	if not in_range(sim,battery,BATTERY,a.cell,a.id):
		sim.approach(a,battery)
	elif battery.next_spell<=sim.tick:
		restore_points(sim,battery,a,BATTERY)


# Stagger decisions across the simulation second. Town scripts still choose
# what to research and where to move. Only react to nearby detectable units.
const TACTICS := {
	1:[LOCKDOWN], 9:[EMP,IRRADIATE,MATRIX], 12:[YAMATO], 34:[RESTORE,FLARE],
	45:[INFEST,BROOD,ENSNARE,PARASITE], 46:[PLAGUE,SWARM], 60:[WEB],
	63:[FEEDBACK,CONTROL,MAELSTROM], 67:[STORM], 71:[STASIS], 172:[BATTERY]
}

func tactics(sim,a: Dictionary) -> void:
	if a.illusion or a.hidden or a.left or a.burrowed or a.next_spell>sim.tick or sim.profiles.has(a.team):
		return
	if a.type in [72,81,82,83] and a.queue.is_empty() and stock(a)<capacity(sim,a):
		sim.produce(a.team,PAYLOAD[a.type],a.id)
	if a.order not in ["idle","hold","advance","attack"] or not TACTICS.has(a.type):
		return
	var reach_squared: int=1 if a.status.has("blind") else a.data.sight*a.data.sight
	for k in TACTICS[a.type]:
		if error(sim,a,k)!="":
			continue
		var support: bool=k in [RESTORE,MATRIX,SWARM,BATTERY]
		var best := -1
		var score := -1
		for b in sim.actors:
			if b.hp<=0 or b.hidden or b.resource or b.invulnerable or b.team>=8 or b.left or b.id==a.id or b.status.has("stasis"):
				continue
			if (support and b.team!=a.team) or (not support and not sim.enemy(a.team,b.team)):
				continue
			var d: int=sim.point(a.cell).distance_squared_to(sim.point(b.cell))
			if d>reach_squared or not in_range(sim,a,k,b.cell,b.id) or (not support and not sim.detected(a.team,b)):
				continue
			if k not in POINT and not accepts(sim,a,b,k):
				continue
			if not suitable(b,k) or (k==SWARM and under(sim,b,k)) or (k==WEB and under(sim,b,k)):
				continue
			var priority: int=b.data.get("destroy_score",0)-d+256
			if priority>score:
				score=priority
				best=b.id
		if best<0:
			continue
		var at: int=sim.actors[best].cell
		if not support and k in POINT:
			var radius: float=RADIUS[k]
			var unsafe := false
			for ally in sim.actors:
				if ally.hp>0 and not ally.hidden and sim.allied(a.team,ally.team) and sim.point(ally.cell).distance_squared_to(sim.point(at))<=radius*radius:
					unsafe=true
					break
			if unsafe:
				continue
		if order(sim,a.id,k,at,best,true):
			a.next_spell=maxi(a.next_spell,sim.tick+(2 if k==BATTERY else 48))
			return

static func suitable(b: Dictionary,k: int) -> bool:
	match k:
		EMP: return b.energy>=75 or b.shield>=80*256
		IRRADIATE: return organic(b)
		MATRIX: return b.hp<b.data.hp*256 and b.hp>0
		YAMATO,CONTROL: return b.data.hp+b.data.shield>=150
		ENSNARE: return not b.data.building and not b.status.has("ensnared")
		PLAGUE: return b.hp>256 and not b.status.has("plague")
		STORM: return not b.data.building
		STASIS: return not b.data.building and not blocked(b)
		MAELSTROM: return organic(b) and not b.data.building and not blocked(b)
		SWARM: return not b.data.flying and not b.data.building and b.hp<b.data.hp*256
		WEB: return not b.data.flying and not b.data.air.is_empty()
		FLARE: return b.data.detector
	return true
