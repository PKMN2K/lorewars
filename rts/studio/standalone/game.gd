# SPDX-License-Identifier: MIT
# Entry point for a self-contained project game. Only bundled maps can be selected.
extends Control

signal closed
var preview_maps := []
var progress := {}
var save_path := ""
var verifying := false
var briefing: ConfirmationDialog
var briefing_text: RichTextLabel
var reset: ConfirmationDialog
var outcome := ""
var checkpoint_blocked := false
const Campaign := preload("res://standalone/campaign.gd")
const Bundle := preload("res://standalone/bundle.gd")
const Battlefield := preload("res://runtime/battlefield.gd")
const Routes := preload("res://runtime/campaign_runtime.gd")
const Picker := preload("res://faction_picker.gd")
const Model := preload("res://model.gd")
const Sprites := preload("res://sprites.gd")
const INK := Color("0a151f")
const DARK := Color("10212e")
const PANEL := Color("192f3f")
const FG := Color("edf5fc")
const DIM := Color("adc4d6")
const BLUE := Color("7dcaff")
const RED := Color("ff866d")
const LAND := [Color("385849"),Color("214566"),Color("59636a"),Color("957148"),Color("456354"),Color("386661")]
const BOARD := Rect2(596,180,608,418)
var data := {}
var accent := Bundle.PALETTE[0]
var menu := Control.new()
var maps := ItemList.new()
var categories: OptionButton
var visible_maps := PackedInt32Array()
var lineup := ConfirmationDialog.new()
var picker := Picker.new()
var credits := AcceptDialog.new()
var cinema_button: Button
var theater: MenuButton
var scenes := []
var menu_music := Battlefield.Music.new()
var cinema: Battlefield.Cinematic
var opened_terran := false
var start: Button
var teams: Button
var selected := -1
var project := {}
var pc := {}
var pc_race := 1
var pc_picker: Button
var pc_overview: ImageTexture
var pc_meta := {}

var picks := []
var game
var issue := ""
var sprites := Sprites.new()
var clock := 0.0

func style(color: Color) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color=color
	box.set_corner_radius_all(5)
	box.set_content_margin_all(10)
	return box

func button(label: String,rect: Rect2,fn: Callable,primary:=false) -> Button:
	var b := Button.new()
	b.text=label
	b.position=rect.position
	b.size=rect.size
	b.mouse_default_cursor_shape=Control.CURSOR_POINTING_HAND
	b.add_theme_font_size_override("font_size",18 if primary else 15)
	for state in ["normal","hover","pressed"]:
		var base := accent if primary else PANEL
		var color := base.lightened(0.1) if state=="hover" else base.darkened(0.15) if state=="pressed" else base
		b.add_theme_stylebox_override(state,style(color))
		b.add_theme_color_override("font_"+("color" if state=="normal" else state+"_color"),INK if primary else FG)
	b.pressed.connect(fn)
	menu.add_child(b)
	return b

