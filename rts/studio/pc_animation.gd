# SPDX-License-Identifier: MIT
# Timed, data-only PC artwork shared by the map, F8 preview and game.
extends RefCounted

const ACTIONS := ["idle","move","stop","attack","air","repeat","air_repeat","recover","air_recover",
	"cast","construct","active","special","special2","built","burrow","unburrow","death"]
const STRIDE := 12
var images := {}
var sheets := []
var pictures := PackedInt32Array()
var turrets := PackedInt32Array()
var missiles := PackedInt32Array()
var sounds := {}
var research := {}
var campaign_ai := [PackedByteArray(),PackedByteArray()]

static func number(v: Variant,low: int,high: int) -> bool:
	return (v is int or v is float) and v>=low and v<=high and v==int(v)

static func valid_track(c: Variant,count: int,source: Dictionary,audio: Dictionary={}) -> bool:
	if not c is Dictionary or not c.get("keys") is Array or not c.get("layers") is Array:
		return false
	if c.keys.is_empty() or c.keys.size()>128 or c.layers.size()>32:
		return false
	var end := 0
	for row in c.keys:
		if not row is Array or row.size()!=5 or not number(row[0],end+1,32768) or not number(row[1],0,count-1):
			return false
		if not number(row[2],-128,127) or not number(row[3],-128,127) or not number(row[4],0,1):
			return false
		end=int(row[0])
	if not number(c.get("loop"),-1,end-1):
		return false
	if c.has("stride"):
		if not c.stride is Array or c.stride.size()!=c.keys.size():
			return false
		for distance in c.stride:
			if not number(distance,0,255):
				return false
	for field in ["fire","damage"]:
		var events: Variant=c.get(field,[])
		if not events is Array or events.size()>16:
			return false
		var last := 0
		for event in events:
			if field=="fire":
				if not event is Array or event.size()!=2 or not number(event[1],-1,255):
					return false
				event=event[0]
			if not number(event,last,end):
				return false
			last=int(event)
	var cues: Variant=c.get("sounds",[])
	if not cues is Array or cues.size()>16:
		return false
	for cue in cues:
		if not cue is Array or cue.size()!=2 or not number(cue[0],0,end):
			return false
		if not cue[1] is Array or cue[1].is_empty() or cue[1].size()>8:
			return false
		for id in cue[1]:
			if not number(id,1,1143) or not audio.has(int(id)):
				return false
	for row in c.layers:
		if not row is Array or row.size()!=5 or not number(row[0],0,end-1) or not number(row[1],0,998) or not source.has(str(int(row[1]))):
			return false
		if not number(row[2],-128,127) or not number(row[3],-128,127) or not number(row[4],0,1):
			return false
	return true

