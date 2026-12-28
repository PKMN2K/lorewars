# SPDX-License-Identifier: MIT
# An original test simulation. It never executes guest code or modifies
# the project's map, type table, or placements.
extends RefCounted

const M := preload("res://model.gd")
var project := {}
var actors := []
var credits := [90, 90]
var winner := -1
var tick := 0
var native: Object
var selected := []
var terrain := PackedByteArray()

func _init(p: Dictionary) -> void:
	project = p.duplicate(true)
	if ClassDB.class_exists("RTSScenario"):
		native = ClassDB.instantiate("RTSScenario")
	for t in project.tiles:
		terrain.append(1 if t in [1,2] else 0)
	for row in project.units:
		spawn(row[0], row[1], row[2]+M.W*row[3])

func spawn(kind: int, owner: int, at: int) -> void:
	actors.append({"type":kind,"team":owner,"cell":at,"hp":project.types[kind].hp,
		"move":0,"wait":0,"aim":-1,"goal":-1,"target":-1,"flash":0})
	if owner == 0 and kind != 0:
		selected.append(actors.size()-1)

static func point(index: int) -> Vector2i:
	return Vector2i(index % M.W, floori(float(index)/M.W))

func who(at: int) -> int:
	for i in actors.size():
		if actors[i].hp>0 and actors[i].cell==at:
			return i
	return -1

func command(at: int) -> void:
	var clicked := who(at)
	for i in selected:
		var a: Dictionary = actors[i]
		if a.hp<=0 or a.team!=0 or a.type==0:
			continue
		a.target = clicked if clicked >= 0 and actors[clicked].team == 1 else -1
		a.goal = at if a.target == -1 else -1

func produce(team: int, kind: int) -> bool:
	var cost: int = project.types[kind].cost
	if credits[team] < cost or actors.size() >= 1024:
		return false
	for a in actors:
		if a.team != team or a.type != 0 or a.hp <= 0:
			continue
		for d in [Vector2i.RIGHT,Vector2i.DOWN,Vector2i.LEFT,Vector2i.UP]:
			var pos: Vector2i = point(a.cell) + d
			var cell := pos.x + pos.y*M.W
			if M.in_bounds(pos) and who(cell)<0 and (kind == 3 or not terrain[cell]):
				spawn(kind,team,cell)
				credits[team] -= cost
				return true
	return false

func next_cell(start: int, goal: int, flying: bool) -> int:
	var mask := terrain.duplicate()
	if flying:
		mask.fill(0)
	if mask[goal]:
		return -1
	for a in actors:
		if a.hp > 0 and a.cell != start and a.cell != goal:
			mask[a.cell] = 1
	if native != null:
		var path: PackedInt32Array = native.find_route(mask,M.W,start,goal)
		return path[1] if path.size()>1 else -1
	var queue := [start]
	var pos := 0
	var first := {start:start}
	while pos < queue.size():
		var current := int(queue[pos])
		pos += 1
		for d in [Vector2i.UP,Vector2i.RIGHT,Vector2i.DOWN,Vector2i.LEFT]:
			var v: Vector2i = point(current) + d
			var cell := v.x+v.y*M.W
			if not M.in_bounds(v) or mask[cell] or first.has(cell):
				continue
			first[cell] = cell if current == start else first[current]
			if cell == goal:
				return first[cell]
			queue.append(cell)
	return -1

func step() -> void:
	if winner >= 0:
		return
	tick += 1
	if tick % 10 == 0:
		for team in 2:
			credits[team] += 3
		for a in actors:
			if a.hp>0 and a.type!=0 and project.tiles[a.cell] == 4:
				credits[a.team] += 4
	if tick % 130 == 0:
		produce(1,1)
	for i in actors.size():
		var a: Dictionary = actors[i]
		if a.hp <= 0:
			continue
		a.wait = maxi(a.wait - 1,0)
		a.move = maxi(a.move - 1,0)
		a.flash = maxi(a.flash - 1,0)
		var stats: Dictionary = project.types[a.type]
		var enemy := -1
		var distance := 999999
		if a.target >= 0 and actors[a.target].hp > 0:
			enemy = a.target
			distance = point(a.cell).distance_squared_to(point(actors[enemy].cell))
		else:
			a.target = -1
			for j in actors.size():
				if actors[j].hp <= 0 or actors[j].team == a.team:
					continue
				var d := point(a.cell).distance_squared_to(point(actors[j].cell))
				if d < distance:
					distance = d
					enemy = j
		var move_to: int = a.goal
		if enemy >= 0 and distance <= stats.range * stats.range:
			if a.wait == 0:
				actors[enemy].hp -= stats.damage
				a.wait = stats.delay
				a.aim = actors[enemy].cell
				a.flash = 2
			if a.goal == -1:
				continue
		elif enemy >= 0 and (a.target >= 0 or (a.team == 1 and tick > 65)):
			move_to = actors[enemy].cell
		if a.type == 0 or a.move > 0 or move_to < 0:
			continue
		if move_to == a.cell or (who(move_to)>=0 and point(a.cell).distance_squared_to(point(move_to))<=2):
			a.goal = -1
			continue
		var next := next_cell(a.cell,move_to,a.type==3)
		if next >= 0 and who(next) < 0:
			a.cell = next
		a.move = [0,3,5,2][a.type]
	var bases := [0,0]
	for a in actors:
		if a.type == 0 and a.hp > 0:
			bases[a.team] += 1
	if bases[0]==0 or bases[1]==0:
		winner = 1 if bases[0]==0 else 0