func _ready() -> void:
	if preview_maps.is_empty():
		data=Bundle.manifest()
	var verify := DisplayServer.get_name()=="headless" and "--verify-game" in OS.get_cmdline_user_args()
	verifying=verify
	if data.is_empty():
		issue="The game manifest is missing or damaged."
		if verify:
			push_error(issue)
			get_tree().quit(1)
		return
	if preview_maps.is_empty():
		get_window().title=data.title
		if get_tree().current_scene==self:
			get_tree().auto_accept_quit=false
	texture_filter=CanvasItem.TEXTURE_FILTER_NEAREST
	accent=Bundle.PALETTE[int(data.theme)]
	add_child(menu_music)
	add_child(menu)
	menu.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	button("Credits",Rect2(975,46,115,40),credits.popup_centered.bind(Vector2i(900,540)))
	button("Quit" if preview_maps.is_empty() else "Editor",Rect2(1102,46,110,40),exit_game)
	cinema_button=button("Watch cinematic",Rect2(800,46,162,40),watch_cinematic)
	cinema_button.hide()
	if data.format==4:
		setup_theater()
	start=button("Start match",Rect2(904,663,308,56),request_start,true)
	teams=button("Choose races",Rect2(68,555,222,44),show_teams)
	pc_picker=button("",Rect2(302,555,217,44),cycle_pc_race)
	pc_picker.hide()
	maps.position=Vector2(68,180)
	maps.size=Vector2(451,254)
	maps.add_theme_stylebox_override("panel",style(DARK))
	maps.add_theme_stylebox_override("selected",style(PANEL.lightened(0.09)))
	maps.add_theme_stylebox_override("selected_focus",style(PANEL.lightened(0.09)))
	maps.add_theme_color_override("font_selected_color",accent)
	maps.add_theme_font_size_override("font_size",18)
	maps.add_theme_constant_override("v_separation",12)
	maps.add_theme_constant_override("line_separation",8)
	if data.get("format")==4:
		categories=OptionButton.new()
		categories.position=Vector2(68,127)
		categories.size=Vector2(451,42)
		categories.add_theme_stylebox_override("normal",style(PANEL))
		categories.add_theme_color_override("font_color",accent)
		for label in ["StarCraft  •  Campaign","StarCraft  •  Multiplayer maps",
				"Brood War  •  Campaign","Brood War  •  Multiplayer maps"]:
			categories.add_item(label)
		menu.add_child(categories)
		categories.item_selected.connect(change_group)
	fill_maps(int(data.maps[0].group) if categories!=null else -1)
	maps.item_selected.connect(func(i): select_map(visible_maps[i]))
	maps.item_activated.connect(func(i): select_map(visible_maps[i]); request_start())
	menu.add_child(maps)
	lineup.title="Choose races"
	lineup.ok_button_text="Use lineup"
	lineup.add_child(picker)
	picker.custom_minimum_size.x=780
	lineup.confirmed.connect(func(): picks=picker.choices.duplicate(); update_pc_race(); queue_redraw())
	add_child(lineup)
	credits.title="Credits and licenses"
	var text := TextEdit.new()
	text.editable=false
	text.wrap_mode=TextEdit.LINE_WRAPPING_BOUNDARY
	text.text=data.title+"\n"+data.creator+"\n\nBuilt with LoreWars and the Godot Engine.\n"
	for leaf in Bundle.NOTICES:
		text.text+="\n"+leaf+"\n\n"+FileAccess.get_file_as_string("res://notices/"+leaf)+"\n"
	credits.add_child(text)
	add_child(credits)
	if data.has("campaign"):
		setup_campaign()
	elif categories!=null:
		select_group_start()
	else:
		select_map(0)
	if verify:
		call_deferred("verify_game")
	elif data.quick_start:
		start_match()

func fill_maps(group: int) -> void:
	maps.clear()
	visible_maps.clear()
	if categories!=null:
		categories.select(group)
	for i in data.maps.size():
		if group<0 or data.maps[i].group==group:
			visible_maps.append(i)
			maps.add_item("%02d     %s"%[visible_maps.size(),data.maps[i].name])

func change_group(group: int) -> void:
	fill_maps(group)
	select_group_start()

func select_group_start() -> void:
	if not visible_maps.is_empty():
		var disc: String=["SC","","BW",""][categories.selected]
		var first := Routes.first_mission(data.maps,disc)
		select_map(first if first in visible_maps else visible_maps[0])

func select_map(index: int) -> void:
	if index==selected or index<0 or index>=data.maps.size() or game!=null:
		return
	if not progress.is_empty() and not verifying and not progress.unlocked.has(str(index)):
		return
	if categories!=null and categories.selected!=data.maps[index].group:
		fill_maps(int(data.maps[index].group))
	selected=index
	cinema_button.hide()
	maps.select(visible_maps.find(index))
	maps.ensure_current_is_visible()
	project=Bundle.read_map(data,index) if preview_maps.is_empty() else preview_maps[index]
	pc={}
	pc_overview=null
	pc_meta={}
	pc_picker.hide()
	if project.has("pc_version"):
		pc=Bundle.PC.unpack(project)
		if pc.is_empty():
			project={}
		else:
			pc_race=pc.race
			if data.format!=4 and progress.is_empty() and (not pc.map.films.is_empty() or Bundle.PC.Movies.bundled(pc.map.member)):
				cinema_button.show()
				cinema_button.tooltip_text=Bundle.PC.Movies.route(pc.map.member).title
			var sim := Battlefield.Battle.new({},pc.map,pc.art,pc_race)
			var sides: PackedByteArray=pc.map.game_sections.get("SIDE",PackedByteArray())
			pc_meta={"player":sim.player,"side":Battlefield.Music.side_for(sim,pc.map,pc_race),"melee":sim.melee,"teams":sim.participants.size(),
				"briefing":sim.campaign_runtime!=null and sim.campaign_runtime.intro_ms>0,
				"mission":sim.mission!=null or (sim.campaign_runtime!=null and sim.campaign_runtime.scripted),"open":sim.melee and (sides.size()!=12 or sides[sim.player]>=3)}
			pc_overview=make_overview()
	play_menu_music()
	var doc := lineup_doc()
	picks=doc.get("assignments",[]).duplicate()
	sprites.load_book(doc)
	start.disabled=project.is_empty()
	teams.visible=not picks.is_empty() and data.allow_races
	update_pc_race()
	issue="The selected map could not be read." if project.is_empty() else ""
	if not progress.is_empty():
		start.text="Continue campaign" if selected==progress.current and not progress.complete else "Replay mission"
		if progress.unlocked.size()==1 and not progress.complete:
			start.text="Start mission"
	queue_redraw()

