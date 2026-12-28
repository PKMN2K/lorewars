# SPDX-License-Identifier: MIT
# Per-match state. The simulation supplies the clock and owns all world mutations.
extends RefCounted

const Defs := preload("res://trigger_defs.gd")
var rules := []
var scripted := false
var fired := PackedInt32Array()
var previous := PackedByteArray()
var switches := {}
var objectives := {}
var notices := []
var spawned := 0
var skipped := 0
var last_rule := ""

func _init(data: Dictionary) -> void:
	rules=data.rules.duplicate(true)
	scripted=data.scripted
	fired.resize(rules.size())
	previous.resize(rules.size())

func compare(value: int,cmp: int,threshold: int) -> bool:
	return value>=threshold if cmp==0 else value==threshold if cmp==1 else value<=threshold

func matches(sim,c: Dictionary) -> bool:
	var team: int=c.get("team",-1)
	if team<0:
		team=sim.player
	match c.op:
		"balance": return compare(sim.balance(team,c.resource),c.cmp,c.amount)
		"minerals": return compare(sim.credits[team],c.cmp,c.amount)
		"gas": return compare(sim.gas[team],c.cmp,c.amount)
		"elapsed": return compare(sim.tick/sim.HZ,c.cmp,c.seconds)
		"upgrade": return compare(sim.level(team,c.tech),c.cmp,c.level)
		"flag": return switches.get(c.slot,0)==c.state
	var count := 0
	for a in sim.actors:
		if a.team!=team or (a.hp<=0)!=(c.op=="lost") or a.resource:
			continue
		if c.kind>=0 and a.type!=c.kind:
			continue
		if (c.kind==-2 and a.data.building) or (c.kind==-3 and not a.data.building) or (c.kind==-4 and not a.data.depot):
			continue
		if c.op=="area" and (a.hidden or sim.point(a.cell).distance_squared_to(Vector2i(c.x,c.y))>c.radius*c.radius):
			continue
		count+=1
	return compare(count,c.cmp,c.count)

func passes(sim,r: Dictionary) -> bool:
	if r.conditions.is_empty():
		return true
	for c in r.conditions:
		if matches(sim,c)==r.any:
			return r.any
	return not r.any

func notify_player(sim,text: String,seconds: int) -> void:
	if notices.size()>=3:
		notices.pop_front()
	notices.append({"text":text,"until":sim.tick+seconds*sim.HZ})

func reinforce(sim,a: Dictionary,team: int) -> void:
	var arrived := 0
	for i in a.count:
		if spawned>=Defs.MAX_SPAWNS or not sim.types.has(a.kind) or sim.types[a.kind].building:
			break
		var id: int=sim.spawn(a.kind,team,a.x+a.y*sim.width)
		if id<0:
			break
		spawned+=1
		arrived+=1
		if a.advance:
			sim.set_order(sim.actors[id],"advance",a.tx+a.ty*sim.width)
	if arrived<a.count:
		skipped+=a.count-arrived
		notify_player(sim,"Reinforcement limit reached." if spawned>=Defs.MAX_SPAWNS else "No room for all reinforcements.",4)
	if arrived:
		sim.participants[team]=true
		if sim.enemy(team,sim.player):
			sim.cpu[team]=true

func execute(sim,a: Dictionary) -> void:
	var team: int=a.get("team",-1)
	if team<0:
		team=sim.player
	match a.op:
		"objective": objectives[a.slot]={"text":a.text,"complete":false}
		"complete":
			if objectives.has(a.slot):
				objectives[a.slot].complete=true
		"message": notify_player(sim,a.text,a.duration)
		"switch": switches[a.slot]=a.state
		"grant": sim.grant(team,a.resource,a.amount)
		"give":
			sim.credits[team]=mini(1000000000,sim.credits[team]+a.minerals)
			sim.gas[team]=mini(1000000000,sim.gas[team]+a.gas)
		"spawn": reinforce(sim,a,team)
		"ping":
			sim.last_ping=a.x+a.y*sim.width
			sim.ping_tick=sim.tick
		"win": sim.winner=sim.player
		"lose": sim.winner=1 if sim.player==0 else 0

# Each rule gets one turn per tick. Later rules see earlier actions without recursion.
func evaluate(sim) -> void:
	for i in range(notices.size()-1,-1,-1):
		if notices[i].until<=sim.tick:
			notices.remove_at(i)
	var before := spawned
	for i in rules.size():
		var r: Dictionary=rules[i]
		if sim.winner>=0:
			break
		if not r.enabled:
			continue
		match r.event:
			"start":
				if sim.tick!=0: continue
			"after":
				if sim.tick!=r.seconds*sim.HZ: continue
			"every":
				if sim.tick==0 or sim.tick%(r.seconds*sim.HZ)!=0: continue
			"when":
				if fired[i]: continue
		var ready := passes(sim,r)
		var fire: bool=ready and (r.event!="edge" or not previous[i])
		previous[i]=int(ready)
		if not fire:
			continue
		fired[i]+=1
		last_rule=r.name
		for a in r.actions:
			execute(sim,a)
	if before!=spawned:
		sim.recount()
		sim.reveal()
		sim.update_zones()
