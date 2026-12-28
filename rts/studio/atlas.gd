# SPDX-License-Identifier: MIT
extends RefCounted

const ERA := ["Badlands","Space Platform","Installation","Ashworld","Jungle","Desert","Ice","Twilight"]
var tile_pixels := 16
var terrain: ImageTexture
var units: ImageTexture
var frames := {}
var play := {}
var labels := PackedStringArray()
var table := PackedByteArray()

static func texture(data: String) -> ImageTexture:
	var image := Image.new()
	if image.load_png_from_buffer(Marshalls.base64_to_raw(data)) != OK:
		return null
	if image.get_width()!=1024 or image.get_height()>16384:
		return null
	return ImageTexture.create_from_image(image)

func decode(data: Dictionary) -> bool:
	tile_pixels = int(data.get("tile_pixels",16))
	if tile_pixels not in [16,32]:
		return false
	terrain = texture(data.get("terrain",""))
	units = texture(data.get("units",""))
	table = Marshalls.base64_to_raw(data.get("table",""))
	if terrain==null or units==null or table.is_empty() or table.size()%32!=0:
		return false
	labels = PackedStringArray(data.get("names",[]))
	if labels.size()!=228:
		return false
	var game: Dictionary = data.get("play",{})
	var lengths := {"units":19876, "motion":3135, "weapons":5460, "groups":table.size()/32, "flags":0}
	for key in lengths:
		var raw := Marshalls.base64_to_raw(game.get(key,""))
		if raw.is_empty() or (key=="flags" and raw.size()%32) or (lengths[key] and raw.size()!=lengths[key]):
			return false
		play[key] = raw
	play.table = table
	for key in data.frames:
		var v: Array = data.frames[key]
		var rect := Rect2(v[0],v[1],v[2],v[3])
		if not Rect2(Vector2.ZERO,units.get_size()).encloses(rect):
			return false
		frames[int(key)] = rect
	return true

func tile(id: int) -> Rect2:
	if id<0 or id*2+2>table.size():
		return Rect2()
	var idx := table.decode_u16(id*2)
	var columns := 1024 / tile_pixels
	if idx >= columns * (terrain.get_height() / tile_pixels):
		return Rect2()
	return Rect2(idx%columns*tile_pixels,idx/columns*tile_pixels,tile_pixels,tile_pixels)
