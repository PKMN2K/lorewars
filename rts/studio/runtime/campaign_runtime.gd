# SPDX-License-Identifier: MIT
# Bridge between the deterministic C++ campaign interpreter and live orders.
# One backing array per match. Only the tail (actors) is rebuilt for a scan.
extends RefCounted

const Combat := preload("res://runtime/combat.gd")
const Book := preload("res://runtime/pc_research.gd")
const Cargo := preload("res://runtime/transport.gd")
const Rules := preload("res://runtime/rules.gd")
enum { NOW, HUMAN, WIDTH, HEIGHT, NTRIG, COUNT, MAIN_BYTES, BW_BYTES,
	OUT, NEXT, RESULT, SCRIPTED, ELAPSED, LAST, PAUSED, TIMER, TIMER_PAUSED,
	FIRED, AI_STARTED, AI_STEPS, AI_FAILED, AI_TEAMS, AI_ENABLED, AI_AT, AI_ORDERS,
	RANDOM, TIMER_SET, RACE, SKIPPED, OVERFLOW, NLOC, SCRIPTED_START,
	OWN=32, FORCE=40, ORE=48, GAS=56, ALLY=64, VISION=76, SCORE=84,
	SWITCH=180, FLAGS=436, DEATHS=664, KILLS=3400, LOC=6136,
	EVENT=11672, RESPONSES=26960, PROGRESS=27801, BOARD_OP=28649, BOARD_TITLE, BOARD_KIND,
	BOARD_GOAL, BOARD_LOC, NO_CPU, MUTED, POINTS, FIXED=29472, MAX_NEW=512, ACTOR=6 }

var state := PackedInt32Array()
var actors_at := 0
var next_tick := 0
var strings := PackedByteArray()
var properties := PackedByteArray()
var notices := []
var transmission := {}
var portraits: RefCounted
var audio := {}
var cues := []
var played := 0
var guards := 0
var missiles := 0
var strikes := []
var intro := []
var intro_ms := 0
var can_skip_tutorial := false
var intro_objectives := ""
var focus := -1
var next_scenario := ""
var spawned := 0
var transfers := 0
var orders := 0
var production := 0
var labs_started := 0
var boarding := 0
var embarked := 0
var garrisoned := 0
var unloads := 0
var working := {}
var missed := 0
var temporary := []
var scripted := false
var frozen := false
var remaps := {}
var patrols := {}

static func valid(sections: Dictionary) -> bool:
	var raw: PackedByteArray=sections.get("opening_records",PackedByteArray())
	var owners: PackedByteArray=sections.get("OWNR",PackedByteArray())
	return owners.size()==12 and not raw.is_empty() and raw.size()%2400==0 and raw.size()<=512*2400

func _init(sim,m,bank) -> void:
	var sections: Dictionary=m.game_sections
	var raw: PackedByteArray=sections.opening_records
	var forces: PackedByteArray=sections.get("FORC",PackedByteArray())
	strings=sections.get("STR ",PackedByteArray())
	properties=sections.get("UPRP",PackedByteArray())
	var rows := raw.size()/2400
	state.resize(FIXED+rows*16)
	state[NTRIG]=rows
	state[HUMAN]=sim.player
	state[WIDTH]=sim.width
	state[HEIGHT]=sim.height
	state[NLOC]=m.locations.size()
	state[RANDOM]=m.source.size()+1
	# Script race branches can run at tick zero, before actor recount.
	var sides: PackedByteArray=sections.get("SIDE",PackedByteArray())
	state[RACE]=sides[sim.player] if sides.size()==12 and sides[sim.player]<3 else sim.races.get(sim.player,Rules.TERRAN)
	for p in 8:
		state[OWN+p]=sections.OWNR[p]
		state[FORCE+p]=forces[p] if forces.size()>=8 else -1
		for q in 8:
			if sim.allied(p,q):
				state[ALLY+p]|=1<<q
	for u in sim.upgrades.values():
		if not u.has("pc"):
			continue
		for p in 8:
			state[PROGRESS+p*Book.SLOTS+u.pc]=u.caps[p]+(sim.level(p,u.id)<<8)
	for k in 228:
		var d: Dictionary=sim.types[k]
		state[FLAGS+k]=int(d.get("group_flags",16 if d.building else 8)) | (int(d.get("destroy_score",1))<<8)
	for i in m.locations.size():
		for j in 4:
			state[LOC+4*(i+1)+j]=clampi(m.locations[i][j],0,8192)
	state.append_array(raw.to_int32_array())
	for i in 2:
		var data: PackedByteArray=bank.campaign_ai[i].duplicate()
		state[MAIN_BYTES+i]=data.size()
		data.resize(4*((data.size()+3)/4))
		state.append_array(data.to_int32_array())
	actors_at=state.size()
	audio=m.audio_streams
	portraits=m.portraits
	read_briefing(sim,sections.get("briefing_records",PackedByteArray()))

