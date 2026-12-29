# SPDX-License-Identifier: MIT
# Numeric IDs are the map format's references. No cartridge data is bundled.
extends RefCounted

const Motion := preload("res://runtime/pc_motion.gd")
const ZERG := 0
const TERRAN := 1
const PROTOSS := 2
const BASE := [131,106,154]
const WORKER := [41,7,64]
const SUPPLY := [42,109,156]
const BARRACKS := [142,111,160]
const SOLDIER := [37,0,65]
const GAS := [149,110,157]
const MINERALS := [176,177,178]
const GEYSER := 188
const LARVA := 35
const START := 214
const HATCHERIES := [131,132,133]
const TRAIN := {
	106:[7], 111:[0,32,34,1], 113:[2,3,5], 114:[8,11,9,12,58],
	154:[64], 160:[65,66,67,61], 155:[69,83,84], 167:[70,60,72,71],
	35:[41,42,37,38,43,47,39,45,46], 130:[50]
}
const BUILD := {
	7:[109,111,110,106,112,122,124,125,113,123,114,116],
	41:[142,149,131,143,139,135,141,138,140,136,134],
	64:[156,160,157,154,166,162,164,163,165,155,159,171,167,169,170,172]
}
const MORPH := {131:[132],132:[133],143:[146,144],141:[137],43:[44,62]}
const ADDON := {106:[107,108],113:[120],114:[115],116:[117,118]}
const NEED := {
	32:[112],34:[112],1:[112,117],3:[123],5:[120],11:[115],9:[115,116],12:[115,118],58:[115,123],
	111:[106],112:[111],113:[111],114:[113],116:[114],122:[106],123:[113],124:[122],125:[111],
	107:[112],108:[116,117],37:[142],38:[135],43:[141],47:[141],39:[140],45:[138],46:[136],
	132:[142],133:[138],134:[133],135:[142],136:[133],137:[133],138:[132],140:[133],141:[132],142:[131],
	144:[139],146:[142],44:[137],62:[137],
	160:[154],166:[154],162:[166],164:[160],163:[164],165:[163],155:[164],159:[155],171:[155],
	167:[164],169:[167],170:[165,167],172:[160],66:[164],67:[165],61:[165],83:[171],84:[159],
	72:[169],71:[170]
}
const SPEED := {0:4,1:4,2:7,3:5,5:4,7:5,30:0,32:4,34:4,35:0,36:0,37:5,38:4,39:5,41:5,64:5,65:4,66:5}

const SIEGED := [25,30]

# Units.dat, weapons.dat and flingy.dat consist of columns, not packed rows.
# Field offsets correspond to the verified 228, 130 and 209 entry layouts.
static func weapon(w: PackedByteArray, i: int, repeats: int, motion:=PackedByteArray()) -> Dictionary:
	if i>=130:
		return {}
	var fly := w.decode_u32(260+4*i)
	var speed := 0
	var accel := 0
	if fly>0 and fly<209 and motion.size()==3135:
		speed=mini(65536,motion.decode_u32(418+4*fly))
		accel=motion.decode_u16(1254+2*fly)
	return {"index":i,"upgrade":w[2210+i],"bonus":w.decode_u16(3900+2*i),"mode":w[2470+i],"life":w[2600+i],"speed":speed,"accel":accel,
		"forward":w[4680+i],"up":w[4810+i],"count":clampi(w[4290+i],1,2),"damage":w.decode_u16(3640+2*i),"min":w.decode_u32(1170+4*i),
		"range":w.decode_u32(1690+4*i),"kind":w[2340+i],"delay":maxi(1,w[4160+i]),
		"hits":maxi(1,w[4290+i])*maxi(1,repeats),"effect":w[2730+i],
		"radii":[w.decode_u16(2860+2*i),w.decode_u16(3120+2*i),w.decode_u16(3380+2*i)]}

