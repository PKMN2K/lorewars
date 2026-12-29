# SPDX-License-Identifier: MIT
# One index for the disc reader, portable projects and embedded games. Movie
# paths are always derived from the editor's index, never from project input.
extends RefCounted

const MAGIC := 0x314d574c # LWM1
const MAX_SCENE := 80*1024*1024
const MAX_BANK := 608*1024*1024
const INDEX := "res://pcmovies.json"
static var catalog := {}

static func index_path() -> String:
	if FileAccess.file_exists(INDEX):
		return INDEX
	return ProjectSettings.globalize_path("res://").path_join("../backend/pcmovies.json").simplify_path()

static func index() -> Dictionary:
	if catalog.is_empty():
		var value: Variant=JSON.parse_string(FileAccess.get_file_as_string(index_path()))
		if value is Dictionary:
			catalog=value
		else:
			catalog={"routes":{},"clips":{}}
	return catalog

static func route(entry: String) -> Dictionary:
	return index().routes.get(entry,{})

static func path(clip: String) -> String:
	return "res://game/movies/"+clip+".smk"

static func fits(clip: String,raw: Variant) -> bool:
	var spec: Dictionary=index().clips.get(clip,{})
	if spec.is_empty() or not raw is PackedByteArray or raw.size()!=spec.bytes:
		return false
	var hash := HashingContext.new()
	hash.start(HashingContext.HASH_SHA256)
	hash.update(raw)
	return hash.finish().hex_encode()==spec.sha256

static func valid(entry: String,films: Variant) -> bool:
	if not films is Dictionary:
		return false
	if films.is_empty():
		return true
	var names: Array=route(entry).get("clips",[])
	if films.size()!=names.size():
		return false
	for clip in names:
		if not fits(clip,films.get(clip)):
			return false
	return true

static func bundled(entry: String) -> bool:
	var names: Array=route(entry).get("clips",[])
	for clip in names:
		if not FileAccess.file_exists(path(clip)):
			return false
	return not names.is_empty()

static func read_clip(clip: String,films: Dictionary) -> PackedByteArray:
	if films.has(clip):
		return films[clip] if fits(clip,films[clip]) else PackedByteArray()
	if not index().clips.has(clip) or not FileAccess.file_exists(path(clip)):
		return PackedByteArray()
	var file := FileAccess.open(path(clip),FileAccess.READ)
	if file==null or file.get_length()!=index().clips[clip].bytes:
		return PackedByteArray()
	var raw := file.get_buffer(file.get_length())
	return raw if fits(clip,raw) else PackedByteArray()

# JSON stays unchanged for older maps. For projects carrying films, a
# length-prefixed JSON header is followed by each distinct SMK once.
static func encode(doc: Dictionary,limit: int) -> PackedByteArray:
	var copy := doc.duplicate()
	var records := [copy]
	if copy.has("projects") and copy.projects is Array:
		copy.projects=copy.projects.duplicate()
		for i in copy.projects.size():
			if copy.projects[i] is Dictionary and copy.projects[i].has("films"):
				copy.projects[i]=copy.projects[i].duplicate()
				records.append(copy.projects[i])
	var media := {}
	for row in records:
		if not row.has("films"):
			continue
		var films: Variant=row.films
		if not valid(row.get("entry",""),films) or films.is_empty():
			return PackedByteArray()
		row.films=route(row.entry).clips
		for clip in row.films:
			media[clip]=films[clip]
	var body := JSON.stringify(copy).to_utf8_buffer()
	if body.size()>limit:
		return PackedByteArray()
	if media.is_empty():
		return body
	var out := PackedByteArray()
	out.resize(8)
	out.encode_u32(0,MAGIC)
	out.encode_u32(4,body.size())
	out.append_array(body)
	for raw in media.values():
		out.append_array(raw)
	return out

static func decode(raw: PackedByteArray,limit: int) -> Dictionary:
	var binary := raw.size()>=8 and raw.decode_u32(0)==MAGIC
	var length := raw.decode_u32(4) if binary else raw.size()
	var pos := 8+length if binary else length
	if length<=0 or length>limit or pos>raw.size() or raw.size()-pos>MAX_BANK:
		return {}
	var parser := JSON.new()
	if parser.parse((raw.slice(8,pos) if binary else raw).get_string_from_utf8())!=OK or not parser.data is Dictionary:
		return {}
	var doc: Dictionary=parser.data
	var records := [doc]
	if doc.get("projects") is Array:
		records.append_array(doc.projects)
	var seen := {}
	for row in records:
		if not row is Dictionary or not row.has("films"):
			continue
		if not binary or not row.films is Array:
			return {}
		var entry: Variant=row.get("entry",row.get("map",{}).get("id","") if row.get("map") is Dictionary else "")
		if not entry is String or row.films.is_empty() or row.films!=route(entry).get("clips",[]):
			return {}
		var clips := {}
		for clip in row.films:
			if not seen.has(clip):
				var size := int(index().clips[clip].bytes)
				if pos+size>raw.size():
					return {}
				var data := raw.slice(pos,pos+size)
				if not fits(clip,data):
					return {}
				seen[clip]=data
				pos+=size
			clips[clip]=seen[clip]
		row.films=clips
	if pos!=raw.size() or (binary and seen.is_empty()):
		return {}
	return doc

static func read(file: FileAccess,limit: int,extra: int) -> Dictionary:
	if not file:
		return {}
	var offset := file.get_position()
	var remaining := file.get_length()-offset
	if remaining<1 or remaining>limit+extra+8:
		return {}
	if remaining>limit:
		if file.get_32()!=MAGIC or file.get_32()>limit:
			return {}
		file.seek(offset)
	return decode(file.get_buffer(remaining),limit)
