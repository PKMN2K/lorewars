# SPDX-License-Identifier: MIT
# Thin desktop controller. Both entry points use this exact clock and command surface.
extends Control

signal departed
signal restarted
const Skills := preload("res://ability_defs.gd")
const Battle := preload("res://match.gd")
const Sprites := preload("res://sprites.gd")
var sprites := Sprites.new()
var effects := []
var states_started := {}
const Rules := preload("res://runtime/rules.gd")
const FIELD := Rect2(0,60,1280,502)
const MINI := Rect2(21,584,192,150)
const INK := Color("0a141d")
const PANEL := Color("152533")
const EDGE := Color("365063")
const FG := Color("e9f3fc")
const SUB := Color("9cb4c5")
const GOLD := Color("ffcc77")
const CYAN := Color("6be5c1")
const BLUE := Color("77caff")
const RED := Color("ff8569")
const TERRAIN := [Color("425e50"),Color("234767"),Color("595e63"),Color("927b55"),Color("425e50")]
var sim
var source := {}
var scenario
var art
const Native := preload("res://pc_animation.gd")
var native: Native
var voices: Array[AudioStreamPlayer]=[]
var dialogue: Array[AudioStreamPlayer]=[]
var spoken := {}
var speech_elapsed := 0.0
var tutorial_action := Callable()
const Music := preload("res://runtime/music.gd")
var music := Music.new()
var music_side := 1
const Cinematic := preload("res://runtime/cinematic.gd")
var movie: Cinematic
var skip_opening := false
var victory_shown := false
var intro := preload("res://runtime/briefing_panel.gd").new()
var race := 1
var carry := {}
var campaign := false
var assignments := []
var standalone := false
var game_title := ""
var offset := Vector2i.ZERO
var scale_px := 32
var clock := 0.0
var speed := 1
var paused := false
var show_objectives := true
var active := true
var dragging := false
var panning := false
var anchor := Vector2.ZERO
var pan_start := Vector2i.ZERO
var cursor := Vector2(-1,-1)
var buttons := []
var mode := ""
var cast_id := -1
var cast_source := -1
var master := false
var page := 0
var build_kind := -1
var worker := -1
var focus := -1
var inspected := -1
var message := ""
var expires := 0
var mark_at := -1
var mark_aim := -Vector2i.ONE
var mark_age := 0.0
var camera_fraction := Vector2.ZERO

func open(p: Dictionary,m,atlas,choice: int,game: bool,picks: Array=[]) -> void:
	if music.get_parent()==null:
		add_child(music)
	assignments=picks.duplicate()
	source=p.duplicate(true)
	scenario=m
	art=atlas
	native=atlas.native if atlas!=null else null
	race=choice
	standalone=game
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	texture_filter=CanvasItem.TEXTURE_FILTER_NEAREST
	restart(true)

func can_play_movie() -> bool:
	return scenario!=null and (not scenario.films.is_empty() or Cinematic.Bank.bundled(scenario.member))

func start_music() -> void:
	if scenario==null or movie!=null or not active:
		music.silence()
		return
	var mode := "briefing" if intro.active else "battle"
	if sim.winner>=0:
		mode="victory" if sim.winner==sim.player else "defeat"
	music.select(scenario.member,scenario.music,mode,music_side)

func show_movie(opening: bool) -> void:
	music.silence()
	stop_dialogue()
	for voice in voices:
		voice.stop()
	dragging=false
	panning=false
	buttons.clear()
	movie=Cinematic.new()
	add_child(movie)
	movie.finished.connect(movie_done.bind(movie,opening))
	movie.play(scenario.member,scenario.films)

func movie_done(sender: Cinematic,opening: bool) -> void:
	if sender!=movie:
		return
	movie=null
	if opening and active:
		intro.restart(self)
	start_music()
	queue_redraw()

func cancel_movie() -> void:
	if movie!=null:
		var previous := movie
		movie=null
		previous.close()

func restart(first:=false) -> void:
	cancel_movie()
	music.silence()
	victory_shown=false
	sim=Battle.new(source,scenario,art,race,assignments,carry)
	if scenario!=null:
		music_side=Music.side_for(sim,scenario,race)
	for voice in voices:
		voice.stop()
	if sim.combat!=null:
		sim.combat.sound.connect(play_weapon)
	effects.clear()
	states_started.clear()
	sprites.load_book(source if scenario==null else scenario.objects)
	if native!=null or not sprites.bindings.is_empty() or not sim.abilities.is_empty():
		sim.effect.connect(on_effect)
	clock=0.0
	paused=false
	show_objectives=true
	dragging=false
	panning=false
	master=false
	mode=""
	build_kind=-1
	page=0
	focus=-1
	inspected=-1
	mark_at=-1
	message=""
	scale_px=28 if sim.sandbox else 32
	center(sim.start)
	if sim.selected.is_empty():
		for a in sim.actors:
			if a.team==sim.player and a.data.depot and sim.visible(a):
				sim.selected=[a.id]
				break
	if first and not skip_opening and can_play_movie() and Cinematic.Bank.route(scenario.member).when=="opening":
		show_movie(true)
	else:
		intro.restart(self)
		start_music()
	restarted.emit()
	queue_redraw()

func leave() -> void:
	active=false
	music.silence()
	cancel_movie()
	mouse_filter=Control.MOUSE_FILTER_IGNORE
	departed.emit()
	queue_free()

func view_size() -> Vector2i:
	return Vector2i(ceili(FIELD.size.x/scale_px),ceili(FIELD.size.y/scale_px))

func center(at: int) -> void:
	offset=sim.point(at)-view_size()/2
	clamp_view()

func clamp_view() -> void:
	var limit := Vector2i(sim.width,sim.height)-view_size()
	offset=offset.clamp(Vector2i.ZERO,limit.max(Vector2i.ZERO))+limit.min(Vector2i.ZERO)/2

func tile(pos: Vector2) -> Vector2i:
	return Vector2i(((pos-FIELD.position)/scale_px).floor())+offset

func aim_at(pos: Vector2) -> Vector2i:
	return Vector2i((((pos-FIELD.position)/scale_px+Vector2(offset))*Battle.Motion.TILE).floor())

func screen_at(p: Vector2i) -> Vector2:
	return FIELD.position+(Vector2(p)/float(Battle.Motion.TILE)-Vector2(offset))*scale_px

func cell_at(pos: Vector2) -> int:
	return sim.cell(tile(pos)) if FIELD.has_point(pos) else -1

func pos_at(at: int) -> Vector2:
	return FIELD.position+(Vector2(sim.point(at)-offset)+Vector2(0.5,0.5))*scale_px

func rect_at(kind: int,at: int) -> Rect2:
	var box: Rect2i=sim.footprint(kind,at)
	return Rect2(FIELD.position+Vector2(box.position-offset)*scale_px,Vector2(box.size)*scale_px)

func mini_rect() -> Rect2:
	var size := Vector2(sim.width,sim.height)
	size*=minf(MINI.size.x/size.x,MINI.size.y/size.y)
	return Rect2(MINI.get_center()-size/2,size)

func mini_pos(at: int) -> Vector2:
	var r := mini_rect()
	return r.position+(Vector2(sim.point(at))+Vector2(0.5,0.5))*r.size/Vector2(sim.width,sim.height)

func tell(text: String) -> void:
	message=text
	expires=Time.get_ticks_msec()+3000

func stop_dialogue() -> void:
	spoken={}
	speech_elapsed=0.0
	for channel in dialogue:
		channel.stop()
		channel.stream=null

func play_dialogue(id: int,speech: bool) -> void:
	var rt=sim.campaign_runtime
	if rt==null or not rt.audio.has(id):
		return
	# The first channel is reserved for speech. Sound effects may overlap.
	var index := 0
	if not speech:
		index=1 if dialogue.size()<2 or not dialogue[1].playing else 2
	while dialogue.size()<=index:
		var channel := AudioStreamPlayer.new()
		add_child(channel)
		dialogue.append(channel)
	var player: AudioStreamPlayer=dialogue[index]
	player.stream=rt.audio[id]
	player.volume_db=-2.0 if speech else -5.0
	player.play()

