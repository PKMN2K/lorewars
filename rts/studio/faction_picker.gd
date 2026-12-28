# SPDX-License-Identifier: MIT
# Both the editor and the player use this picker. Selections are per-match copies.
extends VBoxContainer

const Factions := preload("res://faction_defs.gd")
const ACCENT := Color("6fe3c1")
const DIM := Color("b2c6d9")
var choices := []
var boxes := []
var descriptions := []
var factions := {}
var db := {}
var scenario := false

func label_for(parent: Control,value: String,width: int,color: Color) -> Label:
	var line := Label.new()
	line.custom_minimum_size.x=width
	line.add_theme_color_override("font_color",color)
	line.add_theme_font_size_override("font_size",14)
	line.text=value
	line.clip_text=true
	parent.add_child(line)
	return line

func setup(doc: Dictionary,edit_defaults:=false) -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()
	add_theme_constant_override("separation",10)
	factions=Factions.index(doc.factions)
	db=Factions.index(doc.types)
	choices=doc.assignments if edit_defaults else doc.assignments.duplicate()
	boxes.clear()
	descriptions.clear()
	scenario=not doc.has("schema")
	for team in choices.size():
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation",10)
		add_child(row)
		label_for(row,"Owner %d"%team if scenario else ["Blue","Red CPU"][team],78,ACCENT)
		var menu := OptionButton.new()
		menu.custom_minimum_size.x=186
		menu.fit_to_longest_item=false
		menu.clip_text=true
		menu.add_item("Map default")
		menu.set_item_metadata(0,-1)
		for f in doc.factions:
			menu.add_item(f.name)
			menu.set_item_metadata(menu.item_count-1,f.id)
			if choices[team]==f.id:
				menu.select(menu.item_count-1)
		menu.item_selected.connect(choose.bind(team))
		row.add_child(menu)
		boxes.append(menu)
		var line := label_for(row,"",350,DIM)
		line.size_flags_horizontal=Control.SIZE_EXPAND_FILL
		descriptions.append(line)
		choose(menu.selected,team)

func choose(index: int,team: int) -> void:
	choices[team]=boxes[team].get_item_metadata(index)
	var f: Dictionary=factions.get(choices[team],{})
	var line: Label=descriptions[team]
	if f.is_empty():
		line.text="Keep the original map setup."
	else:
		var troops := 0
		for row in f.members:
			troops+=row[1]
		line.text="%s   ·   %d workers   ·   %d troops   ·   %d M   %d G"%[db[f.hq].name,f.workers,troops,f.minerals,f.gas]
	line.tooltip_text=line.text
