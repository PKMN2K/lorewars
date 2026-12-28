# SPDX-License-Identifier: MIT
# Original editor fixture. No guest mission data or gameplay triggers.
extends RefCounted

static func chunk(tag: String, payload: PackedByteArray) -> PackedByteArray:
	var out := tag.to_ascii_buffer()
	out.resize(8)
	out.encode_u32(4,payload.size())
	out.append_array(payload)
	return out

static func make() -> PackedByteArray:
	var data := chunk("VER ",PackedByteArray([205,0]))
	data.append_array(chunk("DIM ",PackedByteArray([32,0,22,0])))
	data.append_array(chunk("ERA ",PackedByteArray([0,0])))
	var tiles := PackedByteArray()
	tiles.resize(32*22*2)
	for y in 22:
		for x in 32:
			var river := absi(x-16-roundi(2*sin(y*0.35)))<=1
			var idx := 2 if river else 6
			if river and y in [6,7,15,16]:
				idx = 9
			elif not river and ((x-8)*(x-8) + (y-5)*(y-5)<8 or (x-23)*(x-23)+(y-16)*(y-16)<8):
				idx = 4
			tiles.encode_u16((y*32+x)*2,idx*16+((x*13+y*5)%4))
	data.append_array(chunk("MTXM",tiles))
	data.append_array(chunk("TILE",tiles))
	var fog := PackedByteArray()
	fog.resize(32*22)
	fog.fill(255)
	for y in 22:
		for x in 32:
			if (x-5)*(x-5)+(y-15)*(y-15)<49:
				fog[y*32+x]=254
	data.append_array(chunk("MASK",fog))
	var units := PackedByteArray()
	for row in [[4,15,0,0],[7,13,2,0],[7,16,3,0],[26,5,1,1],[24,7,5,1],[23,5,2,1]]:
		var actor := PackedByteArray()
		actor.resize(36)
		actor.encode_u32(0,1+units.size()/36)
		actor.encode_u16(4,row[0]*32+16)
		actor.encode_u16(6,row[1]*32+16)
		actor.encode_u16(8,row[2])
		actor[16]=row[3]
		actor[17]=100
		actor[18]=100
		actor[19]=100
		units.append_array(actor)
	data.append_array(chunk("UNIT",units))
	var rects := PackedByteArray()
	rects.resize(64*20)
	for rect in [[0,2,11,10,18],[1,21,3,29,9],[63,0,0,32,22]]:
		for k in 4:
			rects.encode_u32(rect[0]*20+k*4,rect[k+1]*32)
	data.append_array(chunk("MRGN",rects))
	var settings := PackedByteArray()
	settings.resize(4168)
	for id in 228:
		settings[id]=1
	data.append_array(chunk("UNIx",settings))
	var names := PackedByteArray()
	names.resize(515)
	names.encode_u16(0,256)
	for id in range(1,257):
		names.encode_u16(2*id,514)
	names.encode_u16(2,515)
	names.append_array("Dry Run".to_ascii_buffer())
	names.append(0)
	data.append_array(chunk("STR ",names))
	return data