func process_dialogue(dt:=0.0) -> void:
	if sim.campaign_runtime!=null and not intro.active:
		# Dialogue plays at normal speed even when combat runs at 2x or 4x.
		# The script can also continue before its current line has finished.
		if not paused:
			speech_elapsed+=dt
		for cue in sim.campaign_runtime.cues:
			if cue[1]:
				spoken=cue[2]
				speech_elapsed=0.0
			play_dialogue(cue[0],bool(cue[1]))
		sim.campaign_runtime.cues.clear()
		var cue_now: Dictionary=sim.campaign_runtime.transmission
		if not cue_now.is_empty() and not is_same(cue_now,spoken):
			spoken={}
	for channel in dialogue:
		if channel.stream_paused!=paused:
			channel.stream_paused=paused

func _process(dt: float) -> void:
	if not active or sim==null or movie!=null:
		return
	if intro.active:
		if not paused:
			intro.advance(self,dt)
		process_dialogue()
		music.mix(paused,not dialogue.is_empty() and dialogue[0].playing,dt)
		queue_redraw()
		return
	if not paused and sim.winner<0:
		clock+=minf(dt,0.25)*speed
		while clock>=1.0/Battle.HZ:
			sim.step()
			clock-=1.0/Battle.HZ
	if not victory_shown and sim.winner>=0 and sim.winner==sim.player:
		victory_shown=true
		if can_play_movie() and Cinematic.Bank.route(scenario.member).when=="victory":
			show_movie(false)
			return
	if sim.winner>=0 and music.phase=="battle":
		start_music()
	process_dialogue(dt)
	music.mix(paused,not dialogue.is_empty() and dialogue[0].playing,dt)
	if sim.campaign_runtime!=null and sim.campaign_runtime.focus>=0:
		center(sim.campaign_runtime.focus)
		sim.campaign_runtime.focus=-1
	if mode in ["cast","power"] and (lead()!=cast_source or sim.winner>=0):
		mode=""
	if not panning:
		camera_fraction+=Input.get_vector("ui_left","ui_right","ui_up","ui_down")*dt*22
		offset+=Vector2i(camera_fraction)
		camera_fraction-=Vector2(Vector2i(camera_fraction))
		clamp_view()
	mark_age=maxf(0,mark_age-dt)
	queue_redraw()

func lead() -> int:
	return sim.selected[0] if not sim.selected.is_empty() and sim.live(sim.selected[0]) else -1

func action(op: String,arg:=-1) -> void:
	if op in ["cast","power","train","convert","cancel","research"] and mode in ["cast","power"]:
		mode=""
	match op:
		"power":
			if sim.powers==null or lead()<0:
				return
			var caster: Dictionary=sim.actors[lead()]
			var issue: String=sim.powers.error(sim,caster,arg)
			if issue!="":
				tell(issue)
				return
			if arg in [sim.Powers.ARCHON,sim.Powers.DARK_ARCHON]:
				for id in sim.selected:
					if sim.live(id) and sim.Powers.accepts(sim,caster,sim.actors[id],arg):
						if not sim.powers.order(sim,caster.id,arg,sim.actors[id].cell,id):
							tell(sim.last_error)
						return
			cast_source=caster.id
			cast_id=arg
			mode="power"
			master=false
			expires=0
			if arg==sim.Powers.LIFT:
				send_at(caster.cell,false)
		"cast":
			var error: String=sim.cast_error(lead(),arg)
			if error!="":
				tell(error)
				return
			cast_source=lead()
			cast_id=arg
			mode="cast"
			master=false
			expires=0
			if sim.abilities[arg].aim==Skills.SELF:
				send_at(sim.actors[cast_source].cell,false)
		"leave": leave()
		"restart": restart()
		"objectives": show_objectives=not show_objectives
		"pause": paused=not paused
		"speed": speed=1 if speed==4 else speed*2
		"master":
			master=not master
			page=0
			mode=""
		"next": page=arg
		"home": center(sim.start)
		"technology":
			if sim.winner>=0:
				return
			mode=""
			var used := false
			for id in sim.selected:
				if sim.live(id) and sim.actors[id].team==sim.player and sim.Book.command(sim,sim.actors[id],arg):
					used=true
			if not used:
				tell("Cannot use that technology now.")
		"unload":
			sim.command(sim.start,"unload")
			mode=""
		"move","attack","hold","stop","patrol":
			if op in ["hold","stop"]:
				sim.command(sim.start,op)
				mode=""
			else:
				mode=op
		"build":
			build_kind=arg
			worker=-1 if master else lead()
			mode="build"
		"train","convert","cancel","research":
			if sim.winner>=0:
				return
			sim.last_error=""
			var ok := false
			if op=="cancel":
				ok=sim.cancel(lead())
			elif op=="research":
				ok=sim.research(sim.player,arg,-1 if master else lead())
			elif op=="convert":
				ok=sim.convert(lead(),arg)
			elif master:
				ok=sim.global_train(arg,sim.cell(offset+view_size()/2))
			else:
				ok=sim.produce(sim.player,arg,lead())
			if not ok:
				tell(sim.last_error if sim.last_error!="" else "Order unavailable.")
			elif op=="research":
				tell("Researching "+sim.upgrades[arg].name+".")
			else:
				tell("Order canceled." if op=="cancel" else sim.types[arg].name+" queued.")
	queue_redraw()

func send_at(at: int,append: bool,aim:=-Vector2i.ONE) -> void:
	if at<0 or sim.winner>=0:
		return
	if mode=="power":
		if lead()!=cast_source:
			mode=""
			return
		if not sim.powers.order(sim,cast_source,cast_id,at,-1,false,aim):
			tell(sim.last_error)
			return
	elif mode=="cast":
		if lead()!=cast_source:
			mode=""
			return
		if not sim.cast(cast_source,cast_id,at,aim):
			tell(sim.last_error)
			return
		tell(sim.abilities[cast_id].name+" cast.")
	elif mode=="build":
		var id: int=worker if worker>=0 else sim.nearest_builder(sim.player,build_kind,at)
		if not sim.build(id,build_kind,at):
			tell(sim.last_error)
			return
		tell("Worker dispatched.")
	else:
		sim.command(at,mode if mode!="" else "context",append,aim)
	mark_at=at
	mark_aim=aim if sim.motion!=null and mode in ["","move","attack","patrol"] else -Vector2i.ONE
	mark_age=0.48
	mode=""

