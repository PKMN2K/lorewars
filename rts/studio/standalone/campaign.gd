# SPDX-License-Identifier: MIT
# Campaign routes live alongside map snapshots. A checkpoint is always the
# state BEFORE a mission, so a restart cannot double-apply research or rewards.
extends RefCounted
const Movies := preload("res://runtime/movie_bank.gd")
const Model := preload("res://model.gd")
const LIMIT := 16
const MAX_FILE := 65*1024*1024
const MAX_SAVE := 8*1024*1024

static func chapter() -> Dictionary:
	return {"briefing":"","dialogue":"","win":-1,"lose":-1,"switch":0,"alternate":-1,
		"research":true,"heroes":[]}

static func valid_text(s: Variant,limit: int) -> bool:
	if not s is String or s.length()>limit:
		return false
	for i in s.length():
		if s.unicode_at(i)<32 and s.unicode_at(i)!=10:
			return false
	return true

static func validate(raw: Variant,count: int) -> Array:
	if not raw is Array or count<1 or count>LIMIT or raw.size()!=count:
		return []
	var clean := []
	for r in raw:
		if not r is Dictionary or not valid_text(r.get("briefing"),360) or not valid_text(r.get("dialogue"),400):
			return []
		if not r.get("research") is bool or not r.get("heroes") is Array or r.heroes.size()>8:
			return []
		var c := chapter()
		c.briefing=r.briefing
		c.dialogue=r.dialogue
		c.research=r.research
		for k in ["win","lose","alternate","switch"]:
			if not Model.integer(r.get(k),0 if k=="switch" else -1,32 if k=="switch" else count-1):
				return []
			c[k]=int(r[k])
		for id in r.heroes:
			if not Model.integer(id,1,Model.Catalog.LAST) or int(id) in c.heroes:
				return []
			c.heroes.append(int(id))
		clean.append(c)
	return clean

static func content(doc: Dictionary) -> Dictionary:
	return doc.patch.objects if doc.has("pc_version") else doc

static func choices(project: Dictionary) -> Dictionary:
	var doc := content(project)
	var counts := {}
	for row in doc.units:
		if row[1]==0:
			counts[row[0]]=counts.get(row[0],0)+1
	var result := {}
	for t in doc.types:
		if t.role<2 and counts.get(t.id)==1:
			result[t.id]=t.name
	return result

static func issue(routes: Array,projects: Array) -> String:
	if validate(routes,projects.size()).is_empty():
		return "Check route links, hero selections and text lengths."
	var seen := {}
	var stack := [0]
	while not stack.is_empty():
		var i: int=stack.pop_back()
		if i<0 or seen.has(i):
			continue
		seen[i]=true
		var c: Dictionary=routes[i]
		var allowed := choices(projects[i])
		for id in c.heroes:
			if not allowed.has(id):
				return "Choose a hero placed once on Blue in "+projects[i].name+"."
		stack.append(c.win)
		stack.append(c.lose)
		if c.switch:
			var found := false
			for r in content(projects[i]).get("mission",{}).get("rules",[]):
				for a in r.actions:
					if r.enabled and a.op=="switch" and a.slot==c.switch and a.state:
						found=true
			if not found:
				return "%s needs an F12 action to turn switch %d on."%[projects[i].name,c.switch]
			stack.append(c.alternate)
	for i in projects.size():
		if not seen.has(i):
			return "No route leads to "+projects[i].name+"."
	var ends := {-1:true}
	for pass_id in routes.size():
		for i in routes.size():
			var c: Dictionary=routes[i]
			if ends.has(c.win) or (c.switch and ends.has(c.alternate)) or (c.lose>=0 and ends.has(c.lose)):
				ends[i]=true
	for i in routes.size():
		if not ends.has(i):
			return "No route can finish the campaign from "+projects[i].name+"."
	return ""

static func remap(routes: Array,order: Array) -> Array:
	var result := []
	for index in order:
		var c: Dictionary=routes[index].duplicate(true)
		for key in ["win","lose","alternate"]:
			c[key]=order.find(c[key])
		result.append(c)
	return result

static func write_checked(path: String,data: Dictionary,limit: int) -> bool:
	var payload := Movies.encode(data,limit) if data.has("projects") else JSON.stringify(data).to_utf8_buffer()
	if payload.is_empty() or (not data.has("projects") and payload.size()>limit):
		return false
	var tmp := path+".tmp-"+str(Time.get_ticks_usec())
	var out := FileAccess.open(tmp,FileAccess.WRITE)
	if not out:
		return false
	var ok := out.store_buffer(payload)
	out.close()
	if ok and FileAccess.get_file_as_bytes(tmp)==payload and DirAccess.rename_absolute(tmp,path)==OK:
		return true
	DirAccess.remove_absolute(tmp)
	return false