func lineup_doc() -> Dictionary:
	return project if pc.is_empty() else pc.map.objects

func update_pc_race() -> void:
	if pc.is_empty():
		return
	var custom: bool=not picks.is_empty() and picks[pc_meta.player]>=0
	pc_picker.visible=data.allow_races and pc_meta.open and not custom
	pc_picker.text=Bundle.PC.RACES[pc_race]+"   ›"
	pc_picker.tooltip_text="Change your race for this match"

func cycle_pc_race() -> void:
	pc_race=(pc_race+1)%3
	update_pc_race()
	queue_redraw()

func show_teams() -> void:
	if teams.visible and game==null:
		picker.setup(lineup_doc())
		for i in picks.size():
			var box: OptionButton=picker.boxes[i]
			for n in box.item_count:
				if box.get_item_metadata(n)==picks[i]:
					box.select(n)
					picker.choose(n,i)
					break
		lineup.popup_centered()

func setup_theater() -> void:
	# The catalog ships the complete film library. Respect the scene order
	# and show the shared Boot Camp / Wasteland opening only once.
	theater=MenuButton.new()
	theater.text="Cinematics"
	theater.position=Vector2(800,46)
	theater.size=Vector2(162,40)
	theater.flat=false
	theater.add_theme_font_size_override("font_size",18)
	theater.add_theme_color_override("font_color",accent)
	theater.add_theme_stylebox_override("normal",style(PANEL))
	menu.add_child(theater)
	var popup := theater.get_popup()
	var names := {}
	for entry in Bundle.PC.Movies.index().routes:
		var route := Bundle.PC.Movies.route(entry)
		if names.has(route.clips[-1]) or not Bundle.PC.Movies.bundled(entry):
			continue
		names[route.clips[-1]]=true
		if route.when=="opening":
			popup.add_separator(route.title)
		popup.add_item("Opening" if route.when=="opening" else route.title,scenes.size())
		scenes.append(entry)
	theater.visible=not scenes.is_empty()
	popup.id_pressed.connect(func(id: int):
		if id>=0 and id<scenes.size():
			play_cinematic(scenes[id],{}))

func watch_cinematic() -> void:
	if not pc.is_empty() and cinema_button.visible:
		play_cinematic(pc.map.member,pc.map.films)

func play_menu_music() -> void:
	if pc.is_empty() or game!=null or cinema!=null or verifying:
		menu_music.silence()
	else:
		menu_music.select(pc.map.member,pc.map.music,"menu")

func play_cinematic(entry: String,assets: Dictionary) -> void:
	if game!=null or cinema!=null:
		return
	menu_music.silence()
	menu.hide()
	cinema=Battlefield.Cinematic.new()
	add_child(cinema)
	cinema.finished.connect(func():
		cinema=null
		play_menu_music()
		menu.show()
		queue_redraw())
	if not cinema.play(entry,assets):
		issue="Could not play the selected cinematic."

func start_match() -> void:
	if project.is_empty() or game!=null or cinema!=null:
		return
	issue=""
	menu_music.silence()
	menu.hide()
	game=Battlefield.new()
	game.game_title=data.title
	if not progress.is_empty() and not verifying:
		game.campaign=true
		game.carry=progress.unlocked[str(selected)].duplicate(true)
		game.carry.units=data.campaign[selected].heroes
	add_child(game)
	game.departed.connect(return_to_menu)
	if pc.is_empty():
		game.open(project,null,null,1,true,picks)
	else:
		# Boot Camp and Wasteland share the opening. Do not repeat it
		# on the tutorial jump or the first transition to Wasteland.
		game.skip_opening=verifying or (opened_terran and pc.map.member=="SC-C0194")
		opened_terran=pc.map.member=="SC-C0409"
		game.open({},pc.map,pc.art,pc_race,true,picks)
	if progress.is_empty() and game.sim.campaign_runtime!=null:
		var target: int=game.sim.campaign_runtime.tutorial_target(data.maps,selected)
		if target>=0:
			game.tutorial_action=skip_tutorial.bind(game,target)
	if game.sim.start_error!="":
		issue=game.sim.start_error
		game.leave()
	queue_redraw()

