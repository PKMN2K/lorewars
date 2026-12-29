# SPDX-License-Identifier: MIT
# Work on a byte-for-byte copy. Preserve section order, triggers, strings,
# placement relations, flags and every other field the editor does not own.
extends RefCounted

const L := preload("res://chk_layout.gd")
var editor_tiles := -1
var fog_start := -1
var fog := PackedByteArray()
var original_fog := PackedByteArray()
var locations_start := -1
var locations := []
var original_locations := []
const MAX_PLACED := 700
const MAX_FILE := 8 * 1024 * 1024
const Catalog := preload("res://catalog.gd")
var objects := Catalog.empty()
const M := preload("res://model.gd")
var source := PackedByteArray()
var digest := ""
var width := 0
var height := 0
var tileset := 0
var tile_start := 0
var unit_start := 0
var tiles := PackedInt32Array()
var units := []
var original_tiles := PackedInt32Array()
var original_units := []
var title := ""
var member := ""
var portraits := preload("res://runtime/pc_portraits.gd").new()
var films := {}
var music := {}
var first_intro := ""
var audio_packet := {}
var audio_streams := {}
var game_sections := {}
const Retail := preload("res://retail.gd")
var base_sections := {}
var retail := {}
var section_offsets := {}
var available_names := []

func set_retail(edits: Variant) -> String:
	var result := Retail.prepare(base_sections,edits,available_names)
	if result.has("error"):
		return result.error
	retail=result.rows
	game_sections=result.play
	return ""


static func fingerprint(data: PackedByteArray) -> String:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(data)
	return ctx.finish().hex_encode()

func load_data(data: PackedByteArray, display_name: String, entry := "") -> String:
	if data.is_empty() or data.size() > MAX_FILE:
		return "Map exceeds the 8 MiB limit or is empty."
	var play := {}
	var offsets := {}
	var lengths := {}
	var opening_records := PackedByteArray()
	var pos := 0
	var count := 0
	while pos < data.size():
		count += 1
		if count > 65536 or pos + 8 > data.size():
			return "Bad map header."
		var tag := data.slice(pos,pos+4).get_string_from_ascii()
		var size := data.decode_u32(pos+4)
		pos += 8
		if size > data.size() - pos:
			return "Map section extends past the file."
		if tag in ["VER ", "DIM ", "ERA ", "UNIT", "MTXM", "TILE", "MRGN", "MASK", "UNIS", "UNIx", "STR "]:
			if offsets.has(tag):
				return "Layered sections are unsupported."
			offsets[tag] = pos
			lengths[tag] = size
		if tag in ["SIDE","OWNR","FORC","UNIS","UNIx","PUNI","PTEC","PTEx","UPGR","PUPx","TECS","TECx","UPGS","UPGx","TRIG","STR ","UPRP"]:
			play[tag] = data.slice(pos,pos+size) if tag!="TRIG" else size
		if tag=="MBRF" and size>0 and size%2400==0 and size<=16*2400:
			play.briefing_records=data.slice(pos,pos+size)
		if tag=="TRIG" and (entry.begins_with("SC-C") or entry.begins_with("BW-C")):
			opening_records.append_array(data.slice(pos,pos+size))
		pos += size
	if not opening_records.is_empty():
		play.opening_records=opening_records
	if lengths.get("DIM ") != 4 or lengths.get("ERA ",2) != 2 or lengths.get("VER ",2) != 2:
		return "Missing dimensions or invalid map version."
	var w := data.decode_u16(offsets["DIM "])
	var h := data.decode_u16(offsets["DIM "]+2)
	var unit_bytes := int(lengths.get("UNIT",0))
	if w < 1 or h < 1 or w > 256 or h > 256 or lengths.get("MTXM") != w*h*2:
		return "Expected a complete 1 to 256 tile map."
	if unit_bytes % L.UNIT_SIZE or unit_bytes > L.UNIT_SIZE*16384:
		return "Invalid unit section."
	var location_length := int(lengths.get("MRGN",0))
	if location_length % L.LOCATION_SIZE or location_length > 255*L.LOCATION_SIZE:
		return "Unsupported location section."
	var native := {}
	if ClassDB.class_exists("RTSScenario"):
		var reader: Object = ClassDB.instantiate("RTSScenario")
		native = reader.decode_chk(data)
		if native.has("error"):
			return native.error
	objects = Catalog.empty()
	portraits.install({})
	films={}
	music={}
	first_intro=""
	audio_packet={}
	audio_streams={}
	base_sections=play
	section_offsets=offsets
	available_names=Retail.free_names(data,offsets["STR "],play["STR "]) if play.has("STR ") else []
	set_retail([])
	width = w
	height = h
	source = data.duplicate()
	title = display_name
	member = entry
	digest = fingerprint(data)
	tile_start = offsets.MTXM
	unit_start = int(offsets.get("UNIT",0))
	tileset = (data.decode_u16(offsets["ERA "]) & 7) if offsets.has("ERA ") else 0
	if not native.is_empty():
		tiles = native.tiles
		units = native.placements
	else:
		tiles = PackedInt32Array()
		units = []
		for i in w*h:
			tiles.append(data.decode_u16(tile_start+i*2))
		for i in range(unit_start,unit_start+unit_bytes,L.UNIT_SIZE):
			units.append([data.decode_u16(i+L.UNIT_XC),data.decode_u16(i+L.UNIT_YC),data.decode_u16(i+L.UNIT_TYPE),data[i+L.UNIT_OWNER]])
	editor_tiles = offsets.TILE if lengths.get("TILE")==w*h*2 else -1
	fog_start = offsets.MASK if lengths.get("MASK")==w*h else -1
	fog = data.slice(fog_start,fog_start+w*h) if fog_start>=0 else PackedByteArray()
	original_fog = fog.duplicate()
	locations_start = int(offsets.get("MRGN",-1))
	locations = []
	if locations_start>=0:
		for i in range(locations_start,locations_start+location_length,L.LOCATION_SIZE):
			locations.append([data.decode_u32(i+L.LOCATION_LEFT),data.decode_u32(i+L.LOCATION_TOP),
				data.decode_u32(i+L.LOCATION_RIGHT),data.decode_u32(i+L.LOCATION_BOTTOM)])
	original_locations = locations.duplicate(true)
	original_tiles = tiles.duplicate()
	original_units = units.duplicate(true)
	return ""