static func read(path: String,limit: int) -> Dictionary:
	var file := FileAccess.open(path,FileAccess.READ)
	if limit==MAX_FILE:
		return Movies.read(file,limit,Movies.MAX_BANK)
	if not file or file.get_length()>limit:
		return {}
	var parser := JSON.new()
	if parser.parse(file.get_as_text())!=OK:
		return {}
	var parsed: Variant=parser.data
	return parsed if parsed is Dictionary else {}

static func key(t: Dictionary) -> String:
	return str(t.id)+"/"+t.name

static func research_key(u: Dictionary) -> String:
	return key(u)+"/"+str(u.target)+"/"+str(u.effect)

static func capture(sim,route: Dictionary,previous: Dictionary) -> Dictionary:
	var carry := previous.duplicate(true)
	if route.research:
		for id in sim.levels.get(sim.player,{}):
			var u: Dictionary=sim.upgrades[id]
			if u.has("pc"):
				continue
			carry.tech[research_key(u)]=sim.level(sim.player,id)
	else:
		carry.tech.clear()
	for id in route.heroes:
		var tag := key(sim.types[id])
		carry.heroes.erase(tag)
		for a in sim.actors:
			if a.team==sim.player and a.type==id:
				if a.hp>0:
					carry.heroes[tag]=[a.hp,a.shield,a.energy]
				break
	return carry

static func restore(sim,carry: Dictionary) -> void:
	if carry.is_empty():
		return
	for u in sim.upgrades.values():
		if u.has("pc"):
			continue
		if sim.profiles.has(sim.player) and u.id not in sim.profiles[sim.player].research:
			continue
		var n: int=mini(u.levels,carry.tech.get(research_key(u),0))
		for i in n:
			sim.apply_level(sim.player,u,i+1)
	var restored := {}
	for a in sim.actors:
		if a.team!=sim.player or a.type not in carry.units or restored.has(a.type):
			continue
		restored[a.type]=true
		var stats: Array=carry.heroes.get(key(a.data),[])
		if not stats.is_empty():
			a.hp=mini(stats[0],a.data.hp*256)
			a.shield=mini(stats[1],a.data.shield*256)
			a.energy=mini(stats[2],a.data.get("energy_max",0))

static func initial() -> Dictionary:
	return {"current":0,"complete":false,"unlocked":{"0":{"tech":{},"heroes":{}}}}

static func advance(progress: Dictionary,routes: Array,index: int,sim) -> Dictionary:
	if sim.winner<0 or index!=progress.current or progress.complete:
		return progress
	var route: Dictionary=routes[index]
	var won: bool=sim.winner==sim.player
	var dest: int=route.win if won else route.lose
	if won and route.switch and sim.mission!=null and sim.mission.switches.get(route.switch,0):
		dest=route.alternate
	var next := progress.duplicate(true)
	if dest==-1:
		next.complete=won
		return next
	next.current=dest
	var previous: Dictionary=progress.unlocked[str(index)]
	next.unlocked[str(dest)]=capture(sim,route,previous) if won else previous.duplicate(true)
	return next

static func load_progress(path: String,count: int) -> Dictionary:
	var data := read(path,MAX_SAVE)
	if not Model.integer(data.get("current"),0,count-1) or not data.get("complete") is bool or not data.get("unlocked") is Dictionary:
		return {}
	var result := initial()
	result.current=int(data.current)
	result.complete=data.complete
	if not data.unlocked.has("0") or not data.unlocked.has(str(result.current)):
		return {}
	for k in data.unlocked:
		if not k is String or k!=str(k.to_int()) or k.to_int()<0 or k.to_int()>=count:
			return {}
		var item: Variant=data.unlocked[k]
		if not item is Dictionary or not item.get("tech") is Dictionary or not item.get("heroes") is Dictionary:
			return {}
		var state := {"tech":{},"heroes":{}}
		for tag in item.tech:
			if not valid_text(tag,80) or not Model.integer(item.tech[tag],1,20):
				return {}
			state.tech[tag]=int(item.tech[tag])
		for tag in item.heroes:
			var stats: Variant=item.heroes[tag]
			if not valid_text(tag,40) or not stats is Array or stats.size()!=3 or stats.any(func(v): return not Model.integer(v,0,9999*256)) or stats[0]==0:
				return {}
			state.heroes[tag]=stats.map(func(v): return int(v))
		result.unlocked[k]=state
	return result
