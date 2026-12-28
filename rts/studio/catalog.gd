# SPDX-License-Identifier: MIT
# Project IDs never occupy a CHK UNIT field, even when a map uses unknown IDs.
extends RefCounted

const FIRST := 65536
const LAST := 2147483646
const LIMIT := 8 * 1024 * 1024
const STATS := {
	"hp":[1,9999], "shield":[0,9999], "armor":[0,255], "sight":[1,16],
	"damage":[1,250], "delay":[1,80], "range":[1,15], "hits":[1,8],
	"cost":[1,999], "gas":[0,999], "time":[1,65535], "speed":[1,16],
	"supply":[0,200], "capacity":[0,200]
}
const ROLES := ["Ground","Air","Building","Headquarters"]
const TARGETS := ["None","Ground","Air","Both"]
const DAMAGE := ["Explosive","Concussive","Normal"]
const SIZES := ["Small","Medium","Large"]
const WORKERS := {7:"SCV",41:"Drone",64:"Probe"}
const FACTORIES := {106:"Command Center",111:"Barracks",131:"Hatchery",154:"Nexus",160:"Gateway"}

static func empty() -> Dictionary:
	return {"next_id":FIRST,"types":[],"units":[]}

static func definition(id: int,role: int,scenario: bool) -> Dictionary:
	var building := role>=2
	return {"id":id,"role":role,"name":"New building" if building else "New unit",
		"hp":300 if building else 70,"armor":0,"shield":0,"sight":7,"speed":5,
		"cost":50,"gas":0,"time":120,"supply":0 if building else 1,"capacity":0,
		"targets":0 if building else 3,"damage":9,"range":4,"delay":5,"hits":1,
		"damage_type":2,"body":0,"producer":7 if building else (106 if scenario else 0),"requires":-1}

static func index(rows: Array) -> Dictionary:
	var out := {}
	for t in rows:
		out[t.id]=t
	return out

static func integer(n: Variant,lo: int,hi: int) -> bool:
	return (n is int or n is float) and is_finite(float(n)) and n>=lo and n<=hi and n==int(n)

# Validate the complete graph, including forward references. Topological removal
# avoids recursion and rejects impossible producer / prerequisite cycles.
static func read_types(doc: Dictionary,scenario: bool) -> Dictionary:
	if not integer(doc.get("next_id"),FIRST,LAST+1) or not doc.get("types") is Array:
		return {}
	var result := empty()
	result.next_id=int(doc.next_id)
	var db := {}
	var fields := STATS.merged({"role":[0,3],"targets":[0,3],"body":[0,2],"damage_type":[0,2],
		"producer":[-1,LAST],"requires":[-1,LAST]})
	for row in doc.types:
		if not row is Dictionary or not integer(row.get("id"),0,result.next_id-1):
			return {}
		var id := int(row.id)
		if db.has(id) or (id<FIRST and (scenario or id>3)):
			return {}
		if not row.get("name") is String or row.name.strip_edges().is_empty() or row.name.length()>16:
			return {}
		var t := {"name":row.name,"id":id}
		for key in fields:
			if not integer(row.get(key),fields[key][0],fields[key][1]):
				return {}
			t[key]=int(row[key])
		if (id==0)!=(t.role==3) or (t.role>=2 and t.supply!=0):
			return {}
		db[id]=t
		result.types.append(t)
	if not scenario and not db.has(0):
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
	return result if pending.is_empty() else {}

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
	return true

static func overlay(doc: Variant,width: int,height: int) -> Dictionary:
	if not doc is Dictionary:
		return {}
	var result := read_types(doc,true)
	if result.is_empty() or not read_positions(doc,result,width,height,8):
		return {}
	return result

static func find(rows: Array,id: int) -> Dictionary:
	for t in rows:
		if t.id==id:
			return t
	return {}

static func in_use(doc: Dictionary,id: int) -> bool:
	for a in doc.units:
		if a[0]==id:
			return true
	for t in doc.types:
		if t.producer==id or t.requires==id:
			return true
	return false
