# SPDX-License-Identifier: MIT
# Fixed-tick spell execution shared by both desktop entry points.
extends "research.gd"

const Skills := preload("res://ability_defs.gd")
const MAX_PENDING := 512
var abilities := {}
var pending_casts := []

func remaining(caster: Dictionary,id: int) -> int:
	return maxi(0,caster.cooldowns.get(id,0)-tick)

func cast_error(source: int,id: int) -> String:
	if winner>=0:
		return "The match has ended."
	if not live(source) or actors[source].team!=player:
		return "Select one of your casters."
	var a: Dictionary=actors[source]
	if not abilities.has(id) or id not in a.data.get("slots",[]):
		return "This unit does not know that ability."
	if a.hidden or a.disabled or a.left or a.illusion or Powers.blocked(a):
		return "The caster is unavailable."
	var spell: Dictionary=abilities[id]
	if spell.unlock>=0 and level(a.team,spell.unlock)==0:
		return "Research "+upgrades[spell.unlock].name+" first."
	var wait := remaining(a,id)
	if wait:
		return "%s ready in %.1f s."%[spell.name,ceilf(wait*10.0/HZ)/10.0]
	if a.energy<spell.energy:
		return "Need %d energy. You have %d."%[spell.energy,a.energy]
	if pending_casts.size()>=MAX_PENDING:
		return "Too many active casts. Try again shortly."
	return ""

func accepts_layer(spell: Dictionary,b: Dictionary) -> bool:
	return spell.layer==2 or (spell.layer==1)==bool(b.data.flying)

func accepts_unit(team: int,spell: Dictionary,b: Dictionary) -> bool:
	if b.resource or b.team>=8 or b.hidden or not accepts_layer(spell,b):
		return false
	if spell.aim==Skills.ALLY:
		return allied(team,b.team)
	return enemy(team,b.team) and not b.invulnerable

func spell_target(a: Dictionary,spell: Dictionary,at: int,aim:=-Vector2i.ONE) -> int:
	if spell.aim==Skills.SELF:
		return a.id
	if spell.aim==Skills.POINT or not valid(at):
		return -1
	# Air and ground can share a tile. A wrong-layer unit must not mask a valid target.
	for target in occupants(at,aim):
		if not live(target):
			continue
		var b: Dictionary=actors[target]
		if visible(b) and accepts_unit(a.team,spell,b):
			return target
	return -1

func aim_error(a: Dictionary,spell: Dictionary,at: int,aim:=-Vector2i.ONE) -> String:
	if spell.aim==Skills.SELF:
		return ""
	if not valid(at) or not vision[at]:
		return "Choose a visible tile."
	if point(a.cell).distance_squared_to(point(at))>spell.reach*spell.reach:
		return "Out of range. Move within %d tiles."%spell.reach
	if spell.aim!=Skills.POINT and spell_target(a,spell,at,aim)<0:
		return "Choose a valid %s target."%Skills.AIMS[spell.aim].to_lower()
	return ""

func cast(source: int,id: int,at:=-1,aim:=-Vector2i.ONE) -> bool:
	last_error=cast_error(source,id)
	if not last_error.is_empty():
		return false
	var caster: Dictionary=actors[source]
	var spell: Dictionary=abilities[id]
	last_error=aim_error(caster,spell,at,aim)
	if not last_error.is_empty():
		return false
	if spell.aim==Skills.SELF:
		at=caster.cell
	var target := spell_target(caster,spell,at,aim)
	var delta := point(at)-point(caster.cell)
	var travel := ceili(Vector2(delta).length()*32.0/spell.projectile) if spell.projectile else 0
	caster.energy-=spell.energy
	caster.cooldowns[id]=tick+spell.cooldown
	caster.cast_tick=tick
	if delta!=Vector2i.ZERO:
		caster.facing=delta
	effect.emit(id,"cast",caster.cell,caster.facing)
	var job := {"id":id,"team":caster.team,"source":source,"target":target,"origin":caster.cell,
		"at":at,"start":tick,"impact":tick+travel,"arrived":false,"next":tick+travel,"index":0}
	if advance_cast(job):
		pending_casts.append(job)
	return true

