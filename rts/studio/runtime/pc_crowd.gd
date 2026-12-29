# SPDX-License-Identifier: MIT
# Mobile centers are indexed once, in their CHK cell. A query expands by the
# largest body on that plane, then tests the actual asymmetric pixel bounds.
extends RefCounted

const FP := 256
const TILE := 32*FP
const STEP := 8*FP
var buckets := [{},{}]
var margin := [Vector2i.ZERO,Vector2i.ZERO]

static func mobile(t: Dictionary) -> bool:
	return t.has("extent_before") and (not t.building or t.flying)

static func bounds(t: Dictionary,p: Vector2i) -> Rect2i:
	# units.dat includes the last pixel. Rect2i excludes the end.
	return Rect2i(p-t.extent_before,t.extent_before+t.extent_after+Vector2i.ONE*FP)

func mark(sim,a: Dictionary,add: bool) -> void:
	var plane := int(a.data.flying)
	var index: Dictionary=buckets[plane]
	var ids: Array=index.get_or_add(a.cell,[])
	if add:
		if a.id not in ids:
			ids.insert(ids.bsearch(a.id),a.id)
		margin[plane]=margin[plane].max(a.data.extent_before).max(a.data.extent_after+Vector2i.ONE*FP)
	else:
		ids.erase(a.id)
		if ids.is_empty():
			index.erase(a.cell)
	# Preserve a stable representative for legacy cell lookups. Removing a
	# passenger, for example, must not clear a neighbor's occupancy.
	var layer: PackedInt32Array=sim.sky if plane else sim.ground
	if layer[a.cell]<0 or layer[a.cell]==a.id or layer[a.cell] in ids:
		layer[a.cell]=-1 if ids.is_empty() else ids[0]

func nearby(sim,area: Rect2i,flying: bool) -> Array:
	var plane := int(flying)
	var index: Dictionary=buckets[plane]
	var low := Vector2i.ZERO.max((area.position-margin[plane])/TILE)
	var high := Vector2i(sim.width-1,sim.height-1).min((area.end+margin[plane])/TILE)
	var result := []
	for y in range(low.y,high.y+1):
		for x in range(low.x,high.x+1):
			var at: int=y*sim.width+x
			if index.has(at):
				result.append_array(index[at])
	return result

func occupied(sim,area: Rect2i,flying: bool,skip:=-1,ignore:={}) -> bool:
	for id in nearby(sim,area,flying):
		if id==skip or ignore.has(id):
			continue
		var b: Dictionary=sim.actors[id]
		if area.intersects(bounds(b.data,sim.Motion.position(sim,b))):
			return true
	return false

# The center of a moving body must stay outside this open interval on at
# least one axis. Touching edges are legal, even when sliding along a wall.
static func exclusion(t: Dictionary,obstacle: Rect2i) -> Rect2i:
	var low: Vector2i=obstacle.position-t.extent_after-Vector2i.ONE*FP
	return Rect2i(low,obstacle.end+t.extent_before-low)

static func crosses(start: Vector2i,stop: Vector2i,box: Rect2i) -> bool:
	var enter := 0.0
	var leave := 1.0
	for axis in 2:
		var speed := stop[axis]-start[axis]
		var low := box.position[axis]-start[axis]
		var high := box.end[axis]-start[axis]
		if speed==0:
			if low>=0 or high<=0:
				return false
		else:
			var u := float(low)/speed
			var v := float(high)/speed
			enter=maxf(enter,minf(u,v))
			leave=minf(leave,maxf(u,v))
			if enter>=leave:
				return false
	return true

func blocker(sim,a: Dictionary,start: Vector2i,stop: Vector2i) -> int:
	var sweep := bounds(a.data,start).merge(bounds(a.data,stop))
	for id in nearby(sim,sweep,a.data.flying):
		if id==a.id:
			continue
		var b: Dictionary=sim.actors[id]
		var rect := bounds(b.data,sim.Motion.position(sim,b))
		if not sweep.intersects(rect):
			continue
		var box := exclusion(a.data,rect)
		if crosses(start,stop,box):
			# A morph can enlarge a body in place. Allow it to separate.
			if box.grow_individual(-1,-1,0,0).has_point(start) and Vector2(stop-start).dot(Vector2(start-box.get_center()))>0:
				continue
			return id
	return -1

