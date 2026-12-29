# SPDX-License-Identifier: MIT
# Portable authoring data. Reapply the normal patch to the original CHK so
# edits, undo boundaries and the identity of source-specific missions survive.
extends RefCounted

const Music := preload("res://runtime/music_bank.gd")
const Movies := preload("res://runtime/movie_bank.gd")
const Portraits := preload("res://runtime/pc_portraits.gd")
const Audio := preload("res://runtime/mission_audio.gd")
const Scenario := preload("res://scenario.gd")
const Atlas := preload("res://atlas.gd")
const Model := preload("res://model.gd")
const LIMIT := 32*1024*1024
const RACES := ["Zerg","Terran","Protoss"]

# Only the verified duplicate of the missing First Strike MBRF + STR is
# accepted here. It never replaces the map's own strings or trigger records.
static func valid_intro(m: Scenario,value: Variant) -> bool:
	if not value is String:
		return false
	if value.is_empty():
		return true
	return m.member=="SC-C0049" and value.length()==8684 and \
		Scenario.fingerprint(Marshalls.base64_to_raw(value))=="dee58ba5d5163be91158325841a1979740afaa600af46d9bdc0eee6515718d46"

static func is_pc(id: String) -> bool:
	if id.left(3) not in ["SC-","BW-"]:
		return false
	if id.length()==5 and id[3]=="T":
		return id[4] in ("01234" if id.begins_with("SC-") else "01234567")
	return id.length()==8 and id[3] in ["M","C"] and id.right(4).is_valid_int() and id[4] in "0123456789"

static func valid_title(value: Variant) -> bool:
	if not value is String or value.strip_edges().is_empty() or value.length()>40:
		return false
	for i in value.length():
		if value.unicode_at(i)<32:
			return false
	return true

static func capture(m: Scenario,art: Atlas,race: int) -> Dictionary:
	if not is_pc(m.member) or art==null or art.tile_pixels!=32 or art.frames.size()!=228 or art.packet.is_empty():
		return {}
	var doc := {"pc_version":1,"name":m.title.strip_edges().left(40),"race":race,
		"entry":m.member,"chk":Marshalls.raw_to_base64(m.source),"patch":m.changes(),"art":art.packet}
	if not m.music.is_empty():
		doc.music=m.music
	if not m.films.is_empty():
		doc.films=m.films
	if not m.portraits.packet.is_empty():
		doc.portraits=m.portraits.packet
	if not m.first_intro.is_empty():
		doc.first_intro=m.first_intro
	if not m.audio_packet.is_empty():
		doc.audio=m.audio_packet
	return doc

static func unpack(doc: Variant,validated: Atlas=null) -> Dictionary:
	if not doc is Dictionary or doc.get("pc_version")!=1 or not valid_title(doc.get("name")):
		return {}
	if not Model.integer(doc.get("race"),0,2) or not doc.get("entry") is String or not is_pc(doc.entry):
		return {}
	if not doc.get("chk") is String or doc.chk.length()>4*((Scenario.MAX_FILE+2)/3) or not doc.get("art") is Dictionary:
		return {}
	var m := Scenario.new()
	if m.load_data(Marshalls.base64_to_raw(doc.chk),doc.name,doc.entry)!="" or not m.apply_changes(doc.get("patch")):
		return {}
	if not m.portraits.install(doc.get("portraits",{})) or not Audio.install(m,doc.get("audio",{})):
		return {}
	if not valid_intro(m,doc.get("first_intro","")):
		return {}
	m.first_intro=doc.get("first_intro","")
	if not Movies.valid(m.member,doc.get("films",{})):
		return {}
	m.films=doc.get("films",{})
	if not Music.valid(m.member,doc.get("music",{})):
		return {}
	m.music=doc.get("music",{})
	if doc.entry[3]=="T" and int(doc.entry[4])!=m.tileset:
		return {}
	var art := validated if validated!=null else Atlas.new()
	if (validated==null and not art.decode(doc.art)) or art.tile_pixels!=32 or art.frames.size()!=228:
		return {}
	return {"map":m,"art":art,"race":int(doc.race)}

static func read(path: String) -> Dictionary:
	var file := FileAccess.open(path,FileAccess.READ)
	return unpack(Music.read(file,LIMIT,Movies.MAX_SCENE))

static func write(path: String,doc: Dictionary) -> bool:
	if path.get_extension().to_lower()!="lwpc" or doc.is_empty():
		return false
	var temp := path+".tmp-"+str(Time.get_ticks_usec())
	# Validate before writing. Music.write verifies the completed file against
	# the exact bytes written, so there is no need to load two soundtracks.
	if unpack(doc).is_empty():
		return false
	if Music.write(temp,doc,LIMIT) and DirAccess.rename_absolute(temp,path)==OK:
		return true
	DirAccess.remove_absolute(temp)
	return false