func decode(data: Variant,units: PackedByteArray,load_texture: Callable) -> bool:
	if not data is Dictionary or data.get("version")!=1 or not data.get("pictures") is Array or data.pictures.size()!=228:
		return false
	if not data.get("sheets") is Array or data.sheets.size()>400 or not data.get("images") is Dictionary or data.images.size()>500:
		return false
	# Optional for projects exported by versions predating PC research.
	if data.has("research"):
		var db: Variant=data.research
		if not db is Dictionary or not db.get("names") is Array:
			return false
		for key in ["upgrades","tech"]:
			if not db.get(key) is String or db[key].length()>1708:
				return false
			research[key]=Marshalls.base64_to_raw(db[key])
		var sc: bool=research.upgrades.size()==920 and research.tech.size()==432
		if not sc and (research.upgrades.size()!=1281 or research.tech.size()!=836):
			return false
		if db.names.size()!=(70 if sc else 105):
			return false
		for label in db.names:
			if not label is String or label.length()>80:
				return false
		research.names=db.names
	var banks: Variant=data.get("campaign_ai",["",""])
	if not banks is Array or banks.size()!=2:
		return false
	for i in 2:
		if not banks[i] is String or banks[i].length()>87384:
			return false
		if not banks[i].is_empty():
			var script := Marshalls.base64_to_raw(banks[i])
			if script.size()<12 or script.size()>65536:
				return false
			campaign_ai[i]=script
	var audio: Variant=data.get("sounds",{})
	if not audio is Dictionary or audio.size()>128:
		return false
	var bytes_left := 4*1024*1024
	for key in audio:
		if not key is String or not key.is_valid_int() or str(int(key))!=key or int(key)<1 or int(key)>1143:
			return false
		if not audio[key] is String or audio[key].length()>294000:
			return false
		var samples := Marshalls.base64_to_raw(audio[key])
		bytes_left-=samples.size()
		if samples.is_empty() or samples.size()%2 or bytes_left<0:
			return false
		var stream := AudioStreamWAV.new()
		stream.format=AudioStreamWAV.FORMAT_16_BITS
		stream.mix_rate=22050
		stream.data=samples
		sounds[int(key)]=stream
	var remaining := 32768 # Each indexed atlas row is 1,024 pixels wide.
	var frame_budget := 22000
	var key_budget := 8192
	for sheet in data.sheets:
		if not sheet is Dictionary or not sheet.get("png") is String or sheet.png.length()>1048576 or not sheet.get("rects") is String or sheet.rects.length()>16384:
			return false
		var raw := Marshalls.base64_to_raw(sheet.rects)
		var count := raw.size()/STRIDE
		frame_budget-=count
		if raw.size()%STRIDE or count<1 or frame_budget<0:
			return false
		var texture: Texture2D=load_texture.call(sheet.png,mini(remaining,4096))
		if texture==null:
			return false
		remaining-=texture.get_height()
		for i in range(0,raw.size(),STRIDE):
			var w := raw.decode_u16(i+4)
			var h := raw.decode_u16(i+6)
			if w<1 or w>256 or h<1 or h>256 or raw.decode_u16(i)+w>1024 or raw.decode_u16(i+2)+h>texture.get_height():
				return false
			if absi(raw.decode_s16(i+8))>128 or absi(raw.decode_s16(i+10))>128:
				return false
		sheets.append({"texture":texture,"rects":raw,"count":count})
	for key in data.images:
		var rec: Variant=data.images[key]
		if not key is String or not key.is_valid_int() or str(int(key))!=key or int(key)<0 or int(key)>998 or not rec is Dictionary:
			return false
		if not number(rec.get("sheet"),0,sheets.size()-1) or not rec.get("turn") is bool or not rec.get("shadow") is bool:
			return false
		if not rec.get("mount") is String or rec.mount.length()>2740 or not rec.get("clips") is Dictionary or not rec.clips.has("idle"):
			return false
		var sheet: Dictionary=sheets[int(rec.sheet)]
		var mount := Marshalls.base64_to_raw(rec.mount) if rec.mount!="" else PackedByteArray()
		if mount.size()%2 or (rec.mount!="" and mount.is_empty()):
			return false
		for s in rec.clips:
			if s not in ACTIONS or not valid_track(rec.clips[s],sheet.count,data.images,sounds):
				return false
			if s!="move" and rec.clips[s].has("stride"):
				return false
			key_budget-=rec.clips[s].keys.size()
			if key_budget<0:
				return false
		images[int(key)]={"sheet":sheet,"turn":rec.turn,"shadow":rec.shadow,"mount":mount,"clips":rec.clips}
	if data.has("missiles"):
		if not data.missiles is Array or data.missiles.size()!=130:
			return false
		for pic in data.missiles:
			if not number(pic,-1,998) or (pic!=-1 and not images.has(int(pic))):
				return false
			missiles.append(int(pic))
	for i in 228:
		if not number(data.pictures[i],0,998) or not images.has(int(data.pictures[i])):
			return false
		pictures.append(int(data.pictures[i]))
		turrets.append(units.decode_u16(228+2*i))
	return true

func has(id: int) -> bool:
	return id>=0 and id<pictures.size()

func image_for(id: int) -> Dictionary:
	return images[pictures[id]]

func supports(id: int,state: String) -> bool:
	if not has(id):
		return false
	return image_for(id).clips.has(state) or (has(turrets[id]) and image_for(turrets[id]).clips.has(state))

static func action(rec: Dictionary,state: String) -> String:
	if rec.clips.has(state):
		return state
	if state=="air_repeat" and rec.clips.has("air"):
		return "air"
	if state in ["repeat","air","air_repeat"] and rec.clips.has("attack"):
		return "attack"
	return "idle"