func current() -> Dictionary:
	return {"retail":retail.duplicate(true),"objects":objects.duplicate(true),"tiles":tiles.duplicate(),"units":units.duplicate(true),"fog":fog.duplicate(),"locations":locations.duplicate(true)}

func restore(d: Dictionary) -> void:
	set_retail(d.get("retail",{}).values())
	objects = d.objects.duplicate(true)
	tiles = d.tiles.duplicate()
	units = d.units.duplicate(true)
	fog = d.fog.duplicate()
	locations = d.locations.duplicate(true)

func changes() -> Dictionary:
	var delta := {"version":3,"objects":objects.duplicate(true), "source_sha256":digest, "entry":member, "terrain":[], "units":[], "fog":[], "locations":[]}
	for i in fog.size():
		if fog[i]!=original_fog[i]:
			delta.fog.append([i,fog[i]])
	for i in locations.size():
		if locations[i]!=original_locations[i]:
			delta.locations.append([i]+locations[i])
	for i in tiles.size():
		if tiles[i] != original_tiles[i]:
			delta.terrain.append([i,tiles[i]])
	for i in original_units.size():
		if units[i] != original_units[i]:
			delta.units.append([i]+units[i])
	if units.size()>original_units.size():
		delta.version=4
		delta.added=units.slice(original_units.size()).duplicate(true)
	if not retail.is_empty():
		delta.version=5
		delta.retail=[]
		var ids := retail.keys()
		ids.sort()
		for id in ids:
			delta.retail.append(retail[id].duplicate())
	if objects.has("sprites"):
		delta.version=6
	if objects.has("abilities"):
		delta.version=7
	if objects.has("factions"):
		delta.version=8
	if objects.has("mission"):
		delta.version=9
	if Catalog.Extensions.enabled(objects):
		delta.version=10
	if Catalog.Harvest.enabled(objects):
		delta.version=11
	return delta