func apply_step(job: Dictionary,b: Dictionary,e: Dictionary) -> void:
	if b.hp<=0 or b.resource or b.hidden or b.team>=8 or (b.invulnerable and enemy(job.team,b.team)):
		return
	match e.op:
		0: hit(b,e.amount*256,4)
		1: b.hp=mini(b.data.hp*256,b.hp+e.amount*256)
		2: b.shield=mini(b.data.shield*256,b.shield+e.amount*256)
		3:
			var cap: int=b.data.get("energy_max",0)
			b.energy=mini(cap,b.energy+e.amount)
			if b.energy==cap:
				b.energy_fraction=0
		9: b.energy=maxi(0,b.energy-e.amount)
		_:
			# Recasting the same step refreshes it. Other steps combine without
			# mutating the type table or permanently changing research bonuses.
			var key := int(job.id)*Skills.MAX_STEPS+int(job.index)
			b.buffs[key]={"id":job.id,"op":e.op,"amount":e.amount,"end":tick+e.duration}

func advance_cast(job: Dictionary) -> bool:
	if job.next>tick:
		return true
	var spell: Dictionary=abilities[job.id]
	if not job.arrived:
		if job.target>=0:
			if not live(job.target) or actors[job.target].hidden:
				return false
			if spell.aim!=Skills.SELF and not accepts_unit(job.team,spell,actors[job.target]):
				return false
			job.at=actors[job.target].cell
		job.arrived=true
		job.next+=spell.steps[0].delay
		if vision[job.at] and (job.target<0 or visible(actors[job.target])):
			effect.emit(job.id,"impact",job.at,point(job.at)-point(job.origin))
	while job.index<spell.steps.size() and job.next<=tick:
		var e: Dictionary=spell.steps[job.index]
		if e.who<2:
			var recipient: int=job.target if e.who==0 else job.source
			if live(recipient):
				var b: Dictionary=actors[recipient]
				if e.who==1 or spell.aim==Skills.SELF or accepts_unit(job.team,spell,b):
					apply_step(job,b,e)
		else:
			# Area pulses stay at the impact point, even when the target moves.
			for b in actors:
				if b.hp<=0 or b.resource or b.team>=8 or not accepts_layer(spell,b):
					continue
				if (allied(job.team,b.team) if e.who==2 else enemy(job.team,b.team)) and point(job.at).distance_squared_to(point(b.cell))<=e.radius*e.radius:
					apply_step(job,b,e)
		job.index+=1
		if job.index<spell.steps.size():
			job.next+=spell.steps[job.index].delay
	return job.index<spell.steps.size()

func ability_tick() -> void:
	if abilities.is_empty():
		return
	for a in actors:
		if a.hp<=0:
			continue
		if not a.buffs.is_empty():
			for key in a.buffs.keys():
				if a.buffs[key].end<=tick:
					a.buffs.erase(key)
		if a.left or a.disabled or a.hidden or not a.data.has("slots"):
			continue
		if a.energy<a.data.energy_max:
			a.energy_fraction+=a.data.regen_energy
			a.energy=mini(a.data.energy_max,a.energy+a.energy_fraction/HZ)
			a.energy_fraction%=HZ
		if a.energy==a.data.energy_max:
			a.energy_fraction=0
	if not pending_casts.is_empty():
		var next := []
		for job in pending_casts:
			if advance_cast(job):
				next.append(job)
		pending_casts=next

func hit(b: Dictionary,amount: int,kind: int) -> void:
	# HP and shields use 1/256 points. Armor is applied to each hit.
	if b.hp<=0 or b.invulnerable or amount<=0:
		return
	amount=Powers.Combat.absorb(b,amount,1)
	var absorbed := mini(b.shield,amount)
	b.shield-=absorbed
	amount-=absorbed
	if amount<=0:
		return
	if kind!=4:
		amount-=armor_of(b)*256
	if kind==1:
		amount=amount*[4,2,3,4][clampi(b.data.size,0,3)]/4
	elif kind==2:
		amount=amount*[4,4,2,1][clampi(b.data.size,0,3)]/4
	b.hp=maxi(0,b.hp-maxi(128,amount))
	if b.hp<=0:
		remove_actor(b)
