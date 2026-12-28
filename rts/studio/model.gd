# SPDX-License-Identifier: MIT
extends RefCounted

const W := 32
const H := 22
const LABELS := ["Field", "Channel", "Bluff", "Causeway", "Ore"]
const KEYS := ["hp", "damage", "range", "delay", "cost"]
const MAXIMA := [9999, 250, 15, 80, 999]
const MINIMA := [1, 1, 1, 1, 1]
const Cart := preload("res://cartridge.gd")

static func defaults() -> Array:
	return [
		{"name":"Outpost", "hp":480, "damage":8, "range":5, "delay":7, "cost":150},
		{"name":"Rover", "hp":70, "damage":9, "range":4, "delay":5, "cost":35},
		{"name":"Bulwark", "hp":155, "damage":25, "range":5, "delay":10, "cost":75},
		{"name":"Glider", "hp":48, "damage":7, "range":3, "delay":3, "cost":55}
	]

static func fresh(sample := true) -> Dictionary:
	var tiles := []
	tiles.resize(W * H)
	tiles.fill(0)
	if sample:
		for y in H:
			for x in W:
				var river := 15 + roundi(2 * sin(y * 0.39))
				var d := absi(x - river)
				var cell := 0
				if d <= 1:
					cell = 3 if y in [5, 6, 15, 16] else 1
				elif Vector2(x, y).distance_to(Vector2(7, 5)) < 2.45 or Vector2(x, y).distance_to(Vector2(24, 16)) < 2.45:
					cell = 2
				elif Vector2(x, y).distance_to(Vector2(4, 18)) < 1.6 or Vector2(x, y).distance_to(Vector2(27, 3)) < 1.6:
					cell = 4
				tiles[y * W + x] = cell
	var actors := [[0,0,4,14],[0,1,27,7]]
	if sample:
		actors.append_array([[1,0,7,12],[1,0,7,14],[2,0,8,13],[3,0,6,10],[1,1,24,7],[1,1,24,9],[2,1,23,8],[3,1,25,11]])
	return {"schema":1,"name":"Twin Reaches" if sample else "New sector","tiles":tiles,"units":actors,"types":defaults(),"source":""}

static func integer(n: Variant, lo: int, hi: int) -> bool:
	return (typeof(n) == TYPE_INT or typeof(n) == TYPE_FLOAT) and is_finite(float(n)) and n == int(n) and n >= lo and n <= hi

# Rebuild from allowed fields. Do not carry executable paths or arbitrary
# user-provided keys from imported files into exported projects.
static func validate(p: Variant) -> Dictionary:
	if not p is Dictionary or p.get("schema") != 1 or not p.get("name") is String:
		return {}
	if p.name.length() > 40 or p.name.strip_edges().is_empty() or p.get("source", "") not in ["",Cart.USA]:
		return {}
	if not p.get("tiles") is Array or p.tiles.size() != W * H or not p.get("units") is Array or p.units.size() > W * H:
		return {}
	if not p.get("types") is Array or p.types.size() != 4:
		return {}
	var result := fresh(false)
	result.name = p.name
	result.source = p.get("source","")
	for i in W * H:
		if not integer(p.tiles[i], 0, LABELS.size() - 1):
			return {}
		result.tiles[i] = int(p.tiles[i])
	result.units.clear()
	var seen := {}
	for a in p.units:
		if not a is Array or a.size() != 4 or not integer(a[0],0,3) or not integer(a[1],0,1) or not integer(a[2],0,W-1) or not integer(a[3],0,H-1):
			return {}
		var idx := int(a[2]) + int(a[3]) * W
		if seen.has(idx) or (a[0] != 3 and result.tiles[idx] in [1,2]):
			return {}
		seen[idx] = true
		result.units.append([int(a[0]),int(a[1]),int(a[2]),int(a[3])])
	for i in 4:
		var t = p.types[i]
		if not t is Dictionary or not t.get("name") is String or t.name.length() > 16 or t.name.strip_edges().is_empty():
			return {}
		result.types[i].name = t.name
		for k in KEYS.size():
			if not integer(t.get(KEYS[k]),MINIMA[k],MAXIMA[k]):
				return {}
			result.types[i][KEYS[k]] = int(t[KEYS[k]])
	return result

static func read_project(path: String) -> Dictionary:
	var file := FileAccess.open(path,FileAccess.READ)
	if file == null or file.get_length() > 512 * 1024:
		return {}
	return validate(JSON.parse_string(file.get_as_text()))

static func write_project(path: String, project: Dictionary) -> bool:
	if path.get_extension().to_lower() != "lorewars" or validate(project).is_empty():
		return false
	var tmp := path + ".tmp-" + str(Time.get_ticks_usec())
	var file := FileAccess.open(tmp,FileAccess.WRITE)
	if file == null:
		return false
	var ok := file.store_string(JSON.stringify(project,"\t"))
	file.close()
	if not ok or read_project(tmp) != project or DirAccess.rename_absolute(tmp,path) != OK:
		DirAccess.remove_absolute(tmp)
		return false
	return true

static func in_bounds(p: Vector2i) -> bool:
	return p.x >= 0 and p.y >= 0 and p.x < W and p.y < H

static func actor_index(p: Dictionary, cell: Vector2i) -> int:
	for i in p.units.size():
		if p.units[i][2] == cell.x and p.units[i][3] == cell.y:
			return i
	return -1

static func paint(p: Dictionary, cell: Vector2i, brush: int, player: int, erase := false) -> bool:
	if not in_bounds(cell):
		return false
	var index := cell.y * W + cell.x
	var existing := actor_index(p,cell)
	if erase:
		if existing >= 0:
			p.units.remove_at(existing)
		elif p.tiles[index] != 0:
			p.tiles[index] = 0
		else:
			return false
	elif brush < 5:
		if p.tiles[index] == brush or (existing >= 0 and brush in [1,2] and p.units[existing][0] != 3):
			return false
		p.tiles[index] = brush
	else:
		if existing >= 0 or (brush != 8 and p.tiles[index] in [1,2]):
			return false
		p.units.append([brush-5,player,cell.x,cell.y])
	return true
