# SPDX-License-Identifier: MIT
# A node is the anchor of a unit-sized rectangle on the PC walk grid.
# Keep the 16 VF4 flags separate even on a partly walkable 32-pixel tile.
extends RefCounted

const Crowd := preload("res://runtime/pc_crowd.gd")
const STEP := Crowd.STEP
const MAX_NODES := 2097152
var masks := PackedInt32Array()
var revision := -1
var obstacles: Array[Rect2i]=[]
var grids := {}

func _init(count: int) -> void:
	masks.resize(count)

# A final approach can stop between walk nodes. Check the whole swept body
# against VF4 and other sites, including the two sides of diagonal corners.
# The target's own construction footprint can extend past its actual body.
func clear_contact(sim,a: Dictionary,b: Dictionary,origin: Vector2i,stop: Vector2i) -> bool:
	var body := Crowd.bounds(a.data,origin).merge(Crowd.bounds(a.data,stop))
	return clear_body(sim,body,false,a.id,b.id)

func clear_body(sim,body: Rect2i,flying: bool,skip:=-1,target:=-1) -> bool:
	var low := body.position
	var high := body.end-Vector2i.ONE
	if low.x<0 or low.y<0 or high.x>=sim.width*4*STEP or high.y>=sim.height*4*STEP:
		return false
	if flying:
		return true
	for y in range(low.y/STEP,high.y/STEP+1):
		for x in range(low.x/STEP,high.x/STEP+1):
			var i: int=(y/4)*sim.width+x/4
			var occupant: int=sim.ground[i]
			if sim.blocked[i] or sim.sites.has(i):
				return false
			if occupant>=0 and occupant!=skip and occupant!=target and not Crowd.mobile(sim.actors[occupant].data):
				return false
			if masks[i] and not masks[i]&(1<<((y%4)*4+x%4)):
				return false
	return true

func rebuild(sim) -> void:
	grids.clear()
	obstacles.clear()
	revision=sim.nav_revision
	for i in masks.size():
		var bits := masks[i]
		# A completely closed tile can be opened by a scenario override.
		if sim.blocked[i] or sim.sites.has(i):
			bits=0
		elif bits==0:
			bits=65535
		if bits==65535:
			continue
		var origin: Vector2i=sim.point(i)*4
		if not bits:
			obstacles.append(Rect2i(origin,Vector2i(4,4)))
			continue
		for row in 4:
			var x := 0
			while x<4:
				if not bits&(1<<x):
					var start := x
					while x<4 and not bits&(1<<x):
						x+=1
					obstacles.append(Rect2i(origin+Vector2i(start,row),Vector2i(x-start,1)))
				else:
					x+=1
			bits>>=4
	for b in sim.actors:
		if b.hp>0 and b.data.building and not b.data.flying and not b.hidden:
			var rect: Rect2i=sim.footprint(b.type,b.cell)
			obstacles.append(Rect2i(rect.position*4,rect.size*4))

func grid_for(sim,size: Vector2i,flying:=false) -> AStarGrid2D:
	if revision!=sim.nav_revision:
		rebuild(sim)
	var key := -size if flying else size
	if grids.has(key):
		return grids[key]
	var grid := AStarGrid2D.new()
	var extent := Vector2i(sim.width,sim.height)*4
	# At node p the body covers [p-before, p+after] inclusive.
	var before := size/2
	var after := size-Vector2i.ONE-before
	grid.region=Rect2i(before,extent-before-after)
	grid.diagonal_mode=AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	grid.default_compute_heuristic=AStarGrid2D.HEURISTIC_OCTILE
	grid.default_estimate_heuristic=AStarGrid2D.HEURISTIC_OCTILE
	while not grids.is_empty() and (grids.size()+1)*extent.x*extent.y>MAX_NODES:
		grids.erase(grids.keys()[0])
	grid.update()
	for rect in ([] if flying else obstacles):
		var area := Rect2i(rect.position-after,rect.size+before+after).intersection(grid.region)
		if area.has_area():
			grid.fill_solid_region(area)
	grids[key]=grid
	return grid

