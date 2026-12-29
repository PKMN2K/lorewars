# SPDX-License-Identifier: MIT
# The disc reader and portable projects use the same bounded stereo blocks.
# Only the player pack stores them as separate files, loaded one song at a time.
extends RefCounted

const Movies := preload("res://runtime/movie_bank.gd")
const INDEX := "res://pcmusic.json"
const MAGIC := 0x3153574c # LWS1
const RECOVERY := ["BW-zrdyroom","BW-zerg2","BW-zerg3","BW-zvict"]
static var catalog := {}

static func index_path() -> String:
	if FileAccess.file_exists(INDEX):
		return INDEX
	return ProjectSettings.globalize_path("res://").path_join("../backend/pcmusic.json").simplify_path()

static func index() -> Dictionary:
	if catalog.is_empty():
		var value: Variant=JSON.parse_string(FileAccess.get_file_as_string(index_path()))
		if value is Dictionary:
			catalog=value
	return catalog

static func path(id: String) -> String:
	return "res://game/music/"+id+".pcm"

static func allowed(edition: String,id: String) -> bool:
	return edition in ["SC","BW"] and index().has(id) and (id.begins_with(edition+"-") or (edition=="SC" and id in RECOVERY))

static func fits(id: String,raw: Variant) -> bool:
	var spec: Dictionary=index().get(id,{})
	if spec.is_empty() or not raw is PackedByteArray or raw.size()!=spec.bytes:
		return false
	var hash := HashingContext.new()
	hash.start(HashingContext.HASH_SHA256)
	hash.update(raw)
	return hash.finish().hex_encode()==spec.sha256

static func valid(entry: String,tracks: Variant) -> bool:
	if not tracks is Dictionary:
		return false
	for id in tracks:
		if not id is String or not allowed(entry.left(2),id) or not fits(id,tracks[id]):
			return false
	return true

static func samples(id: String,bank: Dictionary) -> PackedByteArray:
	if not index().has(id):
		return PackedByteArray()
	# Imports were checked before installation. Embedded recordings are
	# checked on demand so selecting a map never loads the entire soundtrack.
	if bank.has(id):
		return bank[id]
	if not FileAccess.file_exists(path(id)):
		return PackedByteArray()
	var file := FileAccess.open(path(id),FileAccess.READ)
	if file==null or file.get_length()!=index()[id].bytes:
		return PackedByteArray()
	var raw := file.get_buffer(file.get_length())
	return raw if fits(id,raw) else PackedByteArray()

# Blocking pipes can return a short read. Never allocate from a supplied PCM
# length or accept duplicates. Each length comes from the shipped index.
static func take(file: FileAccess,count: int) -> PackedByteArray:
	var raw := PackedByteArray()
	while raw.size()<count:
		var part := file.get_buffer(mini(count-raw.size(),1024*1024))
		if part.is_empty():
			return PackedByteArray()
		raw.append_array(part)
	return raw

static func read_bank(file: FileAccess,pipe:=false) -> Dictionary:
	var header := take(file,4)
	if header.size()!=4:
		return {}
	var size := header.decode_u32(0)
	if size<3 or size>2048:
		return {}
	var names: Variant=JSON.parse_string(take(file,size).get_string_from_utf8())
	if not names is Array or names.size()>index().size():
		return {}
	var bank := {}
	for id in names:
		if not id is String or not index().has(id) or bank.has(id):
			return {}
		var length := int(index()[id].bytes)
		var pcm := take(file,length) if pipe else file.get_buffer(length)
		if not fits(id,pcm):
			return {}
		bank[id]=pcm
	return bank

static func read(file: FileAccess,limit: int,extra: int) -> Dictionary:
	if not file:
		return {}
	var bank := {}
	if file.get_length()>=8 and file.get_32()==MAGIC:
		bank=read_bank(file)
		if bank.is_empty():
			return {}
	else:
		file.seek(0)
	var doc := Movies.read(file,limit,extra)
	var referenced := {}
	for row in (doc.projects if doc.get("projects") is Array else [doc]):
		if not row is Dictionary or not row.has("music"):
			continue
		if not row.get("entry") is String or not row.music is Array or row.music.is_empty() or row.music.size()>bank.size():
			return {}
		var tracks := {}
		for id in row.music:
			if not id is String or not bank.has(id) or tracks.has(id) or not allowed(row.entry.left(2),id):
				return {}
			tracks[id]=bank[id]
			referenced[id]=true
		row.music=tracks
	return doc if referenced.size()==bank.size() else {}

# Share one copy per recording across a game or campaign. Stream the parts
# directly to disk, leaving ordinary JSON and earlier LWM1 files unchanged.
static func write(pathname: String,doc: Dictionary,limit: int) -> bool:
	var copy := doc.duplicate()
	var bank := {}
	var rows := [copy]
	if doc.has("projects"):
		if not doc.projects is Array:
			return false
		rows=[]
		for row in doc.projects:
			if not row is Dictionary:
				return false
			rows.append(row.duplicate())
		copy.projects=rows
	for row in rows:
		if not row.has("music"):
			continue
		if not row.get("entry") is String or not valid(row.entry,row.music) or row.music.is_empty():
			return false
		bank.merge(row.music)
		row.music=row.music.keys()
	var body := Movies.encode(copy,limit)
	if body.is_empty():
		return false
	var parts := []
	if not bank.is_empty():
		var names := JSON.stringify(bank.keys()).to_utf8_buffer()
		var header := PackedByteArray()
		header.resize(8)
		header.encode_u32(0,MAGIC)
		header.encode_u32(4,names.size())
		header.append_array(names)
		parts.append(header)
		parts.append_array(bank.values())
	parts.append(body)
	var file := FileAccess.open(pathname,FileAccess.WRITE)
	if not file:
		return false
	var hash := HashingContext.new()
	hash.start(HashingContext.HASH_SHA256)
	for part in parts:
		if not file.store_buffer(part):
			file.close()
			return false
		hash.update(part)
	file.close()
	return FileAccess.get_sha256(pathname)==hash.finish().hex_encode()
