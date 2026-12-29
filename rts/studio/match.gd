# SPDX-License-Identifier: MIT
# Single, fixed-step simulation for the editor and the desktop player.
# No Node, wall clock, random state, input polling or renderer in the rules.
extends "runtime/factions.gd"

const Mission := preload("res://runtime/mission.gd")
const FirstStrike := preload("res://runtime/first_strike.gd")
const Combat := preload("res://runtime/combat.gd")
var combat: Combat
var briefing := ""
var mission: Mission
var melee := false
var ai_enabled := true
var end_by_buildings := false
var project := {}
var last_ping := -1
var ping_tick := -100
var zones := {}
var markers := []
var generated_start := false

func _init(draft: Dictionary={},scenario=null,art=null,race:=Rules.TERRAN,picks: Array=[],carry: Dictionary={}) -> void:
	choices=picks.duplicate()
	if scenario!=null:
		load_scenario(scenario,art,clampi(race,0,2))
	elif draft.is_empty():
		training(clampi(race,0,3))
	else:
		load_project(draft)
	for a in actors:
		if a.hp<=0 or a.team>=8 or passive.has(a.team) or (a.type>=215 and a.type<228):
			continue
		participants[a.team]=true
		if not races.has(a.team) and a.data.race>=0:
			races[a.team]=a.data.race
		if a.type in Rules.HATCHERIES:
			for n in 3:
				a.larva_tick=LARVA_PERIOD
				hatch(a)
		if a.data.worker and not (generated_start and combat!=null and a.team==player):
			auto_mine(a)
	for team in participants:
		if team!=player and not allied(team,player):
			cpu[team]=true
	if melee or sandbox:
		end_by_buildings=true
	preload("res://standalone/campaign.gd").restore(self,carry)
	recount()
	reveal()
	update_zones()
	var doc: Dictionary=project if scenario==null else scenario.objects
	if doc.has("mission") and start_error.is_empty():
		mission=Mission.new(doc.mission)
		note="Mission   /   O toggles objectives."
		mission.evaluate(self)
	elif (scenario!=null and scenario.member=="SC-C0049" and scenario.digest==FirstStrike.DIGEST
			and art!=null and art.tile_pixels==32 and start_error.is_empty()
			and player==7 and allowed.size()==5700 and profiles.is_empty()):
		mission=FirstStrike.new(self,scenario)
		mission.evaluate(self)

func load_project(p: Dictionary) -> void:
	project=p.duplicate(true)
	label=project.name
	sandbox=true
	types=Rules.sandbox(project)
	index_production(project.types)
	index_research(project.upgrades)
	abilities=Model.Catalog.index(project.get("abilities",[]))
	init_grid(Model.W,Model.H,project.tiles)
	configure_factions(project)
	configure_resources(project)
	for row in project.units:
		var kind := faction_site(row[1],0) if row[0]==0 else int(row[0])
		var id := spawn(kind,row[1],row[2]+width*row[3])
		if id>=0 and row[1]==player:
			if row[0]==0:
				start=actors[id].cell
			elif not actors[id].data.building and selected.size()<MAX_GROUP:
				selected.append(id)
	for i in tiles.size():
		if tiles[i]==4 and ground[i]<0:
			spawn(176,NEUTRAL,i)
		elif tiles[i]==5 and ground[i]<0:
			spawn(Rules.GEYSER,NEUTRAL,i)
	if start_error=="":
		start_error=place_deposits()
	deploy_factions({})
	for team in 2:
		if profiles.has(team):
			continue
		races[team]=Rules.TERRAN
		for a in actors:
			if a.team==team and a.type==0:
				spawn(7,team,a.cell)
				break
	note="Project test   /   Workers mine ore. Q W E train at headquarters."

func training(race: int) -> void:
	label="Frontier Basin"
	types=Rules.basic()
	index_production([])
	melee=true
	var terrain := PackedInt32Array()
	terrain.resize(44*28)
	for y in 28:
		for x in 44:
			if x in [21,22]:
				terrain[x+44*y]=3 if y in [6,7,8,19,20,21] else 1
			elif (x in [14,15,28,29] and y in [12,13,14,15]):
				terrain[x+44*y]=2
	init_grid(44,28,terrain,null,true)
	if race==3:
		var doc := Model.Catalog.empty()
		var vesper := preload("res://faction_kit.gd").create(doc)
		doc.assignments[0]=vesper.id
		Rules.install(types,doc.types,doc.weapons)
		index_research(doc.upgrades)
		configure_factions(doc)
	for team in 2:
		var sign_x := 1 if team==0 else -1
		var p := Vector2i(8,18) if team==0 else Vector2i(35,9)
		for y in range(-3,4):
			spawn(176,NEUTRAL,cell(p+Vector2i(-6*sign_x,y)))
		spawn(188,NEUTRAL,cell(p+Vector2i(sign_x,-7*sign_x)))
		if team==0 and race==3:
			deploy_factions({0:cell(p)})
		else:
			setup_base(team,race if team==0 else (race+1)%3,cell(p))
	note="Skirmish   /   Build an army and destroy the opposing structures."

