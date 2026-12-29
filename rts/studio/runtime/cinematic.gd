# SPDX-License-Identifier: MIT
# Full-screen SMK2 playback shared by the editor, lobby and packaged game.
# One indexed frame, its native trees and a short stereo buffer stay resident.
extends Control

signal finished

const Bank := preload("res://runtime/movie_bank.gd")
const Combat := preload("res://runtime/combat.gd")
# Offsets in the fixed-size native Cinema state, in 32-bit words.
const RGB := 349488
const PCM := 497328
const INPUT := 520848
const RATE := 22050
const SECONDS := 0.06666
const FRAME := Rect2(0,72,1280,616)
const ACCENT := Color("73edc7")
var audio := AudioStreamPlayer.new()
var stream: AudioStreamGeneratorPlayback
var state := PackedInt32Array()
var raw := PackedByteArray()
var picture: ImageTexture
var films := {}
var route := {}
var clip := ""
var offset := 0
var width := 0
var frame := -1
var count := 0
var samples := 0
var elapsed := 0.0
var paused := false
var hud := 0.0
var latency := 0.0
var closed := false

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	texture_filter=CanvasItem.TEXTURE_FILTER_NEAREST
	z_index=30
	add_child(audio)
	set_process(false)
	set_process_input(false)

func play(entry: String,assets: Dictionary) -> bool:
	route=Bank.route(entry)
	films=assets
	if route.is_empty() or not Combat.load_runtime() or not start_clip(route.clips[0]):
		close()
		return false
	set_process(true)
	set_process_input(true)
	hud=3.0
	return true

func start_clip(name: String) -> bool:
	stop_sound()
	clip=name
	raw=Bank.read_clip(name,films)
	if raw.size()<104 or raw.decode_u32(0)!=0x324b4d53 or raw.decode_s32(16)!=-6666:
		return false
	width=raw.decode_u32(4)
	count=raw.decode_u32(12)
	if width not in [320,640] or raw.decode_u32(8)!=308 or count<1 or count>4096 or raw.decode_u32(72)!=0xf0005622:
		return false
	offset=104+5*count
	frame=-1
	samples=0
	elapsed=0.0
	paused=false
	picture=null
	state=PackedInt32Array()
	state.resize(INPUT)
	state[1]=width
	if not packet(raw.decode_u32(52),-1):
		return false
	var generator := AudioStreamGenerator.new()
	generator.mix_rate=RATE
	generator.buffer_length=2.0
	audio.stream=generator
	latency=AudioServer.get_output_latency()
	if not next_frame() or not stream:
		return false
	queue_redraw()
	return true

func packet(length: int,flags: int) -> bool:
	if length<1 or length>327680 or offset+length>raw.size():
		return false
	var chunk := raw.slice(offset,offset+length)
	offset+=length
	chunk.resize((length+3)&~3)
	state.resize(INPUT)
	state[0]=length
	state[2]=flags
	state.append_array(chunk.to_int32_array())
	var result: Variant=ClassDB.class_call_static(Combat.CLASS,&"cinema",state)
	if not result is PackedInt32Array or result.size()!=state.size():
		return false
	state=result
	return true

func next_frame() -> bool:
	if frame+1>=count:
		return false
	frame+=1
	if not packet(raw.decode_u32(104+frame*4)&0xfffffffc,raw[104+count*4+frame]):
		return false
	var pixels := state.slice(RGB,RGB+width*308*3/4).to_byte_array()
	var img := Image.create_from_data(width,308,false,Image.FORMAT_RGB8,pixels)
	if picture==null:
		picture=ImageTexture.create_from_image(img)
	else:
		picture.update(img)
	# The first packet carries about one second of audio ahead of video.
	# Preserve the original stereo channels and let the mixer resample.
	var n := state[3]
	if n:
		var frames := PackedVector2Array()
		frames.resize(n)
		for i in n:
			var pair := state[PCM+i]
			frames[i]=Vector2(((pair&65535)^32768)-32768,pair>>16)/32768.0
		# Build the entire lead-in before starting the mixer. Large title
		# cards may take longer to upload than the first mix interval.
		if frame==0:
			audio.play()
			stream=audio.get_stream_playback()
		if not stream or not stream.push_buffer(frames):
			return false
		samples+=n
	# The final mixer request can straddle the last sample. Pad only
	# beyond the film's end, without changing its duration.
	if frame==count-1:
		var tail := PackedVector2Array()
		tail.resize(4096)
		stream.push_buffer(tail)
	return true

func stop_sound() -> void:
	audio.stop()
	audio.stream_paused=false
	stream=null
	audio.stream=null

func close() -> void:
	if closed:
		return
	closed=true
	set_process(false)
	set_process_input(false)
	stop_sound()
	raw=PackedByteArray()
	state=PackedInt32Array()
	films={}
	picture=null
	hide()
	finished.emit()
	queue_free()

func advance_clip() -> void:
	var i: int=route.clips.find(clip)+1
	if i>=route.clips.size() or not start_clip(route.clips[i]):
		close()

func _process(dt: float) -> void:
	if closed:
		return
	if hud>0:
		hud=maxf(0,hud-dt)
		queue_redraw()
	if paused:
		return
	# Include mix time and output latency. Do not advance the picture
	# during the initial upload, before the mixer consumes the first packet.
	var playback := audio.get_playback_position()
	if playback>0.0:
		advance_to(playback+AudioServer.get_time_since_last_mix()-latency)

func advance_to(time: float) -> void:
	if paused or closed:
		return
	elapsed=maxf(time,elapsed)
	var target := mini(count-1,int(elapsed/SECONDS))
	# Delta frames depend on every intervening plane, even after a slow draw.
	while frame<target:
		if not next_frame():
			close()
			return
		queue_redraw()
	if elapsed>=count*SECONDS:
		advance_clip()

func _input(event: InputEvent) -> void:
	if closed:
		return
	get_viewport().set_input_as_handled()
	if event is InputEventMouseMotion:
		hud=2.5
	elif event is InputEventMouseButton and event.pressed and event.button_index==MOUSE_BUTTON_LEFT:
		close()
	elif event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_SPACE:
				paused=not paused
				audio.stream_paused=paused
				hud=2.5
			KEY_R:
				if not start_clip(route.clips[0]):
					close()
			KEY_RIGHT: advance_clip()
			KEY_ESCAPE,KEY_ENTER,KEY_KP_ENTER: close()
	queue_redraw()

func _draw() -> void:
	draw_rect(Rect2(0,0,1280,760),Color.BLACK)
	if picture:
		# 320-wide video has double-width pixels. Text cards are 640 wide.
		draw_texture_rect(picture,FRAME,false)
	if (hud>0 or paused) and not route.is_empty():
		var font := ThemeDB.fallback_font
		draw_string(font,Vector2(36,44),route.title,HORIZONTAL_ALIGNMENT_LEFT,900,21,ACCENT)
		var hint := "Space   Resume" if paused else "Space   Pause"
		draw_string(font,Vector2(36,732),hint+"      R   Replay      Esc   Skip",HORIZONTAL_ALIGNMENT_LEFT,1080,16,Color("dbe6ed"))
		if route.clips.size()>1 and clip==route.clips[0]:
			draw_string(font,Vector2(965,732),"Right arrow   Skip title card",HORIZONTAL_ALIGNMENT_RIGHT,278,16,ACCENT)