func _input(e: InputEvent) -> void:
	if not active or sim==null or movie!=null or not is_visible_in_tree():
		return
	if intro.active:
		intro.input(self,e)
		return
	if e is InputEventKey and e.pressed and not e.echo:
		match e.keycode:
			KEY_ESCAPE:
				if mode!="" or master:
					expires=0
					mode=""
					master=false
				else:
					action("pause")
			KEY_F5:
				if not standalone:
					leave()
			KEY_O: action("objectives")
			KEY_SPACE: action("pause")
			KEY_A: action("attack")
			KEY_M: action("move")
			KEY_P:
				if sim.powers!=null:
					action("patrol")
			KEY_H: action("hold")
			KEY_S: action("stop")
			KEY_B: action("master")
			KEY_C: action("cancel")
			KEY_U: action("unload")
			KEY_HOME: center(sim.start)
			KEY_Z,KEY_X,KEY_V:
				if lead()>=0 and not e.ctrl_pressed and not e.meta_pressed:
					var slots: Array=sim.actors[lead()].data.get("slots",[])
					var index := [KEY_Z,KEY_X,KEY_V].find(e.keycode)
					if index<slots.size() and slots[index]>=0:
						action("cast",slots[index])
					elif sim.powers!=null:
						var options := actions().filter(func(row):return row[1]=="power")
						if index<options.size():
							action("power",options[index][2])
			KEY_F: sim.select_box(Rect2i(offset,view_size()))
			KEY_Q,KEY_W,KEY_E:
				if sim.sandbox and sim.winner<0:
					var slot: int={KEY_Q:0,KEY_W:1,KEY_E:2}[e.keycode]
					var menu: Array=sim.training_options(sim.player,sim.faction_site(sim.player,0))
					if slot>=menu.size():
						tell("No unit in this outpost slot.")
					elif not sim.global_train(menu[slot],sim.start):
						tell(sim.last_error)
			_:
				if e.keycode>=KEY_1 and e.keycode<=KEY_4:
					sim.control_group(e.keycode-KEY_1,e.ctrl_pressed)
		get_viewport().set_input_as_handled()
		return
	if not e is InputEventMouse:
		return
	cursor=e.position
	if e is InputEventMouseMotion:
		if panning:
			offset=pan_start-Vector2i((cursor-anchor)/scale_px)
			clamp_view()
		return
	if not e is InputEventMouseButton:
		return
	get_viewport().set_input_as_handled()
	if not e.pressed:
		if e.button_index==MOUSE_BUTTON_MIDDLE:
			panning=false
		if e.button_index==MOUSE_BUTTON_LEFT and dragging:
			dragging=false
			var end := tile(cursor.clamp(FIELD.position,FIELD.end-Vector2.ONE))
			var from := tile(anchor)
			var id: int=sim.who(cell_at(anchor),true,aim_at(anchor))
			var click := anchor.distance_to(cursor)<4.0 if sim.motion!=null else from==end
			if click and id>=0:
				var a: Dictionary=sim.actors[id]
				focus=id
				if a.team==sim.player and a.home<0 and (sim.powers==null or a.type!=13):
					if not e.shift_pressed:
						sim.selected.clear()
					if id not in sim.selected and sim.selected.size()<Battle.MAX_GROUP:
						sim.selected.append(id)
				else:
					sim.selected.clear()
			else:
				focus=-1
				var start := aim_at(anchor)
				var finish := aim_at(cursor.clamp(FIELD.position,FIELD.end-Vector2.ONE))
				var area := Rect2i(start.min(finish),(start-finish).abs()+Vector2i.ONE)
				sim.select_box(Rect2i(from.min(end),(from-end).abs()+Vector2i.ONE),-1,e.shift_pressed,area)
			page=0
			master=false
		return
	if e.button_index==MOUSE_BUTTON_LEFT:
		for b in buttons:
			if b[0].has_point(cursor):
				action(b[1],b[2])
				return
	if mode in ["cast","power"] and e.button_index==MOUSE_BUTTON_RIGHT:
		mode=""
		expires=0
		return
	var mini := mini_rect()
	if mini.has_point(cursor):
		var loc := Vector2i((cursor-mini.position)/mini.size*Vector2(sim.width,sim.height))
		if e.button_index==MOUSE_BUTTON_LEFT and mode=="power" and cast_id in sim.Powers.POINT:
			send_at(sim.cell(loc),false)
		elif e.button_index==MOUSE_BUTTON_LEFT:
			center(sim.cell(loc))
		elif e.button_index==MOUSE_BUTTON_RIGHT:
			send_at(sim.cell(loc),e.shift_pressed)
		return
	if not FIELD.has_point(cursor):
		return
	var at := cell_at(cursor)
	match e.button_index:
		MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN:
			var pivot := tile(cursor)
			scale_px=clampi(scale_px+(4 if e.button_index==MOUSE_BUTTON_WHEEL_UP else -4),16,52)
			offset+=pivot-tile(cursor)
			clamp_view()
		MOUSE_BUTTON_MIDDLE:
			panning=true
			anchor=cursor
			pan_start=offset
		MOUSE_BUTTON_RIGHT:
			if mode=="build":
				mode=""
			else:
				send_at(at,e.shift_pressed,aim_at(cursor))
		MOUSE_BUTTON_LEFT:
			if mode!="":
				send_at(at,e.shift_pressed,aim_at(cursor))
			elif e.double_click and sim.who(at,true,aim_at(cursor))>=0:
				sim.select_box(Rect2i(offset,view_size()),sim.actors[sim.who(at,true,aim_at(cursor))].type)
			else:
				anchor=cursor
				dragging=true

func text_at(value: String,x: float,y: float,size:=15,color:=FG,w:=360) -> void:
	draw_string(ThemeDB.fallback_font,Vector2(x,y),value,HORIZONTAL_ALIGNMENT_LEFT,w,size,color)

func box(x: float,y: float,w: float,h: float,color: Color) -> void:
	draw_rect(Rect2(x,y,w,h),color)

func button(r: Rect2,title: String,op: String,arg:=-1,highlight:=false,hint:="") -> void:
	buttons.append([r,op,arg])
	var over := r.has_point(cursor)
	draw_rect(r,CYAN if highlight else EDGE.lightened(0.15) if over else Color("233b4d"))
	draw_rect(r,FG if over else CYAN if highlight else EDGE,false,1)
	var clip := {}
	if op in ["research","cast"]:
		clip=sprites.get_clip(arg,"icon")
	elif op in ["train","build"]:
		clip=sprites.get_clip(arg,"idle")
	var shift := 0
	if sprites.draw(self,clip,r.position+Vector2(15,13),20,sim.tick,Vector2i.RIGHT,Color.WHITE,true):
		shift=21
	var size := 14
	if op in ["research","power","technology"]:
		while size>10 and ThemeDB.fallback_font.get_string_size(title,HORIZONTAL_ALIGNMENT_LEFT,-1,size).x>r.size.x-16-shift:
			size-=1
	text_at(title,r.position.x+9+shift,r.position.y+(19 if hint!="" else r.size.y*0.5+5),size,INK if highlight else FG,int(r.size.x)-16-shift)
	if hint!="":
		text_at(hint,r.position.x+9,r.position.y+36,12,GOLD,int(r.size.x)-16)

func _draw() -> void:
	if sim==null or movie!=null:
		return
	buttons.clear()
	box(0,0,1280,760,INK)
	if intro.active:
		intro.draw(self)
		return
	draw_terrain()
	for marker in sim.markers:
		if sim.seen[marker[1]] and art!=null and art.frames.has(marker[0]):
			var frame: Rect2=art.frames[marker[0]]
			var size := frame.size*scale_px/float(art.tile_pixels)
			draw_texture_rect_region(art.units,Rect2(pos_at(marker[1])-size/2,size),frame)
	for air in [false,true]:
		for a in sim.actors:
			if a.data.flying==air and sim.visible(a):
				draw_actor(a)
	draw_effects()
	draw_spells()
	for plan in sim.plans.values():
		if sim.vision[plan.cell]:
			draw_rect(rect_at(plan.type,plan.cell),GOLD,false,2)
	if mode=="build" and cell_at(cursor)>=0:
		var at := cell_at(cursor)
		if sim.gas_site(sim.player,build_kind) and sim.live(sim.ground[at]):
			at=sim.actors[sim.ground[at]].cell
		var color := CYAN if sim.site_error(sim.player,build_kind,at)=="" else RED
		draw_rect(rect_at(build_kind,at),Color(color,0.32))
		draw_rect(rect_at(build_kind,at),color,false,2)
	if dragging:
		draw_rect(Rect2(anchor,cursor-anchor).abs(),CYAN,false,1.5)
	if mark_age>0:
		draw_arc(screen_at(mark_aim) if mark_aim.x>=0 else pos_at(mark_at),6+mark_age*25,0,TAU,24,CYAN,2)
	if sim.mission!=null:
		draw_mission()
	elif not sim.briefing.is_empty():
		button(Rect2(14,74,202,28),"Mission briefing     O","objectives",-1,show_objectives)
		if show_objectives:
			var font := ThemeDB.fallback_font
			var h := ceili(font.get_multiline_string_size(sim.briefing,HORIZONTAL_ALIGNMENT_LEFT,350,14).y)+22
			box(14,102,382,mini(h,334),Color(INK,0.95))
			box(14,102,3,mini(h,334),GOLD)
			draw_multiline_string(font,Vector2(28,125),sim.briefing,HORIZONTAL_ALIGNMENT_LEFT,350,14,16,FG)
	if sim.campaign_runtime!=null and sim.mission==null:
		draw_campaign(sim.campaign_runtime)
	if sim.winner>=0 or paused:
		box(468,267,344,80,INK)
		text_at("PAUSED" if sim.winner<0 else "VICTORY" if sim.winner==sim.player else "DEFEAT",503,313,26,CYAN)
	if campaign and sim.winner>=0:
		button(Rect2(507,356,266,46),"Return to campaign","leave",-1,true)
	draw_head()
	draw_panel()

