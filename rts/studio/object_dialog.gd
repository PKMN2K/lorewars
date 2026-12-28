# SPDX-License-Identifier: MIT
# The dialog owns a draft. Applying emits one validated, undoable edit.
extends ConfirmationDialog

signal applied(data: Dictionary,id: int,owner: int)
const Catalog := preload("res://catalog.gd")
const Model := preload("res://model.gd")
const TITLES := {"hp":"Health","shield":"Shields","armor":"Armor","sight":"Sight (tiles)",
	"damage":"Damage","delay":"Delay (0.1 s)","range":"Range (tiles)","hits":"Hits",
	"cost":"Minerals","gas":"Gas","time":"Build ticks (24/s)","speed":"Speed (px/tick)",
	"supply":"Supply used","capacity":"Supply given"}
var draft := {}
var scenario := false
var dimensions := Vector2i.ZERO
var current := -1
var list := ItemList.new()
var inputs := {}
var details := GridContainer.new()
var status := Label.new()
var owner_box := OptionButton.new()
var clone_button: Button
var delete_button: Button

func button(parent: Control,label: String,callback: Callable) -> Button:
	var b := Button.new()
	b.text=label
	b.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	b.pressed.connect(callback)
	parent.add_child(b)
	return b

func field(key: String,label: String,control: Control) -> void:
	var title_label := Label.new()
	title_label.text=label
	details.add_child(title_label)
	control.custom_minimum_size.x=188
	control.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	details.add_child(control)
	inputs[key]=control

func _ready() -> void:
	title="Object definitions"
	min_size=Vector2i(940,540)
	ok_button_text="Apply and select brush"
	dialog_hide_on_ok=false
	confirmed.connect(apply_draft)
	var panel := VBoxContainer.new()
	add_child(panel)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation",20)
	panel.add_child(row)
	var nav := VBoxContainer.new()
	row.add_child(nav)
	nav.custom_minimum_size.x=214
	list.size_flags_vertical=Control.SIZE_EXPAND_FILL
	list.item_selected.connect(select_row)
	nav.add_child(list)
	var tools := HBoxContainer.new()
	nav.add_child(tools)
	button(tools,"+ Unit",add_object.bind(0))
	button(tools,"+ Building",add_object.bind(2))
	var edits := HBoxContainer.new()
	nav.add_child(edits)
	clone_button=button(edits,"Duplicate",duplicate_object)
	delete_button=button(edits,"Remove",remove_object)
	nav.add_child(owner_box)
	details.columns=4
	details.add_theme_constant_override("h_separation",14)
	details.add_theme_constant_override("v_separation",9)
	row.add_child(details)
	var name_box := LineEdit.new()
	name_box.max_length=16
	field("name","Name",name_box)
	field("role","Class",OptionButton.new())
	field("producer","Produced by",OptionButton.new())
	field("requires","Requires",OptionButton.new())
	for key in TITLES:
		var n := SpinBox.new()
		n.min_value=Catalog.STATS[key][0]
		n.max_value=Catalog.STATS[key][1]
		field(key,TITLES[key],n)
	field("targets","Targets",OptionButton.new())
	field("damage_type","Damage type",OptionButton.new())
	field("body","Body size",OptionButton.new())
	for key in ["role","producer","requires","targets","damage_type","body"]:
		inputs[key].fit_to_longest_item=false
		inputs[key].clip_text=true
	for entry in [["targets",Catalog.TARGETS],["damage_type",Catalog.DAMAGE],["body",Catalog.SIZES]]:
		for value in entry[1]:
			inputs[entry[0]].add_item(value)
	inputs.role.item_selected.connect(change_role)
	status.custom_minimum_size.y=28
	status.add_theme_color_override("font_color",Color("f6c771"))
	panel.add_child(status)

func open_draft(data: Dictionary,id: int,board: Vector2i,team: int) -> void:
	draft=data.duplicate(true)
	scenario=not draft.has("schema")
	dimensions=board
	owner_box.clear()
	for i in (8 if scenario else 2):
		owner_box.add_item("Owner %d"%i if scenario else ["Blue team","Red team"][i])
	owner_box.select(team)
	current=-1
	refresh(maxi(0,draft.types.find_custom(func(t): return t.id==id)))
	popup_centered(Vector2i(1000,580))

