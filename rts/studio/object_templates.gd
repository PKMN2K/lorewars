# SPDX-License-Identifier: MIT
# Read-only stat templates. A copy receives a fresh project ID and no native
# sprite, special behavior, data path or cartridge reference.
extends RefCounted
const Catalog := preload("res://catalog.gd")
const Rules := preload("res://runtime/rules.gd")

static func attack(row: Dictionary,gun: Dictionary) -> void:
	row.damage=clampi(gun.damage,1,250)
	row.damage_type=clampi(gun.kind-1,0,2)
	row.hits=clampi(gun.hits,1,8)
	row.delay=clampi(roundi(gun.delay/2.4),1,80)
	row.range=clampi(ceili(gun.range/32.0),1,15)

static func from_map(art,sections: Dictionary) -> Array:
	var types := Rules.from_tables(art) if art!=null else Rules.basic()
	Rules.overrides(types,sections)
	var rows := []
	var guns := {}
	for id in types:
		var src: Dictionary=types[id]
		if src.race<0 or id>=215:
			continue
		var role := 2 if src.building else 1 if src.flying else 0
		var row := Catalog.definition(-2-rows.size(),role,true)
		row.name=src.name.left(16) if not src.name.strip_edges().is_empty() else "Type %d"%id
		row.producer=Rules.WORKER[src.race] if src.building else Rules.BASE[src.race]
		row.body=clampi(src.size-1,0,2)
		for field in ["hp","sight","speed","shield","armor","time","cost","gas"]:
			row[field]=clampi(src[field],Catalog.STATS[field][0],Catalog.STATS[field][1])
		row.capacity=clampi(ceili(src.capacity/2.0),0,200)
		row.supply=0 if src.building else clampi(ceili(src.supply/2.0),0,200)
		row.targets=0
		rows.append(row)
		for key in ["ground","air"]:
			var gun: Dictionary=src[key]
			if gun.is_empty() or not gun.damage:
				continue
			if row.targets==0:
				attack(row,gun)
			var flag := 1 if key=="ground" else 2
			row.targets|=flag
			var ref: int=gun.index if gun.index>=0 else -id-1
			if not guns.has(ref):
				var w := Catalog.weapon(-2-rows.size())
				w.name=row.name.left(11)+" shot"
				w.targets=0
				attack(w,gun)
				w.minimum=clampi(gun.min/32,0,w.range-1)
				guns[ref]=w
				rows.append(w)
			guns[ref].targets|=flag
	return rows
