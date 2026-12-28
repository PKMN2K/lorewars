# SPDX-License-Identifier: MIT
# The mission format is an allowlist of data operations, never executable scripts.
extends RefCounted

const Rules := preload("res://runtime/rules.gd")
const MAX_RULES := 32
const MAX_ROWS := 8
const MAX_SPAWNS := 512
const EVENTS := {"start":"Map starts","after":"At elapsed time","every":"Every interval",
	"when":"First time conditions pass","edge":"Each time conditions become true"}
const CONDITIONS := {"balance":"Resource balance","units":"Unit count","area":"Units in area","lost":"Units lost","minerals":"Minerals",
	"gas":"Gas","elapsed":"Elapsed seconds","upgrade":"Research level","flag":"Switch state"}
const ACTIONS := {"grant":"Grant resource","objective":"Set objective","complete":"Complete objective","message":"Show message",
	"give":"Give resources","spawn":"Reinforcements","ping":"Minimap ping","switch":"Set switch",
	"win":"Victory","lose":"Defeat"}
const FIELDS := {
	"balance":["team","resource","cmp","amount"],"grant":["team","resource","amount"],
	"units":["team","kind","cmp","count"],"area":["team","kind","cmp","count","radius","x","y"],
	"lost":["team","kind","cmp","count"],"minerals":["team","cmp","amount"],"gas":["team","cmp","amount"],
	"elapsed":["cmp","seconds"],"upgrade":["team","tech","cmp","level"],"flag":["slot","state"],
	"objective":["slot","text"],"complete":["slot"],"message":["duration","text"],
	"give":["team","minerals","gas"],"spawn":["team","kind","count","x","y","advance","tx","ty"],
	"ping":["x","y"],"switch":["slot","state"],"win":[],"lose":[]}
const COMPARISONS := ["At least","Exactly","At most"]
const GROUPS := {-1:"Any unit or building",-2:"Mobile units",-3:"Buildings",-4:"Headquarters"}
const LIMITS := {"cmp":[0,2],"amount":[0,999999],"minerals":[0,99999],"gas":[0,99999],
	"radius":[0,32],"seconds":[0,86400],"duration":[1,60],"state":[0,1],"advance":[0,1],
	"level":[0,20]}
const NAMES := {"resource":"Resource","team":"Owner","kind":"Unit type","tech":"Upgrade","cmp":"Comparison","seconds":"Seconds",
	"duration":"Seconds on screen","slot":"Slot","count":"Count","amount":"Amount","level":"Level",
	"radius":"Radius in tiles","x":"X","y":"Y","tx":"Target X","ty":"Target Y","advance":"Orders",
	"state":"State","minerals":"Minerals","gas":"Gas","text":"Text"}

static func bounds(op: String,key: String,dims: Vector2i,scenario: bool) -> Array:
	match key:
		"count": return [1,24] if op=="spawn" else [0,9999]
		"team": return [-1,7] if scenario else [0,1]
		"slot": return [1,32] if op in ["switch","flag"] else [1,4]
		"x","tx": return [0,dims.x-1]
		"y","ty": return [0,dims.y-1]
	return LIMITS[key]

static func rule(label: String) -> Dictionary:
	return {"name":label,"enabled":true,"event":"start","seconds":10,"any":false,
		"conditions":[],"actions":[{"op":"message","duration":5,"text":"Mission started."}]}

static func choices(doc: Dictionary,scenario: bool,mobile: bool) -> Dictionary:
	var kinds := {} if mobile else GROUPS.duplicate()
	for unit in doc.types:
		if not mobile or unit.role<2:
			kinds[unit.id]=unit.name
	if scenario:
		var db := Rules.basic()
		for id in db:
			if id in [35,176,177,178,188]:
				continue
			var base: Dictionary=db[id]
			if not mobile or not base.building:
				kinds[id]=base.name
	return kinds

static func uses(doc: Dictionary,id: int) -> bool:
	for r in doc.get("mission",{}).get("rules",[]):
		for row in r.conditions+r.actions:
			if row.get("kind")==id or row.get("tech")==id or row.get("resource",-1)==id and id>=65536:
				return true
	return false

static func number(n: Variant,lo: int,hi: int) -> bool:
	return (n is int or n is float) and n>=lo and n<=hi and int(n)==n

static func valid_text(s: Variant,limit: int) -> bool:
	if not s is String or s.length()>limit or s.strip_edges().is_empty():
		return false
	for c in s.length():
		if s.unicode_at(c)<32:
			return false
	return true

static func read_row(raw: Variant,ops: Dictionary,refs: Dictionary,dims: Vector2i,scenario: bool) -> Dictionary:
	if not raw is Dictionary or not raw.get("op") is String or not ops.has(raw.op):
		return {}
	var row := {"op":raw.op}
	for key in FIELDS[raw.op]:
		var v: Variant=raw.get(key)
		if key=="text":
			if not valid_text(v,96):
				return {}
			row.text=v
		elif key in ["kind","tech","resource"]:
			var ids: Dictionary=refs.mobile if raw.op=="spawn" else refs[key]
			if not number(v,-4,2147483646) or not ids.has(int(v)):
				return {}
			row[key]=int(v)
		else:
			var lim := bounds(raw.op,key,dims,scenario)
			if not number(v,lim[0],lim[1]):
				return {}
			row[key]=int(v)
	return row

static func validate(raw: Variant,doc: Dictionary,dims: Vector2i,scenario: bool) -> Dictionary:
	if not raw is Dictionary or not raw.get("scripted") is bool or not raw.get("rules") is Array:
		return {}
	if raw.rules.is_empty() or raw.rules.size()>MAX_RULES:
		return {}
	var refs := {"resource":preload("res://harvest_defs.gd").names(doc),"kind":choices(doc,scenario,false),"mobile":choices(doc,scenario,true),"tech":{}}
	for tech in doc.upgrades:
		refs.tech[tech.id]=true
	var clean := {"scripted":raw.scripted,"rules":[]}
	var ending := false
	for src in raw.rules:
		if not src is Dictionary or not valid_text(src.get("name"),40) or not src.get("event") is String or not EVENTS.has(src.event):
			return {}
		if not src.get("enabled") is bool or not src.get("any") is bool or not number(src.get("seconds"),1,86400):
			return {}
		if not src.get("conditions") is Array or not src.get("actions") is Array or src.actions.is_empty():
			return {}
		if src.event in ["when","edge"] and src.conditions.is_empty():
			return {}
		var r := rule(src.name)
		r.event=src.event
		r.enabled=src.enabled
		r.seconds=int(src.seconds)
		r.any=src.any
		for key in ["conditions","actions"]:
			if src[key].size()>MAX_ROWS:
				return {}
			r[key]=[]
			for item in src[key]:
				var row := read_row(item,CONDITIONS if key=="conditions" else ACTIONS,refs,dims,scenario)
				if row.is_empty():
					return {}
				r[key].append(row)
				if row.op in ["win","lose"]:
					if r.actions.size()!=src.actions.size():
						return {}
					ending=ending or r.enabled
		clean.rules.append(r)
	return clean if not raw.scripted or ending else {}
