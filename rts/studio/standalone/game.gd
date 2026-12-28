# SPDX-License-Identifier: MIT
# Entry point for a self-contained project game. Only bundled maps can be selected.
extends Control

const Bundle := preload("res://standalone/bundle.gd")
const Battlefield := preload("res://runtime/battlefield.gd")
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
var lineup := ConfirmationDialog.new()
var picker := Picker.new()
var credits := AcceptDialog.new()
var start: Button
var teams: Button
var selected := -1
var project := {}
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
	data=Bundle.manifest()
	var verify := DisplayServer.get_name()=="headless" and "--verify-game" in OS.get_cmdline_user_args()
	if data.is_empty():
		issue="The game manifest is missing or damaged."
		if verify:
			push_error(issue)
			get_tree().quit(1)
		return
	get_window().title=data.title
	texture_filter=CanvasItem.TEXTURE_FILTER_NEAREST
	accent=Bundle.PALETTE[int(data.theme)]
	add_child(menu)
	menu.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	button("Credits",Rect2(975,46,115,40),credits.popup_centered.bind(Vector2i(900,540)))
	button("Quit",Rect2(1102,46,110,40),get_tree().quit)
	start=button("Start match",Rect2(904,663,308,56),start_match,true)
	teams=button("Choose races",Rect2(68,555,222,44),show_teams)
	maps.position=Vector2(68,180)
	maps.size=Vector2(451,254)
	maps.add_theme_stylebox_override("panel",style(DARK))
	maps.add_theme_stylebox_override("selected",style(PANEL.lightened(0.09)))
	maps.add_theme_stylebox_override("selected_focus",style(PANEL.lightened(0.09)))
	maps.add_theme_color_override("font_selected_color",accent)
	maps.add_theme_font_size_override("font_size",18)
	maps.add_theme_constant_override("v_separation",12)
	maps.add_theme_constant_override("line_separation",8)
	for i in data.maps.size():
		maps.add_item("%02d     %s"%[i+1,data.maps[i].name])
	maps.item_selected.connect(select_map)
	maps.item_activated.connect(func(i): select_map(i); start_match())
	menu.add_child(maps)
	lineup.title="Choose races"
	lineup.ok_button_text="Use lineup"
	lineup.add_child(picker)
	picker.custom_minimum_size.x=780
	lineup.confirmed.connect(func(): picks=picker.choices.duplicate(); queue_redraw())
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
	select_map(0)
	if verify:
		call_deferred("verify_game")
	elif data.quick_start:
		start_match()

func select_map(index: int) -> void:
	if index==selected or index<0 or index>=data.maps.size() or game!=null:
		return
	selected=index
	maps.select(index)
	project=Bundle.read_map(data,index)
	picks=project.get("assignments",[]).duplicate()
	sprites.load_book(project)
	start.disabled=project.is_empty()
	teams.visible=not picks.is_empty() and data.allow_races
	issue="The selected map could not be read." if project.is_empty() else ""
	queue_redraw()

func show_teams() -> void:
	if teams.visible and game==null:
		picker.setup(project)
		for i in picks.size():
			var box: OptionButton=picker.boxes[i]
			for n in box.item_count:
				if box.get_item_metadata(n)==picks[i]:
					box.select(n)
					picker.choose(n,i)
					break
		lineup.popup_centered()

func start_match() -> void:
	if project.is_empty() or game!=null:
		return
	issue=""
	menu.hide()
	game=Battlefield.new()
	game.game_title=data.title
	add_child(game)
	game.departed.connect(return_to_menu)
	game.open(project,null,null,1,true,picks)
	if game.sim.start_error!="":
		issue=game.sim.start_error
		game.leave()
	queue_redraw()

func return_to_menu() -> void:
	game=null
	menu.show()
	queue_redraw()

func _unhandled_key_input(event: InputEvent) -> void:
	if game!=null or credits.visible or lineup.visible or not event is InputEventKey or not event.pressed or event.echo:
		return
	if event.keycode in [KEY_ENTER,KEY_KP_ENTER]:
		start_match()
	elif event.keycode in [KEY_DOWN,KEY_UP]:
		select_map(selected+(1 if event.keycode==KEY_DOWN else -1))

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
	return Model.Catalog.find(project.factions,picks[team]).name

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
	draw_text(data.title,68,80,44,FG,868)
	draw_text(data.creator,69,112,17,accent,870)
	draw_text("SELECT MAP     /     %02d"%maps.item_count,68,159,14,DIM,450)
	draw_text("MISSION     /     32 × 22     /     O  Objectives" if project.has("mission") else "BATTLEFIELD     /     32 × 22",590,159,14,DIM,606)
	if not project.is_empty():
		preview()
		draw_text("BLUE",68,479,14,BLUE,204)
		draw_text("RED    /    CPU",302,479,14,RED,202)
		draw_text(faction(0),68,514,23,FG,217)
		draw_text(faction(1),302,514,23,FG,217)
		if not teams.visible:
			draw_text("Teams use this map’s starting forces.",68,581,16,DIM,451)
	var caption: String=data.tagline if data.tagline!="" else "Select a map and press Enter to start."
	draw_text(issue if issue!="" else caption,68,682,18,RED if issue!="" else FG,789)
	draw_text("Right-click to give orders     ·     B  Build     ·     Space  Pause     ·     Z X V  Abilities",68,715,15,DIM,796)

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
	for i in data.maps.size():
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
		if game.sim.mission!=null:
			var m=game.sim.mission
			checked.back().mission={"fired":Array(m.fired),"spawned":m.spawned,"skipped":m.skipped,
				"objectives":m.objectives.size(),"winner":game.sim.winner,"last":m.last_rule}
		game.restart()
		game.leave()
		await get_tree().process_frame
	print("Verified standalone game ",JSON.stringify({"title":data.title,"maps":checked,"native":ClassDB.class_exists("RTSScenario")}))
	get_tree().quit()
