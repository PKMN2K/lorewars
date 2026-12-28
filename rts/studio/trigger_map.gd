# SPDX-License-Identifier: MIT
# Point selector shared by area tests, pings and reinforcement orders.
extends Control
signal picked(point: Vector2i,target: bool)
const LAND := ["4e745e","27597c","697579","c7a56e","6c965a","269389"]
const GOLD := Color("ffce7c")
var dims := Vector2i.ONE
var terrain: ImageTexture
var dots := []
var resources := []
var step := {}
var target_mode := false

func setup(doc: Dictionary,scenario) -> void:
	mouse_default_cursor_shape=Control.CURSOR_CROSS
	texture_filter=CanvasItem.TEXTURE_FILTER_NEAREST
	dots.clear()
	resources=preload("res://harvest_defs.gd").extra(doc)
	terrain=null
	if scenario==null:
		dims=Vector2i(32,22)
		var image := Image.create(dims.x,dims.y,false,Image.FORMAT_RGB8)
		for i in doc.tiles.size():
			image.set_pixel(i%dims.x,i/dims.x,Color(LAND[doc.tiles[i]]))
		terrain=ImageTexture.create_from_image(image)
	else:
		dims=Vector2i(scenario.width,scenario.height)
		for a in scenario.units:
			dots.append([a[3],Vector2i(int(a[0])/32,int(a[1])/32)])
	for a in doc.units:
		dots.append([a[1],Vector2i(a[2],a[3])])

func board() -> Rect2:
	var extent := Vector2(dims)*minf(size.x/dims.x,size.y/dims.y)
	return Rect2((size-extent)*0.5,extent)

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index in [MOUSE_BUTTON_LEFT,MOUSE_BUTTON_RIGHT]:
		var r := board()
		if not r.has_point(event.position):
			return
		var p := Vector2i((event.position-r.position)/r.size*Vector2(dims))
		picked.emit(p.clamp(Vector2i.ZERO,dims-Vector2i.ONE),step.get("advance",0)==1 and (target_mode or event.button_index==MOUSE_BUTTON_RIGHT))
		accept_event()

func _draw() -> void:
	var r := board()
	var tile := r.size.x/dims.x
	draw_rect(Rect2(Vector2.ZERO,size),Color("0a151e"))
	if terrain:
		draw_texture_rect(terrain,r,false)
	else:
		draw_rect(r,Color("203448"))
		for x in range(8,dims.x,8):
			draw_line(r.position+Vector2(tile*x,0),r.position+Vector2(tile*x,r.size.y),Color("2f495a"))
		for y in range(8,dims.y,8):
			draw_line(r.position+Vector2(0,tile*y),r.position+Vector2(r.size.x,tile*y),Color("2f495a"))
	var origin := r.position+Vector2.ONE*tile*0.5
	for item in resources:
		for xy in item.nodes:
			var at := origin+Vector2(xy[0],xy[1])*tile
			draw_circle(at,maxf(2,tile*0.43),Color("14232c"))
			draw_circle(at,maxf(1.5,tile*0.32),Color(preload("res://harvest_defs.gd").COLORS[item.tint]))
	for d in dots:
		var c := origin+Vector2(d[1])*tile
		draw_circle(c,maxf(1.6,tile*0.36),Color("84ccff") if d[0]==0 else Color("ff8977") if d[0]==1 else Color("c2d2dc"))
	draw_rect(r,Color("7691a1"),false,1)
	if not step.has("x"):
		return
	var center := origin+Vector2(step.x,step.y)*tile
	if step.get("radius",0)>0:
		draw_arc(center,step.radius*tile,0,TAU,48,GOLD,1.5)
	if step.get("advance",0)==1:
		var dest := origin+Vector2(step.tx,step.ty)*tile
		draw_dashed_line(center,dest,Color.WHITE,1.5,4)
		draw_arc(dest,6,0,TAU,20,Color("ff7964"),3)
	draw_circle(center,5,Color("07111a"))
	draw_circle(center,3,GOLD)