func setup_base(team: int,race: int,at: int) -> void:
	races[team]=race
	spawn(Rules.BASE[race],team,at)
	for n in 4:
		spawn(Rules.WORKER[race],team,at)
	if race==Rules.ZERG:
		spawn(42,team,at)
	if team==player:
		start=at

func load_scenario(m,art,race: int) -> void:
	if art!=null and art.tile_pixels==32 and art.native!=null:
		if Combat.load_runtime():
			combat=Combat.new(art.native)
		else:
			start_error="Failed to load the native PC combat runtime."
	label=m.title
	types=Rules.from_tables(art) if art!=null else Rules.basic()
	Rules.overrides(types,m.game_sections)
	Rules.install(types,m.objects.types,m.objects.weapons)
	index_research(m.objects.upgrades)
	abilities=Model.Catalog.index(m.objects.get("abilities",[]))
	index_production(m.objects.types)
	init_grid(m.width,m.height,m.tiles,art)
	configure_factions(m.objects)
	configure_resources(m.objects)
	var owners: PackedByteArray=m.game_sections.get("OWNR",PackedByteArray())
	var factions: PackedByteArray=m.game_sections.get("SIDE",PackedByteArray())
	var forces: PackedByteArray=m.game_sections.get("FORC",PackedByteArray())
	var starts := {}
	var placed := []
	var humans := []
	var teams := []
	for i in 8:
		if owners.size()==12:
			if owners[i] in [2,6]:
				humans.append(i)
			if owners[i] in [3,7]:
				passive[i]=owners[i]
		if forces.size()>=20 and forces[i]<4 and forces[16+forces[i]]&2:
			sides[i]=forces[i]
	for i in m.units.size():
		var row: Array=m.units[i]
		var at := cell(Vector2i(int(row[0])/32,int(row[1])/32))
		var k: int=row[2]
		var team: int=row[3]
		if at<0 or team>=12:
			ignored+=1
			continue
		if k==Rules.START:
			if team<8:
				starts[team]=at
			continue
		if not types.has(k):
			ignored+=1
			continue
		if team<8 and not passive.has(team) and k!=101 and (k<191 or k>199) and types[k].race>=0 and team not in teams:
			teams.append(team)
		placed.append([i,at,k,team])
	# On a new PC field, placing a starting army must not remove both
	# bases. Authors can omit the starts for a fixed-force mission.
	var new_field: bool=m.member.begins_with("SC-T") or m.member.begins_with("BW-T")
	melee=starts.size()>=2 and (new_field or teams.is_empty())
	if melee:
		teams=starts.keys()
		teams.sort()
		sides.clear()
		passive.clear()
	else:
		allowed=m.game_sections.get("PUNI",PackedByteArray())
		for row in m.objects.units:
			if not passive.has(row[1]) and row[1] not in teams:
				teams.append(row[1])
	if not teams.is_empty():
		player=teams[0]
		for i in humans:
			if i in teams or starts.has(i):
				player=i
				break
	if combat!=null:
		var sections: Dictionary={} if melee else m.game_sections
		if not art.native.research.is_empty():
			powers=Powers.new(art.play.weapons,sections)
			for kind in Powers.PAYLOAD:
				var payload: int=Powers.PAYLOAD[kind]
				if payload not in training_menu.get(kind,[]):
					training_menu.get_or_add(kind,[]).append(payload)
				if payload==14:
					continue
				# The host acquires a target. Only its subunits deal damage.
				types[kind].acquire=8
				types[kind].ground=Rules.gun(0,256,8 if payload==73 else 60)
				if payload==73:
					types[kind].air=types[kind].ground.duplicate()
		Book.install(self,art.native.research,sections)
	if m.fog.size()==width*height:
		for i in seen.size():
			seen[i]=int((m.fog[i]&(1<<player))==0)
	start=starts.get(player,0)
	# Place footprints first so ground units can be displaced out of them.
	var first := -1
	var raw: PackedByteArray=m.encode() if m.units.size()>m.original_units.size() else m.source
	var links := {}
	var attached_units := []
	for building in [true,false]:
		for record in placed:
			var k: int=record[2]
			if types[k].building!=building:
				continue
			if k==101:
				revealers.append([record[3],record[1]])
				continue
			if k in [105,202] or (k>=191 and k<=199):
				markers.append([k,record[1]])
				continue
			var pos: int=m.unit_start+36*record[0]
			var flags := raw.decode_u16(pos+14)
			var amount := raw.decode_u32(pos+20) if flags&16 else -1
			var pixels := Vector2i(m.units[record[0]][0],m.units[record[0]][1])
			var id := spawn(k,record[3],record[1],amount,pixels*Motion.FP)
			if id<0:
				ignored+=1
				continue
			var a: Dictionary=actors[id]
			links[raw.decode_u32(pos)]=id
			if raw.decode_u16(pos+10)&((1<<10)|(1<<9)):
				attached_units.append([id,raw.decode_u32(pos+32)])
			if a.team==player and (first<0 or a.data.worker):
				first=a.cell
			if flags&2:
				a.hp=maxi(256,a.hp*mini(raw[pos+17],100)/100)
			if flags&8:
				a.energy=a.data.get("energy_max",0)*mini(raw[pos+19],100)/100
			if flags&4:
				a.shield=a.shield*mini(raw[pos+18],100)/100
			var state := raw.decode_u16(pos+12)&raw.decode_u16(pos+26)
			a.invulnerable=a.invulnerable or bool(state&16)
			a.burrowed=bool(state&2)
			a.cloak=a.cloak or bool(state&3)
			if powers!=null:
				Powers.configure(self,a,state,raw.decode_u16(pos+24) if flags&32 else -1)
	for pair in attached_units:
		var child: Dictionary=actors[pair[0]]
		var host: int=links.get(pair[1],-1)
		if live(host) and actors[host].team==child.team:
			if child.type==134 and actors[host].type==134 and host!=child.id:
				child.tunnel=host
				actors[host].tunnel=child.id
			elif child.type in Rules.ADDON.get(actors[host].type,[]):
				child.detached=actors[host].lifted
				child.parent=-1 if child.detached else host
	if melee:
		for team in teams:
			if profiles.has(team):
				continue
			var fixed_race: int=factions[team] if factions.size()==12 else 5
			var chosen: int=fixed_race if fixed_race<3 else (race+posmod(team-player,8))%3
			setup_base(team,chosen,starts[team])
		note="Melee   /   Eliminate the opposing buildings."
	# Keep extension placements separate from CHK record indices and links.
	for building in [true,false]:
		for row in m.objects.units:
			if types[row[0]].building!=building:
				continue
			var at: int=row[2]+row[3]*width
			if building and not free_cell(point(at)):
				ignored+=1
				continue
			var id := spawn(row[0],row[1],at)
			if id<0:
				ignored+=1
			elif first<0 and row[1]==player:
				first=actors[id].cell
	if start_error=="":
		start_error=place_deposits()
	deploy_factions(starts)
	if not melee:
		if not profiles.has(player) and first>=0 and (not starts.has(player) or distance_from_start(first)>14):
			start=first
		note="Skirmish only   /   No mission scripts or objectives."
		if combat!=null and start_error.is_empty() and profiles.is_empty() and CampaignRuntime.valid(m.game_sections) and not m.objects.has("mission") and m.digest!=FirstStrike.DIGEST:
			campaign_runtime=CampaignRuntime.new(self,m,art.native)
			campaign_runtime.run(self)
			note="Campaign   /   O toggles objectives. Some scripted events are approximate."
			if first<0:
				for a in actors:
					if a.team==player and a.hp>0:
						first=a.cell
						break
		# A campaign may normally hand over the human force via a cutscene.
		# Preserve the human slot, never silently take control of the enemy.
		if first<0 and starts.has(player) and not profiles.has(player):
			var faction: int=factions[player] if factions.size()==12 and factions[player]<3 else race
			var rally := reserve_start() if combat!=null else nearby(start,false,12)
			if rally>=0:
				start=rally
				generated_start=true
				for n in 5:
					var id := spawn(Rules.WORKER[faction] if n==4 else Rules.SOLDIER[faction],player,rally)
					if campaign_runtime!=null and id>=0:
						campaign_runtime.temporary.append(id)
				note="Skirmish   /   Stand-in squad for a scripted start."
	if ignored:
		note+="   %d records skipped."%ignored
	if art==null:
		note+="   Basic roster and open ground."

