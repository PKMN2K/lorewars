# SPDX-License-Identifier: MIT
# Stable actor IDs stay alive in cargo. Only the vehicle occupies the grid.
extends RefCounted

const Native := preload("res://runtime/combat.gd")
const Book := preload("res://runtime/pc_research.gd")
enum { CHECK, BOARD, UNLOAD, DESTROY }
enum { BLOCKED, APPROACH, EMBARK, DEPLOY, LOST }

static func enabled(sim,b: Dictionary) -> bool:
	return b.type!=42 or sim.level(b.team,Book.FIRST+24)>0

static func space(sim,a: Dictionary) -> int:
	if a.left or a.disabled or a.hidden or a.burrowed or a.illusion or sim.Powers.blocked(a):
		return 0
	if a.data.get("room",0)>0:
		return a.data.room-a.occupied if enabled(sim,a) else 0
	if a.data.building or a.data.flying or not a.data.speed or a.order=="board":
		return 0
	return -a.data.get("space",255)

static func rule(sim,b: Dictionary,a: Dictionary,op: int,at:=-1) -> int:
	if b.type not in [11,42,69,125] or not b.data.get("room",0) or not a.data.has("space"):
		return BLOCKED
	var invalid: bool=b.left>0 or b.disabled or b.team!=a.team
	if op in [CHECK,BOARD]:
		invalid=invalid or b.illusion or a.illusion or sim.Powers.blocked(a) or sim.Powers.blocked(b) or a.burrowed or a.hidden or a.disabled or a.left>0 or a.data.flying or a.data.building or not a.data.speed
	var state: PackedInt32Array=ClassDB.class_call_static(Native.CLASS,&"transport",
		PackedInt32Array([b.type,b.data.room,b.occupied,int(enabled(sim,b)),a.type,a.data.space,
			sim.distance(a.cell,b),int(invalid),at,op]))
	b.occupied=state[2]
	return state[9]

static func order(sim,passenger: int,vehicle: int,append:=false) -> bool:
	if not sim.live(passenger) or not sim.live(vehicle):
		return false
	var a: Dictionary=sim.actors[passenger]
	var b: Dictionary=sim.actors[vehicle]
	if rule(sim,b,a,CHECK)!=APPROACH:
		return false
	sim.set_order(a,"board",-1,vehicle,append)
	return true

static func tick(sim,a: Dictionary) -> void:
	if not sim.live(a.target) or a.stuck>14:
		sim.finish(a)
		return
	var b: Dictionary=sim.actors[a.target]
	if a.move>0:
		return
	match rule(sim,b,a,BOARD):
		BLOCKED: sim.finish(a)
		APPROACH: sim.approach(a,b)
		EMBARK:
			sim.mark(a,false)
			sim.set_order(a,"hold")
			sim.selected.erase(a.id)
			a.hidden=true
			a.kin={}
			a.carrier=b.id
			a.fired=-100000
			b.passengers.append(a.id)
			if sim.campaign_runtime!=null:
				if b.type==125:
					sim.campaign_runtime.garrisoned+=1
				else:
					sim.campaign_runtime.embarked+=1
			sync(sim,b)

static func sync(sim,b: Dictionary) -> void:
	for id in b.passengers:
		var a: Dictionary=sim.actors[id]
		a.cell=b.cell
		a.prev=b.cell

static func detach(sim,a: Dictionary) -> void:
	var b: Dictionary=sim.actors[a.carrier]
	b.passengers.erase(a.id)
	b.occupied-=a.data.space
	a.carrier=-1
	a.hidden=false

static func release(sim,b: Dictionary,a: Dictionary,destroyed:=false,killer:=-1,silent:=false) -> bool:
	if a.carrier!=b.id:
		return false
	var at := -1
	if not destroyed or b.type==125:
		at=sim.nearby(b.cell,false,3,a.id)
	var result := rule(sim,b,a,DESTROY if destroyed else UNLOAD,at)
	if result==BLOCKED:
		return false
	b.passengers.erase(a.id)
	a.carrier=-1
	if result==LOST:
		sim.remove_actor(a,killer,silent)
	else:
		sim.set_order(a,"idle")
		a.kin={}
		a.cell=at
		a.prev=at
		a.travel_end=sim.tick
		a.fired=-100000
		sim.mark(a,true)
	return true

static func unload(sim,id: int,destroyed:=false,killer:=-1,silent:=false) -> bool:
	if not destroyed and not sim.live(id):
		return false
	var b: Dictionary=sim.actors[id]
	var changed := false
	for uid in b.passengers.duplicate():
		if release(sim,b,sim.actors[uid],destroyed,killer,silent):
			changed=true
	return changed
