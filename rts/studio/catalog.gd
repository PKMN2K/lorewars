# SPDX-License-Identifier: MIT
# Project IDs never occupy a CHK UNIT field, even when a map uses unknown IDs.
extends RefCounted

const Harvest := preload("res://harvest_defs.gd")
const Extensions := preload("res://race_extensions.gd")
const Triggers := preload("res://trigger_defs.gd")
const Factions := preload("res://faction_defs.gd")
const Skills := preload("res://ability_defs.gd")
const Sprites := preload("res://sprites.gd")
const FIRST := 65536
const LAST := 2147483646
const LIMIT := 8 * 1024 * 1024
const STATS := {
	"hp":[1,9999], "shield":[0,9999], "armor":[0,255], "sight":[1,16],
	"damage":[1,250], "delay":[1,80], "range":[1,15], "hits":[1,8],
	"cost":[1,999], "gas":[0,999], "time":[1,65535], "speed":[1,16],
	"supply":[0,200], "capacity":[0,200]
}
const WEAPON_FIELDS := {
	"targets":[1,3],"damage_type":[0,2],"damage":[1,250],"hits":[1,8],
	"range":[1,15],"minimum":[0,14],"delay":[1,80],"splash":[0,6]
}
const EFFECTS := ["Damage","Armor","Range","Speed","Sight","Faster attacks"]
const WEAPON_EFFECTS := [0,2,5]
const UPGRADE_FIELDS := {
	"researcher":[0,LAST],"requires":[-1,LAST],"after":[-1,LAST],"target":[0,LAST],
	"effect":[0,5],"amount":[1,100],"levels":[1,20],"cost":[0,9999],"gas":[0,9999],
	"time":[1,65535],"cost_step":[0,9999],"gas_step":[0,9999],"time_step":[0,65535]
}
const ROLES := ["Ground","Air","Building","Headquarters"]
const TARGETS := ["None","Ground","Air","Both"]
const DAMAGE := ["Explosive","Concussive","Normal"]
const SIZES := ["Small","Medium","Large"]
const WORKERS := {7:"SCV",41:"Drone",64:"Probe"}
const FACTORIES := {106:"Command Center",111:"Barracks",131:"Hatchery",154:"Nexus",160:"Gateway"}

static func empty() -> Dictionary:
	return {"next_id":FIRST,"types":[],"units":[],"weapons":[],"upgrades":[]}

static func weapon(id: int) -> Dictionary:
	return {"id":id,"name":"New weapon","damage":10,"range":4,"delay":5,"hits":1,
		"targets":3,"damage_type":2,"minimum":0,"splash":0}

static func upgrade(id: int,researcher: int,target: int) -> Dictionary:
	return {"id":id,"name":"New upgrade","researcher":researcher,"requires":-1,"after":-1,
		"target":target,"effect":0,"amount":2,"levels":3,"cost":40,"gas":0,"time":120,
		"cost_step":15,"gas_step":0,"time_step":24}

# The UI preview and runtime both quote the next level from completed levels.
static func quote(u: Dictionary,n: int) -> Dictionary:
	return {"id":u.id,"level":n+1,"cost":u.cost+n*u.cost_step,"gas":u.gas+n*u.gas_step,
		"time":u.time+n*u.time_step,"left":u.time+n*u.time_step}

static func has_content(doc: Dictionary) -> bool:
	return doc.has("economy") or doc.has("mission") or doc.has("factions") or doc.has("abilities") or doc.has("sprites") or not doc.types.is_empty() or not doc.get("weapons",[]).is_empty() or not doc.get("upgrades",[]).is_empty()