# A scripted landing may put the camera in an occupied base. Only relocate
# the generated squad. Authored starts, original units and CHK bytes stay put.
func reserve_start() -> int:
	var usual := nearby(start,false,12)
	var threats := []
	for a in actors:
		if a.hp<=0 or not enemy(a.team,player) or a.data.ground.is_empty():
			continue
		var radius := 4+maxi(maxi(a.data.acquire,a.data.sight),ceili(mini(a.data.ground.range,1024)/32.0))
		threats.append([point(a.cell),radius*radius])
	var center := point(start)
	for n in 25:
		for dy in range(-n,n+1):
			for dx in range(-n,n+1):
				if absi(dx)!=n and absi(dy)!=n:
					continue
				var candidate := center+Vector2i(dx,dy)
				if not free_cell(candidate):
					continue
				var safe := true
				for t in threats:
					if candidate.distance_squared_to(t[0])<=t[1]:
						safe=false
						break
				if safe:
					for offset in DIR:
						if not free_cell(candidate+offset):
							safe=false
							break
				if safe:
					return cell(candidate)
	return usual

func distance_from_start(at: int) -> int:
	return roundi(point(start).distance_to(point(at)))

func global_train(kind: int,at: int) -> bool:
	var id := producer(player,kind,at)
	if produce(player,kind,id,at):
		ping_tick=tick
		last_ping=actors[id].cell
		return true
	return false