static func from_tables(art) -> Dictionary:
	var u: PackedByteArray = art.play.units
	var f: PackedByteArray = art.play.motion
	var w: PackedByteArray = art.play.weapons
	var types := {}
	for i in 228:
		var flags := u.decode_u32(7032+4*i)
		var body := u.decode_u16(228+2*i)
		var turret := body if body<228 else i
		var fac := u[16684+i]
		var race := ZERG if fac&1 else TERRAN if fac&2 else PROTOSS if fac&4 else -1
		var t := unit(art.labels[i],race,maxi(1,u.decode_u32(3156+4*i)/256),u.decode_u16(14860+2*i),
			u.decode_u16(15316+2*i),u.decode_u16(15772+2*i),u[17140+i],u[16912+i])
		t.ground = weapon(w,u[5892+turret],u[6120+turret],f)
		t.air = weapon(w,u[6348+turret],u[6576+turret],f)
		t.shield = u.decode_u16(2700+2*i) if u[2472+i] else 0
		t.armor = u[8856+i]
		t.armor_upgrade = u[8400+i]
		t.space = u[17368+i]
		t.room = u[17596+i]
		if flags&0x200000:
			t.energy_max = 250 if flags&64 else 200
			t.energy_start = 50
		t.size = u[8628+i]
		t.sight = clampi(u[8172+i],1,16)
		t.acquire = u[7944+i]
		t.group_flags = fac
		t.destroy_score = u.decode_u16(18280+2*i)
		t.building = bool(flags&1)
		t.flying = bool(flags&4)
		t.worker = bool(flags&8)
		t.regen = bool(flags&128)
		t.depot = bool(flags&4096)
		t.detector = bool(flags&32768)
		t.pair = bool(flags&1024)
		t.power = bool(flags&0x80000)
		t.cloak = bool(flags&0x400000)
		t.invulnerable = bool(flags&0x20000000)
		t.machine = bool(flags&0x40000000)
		t.organic = bool(flags&0x10000)
		t.robot = bool(flags&0x4000)
		t.psionic = bool(flags&256)
		t.hero = bool(flags&64)
		t.liftable = t.building and bool(flags&32)
		var speed := f.decode_u32(418+4*u[i]) if u[i]<209 else 0
		t.speed = 0 if t.building or i in SIEGED else int(SPEED.get(i,clampi(roundi(speed/256.0),1,12) if speed>1 else 4))
		if art.tile_pixels==32 and art.native!=null:
			Motion.configure(t,i,u,f,art.native)
		if t.building:
			t.w = clampi(u.decode_u16(11284+4*i)/32,1,8)
			t.h = clampi(u.decode_u16(11286+4*i)/32,1,8)
		types[i] = t
	return types

static func overrides(types: Dictionary, sections: Dictionary) -> void:
	var data: PackedByteArray = sections.get("UNIx",sections.get("UNIS",PackedByteArray()))
	if data.size() not in [4048,4168]:
		return
	for i in types:
		if i>227 or data[i]!=0:
			continue
		var t: Dictionary = types[i]
		var table: PackedByteArray = sections.get("STR ",PackedByteArray())
		var sid := data.decode_u16(3192+2*i)
		if sid and table.size()>=2+sid*2 and sid<=table.decode_u16(0):
			var offset := table.decode_u16(2*sid)
			if offset>=2+2*table.decode_u16(0) and offset<table.size():
				var label := table.slice(offset).get_string_from_ascii().strip_edges()
				if not label.is_empty():
					t.name=label
		t.hp = maxi(1,data.decode_u32(228+4*i)/256)
		t.shield = data.decode_u16(1140+2*i) if t.shield else 0
		t.armor = data[1596+i]
		t.time = maxi(1,data.decode_u16(1824+2*i))
		t.cost = data.decode_u16(2280+2*i)
		t.gas = data.decode_u16(2736+2*i)
		for gun in [t.ground,t.air]:
			if not gun.is_empty() and gun.index>=0 and gun.index<(data.size()-3648)/4:
				gun.damage = data.decode_u16(3648+2*gun.index)
				gun.bonus = data.decode_u16(3648+(data.size()-3648)/2+2*gun.index)

static func unit(label: String, race: int, hp: int, cost: int, gas: int, time: int, supply: int, capacity: int) -> Dictionary:
	return {"name":label,"race":race,"hp":hp,"cost":cost,"gas":gas,"time":maxi(1,time),
		"supply":supply,"capacity":capacity,"shield":0,"armor":0,"size":1,"worker":false,
		"building":false,"w":1,"h":1,"speed":4,"sight":7,"acquire":4,"ground":{},"air":{},
		"regen":race==ZERG,"machine":false,"power":false,"depot":false,"flying":false,
		"pair":false,"invulnerable":false,"detector":false,"cloak":false}

static func gun(damage: int, reach: int, delay: int, hits:=1, kind:=3) -> Dictionary:
	return {"index":-1,"damage":damage,"range":reach,"min":0,"delay":delay,"hits":hits,
		"kind":kind,"effect":1,"radii":[0,0,0]}