# Briefings run on a separate clock. They never consume mission ticks.
func read_briefing(sim,raw: PackedByteArray) -> void:
	for offset in range(0,raw.size(),2400):
		var force := state[FORCE+sim.player]
		if not raw[offset+2372+sim.player] and not raw[offset+2389] and not (force in [0,1,2,3] and raw[offset+2390+force]):
			continue
		var rows: PackedInt32Array=ClassDB.class_call_static(Combat.CLASS,&"briefing",raw.slice(offset,offset+2400).to_int32_array())
		if rows[2]:
			intro_objectives=read_text(rows[2])
		for j in rows[0]:
			var i := 3+j*7
			if rows[i+1]==9:
				can_skip_tutorial=true
				continue
			intro.append({"at":intro_ms+rows[i],"op":rows[i+1],"text":read_text(rows[i+2]),
				"audio":rows[i+3],"slot":rows[i+4],"unit":rows[i+5],"duration":rows[i+6]})
		intro_ms+=rows[1]
	if sim.briefing.is_empty():
		sim.briefing=intro_objectives

func leaderboard(sim) -> Array:
	var rows := []
	if not state[BOARD_OP]:
		return rows
	for p in 8:
		if state[POINTS+p]>=0:
			rows.append([p,state[POINTS+p]])
	rows.sort_custom(func(a,b): return a[1]>b[1] or (a[1]==b[1] and a[0]<b[0]))
	return rows

func start_strike(sim,id: int,cell: int,silo: int) -> void:
	if not sim.live(id) or not sim.live(silo) or not sim.valid(cell):
		return
	var a: Dictionary=sim.actors[id]
	var b: Dictionary=sim.actors[silo]
	if a.hidden or a.disabled or a.illusion or sim.Powers.blocked(a) or a.team!=b.team or b.detached or not b.warhead:
		return
	b.warhead=false
	sim.recount()
	sim.set_order(a,"designate",cell)
	strikes.append({"ghost":id,"team":a.team,"at":cell,"until":-1,"expires":sim.tick+24*60})

func update_strikes(sim) -> void:
	for i in range(strikes.size()-1,-1,-1):
		var job: Dictionary=strikes[i]
		var a: Dictionary=sim.actors[job.ghost]
		if not sim.live(job.ghost) or a.team!=job.team or a.hidden or a.disabled or sim.Powers.blocked(a) or a.order!="designate" or a.goal!=job.at:
			strikes.remove_at(i)
			continue
		if job.until<0:
			if sim.tick>=job.expires or a.stuck>14:
				sim.finish(a)
				strikes.remove_at(i)
			elif sim.point(a.cell).distance_squared_to(sim.point(job.at))<=64 and a.move<=0:
				job.until=sim.tick+14*24
				sim.note="Nuclear launch detected"
				sim.last_ping=job.at
				sim.ping_tick=sim.tick
			continue
		if sim.tick<job.until:
			continue
		strikes.remove_at(i)
		sim.finish(a)
		sim.Powers.detonate(sim,job.at,job.team)