func nearest_builder(team: int,kind: int,at: int) -> int:
	var best := -1
	var dist := 2147483647
	for a in actors:
		if a.hp<=0 or a.team!=team or not a.data.worker or a.illusion or Powers.blocked(a) or a.hidden or kind not in buildable(a) or a.order in ["construct","build"]:
			continue
		var n := point(at).distance_squared_to(point(a.cell))
		if n<dist:
			dist=n
			best=a.id
	return best

func command(at: int,mode:="context",append:=false,aim:=-Vector2i.ONE) -> void:
	if not valid(at) or winner>=0:
		return
	var id := who(at,true,aim)
	var movers := []
	var assigned := {}
	for uid in selected.slice(0,MAX_GROUP):
		if not live(uid):
			continue
		var a: Dictionary=actors[uid]
		if a.team!=player or a.left or a.hidden or a.type==Rules.LARVA or Powers.blocked(a) or a.detached or a.home>=0 or (powers!=null and a.type==13):
			continue
		if mode=="patrol":
			if powers!=null and not a.data.building and a.data.speed and not profiles.has(a.team):
				if motion!=null and a.data.has("pace") and not a.burrowed:
					movers.append(a)
				else:
					set_order(a,"patrol",at,-1,append)
			continue
		if mode=="unload":
			Cargo.unload(self,uid)
			continue
		if mode=="context" and id>=0 and id!=uid and combat!=null and actors[id].team==player:
			if powers!=null and actors[id].type==134 and Powers.tunnel_order(self,a,actors[id],append):
				continue
			if powers!=null and actors[id].type==172 and Powers.accepts(self,actors[id],a,Powers.BATTERY):
				set_order(a,"recharge",at,id,append)
				continue
			if powers!=null and a.type in [34,172]:
				var k := Powers.HEAL if a.type==34 else Powers.BATTERY
				if Powers.accepts(self,a,actors[id],k) and powers.order(self,uid,k,at,id):
					continue
			if Cargo.order(self,uid,id,append) or Cargo.order(self,id,uid,append):
				continue
		if a.data.building and not a.lifted:
			if mode=="stop" and a.order=="heal":
				finish(a)
			if not trainable(a).is_empty():
				a.rally=-1 if mode=="stop" else at
			continue
		if mode in ["stop","hold"]:
			set_order(a,"idle" if mode=="stop" else "hold")
			continue
		if id>=0 and mode!="move":
			var b: Dictionary=actors[id]
			if enemy(player,b.team):
				if mode=="context" and powers!=null and Powers.allows(self,a,Powers.INFEST) and Powers.accepts(self,a,b,Powers.INFEST):
					powers.order(self,uid,Powers.INFEST,at,id)
					continue
				set_order(a,"attack",at,id,append)
				continue
			if mode=="context" and not a.illusion:
				if a.data.worker and harvestable(a,b):
					set_order(a,"mine",-1,id,append)
					continue
				if a.data.worker and a.cargo and b.team==player and b.data.depot:
					set_order(a,"return",-1,id,append)
					continue
				if (a.type==7 or (a.data.worker and profiles.has(player))) and b.team==player and b.id!=a.id and b.data.machine and b.data.race==Rules.TERRAN:
					if b.left>0 or b.hp<b.data.hp*256:
						set_order(a,"construct" if b.left else "repair",-1,id,append)
						continue
		if motion!=null and a.data.has("pace") and a.data.speed and not a.burrowed:
			movers.append(a)
			continue
		var dest := at
		if assigned.has(at):
			var best := 2147483647
			for i in cells(Rect2i(point(at)-Vector2i(4,4),Vector2i(9,9))):
				if not assigned.has(i) and free_cell(point(i),a.data.flying,a.id):
					var dist := point(i).distance_squared_to(point(at))*100+roundi(point(i).distance_to(point(a.cell)))
					if dist<best:
						dest=i
						best=dist
		assigned[dest]=true
		set_order(a,"advance" if mode=="attack" else "move",dest,-1,append)

	if not movers.is_empty():
		var order := "patrol" if mode=="patrol" else ("advance" if mode=="attack" else "move")
		motion.crowd.formation(self,movers,at,aim,order,append)