func skip_tutorial(source: Battlefield,target: int) -> void:
	if source==null or game!=source or not source.intro.active:
		return
	source.leave()
	select_map(target)
	start_match()

func return_to_menu() -> void:
	var battle=game.sim
	game=null
	if not progress.is_empty() and not verifying:
		resolve(battle)
	elif progress.is_empty() and not verifying and battle.winner==battle.player and battle.campaign_runtime!=null:
		var route: int=battle.campaign_runtime.follow_up(data.maps,selected)
		if route>=0:
			select_map(route)
	play_menu_music()
	menu.show()
	queue_redraw()

func _unhandled_key_input(event: InputEvent) -> void:
	if game!=null or cinema!=null or (briefing!=null and (briefing.visible or reset.visible)) or credits.visible or lineup.visible or not event is InputEventKey or not event.pressed or event.echo:
		return
	if event.keycode in [KEY_ENTER,KEY_KP_ENTER]:
		request_start()
	elif event.keycode in [KEY_DOWN,KEY_UP]:
		var direction := 1 if event.keycode==KEY_DOWN else -1
		var index := visible_maps.find(selected)+direction
		while index>=0 and index<maps.item_count and maps.is_item_disabled(index):
			index+=direction
		if index>=0 and index<maps.item_count:
			select_map(visible_maps[index])

func _process(delta: float) -> void:
	if game==null and not sprites.bindings.is_empty():
		var previous := int(clock*24)
		clock+=delta
		if int(clock*24)!=previous:
			queue_redraw()

func draw_text(value: String,x: int,y: int,size: int,color: Color,width: int) -> void:
	var font := ThemeDB.fallback_font
	while size>13 and font.get_string_size(value,HORIZONTAL_ALIGNMENT_LEFT,-1,size).x>width:
		size-=1
	draw_string(font,Vector2(x,y),value,HORIZONTAL_ALIGNMENT_LEFT,width,size,color)

func faction(team: int) -> String:
	if picks.is_empty() or picks[team]<0:
		return "Map default"
	return Model.Catalog.find(lineup_doc().factions,picks[team]).name

# Shrink the source sheet once, then blit just four pixels per tile side.
# The menu never iterates a full battlefield on each animation frame.
func make_overview() -> ImageTexture:
	var sheet := Image.new()
	if sheet.load_png_from_buffer(Marshalls.base64_to_raw(pc.art.packet.terrain))!=OK:
		return null
	sheet.resize(sheet.get_width()/8,sheet.get_height()/8,Image.INTERPOLATE_BILINEAR)
	var field := Image.create_empty(pc.map.width*4,pc.map.height*4,false,sheet.get_format())
	for i in pc.map.tiles.size():
		var tile: Rect2=pc.art.tile(pc.map.tiles[i])
		if tile.has_area():
			field.blit_rect(sheet,Rect2i(Vector2i(tile.position/8),Vector2i(4,4)),Vector2i(i%pc.map.width,i/pc.map.width)*4)
	return ImageTexture.create_from_image(field)

func preview_pc() -> void:
	var m=pc.map
	var size := Vector2(m.width,m.height)*minf(BOARD.size.x/m.width,BOARD.size.y/m.height)
	var area := Rect2(BOARD.get_center()-size/2,size)
	draw_rect(BOARD.grow(8),DARK)
	if pc_overview!=null:
		draw_texture_rect(pc_overview,area,false)
	for u in m.units:
		if u[3]>=8 or (pc_meta.melee and u[2]!=214):
			continue
		var c := area.position+Vector2(u[0],u[1])*size/Vector2(m.width,m.height)/32
		if area.has_point(c):
			var radius := 6 if u[2]==214 else 2
			draw_circle(c,radius+1,INK)
			draw_circle(c,radius,BLUE if u[3]==pc_meta.player else RED)
	for row in m.objects.units:
		var c := area.position+(Vector2(row[2],row[3])+Vector2.ONE*0.5)*size/Vector2(m.width,m.height)
		draw_circle(c,3,BLUE if row[1]==pc_meta.player else RED)
	draw_rect(area.grow(1),Color(accent,0.6),false,1)

