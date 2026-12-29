# SPDX-License-Identifier: MIT
extends RefCounted

# Presentation events have no effect on orders, collision or damage timing.
signal effect(object_id: int,state: String,at: int,facing: Vector2i)

const Powers := preload("res://runtime/pc_powers.gd")
var powers: Powers
const Motion := preload("res://runtime/pc_motion.gd")
var motion: Motion
const Rules := preload("res://runtime/rules.gd")
const Model := preload("res://model.gd")
const HZ := 24
const NEUTRAL := 11
const MAX_GROUP := 18
const DIR := [Vector2i.RIGHT,Vector2i.DOWN,Vector2i.LEFT,Vector2i.UP]
var width: int
var height: int
var tiles := PackedInt32Array()
var blocked := PackedByteArray()
var unbuildable := PackedByteArray()
var ground := PackedInt32Array()
var sky := PackedInt32Array()
var seen := PackedByteArray()
var vision := PackedByteArray()
var revealers := []
var detectors := PackedByteArray()
var actors := []
var selected := []
var groups := {}
var types := {}
var team_types := {}
var native: Object
var tick := 0
var winner := -1
var player := 0
var races := {}
var sides := {}
var relations := {}
var shared_vision := {}
const CampaignRuntime := preload("res://runtime/campaign_runtime.gd")
var campaign_runtime: CampaignRuntime
var passive := {}
var participants := {}
var cpu := {}
const Harvest := preload("res://harvest_defs.gd")
var deposits := {}
var deposit_defaults := Harvest.DEFAULT
var credits := PackedInt32Array()
var gas := PackedInt32Array()
var used := PackedInt32Array()
var capacity := PackedInt32Array()
var label := ""
var note := ""
var sandbox := false
var start := 0
var ignored := 0
var last_error := ""
var allowed := PackedByteArray()
var sites := {}
var nav_revision := 0

func point(at: int) -> Vector2i:
	return Vector2i(at%width,at/width)

func cell(p: Vector2i) -> int:
	if p.x<0 or p.y<0 or p.x>=width or p.y>=height:
		return -1
	return p.y*width+p.x

func valid(at: int) -> bool:
	return at>=0 and at<width*height

func live(id: int) -> bool:
	return id>=0 and id<actors.size() and actors[id].hp>0

func allied(a: int,b: int) -> bool:
	if a>=0 and b>=0 and a<8 and b<8 and relations.has(a*8+b):
		return relations[a*8+b]
	return a==b or (sides.has(a) and sides[a]==sides.get(b,-1))

func enemy(a: int,b: int) -> bool:
	return a<8 and b<8 and not passive.has(a) and not passive.has(b) and not allied(a,b)

func init_grid(w: int,h: int,ids,art=null,generated:=false) -> void:
	width=w
	height=h
	tiles=PackedInt32Array(ids)
	if ClassDB.class_exists("RTSScenario"):
		native=ClassDB.instantiate("RTSScenario")
	for arr in [credits,gas,used,capacity]:
		arr.resize(12)
	credits.fill(90 if sandbox else 50)
	for array in [blocked,unbuildable,ground,sky,seen,vision,detectors]:
		array.resize(w*h)
	ground.fill(-1)
	sky.fill(-1)
	motion=Motion.new(w*h) if art!=null and art.tile_pixels==32 and art.native!=null else null
	var lookup := {}
	for i in tiles.size():
		var id: int=tiles[i]
		if art==null:
			if sandbox or generated:
				blocked[i]=int(id in [1,2])
				unbuildable[i]=int(id in [1,2,3,4,5])
			continue
		if not lookup.has(id):
			var table: PackedByteArray=art.play.table
			var vf: PackedByteArray=art.play.flags
			var mega := table.decode_u16(id*2) if id>=0 and id*2+2<=table.size() else -1
			var count := 0
			var mask := 0
			var build := false
			if mega>=0 and mega*32+32<=vf.size():
				for k in 16:
					var walkable := vf[mega*32+2*k]&1
					count+=walkable
					mask|=walkable<<k
				build=count==16 and (art.play.groups[id/16]&128)==0
			lookup[id]=Vector3i(int(count==0 if motion!=null else count<8),int(not build),mask)
		blocked[i]=lookup[id].x
		unbuildable[i]=lookup[id].y
		if motion!=null:
			motion.paths.masks[i]=lookup[id].z