func read_text(id: int) -> String:
	if id<=0 or id>65535 or strings.size()<2+id*2 or id>strings.decode_u16(0):
		return ""
	var start := strings.decode_u16(id*2)
	if start<2+strings.decode_u16(0)*2 or start>=strings.size():
		return ""
	var msg := ""
	for i in range(start,mini(strings.size(),start+768)):
		var c := strings[i]
		if c==0:
			break
		if c==10 or c>=32:
			msg+=String.chr(c)
	return msg.strip_edges()

# The PC strings often have a speaker heading followed by lines padded
# around the original portrait. Let the new panel wrap those lines itself.
static func caption(msg: String) -> Dictionary:
	var lines := msg.split("\n")
	var heading := ""
	if lines.size()>1 and lines[0].length()<=32 and lines[0]==lines[0].to_upper():
		heading=lines[0].strip_edges().trim_suffix(":")
		lines.remove_at(0)
	elif lines.size()==1:
		var split := msg.find(":  ")
		if split>0 and split<=32 and msg.left(split).is_valid_ascii_identifier():
			heading=msg.left(split)
			lines[0]=msg.substr(split+1)
	var body := ""
	for line in lines:
		var clean := line.strip_edges()
		if clean.is_empty():
			body+="\n"
		else:
			if not body.is_empty() and not body.ends_with("\n"):
				body+=" "
			body+=clean
	return {"speaker":heading,"text":body.strip_edges()}

func died(team: int,kind: int,killer: int) -> void:
	if kind<0 or kind>=228 or team<0 or team>=12:
		return
	state[DEATHS+team*228+kind]+=1
	if killer>=0 and killer<8 and killer!=team:
		state[KILLS+killer*228+kind]+=1

func completed(team: int,slot: int,level: int) -> void:
	var at := PROGRESS+team*Book.SLOTS+slot
	state[at]=(state[at]&255)|(level<<8)

func snapshot(sim) -> bool:
	var limit: int=sim.actors.size()+sim.revealers.size()
	if limit>32768:
		return false
	state.resize(actors_at+ACTOR*(limit+MAX_NEW))
	# A cancellation or a destroyed lab must re-open the same request.
	for slot in working:
		var row: Array=working[slot]
		state[slot]=(state[slot]&255)|(sim.level(row[0],row[1])<<8)
	working.clear()
	var pos := actors_at
	for a in sim.actors:
		if a.hp<=0 or a.illusion or a.home>=0 or a.type>=228 or a.id in temporary:
			continue
		var military: bool=not a.data.worker and not a.data.building and a.data.speed>0 and (not a.data.ground.is_empty() or not a.data.air.is_empty())
		state[pos]=a.type
		state[pos+1]=a.team
		state[pos+2]=a.cell if a.carrier<0 else sim.actors[a.carrier].cell
		state[pos+5]=Cargo.space(sim,a)
		if a.team<8 and not a.research.is_empty() and sim.upgrades[a.research.id].has("pc"):
			var slot: int=PROGRESS+a.team*Book.SLOTS+sim.upgrades[a.research.id].pc
			working[slot]=[a.team,a.research.id]
			state[slot]|=a.research.level<<16
		state[pos+3]=int(a.left>0)+2*int(military)+4*int(a.order!="idle")+8*int(a.data.depot)
		if a.warhead:
			state[pos+3]|=16
		if a.hidden:
			state[pos+3]|=128
		elif military:
			state[pos+3]|=32*int(a.data.flying)+64*int(sim.blocked[a.cell]!=0)
			if sim.live(a.target):
				var other: int=sim.actors[a.target].team
				if sim.enemy(a.team,other):
					state[pos+3]|=(other+1)<<8
		state[pos+4]=a.id
		pos+=ACTOR
	for i in sim.revealers.size():
		var item: Array=sim.revealers[i]
		state[pos]=101
		state[pos+1]=item[0]
		state[pos+2]=item[1]
		state[pos+3]=16
		state[pos+4]=65536+i
		state[pos+5]=0
		pos+=ACTOR
	state[COUNT]=(pos-actors_at)/ACTOR
	state.resize(pos+MAX_NEW*ACTOR)
	state[NOW]=sim.tick
	state[AI_ENABLED]=int(sim.ai_enabled)
	for p in 8:
		state[ORE+p]=sim.credits[p]
		state[GAS+p]=sim.gas[p]
	return true

