# SPDX-License-Identifier: MIT
# Optional campaign bank. Keep the source clips compressed until a speaker
# appears. The caller supplies the clock so a seek, restart or pause is exact.
extends RefCounted

const Combat := preload("res://runtime/combat.gd")
const WIDTH := 60
const HEIGHT := 56
const FRAME := WIDTH*HEIGHT*3/4
const WORK := 16384
const MAX_BYTES := 2*1024*1024

var packet := {}
var speakers := {}
var cache := {}

static func integer(n: Variant,upper: int) -> bool:
	return (n is int or n is float) and n>=0 and n<=upper and int(n)==n

static func valid_clip(bytes: PackedByteArray) -> bool:
	if bytes.size()<104 or bytes.size()>65536 or bytes.decode_u32(0)!=0x324b4d53:
		return false
	var n := bytes.decode_u32(12)
	if n<1 or n>32 or bytes.decode_u32(4)!=WIDTH or bytes.decode_u32(8)!=HEIGHT or bytes.decode_s32(16)!=-10000 or bytes.decode_u32(20):
		return false
	var pos := 104+n*5+bytes.decode_u32(52)
	if pos>bytes.size():
		return false
	for i in n:
		var length := bytes.decode_u32(104+i*4)&0xfffffffc
		if not length or bytes[104+n*4+i]>1:
			return false
		pos+=length
	return pos==bytes.size()

# Use portdata's idle weights. Spread alternate takes across the cycle,
# starting with the primary take. Talking cycles through available variants.
static func sequence(clips: Array,idle: bool) -> Dictionary:
	var variants := []
	var ends := PackedInt32Array()
	var total := 0
	for clip in clips:
		total+=clip.weight
	for i in (100 if idle and total else clips.size()):
		var variant: int=i
		if idle and total:
			var pick := ((i*37)%100)*total/100
			variant=0
			while pick>=clips[variant].weight:
				pick-=clips[variant].weight
				variant+=1
		variants.append(clips[variant])
		ends.append((0 if ends.is_empty() else ends[-1])+int(clips[variant].frames))
	return {"variants":variants,"ends":ends}

func install(bank: Variant) -> bool:
	if not bank is Dictionary:
		return false
	if bank.is_empty():
		packet={}
		speakers={}
		cache.clear()
		return true
	if bank.size()!=2 or not bank.get("faces") is Array or not bank.get("units") is Dictionary:
		return false
	if bank.faces.is_empty() or bank.faces.size()>32 or bank.units.is_empty() or bank.units.size()>32:
		return false
	var budget := MAX_BYTES
	var faces := []
	var index := 0
	for face in bank.faces:
		if not face is Dictionary or face.size()!=3 or not face.get("weights") is Array or face.weights.size()!=4:
			return false
		var tracks := []
		for mode in ["idle","talk"]:
			if not face.get(mode) is Array or face[mode].size()!=4:
				return false
			var clips := []
			for j in 4:
				var src: Variant=face[mode][j]
				if not integer(face.weights[j],100) or not src is String or src.length()>87384 or src.length()%4:
					return false
				if src.is_empty():
					continue
				var data := Marshalls.base64_to_raw(src)
				budget-=data.size()
				if budget<0 or not valid_clip(data) or Marshalls.raw_to_base64(data)!=src:
					return false
				clips.append({"id":index,"data":data,"frames":data.decode_u32(12),"weight":int(face.weights[j])})
				index+=1
			tracks.append(sequence(clips,mode=="idle"))
		if tracks[0].variants.is_empty() and tracks[1].variants.is_empty():
			return false
		faces.append(tracks)
	var units := {}
	for key in bank.units:
		if not key is String or not key.is_valid_int() or str(int(key))!=key or not integer(int(key),227):
			return false
		if not integer(bank.units[key],faces.size()-1):
			return false
		units[int(key)]=faces[int(bank.units[key])]
	packet=bank
	speakers=units
	cache.clear()
	return true

static func decode(data: PackedByteArray) -> Image:
	if not valid_clip(data) or not Combat.load_runtime():
		return null
	var n := data.decode_u32(12)
	var input := PackedInt32Array([data.size(),0])
	var bytes := data.duplicate()
	bytes.resize((bytes.size()+3)&~3)
	input.append_array(bytes.to_int32_array())
	var first := input.size()
	input.resize(first+n*FRAME+WORK)
	var out: Variant=ClassDB.class_call_static(Combat.CLASS,&"portrait",input)
	if not out is PackedInt32Array or out.size()!=input.size() or out[1]!=n:
		return null
	return Image.create_from_data(WIDTH,HEIGHT*n,false,Image.FORMAT_RGB8,out.slice(first,first+n*FRAME).to_byte_array())

func pose(unit: int,talking: bool,age_ms: int) -> Dictionary:
	if not speakers.has(unit):
		return {}
	var tracks: Array=speakers[unit]
	var mode := int(talking)
	if tracks[mode].variants.is_empty():
		# A missing idle track must never make a listener speak.
		if not talking:
			return {}
		mode=0
	var track: Dictionary=tracks[mode]
	var ends: PackedInt32Array=track.ends
	var time := (maxi(0,age_ms)/100)%ends[-1]
	var take := ends.bsearch(time+1)
	var clip: Dictionary=track.variants[take]
	var frame := time-(0 if take==0 else ends[take-1])
	if not cache.has(clip.id):
		var sheet := decode(clip.data)
		if cache.size()>=24:
			cache.erase(cache.keys()[0])
		cache[clip.id]=ImageTexture.create_from_image(sheet) if sheet!=null else null
	if cache[clip.id]==null:
		return {}
	return {"texture":cache[clip.id],"src":Rect2(0,frame*HEIGHT,WIDTH,HEIGHT),"clip":clip.id,"frame":frame,"talking":bool(mode)}

func draw(canvas: CanvasItem,pose_data: Dictionary,rect: Rect2) -> void:
	canvas.draw_texture_rect_region(pose_data.texture,rect,pose_data.src)
