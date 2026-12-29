# SPDX-License-Identifier: MIT
extends "field.gd"

const Cargo := preload("res://runtime/transport.gd")
const QUEUE_LIMIT := 5
const SUPPLY_LIMIT := 400 # The tables store half-units.
const LARVA_PERIOD := 342
var plans := {}
var training_menu := {}
var building_menu := {}
const Factions := preload("res://faction_defs.gd")
var profiles := {}
var levels := {}
var harvest_rules := {}
var base_rules := {0:Harvest.defaults(0),1:Harvest.defaults(1)}
var balances := {}
var prices := {}

func configure_resources(doc: Dictionary) -> void:
	deposit_defaults=doc.get("economy",Harvest.DEFAULT)
	for resource in deposit_defaults.extra:
		deposits[resource.id]=resource
		base_rules[resource.id]=Harvest.defaults(resource.id)
		var data := Rules.unit(resource.name,-1,1,0,0,1,0,0)
		data.building=true
		data.invulnerable=true
		data.speed=0
		types[resource.id]=data
	for team in 8:
		balances[team]={}
		prices[team]={}
		harvest_rules[team]=base_rules.duplicate()
		var owner: Dictionary=profiles.get(team,deposit_defaults.get("standard",{}))
		if not profiles.has(team) and not owner.is_empty():
			credits[team]=owner.minerals
			gas[team]=owner.gas
		for rule in owner.get("harvest",[]):
			harvest_rules[team][rule.id]=rule
			if rule.id>=2:
				balances[team][rule.id]=rule.start
				for pair in rule.costs:
					prices[team].get_or_add(pair[0],{})[rule.id]=pair[1]

func place_deposits() -> String:
	for r in deposits.values():
		for p in r.nodes:
			var at := cell(Vector2i(p[0],p[1]))
			if not free_cell(point(at)) or spawn(r.id,NEUTRAL,at)<0:
				return "%s at (%d, %d) needs an open tile."%[r.name,p[0],p[1]]
	return ""

func resource_id(node: Dictionary) -> int:
	if deposits.has(node.type):
		return node.type
	return Harvest.GAS if gas_site(node.team,node.type) else Harvest.MINERAL

func gathering(team: int,id: int) -> Dictionary:
	return harvest_rules.get(team,base_rules)[id]

func balance(team: int,id: int) -> int:
	if id==Harvest.MINERAL:
		return credits[team]
	if id==Harvest.GAS:
		return gas[team]
	return balances.get(team,{}).get(id,0)

func grant(team: int,id: int,amount: int) -> void:
	if id==Harvest.MINERAL:
		credits[team]=mini(1000000000,credits[team]+amount)
	elif id==Harvest.GAS:
		gas[team]=mini(1000000000,gas[team]+amount)
	else:
		balances[team][id]=mini(1000000000,balance(team,id)+amount)

func extra_price(team: int,kind: int) -> Dictionary:
	return prices.get(team,{}).get(kind,{})

func pay_extra(team: int,kind: int) -> bool:
	var due := extra_price(team,kind)
	for id in due:
		if balance(team,id)<due[id]:
			return fail("Requires %d %s."%[due[id],deposits[id].name])
	for id in due:
		balances[team][id]-=due[id]
	return true

func refund_extra(team: int,kind: int,percent: int) -> void:
	var due := extra_price(team,kind)
	for id in due:
		grant(team,id,due[id]*percent/100)

func options(team: int) -> Dictionary:
	return profiles[team].rules if profiles.has(team) else Factions.Extensions.DEFAULTS

func gas_site(team: int,kind: int) -> bool:
	return kind in Rules.GAS or kind==options(team).refinery

func construction(team: int,kind: int) -> int:
	if profiles.has(team):
		return options(team).method
	return 0 if types[kind].race==Rules.TERRAN else 2 if types[kind].race==Rules.ZERG else 1

func level(team: int,id: int) -> int:
	return levels.get(team,{}).get(id,0)

func faction_site(team: int,kind: int) -> int:
	return Factions.site(profiles[team],kind) if profiles.has(team) else kind

