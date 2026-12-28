# SPDX-License-Identifier: MIT
# Race membership is local to a project. Stable IDs link back to F6 definitions.
extends RefCounted

const Extensions := preload("res://race_extensions.gd")
const MAX_RACES := 32
const MAX_MEMBERS := 256
const MAX_START := 24
const WORKER := 7
const SUPPLY := 109
const REFINERY := 110
const UTILITIES := [SUPPLY,REFINERY]
const FIELDS := {"hq":[0,2147483646],"worker":[0,2147483646],"workers":[1,12],"minerals":[0,99999],"gas":[0,99999]}

static func definition(id: int,title: String,hq:=0,worker:=WORKER) -> Dictionary:
	var f := {"id":id,"name":title,"hq":hq,"worker":worker,"workers":3,"minerals":180,"gas":0,
		"members":[[hq,0,-1]],"research":[]}
	if worker!=WORKER:
		f.members.append([worker,0,-1])
	return f

static func member(f: Dictionary,id: int) -> Array:
	for row in f.members:
		if row[0]==id:
			return row
	return []

static func prepare(doc: Dictionary) -> void:
	if not doc.has("factions"):
		doc.factions=[]
		doc.assignments=[-1,-1] if doc.has("schema") else [-1,-1,-1,-1,-1,-1,-1,-1]
	preload("res://project_features.gd").refresh(doc)

static func clean(doc: Dictionary) -> void:
	if doc.factions.is_empty():
		doc.erase("factions")
		doc.erase("assignments")
		preload("res://project_features.gd").refresh(doc)

static func uses(f: Dictionary,id: int) -> bool:
	return not member(f,id).is_empty() or id in f.research

# The standard start building is an alias. F6 factories keep their own queues.
static func site(f: Dictionary,id: int) -> int:
	return f.hq if id in [0,106] else id

static func producer(f: Dictionary,t: Dictionary) -> int:
	if t.id==f.worker:
		return f.hq
	if t.producer<0:
		return -1
	if t.role>=2:
		return f.worker
	return site(f,t.producer)

static func index(rows: Array) -> Dictionary:
	var result := {}
	for row in rows:
		result[row.id]=row
	return result

static func problem(doc: Dictionary) -> String:
	if not doc.has("factions"):
		return ""
	var db := index(doc.types)
	var tech := index(doc.upgrades)
	var spells := index(doc.get("abilities",[]))
	var names := {}
	var races := index(doc.factions)
	for id in doc.assignments:
		if id!=-1 and not races.has(id):
			return "Choose an existing race for each team."
	for f in doc.factions:
		var title: String=f.name.strip_edges().to_lower()
		if title=="" or names.has(title):
			return "Each race needs a different name."
		names[title]=true
		var issue := preload("res://harvest_defs.gd").price_problem(f)
		if issue=="":
			issue=Extensions.problem(f,db,index(doc.weapons))
		if issue=="":
			issue=tree_problem(f,db,tech,spells)
		if issue!="":
			return f.name+" — "+issue
	return ""

static func tree_problem(f: Dictionary,db: Dictionary,tech: Dictionary,spells: Dictionary) -> String:
	if f.members.size()>MAX_MEMBERS or f.research.size()>MAX_MEMBERS:
		return "Use up to %d roster entries and %d research options."%[MAX_MEMBERS,MAX_MEMBERS]
	if not db.has(f.hq) or db[f.hq].role<2 or member(f,f.hq).is_empty():
		return "Choose a headquarters building."
	if f.worker!=WORKER and (not db.has(f.worker) or db[f.worker].role!=0 or member(f,f.worker).is_empty()):
		return "Choose a ground worker."
	var needed := {}
	var count: int=f.workers
	var supply: int=f.workers*(1 if f.worker==WORKER else db[f.worker].supply)
	var capacity: int=db[f.hq].capacity
	var equipment := {}
	var unlocks := []
	for row in f.members:
		var id: int=row[0]
		if not db.has(id) or needed.has(id) or (id==0 and f.hq!=0):
			return "Choose each available object once."
		var t: Dictionary=db[id]
		if (id==f.hq or id==f.worker) and (row[1]!=0 or row[2]!=-1):
			return "Headquarters and workers use the starting settings."
		if row[1]>0 and t.role>=2:
			return "Only troops can join the starting squad."
		count+=row[1]
		supply+=t.supply*row[1]
		capacity+=t.capacity*row[1]
		needed[id]=[]
		for key in ["weapon","air_weapon"]:
			if t[key]>=0:
				equipment[t[key]]=true
		for key in ["slot_z","slot_x","slot_v"]:
			var spell: Dictionary=spells.get(t.get(key,-1),{})
			if spell.get("unlock",-1)>=0:
				unlocks.append(spell.unlock)
		if id==f.hq:
			continue
		var maker := producer(f,t)
		if maker<0:
			if not row[1] or row[2]>=0:
				return t.name+" needs an F6 producer or a starting count."
			continue
		if maker!=WORKER:
			needed[id].append(maker)
		if t.requires>=0:
			needed[id].append(site(f,t.requires))
		if row[2]>=0:
			needed[id].append(row[2])
	if count>MAX_START:
		return "Use up to %d starting workers and troops."%MAX_START
	if supply>mini(capacity,f.get("rules",Extensions.DEFAULTS).cap):
		return "Starting force needs %d supply. Increase HQ capacity in F6 or reduce counts."%supply
	for id in f.research:
		if not tech.has(id) or needed.has(id):
			return "Choose each existing upgrade once."
		var u: Dictionary=tech[id]
		if not needed.has(u.target) and not equipment.has(u.target):
			return u.name+" needs its target or weapon in the roster."
		needed[id]=[site(f,u.researcher)]
		if u.requires>=0:
			needed[id].append(site(f,u.requires))
		if u.after>=0:
			needed[id].append(u.after)
	for id in unlocks:
		if id not in f.research:
			return "Enable "+tech.get(id,{}).get("name","the missing upgrade")+" for an equipped ability."
	# Resolve producers, building prerequisites and race-specific research together.
	var available := {}
	while not needed.is_empty():
		var size := needed.size()
		for id in needed.keys():
			var ready := true
			for req in needed[id]:
				if not available.has(req):
					if not needed.has(req):
						var label: String=db.get(id,tech.get(id,{})).name
						return label+" needs "+db.get(req,tech.get(req,{})).get("name","object #"+str(req))+"."
					ready=false
			if ready:
				available[id]=true
				needed.erase(id)
		if needed.size()==size:
			var first: int=needed.keys()[0]
			return "Circular technology requirement for "+db.get(first,tech.get(first,{})).name+"."
	return ""