func current_transmission() -> Dictionary:
	var rt=sim.campaign_runtime
	if rt==null:
		return {}
	if not rt.transmission.is_empty() and sim.tick<rt.transmission.until:
		return rt.transmission
	if not spoken.is_empty() and speech_elapsed<rt.audio[spoken.audio].get_length():
		return spoken
	return {}

func transmission_pose() -> Dictionary:
	var t := current_transmission()
	if t.is_empty():
		return {}
	var rt=sim.campaign_runtime
	var age: int=(sim.tick-int(t.at))*1000/Battle.HZ
	if is_same(t,spoken):
		age=int(speech_elapsed*1000.0)
	var talking: bool=not rt.audio.has(t.audio) or age<roundi(rt.audio[t.audio].get_length()*1000)
	return rt.portraits.pose(t.unit,talking,age)

func draw_transmission(rt: Battle.CampaignRuntime,top: int) -> int:
	var t := current_transmission()
	if t.is_empty():
		return top
	var face := transmission_pose()
	var font := ThemeDB.fallback_font
	var name: String=t.speaker
	if name.is_empty():
		name=sim.types[t.unit].name if sim.types.has(t.unit) else "Transmission"
	var text: String=t.text
	var show_picture: bool=not face.is_empty() or (native!=null and sim.types.has(t.unit))
	var left := 858 if show_picture else 729
	var width := 1250-left
	var size := 15
	while size>12 and font.get_multiline_string_size(text,HORIZONTAL_ALIGNMENT_LEFT,width,size).y>246:
		size-=1
	var height := maxi(136 if show_picture else 48,ceili(font.get_multiline_string_size(text,HORIZONTAL_ALIGNMENT_LEFT,width,size).y)+49)
	height=mini(height,310)
	box(715,top,549,height,Color(INK,0.96))
	box(715,top,3,height,CYAN)
	if show_picture:
		var portrait := Rect2(728,top+12,120,112)
		if not face.is_empty():
			rt.portraits.draw(self,face,portrait)
		else:
			native.draw(self,t.unit,"idle",sim.tick,12,portrait.get_center(),48,portrait)
		draw_rect(portrait.grow(1),EDGE,false,1)
	text_at(name,left,top+23,15,CYAN,width)
	draw_multiline_string(font,Vector2(left,top+46),text,HORIZONTAL_ALIGNMENT_LEFT,width,size,16,FG)
	return top+height+4

func draw_campaign(runtime: Battle.CampaignRuntime) -> void:
	var font := ThemeDB.fallback_font
	if runtime.state[runtime.TIMER_SET]:
		var seconds := (runtime.state[runtime.TIMER]+23)/24
		box(580,74,120,36,Color(INK,0.95))
		text_at("%02d:%02d"%[seconds/60,seconds%60],605,99,22,GOLD)
	for job in runtime.strikes:
		if job.until>=0:
			var point := pos_at(job.at)
			if FIELD.has_point(point):
				draw_circle(point,4,RED)
				draw_arc(point,scale_px*4,0,TAU,48,RED,2)
	if runtime.state[runtime.BOARD_OP]:
		var rows := runtime.leaderboard(sim)
		var y := 539-21*rows.size()
		box(14,y-28,282,38+21*rows.size(),Color(INK,0.95))
		var title := runtime.read_text(runtime.state[runtime.BOARD_TITLE])
		text_at(title if not title.is_empty() else "Standings",26,y-7,14,GOLD,258)
		for row in rows:
			var goal: int=runtime.state[runtime.BOARD_GOAL]
			var tally := str(row[1])+(" / "+str(goal) if goal else "")
			text_at("You" if row[0]==sim.player else "Player "+str(row[0]+1),26,y+14,14,CYAN if row[0]==sim.player else FG,124)
			text_at(tally,166,y+14,14,FG,120)
			y+=21
	var top := draw_transmission(runtime,74)
	for entry in runtime.notices:
		var h := mini(136,ceili(font.get_multiline_string_size(entry.text,HORIZONTAL_ALIGNMENT_LEFT,448,15).y)+20)
		if top+h>FIELD.end.y:
			break
		box(790,top,474,h,Color(INK,0.95))
		box(790,top,3,h,CYAN)
		draw_multiline_string(font,Vector2(804,top+22),entry.text,HORIZONTAL_ALIGNMENT_LEFT,446,15,6,FG)
		top+=h+4

func draw_mission() -> void:
	var m: Battle.Mission=sim.mission
	if not m.objectives.is_empty():
		var done := 0
		for obj in m.objectives.values():
			done+=int(obj.complete)
		button(Rect2(14,74,182,28),"Objectives   %d/%d     O"%[done,m.objectives.size()],"objectives",-1,show_objectives)
		if show_objectives:
			var y := 102
			for slot in range(1,5):
				if not m.objectives.has(slot):
					continue
				var obj: Dictionary=m.objectives[slot]
				var color := CYAN if obj.complete else GOLD
				var font := ThemeDB.fallback_font
				var h := ceili(font.get_multiline_string_size(obj.text,HORIZONTAL_ALIGNMENT_LEFT,324,14).y)+14
				box(14,y,370,h,Color(INK,0.94))
				box(14,y,3,h,color)
				text_at("✓" if obj.complete else str(slot),25,y+19,14,color,24)
				draw_multiline_string(font,Vector2(50,y+19),obj.text,HORIZONTAL_ALIGNMENT_LEFT,324,14,-1,CYAN if obj.complete else FG)
				y+=h+2
	var top := draw_transmission(sim.campaign_runtime,74) if sim.campaign_runtime!=null else 74
	for entry in m.notices:
		var font := ThemeDB.fallback_font
		var h := ceili(font.get_multiline_string_size(entry.text,HORIZONTAL_ALIGNMENT_LEFT,448,15).y)+16
		box(790,top,474,h,Color(INK,0.94))
		box(1261,top,3,h,CYAN)
		draw_multiline_string(font,Vector2(802,top+21),entry.text,HORIZONTAL_ALIGNMENT_LEFT,448,15,-1,FG)
		top+=h+4

func draw_terrain() -> void:
	var region := Rect2i(offset,view_size()).intersection(Rect2i(0,0,sim.width,sim.height))
	for y in range(region.position.y,region.end.y):
		for x in range(region.position.x,region.end.x):
			var i: int=y*sim.width+x
			var p := FIELD.position+Vector2(Vector2i(x,y)-offset)*scale_px
			var r := Rect2(p,Vector2.ONE*scale_px)
			var id: int=sim.tiles[i]
			if not sim.seen[i]:
				draw_rect(r,Color("101f2b") if (x+y)%2 else Color("10202c"))
				continue
			var src: Rect2=art.tile(id) if art!=null else Rect2()
			if src.has_area():
				draw_texture_rect_region(art.terrain,r,src)
			else:
				var shade := float((x*17+y*37+x*y*3)%17)/245.0
				var col: Color=TERRAIN[id] if id>=0 and id<5 else TERRAIN[0]
				draw_rect(r,col.darkened(shade))
				if id==1 or id==3:
					for n in 3:
						var q := p+Vector2(0.12,n*0.3+0.16)*scale_px
						draw_line(q,q+Vector2(scale_px*0.75,0),Color(FG,0.13),2)
				elif (x*7+y*13)%5==0:
					draw_line(p+Vector2(5,11),p+Vector2(8,6),Color(FG,0.14),1.5)
			if not sim.vision[i]:
				draw_rect(r,Color(INK,0.65))