func required_tech(team: int,kind: int) -> int:
	return profiles[team].gates.get(kind,-1) if profiles.has(team) else -1

func index_production(rows: Array) -> void:
	training_menu={} if sandbox else Rules.TRAIN.duplicate(true)
	building_menu={7:[109,110]} if sandbox else Rules.BUILD.duplicate(true)
	for t in rows:
		if t.producer<0:
			continue
		var menu := building_menu if t.role>=2 else training_menu
		var producer_id: int=Rules.LARVA if t.producer in Rules.HATCHERIES else t.producer
		if not menu.has(producer_id):
			menu[producer_id]=[]
		menu[producer_id].append(t.id)
	if sandbox:
		training_menu.get_or_add(0,[]).append(7)

func fail(message: String) -> bool:
	last_error=message
	return false

func reset_order(a: Dictionary) -> void:
	if live(a.mine) and actors[a.mine].miner==a.id:
		actors[a.mine].miner=-1
	if live(a.target) and actors[a.target].builder==a.id:
		actors[a.target].builder=-1
	if plans.has(a.id):
		release_site(a.id,true)
	a.order="idle"
	a.target=-1
	a.goal=-1
	a.goal_pos=-Vector2i.ONE
	a.depart=0
	a.mine=-1
	a.progress=0
	a.path.clear()
	if not a.kin.is_empty():
		if motion!=null:
			motion.traffic.release(a.id)
		a.kin.goal=-1
		a.kin.avoid=false
		a.kin.against=-1
	a.stuck=0
	a.hidden=a.carrier>=0

func set_order(a: Dictionary,order: String,at:=-1,target:=-1,append:=false,goal_pos:=-Vector2i.ONE) -> void:
	if a.carrier>=0 or (a.burrowed and order not in ["hold","idle","attack"]):
		return
	if append and a.order!="idle":
		if a.orders.size()<32:
			a.orders.append([order,at,target,goal_pos])
		return
	reset_order(a)
	a.orders.clear()
	a.order=order
	if order=="patrol":
		a.patrol_anchor=a.cell
		a.patrol_pos=Motion.position(self,a) if motion!=null else -Vector2i.ONE
	a.goal_pos=goal_pos
	a.goal=at
	a.target=target
	if order=="mine":
		a.mine=target
		if a.cargo>0:
			a.order="return"

func finish(a: Dictionary) -> void:
	reset_order(a)
	if not a.orders.is_empty():
		var next: Array=a.orders.pop_front()
		a.order=next[0]
		if a.order=="patrol":
			a.patrol_anchor=a.cell
			a.patrol_pos=Motion.position(self,a) if motion!=null else -Vector2i.ONE
		a.goal_pos=next[3]
		a.goal=next[1]
		a.target=next[2]
		if a.order=="mine":
			a.mine=a.target
			if a.cargo>0:
				a.order="return"

func recount() -> void:
	used.fill(0)
	capacity.fill(0)
	for a in actors:
		if a.hp<=0 or a.team>=8 or a.illusion:
			continue
		var team: int=a.team
		used[team]+=a.data.supply
		if a.warhead and types.has(14):
			used[team]+=types[14].supply
		if not a.left or a.morph>=0:
			capacity[team]=mini(options(team).cap*2,capacity[team]+a.data.capacity)
		if a.morph>=0:
			used[team]+=maxi(0,types[a.morph].supply-a.data.supply)
		for q in a.queue:
			used[team]+=q.supply

func owns(team: int,kind: int) -> bool:
	for b in actors:
		if b.team!=team or b.hp<=0 or b.left>0 or b.disabled or b.illusion or b.detached:
			continue
		if kind==b.type or (kind in Rules.HATCHERIES and b.type in Rules.HATCHERIES and b.type>kind) or (kind==141 and b.type==137):
			return true
	return false

func upgrades_required(team: int,tech: int) -> int:
	return profiles[team].gate_levels[tech] if options(team).finish else 1