func apply_properties(sim,a: Dictionary,slot: int) -> void:
	if slot<1 or slot>64 or slot*20>properties.size():
		return
	var offset := 20*(slot-1)
	var fields := properties.decode_u16(offset+2)
	var flags := properties.decode_u16(offset)&properties.decode_u16(offset+14)
	if fields&2:
		a.hp=maxi(256,a.hp*mini(properties[offset+5],100)/100)
	if fields&4:
		a.shield=a.shield*mini(properties[offset+6],100)/100
	if fields&8:
		a.energy=mini(properties[offset+7],100)*a.data.get("energy_max",0)/100
	if fields&16:
		a.stock=mini(properties.decode_u32(offset+8),1000000)
	a.invulnerable=a.invulnerable or bool(flags&16)
	a.burrowed=bool(flags&2)
	a.cloak=a.cloak or bool(flags&3)
	if sim.powers!=null:
		sim.Powers.configure(sim,a,flags,properties.decode_u16(offset+12) if fields&32 else -1)

func create(sim,team: int,kind: int,cell: int,slot: int,token: int) -> void:
	if kind==101:
		remaps[token]=65536+sim.revealers.size()
		sim.revealers.append([team,cell])
		return
	if sim.actors.size()>=32768:
		missed+=1
		return
	var id: int=sim.spawn(kind,team,cell)
	remaps[token]=id
	if id<0:
		missed+=1
		return
	var a: Dictionary=sim.actors[id]
	apply_properties(sim,a,slot)
	enroll(sim,a)
	spawned+=1

func enroll(sim,a: Dictionary) -> void:
	if a.team>=8 or a.team in sim.passive or a.resource:
		return
	sim.participants[a.team]=true
	if a.data.race>=0 and not sim.races.has(a.team):
		sim.races[a.team]=a.data.race

func move(sim,a: Dictionary,cell: int) -> void:
	if not sim.valid(cell):
		return
	var dest: int=sim.nearby(cell,a.data.flying,12,a.id)
	if dest<0:
		missed+=1
		return
	if a.carrier>=0:
		Cargo.detach(sim,a)
	sim.set_order(a,"idle")
	sim.mark(a,false)
	a.kin={}
	a.cell=dest
	a.prev=dest
	a.move=0
	a.travel_end=sim.tick
	sim.mark(a,true)
	Cargo.sync(sim,a)

func mutate(sim,op: int,id: int,dest: int,mode: int,team: int,amount: int) -> void:
	if id<0:
		id=remaps.get(id,-1)
	if id>=65536:
		var index := id-65536
		if index<sim.revealers.size():
			var marker: Array=sim.revealers[index]
			if op in [22,23,24,25]:
				marker[0]=-1
			elif op==39 and sim.valid(dest):
				marker[1]=dest
			elif op==48:
				marker[0]=team
		return
	if not sim.live(id):
		return
	var a: Dictionary=sim.actors[id]
	patrols.erase(id)
	match op:
		22,23,24,25:
			# C++ counted Kill in action order. Remove is silent, with no death.
			sim.remove_actor(a,-1,op in [24,25],false)
		39: move(sim,a,dest)
		42,43:
			if mode in [4,5,6]:
				var field := "disabled" if op==42 else "invulnerable"
				a[field]=not a[field] if mode==6 else (mode==5 if op==42 else mode==4)
		46,101,104:
			if a.carrier<0 and sim.valid(dest) and not a.data.building and a.data.speed>0:
				if op==46 and mode==1:
					patrols[id]=[a.cell,dest,0]
				sim.set_order(a,"move" if op==46 and mode==0 else "advance",dest)
				orders+=1
		48:
			if a.team!=team and not a.resource:
				if a.carrier>=0:
					if not Cargo.release(sim,sim.actors[a.carrier],a):
						missed+=1
						return
				for passenger in a.passengers:
					var b: Dictionary=sim.actors[passenger]
					b.team=team
					b.data=sim.type_for(team,b.type)
				sim.set_order(a,"idle")
				sim.selected.erase(id)
				a.team=team
				a.data=sim.type_for(team,a.type)
				a.queue.clear()
				a.research={}
				enroll(sim,a)
				transfers+=1
		49: a.hp=maxi(256,a.data.hp*256*clampi(amount,0,100)/100)
		50:
			a.energy=a.data.get("energy_max",0)*clampi(amount,0,100)/100
			a.energy_fraction=0
		51: a.shield=a.data.shield*256*clampi(amount,0,100)/100
		52: a.stock=clampi(amount,0,1000000)
		53:
			if sim.powers!=null:
				sim.Powers.add_hangar(sim,a,amount)
			else:
				missed+=1