static func definition(id: int,role: int,scenario: bool) -> Dictionary:
	var building := role>=2
	return {"id":id,"role":role,"name":"New building" if building else "New unit",
		"hp":300 if building else 70,"armor":0,"shield":0,"sight":7,"speed":5,
		"cost":50,"gas":0,"time":120,"supply":0 if building else 1,"capacity":0,
		"targets":0 if building else 3,"damage":9,"range":4,"delay":5,"hits":1,
		"weapon":-1,"air_weapon":-1,"damage_type":2,"body":0,"producer":7 if building else (106 if scenario else 0),"requires":-1}

static func index(rows: Array) -> Dictionary:
	var out := {}
	for t in rows:
		out[t.id]=t
	return out

static func integer(n: Variant,lo: int,hi: int) -> bool:
	return (n is int or n is float) and is_finite(float(n)) and n>=lo and n<=hi and n==int(n)

static func record(row: Variant,fields: Dictionary,lo: int,hi: int) -> Dictionary:
	if not row is Dictionary or not integer(row.get("id"),lo,hi):
		return {}
	if not row.get("name") is String or row.name.strip_edges().is_empty() or row.name.length()>16:
		return {}
	var t := {"name":row.name,"id":int(row.id)}
	for key in fields:
		if not integer(row.get(key),fields[key][0],fields[key][1]):
			return {}
		t[key]=int(row[key])
	return t

static func is_building(id: int,db: Dictionary,scenario: bool) -> bool:
	return (db.has(id) and db[id].role>=2) or (scenario and FACTORIES.has(id))

static func combat_error(doc: Dictionary,scenario: bool) -> String:
	var issue := Skills.problem(doc)
	if not issue.is_empty():
		return issue
	issue=Factions.problem(doc)
	if not issue.is_empty():
		return issue
	var db := index(doc.types)
	var guns := index(doc.weapons)
	var tech := index(doc.upgrades)
	for w in doc.weapons:
		if w.minimum>=w.range:
			return "%s needs a minimum range below its maximum."%w.name
	for t in doc.types:
		if t.weapon!=-1 and not guns.has(t.weapon):
			return "%s needs a valid primary weapon."%t.name
		if t.air_weapon!=-1 and (not guns.has(t.air_weapon) or not (guns[t.air_weapon].targets&2)):
			return "%s needs an air-capable secondary weapon."%t.name
	var checked := {}
	for u in doc.upgrades:
		if not is_building(u.researcher,db,scenario) or (u.requires!=-1 and not is_building(u.requires,db,scenario)):
			return "%s needs a valid research building and prerequisite."%u.name
		if guns.has(u.target):
			if u.effect not in WEAPON_EFFECTS:
				return "%s can only change weapon damage, range or attack rate."%u.name
		elif db.has(u.target):
			var target: Dictionary=db[u.target]
			if target.role>=2 and u.effect==3:
				return "%s cannot change a building's movement speed."%u.name
			if u.effect in WEAPON_EFFECTS and target.weapon<0 and target.air_weapon<0 and not target.targets:
				return "%s needs an armed target."%u.name
		else:
			return "%s needs an affected unit, building or weapon."%u.name
		var path := {}
		var id: int=u.id
		while id!=-1 and not checked.has(id):
			if not tech.has(id) or path.has(id):
				return "%s has a missing or circular research prerequisite."%u.name
			path[id]=true
			id=tech[id].after
		checked.merge(path)
	return ""

