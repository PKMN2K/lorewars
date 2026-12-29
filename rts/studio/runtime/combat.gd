# SPDX-License-Identifier: MIT
# Only the editor's own pinned x64 extension is executable. Game data supplies
# integer fields and timing tracks, never library paths or native instructions.
extends RefCounted

const Hashes := preload("res://runtime/native/hashes.gd")
const CLASS := &"LoreWarsCombat"
const ONE := 256
const TILE := 32*ONE
enum { WINDUP, TRAVEL, IMPACT, HIT, DONE }
enum { PHASE, TICKS, X, Y, GOAL_X, GOAL_Y, SPEED, LIFE, BOUNCES, MODE,
	LIMIT, ACCELERATION, FORWARD, UP, RANGE, DELAY, AIM_X, AIM_Y, ALIVE, READY }

static func load_runtime() -> bool:
	if ClassDB.class_exists(CLASS):
		return true
	if OS.get_name() not in ["Windows","Linux"] or Engine.get_architecture_name()!="x86_64":
		return false
	var windows := OS.get_name()=="Windows"
	var suffix := "dll" if windows else "so"
	var digest := Hashes.DLL if windows else Hashes.SO
	var source := "res://runtime/native/"+suffix+".bin"
	var name := "lw-combat-"+digest+"."+suffix
	var library := "user://"+name
	if not FileAccess.file_exists(library) or FileAccess.get_sha256(library)!=digest:
		if FileAccess.get_sha256(source)!=digest:
			return false
		var out := FileAccess.open(library,FileAccess.WRITE)
		if out==null:
			return false
		out.store_buffer(FileAccess.get_file_as_bytes(source))
		out.close()
		if FileAccess.get_sha256(library)!=digest:
			return false
	var config := ConfigFile.new()
	config.set_value("configuration","entry_symbol","lw_combat_init")
	config.set_value("configuration","compatibility_minimum","4.8")
	config.set_value("libraries",OS.get_name().to_lower()+".x86_64",name)
	var descriptor := "user://lw-combat-"+str(OS.get_process_id())+".gdextension"
	if config.save(descriptor)!=OK:
		return false
	var status := GDExtensionManager.load_extension(descriptor)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(descriptor))
	return status==GDExtensionManager.LOAD_STATUS_OK and ClassDB.class_exists(CLASS)

signal sound(id: int,at: Vector2i)

var bank
var cues := []
var shots := []
var impacts := []
var launched := 0
var hits := 0

func _init(animations) -> void:
	bank=animations

static func center(sim,actor: Dictionary) -> Vector2i:
	if sim.Motion.positioned(actor):
		return actor.kin.pos
	var box: Rect2i=sim.footprint(actor.type,actor.cell)
	var position := box.position*TILE+box.size*(TILE/2)
	if actor.move>0 and actor.travel>0 and actor.prev!=actor.cell:
		var delta: Vector2i=sim.point(actor.prev)-sim.point(actor.cell)
		position+=delta*(TILE*actor.move/actor.travel)
	return position

func queue_audio(track: Dictionary,at: Vector2i,tick: int,source:=-1) -> void:
	for cue in track.get("sounds",[]):
		if cues.size()>=256:
			break
		var options: Array=cue[1]
		var id := int(options[(tick+source+1)%options.size()])
		cues.append({"id":id,"at":at,"tick":tick+int(cue[0]),"source":source,"start":tick})

func schedule(sim,a: Dictionary,b: Dictionary,gun: Dictionary) -> void:
	var track: Dictionary=bank.attack_track(a.type,b.data.flying,a.repeat_shot)
	var events: Array=track.get("fire",[])
	var art: Dictionary=bank.projectile(gun.index)
	var moving: bool=gun.mode in [0,1,7,8,9]
	var state := "death" if moving else "idle"
	var ticks: Array=art.get("clips",{}).get(state,{}).get("damage",[])
	var delay := clampi(int(ticks[0]),0,255) if not ticks.is_empty() else 0
	var origin := center(sim,a)
	var aim := center(sim,b)
	queue_audio(track,origin,sim.tick,a.id)
	var power: int=sim.damage_of(a,gun)*ONE
	# Old projects have the DAT count but lack the script timing markers.
	var count: int=gun.count
	if events.is_empty():
		events=[[0,-1]]
		count=clampi(gun.hits,1,16)
	for ev in events:
		var forward: int=gun.forward if ev[1]<0 else int(ev[1])
		var wait := clampi(int(ev[0]),0,255)
		a.wait=maxi(a.wait,wait+1)
		for n in count:
			var values := PackedInt32Array([WINDUP,wait,origin.x,origin.y,aim.x,aim.y,0,gun.life,0,
				gun.mode,gun.speed,gun.accel,forward,gun.up,gun.range,delay,aim.x,aim.y,1,1])
			shots.append({"values":values,"source":a.id,"team":a.team,"target":b.id,
				"fired":sim.tick,"air":b.data.flying,"power":power,"gun":gun,"art":art,
				"state":state,"heading":bank.direction(a.facing),"previous":-1,"pierced":{}})