func qualified(team: int,kind: int) -> bool:
	if not types.has(kind) or team<0 or team>=8:
		return fail("Unknown type or player.")
	if profiles.has(team):
		if not profiles[team].available.has(kind):
			return fail("Outside the "+profiles[team].name+" roster.")
		var tech := required_tech(team,kind)
		if tech>=0 and level(team,tech)<upgrades_required(team,tech):
			return fail("Research "+profiles[team].titles[tech]+" first.")
		if kind==profiles[team].worker:
			return true
	if types[kind].has("requires"):
		var need := faction_site(team,types[kind].requires)
		if need>=0 and not owns(team,need):
			return fail("Requires "+types[need].name+".")
		return true
	if sandbox:
		return true
	if kind<228 and allowed.size()==5700 and (allowed[2736+team*228+kind] if allowed[2964+team*228+kind] else allowed[team*228+kind])==0:
		return fail("Unavailable on this map.")
	for need in Rules.NEED.get(kind,[]):
		if not owns(team,need):
			return fail("Requires "+str(types.get(need,{}).get("name","another structure"))+".")
	return true

func pay(team: int,kind: int,supply:=0) -> bool:
	var d: Dictionary=types[kind]
	if credits[team]<d.cost:
		return fail("More minerals required.")
	if gas[team]<d.gas:
		return fail("More gas required.")
	if supply>0 and used[team]+supply>capacity[team]:
		return fail("Build more supply first.")
	if not pay_extra(team,kind):
		return false
	credits[team]-=d.cost
	gas[team]-=d.gas
	return true

func refund(team: int,kind: int,percent: int) -> void:
	refund_extra(team,kind,percent)
	credits[team]+=types[kind].cost*percent/100
	gas[team]+=types[kind].gas*percent/100

func training_options(team: int,kind: int) -> Array:
	if profiles.has(team):
		return profiles[team].train.get(kind,[])
	return training_menu.get(Rules.LARVA if kind in Rules.HATCHERIES else kind,[])

func trainable(a: Dictionary) -> Array:
	return training_options(a.get("team",-1),a.type)

func buildable(a: Dictionary) -> Array:
	if profiles.has(a.get("team",-1)):
		var f: Dictionary=profiles[a.team]
		return f.build if a.type==f.worker else []
	return building_menu.get(a.type,[])

func has_larva(parent: int) -> int:
	for b in actors:
		if b.hp>0 and b.type==Rules.LARVA and b.parent==parent and b.queue.is_empty():
			return b.id
	return -1

func producer(team: int,kind: int,at: int) -> int:
	var best := -1
	var score := 2147483647
	for a in actors:
		if a.team!=team or a.hp<=0 or a.left or a.disabled or a.illusion or a.detached or a.lifted or Powers.blocked(a) or not a.research.is_empty() or a.queue.size()>=QUEUE_LIMIT or kind not in trainable(a):
			continue
		if a.type==Rules.LARVA and not a.queue.is_empty():
			continue
		if powers!=null and Powers.PAYLOAD.get(a.type,-1)==kind and Powers.stock(a)+a.queue.size()>=Powers.capacity(self,a):
			continue
		if a.type in Rules.HATCHERIES and has_larva(a.id)<0:
			continue
		var dist := point(at).distance_squared_to(point(a.cell))
		if dist<score:
			score=dist
			best=a.id
	return best