# Validate the complete graph, including forward references. Topological removal
# avoids recursion and rejects impossible producer / prerequisite cycles.
static func read_types(doc: Dictionary,scenario: bool,version:=3) -> Dictionary:
	if not integer(doc.get("next_id"),FIRST,LAST+1) or not doc.get("types") is Array:
		return {}
	var result := empty()
	result.next_id=int(doc.next_id)
	var db := {}
	var used := {}
	if version<3 and (doc.has("weapons") or doc.has("upgrades")):
		return {}
	if version==3:
		for key in ["weapons","upgrades"]:
			if not doc.get(key) is Array:
				return {}
			for row in doc[key]:
				var item := record(row,WEAPON_FIELDS if key=="weapons" else UPGRADE_FIELDS,FIRST,result.next_id-1)
				if item.is_empty() or used.has(item.id):
					return {}
				used[item.id]=true
				result[key].append(item)
	var fields := STATS.merged({"role":[0,3],"targets":[0,3],"body":[0,2],"damage_type":[0,2],
		"producer":[-1,LAST],"requires":[-1,LAST]})
	if version==3:
		fields.merge({"weapon":[-1,LAST],"air_weapon":[-1,LAST]})
	if doc.has("abilities"):
		if version!=3 or not doc.abilities is Array or doc.abilities.is_empty() or doc.abilities.size()>1024:
			return {}
		fields.merge(Skills.CASTER)
		result.abilities=[]
		for row in doc.abilities:
			var a := record(row,Skills.FIELDS,FIRST,result.next_id-1)
			if a.is_empty() or used.has(a.id) or not row.get("steps") is Array or row.steps.is_empty() or row.steps.size()>Skills.MAX_STEPS:
				return {}
			used[a.id]=true
			a.steps=[]
			for item in row.steps:
				if not item is Dictionary:
					return {}
				var effect := {}
				for key in Skills.STEP:
					if not integer(item.get(key),Skills.STEP[key][0],Skills.STEP[key][1]):
						return {}
					effect[key]=int(item[key])
				a.steps.append(effect)
			result.abilities.append(a)
	for row in doc.types:
		if row is Dictionary and not doc.has("abilities"):
			for key in Skills.CASTER:
				if row.has(key):
					return {}
		var t := record(row,fields,0,result.next_id-1)
		if t.is_empty():
			return {}
		if version<3:
			t.weapon=-1
			t.air_weapon=-1
		var id: int=t.id
		if used.has(id) or (id<FIRST and (scenario or id>3)):
			return {}
		used[id]=true
		if (id==0)!=(t.role==3) or (t.role>=2 and t.supply!=0):
			return {}
		db[id]=t
		result.types.append(t)
	if doc.has("economy"):
		if version!=3:
			return {}
		result.economy=Harvest.read_economy(doc.economy,used,result.next_id)
		if result.economy.is_empty():
			return {}
		if doc.economy.has("standard"):
			result.economy.standard=Harvest.read_standard(doc.economy.standard,result)
			if result.economy.standard.is_empty():
				return {}
	if doc.has("assignments")!=doc.has("factions"):
		return {}
	if doc.has("factions") and (version!=3 or not read_factions(doc,result,used,scenario)):
		return {}
	if (not scenario and not db.has(0)) or not combat_error(result,scenario).is_empty():
		return {}
	var pending := {}
	var dependents := {}
	var ready := []
	for t in result.types:
		pending[t.id]=0
		for key in ["producer","requires"]:
			var ref: int=t[key]
			if ref==-1:
				continue
			if key=="producer" and t.role>=2:
				if ref!=7 and not (scenario and WORKERS.has(ref)):
					return {}
			elif db.has(ref):
				if db[ref].role<2:
					return {}
				if not dependents.has(ref):
					dependents[ref]=[]
				dependents[ref].append(t.id)
				pending[t.id]+=1
			elif not (scenario and FACTORIES.has(ref)):
				return {}
		if not pending[t.id]:
			ready.append(t.id)
	while not ready.is_empty():
		var id: int=ready.pop_back()
		pending.erase(id)
		for child in dependents.get(id,[]):
			pending[child]-=1
			if not pending[child]:
				ready.append(child)
	if not pending.is_empty():
		return {}
	if doc.has("sprites"):
		if version!=3:
			return {}
		var book := Sprites.validate(doc.sprites,result,scenario)
		if book.is_empty():
			return {}
		result.sprites=book
	return result