func preview() -> void:
	draw_rect(BOARD.grow(8),PANEL)
	for i in project.tiles.size():
		var p := BOARD.position+Vector2(i%32,i/32)*19
		var t: int=project.tiles[i]
		var tint: Color=LAND[t]
		if (i*13+i/32*17)%7<3:
			tint=tint.lightened(0.04)
		draw_rect(Rect2(p,Vector2(19,19)),tint)
		var c := p+Vector2(9.5,9.5)
		match t:
			1: draw_line(c-Vector2(4,1),c+Vector2(4,1),Color("487391"),1)
			2: draw_polyline(PackedVector2Array([c+Vector2(-5,3),c+Vector2(0,-4),c+Vector2(5,3)]),Color("849395"),2)
			3: draw_line(c-Vector2(1,8),c+Vector2(1,8),Color("bc9768"),2)
			4,5: draw_circle(c,4,BLUE if t==4 else Color("71e7a2"))
	for resource in Model.Catalog.Harvest.extra(project):
		for xy in resource.nodes:
			draw_circle(BOARD.position+(Vector2(xy[0],xy[1])+Vector2.ONE*0.5)*19,6,Color(Model.Catalog.Harvest.COLORS[resource.tint]))
	for row in project.units:
		var side: int=row[1]
		var color := BLUE if side==0 else RED
		var id: int=row[0]
		if id==0 and not picks.is_empty() and picks[side]>=0:
			id=Model.Catalog.find(project.factions,picks[side]).hq
		var c := BOARD.position+Vector2(row[2]+0.5,row[3]+0.5)*19
		var radius := 12 if row[0]==0 else 7
		draw_circle(c,radius+2,INK)
		draw_circle(c,radius,color)
		if row[0]==0:
			draw_arc(c,17,0,TAU,36,color,2)
		if not sprites.draw(self,sprites.get_clip(id,"idle"),c,20,int(clock*24),Vector2i.RIGHT,Color.WHITE,true,BOARD):
			draw_circle(c,radius-4,DARK)
	draw_rect(BOARD.grow(1),Color(accent,0.45),false,1)

func _draw() -> void:
	if game!=null:
		return
	draw_rect(Rect2(0,0,1280,760),INK)
	draw_rect(Rect2(0,0,1280,5),accent)
	if data.is_empty():
		draw_text(issue,70,360,24,RED,1140)
		return
	draw_rect(Rect2(0,634,1280,126),DARK)
	draw_text(data.title,68,80,44,FG,710 if not progress.is_empty() or cinema_button.visible or (theater!=null and theater.visible) else 868)
	draw_text(data.creator,69,112,17,accent,870)
	if categories==null:
		draw_text(("SELECT MAP     /     %02d" if progress.is_empty() else "CAMPAIGN     /     %02d MISSIONS")%maps.item_count,68,159,14,DIM,450)
	if not pc.is_empty():
		var kind := "MISSION" if pc_meta.mission else "MELEE" if pc_meta.melee else "SKIRMISH"
		draw_text("%s     /     %d × %d     /     %s"%[kind,pc.map.width,pc.map.height,Bundle.PC.Atlas.ERA[pc.map.tileset]],590,159,14,DIM,606)
		preview_pc()
		draw_text("YOUR FORCE",68,479,14,BLUE,204)
		draw_text("PLAYERS",302,479,14,DIM,202)
		var own := faction(pc_meta.player)
		if own=="Map default" and pc_meta.open:
			own=Bundle.PC.RACES[pc_race]
		draw_text(own,68,514,23,FG,217)
		draw_text(str(pc_meta.teams),302,514,23,FG,217)
	elif not project.is_empty():
		draw_text("MISSION     /     32 × 22     /     O  Objectives" if project.has("mission") else "BATTLEFIELD     /     32 × 22",590,159,14,DIM,606)
		preview()
		draw_text("BLUE",68,479,14,BLUE,204)
		draw_text("RED    /    CPU",302,479,14,RED,202)
		draw_text(faction(0),68,514,23,FG,217)
		draw_text(faction(1),302,514,23,FG,217)
	if not project.is_empty():
		if not progress.is_empty():
			draw_text("Campaign complete" if progress.complete else "Current mission    /    "+data.maps[progress.current].name,68,560,17,accent,452)
			draw_text(outcome if outcome!="" else "Choose an unlocked mission to read its briefing.",68,595,15,DIM,452)
		elif not teams.visible and not pc_picker.visible:
			draw_text("Teams use this map’s starting forces.",68,581,16,DIM,451)
	var caption: String=data.tagline if data.tagline!="" else "Select a map and press Enter to start."
	draw_text(issue if issue!="" else caption,68,682,18,RED if issue!="" else FG,789)
	draw_text("Right-click to give orders     ·     B  Build     ·     Space  Pause     ·     Z X V  Abilities",68,715,15,DIM,796)