# Small playable reference roster for the built-in training field and bare CHKs.
# Unrecognised bare-map records stay out of combat until local tables are loaded.
static func basic() -> Dictionary:
	var db := {}
	for row in [
		[0,"Marine",1,40,50,0,360,2,0],[7,"SCV",1,60,50,0,300,2,0],
		[1,"Ghost",1,45,25,75,750,2,0],[2,"Vulture",1,80,75,0,450,4,0],
		[3,"Goliath",1,125,100,50,600,4,0],[5,"Tank",1,150,150,100,750,4,0],
		[106,"Command Center",1,1500,400,0,1800,0,20,4,3],[109,"Supply Depot",1,500,100,0,600,0,16,3,2],
		[110,"Refinery",1,750,100,0,600,0,0,4,2],[111,"Barracks",1,1000,150,0,1200,0,0,4,3],
		[112,"Academy",1,600,150,0,1200,0,0,3,2],[32,"Firebat",1,50,50,25,360,2,0],
		[41,"Drone",0,40,50,0,300,2,0],[35,"Larva",0,25,0,0,1,0,0],
		[42,"Overlord",0,200,100,0,600,0,16],[37,"Zergling",0,35,50,0,420,1,0],
		[38,"Hydralisk",0,80,75,25,420,2,0],[131,"Hatchery",0,1250,300,0,1800,0,2,4,3],
		[142,"Spawning Pool",0,750,200,0,1200,0,0,3,2],[149,"Extractor",0,750,50,0,600,0,0,4,2],
		[135,"Hydralisk Den",0,850,100,50,600,0,0,3,2],
		[64,"Probe",2,20,50,0,300,2,0],[65,"Zealot",2,100,100,0,600,4,0],
		[66,"Dragoon",2,100,125,50,750,4,0],[154,"Nexus",2,750,400,0,1800,0,18,4,3],
		[156,"Pylon",2,200,100,0,450,0,16,2,2],[157,"Assimilator",2,450,100,0,600,0,0,4,2],
		[160,"Gateway",2,500,150,0,900,0,0,4,3],[164,"Cybernetics Core",2,500,200,0,900,0,0,3,2],
		[176,"Minerals",-1,1,0,0,1,0,0,2,1],[188,"Vespene",-1,1,0,0,1,0,0,4,2]]:
		var t := unit(row[1],row[2],row[3],row[4],row[5],row[6],row[7],row[8])
		var i: int = row[0]
		t.worker = i in WORKER
		t.depot = i in BASE
		t.building = row.size()>9
		t.pair = i==37
		t.flying = i==42
		t.detector = i==42
		t.speed = 0 if t.building else SPEED.get(i,1 if i==42 else 4)
		t.machine = i in [7,2,3,5] or (t.building and t.race==1)
		t.power = i in [160,164]
		t.shield = 60 if i==65 else 80 if i==66 else t.hp if t.race==2 else 0
		t.armor = 1 if i in [3,5,32,65,66] or t.building else 0
		t.size = 3 if t.building or i in [3,5,42,66] else 2 if i in [2,38] else 1
		if t.building:
			t.w = row[9]
			t.h = row[10]
		if t.worker:
			t.ground = gun(5,15,15)
		db[i] = t
	for i in [177,178]:
		db[i] = db[176].duplicate(true)
	for row in [[0,6,128,15,1,3],[1,10,224,22,1,2],[2,20,160,30,1,2],[3,12,192,22,1,3],
		[5,30,224,37,1,1],[32,8,32,22,2,2],[37,5,15,8,1,3],[38,10,128,15,1,1],
		[65,8,15,22,2,3],[66,20,128,30,1,1]]:
		var t: Dictionary = db[row[0]]
		t.ground = gun(row[1],row[2],row[3],row[4],row[5])
		if row[0] in [0,1,3,38,66]:
			t.air = t.ground.duplicate()
	return db

# Compile once per match. Object IDs and authoring order are independent.
static func equipped(src: Dictionary) -> Dictionary:
	var g := gun(src.damage,src.range*32,roundi(src.delay*2.4),src.hits,src.damage_type+1)
	if src.has("minimum"):
		g.weapon=src.id
		g.min=src.minimum*32
		if src.splash>0:
			g.effect=3
			g.radii=[0,src.splash*16,src.splash*32]
	return g

static func install(db: Dictionary,rows: Array,weapons: Array) -> void:
	var guns := {}
	for w in weapons:
		guns[w.id]=w
	for src in rows:
		var race := TERRAN
		if src.role>=2 and src.producer in WORKER:
			race=WORKER.find(src.producer)
		var t := unit(src.name,race,src.hp,src.cost,src.gas,src.time,src.supply*2,src.capacity*2)
		for key in ["armor","shield","sight","producer","requires"]:
			t[key]=src[key]
		t.id=src.id
		if src.has("slot_z") and maxi(src.slot_z,maxi(src.slot_x,src.slot_v))>=0:
			t.slots=[src.slot_z,src.slot_x,src.slot_v]
			t.energy_max=src.energy_max
			t.energy_start=src.energy_start
			t.regen_energy=src.regen
		var primary: Dictionary=guns.get(src.weapon,src)
		var secondary: Dictionary=guns.get(src.air_weapon,primary)
		if primary.targets&1:
			t.ground=equipped(primary)
		if secondary.targets&2:
			t.air=equipped(secondary)
		t.building=src.role>=2
		t.depot=src.role==3
		t.flying=src.role==1
		t.power=t.building and race==PROTOSS
		t.speed=0 if t.building else src.speed
		t.size=src.body+1
		t.machine=race==TERRAN
		t.acquire=4 if src.id<4 and src.weapon<0 and src.air_weapon<0 else maxi(4,maxi(t.ground.get("range",0),t.air.get("range",0))/32)
		db[src.id]=t
	# Resolve a unit's faction even if its producer comes later in the file.
	for src in rows:
		if src.role<2 and db.has(src.producer):
			var t: Dictionary=db[src.id]
			t.race=db[src.producer].race
			t.regen=t.race==ZERG
			t.machine=t.race==TERRAN

static func sandbox(p: Dictionary) -> Dictionary:
	var db := basic()
	for i in 4:
		db.erase(i)
	install(db,p.types,p.weapons)
	for id in [176,GEYSER,110]:
		db[id].w=1
		db[id].h=1
	return db
