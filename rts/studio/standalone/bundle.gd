# SPDX-License-Identifier: MIT
# The menu reads a versioned manifest and numbered project records. No external paths.
extends RefCounted

const Campaign := preload("res://standalone/campaign.gd")
const Model := preload("res://model.gd")
const MANIFEST := "res://game/manifest.json"
const MAX_MAPS := 16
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

static func digest(data: PackedByteArray) -> String:
	var hash := HashingContext.new()
	hash.start(HashingContext.HASH_SHA256)
	hash.update(data)
	return hash.finish().hex_encode()

static func manifest() -> Dictionary:
	var file := FileAccess.open(MANIFEST,FileAccess.READ)
	if file==null or file.get_length()>131072:
		return {}
	var data: Variant=JSON.parse_string(file.get_as_text())
	if not data is Dictionary or not Model.integer(data.get("format"),1,2) or not valid_settings(data):
		return {}
	if not data.get("maps") is Array or data.maps.is_empty() or data.maps.size()>MAX_MAPS:
		return {}
	if (data.format==2)!=data.has("campaign"):
		return {}
	if data.has("campaign"):
		data.campaign=Campaign.validate(data.campaign,data.maps.size())
		if data.campaign.is_empty():
			return {}
	var total := 0
	for m in data.maps:
		if not m is Dictionary or not valid_text(m.get("name"),40) or not Model.integer(m.get("bytes"),1,Model.Catalog.LIMIT):
			return {}
		if not m.get("sha256") is String or m.sha256.length()!=64:
			return {}
		total+=int(m.bytes)
	return data if total<=MAX_BYTES else {}

static func read_map(data: Dictionary,index: int) -> Dictionary:
	if index<0 or index>=data.maps.size():
		return {}
	var meta: Dictionary=data.maps[index]
	var file := FileAccess.open(record_path(index),FileAccess.READ)
	if not file or file.get_length()!=meta.bytes:
		return {}
	var payload := file.get_buffer(int(meta.bytes))
	if digest(payload)!=meta.sha256:
		return {}
	var doc := Model.validate(JSON.parse_string(payload.get_string_from_utf8()))
	return doc if doc.get("name")==meta.name else {}
