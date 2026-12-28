# SPDX-License-Identifier: MIT
extends RefCounted

const Catalog := preload("res://catalog.gd")
const W := 32
const H := 22
const LABELS := ["Field", "Channel", "Bluff", "Causeway", "Ore", "Gas"]
# Preserve existing brush values (type ID + 5) for editor integrations.
const GAS_BRUSH := -1
const KEYS := ["hp", "damage", "range", "delay", "cost"]
const MAXIMA := [9999, 250, 15, 80, 999]
const MINIMA := [1, 1, 1, 1, 1]
# Revision tag accepted in legacy project metadata.
const SOURCE_US := "a36d91b5aac7bb95df0d7de5f9814f5270e25c2b"

static func defaults() -> Array:
	var rows := [
		{"name":"Outpost", "hp":480, "damage":8, "range":5, "delay":7, "cost":150},
		{"name":"Rover", "hp":70, "damage":9, "range":4, "delay":5, "cost":35},
		{"name":"Bulwark", "hp":155, "damage":25, "range":5, "delay":10, "cost":75},
		{"name":"Glider", "hp":48, "damage":7, "range":3, "delay":3, "cost":55}
	]

	for i in rows.size():
		var t := Catalog.definition(i,[3,0,0,1][i],false)
		t.merge(rows[i],true)
		t.targets=3
		t.time=[300,90,144,96][i]
		t.speed=[1,5,3,7][i]
		t.capacity=10 if i==0 else 0
		rows[i]=t
	return rows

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
	return {"schema":3,"weapons":[],"upgrades":[],"next_id":Catalog.FIRST,"name":"Twin Reaches" if sample else "New sector","tiles":tiles,"units":actors,"types":defaults(),"source":""}

static func integer(n: Variant, lo: int, hi: int) -> bool:
	return Catalog.integer(n,lo,hi)

# Rebuild from allowed fields. Do not carry executable paths or arbitrary
# user-provided keys from imported files into exported projects.
static func validate(p: Variant) -> Dictionary:
	if not p is Dictionary or not integer(p.get("schema"),1,9) or not p.get("name") is String:
		return {}
	if p.schema<9 and p.has("economy"):
		return {}
	if p.schema==4 and p.has("races"):
		p=Catalog.Extensions.migrate(p)
		if p.is_empty():
			return {}
	if (p.schema<8 and (p.schema==7)!=p.has("mission")) or (p.schema<7 and (p.schema==6)!=p.has("factions")):
		return {}
	if p.schema<6 and (p.schema==5)!=p.has("abilities"):
		return {}
	if p.schema<5 and (p.schema==4)!=p.has("sprites"):
		return {}
	if p.name.length() > 40 or p.name.strip_edges().is_empty() or p.get("source", "") not in ["",SOURCE_US]:
		return {}
	if not p.get("tiles") is Array or p.tiles.size() != W * H or not p.get("units") is Array or p.units.size() > W * H:
		return {}
	var result := fresh(false)
	if p.schema==1:
		# Old projects used the index as the type ID and stored only five stats.
		if not p.get("types") is Array or p.types.size()!=result.types.size():
			return {}
		for i in result.types.size():
			if not p.types[i] is Dictionary:
				return {}
			for key in KEYS+["name"]:
				result.types[i][key]=p.types[i].get(key)
	var catalog := Catalog.read_types(result,false) if p.schema==1 else Catalog.read_types(p,false,mini(3,int(p.schema)))
	if catalog.is_empty() or (p.schema<9 and (p.schema==8)!=Catalog.Extensions.enabled(catalog)):
		return {}
	result.merge(catalog,true)
	if p.has("mission"):
		var mission := Catalog.Triggers.validate(p.mission,result,Vector2i(W,H),false)
		if mission.is_empty():
			return {}
		result.mission=mission
	if (p.schema==9)!=Catalog.Harvest.enabled(result):
		return {}
	preload("res://project_features.gd").refresh(result)
	result.name = p.name
	result.source = p.get("source","")
	for i in W * H:
		if not integer(p.tiles[i], 0, LABELS.size() - 1):
			return {}
		result.tiles[i] = int(p.tiles[i])
	return result if Catalog.read_positions(p,result,W,H,2) else {}

static func read_project(path: String) -> Dictionary:
	var file := FileAccess.open(path,FileAccess.READ)
	if file == null or file.get_length() > Catalog.LIMIT:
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
	if not in_bounds(cell) or brush<GAS_BRUSH or player not in [0,1]:
		return false
	var index := cell.y * W + cell.x
	var existing := actor_index(p,cell)
	var deposit := Catalog.Harvest.node_at(p,cell)
	if not deposit.is_empty():
		if erase or brush==0:
			deposit.nodes.erase([cell.x,cell.y])
			return true
		return false
	if erase:
		if existing >= 0:
			p.units.remove_at(existing)
		elif p.tiles[index] != 0:
			p.tiles[index] = 0
		else:
			return false
	elif brush < 5:
		var terrain := 5 if brush==GAS_BRUSH else brush
		if p.tiles[index] == terrain or (existing >= 0 and terrain in [1,2,5] and Catalog.find(p.types,p.units[existing][0]).role != 1):
			return false
		p.tiles[index] = terrain
	else:
		var t := Catalog.find(p.types,brush-5)
		if t.is_empty() or existing >= 0 or (t.role!=1 and p.tiles[index] in [1,2,5]):
			return false
		p.units.append([brush-5,player,cell.x,cell.y])
	return true