static func length_of(track: Dictionary) -> int:
	return int(track.keys.back()[0])

func duration(id: int,state: String) -> int:
	if not has(id):
		return 0
	var total := 0
	for kind in [id,turrets[id]]:
		if not has(kind):
			continue
		var rec := image_for(kind)
		var key := action(rec,state)
		if key=="idle" and state!="idle":
			continue
		var c: Dictionary=rec.clips[key]
		total=maxi(total,length_of(c))
		for event in c.layers:
			var other: Dictionary=images[int(event[1])]
			if not other.shadow and other.clips.idle.loop<0:
				total=maxi(total,int(event[0])+length_of(other.clips.idle))
	return total

func attack_track(id: int,air: bool,again: bool) -> Dictionary:
	if not has(id):
		return {}
	var state := "air" if air else "attack"
	if again:
		state="air_repeat" if air else "repeat"
	for kind in [turrets[id],id]:
		if has(kind):
			var rec := image_for(kind)
			var clip: Dictionary=rec.clips[action(rec,state)]
			if clip.has("fire"):
				return clip
	return {}

func projectile(weapon: int) -> Dictionary:
	if weapon<0 or weapon>=missiles.size() or missiles[weapon]<0:
		return {}
	return images[missiles[weapon]]

func projectile_length(rec: Dictionary,state: String) -> int:
	if rec.is_empty() or not rec.clips.has(state):
		return 0
	var clip: Dictionary=rec.clips[state]
	var total := length_of(clip)
	for ev in clip.layers:
		total=maxi(total,int(ev[0])+length_of(images[int(ev[1])].clips.idle))
	return mini(256,total)

static func direction(facing: Vector2i) -> int:
	if facing==Vector2i.ZERO:
		return 0
	return posmod(roundi(Vector2(facing.x,-facing.y).angle_to(Vector2.DOWN)*32.0/TAU),32)

static func sample(track: Dictionary,tick: int) -> Array:
	var length := length_of(track)
	if tick>=length and track.loop>=0:
		var start := int(track.loop)
		tick=start+(tick-start)%(length-start)
	for row in track.keys:
		if tick<row[0]:
			return row
	return track.keys.back()

static func frame(rec: Dictionary,key: Array,heading: int,base_override:=-1) -> Dictionary:
	var base := int(key[1]) if base_override<0 else base_override
	var d := posmod(heading,32) if rec.turn and key[4]==0 else 0
	var index := base+mini(d,32-d)
	if index>=rec.sheet.count:
		index=base if base<rec.sheet.count else 0
	var raw: PackedByteArray=rec.sheet.rects
	var p := index*STRIDE
	var rect := Rect2(raw.decode_u16(p),raw.decode_u16(p+2),raw.decode_u16(p+4),raw.decode_u16(p+6))
	var offset := Vector2(raw.decode_s16(p+8),raw.decode_s16(p+10))
	var mount := Vector2.ZERO
	if index*2+1<rec.mount.size():
		mount=Vector2(rec.mount.decode_s8(index*2),rec.mount.decode_s8(index*2+1))
	if d>16:
		offset.x=-offset.x-rect.size.x
		mount.x=-mount.x
	return {"src":rect,"offset":offset+Vector2(key[2],key[3]),"flip":d>16,"mount":mount,
		"texture":rec.sheet.texture,"index":index,"shadow":rec.shadow}

func add_layers(out: Array,rec: Dictionary,state: String,tick: int,heading: int,origin: Vector2) -> Vector2:
	var act := action(rec,state)
	var track: Dictionary=rec.clips[act]
	var key := sample(track,tick)
	var body := frame(rec,key,heading)
	body.offset+=origin
	var above := []
	var events: Array=track.layers
	if act!="idle" and state!="death":
		events=rec.clips.idle.layers+events
	for ev in events:
		var overlay: Dictionary=images[int(ev[1])]
		var age := tick-int(ev[0])
		var loop: Dictionary=overlay.clips.idle
		if age<0 or (not overlay.shadow and loop.loop<0 and age>=length_of(loop)):
			continue
		var pose := frame(overlay,sample(loop,age),heading,int(key[1]) if overlay.shadow and int(key[1])<overlay.sheet.count else -1)
		pose.offset+=origin+Vector2(ev[2],ev[3])
		if ev[4] or overlay.shadow:
			out.append(pose)
		else:
			above.append(pose)
	if state!="death" or (act=="death" and tick<length_of(track)):
		out.append(body)
	out.append_array(above)
	return body.mount