# An exported game has no editor or reader. Check the same visual paths it
# draws, including both ends of each track and a sample of deployed actors.
func animation_check() -> Dictionary:
	var bank: Battlefield.Native=game.native
	if bank==null:
		return {}
	if game.sim.combat==null or not ClassDB.class_exists("LoreWarsCombat"):
		return {"error":"Missing C++ weapon simulation."}
	var report := {"units":bank.pictures.size(),"images":bank.images.size(),"tracks":0,"samples":0,
		"briefing":not game.sim.briefing.is_empty(),"weapons":0,"sounds":bank.sounds.size(),"launched":game.sim.combat.launched,"hits":game.sim.combat.hits}
	for weapon in bank.missiles.size():
		var rec := bank.projectile(weapon)
		if rec.is_empty():
			continue
		for action in ["idle","death"]:
			if not rec.clips.has(action):
				continue
			var shots := []
			bank.add_layers(shots,rec,action,0,24,Vector2.ZERO)
			if shots.is_empty():
				return {"error":"Missing weapon frame for "+str(weapon)}
		report.weapons+=1
	for a in game.sim.actors:
		if not bank.has(a.type) or a.resource or a.hp<=0:
			continue
		var pose := bank.actor_pose(a,game.sim.tick)
		var layers := bank.poses(a.type,pose.state,pose.tick,pose.heading,pose.aim)
		if layers.is_empty():
			return {"error":"Missing native unit frame."}
		report.samples+=1
		if report.samples==24:
			break
	for kind in bank.pictures.size():
		for state in ["idle","move","attack","air","death"]:
			if not bank.supports(kind,state):
				continue
			var end := bank.duration(kind,state)
			if end<1 or bank.poses(kind,state,0,8).is_empty() or bank.poses(kind,state,end-1,24).is_empty():
				return {"error":"Incomplete native "+state+" animation for unit "+str(kind)}
			report.tracks+=1
	return report

# Verify large private catalogs a bank at a time. This uses the deployed
# record reader, scenario decoder and match rules, and avoids retaining 13
# complete sets of textures in memory.
func verify_catalog(ticks: int) -> void:
	var count := 0
	var briefings := 0
	var shots := 0
	var skipped := 0
	var early := 0
	var groups := [0,0,0,0]
	var portrait_maps := 0
	var portrait_speakers := 0
	var voice_maps := 0
	var clips := 0
	var intros := 0
	var campaign_only := "--campaign-only" in OS.get_cmdline_user_args()
	var expected := 0
	var totals := {"fired":0,"scripts":0,"instructions":0,"script_errors":0,"orders":0,"attacks":0,"defenders":0,
		"guards":0,"missiles":0,"sounds":0,"boards":0,"research":0,"boarding":0,"embarked":0,"garrisoned":0,"unloads":0,"spawns":0,"transfers":0,"production":0,"missed":0,"skipped":0,"scripted":0}
	for meta in data.maps:
		if not campaign_only or meta.group in [0,2]:
			expected+=1
	for n in data.atlases.size():
		var art := Bundle.read_record(Bundle.atlas_path(n),data.atlases[n])
		var bank := Bundle.PC.Atlas.new()
		if not bank.decode(art) or bank.native==null:
			push_error("Invalid catalog art "+str(n))
			get_tree().quit(1)
			return
		for i in data.maps.size():
			var meta: Dictionary=data.maps[i]
			if meta.atlas!=n or (campaign_only and meta.group not in [0,2]):
				continue
			var doc := Bundle.read_record(Bundle.record_path(i),meta)
			doc.art=art
			var pc_map := Bundle.PC.unpack(doc,bank)
			if pc_map.is_empty() or doc.name!=meta.name:
				push_error("Invalid catalog map "+str(i))
				get_tree().quit(1)
				return
			var sim := Battlefield.Battle.new({},pc_map.map,bank,pc_map.race)
			if sim.combat==null or not sim.start_error.is_empty():
				push_error(doc.entry+" "+sim.start_error)
				get_tree().quit(1)
				return
			for _t in ticks:
				sim.step()
				if sim.winner>=0:
					break
			if sim.start_error!="":
				push_error(doc.entry+" "+sim.start_error)
				get_tree().quit(1)
				return
			if sim.campaign_runtime!=null:
				var faces=sim.campaign_runtime.portraits
				portrait_maps+=int(not faces.speakers.is_empty())
				for unit in faces.speakers:
					portrait_speakers+=1
					for mode in 2:
						var track: Dictionary=faces.speakers[unit][mode]
						var seen := {}
						var ms := 0
						for take in track.variants:
							if not seen.has(take.id):
								var pose: Dictionary=faces.pose(unit,bool(mode),ms)
								if pose.get("clip")!=take.id or pose.texture.get_height()!=take.frames*56:
									push_error(doc.entry+" invalid portrait for unit "+str(unit))
									get_tree().quit(1)
									return
								seen[take.id]=true
							ms+=int(take.frames)*100
				voice_maps+=int(not sim.campaign_runtime.audio.is_empty())
				clips+=sim.campaign_runtime.audio.size()
				intros+=int(sim.campaign_runtime.intro_ms>0)
				var counters: Dictionary=sim.campaign_runtime.stats()
				for k in totals:
					totals[k]+=int(counters[k])
			elif sim.mission!=null and sim.mission.scripted:
				totals.scripted+=1
			if sim.tick<ticks:
				print("Ended ",doc.entry," tick ",sim.tick," winner ",sim.winner)
			briefings+=int(not sim.briefing.is_empty())
			shots+=sim.combat.launched
			skipped+=sim.ignored
			early+=int(sim.tick<ticks)
			groups[int(meta.group)]+=1
			count+=1
		print("Catalog bank ",n," checked through map ",count)
	print("Verified catalog ",JSON.stringify({"maps":count,"groups":groups,"briefings":briefings,"intros":intros,"voice_maps":voice_maps,"clips":clips,
		"portrait_maps":portrait_maps,"portrait_speakers":portrait_speakers,
		"launched":shots,"ignored":skipped,"early":early,"ticks":ticks,"campaign":totals}))
	get_tree().quit(0 if expected>0 and count==expected else 1)