func produce(sim,p: int,k: int,shortage: int) -> void:
	if p==sim.player or p in sim.passive or k not in sim.types:
		return
	var base := {}
	for a in sim.actors:
		if a.hp<=0 or a.team!=p:
			continue
		if a.data.depot and not a.left:
			base=a
		for job in a.queue:
			if job.kind==k:
				shortage-=1
	if shortage<=0:
		return
	if k in Rules.GAS and not base.is_empty():
		sim.cpu_gas(p,base)
	elif sim.types[k].building and not Rules.MORPH.values().any(func(ids): return k in ids):
		if not base.is_empty() and sim.cpu_site(p,base,k):
			production+=1
	elif sim.produce(p,k):
		production+=1

func dispatch(sim) -> void:
	remaps.clear()
	var previous: String=sim.last_error
	var dirty := false
	for p in 8:
		sim.credits[p]=state[ORE+p]
		sim.gas[p]=state[GAS+p]
		for q in 8:
			sim.relations[p*8+q]=bool(state[ALLY+p]&(1<<q))
		sim.shared_vision[p]=state[VISION+p]
	for i in state[OUT]:
		var e := EVENT+6*i
		var op := state[e]
		var who := state[e+1]
		var x := state[e+2]
		var y := state[e+3]
		var z := state[e+4]
		var w := state[e+5]
		match op:
			8:
				if audio.has(x):
					if y and not transmission.is_empty() and transmission.at==sim.tick:
						transmission.audio=x
					if cues.size()<48:
						# Carry the speaker even if a short wait expires
						# before the renderer drains the audio queue.
						cues.append([x,y,transmission if y else {}])
					played+=1
			7:
				# The speaker is a CHK unit type, independent of actors on the map.
				# Some transmissions deliberately have voice and no subtitle.
				transmission=caption(read_text(x))
				transmission.merge({"unit":w,"at":sim.tick,"until":sim.tick+maxi(1,y),"audio":0})
			9:
				var msg := read_text(x)
				if msg!="":
					if notices.size()>=3:
						notices.pop_front()
					notices.append({"text":msg,"until":sim.tick+168})
			10: focus=x
			12: sim.briefing=read_text(x)
			28:
				sim.last_ping=x
				sim.ping_tick=sim.tick
			41: next_scenario=read_text(x).left(80)
			44:
				create(sim,who,x,y,z,w)
				dirty=true
			100: produce(sim,who,x,y)
			102:
				if who!=sim.player:
					sim.passive[who]=3
			108:
				var uid: int=remaps.get(who,who)
				if sim.live(uid) and sim.valid(x):
					var guard: Dictionary=sim.actors[uid]
					var dest: int=sim.nearby(x,guard.data.flying,4,uid)
					if dest>=0 and guard.carrier<0 and not guard.left:
						sim.set_order(guard,"advance",dest)
						guards+=1
			109:
				var uid: int=remaps.get(who,who)
				if sim.live(uid) and sim.actors[uid].type==108:
					sim.actors[uid].warhead=true
					missiles+=1
			110: start_strike(sim,remaps.get(who,who),x,remaps.get(y,y))
			105:
				if sim.research(who,Book.FIRST+x):
					labs_started+=1
			103,106:
				if Cargo.order(sim,remaps.get(who,who),remaps.get(x,x)):
					boarding+=1
			107:
				if Cargo.unload(sim,remaps.get(who,who)):
					unloads+=1
			_:
				mutate(sim,op,who,x,y,z,w)
				dirty=true
	if dirty:
		for i in range(sim.revealers.size()-1,-1,-1):
			if sim.revealers[i][0]<0:
				sim.revealers.remove_at(i)
		if not temporary.is_empty():
			for a in sim.actors:
				if a.team==sim.player and a.hp>0 and a.id not in temporary and a.type<191:
					for id in temporary:
						if sim.live(id):
							sim.remove_actor(sim.actors[id],-1,true,false)
					temporary.clear()
					sim.generated_start=false
					break
		sim.recount()
	for p in sim.participants:
		if sim.enemy(p,sim.player):
			sim.cpu[p]=true
		else:
			sim.cpu.erase(p)
	sim.last_error=previous