func update_zones() -> void:
	zones.clear()
	for a in actors:
		if a.hp>0 and not a.hidden and a.team<8:
			var key := point(a.cell)/8
			if not zones.has(key):
				zones[key]=[]
			zones[key].append(a.id)

func detected(team: int,b: Dictionary) -> bool:
	if not Powers.concealed(b):
		return true
	if team==player:
		return detectors[b.cell]!=0
	if powers!=null and powers.scanned(self,team,b.cell):
		return true
	for a in actors:
		if a.hp>0 and a.team==team and a.data.detector and not a.illusion and not a.status.has("blind") and not Powers.blocked(a) and not a.hidden and not a.left and not a.disabled and distance(a.cell,b)<=a.data.sight:
			return true
	return false

func gun_for(a: Dictionary,b: Dictionary) -> Dictionary:
	var gun: Dictionary=a.data.air if b.data.flying else a.data.ground
	if a.carrier>=0 and not gun.is_empty() and actors[a.carrier].type==125:
		gun=gun.duplicate()
		gun.range+=32
	return gun

func can_target(a: Dictionary,b: Dictionary) -> bool:
	return b.hp>0 and not b.hidden and not b.invulnerable and not b.status.has("stasis") and enemy(a.team,b.team) and not gun_for(a,b).is_empty() and detected(a.team,b)

func acquire(a: Dictionary) -> int:
	var center := point(a.cell)/8
	var radius := maxi(1,ceili(maxi(a.data.sight,a.data.acquire)/8.0))
	var best := -1
	var score := 99999.0
	for y in range(center.y-radius,center.y+radius+1):
		for x in range(center.x-radius,center.x+radius+1):
			for id in zones.get(Vector2i(x,y),[]):
				var b: Dictionary=actors[id]
				if not can_target(a,b):
					continue
				var d := gap(a,b)
				var gun := gun_for(a,b)
				var reach: int=gun.range if a.order=="hold" or not a.data.speed else maxi(gun.range,a.data.acquire*32)
				if d>reach or d<gun.min or (a.team==player and not vision[b.cell]):
					continue
				if gun_for(b,a).is_empty():
					d+=512
				if d<score:
					best=id
					score=d
	return best

func shoot(a: Dictionary,b: Dictionary,gun: Dictionary) -> void:
	a.repeat_shot=a.aim==b.cell and tick-a.fired<=gun.delay+1 and a.fired>=a.travel_end
	a.air_shot=b.data.flying
	a.wait=maxi(1,gun.delay/2) if a.stim_until>tick else gun.delay
	if a.status.has("ensnared"):
		a.wait+=a.wait/4
	if not a.spores.is_empty():
		a.wait+=maxi(1,a.wait/8)*a.spores.size()
	a.aim=b.cell
	a.flash=3
	a.facing=point(b.cell)-point(a.cell)
	if motion!=null and a.data.has("extent_before") and b.data.has("extent_before"):
		a.facing=Motion.position(self,b)-Motion.position(self,a)
	a.fired=tick
	a.weapon_fx=gun.get("weapon",-1)
	if a.illusion:
		return
	if powers!=null and a.type in [72,81,82,83]:
		Powers.deploy(self,a,b)
		return
	if combat!=null and gun.has("mode"):
		a.flash=0
		combat.schedule(self,a,b,gun)
		return
	if a.weapon_fx>=0:
		if visible(a):
			effect.emit(a.weapon_fx,"muzzle",a.cell,a.facing)
		if visible(b):
			effect.emit(a.weapon_fx,"impact",b.cell,a.facing)
	var damage := damage_of(a,gun)
	for n in gun.hits:
		if gun.effect in [2,3,24] and gun.radii[2]>0:
			for c in actors:
				if c.id==a.id or c.hp<=0 or c.hidden or c.team>=8 or c.data.flying!=b.data.flying or (gun.effect!=2 and not enemy(a.team,c.team)):
					continue
				var dist := 0.0 if c.id==b.id else gap(c,b)
				if dist<=gun.radii[2]:
					var scale := 256 if dist<=gun.radii[0] else 128 if dist<=gun.radii[1] else 64
					hit(c,damage*scale,gun.kind)
		else:
			hit(b,damage*256,gun.kind)
	if a.type in [13,47,50,85] and a.hp>0:
		remove_actor(a)