# Headless deployment check for authors. Exercise the real menu, match and restart path.
func verify_game() -> void:
	var checked := []
	var ticks := 96
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--ticks="):
			var value := arg.trim_prefix("--ticks=")
			if not value.is_valid_int() or int(value)<1 or int(value)>14400:
				push_error("Use --ticks=1 through --ticks=14400.")
				get_tree().quit(1)
				return
			ticks=int(value)
	if data.format==4 and "--by-terrain" in OS.get_cmdline_user_args():
		verify_catalog(ticks)
		return
	for i in data.maps.size():
		if data.format==4 and "--tutorials" in OS.get_cmdline_user_args() and not data.maps[i].name.to_lower().contains("tutorial"):
			continue
		if data.format==4 and "--sample-groups" in OS.get_cmdline_user_args() and i>0 and data.maps[i-1].group==data.maps[i].group:
			continue
		select_map(i)
		start_match()
		if game==null:
			push_error(issue)
			get_tree().quit(1)
			return
		game.paused=true
		for n in ticks:
			game.sim.step()
			if game.sim.winner>=0: break
		checked.append({"name":project.name,"ticks":game.sim.tick,"actors":game.sim.actors.size(),
			"races":game.sim.profiles.size(),"abilities":game.sim.abilities.size(),"sheets":game.sprites.textures.size()})
		if not pc.is_empty():
			checked.back().pc={"width":game.sim.width,"height":game.sim.height,"terrain":pc.map.tileset,
				"frames":game.art.frames.size(),"player":game.sim.player,"race":game.sim.races.get(game.sim.player,-1),
				"types":game.sim.types.size(),"melee":game.sim.melee,"map_hash":Bundle.digest(pc.map.encode())}
			if game.native!=null:
				var report := animation_check()
				if report.has("error"):
					push_error(report.error)
					get_tree().quit(1)
					return
				checked.back().pc.animations=report
		if game.sim.campaign_runtime!=null:
			checked.back().campaign=game.sim.campaign_runtime.stats()
		if game.sim.mission!=null:
			var m=game.sim.mission
			checked.back().mission={"fired":Array(m.fired),"spawned":m.spawned,"skipped":m.skipped,
				"objectives":m.objectives.size(),"winner":game.sim.winner,"last":m.last_rule}
		game.restart()
		if game.tutorial_action.is_valid():
			var before: int=selected
			var lines: int=game.sim.campaign_runtime.intro.filter(func(c): return c.op==8).size()
			game.tutorial_action.call()
			if selected==before or game==null or game.sim.tick!=0 or not lines:
				push_error("Could not skip the tutorial briefing.")
				get_tree().quit(1)
				return
			checked.back().tutorial={"lines":lines,"next":project.name}
		game.leave()
		await get_tree().process_frame
	print("Verified standalone game ",JSON.stringify({"title":data.title,"maps":checked,"native":ClassDB.class_exists("RTSScenario")}))
	get_tree().quit()

