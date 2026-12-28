# SPDX-License-Identifier: MIT
# One transactional draft for all native types, independent of custom overlay IDs.
extends ConfirmationDialog

signal applied(rows: Array, brush: int, owner: int)
const Retail := preload("res://retail.gd")
const Rules := preload("res://runtime/rules.gd")
const ACCENT := Color("6fe3c1")
const DIM := Color("a9bece")
const GOLD := Color("ffd080")
var search := LineEdit.new()
var filter := OptionButton.new()
var list := ItemList.new()
var owner_picker := OptionButton.new()
var rename_field := LineEdit.new()
var values := []
var preview := TextureRect.new()
var heading: Label
var detail: Label
var summary: Label
var status: Label
var form := VBoxContainer.new()
var copy := OptionButton.new()
var place: Button
var source_map
var atlas
var types := {}
var heroes := {}
var counts := {}
var draft := {}
var selected := -1
var editable := false

func label(parent: Control, text: String, color := DIM, size := 15) -> Label:
	var item := Label.new()
	item.text=text
	item.add_theme_font_size_override("font_size",size)
	item.add_theme_color_override("font_color",color)
	parent.add_child(item)
	return item

func _ready() -> void:
	title="LoreWars   /   Retail Units"
	dialog_hide_on_ok=false
	ok_button_text="Apply changes"
	confirmed.connect(commit.bind(false))
	place=add_button("Apply & place",true)
	place.pressed.connect(commit.bind(true))
	place.add_theme_color_override("font_color",ACCENT)
	# Release the map and cartridge textures on Cancel, Apply and workspace lock.
	visibility_changed.connect(func():
		if not visible:
			source_map=null
			atlas=null
			preview.texture=null
			types.clear()
			draft.clear()
			list.clear()
			copy.clear()
			rename_field.text=""
			heading.text=""
			search.text="")
	var bg := StyleBoxFlat.new()
	bg.bg_color=Color("11202c")
	bg.set_corner_radius_all(6)
	bg.set_content_margin_all(16)
	add_theme_stylebox_override("panel",bg)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation",10)
	add_child(body)
	var columns := HBoxContainer.new()
	columns.add_theme_constant_override("separation",20)
	columns.size_flags_vertical=Control.SIZE_EXPAND_FILL
	body.add_child(columns)
	var nav := VBoxContainer.new()
	nav.custom_minimum_size.x=318
	nav.add_theme_constant_override("separation",8)
	columns.add_child(nav)
	label(nav,"NATIVE SLOTS",ACCENT,14)
	search.placeholder_text="Find by name or ID"
	search.clear_button_enabled=true
	search.text_changed.connect(func(_term): refresh())
	nav.add_child(search)
	for caption in ["All units and buildings","Unplaced heroes","All unplaced","On this map","Edited slots"]:
		filter.add_item(caption)
	filter.item_selected.connect(func(_index): refresh())
	nav.add_child(filter)
	list.size_flags_vertical=Control.SIZE_EXPAND_FILL
	list.item_selected.connect(func(index):
		select_slot(list.get_item_metadata(index))
		refresh())
	nav.add_child(list)
	summary=label(nav,"")
	columns.add_child(form)
	form.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	form.add_theme_constant_override("separation",10)
	var profile := HBoxContainer.new()
	profile.add_theme_constant_override("separation",16)
	form.add_child(profile)
	preview.custom_minimum_size=Vector2(84,84)
	preview.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
	preview.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	preview.texture_filter=CanvasItem.TEXTURE_FILTER_NEAREST
	profile.add_child(preview)
	var header := VBoxContainer.new()
	header.alignment=BoxContainer.ALIGNMENT_CENTER
	profile.add_child(header)
	header.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	heading=label(header,"",ACCENT,21)
	heading.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
	detail=label(header,"")
	form.add_child(HSeparator.new())
	label(form,"MAP NAME   /   Leave blank to keep the original",DIM,14)
	rename_field.max_length=22
	form.add_child(rename_field)
	var stats := GridContainer.new()
	stats.columns=3
	stats.add_theme_constant_override("h_separation",14)
	stats.add_theme_constant_override("v_separation",10)
	form.add_child(stats)
	for i in 6:
		var cell := VBoxContainer.new()
		cell.size_flags_horizontal=Control.SIZE_EXPAND_FILL
		stats.add_child(cell)
		label(cell,["Hit points","Shields","Armor","Build time (ticks)","Minerals","Gas"][i])
		var field := SpinBox.new()
		field.min_value=Retail.LOW[i+1]
		field.max_value=Retail.HIGH[i+1]
		field.custom_minimum_size.x=142
		cell.add_child(field)
		values.append(field)
	var actions := HBoxContainer.new()
	form.add_child(actions)
	copy.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	copy.fit_to_longest_item=false
	copy.item_selected.connect(copy_stats)
	actions.add_child(copy)
	var reset := Button.new()
	reset.text="Restore original"
	reset.pressed.connect(reset_slot)
	actions.add_child(reset)
	form.add_child(HSeparator.new())
	var brush := HBoxContainer.new()
	form.add_child(brush)
	label(brush,"Placement owner").size_flags_horizontal=Control.SIZE_EXPAND_FILL
	for i in 12:
		owner_picker.add_item("Owner %d"%i)
	owner_picker.custom_minimum_size.x=160
	brush.add_child(owner_picker)
	label(form,"Edits affect every instance of this slot on the current map.\nArt, weapons and behavior stay with the slot. Unplaced units\nmay still appear through triggers or production.",GOLD,14)
	status=label(body,"",ACCENT)
	status.clip_text=true