# Break a mutual wait at a merge. The higher ID takes one body width
# to the side, using the usual turn and stride budget. Never push a
# stationary neighbor or move either unit through the side of a passage.
func sidestep(sim,a: Dictionary,b: Dictionary,goal: Vector2i) -> Vector2i:
	var from: Vector2i=a.kin.pos
	var travel := goal-from
	var lateral := 1 if absi(travel.x)>=absi(travel.y) else 0
	var direction := signi(from[lateral]-b.kin.pos[lateral])
	if not direction:
		direction=1
	var width := bounds(a.data,from).size[lateral]
	for distance in [width,STEP]:
		for side in [direction,-direction]:
			var to := from
			to[lateral]+=side*distance
			if sim.motion.paths.clear_body(sim,bounds(a.data,from).merge(bounds(a.data,to)),a.data.flying,a.id) and blocker(sim,a,from,to)<0:
				return to
	return -Vector2i.ONE

func fits(sim,t: Dictionary,p: Vector2i,skip:=-1,ignore:={},reserved:=[]) -> bool:
	var body := bounds(t,p)
	for other in reserved:
		if body.intersects(other):
			return false
	if not sim.motion.paths.clear_body(sim,body,t.flying,skip):
		return false
	return not occupied(sim,body,t.flying,skip,ignore)

# Keep a precise CHK placement or order when legal. Otherwise search the
# walk grid in expanding rings, including the bias for off-center bodies.
func spot(sim,t: Dictionary,wanted: Vector2i,skip:=-1,ignore:={},reserved:=[],radius:=16) -> Vector2i:
	if fits(sim,t,wanted,skip,ignore,reserved):
		return wanted
	var bias: Vector2i=t.get("anchor",Vector2i.ZERO)*FP
	var base := ((wanted-bias+Vector2i.ONE*(STEP/2))/STEP)*STEP+bias
	var best := -Vector2i.ONE
	var distance := (radius+2)*(radius+2)*STEP*STEP*2
	for r in range(radius+1):
		for y in range(-r,r+1):
			var stride := 1 if absi(y)==r else 2*r
			for x in range(-r,r+1,stride):
				var p := base+Vector2i(x,y)*STEP
				var d := p.distance_squared_to(wanted)
				if d<distance and fits(sim,t,p,skip,ignore,reserved):
					best=p
					distance=d
		if best.x>=0 and distance<=r*r*STEP*STEP:
			break
	return best

func occupants(sim,at: int,aim: Vector2i) -> Array:
	var hit := []
	var fallback := []
	var point: Vector2i=sim.Motion.center(sim,at) if aim.x<0 else aim
	for flying in [true,false]:
		var ids: Array=buckets[int(flying)].get(at,[]).duplicate()
		var rep: int=sim.sky[at] if flying else sim.ground[at]
		if rep>=0 and rep not in ids:
			ids.append(rep)
		if aim.x>=0:
			for id in nearby(sim,Rect2i(point,Vector2i.ONE),flying):
				if id not in ids:
					var a: Dictionary=sim.actors[id]
					if bounds(a.data,sim.Motion.position(sim,a)).has_point(point):
						ids.append(id)
		var distances := {}
		for id in ids:
			distances[id]=point.distance_squared_to(sim.Motion.position(sim,sim.actors[id]))
		ids.sort_custom(func(i,j):return distances[i]<distances[j] or (distances[i]==distances[j] and i<j))
		for id in ids:
			var a: Dictionary=sim.actors[id]
			if aim.x<0 or not mobile(a.data) or bounds(a.data,sim.Motion.position(sim,a)).has_point(point):
				hit.append(id)
			else:
				fallback.append(id)
	return hit+fallback

# On a shared single-file route, stagger departures in order of arrival.
# Members at the back can start earlier when they have farther to travel.
func departures(sim,members: Array,origins: Dictionary,center: Vector2i,size: Vector2i) -> Dictionary:
	var front: int=members[0]
	for id in members:
		var distance: int=origins[id].distance_squared_to(center)
		var best: int=origins[front].distance_squared_to(center)
		if distance<best or (distance==best and id<front):
			front=id
	var entry: Vector2i=sim.motion.paths.bottleneck(sim,size/STEP,origins[front],center)
	if entry.x<0:
		return {}
	return spacing(sim,members,origins,entry,size)