func reached(a: Dictionary) -> bool:
	if Motion.arrived(self,a,a.goal):
		return true
	if motion!=null and a.data.has("pace"):
		return false
	var occupant: int=(sky if a.data.flying else ground)[a.goal]
	return occupant>=0 and occupant!=a.id and point(a.cell).distance_squared_to(point(a.goal))<=2

func advance(a: Dictionary) -> void:
	if tick<a.depart:
		return
	if a.order=="patrol" and a.orders.is_empty() and a.move<=0 and valid(a.patrol_anchor) and valid(a.goal) and (a.patrol_anchor!=a.goal or a.patrol_pos!=a.goal_pos):
		if reached(a):
			var end: int=a.goal
			a.goal=a.patrol_anchor
			a.patrol_anchor=end
			var end_pos: Vector2i=a.goal_pos
			a.goal_pos=a.patrol_pos
			a.patrol_pos=end_pos
			if not a.kin.is_empty():
				a.kin.goal=-1
	if not valid(a.goal) or a.stuck>14 or reached(a):
		if a.move<=0:
			finish(a)
	elif a.move<=0 and not walk(a,a.goal) and a.move==0:
		finish(a)

func fight(a: Dictionary) -> void:
	if a.burrowed and a.type!=103:
		return
	if a.order=="move" or (powers!=null and powers.under(self,a,Powers.WEB)):
		if a.order not in ["move","advance","attack","patrol"]:
			return
		advance(a)
		return
	if a.data.ground.is_empty() and a.data.air.is_empty():
		if a.order in ["attack","advance","patrol"]:
			advance(a)
		return
	if not live(a.target) or not can_target(a,actors[a.target]):
		if a.order=="attack":
			finish(a)
			return
		a.target=-1
		if (a.id+tick)%6==0:
			a.target=acquire(a)
	if live(a.target):
		var b: Dictionary=actors[a.target]
		var weapon := gun_for(a,b)
		var d := gap(a,b)
		if a.team==player and not visible(b):
			a.target=-1
			if a.order=="attack":
				a.order="advance"
		elif d<=weapon.range and d>=weapon.min:
			if a.wait==0 and a.move==0:
				if a.type==103 and not a.burrowed and combat!=null:
					if a.team!=player and ai_enabled:
						Book.command(self,a,11)
					return
				if combat!=null and ai_enabled and a.team!=player and a.type in [0,32] and a.hp>20*256 and a.stim_until<=tick:
					Book.command(self,a,0)
				shoot(a,b,weapon)
			return
		elif a.order=="hold" or not a.data.speed or d<weapon.min or (a.order!="attack" and d>a.data.sight*32):
			a.target=-1
		else:
			approach(a,b,weapon.range)
			return
	if a.order in ["advance","patrol"]:
		advance(a)