# If a tile's center is obstructed, prefer a nearby legal anchor on that tile.
static func nearest(grid: AStarGrid2D,p: Vector2i) -> Vector2i:
	if grid.region.has_point(p) and not grid.is_point_solid(p):
		return p
	var best := Vector2i(-1,-1)
	var distance := 100
	for r in range(1,5):
		for y in range(-r,r+1):
			for x in range(-r,r+1):
				var q := p+Vector2i(x,y)
				var d := x*x+y*y
				if d<distance and grid.region.has_point(q) and not grid.is_point_solid(q):
					best=q
					distance=d
		if distance<=(r+1)*(r+1):
			break
	return best

# Only reroute around mobile units on contention. Restore exactly the nodes
# borrowed from the shared terrain grid, including when there's no route.
static func reserve(sim,a: Dictionary,grid: AStarGrid2D,offset: Vector2i) -> Array[Vector2i]:
	var changed: Array[Vector2i]=[]
	# Only borrow nodes near the contention. A distant crowd will have moved
	# by the time we arrive. Round the open exclusion interval inwards.
	var radius := Vector2i.ONE*8*Crowd.TILE
	var area := Rect2i(a.kin.pos-radius,radius*2)
	for id in sim.motion.crowd.nearby(sim,area,a.data.flying):
		if id==a.id:
			continue
		var b: Dictionary=sim.actors[id]
		var body := Crowd.bounds(b.data,sim.Motion.position(sim,b))
		var box := Crowd.exclusion(a.data,body)
		var low := ((box.position-offset).max(-Vector2i.ONE*STEP)+Vector2i.ONE*STEP)/STEP
		var high := (box.end-offset-Vector2i.ONE)/STEP
		var region := Rect2i(low,high-low+Vector2i.ONE).intersection(grid.region)
		for y in range(region.position.y,region.end.y):
			for x in range(region.position.x,region.end.x):
				var q := Vector2i(x,y)
				if not grid.is_point_solid(q):
					grid.set_point_solid(q)
					changed.append(q)
	return changed

# Stay on the requested center line whenever the body also fits at the
# neighboring anchor. Apply the sprite bias only beside obstructed edges.
static func waypoint(grid: AStarGrid2D,p: Vector2i,offset: Vector2i) -> Vector2i:
	var anchor := p
	for axis in 2:
		if not offset[axis]:
			continue
		var adjacent := anchor
		adjacent[axis]-=signi(offset[axis])
		if grid.region.has_point(adjacent) and not grid.is_point_solid(adjacent):
			anchor=adjacent
			offset[axis]=0
	return p*STEP+offset

# Measure the free walk anchors across a route, including both sides of
# the path. A single wall on an otherwise open field never creates a lane.
static func passages(grid: AStarGrid2D,path: Array[Vector2i],size: Vector2i,first_only:=false) -> Array:
	var found := []
	var last := -2
	for i in range(1,path.size()-1):
		var delta := path[i+1]-path[i-1]
		if absi(delta.x)==absi(delta.y):
			continue
		var axis := delta.abs().max_axis_index()
		var across := 1-axis
		var width := 0
		var bias := 0
		for side in [-1,1]:
			var q := path[i]
			while width<size[across]:
				q[across]+=side
				if not grid.region.has_point(q) or grid.is_point_solid(q):
					break
				width+=1
				bias+=side
		if width>=size[across]:
			continue
		var p := path[i]*STEP
		var direction := signi(delta[axis])
		if last==i-1 and found.back().axis==axis and found.back().direction==direction:
			found.back().end=p
		else:
			found.append({"axis":axis,"direction":direction,"start":p,"end":p,
				"center":p[across]+bias*STEP/2})
			if first_only:
				break
		last=i
	return found