func on_effect(id: int,state: String,at: int,direction: Vector2i) -> void:
	var c := sprites.get_clip(id,state)
	if state=="death" and c.is_empty() and native!=null and native.supports(id,state):
		if effects.size()>=512:
			effects.pop_front()
		effects.append({"native":id,"at":at,"direction":direction,"start":sim.tick,"end":sim.tick+native.duration(id,state)})
		return
	if c.is_empty() and (not sim.abilities.has(id) or state not in ["cast","impact"]):
		return
	if effects.size()>=512:
		effects.pop_front()
	effects.append({"clip":c,"at":at,"direction":direction,"start":sim.tick,"end":sim.tick+(Sprites.duration(c) if not c.is_empty() else 9)})

func play_weapon(id: int,at: Vector2i) -> void:
	var location: int=sim.cell(at/Battle.Combat.TILE)
	if location<0 or not sim.vision[location] or not FIELD.has_point(pos_at(location)):
		return
	var available: AudioStreamPlayer
	for voice in voices:
		if not voice.playing:
			available=voice
			break
	if available==null:
		if voices.size()>=12:
			return
		available=AudioStreamPlayer.new()
		add_child(available)
		voices.append(available)
	available.volume_db=-10.0
	available.stream=native.sounds[id]
	available.play()

func draw_round(artwork: Dictionary,state: String,age: int,heading: int,at: Vector2i) -> void:
	var cell: int=sim.cell(at/Battle.Combat.TILE)
	if cell<0 or not sim.vision[cell]:
		return
	var p := FIELD.position+(Vector2(at)/Battle.Combat.TILE-Vector2(offset))*scale_px
	if FIELD.grow(128).has_point(p):
		native.draw_projectile(self,artwork,state,age,heading,p,scale_px,FIELD)

func draw_effects() -> void:
	if sim.combat!=null:
		for shot in sim.combat.shots:
			var v: PackedInt32Array=shot.values
			if v[Battle.Combat.PHASE]==Battle.Combat.TRAVEL and not shot.art.is_empty():
				draw_round(shot.art,"idle",v[Battle.Combat.TICKS],shot.heading,Vector2i(v[Battle.Combat.X],v[Battle.Combat.Y]))
		for fx in sim.combat.impacts:
			if sim.tick<fx.end:
				draw_round(fx.art,fx.state,sim.tick-fx.start,fx.heading,fx.at)
	for i in range(effects.size()-1,-1,-1):
		var fx: Dictionary=effects[i]
		if sim.tick>=fx.end:
			effects.remove_at(i)
		elif fx.has("native"):
			if sim.vision[fx.at]:
				native.draw(self,fx.native,"death",sim.tick-fx.start,native.direction(fx.direction),rect_at(fx.native,fx.at).get_center(),scale_px,FIELD)
		elif sim.vision[fx.at] and fx.clip.is_empty():
			var t: float=(sim.tick-fx.start)/9.0
			draw_arc(pos_at(fx.at),scale_px*(0.35+t),0,TAU,40,Color(CYAN,1-t),2)
		elif sim.vision[fx.at]:
			sprites.draw(self,fx.clip,pos_at(fx.at),scale_px,sim.tick-fx.start,fx.direction,Color.WHITE,false,FIELD)

func draw_pc_effects() -> void:
	for area in sim.powers.clouds+sim.powers.pulses:
		if not sim.vision[area.at] and area.get("team",-1)!=sim.player:
			continue
		var shade := Color.hex((int(sim.Powers.COLORS.get(area.kind,0xffcd62))<<8)|255)
		var size: float=area.get("radius",sim.Powers.RADIUS.get(area.kind,0.6))*scale_px
		var pos := pos_at(area.at)
		draw_circle(pos,size,Color(shade,0.14))
		draw_arc(pos,size,0,TAU,64,Color(shade,0.8),2)
	for job in sim.powers.launches:
		if job.team==sim.player or sim.vision[job.at]:
			draw_circle(pos_at(job.at),3+sin(sim.tick*0.35),RED)
	if mode!="power" or cast_source!=lead():
		return
	var reach: int=sim.Powers.reach(sim.actors[cast_source],cast_id)
	if reach:
		draw_arc(pos_at(sim.actors[cast_source].cell),reach*scale_px,0,TAU,128,Color(CYAN,0.7),2)
	var at := cell_at(cursor)
	if at<0:
		return
	var target: int=-1 if cast_id in sim.Powers.POINT else sim.powers.target_at(sim,sim.actors[cast_source],cast_id,at,aim_at(cursor))
	var ok: bool=target>=0 or cast_id in sim.Powers.POINT
	var p := pos_at(at) if target<0 else screen_at(Battle.Motion.position(sim,sim.actors[target]))
	var radius: float=sim.Powers.RADIUS.get(cast_id,0.55)*scale_px
	draw_circle(p,radius,Color(CYAN if ok else RED,0.16))
	draw_arc(p,radius,0,TAU,64,CYAN if ok else RED,2)

func draw_spells() -> void:
	if sim.powers!=null:
		draw_pc_effects()
	for job in sim.pending_casts:
		if job.arrived or job.impact<=job.start or (job.target>=0 and not sim.live(job.target)):
			continue
		var at: int=job.at
		if sim.live(job.target) and sim.visible(sim.actors[job.target]):
			at=sim.actors[job.target].cell
		var elapsed: int=sim.tick-job.start
		var progress: float=(elapsed+clock*Battle.HZ)/(job.impact-job.start)
		var p := pos_at(job.origin).lerp(pos_at(at),progress)
		var tile_id := cell_at(p)
		if tile_id<0 or not sim.vision[tile_id]:
			continue
		var facing: Vector2i=sim.point(at)-sim.point(job.origin)
		if not sprites.draw(self,sprites.get_clip(job.id,"projectile"),p,scale_px,elapsed,facing,Color.WHITE,false,FIELD):
			draw_line(p-Vector2(facing).normalized()*scale_px*0.6,p,CYAN,3)
			draw_circle(p,5,GOLD)
	if mode!="cast" or cast_source!=lead():
		return
	var caster: Dictionary=sim.actors[cast_source]
	var spell: Dictionary=sim.abilities[cast_id]
	draw_arc(pos_at(caster.cell),spell.reach*scale_px,0,TAU,128,Color(CYAN,0.7),2)
	var at := cell_at(cursor)
	if at>=0:
		var color := CYAN if sim.aim_error(caster,spell,at,aim_at(cursor))=="" else RED
		var radius := 0
		for step in spell.steps:
			if step.who>=2:
				radius=maxi(radius,step.radius)
		var target: int=sim.spell_target(caster,spell,at,aim_at(cursor))
		var p := pos_at(at) if target<0 else screen_at(Battle.Motion.position(sim,sim.actors[target]))
		if radius:
			draw_circle(p,radius*scale_px,Color(color,0.16))
			draw_arc(p,radius*scale_px,0,TAU,64,color,2)
		draw_rect(Rect2(pos_at(at)-Vector2.ONE*scale_px/2,Vector2.ONE*scale_px),color,false,2)

