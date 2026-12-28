# SPDX-License-Identifier: MIT
# Author a fresh scenario using only the requested PC assets. No source mission,
# original triggers, unit overrides or placements are copied into the project.
extends ConfirmationDialog

const Atlas := preload("res://atlas.gd")
const Scenario := preload("res://scenario.gd")
const Example := preload("res://example.gd")
const Rules := preload("res://runtime/rules.gd")
const PC := preload("res://standalone/pc_map.gd")

static func zeros(n: int) -> PackedByteArray:
	var bytes := PackedByteArray()
	bytes.resize(n)
	return bytes

static func floor_tiles(art: Atlas,era: int) -> Array:
	# Use variants in the first regular ground group of each tileset.
	var first: int=[32,64,256,16,32,32,32,32][era]
	var result := []
	for id in range(first,first+16):
		if id*2+2>art.table.size() or art.play.groups[id/16]&128:
			continue
		var mega := art.table.decode_u16(2*id)
		if not mega or (mega+1)*32>art.play.flags.size():
			continue
		var passable := true
		for k in 16:
			if not art.play.flags[32*mega+2*k]&1:
				passable=false
				break
		if passable:
			result.append(id)
	return result

static func create(art: Atlas,entry: String,title: String,w: int,h: int,starts: bool) -> Scenario:
	if not PC.is_pc(entry) or entry[3]!="T" or not PC.valid_title(title) or w<32 or h<32 or w>256 or h>256:
		return null
	var era := int(entry[4])
	var ground := floor_tiles(art,era)
	if ground.is_empty():
		return null
	var dims := zeros(4)
	dims.encode_u16(0,w)
	dims.encode_u16(2,h)
	var cells := zeros(2*w*h)
	for i in w*h:
		var variant_index := (i*17+(i/w)*19+(i%7)*13)%mini(4,ground.size())
		cells.encode_u16(2*i,ground[variant_index])
	var mask := zeros(w*h)
	mask.fill(255)
	var locations := zeros(255*20)
	locations.encode_u32(63*20+8,w*32)
	locations.encode_u32(63*20+12,h*32)
	var settings := zeros(4168)
	for id in 228:
		settings[id]=1
	# F7 changes flip the default flag for a unit, which also enables
	# the map's weapon columns. Seed those columns from the PC DAT.
	for i in 130:
		settings.encode_u16(3648+2*i,art.play.weapons.decode_u16(3640+2*i))
		settings.encode_u16(3908+2*i,art.play.weapons.decode_u16(3900+2*i))
	var names := zeros(1027)
	names.encode_u16(0,512)
	for id in range(1,513):
		names.encode_u16(2*id,1026)
	var sections := {"VER ":PackedByteArray([205,0]),"DIM ":dims,"ERA ":PackedByteArray([era,0]),
		"OWNR":PackedByteArray([6,5,0,0,0,0,0,0,0,0,0,0]),"SIDE":PackedByteArray([5,5,5,5,5,5,5,5,5,5,5,5]),
		"MTXM":cells,"TILE":cells,"MASK":mask,"UNIT":PackedByteArray(),"MRGN":locations,
		"UNIx":settings,"STR ":names}
	var raw := PackedByteArray()
	for tag in sections:
		raw.append_array(Example.chunk(tag,sections[tag]))
	var m := Scenario.new()
	if m.load_data(raw,title,entry)!="":
		return null
	# Keep starter placements editable and removable using the existing tools.
	if starts:
		for team in 2:
			var x := 8 if team==0 else w-9
			var y := h-9 if team==0 else 8
			var sign_x := 1 if team==0 else -1
			m.units.append([x*32+16,y*32+16,Rules.START,team])
			for i in range(-3,4):
				m.units.append([(x-5*sign_x)*32+16,(y+i)*32+16,176,11])
			m.units.append([x*32+16,(y+5*sign_x)*32+16,Rules.GEYSER,11])
	return m

signal requested(settings: Dictionary)
var edition := ""
var project_name := LineEdit.new()
var tileset := OptionButton.new()
var columns := SpinBox.new()
var rows := SpinBox.new()
var starter := CheckBox.new()
var inherit_assets := CheckBox.new()
var note := Label.new()

func _ready() -> void:
	title="New PC map"
	ok_button_text="Create map"
	dialog_hide_on_ok=false
	var body := VBoxContainer.new()
	body.custom_minimum_size.x=490
	body.add_theme_constant_override("separation",12)
	add_child(body)
	for pair in [["Map name",project_name],["Terrain",tileset],["Width in tiles",columns],["Height in tiles",rows]]:
		var line := HBoxContainer.new()
		var label := Label.new()
		label.text=pair[0]
		label.custom_minimum_size.x=146
		line.add_child(label)
		pair[1].size_flags_horizontal=Control.SIZE_EXPAND_FILL
		line.add_child(pair[1])
		body.add_child(line)
	project_name.max_length=40
	for spin in [columns,rows]:
		spin.min_value=32
		spin.max_value=256
		spin.value=64
	starter.text="Add two starting positions, minerals and gas"
	starter.button_pressed=true
	inherit_assets.text="Reuse this map’s custom objects, sprites and races"
	body.add_child(starter)
	body.add_child(inherit_assets)
	note.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	note.custom_minimum_size=Vector2(490,54)
	body.add_child(note)
	confirmed.connect(submit)

func begin(key: String,current_era:=-1) -> void:
	edition=key
	title="New PC map   /   "+("Brood War" if key=="BW" else "StarCraft")
	tileset.clear()
	for i in (8 if key=="BW" else 5):
		if current_era<0 or current_era==i:
			tileset.add_item(Atlas.ERA[i],i)
	tileset.select(0)
	tileset.disabled=current_era>=0
	inherit_assets.visible=current_era>=0
	inherit_assets.button_pressed=false
	project_name.text="New frontier"
	note.text="Uses the selected PC assets. Starts and resources can be moved or deleted. Leave the first option off for an empty field."
	popup_centered(Vector2i(536,420))
	project_name.select_all()
	project_name.grab_focus()

func submit() -> void:
	for spin in [columns,rows]:
		if spin.get_line_edit().has_focus():
			spin.apply()
	if not PC.valid_title(project_name.text):
		note.text="Enter a map name."
		return
	hide()
	requested.emit({"entry":edition+"-T"+str(tileset.get_selected_id()),"name":project_name.text.strip_edges(),
		"width":int(columns.value),"height":int(rows.value),"starts":starter.button_pressed,
		"reuse":inherit_assets.button_pressed,"local":tileset.disabled})
