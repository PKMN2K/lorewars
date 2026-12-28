# SPDX-License-Identifier: MIT
# Per-race options. The same F6 unit can have different jobs on different teams.
extends RefCounted

const DEFAULTS := {"method":0,"terrain":0,"cap":200,"supply":109,"refinery":110,"soldier":-1,"finish":false}
const METHODS := ["Worker stays","Worker leaves","Worker consumed"]
const TERRAIN := ["Open ground","Supply powers sites","HQ spreads creep"]

static func enabled(doc: Dictionary) -> bool:
	for f in doc.get("factions",[]):
		if f is Dictionary and f.has("rules"):
			return true
	return false

static func read(data: Variant) -> Dictionary:
	if not data is Dictionary or not data.get("finish") is bool:
		return {}
	var result := {"finish":data.finish}
	for k in ["method","terrain","cap","supply","refinery","soldier"]:
		var v: Variant=data.get(k)
		var high := 2 if k in ["method","terrain"] else 200 if k=="cap" else 2147483646
		var low := -1 if k=="soldier" else 1 if k=="cap" else 0
		if not (v is int or v is float) or not is_finite(v) or v<low or v>high or v!=int(v):
			return {}
		result[k]=int(v)
	return result

static func problem(f: Dictionary,db: Dictionary,guns: Dictionary) -> String:
	if not f.has("rules"):
		return ""
	var opts := read(f.rules)
	if opts.is_empty():
		return "Check the construction rules and supply cap."
	var taken := {f.hq:true,f.worker:true}
	for key in ["supply","refinery","soldier"]:
		var id: int=opts[key]
		if id==DEFAULTS[key]:
			continue
		var rows: Array=f.members.filter(func(m): return m[0]==id)
		if taken.has(id) or not db.has(id) or rows.is_empty() or db[id].producer<0:
			return "Choose a distinct, producible roster object for "+key+"."
		taken[id]=true
		var t: Dictionary=db[id]
		if key=="soldier":
			if t.role>=2 or not (guns.get(t.weapon,t).targets&1):
				return "Choose a mobile attacker with a ground weapon."
			continue
		if t.gas or t.requires!=-1 or rows[0][2]!=-1:
			return t.name+" must be available without gas, buildings or research."
		if key=="refinery" and t.role!=2:
			return "Choose a building for gas collection."
		if key=="supply":
			if not t.capacity or t.supply or (t.role<2 and (opts.terrain==1 or t.producer not in [f.hq,0,106])):
				return "Supply needs capacity and no supply cost. Use a building for power or train at HQ."
	return ""

# Review builds used schema 4 for races. Identify by shape, never by number alone.
static func migrate(raw: Dictionary) -> Dictionary:
	if not raw.get("races") is Array or not raw.get("slots") is Array or raw.has("factions") or raw.has("sprites"):
		return {}
	var doc := raw.duplicate(true)
	for key in ["types","upgrades"]:
		if not doc.get(key) is Array or doc[key].size()>4096:
			return {}
		for item in doc[key]:
			if not item is Dictionary or not item.has("id"):
				return {}
	var owners := {}
	var children := {}
	var queue := []
	doc.factions=[]
	for r in doc.races:
		if not r is Dictionary or not r.has_all(["id","name","hq","worker","workers","method","terrain","cap","supply","gas","soldier"]):
			return {}
		if owners.has(r.worker):
			return {}
		var f := {"id":r.id,"name":r.name,"hq":r.hq,"worker":r.worker,"workers":r.workers,
			"minerals":180,"gas":0,"members":[],"research":[],"rules":{"method":r.method,
			"terrain":r.terrain,"cap":r.cap,"supply":r.supply,"refinery":r.gas,"soldier":r.soldier,"finish":true}}
		doc.factions.append(f)
		owners[r.worker]=f
		queue.append(r.worker)
	for t in doc.types:
		if not t.has_all(["producer","role"]) or not (t.role is float or t.role is int):
			return {}
		children.get_or_add(t.producer,[]).append(t.id)
	while not queue.is_empty():
		var parent: Variant=queue.pop_back()
		for child in children.get(parent,[]):
			if not owners.has(child):
				owners[child]=owners[parent]
				queue.append(child)
	for t in doc.types:
		if owners.has(t.id):
			var f: Dictionary=owners[t.id]
			f.members.append([t.id,0,t.get("unlock",-1)])
			if t.role>=2:
				t.producer=-1 if t.id==f.hq else 7
		t.erase("unlock")
	for u in doc.upgrades:
		if owners.has(u.get("researcher")):
			owners[u.researcher].research.append(u.id)
	doc.assignments=doc.slots
	doc.erase("races")
	doc.erase("slots")
	if doc.has("schema"):
		doc.schema=8
	return doc