# Both the PC weapons and project abilities use fixed-point damage.
static func absorb(b: Dictionary,power: int,divisor: int) -> int:
	if b.status.has("stasis"):
		return 0
	if b.illusion:
		power*=2
	power+=b.spores.size()*ONE*divisor
	if b.matrix>0:
		var used := mini(b.matrix,power/divisor)
		b.matrix-=used
		power=0 if used==power/divisor else power-used*divisor
		if not b.matrix:
			b.status.erase("matrix")
	return power

static func apply_damage(sim,b: Dictionary,power: int,kind: int,divisor: int,team:=-1) -> void:
	if b.hp<=0 or b.invulnerable or power<=0:
		return
	power=absorb(b,power,divisor)
	if power<=0:
		return
	var result: PackedInt32Array=ClassDB.class_call_static(CLASS,&"shield_damage",
		PackedInt32Array([b.hp,b.shield,sim.armor_of(b),b.data.size,kind,power,divisor,b.data.get("plating",0)]))
	b.hp=result[0]
	b.shield=result[1]
	if b.hp<=0:
		sim.remove_actor(b,team)

func splash(sim,shot: Dictionary,at: Vector2i,line:=false) -> void:
	var gun: Dictionary=shot.gun
	var rings: Array=gun.radii
	for c in sim.actors:
		if c.id==shot.source or c.hp<=0 or c.hidden or c.invulnerable or c.team>=8 or c.data.flying!=shot.air:
			continue
		if gun.effect!=2 and not sim.enemy(shot.team,c.team):
			continue
		if line and shot.pierced.has(c.id):
			continue
		var delta := (center(sim,c)-at).abs()
		# Measure to the near edge of the footprint, not the moving target's cell.
		var half := Vector2i(c.data.w,c.data.h)*(TILE/2)
		var gap := (delta-half).max(Vector2i.ZERO)
		var scale: PackedInt32Array=ClassDB.class_call_static(CLASS,&"splash",
			PackedInt32Array([0,gap.x,gap.y,rings[0]*ONE,rings[1]*ONE,rings[2]*ONE]))
		if scale[0]>0:
			if line:
				shot.pierced[c.id]=true
			apply_damage(sim,c,shot.power,gun.kind,scale[0],shot.team)
			hits+=1

func rebound(sim,shot: Dictionary,at: Vector2i) -> bool:
	var v: PackedInt32Array=shot.values
	if v[BOUNCES]>=2:
		return false
	var best := -1
	var distance := 96*96+1
	for c in sim.actors:
		if c.id==shot.target or c.id==shot.previous or c.hp<=0 or c.hidden or c.invulnerable:
			continue
		if not sim.enemy(shot.team,c.team) or not sim.detected(shot.team,c):
			continue
		var delta := (center(sim,c)-at)/ONE
		var d := delta.length_squared()
		if d<distance:
			best=c.id
			distance=d
	if best<0:
		return false
	shot.previous=shot.target
	shot.target=best
	v[BOUNCES]+=1
	v[PHASE]=TRAVEL
	v[TICKS]=0
	shot.values=v
	return true

func impact(sim,shot: Dictionary,at: Vector2i) -> bool:
	var gun: Dictionary=shot.gun
	var v: PackedInt32Array=shot.values
	if gun.mode==9:
		splash(sim,shot,at,true)
	elif gun.effect in [2,3,24] and gun.radii[2]>0:
		splash(sim,shot,at)
	elif sim.live(shot.target):
		var b: Dictionary=sim.actors[shot.target]
		if not b.hidden and not b.invulnerable and (sim.powers==null or not sim.powers.misses(sim,b,gun)):
			apply_damage(sim,b,shot.power,gun.kind,[1,3,9][v[BOUNCES]],shot.team)
			if sim.powers!=null and gun.index==104 and not b.status.has("stasis"):
				sim.powers.corrosion(sim,shot.team,b.cell)
			hits+=1
	return gun.mode==7 and rebound(sim,shot,at)

