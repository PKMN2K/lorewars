# SPDX-License-Identifier: MIT
extends RefCounted

const ERA := ["Badlands","Space Platform","Installation","Ashworld","Jungle","Desert","Ice","Twilight"]
const Native := preload("res://pc_animation.gd")
var native: Native
var packet := {}
var tile_pixels := 16
var terrain: ImageTexture
var units: ImageTexture
var frames := {}
var play := {}
var labels := PackedStringArray()
var table := PackedByteArray()

static func texture(data: String,max_height:=16384) -> ImageTexture:
	var raw := Marshalls.base64_to_raw(data)
	if raw.size()<33 or raw.slice(0,16).hex_encode()!="89504e470d0a1a0a0000000d49484452":
		return null
	var dims := raw.slice(16,24)
	dims.reverse()
	if dims.decode_u32(4)!=1024 or dims.decode_u32(0)<1 or dims.decode_u32(0)>max_height:
		return null
	var image := Image.new()
	if image.load_png_from_buffer(raw) != OK:
		return null
	if image.get_width()!=1024 or image.get_height()>16384:
		return null
	return ImageTexture.create_from_image(image)

func decode(data: Dictionary) -> bool:
	packet={}
	native=null
	frames={}
	play={}
	var pixels: Variant=data.get("tile_pixels",16)
	if (pixels!=16 and pixels!=32) or not data.get("play") is Dictionary or not data.get("frames") is Dictionary:
		return false
	tile_pixels=int(data.get("tile_pixels",16))
	if not data.get("names") is Array or data.names.size()!=228 or data.frames.size()>228:
		return false
	for name in data.names:
		if not name is String or name.length()>256:
			return false
	for key in ["table","terrain","units"]:
		if not data.get(key) is String or data[key].length()>16*1024*1024:
			return false
	table=Marshalls.base64_to_raw(data.table)
	if table.is_empty() or table.size()%32!=0 or table.size()>131072:
		return false
	var game: Dictionary=data.play
	var lengths := {"units":19876,"motion":3135,"weapons":5460,"groups":table.size()/32,"flags":0}
	var clean := {}
	for key in lengths:
		if not game.get(key) is String or game[key].length()>3*1024*1024:
			return false
		var raw := Marshalls.base64_to_raw(game[key])
		if raw.is_empty() or (key=="flags" and raw.size()%32) or (lengths[key] and raw.size()!=lengths[key]):
			return false
		play[key]=raw
		clean[key]=game[key]
	play.table=table
	terrain=texture(data.terrain)
	units=texture(data.units)
	if terrain==null or units==null:
		return false
	labels=PackedStringArray(data.names)
	for key in data.frames:
		var v: Variant=data.frames[key]
		if not key is String or not key.is_valid_int() or str(int(key))!=key or int(key)<0 or int(key)>=228:
			return false
		if not v is Array or v.size()!=4:
			return false
		for n in v:
			if not (n is float or n is int) or n<0 or n>16384 or n!=int(n):
				return false
		var rect := Rect2(v[0],v[1],v[2],v[3])
		if not rect.has_area() or not Rect2(Vector2.ZERO,units.get_size()).encloses(rect):
			return false
		frames[int(key)]=rect
	if tile_pixels==32:
		if terrain.get_height()%32 or play.flags.size()>terrain.get_height()*32:
			return false
		for i in table.size()/2:
			if table.decode_u16(i*2)>=play.flags.size()/32:
				return false
		# Retain the indexed PNGs. Never re-encode textures from the display driver.
		packet={"tile_pixels":32,"names":data.names,"play":clean,"frames":data.frames,
			"table":data.table,"terrain":data.terrain,"units":data.units}
		if data.has("animations"):
			var bank := Native.new()
			if not bank.decode(data.animations,play.units,texture):
				packet={}
				return false
			packet.animations=data.animations
			native=bank
	return true

func tile(id: int) -> Rect2:
	if id<0 or id*2+2>table.size():
		return Rect2()
	var idx := table.decode_u16(id*2)
	var columns := 1024 / tile_pixels
	if idx >= columns * (terrain.get_height() / tile_pixels):
		return Rect2()
	return Rect2(idx%columns*tile_pixels,idx/columns*tile_pixels,tile_pixels,tile_pixels)