func bottleneck(sim,size: Vector2i,from: Vector2i,to: Vector2i) -> Vector2i:
	var grid := grid_for(sim,size)
	var start := nearest(grid,from/STEP)
	var end := nearest(grid,to/STEP)
	if start.x<0 or end.x<0:
		return -Vector2i.ONE
	var entries := passages(grid,grid.get_id_path(start,end),size,true)
	return -Vector2i.ONE if entries.is_empty() else entries[0].start

# A formation slot can be off the walk grid. Align the nearer axis first
# to slide along touching edges instead of rounding back into a neighbor.
func clear_segment(sim,a: Dictionary,start: Vector2i,end: Vector2i) -> bool:
	return (a.data.flying or clear_contact(sim,a,a,start,end)) and sim.motion.crowd.blocker(sim,a,start,end)<0

func route(sim,a: Dictionary,destination: Vector2i,avoid: bool,lanes: Variant=null) -> Array[Vector2i]:
	var result: Array[Vector2i]=[]
	var delta: Vector2i=(a.kin.pos-destination).abs()
	if avoid and a.goal_pos==destination and maxi(delta.x,delta.y)<=2*Crowd.TILE:
		var start_pos: Vector2i=a.kin.pos
		if clear_segment(sim,a,start_pos,destination):
			result.append(destination)
			return result
		var first := delta.min_axis_index()
		for axis in [first,1-first]:
			var corner := start_pos
			corner[axis]=destination[axis]
			if clear_segment(sim,a,start_pos,corner) and clear_segment(sim,a,corner,destination):
				result.append(corner)
				result.append(destination)
				return result
	var direct: bool=a.data.flying and not avoid
	if not direct and maxi(delta.x,delta.y)<=STEP:
		direct=clear_segment(sim,a,a.kin.pos,destination)
	if direct:
		result.append(destination)
		return result
	var grid := grid_for(sim,a.data.clearance,a.data.flying)
	var offset: Vector2i=a.data.anchor*Crowd.FP
	var changed: Array[Vector2i]=[]
	if avoid:
		changed=reserve(sim,a,grid,offset)
	var origin: Vector2i=(a.kin.pos+Vector2i.ONE*(STEP/2))/STEP
	var target := (destination+Vector2i.ONE*(STEP/2))/STEP
	var start := nearest(grid,origin)
	var end := nearest(grid,target)
	var path: Array[Vector2i]=[]
	if start.x>=0 and end.x>=0:
		path=grid.get_id_path(start,end)
		var last_step := Vector2i.ZERO
		var last: Vector2i=a.kin.pos
		# Align before entering a tight passage and keep the bias through
		# the exit. Otherwise the swept corner clips the lip of the wall.
		var aligned := PackedByteArray()
		aligned.resize(path.size())
		if offset!=Vector2i.ZERO:
			for i in path.size():
				if waypoint(grid,path[i],offset)!=path[i]*STEP:
					for j in range(maxi(i-1,0),mini(path.size(),i+2)):
						aligned[j]=1
		for i in path.size():
			var p := path[i]
			if i==0 and path.size()>1 and p==origin and not aligned[i]:
				continue
			var next := p*STEP+(offset if aligned[i] else Vector2i.ZERO)
			if last_step==next-last and not result.is_empty():
				result.pop_back()
			result.append(next)
			last_step=next-last
			last=next
		# Orders can terminate between nodes, even within the starting tile.
		if not result.is_empty() and last!=destination:
			if end.distance_squared_to(target)<=2 and (a.data.flying or clear_contact(sim,a,a,last,destination)):
				result.append(destination)
	for q in changed:
		grid.set_point_solid(q,false)
	# Only static terrain and sites define single-file sections. Temporary
	# reservations can obstruct a route without creating a passage.
	if lanes!=null and not a.data.flying and a.order in ["move","advance","patrol"]:
		lanes.append_array(passages(grid,path,a.data.clearance))
	return result
