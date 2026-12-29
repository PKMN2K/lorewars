# SPDX-License-Identifier: MIT
# The PC namespace sits between the CHK IDs and the first project ID (65536).
extends RefCounted

const Native := preload("res://runtime/combat.gd")
const FIRST := 32768
const TECH := 61
const SLOTS := 105
const LIMITS := 325
const COSTS := 905
const ROWS := 1104
const STRIDE := 26

static func section(sections: Dictionary,tags: Array,lengths: Array) -> PackedByteArray:
	for i in 2:
		var raw: PackedByteArray=sections.get(tags[i],PackedByteArray())
		if raw.size()==lengths[i]:
			return raw
	return PackedByteArray()

static func install(sim,db: Dictionary,sections: Dictionary) -> void:
	if db.is_empty():
		return
	var label := 0
	for tech in [false,true]:
		var dat: PackedByteArray=db.tech if tech else db.upgrades
		var limits := section(sections,["PTEx","PTEC"],[1672,912]) if tech else section(sections,["PUPx","UPGR"],[2318,1748])
		var prices := section(sections,["TECx","TECS"],[396,216]) if tech else section(sections,["UPGx","UPGS"],[794,598])
		var packet := PackedInt32Array([int(tech),dat.size(),limits.size(),prices.size()]).to_byte_array()
		packet.append_array(dat)
		packet.resize(LIMITS*4)
		packet.append_array(limits)
		packet.resize(COSTS*4)
		packet.append_array(prices)
		packet.resize((ROWS+61*STRIDE)*4)
		var rows: PackedInt32Array=ClassDB.class_call_static(Native.CLASS,&"research",packet.to_int32_array())
		for i in rows[0]:
			var at := ROWS+i*STRIDE
			var lab := rows[at]
			var name: String=db.names[label+i]
			var slot: int=i+(TECH if tech else 0)
			if name.is_empty() or not rows[at+1]:
				continue
			var id := FIRST+slot
			var u := {"id":id,"name":name,"researcher":lab,"requires":-1,"after":-1,"pc":slot,
				"levels":1 if tech else 255,"prices":rows.slice(at+2,at+8),"energy":rows[at+8],
				"caps":rows.slice(at+10,at+18)}
			sim.upgrades[id]=u
			if lab>=0:
				sim.labs.get_or_add(lab,[]).append(id)
				for equivalent in {131:[132,133],132:[133],141:[137]}.get(lab,[]):
					sim.labs.get_or_add(equivalent,[]).append(id)
			for p in 8:
				if not sim.profiles.has(p) and rows[at+18+p]:
					sim.levels.get_or_add(p,{})[id]=rows[at+18+p]
		label+=rows[0]
	for p in sim.levels:
		for id in sim.levels[p]:
			if id>=FIRST and id<FIRST+TECH:
				derive(sim,p)
				break

# The interpreter also tracks completed research whose special ability or
# ammunition system is still missing. Warn before spending resources on it.
static func effect_available(slot: int) -> bool:
	if slot<TECH:
		return slot>=0 and slot not in [18,45,46,48,50] and slot<=54
	return slot-TECH<=34 and slot-TECH not in [26,33]

static func quote(u: Dictionary,team: int,level: int) -> Dictionary:
	var v := PackedInt32Array([u.pc,level,u.caps[team]])
	v.append_array(u.prices)
	v=ClassDB.class_call_static(Native.CLASS,&"quote",v)
	return {"id":u.id,"level":level+1,"cost":v[0],"gas":v[1],"time":v[2],"left":v[2],
		"requires":v[3],"available":bool(v[4])}