func footprint(kind: int,at: int) -> Rect2i:
	var d: Dictionary=types[kind]
	var dims := Vector2i(d.w,d.h)
	return Rect2i(point(at)-dims/2,dims)

func cells(rect: Rect2i) -> PackedInt32Array:
	var result := PackedInt32Array()
	for y in range(maxi(0,rect.position.y),mini(height,rect.end.y)):
		for x in range(maxi(0,rect.position.x),mini(width,rect.end.x)):
			result.append(x+y*width)
	return result

func mark(a: Dictionary,add: bool) -> void:
	if motion!=null and Motion.Crowd.mobile(a.data):
		motion.crowd.mark(self,a,add)
		return
	if a.lifted:
		if add or sky[a.cell]==a.id:
			sky[a.cell]=a.id if add else -1
		return
	var plane := sky if a.data.flying else ground
	for i in cells(footprint(a.type,a.cell)):
		if add:
			plane[i]=a.id
		elif plane[i]==a.id:
			plane[i]=-1
	if a.data.building:
		nav_revision+=1

func free_cell(p: Vector2i,flying:=false,except:=-1) -> bool:
	var i := cell(p)
	if i<0:
		return false
	if motion!=null and live(except):
		var t: Dictionary=actors[except].data
		if Motion.Crowd.mobile(t) and t.flying==flying:
			return motion.crowd.fits(self,t,Motion.center(self,i),except)
	var resident := sky[i] if flying else ground[i]
	return (resident<0 or resident==except) and (flying or (not blocked[i] and not sites.has(i)))

func nearby(at: int,flying:=false,radius:=6,except:=-1) -> int:
	var p := point(at)
	for n in range(radius+1):
		for dy in range(-n,n+1):
			for dx in range(-n,n+1):
				if absi(dx)!=n and absi(dy)!=n:
					continue
				var q := p+Vector2i(dx,dy)
				if free_cell(q,flying,except):
					return cell(q)
	return -1

func type_for(team: int,kind: int) -> Dictionary:
	return team_types.get(team,{}).get(kind,types[kind])

