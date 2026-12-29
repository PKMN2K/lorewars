# SPDX-License-Identifier: MIT
# One direction at a time through a narrow ground passage. Rights of way
# belong to active routes. An interrupted order cannot keep a passage shut.
extends RefCounted

const Crowd := preload("res://runtime/pc_crowd.gd")
const STEP := Crowd.STEP
const TILE := Crowd.TILE
var claims := {}
var waiting := {}

func release(id: int) -> void:
	claims.erase(id)
	waiting.erase(id)

static func same_lane(a: Dictionary,b: Dictionary) -> bool:
	if a.axis!=b.axis or absi(a.center-b.center)>STEP*2:
		return false
	var axis: int=a.axis
	var low := maxi(mini(a.start[axis],a.end[axis]),mini(b.start[axis],b.end[axis]))
	var high := mini(maxi(a.start[axis],a.end[axis]),maxi(b.start[axis],b.end[axis]))
	return low<=high+STEP

static func current(sim,id: int,lane: Dictionary) -> bool:
	if not sim.live(id) or sim.actors[id].hidden:
		return false
	var s: Dictionary=sim.actors[id].kin
	if s.get("goal",-1)<0 or s.get("lanes",[]).is_empty():
		return false
	return not s.done and s.tick>=sim.tick-1 and s.revision==sim.nav_revision and is_same(s.lanes[0],lane)

func occupied(sim,team: int,lane: Dictionary) -> bool:
	for id in claims.keys():
		if not current(sim,id,claims[id]):
			claims.erase(id)
		elif lane.direction!=claims[id].direction and sim.allied(team,sim.actors[id].team) and same_lane(lane,claims[id]):
			return true
	return false

# Wait beside the exit. If already in the lane, follow it backwards to
# the first opening. The temporary route uses the normal collision checks.
func turnout(sim,a: Dictionary,lane: Dictionary) -> Array[Vector2i]:
	var from: Vector2i=a.kin.pos
	var axis: int=lane.axis
	var side := 1-axis
	var dir: int=lane.direction
	var offset: int=(a.data.clearance[side]+1)*STEP
	var back: int=(a.data.clearance[axis]+1)*STEP
	# Leave a lane clear for the arriving formation. Flank units take
	# the outside positions so the center can follow without crossing.
	var lateral: int=from[side]-lane.center
	if absi(lateral)>=3*offset:
		return []
	var flank := absi(lateral)>=offset/2
	var hand := signi(lateral) if flank else dir
	# A center member can use either side. Favor the less crowded
	# flank in its own rank so both files have a clear return path.
	if not flank:
		var area := Rect2i(from-Vector2i.ONE*2*offset,Vector2i.ONE*4*offset)
		var balance := 0
		for id in sim.motion.crowd.nearby(sim,area,false):
			var other: Dictionary=sim.actors[id]
			if id==a.id or not sim.allied(a.team,other.team):
				continue
			var delta: Vector2i=sim.Motion.position(sim,other)-from
			if absi(delta[axis])<back/2 and absi(delta[side])<=2*offset:
				balance+=signi(delta[side])
		if balance:
			hand=-signi(balance)
	var room := offset*(4 if flank else 3)
	var reservations := []
	for id in waiting.keys():
		if not current(sim,id,waiting[id]):
			waiting.erase(id)
			continue
		var b: Dictionary=sim.actors[id]
		if sim.allied(a.team,b.team) and not b.kin.path.is_empty():
			reservations.append(Crowd.bounds(b.data,b.kin.path.back()))
	var p := from
	if (lane.start[axis]-p[axis])*dir<back:
		p[axis]=lane.start[axis]-dir*back
	var limit: int=(sim.width if axis==0 else sim.height)*TILE
	while p[axis]>=0 and p[axis]<limit:
		for distance in [room,room+offset,offset*2,offset]:
			for direction in [hand,-hand]:
				p[side]=lane.center+direction*distance
				if not sim.motion.crowd.fits(sim,a.data,p,a.id,{},reservations):
					continue
				var path: Array[Vector2i]=sim.motion.paths.route(sim,a,p,false)
				if not path.is_empty() and path.back()==p:
					return path
		p[side]=lane.center+a.data.anchor[side]*Crowd.FP
		if not sim.motion.paths.clear_body(sim,Crowd.bounds(a.data,p),false,a.id):
			break
		p[axis]-=dir*STEP
	return []

# Resume the waiting column in distance order rather than letting the
# entire queue converge on the mouth in the same simulation tick.
func resume(sim,team: int,lane: Dictionary) -> void:
	var members := []
	var origins := {}
	var size := Vector2i.ZERO
	for id in waiting.keys():
		if not current(sim,id,waiting[id]):
			waiting.erase(id)
			continue
		if lane.direction!=waiting[id].direction or not sim.allied(team,sim.actors[id].team) or not same_lane(lane,waiting[id]):
			continue
		var a: Dictionary=sim.actors[id]
		members.append(id)
		origins[id]=a.kin.pos
		size=size.max(a.data.clearance*STEP)
		a.kin.goal=-1
		a.kin.parking=false
		a.kin.avoid=true
		a.stuck=0
		waiting.erase(id)
	var times := Crowd.spacing(sim,members,origins,lane.start,size,4*STEP)
	for id in members:
		sim.actors[id].depart=times[id]+1

# Called in the fixed actor order. Simultaneous arrivals therefore have
# deterministic priority. Units in the same direction can follow together.
func wait_at_entry(sim,a: Dictionary) -> bool:
	var s: Dictionary=a.kin
	while not s.lanes.is_empty():
		var lane: Dictionary=s.lanes[0]
		var axis: int=lane.axis
		var dir: int=lane.direction
		if s.parking:
			if not occupied(sim,a.team,lane):
				resume(sim,a.team,lane)
				return true
			return s.index>=s.path.size()
		if (s.pos[axis]-lane.end[axis])*dir>3*TILE:
			s.lanes.pop_front()
			claims.erase(a.id)
			continue
		var ahead: int=(lane.start[axis]-s.pos[axis])*dir
		if ahead>10*TILE or absi(lane.center-s.pos[1-axis])>4*TILE:
			break
		if not occupied(sim,a.team,lane):
			if ahead<=4*TILE:
				claims[a.id]=lane
			break
		s.path=turnout(sim,a,lane)
		s.index=0
		s.parking=true
		s.velocity=0
		waiting[a.id]=lane
		return s.path.is_empty()
	return false