func _notification(what: int) -> void:
	if what==NOTIFICATION_WM_CLOSE_REQUEST and is_inside_tree() and get_tree().current_scene==self:
		exit_game()

func exit_game() -> void:
	if preview_maps.is_empty():
		menu_music.quit_application()
	else:
		closed.emit()

func setup_campaign() -> void:
	briefing=ConfirmationDialog.new()
	briefing_text=RichTextLabel.new()
	reset=ConfirmationDialog.new()
	if preview_maps.is_empty() and not verifying:
		save_path="user://campaign-"+Bundle.digest(JSON.stringify(data).to_utf8_buffer())+".json"
		progress=Campaign.load_progress(save_path,data.maps.size())
		if progress.is_empty() and FileAccess.file_exists(save_path):
			outcome="Unreadable checkpoint. Start a new campaign to reset it."
			checkpoint_blocked=true
	if progress.is_empty():
		progress=Campaign.initial()
	reset.title="New campaign"
	reset.dialog_text="Clear unlocked missions and start again?"
	reset.confirmed.connect(start_over)
	add_child(reset)
	button("New campaign",Rect2(800,46,162,40),reset.popup_centered)
	briefing.ok_button_text="Deploy"
	briefing.confirmed.connect(start_match)
	briefing.canceled.connect(play_menu_music)
	briefing_text.custom_minimum_size=Vector2(700,370)
	briefing_text.add_theme_font_size_override("normal_font_size",18)
	briefing_text.add_theme_constant_override("line_separation",6)
	briefing.add_child(briefing_text)
	add_child(briefing)
	refresh_progress()

func refresh_progress() -> void:
	for i in maps.item_count:
		var unlocked: bool=progress.unlocked.has(str(i)) or verifying
		maps.set_item_disabled(i,not unlocked)
		maps.set_item_text(i,"%02d     %s"%[i+1,data.maps[i].name if unlocked else "Locked"])
		maps.set_item_custom_fg_color(i,accent if i==progress.current else FG)
	selected=-1
	select_map(progress.current)
	maps.ensure_current_is_visible()

func start_over() -> void:
	if not preview_maps.is_empty() or verifying:
		save_path=""
	else:
		save_path="user://campaign-"+Bundle.digest(JSON.stringify(data).to_utf8_buffer())+".json"
	progress=Campaign.initial()
	checkpoint_blocked=false
	outcome=""
	refresh_progress()
	save_progress()

func save_progress() -> void:
	if checkpoint_blocked:
		issue="Corrupt save preserved. Use New campaign to enable saving."
		return
	if not save_path.is_empty() and not Campaign.write_checked(save_path,progress,Campaign.MAX_SAVE):
		issue="Could not save campaign progress. Check disk space and permissions."

func request_start() -> void:
	if project.is_empty() or game!=null:
		return
	if progress.is_empty():
		start_match()
		return
	var c: Dictionary=data.campaign[selected]
	if pc_meta.get("briefing",false) and c.briefing=="" and c.dialogue=="" and selected==progress.current and not progress.complete:
		start_match()
		return
	briefing.title="Mission %02d    /    %s"%[selected+1,project.name]
	briefing_text.clear()
	briefing_text.push_color(accent)
	briefing_text.add_text("MISSION BRIEFING\n\n")
	briefing_text.pop()
	briefing_text.add_text(c.briefing if c.briefing!="" else "Follow the mission objectives.")
	if c.dialogue!="":
		briefing_text.push_color(accent)
		briefing_text.add_text("\n\nTRANSMISSION\n\n")
		briefing_text.pop()
		briefing_text.add_text(c.dialogue)
	if selected!=progress.current or progress.complete:
		briefing_text.add_text("\n\nReplay    /    Your checkpoint will stay unchanged.")
	briefing_text.scroll_to_line(0)
	if not pc.is_empty():
		menu_music.select(pc.map.member,pc.map.music,"briefing",pc_meta.side)
	briefing.popup_centered()

func resolve(sim) -> void:
	if sim.winner<0:
		outcome="Mission left early. Checkpoint unchanged."
		return
	if selected!=progress.current or progress.complete:
		outcome="Replay finished. Checkpoint unchanged."
		return
	var won: bool=sim.winner==sim.player
	progress=Campaign.advance(progress,data.campaign,selected,sim)
	outcome="Victory. Next mission unlocked." if won else "Defeat. Regroup and try again." if progress.current==selected else "Defeat. Falling back to the next mission."
	if progress.complete:
		outcome="Victory. Replay any unlocked mission."
	refresh_progress()
	save_progress()
