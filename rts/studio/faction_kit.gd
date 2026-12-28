# SPDX-License-Identifier: MIT
# A complete, independent set of F6 records for a new race.
extends RefCounted
const Catalog := preload("res://catalog.gd")
const Factions := preload("res://faction_defs.gd")
const Skills := preload("res://ability_defs.gd")
const SIZE := 7

static func add(doc: Dictionary,title: String) -> Dictionary:
	var base: int=doc.next_id
	if base+SIZE-1>Catalog.LAST or doc.get("factions",[]).size()>=Factions.MAX_RACES:
		return {}
	Factions.prepare(doc)
	var hq := Catalog.definition(base,2,false)
	hq.merge({"name":"Citadel","hp":640,"capacity":14,"armor":2,"sight":9,"producer":-1},true)
	var hand := Catalog.definition(base+1,0,false)
	hand.merge({"name":"Tinker","hp":55,"cost":30,"targets":1,"range":1,"damage":4,"producer":base,"time":72},true)
	var guard := Catalog.definition(base+2,0,false)
	guard.merge({"name":"Pikeman","hp":90,"damage":12,"range":2,"producer":base,"cost":40,"time":72},true)
	var lab := Catalog.definition(base+3,2,false)
	lab.merge({"name":"Foundry","hp":360,"cost":60,"time":96,"requires":base},true)
	var heavy := Catalog.definition(base+4,0,false)
	heavy.merge({"name":"Warden","hp":170,"armor":3,"supply":2,"damage":24,"range":5,"delay":9,
		"producer":lab.id,"speed":3,"cost":80,"time":120},true)
	var tech := Catalog.upgrade(base+5,lab.id,guard.id)
	tech.merge({"name":"Tempering","amount":3,"levels":2,"time":72,"cost":35},true)
	var f := Factions.definition(base+6,title,hq.id,hand.id)
	f.members.append_array([[guard.id,2,-1],[lab.id,0,-1],[heavy.id,0,tech.id]])
	f.research.append(tech.id)
	for t in [hq,hand,guard,lab,heavy]:
		if doc.has("abilities"):
			t.merge(Skills.DEFAULTS)
		doc.types.append(t)
	doc.upgrades.append(tech)
	doc.factions.append(f)
	doc.next_id+=SIZE
	return f

static func create(doc: Dictionary) -> Dictionary:
	var n: int=doc.next_id
	if n+9>Catalog.LAST:
		return {}
	Factions.prepare(doc)
	var f := {"id":n,"name":"Vesper","hq":n+1,"worker":n+2,"supply":n+3,"gas":n+4,
		"soldier":n+6,"workers":4,"method":1,"terrain":1,"cap":160}
	var race := Factions.definition(n,f.name,f.hq,f.worker)
	race.workers=4
	race.rules={"method":1,"terrain":1,"cap":160,"supply":f.supply,"refinery":f.gas,"soldier":f.soldier,"finish":true}
	doc.factions.append(race)
	preload("res://project_features.gd").refresh(doc)
	var spec := [
		["Beacon",2,f.worker,{"capacity":8,"cost":280,"hp":790,"shield":160,"time":900}],
		["Tinker",0,f.hq,{"cost":35,"hp":42,"damage":4,"range":1,"targets":1,"time":144}],
		["Lantern",2,f.worker,{"capacity":8,"cost":40,"hp":180,"shield":50,"time":108}],
		["Siphon",2,f.worker,{"cost":55,"hp":290,"time":144}],
		["Foundry",2,f.worker,{"requires":f.supply,"cost":80,"hp":450,"shield":100,"time":216}],
		["Warden",0,n+5,{"cost":45,"hp":66,"shield":18,"weapon":n+8,"time":156}],
		["Moth",1,n+5,{"cost":75,"gas":25,"hp":54,"shield":28,"speed":8,"supply":2,
			"weapon":n+8,"unlock":n+9,"time":230}]]
	for i in spec.size():
		var row: Array=spec[i]
		var t := Catalog.definition(n+i+1,row[1],not doc.has("schema"))
		t.name=row[0]
		t.producer=(-1 if i==0 else 7) if t.role>=2 else row[2]
		if doc.has("abilities"):
			t.merge(Skills.DEFAULTS)
		t.merge(row[3],true)
		if i>1:
			race.members.append([t.id,0,t.get("unlock",-1)])
		t.erase("unlock")
		doc.types.append(t)
	var beam := Catalog.weapon(n+8)
	beam.merge({"name":"Arc needle","damage":8,"range":4,"delay":5},true)
	doc.weapons.append(beam)
	var tech := Catalog.upgrade(n+9,n+5,beam.id)
	tech.merge({"name":"Refraction","levels":1,"requires":f.gas,"amount":3,"cost":55,"gas":20},true)
	doc.upgrades.append(tech)
	doc.next_id=n+10
	race.research.append(tech.id)
	return race

static func independent(doc: Dictionary,src: Dictionary,title: String) -> Dictionary:
	var ids := {}
	for row in src.members:
		ids[row[0]]=true
	for id in src.research:
		ids[id]=true
	var copies := []
	for group in ["types","upgrades","weapons","abilities"]:
		for t in doc.get(group,[]):
			if not ids.has(t.id) or t.id<Catalog.FIRST:
				continue
			copies.append([group,t])
			for key in ["weapon","air_weapon","slot_z","slot_x","slot_v","target"]:
				if t.get(key,-1)>=Catalog.FIRST:
					ids[t[key]]=true
	if doc.next_id+copies.size()>Catalog.LAST:
		return {}
	var f := src.duplicate(true)
	f.name=title
	f.id=doc.next_id
	doc.next_id+=1
	var remap := {}
	for row in copies:
		remap[row[1].id]=doc.next_id
		doc.next_id+=1
	for row in copies:
		var t: Dictionary=row[1].duplicate(true)
		for key in ["id","producer","requires","weapon","air_weapon","researcher","target","after","unlock","slot_z","slot_x","slot_v"]:
			if remap.has(t.get(key,-1)):
				t[key]=remap[t[key]]
		doc[row[0]].append(t)
		Catalog.Sprites.copy_object(doc,row[1].id,t.id)
	for key in ["hq","worker"]:
		f[key]=remap.get(f[key],f[key])
	if f.has("rules"):
		for key in ["supply","refinery","soldier"]:
			f.rules[key]=remap.get(f.rules[key],f.rules[key])
	for m in f.members:
		for i in [0,2]:
			m[i]=remap.get(m[i],m[i])
	for i in f.research.size():
		f.research[i]=remap[f.research[i]]
	for rule in f.get("harvest",[]):
		for pair in rule.costs:
			pair[0]=remap.get(pair[0],pair[0])
	doc.factions.append(f)
	return f
