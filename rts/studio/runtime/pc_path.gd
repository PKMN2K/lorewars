# SPDX-License-Identifier: MIT
# A node is the anchor of a unit-sized rectangle on the PC walk grid.
# Keep the 16 VF4 flags separate even on a partly walkable 32-pixel tile.
extends RefCounted

const STEP := 8*256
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
	var low: Vector2i=origin.min(stop)-a.data.extent_before
	var high: Vector2i=origin.max(stop)+a.data.extent_after
	if low.x<0 or low.y<0 or high.x>=sim.width*4*STEP or high.y>=sim.height*4*STEP:
		return false
	for y in range(low.y/STEP,high.y/STEP+1):
		for x in range(low.x/STEP,high.x/STEP+1):
			var i: int=(y/4)*sim.width+x/4
			var occupant: int=sim.ground[i]
			if sim.blocked[i] or sim.sites.has(i) or (occupant>=0 and occupant!=a.id and occupant!=b.id and sim.actors[occupant].data.building):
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

func grid_for(sim,size: Vector2i) -> AStarGrid2D:
	if revision!=sim.nav_revision:
		rebuild(sim)
	if grids.has(size):
		return grids[size]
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
	for rect in obstacles:
		var area := Rect2i(rect.position-after,rect.size+before+after).intersection(grid.region)
		if area.has_area():
			grid.fill_solid_region(area)
	grids[size]=grid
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
static func reserve(sim,a: Dictionary,grid: AStarGrid2D) -> Array[Vector2i]:
	var changed: Array[Vector2i]=[]
	for b in sim.actors:
		if b.id==a.id or b.hidden or b.hp<=0 or b.data.building or b.data.flying:
			continue
		var tile: Vector2i=sim.point(b.cell)*4
		for k in 16:
			var q := tile+Vector2i(k%4,k/4)
			if grid.region.has_point(q) and not grid.is_point_solid(q):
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

func route(sim,a: Dictionary,goal: int,avoid: bool) -> Array[Vector2i]:
	var result: Array[Vector2i]=[]
	var target: Vector2i=sim.point(goal)*4+Vector2i(2,2)
	if a.data.flying:
		if not avoid:
			result.append(target*STEP)
			return result
		# Aircraft share only the sky occupancy plane.
		var air := AStarGrid2D.new()
		air.region=Rect2i(0,0,sim.width,sim.height)
		air.update()
		for b in sim.actors:
			if b.id!=a.id and b.hp>0 and not b.hidden and b.data.flying:
				air.set_point_solid(sim.point(b.cell))
		var path := air.get_id_path(sim.point(a.cell),sim.point(goal))
		for i in range(1,path.size()):
			result.append((path[i]*4+Vector2i(2,2))*STEP)
		return result
	var grid := grid_for(sim,a.data.clearance)
	var changed: Array[Vector2i]=[]
	if avoid:
		changed=reserve(sim,a,grid)
	var offset: Vector2i=a.data.anchor*256
	var origin: Vector2i=(a.kin.pos+Vector2i.ONE*(STEP/2))/STEP
	var start := nearest(grid,origin)
	var end := nearest(grid,target)
	if start.x>=0 and end.x>=0:
		var path := grid.get_id_path(start,end)
		var last_step := Vector2i.ZERO
		var last: Vector2i=a.kin.pos
		for i in path.size():
			var p := path[i]
			if i==0 and path.size()>1 and p==origin:
				continue
			var next := waypoint(grid,p,offset)
			if last_step==next-last and not result.is_empty():
				result.pop_back()
			result.append(next)
			last_step=next-last
			last=next
	for q in changed:
		grid.set_point_solid(q,false)
	return result