func open_draft(scenario, art, initial: int, team: int) -> void:
	source_map=scenario
	atlas=art
	draft=scenario.retail.duplicate(true)
	selected=-1
	editable=Retail.supported(scenario.base_sections)
	types=Rules.from_tables(art) if art!=null else Rules.basic()
	Rules.overrides(types,scenario.base_sections)
	counts.clear()
	heroes.clear()
	for u in scenario.units:
		counts[u[2]]=counts.get(u[2],0)+1
	copy.clear()
	copy.add_item("Copy stats from…",999)
	for id in types.keys():
		var flags: int=art.play.units.decode_u32(7032+4*id) if art!=null else 0
		if (flags&16) or types[id].race<0 or id>=215:
			types.erase(id)
			continue
		if flags&64:
			heroes[id]=true
		copy.add_item("%03d   %s"%[id,types[id].name],id)
	search.text=""
	filter.select(0)
	owner_picker.select(clampi(team,0,11))
	get_ok_button().disabled=not editable
	rename_field.editable=editable and not scenario.available_names.is_empty()
	copy.disabled=not editable
	status.text="Select a slot and apply once to save all pending edits." if editable else "No unit settings in this CHK. You can still place existing types."
	if not types.is_empty():
		select_slot(initial if types.has(initial) else types.keys()[0])
	refresh()
	popup_centered(Vector2i(934,620))

func defaults(id: int) -> Array:
	var row := [id]
	for key in Retail.FIELDS:
		row.append(types[id][key])
	row.append("")
	return row

func collect() -> void:
	if selected<0 or not editable or source_map==null:
		return
	var row := [selected]
	for field in values:
		if field.get_line_edit().has_focus():
			field.apply()
		row.append(int(field.value))
	row.append(rename_field.text.strip_edges())
	if row==defaults(selected):
		draft.erase(selected)
	else:
		draft[selected]=row

func refresh() -> void:
	if source_map==null:
		return
	collect()
	list.clear()
	var term := search.text.strip_edges().to_lower()
	var previous := -1
	for id in types:
		var placed: int=counts.get(id,0)
		if (filter.selected==1 and (placed or not heroes.has(id))) or (filter.selected==2 and placed) or (filter.selected==3 and not placed) or (filter.selected==4 and not draft.has(id)):
			continue
		var original: String=types[id].name
		var display: String=draft[id][7] if draft.has(id) and not draft[id][7].is_empty() else original
		var caption := "%03d   %s"%[id,display]
		if not term.is_empty() and not term in (caption+" "+original).to_lower():
			continue
		if placed:
			caption+="   ×%d"%placed
		var index := list.add_item(caption)
		list.set_item_metadata(index,id)
		if draft.has(id):
			list.set_item_custom_fg_color(index,ACCENT)
		if id==selected:
			previous=index
	summary.text="%d shown    ·    %d edited"%[list.item_count,draft.size()]
	form.visible=list.item_count>0
	place.disabled=not form.visible or source_map.unit_start<=0 or source_map.units.size()>=source_map.MAX_PLACED
	if not form.visible:
		selected=-1
		summary.text="No matches. Change the filter."
		return
	var index := maxi(previous,0)
	list.select(index)
	if previous<0:
		select_slot(list.get_item_metadata(index))
	list.ensure_current_is_visible()

func select_slot(id: int) -> void:
	collect()
	selected=id
	var unit: Dictionary=types[id]
	heading.text="%03d   %s"%[id,unit.name]
	heading.tooltip_text=unit.name
	var role := "Hero" if heroes.has(id) else "Building" if unit.building else "Unit"
	detail.text="%s   ·   %s   ·   %d placed"%[["Zerg","Terran","Protoss"][unit.race],role,counts.get(id,0)]
	preview.texture=null
	preview.visible=atlas!=null and atlas.frames.has(id)
	if preview.visible:
		var texture := AtlasTexture.new()
		texture.atlas=atlas.units
		texture.region=atlas.frames[id]
		preview.texture=texture
	rename_field.placeholder_text=unit.name
	load_row(draft.get(id,defaults(id)))
	summary.text="%d shown    ·    %d edited"%[list.item_count,draft.size()]

func load_row(row: Array) -> void:
	rename_field.text=row[7]
	for i in 6:
		values[i].editable=editable and (i!=1 or types[selected].shield>0)
		values[i].value=row[i+1]

func reset_slot() -> void:
	draft.erase(selected)
	load_row(defaults(selected))
	refresh()

func copy_stats(index: int) -> void:
	if index<=0:
		return
	var id := copy.get_item_id(index)
	var row: Array=draft.get(id,defaults(id))
	for i in 6:
		if values[i].editable:
			values[i].value=row[i+1]
	copy.select(0)

func commit(arm: bool) -> void:
	collect()
	var rows := draft.values()
	var result := Retail.prepare(source_map.base_sections,rows,source_map.available_names)
	if result.has("error"):
		status.text=result.error
		return
	var brush := selected if arm else -1
	var team := owner_picker.selected
	hide()
	applied.emit(rows,brush,team)