func upkeep(a: Dictionary) -> void:
	if Powers.blocked(a) or a.detached:
		return
	if powers!=null and a.type==13:
		Powers.mine_tick(self,a)
		return
	if a.home>=0:
		Powers.payload_tick(self,a)
		return
	var d: Dictionary=a.data
	if d.shield and not a.left:
		a.shield=mini(d.shield*256,a.shield+7)
	if d.regen and not a.left and a.queue.is_empty():
		a.hp=mini(d.hp*256,a.hp+4)
	if combat!=null and not a.illusion and a.type<228 and d.has("energy_max") and not a.left and not a.disabled:
		var energy: PackedInt32Array=ClassDB.class_call_static(Combat.CLASS,&"recharge",
			PackedInt32Array([a.energy*256+a.energy_fraction,d.energy_max,Book.canonical(a.type),int(a.cloak)]))
		a.energy=energy[0]/256
		a.energy_fraction=energy[0]%256
		a.cloak=bool(energy[3])
	if a.carrier>=0:
		var host: Dictionary=actors[a.carrier]
		if host.type==125 and not host.disabled and not a.disabled:
			fight(a)
		return
	if d.race==Rules.TERRAN and d.building and not a.left and a.hp*3<d.hp*256 and not a.invulnerable:
		a.hp-=20
		if a.hp<=0:
			remove_actor(a)
			return
	if d.power and tick%12==1:
		a.disabled=not field_covers(a.team,a.cell,true)
	if a.left:
		construct_tick(a)
		return
	if a.disabled:
		return
	if a.lifted:
		if a.order=="land":
			if Motion.arrived(self,a,a.goal):
				if not Powers.land(self,a,a.goal):
					finish(a)
			elif a.stuck>16:
				finish(a)
			else:
				walk(a,a.goal)
		elif a.order in ["move","advance","attack"]:
			advance(a)
		return
	if powers!=null and ai_enabled and (tick+a.id)%HZ==0 and a.team!=player and cpu.has(a.team):
		var previous := last_error
		powers.tactics(self,a)
		last_error=previous
	if powers!=null and a.type in [34,172] and not a.illusion and powers.healing(self,a):
		return
	if a.type in Rules.HATCHERIES and not a.illusion:
		hatch(a)
	if not a.research.is_empty():
		research_tick(a)
	if not a.queue.is_empty():
		train_tick(a)
	if a.hp<=0 or a.type==Rules.LARVA:
		return
	match a.order:
		"pc_cast": powers.walk_to_cast(self,a)
		"recharge": powers.recharge(self,a)
		"tunnel": Powers.traverse(self,a)
		"yamato": pass
		"designate":
			if valid(a.goal) and point(a.cell).distance_squared_to(point(a.goal))>64:
				walk(a,a.goal)
		"board": Cargo.tick(self,a)
		"mine","return": mine_tick(a)
		"build": start_site(a)
		"construct","repair": service(a)
		_: fight(a)

func cpu_site(team: int,base: Dictionary,kind: int) -> bool:
	for p in plans.values():
		if p.type==kind and distance(base.cell,p)<12:
			return false
	for a in actors:
		if a.team==team and a.hp>0 and a.type==kind and a.left:
			return false
	var worker := nearest_builder(team,kind,base.cell)
	if worker<0 or credits[team]<types[kind].cost:
		return false
	for size in range(4,10):
		for d in DIR+[Vector2i(1,1),Vector2i(-1,-1),Vector2i(-1,1),Vector2i(1,-1)]:
			var site := cell(point(base.cell)+d*size)
			if valid(site) and build(worker,kind,site):
				return true
	return false

func cpu_gas(team: int,base: Dictionary) -> void:
	var rule := gathering(team,Harvest.GAS)
	if rule.load==0 or rule.auto==0:
		return
	for id in plans:
		if plans[id].type==options(team).refinery and actors[id].team==team:
			return
	var node := -1
	var score := 17
	for a in actors:
		if a.hp<=0:
			continue
		if a.team==team and a.type==options(team).refinery:
			if not a.left:
				for b in actors:
					if b.hp>0 and b.team==team and b.mine==a.id:
						return
				for b in actors:
					if b.hp>0 and b.team==team and b.data.worker and b.order in ["idle","mine"] and harvestable(b,a):
						set_order(b,"mine",-1,a.id)
						break
			return
		if a.type==Rules.GEYSER and distance(base.cell,a)<score:
			score=distance(base.cell,a)
			node=a.cell
	if node>=0:
		var worker := nearest_builder(team,options(team).refinery,node)
		if worker>=0:
			build(worker,options(team).refinery,node)

func cpu_faction(team: int,base: Dictionary,workers: int) -> void:
	var f: Dictionary=profiles[team]
	if f.needs_gas and workers>1 and gas[team]<100:
		cpu_gas(team,base)
	var supply: int=f.rules.supply
	if (capacity[team]-used[team]<=4 and capacity[team]<f.rules.cap*2) or (f.rules.terrain==1 and not owns(team,supply)):
		if types[supply].building:
			cpu_site(team,base,supply)
		elif base.queue.is_empty():
			produce(team,supply,base.id)
		return
	if workers<f.workers and base.queue.is_empty() and produce(team,f.worker,base.id):
		return
	# Build one of each available structure and research the next legal upgrade.
	for kind in f.build:
		if kind in [f.hq,supply,f.rules.refinery] or owns(team,kind) or not qualified(team,kind):
			continue
		if cpu_site(team,base,kind):
			return
	for tech in f.research:
		if research(team,tech):
			return
	# Budget for unlocked troops rather than spending every deposit on the
	# first inexpensive unit. Rotate successful orders across the roster.
	var units: Array=f.army
	for i in units.size():
		var slot: int=(f.next_unit+i)%units.size()
		var kind: int=units[slot]
		if not qualified(team,kind) or gas[team]<types[kind].gas or used[team]+types[kind].supply>capacity[team]:
			continue
		var maker := producer(team,kind,base.cell)
		if maker<0:
			continue
		if credits[team]<types[kind].cost:
			return
		if produce(team,kind,maker):
			f.next_unit=(slot+1)%units.size()
			return