func run(sim) -> void:
	if sim.tick<next_tick or sim.winner>=0:
		return
	if not snapshot(sim):
		sim.start_error="Campaign actor budget exceeded."
		return
	state=ClassDB.class_call_static(Combat.CLASS,&"campaign",state)
	if state[OVERFLOW]:
		sim.start_error="Campaign execution limit reached."
		sim.note=sim.start_error
		next_tick=2147483647
		return
	scripted=state[SCRIPTED]!=0
	frozen=state[PAUSED]!=0
	dispatch(sim)
	if not frozen and not strikes.is_empty():
		update_strikes(sim)
	if not transmission.is_empty() and sim.tick>=transmission.until:
		transmission={}
	for i in range(notices.size()-1,-1,-1):
		if notices[i].until<=sim.tick:
			notices.remove_at(i)
	for id in patrols.keys():
		if not sim.live(id) or sim.actors[id].hidden or sim.actors[id].order not in ["advance","idle"]:
			patrols.erase(id)
		elif sim.actors[id].order=="idle":
			var route: Array=patrols[id]
			sim.set_order(sim.actors[id],"advance",route[route[2]])
			route[2]^=1
	if state[RESULT]:
		sim.winner=sim.player if state[RESULT]==1 else (sim.player+1)%8
	# Batch AI work in four-tick slices, but wake a waiting trigger on its exact frame.
	next_tick=mini(sim.tick+4,state[NEXT])
	for j in range(FIXED,FIXED+16*state[NTRIG],2):
		if state[j]>0 and state[j+1]>sim.tick:
			next_tick=mini(next_tick,state[j+1])

func controls(team: int) -> bool:
	return bool(state[AI_TEAMS]&(1<<team))

func stats() -> Dictionary:
	return {"fired":state[FIRED],"scripts":state[AI_STARTED],"instructions":state[AI_STEPS],
		"script_errors":state[AI_FAILED],"attacks":state[AI_ORDERS],"defenders":state[RESPONSES],"orders":orders,
		"guards":guards,"missiles":missiles,"sounds":played,"boards":int(state[BOARD_OP]!=0),
		"research":labs_started,"boarding":boarding,"embarked":embarked,"garrisoned":garrisoned,"unloads":unloads,
		"spawns":spawned,"transfers":transfers,"production":production,"result":state[RESULT],
		"scripted":scripted,"skipped":state[SKIPPED],"missed":missed,"timer":state[TIMER]/24}

