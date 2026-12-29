# SPDX-License-Identifier: MIT
# Runs independently of combat speed. The C++ briefing decoder supplies
# authored times and portrait slots. Sprites use the current scenario atlas.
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
					highlight_end=text_end
					field.play_dialogue(cue.audio,true)
			4: objectives=cue.text
			5: units[cue.slot]=cue.unit
			6: units[cue.slot]=-1
			7:
				speaker=cue.slot
				highlight_end=cue.at+cue.duration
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
			field.buttons.clear()
		"pause": field.paused=not field.paused
		"next":
			field.paused=false
			next_line(field)
		"replay":
			field.paused=false
			restart(field)
	field.get_viewport().set_input_as_handled()
	field.queue_redraw()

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
		var rect := Rect2(x,149,267,163)
		field.draw_rect(rect,field.PANEL if units[slot]>=0 else Color("0d1b26"))
		field.draw_rect(rect,border,false,2)
		if not field.sim.types.has(units[slot]):
			continue
		if field.native!=null:
			field.native.draw(field,units[slot],"idle",int(elapsed*0.024),12,Vector2(x+133,213),56,Rect2(x+4,153,259,117))
		field.box(x+2,271,263,39,field.INK)
		field.text_at(field.sim.types[units[slot]].name,x+13,296,15,border if selected else field.FG,241)
	field.box(94,339,685,237,field.PANEL)
	field.box(94,339,3,237,field.CYAN)
	var name := "TRANSMISSION"
	if speaker>=0 and field.sim.types.has(units[speaker]):
		name=field.sim.types[units[speaker]].name.to_upper()
	field.text_at(name,121,376,15,field.CYAN,627)
	var text := line
	if text.is_empty():
		text="Briefing complete." if elapsed>=rt.intro_ms else "Standing by…"
	var size := 20
	while size>14 and font.get_multiline_string_size(text,HORIZONTAL_ALIGNMENT_LEFT,626,size).y>161:
		size-=1
	field.draw_multiline_string(font,Vector2(121,413),text,HORIZONTAL_ALIGNMENT_LEFT,626,size,8,field.FG)
	field.box(800,339,386,237,field.PANEL)
	field.text_at("OBJECTIVES",825,376,15,field.GOLD)
	field.draw_multiline_string(font,Vector2(825,410),objectives,HORIZONTAL_ALIGNMENT_LEFT,337,16,8,field.FG)
	field.box(94,607,1092,4,field.EDGE)
	field.box(94,607,1092*elapsed/maxi(1,rt.intro_ms),4,field.CYAN)
	field.button(EXIT,"Back","exit")
	field.button(REPLAY,"Replay   R","replay")
	field.button(PAUSE,"Resume   Space" if field.paused else "Pause   Space","pause")
	field.button(NEXT,"Next line   →","next")
	if field.tutorial_action.is_valid():
		field.button(SKIP,"Skip tutorial","skip_tutorial")
	field.button(START,"Start mission   Enter","start",-1,true)
