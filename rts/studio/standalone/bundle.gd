# SPDX-License-Identifier: MIT
# The menu reads a versioned manifest and numbered project records. No external paths.
extends RefCounted

const Campaign := preload("res://standalone/campaign.gd")
const Model := preload("res://model.gd")
const PC := preload("res://standalone/pc_map.gd")
const MANIFEST := "res://game/manifest.json"
const MAX_MAPS := 16
# Read-only local catalog, with at most one shared bank per disc and terrain.
const MAX_CATALOG_MAPS := 320
const MAX_CATALOG_BYTES := 480*1024*1024
const MAX_BYTES := 64*1024*1024
const NOTICES := ["LICENSE.txt","COPYRIGHT.txt","AUTHORS.md","MappingCoreLib-LICENSE.txt"]
const PALETTE := [Color("73edc7"),Color("ffbf6e"),Color("91baff")]
const THEMES := ["Jade","Amber","Glacier"]

static func settings(title: String) -> Dictionary:
	return {"title":title,"creator":"","tagline":"","theme":0,"quick_start":false,"allow_races":true}

static func valid_text(value: Variant,limit: int) -> bool:
	if not value is String or value.length()>limit:
		return false
	for i in value.length():
		if value.unicode_at(i)<32:
			return false
	return true

static func valid_settings(data: Dictionary) -> bool:
	return valid_text(data.get("title"),48) and not data.title.strip_edges().is_empty() \
		and valid_text(data.get("creator"),48) and valid_text(data.get("tagline"),90) \
		and Model.integer(data.get("theme"),0,PALETTE.size()-1) \
		and data.get("quick_start") is bool and data.get("allow_races") is bool

static func record_path(index: int) -> String:
	return "res://game/map-%02d.lorewars"%index

static func atlas_path(index: int) -> String:
	return "res://game/terrain-%02d.json"%index

static func digest(data: PackedByteArray) -> String:
	var hash := HashingContext.new()
	hash.start(HashingContext.HASH_SHA256)
	hash.update(data)
	return hash.finish().hex_encode()

static func valid_record(record: Variant,limit: int) -> bool:
	return record is Dictionary and Model.integer(record.get("bytes"),1,limit) and record.get("sha256") is String and record.sha256.length()==64

static func manifest() -> Dictionary:
	var file := FileAccess.open(MANIFEST,FileAccess.READ)
	if file==null or file.get_length()>131072:
		return {}
	var data: Variant=JSON.parse_string(file.get_as_text())
	if not data is Dictionary or not Model.integer(data.get("format"),1,4) or not valid_settings(data):
		return {}
	var catalog: bool=data.format==4
	if catalog and (data.has("campaign") or data.quick_start):
		return {}
	if not data.get("maps") is Array or data.maps.is_empty() or data.maps.size()>(MAX_CATALOG_MAPS if catalog else MAX_MAPS):
		return {}
	if data.format<3 and (data.format==2)!=data.has("campaign"):
		return {}
	if data.has("campaign"):
		data.campaign=Campaign.validate(data.campaign,data.maps.size())
		if data.campaign.is_empty():
			return {}
	var total := 0
	if data.format>=3:
		if not data.get("atlases") is Array or data.atlases.is_empty() or data.atlases.size()>data.maps.size():
			return {}
		if catalog and data.atlases.size()>13:
			return {}
		for a in data.atlases:
			if not valid_record(a,PC.LIMIT):
				return {}
			total+=int(a.bytes)
	for m in data.maps:
		if not m is Dictionary or not valid_text(m.get("name"),40):
			return {}
		if catalog and (not m.has("atlas") or not Model.integer(m.get("group"),0,3)):
			return {}
		if catalog:
			# JSON numbers are floats. Array membership checks require the exact type.
			m.group=int(m.group)
		if m.has("atlas") and (data.format<3 or not Model.integer(m.atlas,0,data.atlases.size()-1)):
			return {}
		if m.has("entry"):
			if not m.has("atlas") or not m.entry is String or not PC.is_pc(m.entry):
				return {}
			if catalog and m.entry.left(4)!=["SC-C","SC-M","BW-C","BW-M"][m.group]:
				return {}
		if not valid_record(m,PC.LIMIT if m.has("atlas") else Model.Catalog.LIMIT):
			return {}
		total+=int(m.bytes)
	return data if total<=(MAX_CATALOG_BYTES if catalog else MAX_BYTES) else {}

static func read_record(path: String,meta: Dictionary) -> Dictionary:
	var file := FileAccess.open(path,FileAccess.READ)
	if not file or file.get_length()!=meta.bytes:
		return {}
	var payload := file.get_buffer(int(meta.bytes))
	if digest(payload)!=meta.sha256:
		return {}
	var raw: Variant=JSON.parse_string(payload.get_string_from_utf8())
	return raw if raw is Dictionary else {}

static func read_map(data: Dictionary,index: int) -> Dictionary:
	if index<0 or index>=data.maps.size():
		return {}
	var meta: Dictionary=data.maps[index]
	var doc := read_record(record_path(index),meta)
	if doc.get("name")!=meta.name or (meta.has("entry") and doc.get("entry")!=meta.entry):
		return {}
	if not meta.has("atlas"):
		return Model.validate(doc)
	var art := read_record(atlas_path(int(meta.atlas)),data.atlases[int(meta.atlas)])
	if art.is_empty() or not doc.has("pc_version"):
		return {}
	doc.art=art
	return doc
