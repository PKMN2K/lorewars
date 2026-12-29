# SPDX-License-Identifier: MIT
# Runs independently of combat speed. The C++ briefing decoder supplies
# authored times and portrait slots. Sprites cover missing portrait data.
extends RefCounted

const START := Rect2(927,647,259,49)
const REPLAY := Rect2(94,647,160,49)
const PAUSE := Rect2(265,647,160,49)
const NEXT := Rect2(436,647,160,49)
const SKIP := Rect2(735,647,180,49)
const EXIT := Rect2(1046,63,140,35)
var active := false
var elapsed := 0.0
var index := 0
var units := [-1,-1,-1,-1]
var labels := ["","","",""]
var shown_at := [0,0,0,0]
var speaking_at := 0
var speech_end := 0
var speaker := -1
var line := ""
var objectives := ""
var highlight_end := 0
var text_end := 0

func restart(field) -> void:
	field.stop_dialogue()
	var rt=field.sim.campaign_runtime
	active=rt!=null and rt.intro_ms>0 and not rt.intro.is_empty()
	elapsed=0.0
	index=0
	line=""
	speaker=-1
	units.fill(-1)
	labels.fill("")
	shown_at.fill(0)
	speaking_at=0
	speech_end=0
	objectives=""
	highlight_end=0
	text_end=0
	if active:
		advance(field,0.0)

func advance(field,dt: float) -> void:
	var rt=field.sim.campaign_runtime
	elapsed=minf(elapsed+dt*1000.0,rt.intro_ms)
	while index<rt.intro.size() and rt.intro[index].at<=elapsed:
		var cue: Dictionary=rt.intro[index]
		index+=1
		match cue.op:
			2: field.play_dialogue(cue.audio,false)
			3,8:
				line=cue.text
				text_end=cue.at+cue.duration
				if cue.op==8:
					speaker=cue.slot
					# A briefing may select a building to show its advisor.
					# Use the authored speaker name when the caption supplies it.
					if line.contains(":  "):
						var parsed: Dictionary=rt.caption(line)
						if not parsed.speaker.is_empty():
							labels[speaker]=parsed.speaker
							line=parsed.text
					highlight_end=text_end
					speaking_at=cue.at
					speech_end=text_end
					if rt.audio.has(cue.audio):
						speech_end=mini(speech_end,cue.at+roundi(rt.audio[cue.audio].get_length()*1000))
					field.play_dialogue(cue.audio,true)
			4: objectives=cue.text
			5:
				units[cue.slot]=cue.unit
				labels[cue.slot]=field.sim.types.get(cue.unit,{}).get("name","")
				shown_at[cue.slot]=cue.at
			6:
				units[cue.slot]=-1
				if speaker==cue.slot:
					speaker=-1
			7:
				speaker=cue.slot
				highlight_end=cue.at+cue.duration
				speaking_at=cue.at
				speech_end=highlight_end
	if elapsed>=highlight_end:
		speaker=-1
	if elapsed>=text_end and elapsed<rt.intro_ms:
		line=""

func next_line(field) -> void:
	var rt=field.sim.campaign_runtime
	field.stop_dialogue()
	for j in range(index,rt.intro.size()):
		var item: Dictionary=rt.intro[j]
		if item.op in [3,8]:
			advance(field,(item.at-elapsed)/1000.0+0.00001)
			return
	advance(field,(rt.intro_ms-elapsed)/1000.0+0.00001)

