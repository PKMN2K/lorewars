# SPDX-License-Identifier: MIT
# Positions and body bounds share the PC projectile simulation's 1/256 pixel scale.
extends RefCounted

const Paths := preload("res://runtime/pc_path.gd")
const Crowd := preload("res://runtime/pc_crowd.gd")
const FP := Crowd.FP
const TILE := Crowd.TILE
var crowd := Crowd.new()
var traffic := preload("res://runtime/pc_traffic.gd").new()
var paths: Paths

func _init(count: int) -> void:
	paths=Paths.new(count)

static func configure(t: Dictionary,i: int,u: PackedByteArray,f: PackedByteArray,bank) -> void:
	# Units.dat gives inclusive distances from the sprite center. Static
	# buildings also have combat bounds, often smaller than the building site.
	var at := 12580+8*i
	var left := Vector2i(u.decode_u16(at),u.decode_u16(at+2))
	var right := Vector2i(u.decode_u16(at+4),u.decode_u16(at+6))
	var limit := Vector2i.ONE*(255 if t.building else 63)
	left=left.min(limit)
	right=right.min(limit)
	t.extent_before=left*FP
	t.extent_after=right*FP
	var k := int(u[i])
	if k>=209 or (t.building and not t.liftable):
		return
	# The right and bottom pixels are inclusive. Off-center sprites need
	# an anchor offset to fit in the smallest legal corridor.
	var size := (left+right+Vector2i(8,8))/8
	var mid := (size/2)*8
	t.clearance=size
	t.anchor=mid.clamp(left,size*8-Vector2i.ONE-right)-mid
	t.turn=clampi(f[2508+k],1,128)
	t.pace=clampi(f.decode_u32(418+4*k),0,TILE)
	t.accel=clampi(f.decode_u16(1254+2*k),1,TILE)
	t.halt=mini(f.decode_u32(1672+4*k),TILE*64)
	if f[2926+k]==2 or t.pace<=1:
		# Older projects without timed strides keep their existing speed.
		t.pace=t.speed*FP
		t.accel=0
		t.halt=0
		if bank.has(i):
			var clip: Dictionary=bank.image_for(i).clips.get("move",{})
			if clip.has("stride") and clip.stride.max()>0:
				t.strides=clip

static func positioned(a: Dictionary) -> bool:
	return not a.kin.is_empty() and a.kin.cell==a.cell

static func center(sim,cell: int) -> Vector2i:
	return sim.point(cell)*TILE+Vector2i.ONE*(TILE/2)

static func position(sim,a: Dictionary) -> Vector2i:
	if positioned(a):
		return a.kin.pos
	if a.lifted:
		return center(sim,a.cell)
	var box: Rect2i=sim.footprint(a.type,a.cell)
	var at := box.position*TILE+box.size*(TILE/2)
	if a.move>0 and a.travel>0 and a.prev!=a.cell:
		var delta: Vector2i=sim.point(a.prev)-sim.point(a.cell)
		at+=delta*(TILE*a.move/a.travel)
	return at

# Displacement from the closest point on the attacker to the target body.
# Zero on either axis means the projections on that axis already overlap.
static func separation(from: Vector2i,attacker: Dictionary,to: Vector2i,target: Dictionary) -> Vector2i:
	var delta := to-from
	return delta-delta.clamp(-attacker.extent_before-target.extent_after,attacker.extent_after+target.extent_before)

# The next cell can be adjacent while the unit is still several strides
# away. Find a firing point inside it, or let the caller try another side.
func contact(sim,a: Dictionary,b: Dictionary,tile: int,reach: int) -> Vector2i:
	var origin := position(sim,a) if tile==a.cell else center(sim,tile)
	var target := position(sim,b)
	var delta := separation(origin,a.data,target,b.data)
	var radius := reach*FP
	if Vector2(delta).length()<=radius:
		return origin
	var low: Vector2i=sim.point(tile)*TILE
	var high := low+Vector2i.ONE*(TILE-1)
	var stop := origin+delta-Vector2i(Vector2(delta).normalized()*radius)
	stop=stop.clamp(low,high)
	if Vector2(separation(stop,a.data,target,b.data)).length()>radius:
		# At a corner it may be possible to close the other axis further.
		stop=(origin+delta).clamp(low,high)
		if Vector2(separation(stop,a.data,target,b.data)).length()>radius:
			return -Vector2i.ONE
	if crowd.blocker(sim,a,origin,stop)>=0 or (not a.data.flying and not paths.clear_contact(sim,a,b,origin,stop)):
		return -Vector2i.ONE
	return stop