func actor_clip(a: Dictionary) -> Dictionary:
	var states: Dictionary=sprites.bindings.get(a.type,{})
	if states.is_empty():
		return {}
	if a.left and states.has("construct"):
		return states.construct
	if a.move>0 and (a.prev!=a.cell or (sim.Motion.positioned(a) and sim.tick<a.travel_end)) and states.has("move"):
		return states.move
	if states.has("attack") and sim.tick-a.fired<Sprites.duration(states.attack):
		return states.attack
	if states.has("active") and (not a.research.is_empty() or not a.queue.is_empty()):
		return states.active
	return states.get("idle",{})

func clip_time(a: Dictionary,clip: Dictionary) -> int:
	if clip.is_empty():
		states_started.erase(a.id)
		return 0
	var state: Dictionary=states_started.get(a.id,{})
	if state.get("clip")!=clip:
		state={"clip":clip,"tick":sim.tick}
		states_started[a.id]=state
	if clip.state=="attack":
		return sim.tick-a.fired
	if clip.state=="construct":
		# Show build progress once, even while the builder is interrupted.
		var duration := Sprites.duration(clip)
		return clampi((a.data.time-a.left)*duration/maxi(1,a.data.time),0,duration-1)
	return sim.tick-state.tick

func draw_actor(a: Dictionary) -> void:
	var bounds := rect_at(a.type,a.cell)
	var c := bounds.get_center()
	if sim.Motion.positioned(a):
		var fraction := clampf(clock*Battle.HZ,0,1) if not paused and a.kin.tick==sim.tick else 1.0
		var precise := Vector2(a.kin.prev).lerp(Vector2(a.kin.pos),fraction)/float(sim.Motion.TILE)
		c=FIELD.position+(precise-Vector2(offset))*scale_px
	elif a.move>0 and a.travel>0 and a.prev!=a.cell:
		c+=Vector2(sim.point(a.prev)-sim.point(a.cell))*scale_px*clampf((a.move-clock*Battle.HZ)/a.travel,0,1)
	if not FIELD.grow(110).has_point(c):
		return
	var color := BLUE if a.team==sim.player else CYAN if sim.allied(sim.player,a.team) else RED if sim.enemy(sim.player,a.team) else GOLD
	var s := float(scale_px)
	var id: int=36 if a.type==35 and not a.queue.is_empty() else a.type
	var selected: bool=a.id in sim.selected or (lead()<0 and a.id==focus)
	if a.data.flying and (native==null or not native.has(id) or sprites.bindings.has(id)):
		draw_circle(c+Vector2(2,9),s*0.34,Color(INK,0.42))
	if not a.resource:
		var ring := maxf(s*0.43,bounds.size.x*0.48)
		if sim.motion!=null and Battle.Motion.Crowd.mobile(a.data):
			var body := Battle.Motion.Crowd.bounds(a.data,Vector2i.ZERO)
			ring=maxf(4.0,body.size.x*s*0.47/Battle.Motion.TILE)
		draw_arc(c,ring,0,TAU,32,CYAN if selected else color,3 if selected else 1.5)
	var clip := actor_clip(a)
	var age := clip_time(a,clip)
	var shade := Color(1,1,1,0.65) if a.left and clip.get("state")!="construct" else Color.WHITE
	var drawn := sprites.draw(self,clip,c,s,age,a.facing,shade,false,FIELD)
	if drawn:
		# A visible owner marker survives fully opaque, oversized sprites.
		draw_circle(c+Vector2(0,s*0.44),3.5,INK)
		draw_circle(c+Vector2(0,s*0.44),2.5,color)
	elif native!=null and native.has(id):
		var pose := native.actor_pose(a,sim.tick)
		var tint := Color(1,1,1,0.65) if a.left and not native.supports(id,pose.state) else Color.WHITE
		native.draw(self,id,pose.state,pose.tick,pose.heading,c,s,FIELD,tint,pose.aim)
	elif art!=null and art.frames.has(id):
		var src: Rect2=art.frames[id]
		var size := src.size*s/float(art.tile_pixels)
		var tint := Color(1,1,1,0.6) if a.left else Color.WHITE
		draw_texture_rect_region(art.units,Rect2((c-size/2).round(),size),src,tint)
	elif a.resource:
		if a.type==188:
			for i in 3:
				draw_circle(c+Vector2(i-1,(i%2)*0.5)*s*0.74,s*0.55,Color("214641"))
				draw_circle(c+Vector2(i-1,(i%2)*0.5)*s*0.74,s*0.32,CYAN)
		else:
			for i in 3:
				var tip := c+Vector2(i-1,(i%2)*0.35)*s*0.38
				draw_colored_polygon([tip+Vector2(0,-0.52)*s,tip+Vector2(0.25,0.23)*s,tip+Vector2(-0.25,0.33)*s],deposit_color(a.type).lightened(i*0.16))
	elif a.data.building:
		draw_rect(bounds.grow(-3),INK)
		draw_rect(bounds.grow(-6),color.darkened(0.58))
		draw_rect(bounds.grow(-5),color,false,2)
		for x in [-1,1]:
			for y in [-1,1]:
				draw_circle(c+Vector2(x,y)*bounds.size*0.32,s*0.12,color)
		if bounds.size.x>45:
			text_at(a.data.name,c.x-bounds.size.x/2+9,c.y+4,12,FG,int(bounds.size.x)-16)
		else:
			draw_circle(c,s*0.2,FG)
	else:
		draw_circle(c,s*0.38,INK)
		if a.data.flying:
			draw_colored_polygon([c+Vector2(0,-0.49)*s,c+Vector2(0.44,0.36)*s,c+Vector2(0,0.15)*s,c+Vector2(-0.44,0.36)*s],color)
		elif a.data.worker:
			draw_rect(Rect2(c-Vector2.ONE*s*0.25,Vector2.ONE*s*0.5),color)
			draw_line(c+Vector2(-0.32,0.12)*s,c+Vector2(0.32,0.12)*s,INK,3)
		else:
			draw_circle(c,s*0.29,color)
			draw_circle(c+Vector2(2,-1),s*0.15,INK)
	if not drawn and a.type>=Battle.Model.Catalog.FIRST and s>=22:
		draw_circle(c,8,INK)
		text_at(a.data.name.left(1).to_upper(),c.x-5,c.y+5,13,FG)
	if a.matrix>0 or a.aura or (a.illusion and a.team==sim.player):
		draw_arc(c,s*0.65,0,TAU,36,GOLD if a.matrix>0 else CYAN,2)
	if sim.Powers.blocked(a):
		draw_circle(c,s*0.55,Color(CYAN if a.status.has("stasis") else RED,0.35))
	elif not a.status.is_empty() and not a.matrix:
		draw_circle(c+Vector2(-9,-9),4,RED)
	if not a.buffs.is_empty():
		var drawn_buffs := {}
		for buff in a.buffs.values():
			if drawn_buffs.has(buff.id):
				continue
			drawn_buffs[buff.id]=true
			if not sprites.draw(self,sprites.get_clip(buff.id,"buff"),c,s,sim.tick,a.facing,Color.WHITE,false,FIELD):
				draw_arc(c,s*0.58,0,TAU,32,RED if buff.op in [7,8] else GOLD,2)
	if a.cargo:
		draw_circle(c+Vector2(9,-9),4,deposit_color(a.cargo_id))
	if a.flash>0 and a.aim>=0 and not sprites.bindings.has(a.weapon_fx):
		draw_line(c,pos_at(a.aim),GOLD,2)
	if selected or a.left or (not a.resource and a.hp<a.data.hp*256):
		var x := c.x-s*0.46
		var y := c.y-bounds.size.y/2-5
		box(x-1,y-1,s*0.92+2,6,INK)
		box(x,y,s*0.92*minf(1.0,float(a.hp)/(a.data.hp*256)),3,CYAN if a.team==sim.player else color)
		if a.shield>0:
			box(x,y-4,s*0.92*a.shield/maxi(1,a.data.shield*256),3,BLUE)
		if selected and a.data.get("energy_max",0)>0:
			box(x,y-8,s*0.92*a.energy/a.data.energy_max,3,GOLD)
		if a.rally>=0:
			draw_line(c,pos_at(a.rally),Color(GOLD,0.7),1.5)
			draw_circle(pos_at(a.rally),4,GOLD)