func spawn(kind: int,team: int,at: int,amount:=-1,placement:=-Vector2i.ONE) -> int:
	if not valid(at) or team<0 or team>=12 or not types.has(kind):
		return -1
	var t := type_for(team,kind)
	var initial := -Vector2i.ONE
	if motion!=null and Motion.Crowd.mobile(t):
		initial=motion.crowd.spot(self,t,placement if placement.x>=0 else Motion.center(self,at),-1,{},[],24)
		if initial.x<0:
			return -1
		at=cell(initial/Motion.TILE)
	elif not t.building:
		at=nearby(at,t.flying)
		if at<0:
			return -1
	var id := actors.size()
	var resource := kind in Rules.MINERALS or kind==Rules.GEYSER or deposits.has(kind)
	if resource:
		team=NEUTRAL
	if amount<0:
		if deposits.has(kind):
			amount=deposits[kind].stock
		elif kind in Rules.MINERALS:
			amount=deposit_defaults.ore
		elif kind==Rules.GEYSER or kind in Rules.GAS or t.get("refinery",false):
			amount=deposit_defaults.gas
		else:
			amount=0
	var a := {"id":id,"type":kind,"team":team,"cell":at,"data":t,"hp":t.hp*256,"shield":t.shield*256,
		"resource":resource,"stock":amount,"miner":-1,"cargo":0,"cargo_id":0,"is_gas":false,"mine":-1,
		"order":"idle","goal":-1,"goal_pos":-Vector2i.ONE,"depart":0,"patrol_pos":-Vector2i.ONE,"target":-1,"orders":[],"path":PackedInt32Array(),"dest":-1,
		"path_version":-1,"move":0,"travel":0,"prev":at,"wait":0,"progress":0,"aim":-1,"flash":0,
		"energy":t.get("energy_start",0),"energy_fraction":0,"cooldowns":{},"buffs":{},
		"born":tick,"travel_start":tick,"travel_end":-100000,"cast_tick":-100000,
		"air_shot":false,"repeat_shot":false,"body_facing":Vector2i.RIGHT if team==0 else Vector2i.LEFT,
		"facing":Vector2i.RIGHT if team==0 else Vector2i.LEFT,"fired":-100000,"weapon_fx":-1,
		"queue":[],"research":{},"rally":-1,"parent":-1,"larva_tick":0,"builder":-1,"left":0,"morph":-1,
		"disabled":false,"invulnerable":t.invulnerable,"cloak":t.cloak,
		"status":{},"matrix":0,"spores":[],"parasites":0,"radiator":-1,"aura":false,
		"storm_until":0,"healed_at":-1,"next_spell":0,"illusion":false,"expires":-1,
		"kin":{},"pc_cast":-1,"patrol_anchor":-1,"home":-1,"ammo":3 if kind in [2,19] else 0,"wing":[],"docked_hp":[],
		"lifted":false,"detached":false,"tunnel":-1,"warhead":false,"carrier":-1,"passengers":[],"occupied":0,"stim_until":0,"burrowed":false,
		"hidden":false,"repair_m":0,"repair_g":0,"stuck":0}
	if initial.x>=0 and initial!=Motion.center(self,at):
		Motion.place(a,initial)
	actors.append(a)
	mark(a,true)
	return id

func visible(a: Dictionary) -> bool:
	return a.hp>0 and revealed(a)

func revealed(a: Dictionary) -> bool:
	if a.hidden:
		return false
	if allied(player,a.team):
		return true
	if a.resource:
		return seen[a.cell]!=0
	return vision[a.cell]!=0 and (not Powers.concealed(a) or detectors[a.cell]!=0)

func occupants(at: int,aim:=-Vector2i.ONE) -> Array:
	if not valid(at):
		return []
	if motion!=null:
		return motion.crowd.occupants(self,at,aim)
	return [sky[at],ground[at]]

func who(at: int,check_vision:=true,aim:=-Vector2i.ONE) -> int:
	for id in occupants(at,aim):
		if live(id) and (not check_vision or visible(actors[id])):
			return id
	return -1

func distance(at: int,b: Dictionary) -> int:
	var rect := footprint(b.type,b.cell)
	var p := point(at)
	var d := (p-p.clamp(rect.position,rect.end-Vector2i.ONE)).abs()
	return maxi(d.x,d.y)

func gap(a: Dictionary,b: Dictionary) -> float:
	if motion!=null and a.data.has("extent_before") and b.data.has("extent_before"):
		var delta := Motion.separation(Motion.position(self,a),a.data,Motion.position(self,b),b.data)
		return Vector2(delta).length()/Motion.FP
	# Project-defined objects and cartridge units use their CHK footprints.
	var r := footprint(a.type,a.cell)
	var s := footprint(b.type,b.cell)
	var sep := (s.position-r.end).max(r.position-s.end).max(Vector2i.ZERO)
	if motion!=null and sep!=Vector2i.ZERO and (Motion.positioned(a) or Motion.positioned(b)):
		var shift := Vector2i.ZERO
		if Motion.positioned(b):
			shift+=b.kin.pos-Motion.center(self,b.cell)
		if Motion.positioned(a):
			shift-=a.kin.pos-Motion.center(self,a.cell)
		var precise := ((s.position-r.end)*Motion.TILE+shift).max((r.position-s.end)*Motion.TILE-shift).max(Vector2i.ZERO)
		return roundi(Vector2(precise).length()/Motion.FP)+1
	return roundi(Vector2(sep).length()*32.0)+1