func ai_step(team: int) -> void:
	var base := {}
	var objective := -1
	var workers := 0
	var troops := []
	for a in actors:
		if a.hp<=0 or a.carrier>=0 or a.home>=0 or a.illusion or a.lifted or Powers.blocked(a) or (powers!=null and a.type in [13,14]):
			continue
		if a.team==team:
			if a.data.depot and not a.left:
				base=a
			elif a.data.worker:
				workers+=1
				if a.order=="idle":
					auto_mine(a)
			elif not a.data.building and a.data.speed and not a.data.ground.is_empty():
				troops.append(a)
		elif enemy(team,a.team) and (objective<0 or a.data.depot):
			objective=a.cell
	if campaign_runtime!=null and campaign_runtime.controls(team):
		# Native town scripts decide what to build and when to attack.
		return
	if not base.is_empty() and profiles.has(team):
		cpu_faction(team,base,workers)
	elif not base.is_empty():
		var race: int=races.get(team,1)
		var house: int=Rules.SUPPLY[race]
		if capacity[team]-used[team]<=4 or (race==Rules.PROTOSS and not owns(team,house)):
			if race==Rules.ZERG:
				for a in actors:
					if a.team==team and a.hp>0 and not a.queue.is_empty() and a.queue[0].kind==house:
						return
				produce(team,house)
			else:
				cpu_site(team,base,house)
		elif workers<6 and base.queue.is_empty() and not sandbox:
			produce(team,Rules.WORKER[race])
		elif not sandbox and not owns(team,Rules.BARRACKS[race]):
			cpu_site(team,base,Rules.BARRACKS[race])
		elif sandbox:
			for kind in trainable(base):
				if not types[kind].worker and not types[kind].ground.is_empty() and produce(team,kind,base.id):
					break
		else:
			produce(team,Rules.SOLDIER[race])
	# A stand-in has no command center. Give it the same deployment window
	# as a custom faction before the generic AI sends a map-wide attack.
	if (profiles.has(team) or (generated_start and combat!=null)) and tick<HZ*45:
		return
	if objective>=0 and (troops.size()>=4 or tick>=HZ*120):
		for a in troops:
			if a.order=="idle":
				set_order(a,"advance",objective)

func check_victory() -> void:
	if participants.size()<2 or cpu.is_empty():
		return
	var friendly := false
	var hostile := false
	for a in actors:
		if a.hp<=0 or a.illusion or a.home>=0 or (powers!=null and a.type==13) or a.team not in participants or (a.type>=215 and a.type<228) or (end_by_buildings and not a.data.building):
			continue
		if allied(a.team,player):
			friendly=true
		else:
			hostile=true
	if not friendly:
		winner=cpu.keys()[0]
	elif not hostile:
		winner=player

func step() -> void:
	if winner>=0:
		return
	tick+=1
	if campaign_runtime!=null:
		campaign_runtime.run(self)
		if winner>=0 or campaign_runtime.frozen:
			return
	ability_tick()
	if powers!=null:
		powers.update(self)
	if tick%6==1:
		reveal()
		update_zones()
	if ai_enabled and tick%(HZ*2)==0:
		var previous := last_error
		for team in cpu:
			ai_step(team)
		last_error=previous
	for i in actors.size():
		var a: Dictionary=actors[i]
		if a.hp<=0 or a.resource or a.team>=8:
			continue
		if powers!=null and (a.expires>=0 or not a.status.is_empty()):
			powers.status_tick(self,a)
			if a.hp<=0:
				continue
		if passive.has(a.team):
			if passive[a.team]==3 and vision[a.cell] and tick%12==0:
				for b in actors:
					if b.hp>0 and b.team==player and distance(b.cell,a)<=3:
						a.team=player
						a.data=type_for(player,a.type)
						recount()
						break
			continue
		a.wait=maxi(0,a.wait-1)
		a.flash=maxi(0,a.flash-1)
		a.move=maxi(0,a.move-1)
		upkeep(a)
		if not a.passengers.is_empty():
			Cargo.sync(self,a)
	if combat!=null:
		combat.step(self)
	if mission!=null:
		mission.evaluate(self)
		if winner>=0 or mission.scripted:
			return
	if campaign_runtime==null or not campaign_runtime.scripted:
		check_victory()
