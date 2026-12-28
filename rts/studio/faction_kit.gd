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