func input(field,e: InputEvent) -> void:
	var command := ""
	if e is InputEventKey and e.pressed and not e.echo:
		match e.keycode:
			KEY_ENTER,KEY_KP_ENTER,KEY_ESCAPE: command="start"
			KEY_SPACE: command="pause"
			KEY_RIGHT: command="next"
			KEY_R: command="replay"
			KEY_F5:
				if not field.standalone:
					command="exit"
	elif e is InputEventMouse:
		field.cursor=e.position
		if e is InputEventMouseButton and e.pressed and e.button_index==MOUSE_BUTTON_LEFT:
			for item in field.buttons:
				if item[0].has_point(e.position):
					command=item[1]
					break
	match command:
		"exit": field.leave()
		"skip_tutorial":
			if field.tutorial_action.is_valid():
				field.tutorial_action.call_deferred()
		"start":
			field.stop_dialogue()
			active=false
			field.paused=false
			field.clock=0.0
			field.start_music()
			field.buttons.clear()
		"pause": field.paused=not field.paused
		"next":
			field.paused=false
			next_line(field)
		"replay":
			field.paused=false
			restart(field)
			field.start_music()
	field.get_viewport().set_input_as_handled()
	field.queue_redraw()

func slot_pose(field,slot: int) -> Dictionary:
	if units[slot]<0:
		return {}
	var talk := slot==speaker and elapsed<speech_end
	var start: int=speaking_at if talk else shown_at[slot]
	return field.sim.campaign_runtime.portraits.pose(units[slot],talk,int(elapsed)-start)

func draw(field) -> void:
	var rt=field.sim.campaign_runtime
	var font := ThemeDB.fallback_font
	field.box(0,0,1280,5,field.CYAN)
	field.text_at("MISSION BRIEFING",94,75,15,field.CYAN)
	field.text_at(field.sim.label,94,118,31,field.FG,930)
	for slot in 4:
		var x := 94+slot*275
		var selected := slot==speaker
		var border: Color=field.CYAN if selected else field.EDGE
		var rect := Rect2(x,139,267,199)
		field.draw_rect(rect,field.PANEL if units[slot]>=0 else Color("0d1b26"))
		field.draw_rect(rect,border,false,2)
		if not field.sim.types.has(units[slot]):
			continue
		var face := slot_pose(field,slot)
		if not face.is_empty():
			# Keep all 60 x 56 source pixels at an integral scale.
			rt.portraits.draw(field,face,Rect2(x+43,141,180,168))
		elif field.native!=null:
			field.native.draw(field,units[slot],"idle",int(elapsed*0.024),12,Vector2(x+133,225),56,Rect2(x+4,143,259,165))
		field.box(x+2,309,263,27,field.INK)
		field.text_at(labels[slot],x+13,328,15,border if selected else field.FG,241)
	field.box(94,354,685,237,field.PANEL)
	field.box(94,354,3,237,field.CYAN)
	var name := "TRANSMISSION"
	if speaker>=0 and not labels[speaker].is_empty():
		name=labels[speaker].to_upper()
	field.text_at(name,121,386,15,field.CYAN,627)
	var text := line
	if text.is_empty():
		text="Briefing complete." if elapsed>=rt.intro_ms else "Standing by…"
	var size := 20
	while size>13 and font.get_multiline_string_size(text,HORIZONTAL_ALIGNMENT_LEFT,626,size).y>162:
		size-=1
	field.draw_multiline_string(font,Vector2(121,422),text,HORIZONTAL_ALIGNMENT_LEFT,626,size,9,field.FG)
	field.box(800,354,386,237,field.PANEL)
	field.text_at("OBJECTIVES",825,386,15,field.GOLD)
	field.draw_multiline_string(font,Vector2(825,418),objectives,HORIZONTAL_ALIGNMENT_LEFT,337,16,8,field.FG)
	field.box(94,607,1092,4,field.EDGE)
	field.box(94,607,1092*elapsed/maxi(1,rt.intro_ms),4,field.CYAN)
	field.button(EXIT,"Back","exit")
	field.button(REPLAY,"Replay   R","replay")
	field.button(PAUSE,"Resume   Space" if field.paused else "Pause   Space","pause")
	field.button(NEXT,"Next line   →","next")
	if field.tutorial_action.is_valid():
		field.button(SKIP,"Skip tutorial","skip_tutorial")
	field.button(START,"Start mission   Enter","start",-1,true)