func produce(team: int,kind: int,source:=-1,at:=-1) -> bool:
	last_error=""
	if not qualified(team,kind):
		return false
	if source<0:
		source=producer(team,kind,at if valid(at) else start)
	if not live(source):
		return fail("No available producer.")
	var a: Dictionary=actors[source]
	if a.team!=team or a.left or a.disabled or a.illusion or a.detached or a.lifted or Powers.blocked(a) or not a.research.is_empty() or kind not in trainable(a):
		return fail("Select a ready producer.")
	if powers!=null and Powers.PAYLOAD.get(a.type,-1)==kind and Powers.stock(a)+a.queue.size()>=Powers.capacity(self,a):
		return fail("Ammunition capacity reached.")
	if a.type in Rules.HATCHERIES:
		var larva := has_larva(source)
		if larva<0:
			return fail("Waiting for another larva.")
		a=actors[larva]
	var egg: bool=a.type==Rules.LARVA
	if a.queue.size()>=(1 if egg else QUEUE_LIMIT):
		return fail("Production queue full.")
	if kind in [5,9,11,12,58] and not attached(a,120 if kind==5 else 115):
		return fail("This producer needs its own add-on.")
	var d: Dictionary=types[kind]
	var count := 2 if d.pair else 1
	var supply: int=d.supply*count
	if not pay(team,kind,supply):
		return false
	used[team]+=supply
	a.queue.append({"kind":kind,"left":d.time,"count":count,"supply":supply})
	if egg:
		a.order="morph"
		a.hp=200*256
	return true

func hatch(a: Dictionary) -> void:
	if a.type not in Rules.HATCHERIES:
		return
	var count := 0
	for b in actors:
		if b.hp>0 and b.parent==a.id and b.type==Rules.LARVA and b.queue.is_empty():
			count+=1
	if count>=3:
		a.larva_tick=0
		return
	a.larva_tick+=1
	if a.larva_tick>=LARVA_PERIOD:
		var id := spawn(Rules.LARVA,a.team,a.cell)
		if id>=0:
			actors[id].parent=a.id
			a.larva_tick=0

func train_tick(a: Dictionary) -> void:
	var q: Dictionary=a.queue[0]
	q.left=maxi(q.left-1,0)
	if q.left:
		return
	if powers!=null and Powers.PAYLOAD.get(a.type,-1)==q.kind:
		if q.kind==14:
			a.warhead=true
		else:
			a.ammo+=1
		a.queue.pop_front()
		recount()
		return
	var egg: bool=a.type==Rules.LARVA
	var rally: int=actors[a.parent].rally if egg and live(a.parent) else a.rally
	var made := []
	for n in q.count:
		var dst := nearby(a.cell,types[q.kind].flying,4)
		var born := spawn(q.kind,a.team,dst) if dst>=0 else -1
		if born<0:
			for id in made:
				mark(actors[id],false)
				actors.pop_back()
			return
		made.push_front(born)
	a.queue.pop_front()
	if egg:
		remove_actor(a)
	for id in made:
		var b: Dictionary=actors[id]
		if valid(rally):
			var obj := ground[rally]
			if b.data.worker and live(obj) and harvestable(b,actors[obj]):
				set_order(b,"mine",-1,obj)
			else:
				set_order(b,"move",rally)
		elif b.data.worker:
			auto_mine(b)
	recount()

func harvestable(a: Dictionary,b: Dictionary) -> bool:
	if b.hp<=0:
		return false
	if not (b.type in Rules.MINERALS or deposits.has(b.type) or (gas_site(b.team,b.type) and b.team==a.team and b.left==0)):
		return false
	var rule := gathering(a.team,resource_id(b))
	return rule.load>0 and (b.stock>0 or rule.tail>0)

func auto_mine(a: Dictionary) -> void:
	var best := -1
	var score := 1000000
	var loads := {}
	for b in actors:
		if b.team==a.team and b.hp>0 and b.mine>=0:
			loads[b.mine]=loads.get(b.mine,0)+1
	for b in actors:
		if not harvestable(a,b):
			continue
		var dist := distance(a.cell,b)
		if dist>16:
			continue
		if profiles.has(a.team) and dist>1:
			var accessible := false
			for i in cells(footprint(b.type,b.cell).grow(1)):
				if free_cell(point(i)):
					accessible=true
					break
			if not accessible:
				continue
		var load_count: int=loads.get(b.id,0)
		var rid := resource_id(b)
		if load_count>=gathering(a.team,rid).auto:
			continue
		var weight := dist+load_count*9
		if rid==Harvest.GAS:
			weight=dist+load_count*3-4
		elif rid>=2 and not load_count and not prices.get(a.team,{}).is_empty():
			weight-=4
		if weight<score:
			best=b.id
			score=weight
	if best>=0:
		set_order(a,"mine",-1,best)

