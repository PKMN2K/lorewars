# SPDX-License-Identifier: MIT
# Public revision fingerprint from n0madic/StarCraft64-recomp, tools/rom_info.py.
extends RefCounted

const USA := "a36d91b5aac7bb95df0d7de5f9814f5270e25c2b"

static func byte_order(b: PackedByteArray) -> String:
	if b.size() < 64 or b.size() % 4 != 0:
		return ""
	match b.slice(0, 4).hex_encode():
		"80371240": return "z64"
		"37804012": return "v64"
		"40123780": return "n64"
	return ""

static func normalize(b: PackedByteArray, order: String) -> void:
	# PackedByteArray is passed by reference. Only file buffers change.
	if order == "v64":
		b.bswap16()
	elif order == "n64":
		b.bswap32()

static func inspect(path: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {"error":"Cannot read the selected cartridge."}
	var length := file.get_length()
	if length < 64 or length > 64 * 1024 * 1024 or length % 4 != 0:
		return {"error":"Unsupported size. Select an unpacked Nintendo 64 image."}
	var digest := HashingContext.new()
	digest.start(HashingContext.HASH_SHA1)
	var order := ""
	while file.get_position() < length:
		var needed := mini(262144, length - file.get_position())
		var chunk := file.get_buffer(needed)
		if chunk.size() != needed:
			return {"error":"Incomplete cartridge read."}
		if order.is_empty():
			order = byte_order(chunk)
			if order.is_empty():
				return {"error":"Unrecognized cartridge header."}
		normalize(chunk, order)
		digest.update(chunk)
	var actual := digest.finish().hex_encode()
	if actual != USA:
		return {"error":"No match for the supported USA revision. Source unchanged.", "order":order}
	return {"order":order, "sha1":actual, "region":"USA"}