# Map titles are editable. Resolve campaign filenames against the disc entries
# included in this build, never against arbitrary files or multiplayer titles.
const SCENARIOS := {
	"SC-C0049":"protoss01", "SC-C0059":"protoss02", "SC-C0074":"protoss03", "SC-C0081":"protoss04",
	"SC-C0103":"protoss05", "SC-C0117":"protoss06", "SC-C0136":"protoss07", "SC-C0153":"protoss08",
	"SC-C0169":"protoss09", "SC-C0176":"protoss10", "SC-C0187":"tutorial", "SC-C0194":"terran01",
	"SC-C0203":"terran02", "SC-C0225":"terran03", "SC-C0242":"terran04", "SC-C0260":"terran05",
	"SC-C0278":"terran06", "SC-C0303":"terran07", "SC-C0323":"terran08", "SC-C0340":"terran09",
	"SC-C0356":"terran10", "SC-C0371":"terran11", "SC-C0394":"terran12", "SC-C0409":"tutorial",
	"SC-C0430":"tutorial", "SC-C0431":"zerg01", "SC-C0449":"zerg02", "SC-C0458":"zerg03",
	"SC-C0469":"zerg04", "SC-C0487":"zerg05", "SC-C0510":"zerg06", "SC-C0526":"zerg07",
	"SC-C0533":"zerg08", "SC-C0545":"zerg09", "SC-C0554":"zerg10",
	"BW-C0030":"protoss01", "BW-C0059":"protoss02", "BW-C0078":"protoss03", "BW-C0102":"protoss04",
	"BW-C0124":"protoss05", "BW-C0136":"protoss06", "BW-C0150":"protoss07", "BW-C0176":"protoss08",
	"BW-C0192":"terran01", "BW-C0207":"terran02", "BW-C0237":"terran03", "BW-C0260":"terran04",
	"BW-C0269":"terran05a", "BW-C0301":"terran05b", "BW-C0328":"terran06", "BW-C0349":"terran07",
	"BW-C0439":"terran08", "BW-C0463":"bonus", "BW-C0503":"zerg01", "BW-C0531":"zerg02",
	"BW-C0568":"zerg03", "BW-C0593":"zerg04a", "BW-C0603":"zerg04b", "BW-C0613":"zerg04c",
	"BW-C0623":"zerg04d", "BW-C0633":"zerg04e", "BW-C0643":"zerg04f", "BW-C0653":"zerg05",
	"BW-C0695":"zerg06", "BW-C0704":"zerg07", "BW-C0720":"zerg08", "BW-C0747":"zerg09",
	"BW-C0769":"zerg10",
}

static func entry(row: Dictionary) -> String:
	return row.get("entry",row.get("id",""))

static func edition(row: Dictionary) -> String:
	var id := entry(row)
	if id!="":
		return id.left(2) if SCENARIOS.has(id) else ""
	# Older full-catalog packs stored only a group and a display name.
	match int(row.get("group",-1)):
		0: return "SC"
		2: return "BW"
	return ""

static func first_mission(maps: Array,disc: String) -> int:
	var starts := ["SC-C0409","SC-C0194"] if disc=="SC" else ["BW-C0030"] if disc=="BW" else []
	for id in starts:
		for i in maps.size():
			if entry(maps[i])==id:
				return i
	return -1

func follow_up(maps: Array,current: int) -> int:
	return scenario_index(maps,current,next_scenario)

func tutorial_target(maps: Array,current: int) -> int:
	if not can_skip_tutorial or current<0 or current>=maps.size() or edition(maps[current])!="SC":
		return -1
	return scenario_index(maps,current,"terran01.scm")

static func scenario_index(maps: Array,current: int,filename: String) -> int:
	if current<0 or current>=maps.size():
		return -1
	var disc := edition(maps[current])
	var leaf := filename.to_lower()
	var name := leaf.get_basename()
	if disc=="" or leaf.get_extension() not in ["scm","scx"] or not name.is_valid_identifier():
		return -1
	var match_id := -1
	for i in maps.size():
		if edition(maps[i])!=disc:
			continue
		var id := entry(maps[i])
		var scenario: String=SCENARIOS[id] if id!="" else maps[i].name.get_slice(" / ",0).strip_edges().to_lower()
		if scenario!=name:
			continue
		if match_id!=-1 or i==current:
			return -1
		match_id=i
	return match_id
