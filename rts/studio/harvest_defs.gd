# SPDX-License-Identifier: MIT
# A physical deposit is shared. How much a worker carries and what a team pays
# are properties of the race. Only authored resource IDs use the catalog space.
extends RefCounted

const MINERAL := 0
const GAS := 1
const MAX_EXTRA := 4
const MAX_NODES := 512
const DEFAULT := {"ore":1500,"gas":5000,"extra":[]}
const COLORS := ["ffbd52","c599ff","fa808c","7ee582","90e4ff","ff9ad5"]
const COLOR_NAMES := ["Amber","Violet","Coral","Lime","Ice","Rose"]
const LIMITS := {"load":999,"ticks":3600,"auto":200,"tail":999,"start":99999}

static func enabled(doc: Dictionary) -> bool:
	if doc.has("economy"):
		return true
	for f in doc.get("factions",[]):
		if f.has("harvest"):
			return true
	# Resource triggers can also target minerals or gas on an unmodified map.
	for r in doc.get("mission",{}).get("rules",[]):
		for row in r.conditions+r.actions:
			if row.op in ["balance","grant"]:
				return true
	return false

static func standard(scenario: bool) -> Dictionary:
	return {"minerals":50 if scenario else 90,"gas":0}

static func read_standard(raw: Variant,doc: Dictionary) -> Dictionary:
	if not raw is Dictionary or not valid_number(raw.get("minerals"),0,99999) or not valid_number(raw.get("gas"),0,99999):
		return {}
	var result := {"minerals":int(raw.minerals),"gas":int(raw.gas)}
	if raw.has("harvest"):
		result.harvest=read_rules(raw.harvest,doc)
		if result.harvest.is_empty():
			return {}
		var ids := {}
		for t in doc.types+doc.upgrades:
			ids[t.id]=true
		for rule in result.harvest:
			for pair in rule.costs:
				if not ids.has(pair[0]):
					return {}
	return result

static func defaults(id: int) -> Dictionary:
	return {"id":id,"load":8,"ticks":37 if id==GAS else 80,"tail":2 if id==GAS else 0,
		"auto":3 if id==GAS else 200 if id==MINERAL else 1,"start":0,"costs":[]}

static func lookup(f: Dictionary,id: int) -> Dictionary:
	for rule in f.get("harvest",[]):
		if rule.id==id:
			return rule
	return defaults(id)

static func extra(doc: Dictionary) -> Array:
	return doc.get("economy",DEFAULT).extra

static func names(doc: Dictionary) -> Dictionary:
	var result := {MINERAL:"Minerals",GAS:"Gas"}
	for r in extra(doc):
		result[r.id]=r.name
	return result

static func valid_number(v: Variant,lo: int,hi: int) -> bool:
	return (v is int or v is float) and is_finite(v) and v>=lo and v<=hi and int(v)==v

static func read_economy(raw: Variant,used: Dictionary,next_id: int) -> Dictionary:
	if not raw is Dictionary or not raw.get("extra") is Array or raw.extra.size()>MAX_EXTRA:
		return {}
	var result := DEFAULT.duplicate(true)
	for field in ["ore","gas"]:
		if not valid_number(raw.get(field),1,999999):
			return {}
		result[field]=int(raw[field])
	var taken := ["ore","mineral","minerals","gas","vespene","vespene gas"]
	var points := {}
	for item in raw.extra:
		if not item is Dictionary or not valid_number(item.get("id"),65536,next_id-1) or used.has(int(item.id)):
			return {}
		if not item.get("name") is String or item.name.strip_edges()=="" or item.name.length()>16 or item.name!=item.name.strip_edges() or item.name.to_lower() in taken:
			return {}
		for c in item.name.length():
			if item.name.unicode_at(c)<32:
				return {}
		if not valid_number(item.get("stock"),1,999999) or not valid_number(item.get("tint"),0,COLORS.size()-1):
			return {}
		if not item.get("nodes") is Array or points.size()+item.nodes.size()>MAX_NODES:
			return {}
		var r := {"id":int(item.id),"name":item.name,"stock":int(item.stock),"tint":int(item.tint),"nodes":[]}
		taken.append(item.name.to_lower())
		used[r.id]=true
		for xy in item.nodes:
			if not xy is Array or xy.size()!=2 or not valid_number(xy[0],0,255) or not valid_number(xy[1],0,255):
				return {}
			var p := Vector2i(int(xy[0]),int(xy[1]))
			if points.has(p):
				return {}
			points[p]=true
			r.nodes.append([p.x,p.y])
		result.extra.append(r)
	return result

static func read_rules(raw: Variant,doc: Dictionary) -> Array:
	if not raw is Array or raw.is_empty() or raw.size()>MAX_EXTRA+2:
		return []
	var clean := []
	var remaining := names(doc)
	for row in raw:
		if not row is Dictionary or not valid_number(row.get("id"),0,2147483646) or not remaining.has(int(row.id)):
			return []
		var id := int(row.id)
		remaining.erase(id)
		var rule := defaults(id)
		for key in LIMITS:
			if not valid_number(row.get(key),1 if key=="ticks" else 0,LIMITS[key]):
				return []
			rule[key]=int(row[key])
		if (id!=GAS and rule.tail) or (id<2 and rule.start):
			return []
		if not row.get("costs") is Array or row.costs.size()>512 or (id<2 and not row.costs.is_empty()):
			return []
		var seen := {}
		for pair in row.costs:
			if not pair is Array or pair.size()!=2 or not valid_number(pair[0],0,2147483646) or not valid_number(pair[1],1,99999) or seen.has(int(pair[0])):
				return []
			seen[int(pair[0])]=true
			rule.costs.append([int(pair[0]),int(pair[1])])
		clean.append(rule)
	return clean

static func price_problem(f: Dictionary) -> String:
	var allowed := {}
	for m in f.members:
		allowed[m[0]]=true
	for id in f.research:
		allowed[id]=true
	for rule in f.get("harvest",[]):
		for pair in rule.costs:
			if not allowed.has(pair[0]):
				return "Clear the resource cost for #"+str(pair[0])+" or restore it to the roster."
	return ""

static func node_at(doc: Dictionary,p: Vector2i) -> Dictionary:
	for r in extra(doc):
		if [p.x,p.y] in r.nodes:
			return r
	return {}
