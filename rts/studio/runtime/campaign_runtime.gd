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
	EVENT=11672, RESPONSES=26960, PROGRESS=27801, FIXED=28649, MAX_NEW=512, ACTOR=6 }

var state := PackedInt32Array()
var actors_at := 0
var next_tick := 0
var strings := PackedByteArray()
var properties := PackedByteArray()
var notices := []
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
	state[RACE]=sim.races.get(sim.player,1)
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
		if a.hp<=0 or a.type>=228 or a.id in temporary:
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

func apply_properties(a: Dictionary,slot: int) -> void:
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
	apply_properties(a,slot)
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
		53: missed+=1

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
			7,9:
				var msg := read_text(x)
				if msg!="":
					if notices.size()>=3:
						notices.pop_front()
					notices.append({"text":msg,"until":sim.tick+clampi(y if op==7 else 168,72,720)})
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
		"research":labs_started,"boarding":boarding,"embarked":embarked,"garrisoned":garrisoned,"unloads":unloads,
		"spawns":spawned,"transfers":transfers,"production":production,"result":state[RESULT],
		"scripted":scripted,"skipped":state[SKIPPED],"missed":missed,"timer":state[TIMER]/24}

# Set Next Scenario is a name in a private catalog, never a filesystem path.
# Preserve other editions, custom campaign routes and ambiguous matches.
func follow_up(maps: Array,current: int) -> int:
	if current<0 or current>=maps.size() or maps[current].get("group",-1) not in [0,2]:
		return -1
	var leaf := next_scenario.to_lower()
	if leaf.get_extension() not in ["scm","scx"] or not leaf.get_basename().is_valid_identifier():
		return -1
	var name := leaf.get_basename()
	var match_id := -1
	for i in maps.size():
		if maps[i].group!=maps[current].group:
			continue
		var label: String=maps[i].name
		if label.get_slice(" / ",0).strip_edges().to_lower()!=name:
			continue
		if match_id!=-1 or i==current:
			return -1
		match_id=i
	return match_id