static func arrived(sim,a: Dictionary,goal: int) -> bool:
	if sim.motion==null or not a.data.has("pace"):
		return a.cell==goal
	if positioned(a) and a.kin.get("goal",-1)==goal and a.kin.done:
		return true
	return position(sim,a)==destination(sim,a,goal)

static func destination(sim,a: Dictionary,goal: int) -> Vector2i:
	if a.goal==goal and a.goal_pos.x>=0:
		return a.goal_pos
	return center(sim,goal)

static func place(a: Dictionary,initial: Vector2i) -> void:
	a.kin={"pos":initial,"prev":initial,"kind":a.type,"cell":a.cell,"tick":-2,
		"velocity":0,"goal":-1,"done":false,"avoid":false}

static func stride(clip: Dictionary,age: int) -> int:
	var length := int(clip.keys.back()[0])
	var loop := int(clip.loop)
	if age>=length and loop>=0:
		age=loop+(age-loop)%(length-loop)
	for i in clip.keys.size():
		if age<clip.keys[i][0]:
			return int(clip.stride[i])*FP
	return int(clip.stride.back())*FP

static func budget(sim,a: Dictionary,remaining: int) -> int:
	var t: Dictionary=a.data
	var s: Dictionary=a.kin
	var speed: int=stride(t.strides,sim.tick-a.travel_start) if t.has("strides") else t.pace
	if t.get("boosted",false):
		speed=853 if a.type==42 else speed*3/2
	if a.stim_until>sim.tick:
		speed=speed*3/2
	if a.status.has("ensnared"):
		speed/=2
	speed=clampi(speed+(sim.bonus(a,5)-sim.bonus(a,7))*FP,0,TILE)
	if not t.accel:
		return speed
	var acceleration: int=t.accel
	if t.get("boosted",false):
		acceleration*=2
	var limit := speed
	if t.halt and speed>0:
		# Apply the recorded braking envelope relative to current top speed.
		var halt: int=t.halt*speed*speed/(t.pace*t.pace)
		if remaining<halt:
			limit=maxi(acceleration,roundi(speed*sqrt(float(remaining)/halt)))
	s.velocity=clampi(limit,maxi(0,s.velocity-acceleration),s.velocity+acceleration)
	return s.velocity

static func turn(a: Dictionary,delta: Vector2i) -> bool:
	var heading := roundi(Vector2(a.body_facing).angle()*256.0/TAU)
	var goal := roundi(Vector2(delta).angle()*256.0/TAU)
	var diff := posmod(goal-heading+128,256)-128
	var step := clampi(diff,-a.data.turn,a.data.turn)
	a.body_facing=Vector2i((Vector2.from_angle((heading+step)*TAU/256.0)*256).round())
	a.facing=a.body_facing
	return absi(diff-step)<=32

static func blocked(a: Dictionary) -> bool:
	a.stuck+=1
	a.move=6
	a.kin.goal=-1
	a.kin.avoid=true
	a.kin.velocity=0
	a.kin.against=-1
	return false