# Always derive from pristine, map-adjusted DAT rows. Reapplying level two
# must not stack two more levels on top of level one.
static func derive(sim,team: int) -> void:
	var levels := PackedInt32Array()
	levels.resize(TECH)
	for i in TECH:
		levels[i]=sim.level(team,FIRST+i)
	var own: Dictionary=sim.team_types.get_or_add(team,{})
	for k in 228:
		var base: Dictionary=sim.types[k]
		var v := PackedInt32Array([k,base.armor_upgrade,int(base.shield>0),base.speed,base.sight,0])
		for gun in [base.ground,base.air]:
			v.append_array(PackedInt32Array([gun.get("upgrade",-1),gun.get("bonus",0),
				gun.get("range",0),gun.get("delay",0),0]))
		v.append_array(levels)
		v=ClassDB.class_call_static(Native.CLASS,&"improve",v)
		var t := base.duplicate(true)
		t.armor+=v[1]
		t.plating=v[2]
		t.speed=v[3]
		t.boosted=t.speed>base.speed
		t.sight=v[4]
		if t.has("energy_max"):
			t.energy_max+=v[5]
		var at := 6
		for gun in [t.ground,t.air]:
			if not gun.is_empty():
				gun.damage+=v[at]
				if gun.range<v[at+2]:
					t.acquire=maxi(t.acquire,v[at+2]/32)
				gun.range=v[at+2]
				gun.delay=v[at+3]
			at+=5
		own[k]=t
	for a in sim.actors:
		if a.hp>0 and a.team==team and a.type<228:
			a.data=own[a.type]
			if a.lifted:
				a.data=a.data.duplicate()
				a.data.flying=true
				a.data.speed=1

const HERO_TYPES := {16:1,21:8,23:5,25:30,51:1,52:46,53:38,54:37,99:1,100:1,104:1}

static func canonical(kind: int) -> int:
	return HERO_TYPES.get(kind,kind)

static func learned(sim,a: Dictionary,id: int) -> bool:
	return sim.upgrades.has(id) and (sim.level(a.team,id)>0 or (a.data.get("hero",false) and sim.upgrades[id].caps[a.team]>0))

static func command(sim,a: Dictionary,tech: int) -> bool:
	if a.hp<=0 or a.illusion or sim.Powers.blocked(a) or a.left or a.disabled or a.hidden or a.team>=8 or sim.profiles.has(a.team):
		return false
	var id := FIRST+TECH+tech
	if not sim.upgrades.has(id):
		return false
	var active: bool=a.burrowed if tech==11 else a.cloak
	var v: PackedInt32Array=ClassDB.class_call_static(Native.CLASS,&"tactics",PackedInt32Array(
		[canonical(a.type),tech,int(learned(sim,a,id)),a.hp,a.energy,sim.upgrades[id].energy,int(active),0,0]))
	match v[8]:
		1:
			a.hp=v[3]
			a.stim_until=sim.tick+v[7]
		2:
			sim.set_order(a,"idle")
			a.type=(25 if v[0]==30 else 23) if a.type in [23,25] else v[0]
			a.data=sim.type_for(a.team,a.type)
			a.hp=mini(a.hp,a.data.hp*256)
			a.wait=maxi(a.wait,24)
		3:
			a.energy=v[4]
			a.cloak=bool(v[6])
		4:
			sim.set_order(a,"hold" if v[6] else "idle")
			a.burrowed=bool(v[6])
			a.cloak=a.burrowed or a.data.cloak
		_: return false
	return true

static func actions(sim,a: Dictionary,menu: Array) -> void:
	if a.illusion or sim.profiles.has(a.team) or not sim.upgrades.has(FIRST+TECH):
		return
	if sim.powers!=null:
		sim.powers.menu(sim,a,menu)
	var kind := canonical(a.type)
	var tech: int={0:0,10:0,20:0,32:0,5:5,30:5,8:9,1:10,37:11,38:11,41:11,46:11,50:11,103:11}.get(kind,-1)
	if tech<0 or not sim.upgrades.has(FIRST+TECH+tech) or (kind not in [30,103] and not learned(sim,a,FIRST+TECH+tech)):
		return
	var u: Dictionary=sim.upgrades[FIRST+TECH+tech]
	var title: String=u.name
	var hint := ""
	match tech:
		0: hint="10 HP"
		5: title="Unsiege" if kind==30 else "Siege"
		9,10:
			title="Decloak" if a.cloak else "Cloak"
			if not a.cloak:
				hint="%d energy"%u.energy
		11: title="Unburrow" if a.burrowed else "Burrow"
	menu.append([title,"technology",tech,hint])
