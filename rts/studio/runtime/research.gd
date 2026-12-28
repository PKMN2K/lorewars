# SPDX-License-Identifier: MIT
# Each skirmish owns its research levels and derived unit data.
extends "economy.gd"

var upgrades := {}
var labs := {}
var levels := {}

func index_research(rows: Array) -> void:
	for u in rows:
		upgrades[u.id]=u
		labs.get_or_add(u.researcher,[]).append(u.id)

func level(team: int,id: int) -> int:
	return levels.get(team,{}).get(id,0)

func research_quote(team: int,id: int) -> Dictionary:
	return Model.Catalog.quote(upgrades[id],level(team,id))

func research(team: int,id: int,source:=-1) -> bool:
	last_error=""
	if team<0 or team>=8 or not upgrades.has(id):
		return fail("Unknown upgrade or player.")
	var u: Dictionary=upgrades[id]
	if level(team,id)>=u.levels:
		return fail("Already at maximum level.")
	if u.after>=0 and level(team,u.after)<upgrades[u.after].levels:
		return fail("Finish "+upgrades[u.after].name+" first.")
	if u.requires>=0 and not owns(team,u.requires):
		return fail("Requires "+types[u.requires].name+".")
	var lab := {}
	for a in actors:
		if a.hp<=0 or a.team!=team or a.type!=u.researcher:
			continue
		if a.research.get("id",-1)==id:
			return fail("Research already in progress.")
		if source>=0 and a.id!=source:
			continue
		if lab.is_empty() and not a.left and not a.disabled and a.queue.is_empty() and a.research.is_empty():
			lab=a
	if lab.is_empty():
		return fail("Need an idle "+types[u.researcher].name+".")
	var q := research_quote(team,id)
	if credits[team]<q.cost or gas[team]<q.gas:
		return fail("Requires %d minerals and %d gas."%[q.cost,q.gas])
	credits[team]-=q.cost
	gas[team]-=q.gas
	lab.research=q
	return true

func cancel(id: int) -> bool:
	if not live(id) or actors[id].research.is_empty():
		return super.cancel(id)
	var a: Dictionary=actors[id]
	credits[a.team]+=a.research.cost
	gas[a.team]+=a.research.gas
	a.research={}
	return true

func improve(t: Dictionary,u: Dictionary) -> void:
	match u.effect:
		1: t.armor=mini(255,t.armor+u.amount)
		3: t.speed=mini(32,t.speed+u.amount)
		4: t.sight=mini(16,t.sight+u.amount)
		_:
			for gun in [t.ground,t.air]:
				if gun.is_empty() or (u.target!=t.id and gun.get("weapon",-1)!=u.target):
					continue
				match u.effect:
					0: gun.damage+=u.amount
					2:
						gun.range=mini(16*32,gun.range+32*u.amount)
						t.acquire=maxi(t.acquire,gun.range/32)
					5: gun.delay=maxi(1,gun.delay-u.amount)

func research_tick(lab: Dictionary) -> void:
	var q: Dictionary=lab.research
	q.left-=1
	if q.left>0:
		return
	var team: int=lab.team
	var u: Dictionary=upgrades[q.id]
	levels.get_or_add(team,{})[q.id]=q.level
	lab.research={}
	# Never mutate the shared base table or the other teams' weapons.
	var own: Dictionary=team_types.get_or_add(team,{})
	for kind in types:
		var base: Dictionary=types[kind]
		if kind!=u.target and base.ground.get("weapon",-1)!=u.target and base.air.get("weapon",-1)!=u.target:
			continue
		if not own.has(kind):
			own[kind]=base.duplicate(true)
		improve(own[kind],u)
	for a in actors:
		if a.hp>0 and a.team==team and own.has(a.type):
			a.data=own[a.type]
	if visible(lab):
		effect.emit(u.id,"complete",lab.cell,lab.facing)
	if team==player:
		note="%s   /   Level %d complete."%[u.name,q.level]