func apply_changes(doc: Variant) -> bool:
	if not doc is Dictionary or not M.integer(doc.get("version"),1,11) or doc.get("source_sha256") != digest or doc.get("entry","") != member:
		return false
	if not doc.get("terrain") is Array or not doc.get("units") is Array or doc.terrain.size() > tiles.size() or doc.units.size() > original_units.size():
		return false
	if doc.version==1 and doc.has("objects"):
		return false
	if doc.version==4 and doc.get("objects") is Dictionary and doc.objects.has("races"):
		doc=doc.duplicate(true)
		doc.objects=Catalog.Extensions.migrate(doc.objects)
		doc.version=10
	var next_objects := Catalog.empty() if doc.version==1 else Catalog.overlay(doc.get("objects"),width,height,mini(3,int(doc.version)))
	if next_objects.is_empty() or (doc.version==11)!=Catalog.Harvest.enabled(next_objects):
		return false
	if (doc.version<11 and (doc.version==10)!=Catalog.Extensions.enabled(next_objects)) or (doc.version<10 and (doc.version==9)!=next_objects.has("mission")):
		return false
	if doc.version<9 and (doc.version==8)!=next_objects.has("factions"):
		return false
	if doc.version<8 and (doc.version==7)!=next_objects.has("abilities"):
		return false
	if doc.version<7 and (doc.version==6)!=next_objects.has("sprites"):
		return false
	var next_tiles := original_tiles.duplicate()
	var next_units := original_units.duplicate(true)
	var seen := {}
	for row in doc.terrain:
		if not row is Array or row.size()!=2 or not M.integer(row[0],0,tiles.size()-1) or not M.integer(row[1],0,65535) or seen.has(int(row[0])):
			return false
		seen[int(row[0])] = true
		next_tiles[int(row[0])] = int(row[1])
	seen.clear()
	for row in doc.units:
		if not row is Array or row.size()!=5 or not M.integer(row[0],0,original_units.size()-1) or seen.has(int(row[0])):
			return false
		var idx := int(row[0])
		seen[idx] = true
		var limits := [width*32-1, height*32-1, 65535, 11]
		for k in 4:
			var limit := int(limits[k])
			if not M.integer(row[k+1],0,limit) and row[k+1] != original_units[idx][k]:
				return false
			next_units[idx][k] = int(row[k+1])
	if doc.version==4 or (doc.version>=5 and doc.has("added")):
		if unit_start<=0 or not doc.get("added") is Array or doc.added.is_empty() or original_units.size()+doc.added.size()>MAX_PLACED:
			return false
		for row in doc.added:
			if not row is Array or row.size()!=4 or not M.integer(row[0],0,width*32-1) or not M.integer(row[1],0,height*32-1) or not M.integer(row[2],0,227) or not M.integer(row[3],0,11):
				return false
			next_units.append([int(row[0]),int(row[1]),int(row[2]),int(row[3])])
	elif doc.has("added"):
		return false
	var next_fog := original_fog.duplicate()
	var next_locations := original_locations.duplicate(true)
	if not doc.get("fog",[]) is Array or not doc.get("locations",[]) is Array or doc.get("fog",[]).size()>fog.size() or doc.get("locations",[]).size()>locations.size():
		return false
	seen.clear()
	for row in doc.get("fog",[]):
		if not row is Array or row.size()!=2 or not M.integer(row[0],0,fog.size()-1) or not M.integer(row[1],0,255) or seen.has(int(row[0])):
			return false
		seen[int(row[0])] = true
		next_fog[int(row[0])] = int(row[1])
	seen.clear()
	for row in doc.get("locations",[]):
		if not row is Array or row.size()!=5 or not M.integer(row[0],0,locations.size()-1) or row[0]==63 or seen.has(int(row[0])):
			return false
		var idx := int(row[0])
		seen[idx] = true
		for k in 4:
			if not M.integer(row[k+1],0,(height if k%2 else width)*32):
				return false
			next_locations[idx][k] = int(row[k+1])
	if doc.version==5 or (doc.version>=6 and doc.has("retail")):
		if not doc.get("retail") is Array or doc.retail.is_empty():
			return false
	elif doc.has("retail"):
		return false
	if not set_retail(doc.get("retail",[])).is_empty():
		return false
	objects = next_objects
	fog = next_fog
	locations = next_locations
	tiles = next_tiles
	units = next_units
	return true