static func read_factions(doc: Dictionary,result: Dictionary,used: Dictionary,scenario: bool) -> bool:
	if not doc.factions is Array or doc.factions.is_empty() or doc.factions.size()>Factions.MAX_RACES:
		return false
	if not doc.assignments is Array or doc.assignments.size()!=(8 if scenario else 2):
		return false
	result.assignments=[]
	result.factions=[]
	for id in doc.assignments:
		if not integer(id,-1,result.next_id-1):
			return false
		result.assignments.append(int(id))
	for row in doc.factions:
		var f := record(row,Factions.FIELDS,FIRST,result.next_id-1)
		if f.is_empty() or used.has(f.id) or not row.get("members") is Array or not row.get("research") is Array:
			return false
		if row.members.size()>Factions.MAX_MEMBERS or row.research.size()>Factions.MAX_MEMBERS:
			return false
		used[f.id]=true
		if row.has("harvest"):
			f.harvest=Harvest.read_rules(row.harvest,result)
			if f.harvest.is_empty():
				return false
		if row.has("rules"):
			f.rules=Extensions.read(row.rules)
			if f.rules.is_empty():
				return false
		f.members=[]
		f.research=[]
		for m in row.members:
			if not m is Array or m.size()!=3 or not integer(m[0],0,LAST) or not integer(m[1],0,12) or not integer(m[2],-1,LAST):
				return false
			f.members.append([int(m[0]),int(m[1]),int(m[2])])
		for id in row.research:
			if not integer(id,FIRST,result.next_id-1):
				return false
			f.research.append(int(id))
		result.factions.append(f)
	return true

static func read_positions(doc: Dictionary,result: Dictionary,width: int,height: int,teams: int) -> bool:
	if not doc.get("units") is Array or doc.units.size()>width*height:
		return false
	var db := index(result.types)
	var seen := {}
	for a in doc.units:
		if not a is Array or a.size()!=4 or not integer(a[0],0,LAST) or not db.has(int(a[0])):
			return false
		if not integer(a[1],0,teams-1) or not integer(a[2],0,width-1) or not integer(a[3],0,height-1):
			return false
		var at := int(a[2])+int(a[3])*width
		if seen.has(at) or (result.has("tiles") and result.tiles[at] in [1,2,5] and db[int(a[0])].role!=1):
			return false
		seen[at]=true
		result.units.append([int(a[0]),int(a[1]),int(a[2]),int(a[3])])
	for r in Harvest.extra(result):
		for xy in r.nodes:
			var at: int=xy[0]+xy[1]*width
			if xy[0]>=width or xy[1]>=height or seen.has(at) or (result.has("tiles") and result.tiles[at]!=0):
				return false
	return true

static func overlay(doc: Variant,width: int,height: int,version:=3) -> Dictionary:
	if not doc is Dictionary:
		return {}
	var result := read_types(doc,true,version)
	if result.is_empty() or not read_positions(doc,result,width,height,8):
		return {}
	if doc.has("mission"):
		var mission := Triggers.validate(doc.mission,result,Vector2i(width,height),true)
		if mission.is_empty():
			return {}
		result.mission=mission
	return result

static func find(rows: Array,id: int) -> Dictionary:
	for t in rows:
		if t.id==id:
			return t
	return {}

static func in_use(doc: Dictionary,id: int) -> bool:
	for rule in doc.get("economy",{}).get("standard",{}).get("harvest",[]):
		for pair in rule.costs:
			if pair[0]==id:
				return true
	if Triggers.uses(doc,id):
		return true
	for f in doc.get("factions",[]):
		if Factions.uses(f,id):
			return true
	for a in doc.units:
		if a[0]==id:
			return true
	for a in doc.get("abilities",[]):
		if a.unlock==id:
			return true
	for u in doc.upgrades:
		if id in [u.researcher,u.target,u.after,u.requires]:
			return true
	for t in doc.types:
		for key in Skills.SLOTS:
			if t.get(key,-1)==id:
				return true
		if id in [t.producer,t.requires,t.weapon,t.air_weapon]:
			return true
	return false
