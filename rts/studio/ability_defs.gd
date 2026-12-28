# SPDX-License-Identifier: MIT
# The ordered effect list is data. Projects never supply executable code.
extends RefCounted

const SELF := 0
const ALLY := 1
const ENEMY := 2
const POINT := 3
const AIMS := ["Self","Ally","Enemy","Point"]
const LAYERS := ["Ground","Air","Both"]
const SLOTS := ["slot_z","slot_x","slot_v"]
const KEYS := ["Z","X","V"]
const DEFAULTS := {"energy_max":100,"energy_start":100,"regen":4,"slot_z":-1,"slot_x":-1,"slot_v":-1}
const CASTER := {"energy_max":[0,9999],"energy_start":[0,9999],"regen":[0,999],
	"slot_z":[-1,2147483646],"slot_x":[-1,2147483646],"slot_v":[-1,2147483646]}
const FIELDS := {"aim":[0,3],"layer":[0,2],"reach":[1,32],"energy":[0,9999],"cooldown":[1,65535],
	"projectile":[0,128],"unlock":[-1,2147483646]}
const EFFECTS := ["Damage","Heal","Restore shields","Restore energy","Armor bonus","Move faster","Damage bonus","Slow","Reduce armor","Drain energy"]
const RECIPIENTS := ["Target","Caster","Nearby allies","Nearby enemies"]
const STEP := {"op":[0,9],"who":[0,3],"amount":[1,9999],"radius":[1,12],"duration":[1,1440],"delay":[0,1440]}
const TIMED := [4,5,6,7,8]
const MAX_STEPS := 8
const PRESETS := ["Arc Bolt","Mending Field","Overdrive","Static Storm"]

static func step(op:=0,amount:=25,who:=0,delay:=0,duration:=72,radius:=2) -> Dictionary:
	return {"op":op,"who":who,"amount":amount,"delay":delay,"duration":duration,"radius":radius}

static func definition(id: int,preset:=0) -> Dictionary:
	var a := {"id":id,"name":PRESETS[preset],"aim":ENEMY,"layer":2,"energy":20,"cooldown":48,
		"reach":7,"projectile":12,"unlock":-1,"steps":[step(0,24),step(7,2)]}
	match preset:
		1:
			a.merge({"aim":ALLY,"energy":25,"cooldown":96,"projectile":0,
				"steps":[step(1,20,2),step(4,3,2,0,96),step(1,10,2,24)]},true)
		2:
			a.merge({"aim":SELF,"energy":30,"cooldown":144,"projectile":0,
				"steps":[step(5,3,1,0,96),step(6,8,1,0,96)]},true)
		3:
			a.merge({"aim":POINT,"energy":35,"cooldown":120,"projectile":8,
				"steps":[step(0,15,3),step(9,20,3),step(0,15,3,24)]},true)
	return a

static func prepare(doc: Dictionary) -> void:
	if not doc.has("abilities"):
		doc.abilities=[]
	for t in doc.types:
		t.merge(DEFAULTS)
	if doc.has("schema"):
		doc.schema=6 if doc.has("factions") else 5

static func clean(doc: Dictionary) -> void:
	if doc.has("abilities") and doc.abilities.is_empty():
		doc.erase("abilities")
		for t in doc.types:
			for key in DEFAULTS:
				t.erase(key)
		if doc.has("schema"):
			doc.schema=6 if doc.has("factions") else 4 if doc.has("sprites") else 3

static func problem(doc: Dictionary) -> String:
	if not doc.has("abilities"):
		return ""
	var spells := {}
	var tech := {}
	for upgrade in doc.upgrades:
		tech[upgrade.id]=true
	for a in doc.abilities:
		spells[a.id]=a
		if a.unlock!=-1 and not tech.has(a.unlock):
			return "%s needs a valid research unlock."%a.name
		for effect in a.steps:
			if a.aim==POINT and effect.who==0:
				return "%s targets a point. Choose nearby allies, nearby enemies or caster for each effect."%a.name
	for t in doc.types:
		if t.energy_start>t.energy_max:
			return "%s starts with more energy than its maximum."%t.name
		var used := {}
		for slot in SLOTS:
			var id: int=t[slot]
			if id<0:
				continue
			if not spells.has(id) or used.has(id):
				return "Choose a different valid ability for each slot on %s."%t.name
			if spells[id].energy>t.energy_max:
				return "%s needs at least %d maximum energy to cast %s."%[t.name,spells[id].energy,spells[id].name]
			used[id]=true
	return ""
