# SPDX-License-Identifier: MIT
# Each skirmish owns its research levels and derived unit data.
extends "economy.gd"

const Book := preload("res://runtime/pc_research.gd")
var upgrades := {}
var labs := {}

func index_research(rows: Array) -> void:
	for u in rows:
		upgrades[u.id]=u
		labs.get_or_add(u.researcher,[]).append(u.id)

func research_menu(a: Dictionary) -> Array:
	if profiles.has(a.team):
		return profiles[a.team].labs.get(a.type,[])
	var result := []
	for id in labs.get(a.type,[]):
		var u: Dictionary=upgrades[id]
		if not u.has("pc") or (a.team<8 and level(a.team,id)<u.caps[a.team]):
			result.append(id)
	return result

func research_quote(team: int,id: int) -> Dictionary:
	if upgrades[id].has("pc"):
		return Book.quote(upgrades[id],team,level(team,id))
	return Model.Catalog.quote(upgrades[id],level(team,id))

func research(team: int,id: int,source:=-1) -> bool:
	last_error=""
	if team<0 or team>=8 or not upgrades.has(id):
		return fail("Unknown upgrade or player.")
	var u: Dictionary=upgrades[id]
	if profiles.has(team) and id not in profiles[team].research:
		return fail("Research is unavailable for this race.")
	var site := faction_site(team,u.researcher)
	var q := research_quote(team,id)
	var need := faction_site(team,q.get("requires",u.requires))
	if not q.get("available",true):
		return fail("Unavailable or at this map's research limit.")
	if level(team,id)>=u.levels:
		return fail("Already at maximum level.")
	if u.after>=0 and level(team,u.after)<upgrades[u.after].levels:
		return fail("Finish "+upgrades[u.after].name+" first.")
	if need>=0 and not owns(team,need):
		return fail("Requires "+types[need].name+".")
	var lab := {}
	for a in actors:
		if a.hp<=0 or a.team!=team:
			continue
		if a.type!=site and (not u.has("pc") or id not in labs.get(a.type,[])):
			continue
		if a.research.get("id",-1)==id:
			return fail("Research already in progress.")
		if source>=0 and a.id!=source:
			continue
		if lab.is_empty() and not a.left and not a.disabled and not a.lifted and not a.detached and not a.illusion and not Powers.blocked(a) and a.queue.is_empty() and a.research.is_empty():
			lab=a
	if lab.is_empty():
		return fail("Need an idle "+types[site].name+".")
	if credits[team]<q.cost or gas[team]<q.gas:
		return fail("Requires %d minerals and %d gas."%[q.cost,q.gas])
	if not pay_extra(team,id):
		return false
	credits[team]-=q.cost
	gas[team]-=q.gas
	lab.research=q
	return true

func cancel(id: int) -> bool:
	if not live(id) or actors[id].research.is_empty():
		return super.cancel(id)
	var a: Dictionary=actors[id]
	refund_extra(a.team,a.research.id,100)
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
	lab.research={}
	apply_level(team,u,q.level)
	if visible(lab):
		effect.emit(u.id,"complete",lab.cell,lab.facing)
	if team==player:
		note="%s   /   Level %d complete."%[u.name,q.level]

func apply_level(team: int,u: Dictionary,n: int) -> void:
	levels.get_or_add(team,{})[u.id]=n
	if u.has("pc"):
		if campaign_runtime!=null:
			campaign_runtime.completed(team,u.pc,n)
		if u.pc<Book.TECH:
			Book.derive(self,team)
		return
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
