# SPDX-License-Identifier: MIT
# Native scenario slots. Keep the wire format and allocation order in sync with rombuild.py.
extends RefCounted
const M := preload("res://model.gd")
const SIZES := {"UNIS":4048,"UNIx":4168}
const LOW := [0,1,0,0,1,0,0]
const HIGH := [227,65535,65535,255,65535,65535,65535]
const FIELDS := ["hp","shield","armor","time","cost","gas"]

static func supported(base: Dictionary) -> bool:
	var found := false
	for key in SIZES:
		if base.has(key):
			if base[key].size()!=SIZES[key]:
				return false
			found=true
	return found

static func free_names(data: PackedByteArray, start: int, table: PackedByteArray) -> Array:
	if table.size()<2 or table.size()>65535:
		return []
	var n := table.decode_u16(0)
	var header := 2+n*2
	if header>table.size():
		return []
	# Even unaligned references in unknown sections reserve an ID.
	var used := PackedByteArray()
	used.resize(65536)
	for i in range(start-1):
		used[data.decode_u16(i)]=1
	for i in range(start+table.size(),data.size()-1):
		used[data.decode_u16(i)]=1
	var available := []
	for sid in range(1,n+1):
		var p := table.decode_u16(2*sid)
		if not used[sid] and p>=header and p<table.size() and table[p]==0:
			available.append(sid)
	return available

static func valid_name(label: Variant) -> bool:
	if not label is String or label.length()>22 or label!=label.strip_edges():
		return false
	for i in label.length():
		if label.unicode_at(i)<32 or label.unicode_at(i)>126:
			return false
	return true

static func prepare(base: Dictionary, edits: Variant, available: Array) -> Dictionary:
	if not edits is Array or edits.size()>228 or (not edits.is_empty() and not supported(base)):
		return {"error":"This map has no supported unit settings."}
	var rows := {}
	var ids := []
	for item in edits:
		if not item is Array or item.size()!=8 or not valid_name(item[7]):
			return {"error":"Use up to 22 printable ASCII characters for a name."}
		var row := []
		for k in 7:
			if not M.integer(item[k],LOW[k],HIGH[k]):
				return {"error":"Unit values are outside the native range."}
			row.append(int(item[k]))
		if rows.has(row[0]):
			return {"error":"Duplicate native unit."}
		row.append(item[7])
		rows[row[0]]=row
		ids.append(row[0])
	ids.sort()
	var play := base.duplicate()
	for key in ["UNIS","UNIx","STR "]:
		if base.has(key):
			play[key]=base[key].duplicate()
	var names: PackedByteArray = play.get("STR ",PackedByteArray())
	var remaining := available.size()
	for id in ids:
		var r: Array = rows[id]
		var sid := 0
		if not r[7].is_empty():
			remaining-=1
			if remaining<0 or names.size()+r[7].length()+1>65535:
				return {"error":"No safe space for another map name. Clear the custom name."}
			sid=available[remaining]
			names.encode_u16(sid*2,names.size())
			names.append_array(r[7].to_ascii_buffer())
			names.append(0)
		for key in SIZES:
			if not play.has(key):
				continue
			var d: PackedByteArray = play[key]
			d[id]=0
			d.encode_u32(228+id*4,r[1]*256)
			d.encode_u16(1140+id*2,r[2])
			d[1596+id]=r[3]
			d.encode_u16(1824+id*2,r[4])
			d.encode_u16(2280+id*2,r[5])
			d.encode_u16(2736+id*2,r[6])
			if sid:
				d.encode_u16(3192+id*2,sid)
	return {"rows":rows,"play":play}
