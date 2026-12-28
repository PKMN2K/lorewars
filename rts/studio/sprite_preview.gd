# SPDX-License-Identifier: MIT
extends Control

const Sprites := preload("res://sprites.gd")
const Native := preload("res://pc_animation.gd")
var native: Native
var texture: Texture2D
var current := {}
var frame := 0
var heading := 0
var zoom := 1.0
var light := false

func _ready() -> void:
	clip_contents=true
	texture_filter=CanvasItem.TEXTURE_FILTER_NEAREST

func _draw() -> void:
	var base := Color("8599a2") if light else Color("142738")
	var band := base.lightened(0.09)
	draw_rect(Rect2(Vector2.ZERO,size),base)
	for y in ceili(size.y/16.0):
		for x in range(y%2,ceili(size.x/16.0),2):
			draw_rect(Rect2(x*16,y*16,16,16),band)
	var center := (size*0.5).round()
	var step := minf(size.x,size.y)*0.46*zoom
	var pen := Color("66e1c2",0.6)
	draw_rect(Rect2(center-Vector2.ONE*step/2,Vector2.ONE*step),pen,false,1)
	draw_line(Vector2(0,center.y),Vector2(size.x,center.y),Color(pen,0.28))
	draw_line(Vector2(center.x,0),Vector2(center.x,size.y),Color(pen,0.28))
	if current.has("native"):
		native.draw(self,current.native,current.state,frame,heading,center,step*0.58)
		return
	if texture==null or current.is_empty():
		var msg := "Select a sheet or import PNG frames" if texture==null else "Check the frame grid"
		draw_string(ThemeDB.fallback_font,Vector2(0,center.y+6),msg,HORIZONTAL_ALIGNMENT_CENTER,size.x,16,Color.WHITE)
		return
	var src := Sprites.region(current,Vector2i(texture.get_size()),frame,heading)
	var extent: Vector2=src.size*step*current.scale/(100.0*maxf(src.size.x,src.size.y))
	var at := center+Vector2(current.x,current.y)*step/32.0
	draw_texture_rect_region(texture,Rect2((at-extent*0.5).round(),extent),src)