func refresh(index: int) -> void:
	current=-1
	list.clear()
	for t in draft.types:
		list.add_item(t.name)
		list.set_item_tooltip(list.item_count-1,"%s   /   ID %d"%[Catalog.ROLES[t.role],t.id])
	details.visible=not draft.types.is_empty()
	clone_button.disabled=draft.types.is_empty()
	delete_button.disabled=draft.types.is_empty()
	if draft.types.is_empty():
		status.text="Add a unit or building to this map. Save custom objects in a patch."
		return
	list.select(index)
	list.ensure_current_is_visible()
	select_row(index)

func choices(key: String,options: Dictionary,selected: int) -> void:
	var box: OptionButton=inputs[key]
	box.clear()
	for id in options:
		box.add_item(options[id])
		box.set_item_metadata(box.item_count-1,id)
		if id==selected:
			box.select(box.item_count-1)

func relationships(role: int,producer: int,need: int) -> void:
	var factories := Catalog.FACTORIES.duplicate() if scenario else {}
	for t in draft.types:
		if t.role>=2 and t.id!=draft.types[current].id:
			factories[t.id]="%s  #%d"%[t.name,t.id]
	var workers := Catalog.WORKERS if scenario else {7:"Worker"}
	choices("producer",{-1:"Placement only"}.merged(workers if role>=2 else factories),producer)
	choices("requires",{-1:"None"}.merged(factories),need)
	inputs.speed.editable=role<2
	inputs.supply.editable=role<2
	if role>=2:
		inputs.supply.value=0

func change_role(role: int) -> void:
	var t: Dictionary=draft.types[current]
	var producer: int=inputs.producer.get_selected_metadata()
	if (role>=2)!=(t.role>=2):
		producer=Catalog.definition(t.id,role,scenario).producer
	t.role=role
	relationships(role,producer,inputs.requires.get_selected_metadata())

func collect() -> void:
	if current<0:
		return
	var t: Dictionary=draft.types[current]
	t.name=inputs.name.text.strip_edges()
	list.set_item_text(current,t.name)
	for key in TITLES:
		if inputs[key].get_line_edit().has_focus():
			inputs[key].apply()
		t[key]=int(inputs[key].value)
	for key in ["targets","damage_type","body"]:
		t[key]=inputs[key].selected
	for key in ["producer","requires"]:
		t[key]=inputs[key].get_selected_metadata()

func select_row(index: int) -> void:
	collect()
	current=index
	var t: Dictionary=draft.types[index]
	inputs.name.text=t.name
	inputs.role.clear()
	for role in Catalog.ROLES.size():
		if role<3 or t.id==0:
			inputs.role.add_item(Catalog.ROLES[role])
	inputs.role.select(t.role)
	inputs.role.disabled=t.id==0 or (t.role>=2 and Catalog.in_use(draft,t.id))
	for key in TITLES:
		inputs[key].value=t[key]
	for key in ["targets","damage_type","body"]:
		inputs[key].select(t[key])
	relationships(t.role,t.producer,t.requires)
	delete_button.disabled=t.id==0
	status.text="ID %d    /    Select a row to edit it. Apply saves all rows to this draft."%t.id

func insert(t: Dictionary) -> void:
	if draft.next_id>Catalog.LAST:
		status.text="The project has used every available ID."
		return
	t.id=draft.next_id
	draft.next_id+=1
	draft.types.append(t)
	refresh(draft.types.size()-1)
	inputs.name.grab_focus()
	inputs.name.select_all()

func add_object(role: int) -> void:
	collect()
	insert(Catalog.definition(draft.next_id,role,scenario))

func duplicate_object() -> void:
	collect()
	var t: Dictionary=draft.types[current].duplicate(true)
	t.name=t.name.left(11)+" copy"
	t.role=mini(t.role,2)
	insert(t)

func remove_object() -> void:
	collect()
	var id: int=draft.types[current].id
	if id==0 or Catalog.in_use(draft,id):
		status.text="Remove this object's placements and links first."
		return
	draft.types.remove_at(current)
	refresh(maxi(0,mini(current,draft.types.size()-1)))

func apply_draft() -> void:
	collect()
	var clean := Catalog.overlay(draft,dimensions.x,dimensions.y) if scenario else Model.validate(draft)
	if clean.is_empty():
		status.text="Check names, building links, circular requirements and units on blocked terrain."
		return
	if JSON.stringify(clean,"\t").to_utf8_buffer().size()>Catalog.LIMIT:
		status.text="These definitions exceed the 8 MiB file budget."
		return
	var id: int=draft.types[current].id if current>=0 else -1
	hide()
	applied.emit(clean,id,owner_box.selected)