func shares_sight(team: int) -> bool:
	return allied(player,team) or (team>=0 and team<8 and bool(shared_vision.get(player,0)&(1<<team)))

func reveal() -> void:
	vision.fill(0)
	detectors.fill(0)
	if powers!=null:
		powers.update_fields(self)
		powers.scan_vision(self)
	for entry in revealers:
		if shares_sight(entry[0]):
			for i in cells(Rect2i(point(entry[1])-Vector2i(5,5),Vector2i(11,11))):
				if point(i).distance_squared_to(point(entry[1]))<=25:
					vision[i]=1
					seen[i]=1
	for a in actors:
		if a.hp<=0 or a.hidden or (not shares_sight(a.team) and not (a.parasites&(1<<player))):
			continue
		var center := point(a.cell)
		var r: int=1 if a.status.has("blind") else 3 if a.left>0 else a.data.sight
		var detect: bool=a.data.detector and not a.disabled and not a.left and not a.illusion and not a.status.has("blind") and not Powers.blocked(a)
		for y in range(maxi(0,center.y-r),mini(height,center.y+r+1)):
			var dx := floori(sqrt(r*r-(y-center.y)*(y-center.y)))
			for x in range(maxi(0,center.x-dx),mini(width,center.x+dx+1)):
				var i := y*width+x
				vision[i]=1
				seen[i]=1
				if detect:
					detectors[i]=1

func select_box(box: Rect2i,only_type:=-1,append:=false,area:=Rect2i()) -> void:
	if not append:
		selected.clear()
	var building := -1
	for a in actors:
		if a.team!=player or a.home>=0 or (powers!=null and a.type==13) or not visible(a):
			continue
		if motion!=null and area.has_area() and Motion.Crowd.mobile(a.data):
			if not area.intersects(Motion.Crowd.bounds(a.data,Motion.position(self,a))):
				continue
		elif not box.intersects(footprint(a.type,a.cell)):
			continue
		if only_type>=0 and a.type!=only_type:
			continue
		if a.data.building:
			if building<0:
				building=a.id
		elif selected.size()<MAX_GROUP and a.id not in selected:
			selected.append(a.id)
	if selected.is_empty() and building>=0:
		selected.append(building)

func control_group(number: int,save: bool) -> void:
	if save:
		groups[number]=selected.slice(0,MAX_GROUP)
	else:
		selected.clear()
		for id in groups.get(number,[]):
			if live(id) and actors[id].team==player and not actors[id].hidden:
				selected.append(id)

func route(mask: PackedByteArray,origin: int,goal: int) -> PackedInt32Array:
	if native!=null:
		return native.find_route(mask,width,origin,goal)
	var parents := {origin:-1}
	var fifo := PackedInt32Array([origin])
	var pos := 0
	while pos<fifo.size() and not parents.has(goal):
		var i := fifo[pos]
		pos+=1
		for offset in [Vector2i.UP,Vector2i.RIGHT,Vector2i.DOWN,Vector2i.LEFT]:
			var n := cell(point(i)+offset)
			if n>=0 and not mask[n] and not parents.has(n):
				parents[n]=i
				fifo.append(n)
	var path := PackedInt32Array()
	if parents.has(goal):
		while goal!=-1:
			path.append(goal)
			goal=parents[goal]
		path.reverse()
	return path

func path_to(a: Dictionary,at: int,avoid_units: bool) -> PackedInt32Array:
	var mask := blocked.duplicate()
	for b in actors:
		if b.hp>0 and not b.data.flying and (b.data.building or avoid_units):
			if b.data.building:
				for i in cells(footprint(b.type,b.cell)):
					mask[i]=1
			else:
				mask[b.cell]=1
	for i in sites:
		mask[i]=1
	mask[a.cell]=0
	return route(mask,a.cell,at)

func bonus(a: Dictionary,op: int) -> int:
	var total := 0
	for key in a.buffs:
		var effect_data: Dictionary=a.buffs[key]
		if effect_data.op==op:
			total+=effect_data.amount
	return total