func mine_tick(a: Dictionary) -> void:
	if a.order=="return":
		var depot := -1
		var nearest := 99999
		for b in actors:
			if b.hp>0 and b.team==a.team and b.data.depot and (not b.left or b.morph>=0):
				var dist := distance(a.cell,b)
				if dist<nearest:
					depot=b.id
					nearest=dist
		if depot<0:
			finish(a)
		elif approach(a,actors[depot]):
			grant(a.team,a.cargo_id,a.cargo)
			a.cargo=0
			if not a.orders.is_empty():
				finish(a)
			elif live(a.mine) and harvestable(a,actors[a.mine]):
				a.order="mine"
			else:
				finish(a)
				auto_mine(a)
		return
	if not live(a.mine) or not harvestable(a,actors[a.mine]):
		finish(a)
		if a.order=="idle":
			auto_mine(a)
		return
	var node: Dictionary=actors[a.mine]
	if not approach(a,node) or (node.miner>=0 and node.miner!=a.id):
		return
	node.miner=a.id
	a.cargo_id=resource_id(node)
	var rule := gathering(a.team,a.cargo_id)
	a.is_gas=a.cargo_id==Harvest.GAS
	a.hidden=a.is_gas
	a.progress+=1
	if a.progress<rule.ticks:
		return
	a.hidden=a.carrier>=0
	a.progress=0
	node.miner=-1
	a.cargo=rule.tail if node.stock==0 else mini(rule.load,node.stock)
	node.stock-=mini(a.cargo,node.stock)
	a.order="return"
	if not a.is_gas and node.stock==0:
		remove_actor(node)

func field_covers(team: int,at: int,psi: bool) -> bool:
	for a in actors:
		if a.hp<=0 or (a.left and a.morph<0):
			continue
		var d := (point(at)-point(a.cell)).abs()
		if psi:
			if a.type==(options(team).supply if profiles.has(team) else 156) and a.team==team and d.x*d.x*25+d.y*d.y*64<=1600:
				return true
		elif profiles.has(team) and options(team).terrain==2 and a.team==team and a.type==profiles[team].hq and d.length_squared()<=49:
			return true
		elif (a.type in Rules.HATCHERIES or a.type in [143,144,146]) and d.length_squared()<=49:
			return true
	return false

func site_error(team: int,kind: int,at: int,check_fog:=true,landing:=false) -> String:
	if not valid(at) or not types.has(kind) or not types[kind].building:
		return "Choose a building site."
	if gas_site(team,kind):
		var id := ground[at]
		if not live(id) or actors[id].type!=Rules.GEYSER or sites.has(at) or (check_fog and not seen[at]):
			return "Choose an unoccupied geyser."
		return ""
	var t := type_for(team,kind)
	var rect := footprint(kind,at)
	if not Rect2i(0,0,width,height).encloses(rect):
		return "Outside the map."
	if t.power and not field_covers(team,at,true):
		return "Requires power from "+types[options(team).supply].name+"." if profiles.has(team) else "Requires power from a Pylon."
	if motion!=null and motion.crowd.occupied(self,Rect2i(rect.position*Motion.TILE,rect.size*Motion.TILE),false):
		return "Site is obstructed or unexplored."
	for i in cells(rect):
		if unbuildable[i] or ground[i]>=0 or sites.has(i) or (check_fog and not seen[i]):
			return "Site is obstructed or unexplored."
		var creep := field_covers(team,i,false)
		var needs_creep: bool=options(team).terrain==2 if profiles.has(team) else t.race==Rules.ZERG
		if not landing and needs_creep and kind!=(profiles[team].hq if profiles.has(team) else 131) and not creep:
			return "Build on creep."
		if not needs_creep and creep:
			return "Creep obstructs this site."
	if t.depot and not landing:
		for b in actors:
			if b.hp>0 and b.resource and distance(b.cell,{"cell":at,"type":kind})<3:
				return "Too close to resources."
	return ""