func walk(sim,a: Dictionary,goal: int,contact_at:=-Vector2i.ONE) -> bool:
	if not positioned(a) or a.kin.kind!=a.type:
		var initial: Vector2i=a.kin.pos if positioned(a) else center(sim,a.cell)
		place(a,initial)
	var s: Dictionary=a.kin
	if s.tick==sim.tick:
		return false
	if s.tick+1!=sim.tick:
		s.velocity=0
		s.goal=-1
	s.tick=sim.tick
	s.prev=s.pos
	if s.goal!=goal or s.get("revision",-1)!=sim.nav_revision or contact_at.x>=0:
		s.yielding=false
		s.against=-1
	a.prev=a.cell
	a.travel=0
	if contact_at.x>=0:
		# The target can move every tick. Keep the normal turn, stride and
		# speed budget but discard this short path on any change of order.
		traffic.release(a.id)
		s.parking=false
		s.lanes=[]
		s.path=[contact_at]
		s.index=0
		s.goal=-1
		s.done=false
		s.avoid=false
	elif s.goal!=goal or s.revision!=sim.nav_revision:
		var at := destination(sim,a,goal)
		# A formation already owns distinct destinations. Do not displace
		# them just because a teammate is still passing through.
		if a.goal!=goal or a.goal_pos.x<0:
			at=crowd.spot(sim,a.data,at,a.id)
			if at.x<0:
				return blocked(a)
		traffic.release(a.id)
		s.lanes=[]
		s.parking=false
		s.path=paths.route(sim,a,at,s.avoid,s.lanes)
		if s.avoid and s.path.is_empty():
			# A queue can temporarily seal the only route. Keep following
			# the terrain route as the traffic ahead advances.
			s.path=paths.route(sim,a,at,false,s.lanes)
		if s.path.is_empty():
			return blocked(a)
		s.avoid=false
		s.goal=goal
		s.revision=sim.nav_revision
		s.index=0
		s.done=false
	if s.done:
		return false
	a.move=1
	if contact_at.x<0 and not s.lanes.is_empty() and traffic.wait_at_entry(sim,a):
		return true
	var delta: Vector2i=s.path[s.index]-s.pos
	if delta!=Vector2i.ZERO and not turn(a,delta):
		s.velocity=maxi(0,s.velocity-a.data.accel)
		return true
	if sim.tick>a.travel_end:
		a.travel_start=sim.tick
	a.travel_end=sim.tick+1
	var remaining := roundi(Vector2(delta).length()) if s.index+1==s.path.size() else 2147483647
	var distance := budget(sim,a,remaining)
	while distance>0:
		delta=s.path[s.index]-s.pos
		var length := roundi(Vector2(delta).length())
		var next: Vector2i=s.path[s.index] if length<=distance else s.pos+Vector2i((Vector2(delta).normalized()*distance).round())
		var terrain: bool=contact_at.x<0 and not a.data.flying and not paths.clear_contact(sim,a,a,s.pos,next)
		var obstruction := crowd.blocker(sim,a,s.pos,next)
		if (terrain or obstruction>=0) and s.index+1<s.path.size():
			# When a turn is blocked, pass the corner via the next segment
			# only if the entire shortcut is clear on both grids.
			var after: Vector2i=s.path[s.index+1]
			if (a.data.flying or paths.clear_contact(sim,a,a,s.pos,after)) and crowd.blocker(sim,a,s.pos,after)<0:
				s.index+=1
				continue
		if (terrain or obstruction>=0) and next.x!=s.pos.x and next.y!=s.pos.y:
			# Keep the unobstructed component of a diagonal stride. Retain
			# the same waypoint until the whole body has rounded the corner.
			var axis := delta.abs().min_axis_index()
			for k in [axis,1-axis]:
				var slide := next
				slide[k]=s.pos[k]
				if not a.data.flying and not paths.clear_contact(sim,a,a,s.pos,slide):
					continue
				if crowd.blocker(sim,a,s.pos,slide)<0:
					next=slide
					length=distance+1
					terrain=false
					obstruction=-1
					break
		var cell: int=sim.cell(next/TILE)
		if cell<0 or terrain:
			return blocked(a)
		if obstruction>=0:
			var b: Dictionary=sim.actors[obstruction]
			s.against=obstruction
			if a.id>b.id and b.kin.get("against",-1)==a.id and not s.get("yielding",false) and contact_at.x<0:
				var side := crowd.sidestep(sim,a,b,s.path.back())
				if side.x>=0:
					s.path=[side]
					s.index=0
					s.yielding=true
					s.against=-1
					return true
			# Queue behind moving traffic for a few ticks before rerouting.
			# Never borrow nodes or leave an overlap while waiting.
			if b.move>0 and a.stuck<4:
				a.stuck+=1
				s.velocity=0
				return false
			return blocked(a)
		s.against=-1
		s.pos=next
		if cell!=a.cell:
			sim.mark(a,false)
			a.cell=cell
			s.cell=cell
			sim.mark(a,true)
		if length>distance:
			break
		distance-=length
		s.index+=1
		if s.index==s.path.size():
			if s.parking:
				s.velocity=0
				break
			if s.get("yielding",false):
				s.goal=-1
				s.avoid=true
				a.move=4
			elif a.goal==goal and a.goal_pos.x>=0 and s.pos!=a.goal_pos:
				# A temporary detour may end beside a busy destination.
				return blocked(a)
			else:
				s.done=true
			s.velocity=0
			break
	a.stuck=0
	return true