static func spacing(sim,members: Array,origins: Dictionary,entry: Vector2i,size: Vector2i,gap:=2*STEP) -> Dictionary:
	members.sort_custom(func(i,j):
		var di: int=origins[i].distance_squared_to(entry)
		var dj: int=origins[j].distance_squared_to(entry)
		return di<dj or (di==dj and i<j))
	var available := 0
	var times := {}
	for id in members:
		var a: Dictionary=sim.actors[id]
		# Larger bodies need more time to turn onto the center line.
		var speed := maxi(FP,a.data.pace*2/3 if maxi(size.x,size.y)>TILE else a.data.pace)
		var travel := roundi(origins[id].distance_to(entry)/speed)
		times[id]=sim.tick+maxi(0,available-travel)
		available=maxi(available,travel)+ceili(float(maxi(size.x,size.y)+gap)/speed)+1
	return times

# Assign rows in world-space order, independent of selection order. Ground
# and air plan separately so both can occupy the same destination.
func formation(sim,group: Array,at: int,aim: Vector2i,order: String,append: bool) -> void:
	var center: Vector2i=sim.Motion.center(sim,at) if aim.x<0 else aim
	for flying in [false,true]:
		var members := []
		var sum := Vector2i.ZERO
		var origins := {}
		var size := Vector2i.ZERO
		for a in group:
			if a.data.flying!=flying:
				continue
			members.append(a.id)
			origins[a.id]=sim.Motion.position(sim,a)
			sum+=origins[a.id]
			size=size.max(bounds(a.data,Vector2i.ZERO).size)
		if members.is_empty():
			continue
		size=((size+Vector2i.ONE*(STEP-1))/STEP)*STEP
		var times := {}
		if not flying and not append and members.size()>1:
			times=departures(sim,members,origins,center,size)
		var wide := maxi(size.x,size.y)>TILE
		var pitch := size+Vector2i.ONE*STEP*2 if wide else size
		var columns := ceili(sqrt(members.size()))
		# Keep narrow columns after a single-file crossing. Small units
		# can form deeper ranks without extending back into the exit.
		if not times.is_empty():
			var scale := 0.5 if wide else float(maxi(size.x,size.y))/TILE
			columns=mini(columns,maxi(3,ceili(sqrt(members.size()*scale))))
		var rows := ceili(float(members.size())/columns)
		# Send the front ranks to the far side first. The last rank can
		# then close without having to get through settled neighbors.
		var travel := center-sum/members.size()
		var axis := 1 if flying else travel.abs().max_axis_index()
		var side := 1-axis
		var direction := 1 if travel[axis]>=0 else -1
		members.sort_custom(func(i,j):
			var lead: int=origins[i][axis]-origins[j][axis]
			return lead*direction>0 or (lead==0 and i<j))
		# Moving groups can exchange positions. A body leaving the target
		# area need not distort the final formation, but it still blocks
		# every actual stride until it has moved away.
		var leaving := origins.duplicate()
		var reach := pitch*maxi(rows,columns)
		for id in nearby(sim,Rect2i(center-reach,2*reach),flying):
			var b: Dictionary=sim.actors[id]
			if b.order=="move" and b.goal_pos.x>=0 and sim.allied(sim.player,b.team):
				var delta: Vector2i=(b.goal_pos-center).abs()
				if delta.x>reach.x or delta.y>reach.y:
					leaving[id]=true
		var reserved := []
		for row in rows:
			var line := members.slice(row*columns,(row+1)*columns)
			line.sort_custom(func(i,j):
				var across: int=origins[i][side]-origins[j][side]
				return across<0 or (across==0 and i<j))
			for col in line.size():
				var a: Dictionary=sim.actors[line[col]]
				var offset := Vector2i.ZERO
				offset[axis]=(rows-1-2*row)*direction*pitch[axis]/2
				offset[side]=(2*col+1-line.size())*pitch[side]/2
				var p := spot(sim,a.data,center+offset,a.id,leaving,reserved)
				if p.x<0:
					continue
				reserved.append(bounds(a.data,p))
				sim.set_order(a,order,sim.cell(p/TILE),-1,append,p)
				if times.has(a.id):
					a.depart=times[a.id]