func build(worker: int,kind: int,at: int) -> bool:
	if not live(worker) or not valid(at):
		return fail("Select a worker and a site.")
	var a: Dictionary=actors[worker]
	if a.illusion or a.disabled or Powers.blocked(a) or kind not in buildable(a):
		return fail("This worker cannot construct that building.")
	if not qualified(a.team,kind):
		return false
	if gas_site(a.team,kind) and live(ground[at]):
		at=actors[ground[at]].cell
	var error := site_error(a.team,kind,at,a.team==player)
	if error!="":
		return fail(error)
	if not pay(a.team,kind):
		return false
	set_order(a,"build",at)
	plans[worker]={"type":kind,"cell":at}
	for i in cells(footprint(kind,at)):
		sites[i]=worker
	nav_revision+=1
	return true

func release_site(id: int,repay: bool) -> void:
	var plan: Dictionary=plans[id]
	for i in cells(footprint(plan.type,plan.cell)):
		sites.erase(i)
	if repay:
		refund(actors[id].team,plan.type,100)
	plans.erase(id)
	nav_revision+=1

func start_site(a: Dictionary) -> void:
	var plan: Dictionary=plans[a.id]
	if not approach(a,plan):
		if a.stuck>12:
			finish(a)
		return
	var kind: int=plan.type
	var at: int=plan.cell
	release_site(a.id,false)
	if site_error(a.team,kind,at,false)!="":
		refund(a.team,kind,100)
		finish(a)
		return
	var stock := -1
	if gas_site(a.team,kind):
		var geyser: Dictionary=actors[ground[at]]
		stock=geyser.stock
		remove_actor(geyser)
	var id := spawn(kind,a.team,at,stock)
	var b: Dictionary=actors[id]
	b.left=b.data.time
	b.hp=maxi(256,b.hp/10)
	b.shield=b.shield/10
	if construction(a.team,kind)==0:
		set_order(a,"construct",-1,id)
		b.builder=a.id
	elif construction(a.team,kind)==2:
		remove_actor(a)
	else:
		finish(a)
	recount()

func attached(a: Dictionary,kind: int) -> bool:
	for b in actors:
		if b.hp>0 and b.parent==a.id and b.type==kind and not b.left:
			return true
	return false

func convert(id: int,kind: int) -> bool:
	if not live(id):
		return false
	var a: Dictionary=actors[id]
	if a.illusion or a.lifted or a.detached or Powers.blocked(a) or a.hidden or a.left or not a.research.is_empty() or not a.queue.is_empty() or not qualified(a.team,kind):
		return false
	var lurker: bool=a.type==38 and kind==103 and not a.burrowed and level(a.team,Cargo.Book.FIRST+Cargo.Book.TECH+32)>0
	if lurker or kind in Rules.MORPH.get(a.type,[]):
		if not pay(a.team,kind,maxi(0,types[kind].supply-a.data.supply)):
			return false
		set_order(a,"morph")
		a.left=types[kind].time
		a.morph=kind
		recount()
		return true
	if kind not in Rules.ADDON.get(a.type,[]):
		return false
	for b in actors:
		if b.hp>0 and b.parent==id:
			return fail("An add-on already occupies this socket.")
	var rect := footprint(a.type,a.cell)
	var at := cell(rect.end+Vector2i(1,-1))
	var error := site_error(a.team,kind,at,false)
	if error!="":
		return fail(error)
	if not pay(a.team,kind):
		return false
	var b: Dictionary=actors[spawn(kind,a.team,at)]
	b.parent=id
	b.left=b.data.time
	b.hp=b.hp/10
	return true