func encode() -> PackedByteArray:
	var result := source.duplicate()
	for i in tiles.size():
		if tiles[i]!=original_tiles[i]:
			result.encode_u16(tile_start + i*2, tiles[i])
			if editor_tiles>=0:
				result.encode_u16(editor_tiles + i*2, tiles[i])
	for i in fog.size():
		result[fog_start+i] = fog[i]
	for i in locations.size():
		if locations[i]!=original_locations[i]:
			for k in 4:
				result.encode_u32(locations_start+i*L.LOCATION_SIZE+k*4,locations[i][k])
	if not retail.is_empty():
		for key in Retail.SIZES:
			if game_sections.has(key):
				var bytes: PackedByteArray = game_sections[key]
				var offset: int = section_offsets[key]
				for i in bytes.size():
					result[offset+i]=bytes[i]
	if units.size()>original_units.size():
		var start := unit_start+original_units.size()*L.UNIT_SIZE
		var extra := PackedByteArray()
		extra.resize((units.size()-original_units.size())*L.UNIT_SIZE)
		var taken := {}
		for i in original_units.size():
			taken[source.decode_u32(unit_start+i*L.UNIT_SIZE)]=true
		var uid := 1
		for i in range(original_units.size(),units.size()):
			while taken.has(uid):
				uid+=1
			var pos := (i-original_units.size())*L.UNIT_SIZE
			var stock := 5000 if units[i][2]==188 else 1500 if units[i][2] in [176,177,178] else 0
			extra.encode_u32(pos,uid)
			extra.encode_u16(pos+L.UNIT_VALID_FIELD_FLAGS,23 if stock else 7)
			extra.encode_u32(pos+L.UNIT_RESOURCE_AMOUNT,stock)
			for field in [L.UNIT_HITPOINT_PERCENT,L.UNIT_SHIELD_PERCENT,L.UNIT_ENERGY_PERCENT]:
				extra[pos+field]=100
			uid+=1
		result.encode_u32(unit_start-4,units.size()*L.UNIT_SIZE)
		result=result.slice(0,start)+extra+result.slice(start)
	for i in units.size():
		var pos := unit_start + i*L.UNIT_SIZE
		for k in 3:
			result.encode_u16(pos+L.UNIT_XC+k*2,units[i][k])
		result[pos+L.UNIT_OWNER] = units[i][3]
	if not retail.is_empty() and game_sections.has("STR "):
		var names: PackedByteArray = game_sections["STR "]
		var old: int = base_sections["STR "].size()
		if names.size()!=old:
			var at: int = section_offsets["STR "]
			if at>unit_start:
				at+=(units.size()-original_units.size())*L.UNIT_SIZE
			result.encode_u32(at-4,names.size())
			result=result.slice(0,at)+names+result.slice(at+old)
	return result

func save_as(path: String, raw: bool) -> bool:
	if raw and Catalog.has_content(objects):
		return false
	var ext := "chk" if raw else "lwpatch"
	if path.get_extension().to_lower() != ext or FileAccess.file_exists(path):
		return false
	var content := encode() if raw else JSON.stringify(changes(),"\t").to_utf8_buffer()
	if content.size()>MAX_FILE:
		return false
	var file := FileAccess.open(path,FileAccess.WRITE)
	if file == null:
		return false
	var ok := file.store_buffer(content)
	file.close()
	return ok and FileAccess.get_file_as_bytes(path) == content