func poses(id: int,state: String,tick: int,heading: int,aim:=-1) -> Array:
	var out := []
	if not has(id):
		return out
	var pivot := add_layers(out,image_for(id),state,tick,heading,Vector2.ZERO)
	if has(turrets[id]) and state!="death":
		add_layers(out,image_for(turrets[id]),state,tick,heading if aim<0 else aim,pivot)
	return out

func draw(canvas: CanvasItem,id: int,state: String,tick: int,heading: int,at: Vector2,tile: float,
		clip:=Rect2(),tint:=Color.WHITE,aim:=-1) -> bool:
	if not has(id):
		return false
	draw_parts(canvas,poses(id,state,tick,heading,aim),at,tile,clip,tint)
	return true

func draw_projectile(canvas: CanvasItem,rec: Dictionary,state: String,age: int,heading: int,
		at: Vector2,tile: float,clip: Rect2) -> void:
	var parts := []
	add_layers(parts,rec,state,age,heading,Vector2.ZERO)
	draw_parts(canvas,parts,at,tile,clip,Color.WHITE)

static func draw_parts(canvas: CanvasItem,parts: Array,at: Vector2,tile: float,clip: Rect2,tint: Color) -> void:
	var factor := tile/32.0
	for part in parts:
		var src: Rect2=part.src
		var dst := Rect2((at+part.offset*factor).round(),src.size*factor)
		if clip.has_area():
			var visible := dst.intersection(clip)
			if not visible.has_area():
				continue
			var cut := (visible.position-dst.position)/factor
			if part.flip:
				cut.x=(dst.end.x-visible.end.x)/factor
			src=Rect2(src.position+cut,visible.size/factor)
			dst=visible
		if part.flip:
			dst.size.x=-dst.size.x
		var color := Color(0,0,0,0.43)*tint if part.shadow else tint
		canvas.draw_texture_rect_region(part.texture,dst,src,color)

# Use simulation timestamps, even when the actor was offscreen or the display
# skipped a tick. Draws must never advance an order, consume RNG or apply damage.
func actor_pose(a: Dictionary,tick: int) -> Dictionary:
	var id: int=a.type
	var state := "idle"
	var age: int=tick-a.born
	var shot_age: int=tick-a.fired
	var cast_age: int=tick-a.cast_tick
	var heading := direction(a.facing)
	var body := direction(a.body_facing) if has(turrets[id]) else heading
	if a.left:
		state="construct" if supports(id,"construct") else "special"
		var duration_ticks := duration(id,state)
		age=clampi((a.data.time-a.left)*duration_ticks/maxi(1,a.data.time),0,maxi(0,duration_ticks-1))
	elif cast_age<256 and cast_age<duration(id,"cast"):
		state="cast"
		age=cast_age
	elif a.move>0 and (a.prev!=a.cell or not a.get("kin",{}).is_empty()) and tick<a.travel_end:
		state="move"
		age=tick-a.travel_start
	elif shot_age<256 and a.fired>=a.travel_end:
		var fire := "air" if a.air_shot else "attack"
		if a.repeat_shot:
			fire="air_repeat" if a.air_shot else "repeat"
		var delay := duration(id,fire)
		var tail := "air_recover" if a.air_shot else "recover"
		if shot_age<delay:
			state=fire
			age=shot_age
		elif shot_age-delay<duration(id,tail):
			state=tail
			age=shot_age-delay
	elif a.progress>0 and a.order=="mine" or a.order in ["construct","repair"]:
		state="attack" if supports(id,"attack") else "special"
		age=(a.progress if a.progress else tick)%maxi(1,duration(id,state))
	elif not a.queue.is_empty() or not a.research.is_empty():
		state="active"
	elif tick-a.travel_end<256 and tick-a.travel_end<duration(id,"stop"):
		state="stop"
		age=tick-a.travel_end
	return {"state":state,"tick":age,"heading":body,"aim":heading}