func step(sim) -> void:
	for i in range(impacts.size()-1,-1,-1):
		if impacts[i].end<=sim.tick:
			impacts.remove_at(i)
	var active := []
	for shot in shots:
		var v: PackedInt32Array=shot.values
		var phase := v[PHASE]
		var old := Vector2i(v[X],v[Y])
		var a: Dictionary=sim.actors[shot.source]
		var b: Dictionary=sim.actors[shot.target]
		var aim := center(sim,b)
		v[AIM_X]=aim.x
		v[AIM_Y]=aim.y
		v[ALIVE]=int(b.hp>0 and not b.hidden)
		v[READY]=int(a.hp>0 and a.fired==shot.fired and a.travel_end<=shot.fired and not a.disabled and not sim.Powers.blocked(a) and (sim.powers==null or not sim.powers.under(sim,a,sim.Powers.WEB)))
		v=ClassDB.class_call_static(CLASS,&"advance",v)
		shot.values=v
		if v[PHASE]==DONE:
			continue
		if phase==WINDUP and v[PHASE]!=WINDUP:
			launched+=1
			if v[PHASE]==TRAVEL and not shot.art.is_empty():
				queue_audio(shot.art.clips.idle,Vector2i(v[X],v[Y]),sim.tick)
			if a.type in [13,47,50,85]:
				sim.remove_actor(a)
		var at := Vector2i(v[X],v[Y])
		if phase==TRAVEL and old!=at:
			shot.heading=bank.direction(at-old)
		if v[PHASE]==TRAVEL and v[MODE]==9:
			splash(sim,shot,at,true)
		if v[PHASE] in [IMPACT,HIT] and phase!=IMPACT:
			var duration: int=bank.projectile_length(shot.art,shot.state)
			if duration>0:
				queue_audio(shot.art.clips[shot.state],at,sim.tick)
				impacts.append({"art":shot.art,"state":shot.state,"at":at,"heading":shot.heading,
					"start":sim.tick,"end":sim.tick+duration})
		if v[PHASE]!=HIT or impact(sim,shot,at):
			active.append(shot)
	shots=active
	for i in range(cues.size()-1,-1,-1):
		var cue: Dictionary=cues[i]
		if sim.tick<cue.tick:
			continue
		cues.remove_at(i)
		if cue.source>=0:
			var actor: Dictionary=sim.actors[cue.source]
			if actor.fired!=cue.start or actor.travel_end>cue.start or actor.disabled or actor.hp<=0:
				continue
		sound.emit(cue.id,cue.at)

# Match the compact opening-state layout in combat/opening.h. A single call
# handles all players and switches in CHK order for a campaign's initial pass.
static func opening(sim,sections: Dictionary) -> String:
	var records: PackedByteArray=sections.get("opening_records",PackedByteArray())
	var owners: PackedByteArray=sections.get("OWNR",PackedByteArray())
	var forces: PackedByteArray=sections.get("FORC",PackedByteArray())
	if records.is_empty() or records.size()%2400 or records.size()>512*2400 or owners.size()!=12:
		return ""
	var values := PackedInt32Array()
	values.resize(48+8*232)
	for i in 8:
		values[i]=owners[i]
		values[8+i]=forces[i] if forces.size()>=8 else -1
		values[16+i]=sim.credits[i]
		values[24+i]=sim.gas[i]
	for actor in sim.actors:
		if actor.team>=8 or actor.hp<=0 or actor.left or actor.type>=228:
			continue
		var index: int=48+232*actor.team
		values[index+actor.type]+=1
		values[index+229]+=1
		values[index+(231 if actor.data.building else 230)]+=1
	values.append_array(records.to_int32_array())
	var out: PackedInt32Array=ClassDB.class_call_static(CLASS,&"opening",values)
	for i in 8:
		sim.credits[i]=out[16+i]
		sim.gas[i]=out[24+i]
		for j in 8:
			var relation := (out[40+i]>>(2*j))&3
			if relation:
				sim.relations[i*8+j]=relation>=2
	var id := out[32+sim.player]
	var strings: PackedByteArray=sections.get("STR ",PackedByteArray())
	if id<=0 or strings.size()<2+id*2 or id>strings.decode_u16(0):
		return ""
	var start := strings.decode_u16(id*2)
	if start<2+strings.decode_u16(0)*2 or start>=strings.size():
		return ""
	var text := ""
	for i in range(start,mini(strings.size(),start+512)):
		var c := strings[i]
		if c==0:
			break
		if c==10 or c>=32:
			text+=String.chr(c)
	return text.strip_edges()