func deposit_color(id: int) -> Color:
	if sim.deposits.has(id):
		return Color(Battle.Harvest.COLORS[sim.deposits[id].tint])
	return CYAN if id==1 else BLUE

func cost_line(team: int,id: int,base: String) -> String:
	var due: Dictionary=sim.extra_price(team,id)
	var line := base
	for rid in due:
		line+="  %d %s"%[due[rid],sim.deposits[rid].name]
	return line

func draw_head() -> void:
	box(0,0,1280,60,PANEL)
	box(0,59,1280,1,EDGE)
	if not game_title.is_empty():
		text_at(game_title.left(3).to_upper(),16,39,21,CYAN,61)
	else:
		text_at("64X" if standalone else "F5",20,39,23,CYAN)
	if not sim.deposits.is_empty():
		var i := 0
		for rid in sim.deposits:
			var x := 72+(i%2)*123
			var y := 22+(i/2)*23
			var tag: String=sim.deposits[rid].name
			draw_circle(Vector2(x,y-4),4,deposit_color(rid))
			text_at(tag,x+8,y,12,deposit_color(rid),64)
			text_at(str(sim.balance(sim.player,rid)),x+73,y,12,FG,46)
			i+=1
	elif sim.profiles.has(sim.player):
		text_at(sim.profiles[sim.player].name,82,26,17,CYAN,230)
		text_at(sim.label,82,46,13,SUB,230)
	else:
		text_at(sim.label,82,36,18,FG,236)
	var p: int=sim.player
	var sec: int=sim.tick/Battle.HZ
	for item in [[320,"MINERALS",sim.credits[p],BLUE],[450,"VESPENE",sim.gas[p],CYAN],
		[570,"SUPPLY","%s / %s"%[str(sim.used[p]/2)+(".5" if sim.used[p]%2 else ""),str(sim.capacity[p]/2)],GOLD],
		[707,"ELAPSED","%02d:%02d"%[sec/60,sec%60],FG]]:
		text_at(item[1],item[0],21,11,SUB)
		text_at(str(item[2]),item[0],45,19,item[3],136)
	button(Rect2(818,12,69,36),str(speed)+"×","speed")
	button(Rect2(895,12,106,36),"Resume" if paused else "Pause","pause")
	button(Rect2(1009,12,100,36),"Restart","restart")
	button(Rect2(1117,12,143,36),"Main menu" if standalone else "End test   F5","leave",-1,true)

func draw_minimap() -> void:
	draw_rect(MINI,INK)
	var r := mini_rect()
	draw_rect(r,Color("253948"))
	for a in sim.actors:
		if not sim.visible(a):
			continue
		var col := CYAN if a.team==sim.player else deposit_color(a.type) if a.resource else RED if sim.enemy(sim.player,a.team) else GOLD
		var size := 4 if a.data.building else 2
		draw_rect(Rect2(mini_pos(a.cell)-Vector2.ONE*size*0.5,Vector2.ONE*size),col)
	var ratio := r.size/Vector2(sim.width,sim.height)
	var bounds := Rect2(r.position+Vector2(offset)*ratio,Vector2(view_size())*ratio)
	draw_rect(bounds.intersection(r),FG,false,1.5)
	if sim.tick-sim.ping_tick<48 and sim.last_ping>=0:
		draw_arc(mini_pos(sim.last_ping),10,0,TAU,24,GOLD,2)

func draw_panel() -> void:
	box(0,562,1280,198,PANEL)
	box(0,562,1280,2,EDGE)
	draw_minimap()
	var title := "Select a unit"
	var details := "Drag a box or double-click a unit."
	var line := "Right-click to move, attack or harvest."
	var id := lead()
	if id<0 and sim.live(focus) and sim.visible(sim.actors[focus]):
		id=focus
	if id>=0:
		var a: Dictionary=sim.actors[id]
		title=a.data.name if sim.selected.size()<2 else "%d units selected"%sim.selected.size()
		details="%d / %d HP   ·   Armor %d"%[ceili(a.hp/256.0),a.data.hp,sim.armor_of(a)]
		if a.data.shield:
			details+="   ·   %d shields"%ceili(a.shield/256.0)
		line="Unpowered" if a.disabled else str(a.order).capitalize()
		if a.data.get("room",0)>0:
			line="Cargo   %d / %d    ·    Right-click to board"%[a.occupied,a.data.room]
			if not sim.Cargo.enabled(sim,a):
				line="Transport upgrade required"
		if a.resource or sim.gas_site(a.team,a.type):
			line="%d remaining"%a.stock
		if a.left:
			var target: Dictionary=sim.types[a.morph] if a.morph>=0 else a.data
			line="%s    %d%%"%[target.name,100-a.left*100/target.time]
		elif not a.research.is_empty():
			var job: Dictionary=a.research
			line="Research   %s %d   ·   %d%%"%[sim.upgrades[job.id].name,job.level,100-job.left*100/job.time]
		elif not a.queue.is_empty():
			var q: Dictionary=a.queue[0]
			line="%s    %d%%    ·    %d queued"%[sim.types[q.kind].name,100-q.left*100/sim.types[q.kind].time,a.queue.size()]
		elif a.data.building and not sim.trainable(a).is_empty() and not a.disabled:
			line="Right-click a rally point."
		if a.resource:
			details="Resource deposit"
			if sim.deposits.has(a.type):
				var rule: Dictionary=sim.gathering(sim.player,a.type)
				details="%d per trip    ·    %.2f s gathering"%[rule.load,rule.ticks/24.0]
		elif not a.left and a.research.is_empty() and a.queue.is_empty() and a.data.has("id") and not a.disabled:
			for key in ["ground","air"]:
				var gun: Dictionary=a.data[key]
				if not gun.is_empty():
					line+="   ·   %s %d×%d"%[key.capitalize(),sim.damage_of(a,gun),gun.hits]
	text_at(title,239,602,20,FG,350)
	text_at(details,239,628,14,SUB,360)
	text_at(line,239,654,15,CYAN,367)
	button(Rect2(239,668,110,32),"Master   B","master",-1,master)
	button(Rect2(357,668,110,32),"Base","home")
	button(Rect2(475,668,110,32),"Cancel   C","cancel")
	var top := "A  Attack    M  Move    H  Hold    S  Stop"
	var bottom := "Shift  Waypoints     Ctrl + 1–4  Groups"
	if id>=0:
		var unit: Dictionary=sim.actors[id]
		if unit.type<228 and unit.data.has("energy_max"):
			top="Energy  %d / %d"%[unit.energy,unit.data.energy_max]
		elif unit.data.has("slots"):
			top="Energy  %d / %d    ·    +%d / s    ·    Z   X   V"%[unit.energy,unit.data.energy_max,unit.data.regen_energy]
		if sim.powers!=null and sim.Powers.capacity(sim,unit):
			top="Ammunition  %d / %d"%[sim.Powers.stock(unit),sim.Powers.capacity(sim,unit)]
		if not unit.status.is_empty():
			var effects := PackedStringArray()
			for key in unit.status:
				var remain: int=unit.status[key]-sim.tick
				effects.append(str(key).capitalize()+(" %.1fs"%(remain/float(Battle.HZ)) if remain>0 else ""))
			bottom="   ·   ".join(effects)
		elif unit.illusion and unit.team==sim.player:
			bottom="Hallucination"
		elif unit.detached:
			bottom="Detached add-on"
		elif not unit.buffs.is_empty():
			var active_buffs := []
			for b in unit.buffs.values():
				active_buffs.append("%s %d  %.1fs"%[Skills.EFFECTS[b.op],b.amount,(b.end-sim.tick)/float(Battle.HZ)])
			bottom="   ·   ".join(active_buffs)
	text_at(top,239,725,13,GOLD if top.begins_with("Energy") else SUB,370)
	text_at(bottom,239,745,13,SUB,370)
	if inspected!=lead():
		inspected=lead()
		page=0
	var list := actions()
	var pages := maxi(1,ceili(list.size()/12.0))
	page=clampi(page,0,pages-1)
	for i in mini(12,list.size()-page*12):
		var item: Array=list[i+page*12]
		button(Rect2(614+(i%4)*162,579+(i/4)*50,154,45),item[0],item[1],item[2],item[1]==mode and (mode not in ["cast","power"] or item[2]==cast_id),item[3])
	if pages>1:
		button(Rect2(1100,731,154,24),"More   %d / %d"%[page+1,pages],"next",(page+1)%pages)
	var info: String=sim.note
	if mode!="":
		info="Choose a site for "+sim.types[build_kind].name if mode=="build" else "Choose a destination for "+mode
	if mode=="power":
		var aim := "location" if cast_id in sim.Powers.POINT else "unit"
		info="%s   ·   Choose a %s   ·   Esc or right-click to cancel"%[sim.Powers.title(sim,cast_id),aim]
	if mode=="cast":
		var spell: Dictionary=sim.abilities[cast_id]
		info="%s   ·   %s, %s   ·   Range %d   ·   Esc or right-click to cancel"%[spell.name,Skills.AIMS[spell.aim],Skills.LAYERS[spell.layer],spell.reach]
	if mode=="" and not sim.deposits.is_empty():
		for b in buttons:
			if b[0].has_point(cursor) and b[1] in ["train","build","research"]:
				var due: Dictionary=sim.extra_price(sim.player,b[2])
				if not due.is_empty():
					var parts := PackedStringArray()
					for rid in due:
						parts.append("%s %d / %d"%[sim.deposits[rid].name,sim.balance(sim.player,rid),due[rid]])
					info="Held / cost    ·    "+"    ·    ".join(parts)
	if mode=="":
		for b in buttons:
			if b[1]=="research" and b[0].has_point(cursor) and sim.upgrades[b[2]].has("pc"):
				var u: Dictionary=sim.upgrades[b[2]]
				var quote: Dictionary=sim.research_quote(sim.player,u.id)
				info="%s   ·   %d M   %d G   ·   %d s"%[u.name,quote.cost,quote.gas,ceili(quote.time/24.0)]
				if not sim.Book.effect_available(u.pc):
					info+="   ·   Research only"
	if expires>Time.get_ticks_msec():
		info=message
	text_at(info,614,747,13,GOLD if mode!="" or expires>Time.get_ticks_msec() else SUB,472 if pages>1 else 644)