func cancel(id: int) -> bool:
	if not live(id):
		return false
	var a: Dictionary=actors[id]
	if plans.has(id):
		finish(a)
	elif a.morph>=0:
		refund(a.team,a.morph,75)
		a.morph=-1
		a.left=0
		finish(a)
	elif a.left:
		if a.tunnel<0:
			refund(a.team,a.type,75)
		elif live(a.tunnel):
			actors[a.tunnel].tunnel=-1
			a.tunnel=-1
		if construction(a.team,a.type)==2 and a.type!=134:
			spawn(profiles[a.team].worker if profiles.has(a.team) else 41,a.team,a.cell)
		remove_actor(a)
	elif not a.queue.is_empty():
		var q: Dictionary=a.queue.pop_back()
		refund(a.team,q.kind,75 if a.type==Rules.LARVA else 100)
		if a.type==Rules.LARVA:
			remove_actor(a)
	else:
		return false
	recount()
	return true

func construct_tick(b: Dictionary) -> void:
	if b.morph>=0:
		b.left-=1
		if b.left==0:
			mark(b,false)
			b.type=b.morph
			b.morph=-1
			var d := type_for(b.team,b.type)
			b.hp=clampi(b.hp+(d.hp-b.data.hp)*256,256,d.hp*256)
			b.data=d
			mark(b,true)
			finish(b)
			recount()
		return
	if construction(b.team,b.type)==0 and b.parent<0:
		if not live(b.builder) or actors[b.builder].target!=b.id or distance(actors[b.builder].cell,b)>1:
			return
	elif b.parent>=0 and not live(b.parent):
		remove_actor(b)
		return
	var d: Dictionary=b.data
	# Award only this frame's construction HP, preserving any damage already taken.
	var before: int=d.time-b.left
	b.left-=1
	for k in ["hp","shield"]:
		var total: int=d[k]*256
		var missing := total-total/10
		b[k]=mini(total,b[k]+missing*(before+1)/d.time-missing*before/d.time)
	if b.left==0:
		if live(b.builder):
			finish(actors[b.builder])
		if b.type in Rules.HATCHERIES:
			b.larva_tick=LARVA_PERIOD
		recount()

func service(a: Dictionary) -> void:
	if not live(a.target):
		finish(a)
		return
	var b: Dictionary=actors[a.target]
	if not approach(a,b):
		return
	if a.order=="construct":
		if not b.left or (live(b.builder) and b.builder!=a.id):
			finish(a)
		else:
			b.builder=a.id
		return
	var d: Dictionary=b.data
	var amount := mini(d.hp*256-b.hp,maxi(1,d.hp*256/d.time))
	if amount<=0:
		finish(a)
		return
	var divisor: int=d.hp*256*4
	var m: int=a.repair_m+amount*d.cost
	var g: int=a.repair_g+amount*d.gas
	if credits[a.team]>=m/divisor and gas[a.team]>=g/divisor:
		credits[a.team]-=m/divisor
		gas[a.team]-=g/divisor
		a.repair_m=m%divisor
		a.repair_g=g%divisor
		b.hp+=amount

func remove_actor(a: Dictionary,killer:=-1,silent:=false,record:=true) -> void:
	if live(a.tunnel):
		var other: Dictionary=actors[a.tunnel]
		other.tunnel=-1
		a.tunnel=-1
		remove_actor(other,killer,silent,record)
	if powers!=null and a.data.get("liftable",false):
		for child in actors:
			if child.parent==a.id and child.data.building and not child.left:
				child.parent=-1
				child.detached=true
	if not a.wing.is_empty() or (a.type==73 and a.home>=0):
		Powers.release_wing(self,a)
	if a.illusion:
		record=false
	if campaign_runtime!=null and record and not a.resource:
		campaign_runtime.died(a.team,a.type,killer)
	if not silent and (a.data.has("id") or (a.type<228 and not a.resource)) and revealed(a):
		effect.emit(a.type,"death",a.cell,a.facing)
	a.research={}
	if a.carrier>=0:
		Cargo.detach(self,a)
	a.hp=0
	mark(a,false)
	if not a.passengers.is_empty():
		Cargo.unload(self,a.id,true,killer,silent)
	reset_order(a)
	selected.erase(a.id)
	if live(a.builder):
		finish(actors[a.builder])
	if not silent and gas_site(a.team,a.type):
		spawn(Rules.GEYSER,NEUTRAL,a.cell,a.stock)
	recount()