func speed_of(a: Dictionary) -> int:
	var speed: int=(a.data.speed*3+1)/2 if a.stim_until>tick else a.data.speed
	if a.status.has("ensnared"):
		speed=maxi(1,speed/2)
	return clampi(speed+bonus(a,5)-bonus(a,7),1,32) if a.data.speed else 0

func armor_of(a: Dictionary) -> int:
	return clampi(a.data.armor+bonus(a,4)-bonus(a,8),0,255)

func damage_of(a: Dictionary,gun: Dictionary) -> int:
	return mini(65535,gun.damage+bonus(a,6))

func walk(a: Dictionary,goal: int) -> bool:
	if a.burrowed or not valid(goal) or not a.data.speed or a.move>0:
		return false
	if motion!=null and a.data.has("pace"):
		return motion.walk(self,a,goal)
	if goal==a.cell:
		return false
	var air: bool=a.data.flying
	var at := nearby(goal,air,4,a.id)
	if at<0 or at==a.cell:
		a.stuck+=1
		a.move=4
		return false
	var old := point(a.cell)
	var next := -1
	if air:
		var delta := point(at)-old
		var best := old.distance_squared_to(point(at))
		for d in [delta.sign(),Vector2i(signi(delta.x),0),Vector2i(0,signi(delta.y))]+DIR:
			if free_cell(old+d,true) and (old+d).distance_squared_to(point(at))<best:
				best=(old+d).distance_squared_to(point(at))
				next=cell(old+d)
	else:
		if a.dest!=at or a.path.is_empty() or a.path_version!=nav_revision:
			var path := path_to(a,at,true)
			if path.is_empty():
				path=path_to(a,at,false)
			a.path=path.slice(1)
			a.path_version=nav_revision
			a.dest=at
		if not a.path.is_empty():
			next=a.path[0]
			if a.path.size()>1:
				var p := point(a.path[1])
				if (p-old).abs()==Vector2i.ONE and free_cell(p) and free_cell(Vector2i(old.x,p.y)) and free_cell(Vector2i(p.x,old.y)):
					next=a.path[1]
					a.path.remove_at(0)
			if not free_cell(point(next)):
				next=-1
				a.path.clear()
			else:
				a.path.remove_at(0)
	if next<0:
		a.stuck+=1
		a.move=6
		return false
	mark(a,false)
	a.facing=point(next)-point(a.cell)
	a.prev=a.cell
	a.cell=next
	mark(a,true)
	a.stuck=0
	a.travel=ceili((45.0 if old.distance_squared_to(point(next))>1 else 32.0)/speed_of(a))
	a.move=a.travel
	a.body_facing=a.facing
	if tick>a.travel_end:
		a.travel_start=tick
	a.travel_end=tick+a.travel
	return true

func approach(a: Dictionary,b: Dictionary,weapon_range:=-1) -> bool:
	var close := distance(a.cell,b)<=1
	var precise: bool=weapon_range>=0 and motion!=null and a.data.has("pace") and b.data.has("extent_before")
	if close and not precise:
		return a.move<=0
	if a.move>0 or a.burrowed or not a.data.speed:
		return false
	if close:
		var stop := motion.contact(self,a,b,a.cell,weapon_range)
		if stop.x>=0:
			motion.walk(self,a,a.cell,stop)
			return false
	var rect := footprint(b.type,b.cell).grow(1)
	var best := 2147483647
	var goal := -1
	for i in cells(rect):
		if distance(i,b)!=1 or i==a.cell or not free_cell(point(i),a.data.flying,a.id):
			continue
		var d := point(a.cell).distance_squared_to(point(i))
		if d<best:
			if close and motion.contact(self,a,b,i,weapon_range).x<0:
				continue
			best=d
			goal=i
	if goal>=0:
		walk(a,goal)
	else:
		a.stuck+=1
		a.move=6
	return false