func actions() -> Array:
	var options := []
	var unique := {}
	var producers := {}
	var id := lead()
	if id>=0 and not master and (not sim.actors[id].data.building or sim.actors[id].lifted) and sim.actors[id].type!=35:
		options=[["Move   M","move",-1,""],["Attack   A","attack",-1,""],["Hold   H","hold",-1,""],["Stop   S","stop",-1,""]]
	if id>=0 and not master and sim.actors[id].team==sim.player:
		var caster: Dictionary=sim.actors[id]
		if caster.detached or sim.Powers.blocked(caster):
			return []
		sim.Book.actions(sim,caster,options)
		if sim.powers!=null and caster.data.speed and not caster.data.building and not sim.profiles.has(caster.team):
			options.append(["Patrol   P","patrol",-1,""])
		if not caster.passengers.is_empty():
			options.append(["Unload   U","unload",-1,"Disembark on nearby open ground"])
		var slots: Array=caster.data.get("slots",[])
		for i in slots.size():
			var skill: int=slots[i]
			if skill<0:
				continue
			var spell: Dictionary=sim.abilities[skill]
			var wait: int=sim.remaining(caster,skill)
			var hint := "%d energy   ·   %s"%[spell.energy,Skills.AIMS[spell.aim]]
			if caster.left or caster.disabled:
				hint="Unavailable"
			elif spell.unlock>=0 and sim.level(caster.team,spell.unlock)==0:
				hint="Needs "+sim.upgrades[spell.unlock].name
			elif wait:
				hint="Ready in %.1f s"%(ceilf(wait*10.0/Battle.HZ)/10.0)
			elif caster.energy<spell.energy:
				hint="Need %d energy"%spell.energy
			options.append([Skills.KEYS[i]+"   "+spell.name,"cast",skill,hint])
	for a in sim.actors if master else ([sim.actors[id]] if id>=0 else []):
		if a.team!=sim.player or a.hp<=0 or a.left or a.disabled or a.lifted or a.detached or a.illusion or sim.Powers.blocked(a):
			continue
		if producers.has(a.type):
			continue
		producers[a.type]=true
		for tech in sim.research_menu(a):
			var u: Dictionary=sim.upgrades[tech]
			if sim.level(a.team,tech)>=u.levels:
				continue
			var q: Dictionary=sim.research_quote(a.team,tech)
			var price := "%d M"%q.cost
			if q.gas:
				price+="  %d G"%q.gas
			var hint := "Research   "+price+"   %d s"%ceili(q.time/24.0)
			if not sim.extra_price(a.team,tech).is_empty():
				hint=cost_line(a.team,tech,price)
			if q.get("requires",-1)>=0 and not sim.owns(a.team,q.requires):
				hint="Needs "+sim.types[q.requires].name
			elif u.after>=0 and sim.level(a.team,u.after)<sim.upgrades[u.after].levels:
				hint="Finish "+sim.upgrades[u.after].name
			elif u.requires>=0 and not sim.owns(a.team,sim.faction_site(a.team,u.requires)):
				hint="Needs "+sim.types[sim.faction_site(a.team,u.requires)].name
			var title: String=u.name
			if u.has("pc"):
				title=title.trim_prefix("Terran ").trim_prefix("Protoss ").trim_prefix("Zerg ")
				if not sim.Book.effect_available(u.pc):
					hint="Effect unavailable"
				elif q.get("requires",-1)<0 or sim.owns(a.team,q.requires):
					hint="%s   %d s"%[price,ceili(q.time/24.0)]
			if not u.has("pc") or u.pc<=15:
				title+=" "+str(q.level)
			options.append([title,"research",tech,hint])
		var sets := {"train":sim.trainable(a),"build":sim.buildable(a)}
		if not master and not sim.sandbox and not sim.profiles.has(a.team):
			sets.convert=Rules.MORPH.get(a.type,[])+Rules.ADDON.get(a.type,[])
			if a.type==38 and sim.level(a.team,sim.Book.FIRST+sim.Book.TECH+32):
				sets.convert.append(103)
		for op in sets:
			for kind in sets[op]:
				if not sim.types.has(kind) or unique.has(kind):
					continue
				unique[kind]=true
				var t: Dictionary=sim.types[kind]
				var hint := "%d M"%t.cost
				if t.gas:
					hint+="   %d G"%t.gas
				if sim.extra_price(a.team,kind).is_empty():
					hint+="   ·   "+str(ceili(t.time/24.0))+" s"
				else:
					hint=cost_line(a.team,kind,hint)
				var unlock: int=sim.required_tech(a.team,kind)
				if unlock>=0 and sim.level(a.team,unlock)<sim.upgrades_required(a.team,unlock):
					hint="Needs "+sim.upgrades[unlock].name
				elif t.get("requires",-1)>=0 and kind!=sim.profiles.get(a.team,{}).get("worker",-1):
					var need: int=sim.faction_site(a.team,t.requires)
					if not sim.owns(a.team,need):
						hint="Needs "+sim.types[need].name
				options.append([t.name,op,kind,hint])
	if options.is_empty():
		options.append(["Master build   B","master",-1,"All producers"])
	return options
