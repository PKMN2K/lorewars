# SPDX-License-Identifier: MIT
extends ConfirmationDialog

signal applied(data: Dictionary)
const Factions := preload("res://faction_defs.gd")
const Kit := preload("res://faction_kit.gd")
const Picker := preload("res://faction_picker.gd")
const Catalog := preload("res://catalog.gd")
const Model := preload("res://model.gd")
const ACCENT := Color("6fe3c1")
const DIM := Color("afc6d6")
const GOLD := Color("ffcd86")
const PAGES := ["Starting force","Roster","Technology","Team defaults","Construction","Harvesting"]
const Harvest := Catalog.Harvest
var standard := {}
var resource_id := 0
var cost_id := -1
var map_source
var placement := ConfirmationDialog.new()
var board := preload("res://trigger_map.gd").new()
var pending := {}
var placement_note := Label.new()
var removal := ConfirmationDialog.new()
var draft := {}
var selected := {}
var db := {}
var tech := {}
var scenario := false
var dimensions := Vector2i.ZERO
var page := 0
var offset := 0
const PAGE_SIZE := 32
var list := ItemList.new()
var name_field := LineEdit.new()
var tabs := []
var details := VBoxContainer.new()
var scroll := ScrollContainer.new()
var status: Label
var totals: Label
var clone_button: Button
var remove_button: Button
var picker: Picker
var search := LineEdit.new()
var rows := {}
var inputs := {}

func button(parent: Control,caption: String,callback: Callable) -> Button:
	var b := Button.new()
	b.text=caption
	b.pressed.connect(callback)
	b.mouse_default_cursor_shape=Control.CURSOR_POINTING_HAND
	b.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	parent.add_child(b)
	return b

func line(parent: Control,value: String,color:=DIM,width:=0) -> Label:
	var node := Label.new()
	node.text=value
	node.add_theme_color_override("font_color",color)
	node.add_theme_font_size_override("font_size",14)
	node.custom_minimum_size.x=width
	node.clip_text=true
	node.tooltip_text=value
	if not width:
		node.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	parent.add_child(node)
	return node

func row(parent: Control) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation",10)
	parent.add_child(h)
	return h

func _ready() -> void:
	title="LoreWars   /   Custom Race Editor"
	ok_button_text="Apply races"
	dialog_hide_on_ok=false
	confirmed.connect(apply_draft)
	min_size=Vector2i(1040,600)
	var bg := StyleBoxFlat.new()
	bg.bg_color=Color("11202c")
	bg.set_content_margin_all(12)
	add_theme_stylebox_override("panel",bg)
	var panel := VBoxContainer.new()
	panel.add_theme_constant_override("separation",10)
	add_child(panel)
	var body := row(panel)
	body.size_flags_vertical=Control.SIZE_EXPAND_FILL
	var nav := VBoxContainer.new()
	nav.custom_minimum_size.x=226
	nav.add_theme_constant_override("separation",8)
	body.add_child(nav)
	line(nav,"PROJECT RACES",ACCENT)
	list.size_flags_vertical=Control.SIZE_EXPAND_FILL
	list.item_selected.connect(select_race)
	nav.add_child(list)
	button(nav,"Map default workers",edit_standard)
	button(nav,"+ New from objects",create_race.bind(false))
	button(nav,"+ Starter kit",create_race.bind(true)).tooltip_text="Create five F6 definitions, an upgrade and a race."
	button(nav,"+ Vesper",add_vesper)
	button(nav,"Copy with F6 objects",copy_tree)
	var tools := row(nav)
	clone_button=button(tools,"Duplicate",duplicate_race)
	remove_button=button(tools,"Remove",remove_race)
	var pane := VBoxContainer.new()
	pane.add_theme_constant_override("separation",10)
	pane.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	body.add_child(pane)
	var header := row(pane)
	name_field.max_length=16
	name_field.custom_minimum_size.x=216
	name_field.placeholder_text="Race name"
	name_field.text_changed.connect(rename_race)
	header.add_child(name_field)
	totals=line(header,"",ACCENT)
	totals.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
	var bar := row(pane)
	for i in PAGES.size():
		var tab := button(bar,PAGES[i],switch_page.bind(i))
		tab.toggle_mode=true
		tab.custom_minimum_size.y=38
		tab.add_theme_color_override("font_pressed_color",ACCENT)
		tabs.append(tab)
	search.placeholder_text="Find by name or ID"
	search.text_changed.connect(filter_objects)
	pane.add_child(search)
	scroll.size_flags_vertical=Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
	pane.add_child(scroll)
	details.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	details.add_theme_constant_override("separation",9)
	scroll.add_child(details)
	status=line(panel,"",GOLD)
	status.custom_minimum_size.y=24
	add_child(removal)
	removal.confirmed.connect(remove_resource)
	add_child(placement)
	placement.ok_button_text="Keep placements"
	placement.confirmed.connect(keep_nodes)
	var layout := VBoxContainer.new()
	placement.add_child(layout)
	line(layout,"Left-click to place on open ground. Right-click to erase. Other resources and unit positions are marked.",ACCENT)
	board.custom_minimum_size=Vector2(850,486)
	board.size_flags_vertical=Control.SIZE_EXPAND_FILL
	board.picked.connect(paint_node)
	layout.add_child(board)
	layout.add_child(placement_note)

func open_draft(doc: Dictionary,size_tiles: Vector2i,source=null) -> void:
	resource_id=0
	cost_id=-1
	map_source=source
	standard=doc.get("economy",{}).get("standard",Harvest.standard(not doc.has("schema"))).duplicate(true)
	draft=doc.duplicate(true)
	scenario=not doc.has("schema")
	dimensions=size_tiles
	page=0
	refresh(0)
	popup_centered(Vector2i(1110,662))

func edit_standard() -> void:
	list.deselect_all()
	selected={}
	name_field.text="Map default"
	name_field.editable=false
	clone_button.disabled=true
	remove_button.disabled=true
	switch_page(5)

func refresh(index: int) -> void:
	db=Catalog.index(draft.types)
	tech=Catalog.index(draft.upgrades)
	list.clear()
	for f in draft.get("factions",[]):
		list.add_item(f.name)
	select_race(clampi(index,0,maxi(0,list.item_count-1)))

func select_race(index: int) -> void:
	if list.item_count:
		list.select(index)
		selected=draft.factions[index]
	else:
		selected={}
	name_field.text=selected.get("name","")
	name_field.editable=not selected.is_empty()
	clone_button.disabled=selected.is_empty()
	remove_button.disabled=selected.is_empty()
	switch_page(page)

func rename_race(value: String) -> void:
	selected.name=value.strip_edges()
	list.set_item_text(list.get_selected_items()[0],selected.name)
	if page==3:
		render()
	else:
		summary()

func fresh_name(base: String) -> String:
	var names := {}
	for f in draft.get("factions",[]):
		names[f.name.to_lower()]=true
	for i in Factions.MAX_RACES+1:
		var title_text := base if not i else base.left(12)+" "+str(i+1)
		if not names.has(title_text.to_lower()):
			return title_text
	return base

func room(size: int) -> bool:
	if draft.get("factions",[]).size()>=Factions.MAX_RACES or draft.next_id+size-1>Catalog.LAST:
		status.text="No more race or object IDs available."
		return false
	return true

func create_race(kit: bool) -> void:
	if not room(Kit.SIZE if kit else 1):
		return
	var f := {}
	if kit:
		f=Kit.add(draft,fresh_name("Ironbound"))
	else:
		var buildings: Array=draft.types.filter(func(t): return t.role>=2)
		if buildings.is_empty():
			status.text="Create a building in F6 or choose Starter kit."
			return
		Factions.prepare(draft)
		f=Factions.definition(draft.next_id,fresh_name("New race"),buildings[0].id)
		draft.next_id+=1
		draft.factions.append(f)
		if not scenario:
			for id in [1,2,3]:
				if db.has(id):
					f.members.append([id,0,-1])
	if not scenario:
		var free: int=draft.assignments.find(-1)
		if free>=0:
			draft.assignments[free]=f.id
	page=0
	refresh(draft.factions.size()-1)
	name_field.grab_focus()
	name_field.select_all()

func duplicate_race() -> void:
	if selected.is_empty() or not room(1):
		return
	var f := selected.duplicate(true)
	f.name=fresh_name(selected.name.left(11)+" copy")
	f.id=draft.next_id
	draft.next_id+=1
	draft.factions.append(f)
	refresh(draft.factions.size()-1)

func remove_race() -> void:
	if selected.is_empty():
		return
	for i in draft.assignments.size():
		if draft.assignments[i]==selected.id:
			draft.assignments[i]=-1
	draft.factions.erase(selected)
	Factions.clean(draft)
	refresh(0)

func filter_objects(_query: String) -> void:
	offset=0
	render()

func switch_page(index: int) -> void:
	page=index
	offset=0
	search.clear()
	render()

func render() -> void:
	for child in details.get_children():
		details.remove_child(child)
		child.queue_free()
	inputs.clear()
	rows.clear()
	picker=null
	scroll.scroll_vertical=0
	for i in tabs.size():
		tabs[i].disabled=selected.is_empty() and i!=5
		tabs[i].set_pressed_no_signal(i==page)
	search.visible=not selected.is_empty() and page in [1,2]
	if page==5:
		harvesting_page()
	elif selected.is_empty():
		line(details,"Build your first playable race",ACCENT)
		line(details,"New from objects links existing F6 definitions to a roster and technology tree.")
		line(details,"Starter kit creates a Citadel, Tinker, Pikeman, Foundry, Warden and Tempering upgrade.")
		line(details,"Use Team defaults to choose the matchup. F5 lets you try a different combination.")
	else:
		match page:
			0: starting()
			1: roster()
			2: technology()
			4: construction_page()
			3:
				line(details,"SAVED MATCHUP",ACCENT)
				line(details,"Choose a race for owners with a start location or a placed custom HQ." if scenario else "Each Outpost marks a headquarters. Existing placed troops stay on the map.")
				picker=Picker.new()
				details.add_child(picker)
				picker.setup(draft,true)
				line(details,"Map default keeps the original rules. Changing the lineup at play time leaves these defaults intact.")
	summary()

func summary() -> void:
	sync_standard()
	if selected.is_empty() and page==5:
		totals.text="Teams without an assigned custom race"
		var warning := resource_problem()
		status.text=warning if warning!="" else "Map defaults apply to all teams using the original worker rules."
		return
	if selected.is_empty():
		totals.text=""
		status.text="Removing a race keeps its F6 objects. Cancel discards all draft changes."
		return
	var troops := 0
	for m in selected.members:
		troops+=m[1]
	totals.text="%d objects    ·    %d upgrades    ·    %d workers + %d troops"%[selected.members.size(),selected.research.size(),selected.workers,troops]
	preload("res://project_features.gd").refresh(draft)
	var issue := resource_problem()
	if issue=="":
		issue=Factions.problem(draft)
	status.text=issue if issue!="" else "Ready to apply. F6 edits shared stats and producers. F8 edits artwork. F9 edits abilities."
	status.add_theme_color_override("font_color",GOLD if issue!="" else ACCENT)
	status.tooltip_text=status.text

func menu(parent: Control,options: Dictionary,value: int,callback: Callable,width:=200) -> OptionButton:
	var box := OptionButton.new()
	box.custom_minimum_size.x=width
	box.fit_to_longest_item=false
	box.clip_text=true
	for id in options:
		box.add_item(options[id])
		box.set_item_metadata(box.item_count-1,id)
		if value==id:
			box.select(box.item_count-1)
	box.item_selected.connect(func(i): callback.call(box.get_item_metadata(i)))
	parent.add_child(box)
	return box

func number(parent: Control,value: int,lo: int,hi: int,callback: Callable) -> SpinBox:
	var n := SpinBox.new()
	n.min_value=lo
	n.max_value=hi
	n.value=value
	n.custom_minimum_size.x=108
	n.value_changed.connect(func(v): callback.call(int(v)))
	parent.add_child(n)
	return n

func starting() -> void:
	line(details,"HEADQUARTERS AND ECONOMY",ACCENT)
	var sites := {}
	var workers := {7:"Standard worker"}
	for t in draft.types:
		if t.role>=2:
			sites[t.id]="%s   #%d"%[t.name,t.id]
		elif t.role==0:
			workers[t.id]="%s   #%d"%[t.name,t.id]
	for key in ["hq","worker"]:
		var h := row(details)
		line(h,"Headquarters" if key=="hq" else "Worker",DIM,170)
		inputs[key]=menu(h,sites if key=="hq" else workers,selected[key],set_role.bind(key),265)
	line(details,"Workers train at headquarters and handle mining, construction and repairs.")
	for key in ["workers","minerals","gas"]:
		var h := row(details)
		line(h,{"workers":"Starting workers","minerals":"Minerals","gas":"Vespene gas"}[key],DIM,170)
		inputs[key]=number(h,selected[key],Factions.FIELDS[key][0],Factions.FIELDS[key][1],set_number.bind(key))
	line(details,"STARTING TROOPS",ACCENT)
	line(details,"Set starting counts in Roster. The squad joins the workers at the first headquarters.")
	var entries := PackedStringArray()
	for m in selected.members:
		if m[1]:
			entries.append("%d × %s"%[m[1],db[m[0]].name])
	line(details,"   ·   ".join(entries) if entries.size() else "Workers only",Color.WHITE)
	line(details,"Headquarters supply   %d     ·     Adjust capacity in F6. Placed troops use additional supply."%db[selected.hq].capacity)

func set_number(value: int,key: String) -> void:
	selected[key]=value
	summary()

func set_role(id: int,key: String) -> void:
	if selected[key]==id:
		return
	var old := Factions.member(selected,selected[key])
	if not old.is_empty():
		selected.members.erase(old)
	selected[key]=id
	var m := Factions.member(selected,id)
	if m.is_empty() and id!=Factions.WORKER:
		selected.members.append([id,0,-1])
	elif not m.is_empty():
		m[1]=0
		m[2]=-1
	render()

func matches(t: Dictionary) -> bool:
	var q := search.text.strip_edges().to_lower().trim_prefix("#")
	return q=="" or q in t.name.to_lower() or q in str(t.id)

func show_offset(start: int) -> void:
	offset=start
	render()

# Avoid building a dropdown per definition in very large F6 libraries.
func page_rows(items: Array) -> Array:
	var matches_list := items.filter(matches)
	if matches_list.is_empty():
		line(details,"No matching definitions.",GOLD)
		return []
	offset=clampi(offset,0,(matches_list.size()-1)/PAGE_SIZE*PAGE_SIZE)
	if matches_list.size()>PAGE_SIZE:
		var h := row(details)
		button(h,"Previous",show_offset.bind(offset-PAGE_SIZE)).disabled=offset==0
		line(h,"%d – %d of %d"%[offset+1,mini(offset+PAGE_SIZE,matches_list.size()),matches_list.size()],ACCENT)
		button(h,"Next",show_offset.bind(offset+PAGE_SIZE)).disabled=offset+PAGE_SIZE>=matches_list.size()
	return matches_list.slice(offset,offset+PAGE_SIZE)

func roster() -> void:
	line(details,"Include a unit or building, set its starting count and optionally require level 1 of an upgrade.")
	var bar := row(details)
	line(bar,"OBJECT",ACCENT,201)
	line(bar,"START",ACCENT,108)
	line(bar,"UNLOCK WITH",ACCENT,192)
	line(bar,"PRODUCED BY",ACCENT)
	var options := {-1:"No research"}
	for u in draft.upgrades:
		options[u.id]="%s  #%d"%[u.name,u.id]
	var types: Array=draft.types.filter(func(t): return t.id!=0 or selected.hq==0)
	for t in page_rows(types):
		var id: int=t.id
		var m := Factions.member(selected,id)
		var special: bool=id==selected.hq or id==selected.worker
		var h := row(details)
		var box := CheckBox.new()
		box.custom_minimum_size.x=201
		box.clip_text=true
		box.text=t.name
		box.tooltip_text="%s  #%d"%[t.name,id]
		box.disabled=special
		box.button_pressed=not m.is_empty()
		h.add_child(box)
		var n := number(h,0 if m.is_empty() else m[1],0,12,set_member_value.bind(id,1))
		n.editable=not m.is_empty() and not special and t.role<2
		var gate := menu(h,options,-1 if m.is_empty() else m[2],set_member_value.bind(id,2),192)
		gate.disabled=m.is_empty() or special or t.producer<0
		var maker := Factions.producer(selected,t)
		var origin: String="Starting HQ" if id==selected.hq else "Placement only" if maker<0 else "Worker" if maker==7 else db.get(maker,{}).get("name","Factory #"+str(maker))
		if t.requires>=0 and not special:
			origin+="  ·  Needs "+db.get(Factions.site(selected,t.requires),{}).get("name","#"+str(t.requires))
		line(h,origin)
		rows[id]={"check":box,"count":n,"gate":gate}
		box.toggled.connect(toggle_member.bind(id))
	line(details,"Set supply, refineries and builder behavior on the Construction tab.")

func toggle_member(enabled: bool,id: int) -> void:
	if enabled:
		selected.members.append([id,0,-1])
	else:
		selected.members.erase(Factions.member(selected,id))
	var saved := scroll.scroll_vertical
	render()
	scroll.set_deferred("scroll_vertical",saved)

func set_member_value(value: int,id: int,index: int) -> void:
	var m := Factions.member(selected,id)
	if m.is_empty():
		return
	m[index]=value
	if index==2 and value>=0 and value not in selected.research:
		selected.research.append(value)
	summary()

func technology() -> void:
	line(details,"Choose the research this race can perform. F6 defines each lab, prerequisite and bonus.")
	if draft.upgrades.is_empty():
		line(details,"No upgrades yet. Create an upgrade in F6 or add a starter kit.",GOLD)
		return
	for u in page_rows(draft.upgrades):
		var box := CheckBox.new()
		box.text="%s    ·    #%d    ·    %s +%d    ·    %d M  %d G"%[u.name,u.id,Catalog.EFFECTS[u.effect],u.amount,u.cost,u.gas]
		box.button_pressed=u.id in selected.research
		box.toggled.connect(toggle_research.bind(u.id))
		details.add_child(box)
		rows[u.id]={"check":box}
		var lab: String=db.get(Factions.site(selected,u.researcher),{}).get("name","Factory #"+str(u.researcher))
		var need: String=tech.get(u.after,{}).get("name","None")
		var target: String=db.get(u.target,Catalog.find(draft.weapons,u.target)).get("name","")
		var building: String=db.get(Factions.site(selected,u.requires),{}).get("name","None")
		line(details,"      Lab   %s      ·      Affects   %s      ·      Levels   %d"%[lab,target,u.levels])
		line(details,"      Requires   %s      ·      Prior research   %s"%[building,need])
		var gates := PackedStringArray()
		for m in selected.members:
			if m[2]==u.id:
				gates.append(db[m[0]].name)
		if not gates.is_empty():
			line(details,"      Unlocks   "+", ".join(gates),ACCENT)

func toggle_research(enabled: bool,id: int) -> void:
	if enabled:
		selected.research.append(id)
	else:
		selected.research.erase(id)
	summary()

func apply_draft() -> void:
	preload("res://project_features.gd").refresh(draft)
	var issue := resource_problem()
	if issue=="":
		issue=Factions.problem(draft)
	if issue!="":
		status.text=issue
		return
	var result := Catalog.overlay(draft,dimensions.x,dimensions.y) if scenario else Model.validate(draft)
	if result.is_empty() or JSON.stringify(result,"\t").to_utf8_buffer().size()>Catalog.LIMIT:
		status.text="Check race limits, production requirements and the 8 MiB file budget."
		return
	hide()
	applied.emit(result)

func add_vesper() -> void:
	if not room(10):
		return
	var title_text := fresh_name("Vesper")
	var f := Kit.create(draft)
	f.name=title_text
	if not scenario and -1 in draft.assignments:
		draft.assignments[draft.assignments.find(-1)]=f.id
	page=4
	refresh(draft.factions.size()-1)

func copy_tree() -> void:
	if selected.is_empty() or not room(1):
		return
	if Kit.independent(draft,selected,fresh_name(selected.name.left(11)+" copy")).is_empty():
		status.text="No space for a complete copy."
		return
	refresh(draft.factions.size()-1)

func set_rule(value: Variant,key: String) -> void:
	var opts: Dictionary=selected.get("rules",Factions.Extensions.DEFAULTS).duplicate()
	opts[key]=value
	if opts==Factions.Extensions.DEFAULTS:
		selected.erase("rules")
	else:
		selected.rules=opts
	summary()

func construction_page() -> void:
	var opts: Dictionary=selected.get("rules",Factions.Extensions.DEFAULTS)
	line(details,"CONSTRUCTION AND SUPPLY",ACCENT)
	var choices := {"method":{},"terrain":{},"supply":{109:"Standard depot"},"refinery":{110:"Standard refinery"},"soldier":{-1:"Rotate through roster"}}
	for i in 3:
		choices.method[i]=Factions.Extensions.METHODS[i]
		choices.terrain[i]=Factions.Extensions.TERRAIN[i]
	for m in selected.members:
		var t: Dictionary=db[m[0]]
		if t.id in [selected.hq,selected.worker]:
			continue
		var label := "%s   #%d"%[t.name,t.id]
		choices["refinery" if t.role>=2 else "soldier"][t.id]=label
		if t.capacity:
			choices.supply[t.id]=label
	var labels := {"method":"Builder","terrain":"Building sites","supply":"Supply source","refinery":"Gas collector","soldier":"CPU attacker"}
	for k in labels:
		var h := row(details)
		line(h,labels[k],DIM,170)
		inputs[k]=menu(h,choices[k],opts[k],set_rule.bind(k),280)
	var cap_row := row(details)
	line(cap_row,"Supply limit",DIM,170)
	inputs.cap=number(cap_row,opts.cap,1,200,set_rule.bind("cap"))
	var finish := CheckBox.new()
	finish.text="Require the final research level for roster unlocks"
	finish.button_pressed=opts.finish
	finish.toggled.connect(set_rule.bind("finish"))
	details.add_child(finish)
	button(details,"Link roster producers in shared F6 objects",link_producers)
	line(details,"Choose roles from the roster. Supply and gas must be available without research or gas.")
	line(details,"Mobile supply trains at HQ. Power needs a supply building. Creep extends seven tiles from HQ.")

func link_producers() -> void:
	# Building producer 7 is the generic worker alias resolved per team.
	for m in selected.members:
		var t: Dictionary=db[m[0]]
		if t.id==selected.hq or t.id<Catalog.FIRST:
			continue
		if t.id==selected.worker or (t.role<2 and t.producer<0):
			t.producer=selected.hq
		elif t.role>=2:
			t.producer=7
	render()

func sync_standard() -> void:
	if standard!=Harvest.standard(scenario):
		economy().standard=standard
	elif draft.has("economy"):
		draft.economy.erase("standard")
		if draft.economy==Harvest.DEFAULT:
			draft.erase("economy")
	preload("res://project_features.gd").refresh(draft)

func harvest_owner() -> Dictionary:
	return standard if selected.is_empty() else selected

func edit_start(value: int,key: String) -> void:
	harvest_owner()[key]=value
	summary()

func resource_problem() -> String:
	var taken := ["ore","mineral","minerals","gas","vespene","vespene gas"]
	for r in Harvest.extra(draft):
		if r.name.strip_edges()=="" or r.name.to_lower() in taken:
			return "Give every resource a unique name."
		taken.append(r.name.to_lower())
	return ""

func economy() -> Dictionary:
	if not draft.has("economy"):
		draft.economy=Harvest.DEFAULT.duplicate(true)
	return draft.economy

func choose_resource(id: int) -> void:
	resource_id=id
	cost_id=-1
	render()

func new_resource() -> void:
	if Harvest.extra(draft).size()>=Harvest.MAX_EXTRA or draft.next_id>Catalog.LAST:
		status.text="This map has no remaining resource slots."
		return
	var id: int=draft.next_id
	draft.next_id+=1
	var items: Array=economy().extra
	var names := Harvest.names(draft).values().map(func(v): return v.to_lower())
	var label := "Crystal"
	var i := 1
	while label.to_lower() in names:
		i+=1
		label="Crystal "+str(i)
	items.append({"id":id,"name":label,"stock":1000,"tint":items.size(),"nodes":[]})
	choose_resource(id)
	inputs.resource_name.grab_focus()
	inputs.resource_name.select_all()

func confirm_removal() -> void:
	if Catalog.Triggers.uses(draft,resource_id):
		status.text="Remove references to this resource in F12 first."
		return
	removal.dialog_text="Remove %s, its deposits, costs and gathering rules for every race?"%Harvest.names(draft)[resource_id]
	removal.popup_centered()

func remove_resource() -> void:
	if resource_id<2 or Catalog.Triggers.uses(draft,resource_id):
		return
	for f in draft.get("factions",[])+[standard]:
		if f.has("harvest"):
			f.harvest=f.harvest.filter(func(row): return row.id!=resource_id)
			if f.harvest.is_empty():
				f.erase("harvest")
	var data := economy()
	data.extra.erase(Catalog.find(data.extra,resource_id))
	if data==Harvest.DEFAULT:
		draft.erase("economy")
	choose_resource(0)

func rename_resource(value: String) -> void:
	var item := Catalog.find(Harvest.extra(draft),resource_id)
	item.name=value.strip_edges()
	inputs.resource.set_item_text(inputs.resource.selected,item.name)
	summary()

func store_rule(rule: Dictionary) -> void:
	var rules: Array=harvest_owner().get_or_add("harvest",[])
	var old := Catalog.find(rules,resource_id)
	if not old.is_empty():
		rules.erase(old)
	if rule!=Harvest.defaults(resource_id):
		rules.append(rule)
	if rules.is_empty():
		harvest_owner().erase("harvest")
	summary()

func edit_harvest(value: int,key: String) -> void:
	var rule := Harvest.lookup(harvest_owner(),resource_id).duplicate(true)
	rule[key]=value
	store_rule(rule)

func reset_harvest() -> void:
	var rule := Harvest.lookup(harvest_owner(),resource_id).duplicate(true)
	var restored := Harvest.defaults(resource_id)
	restored.costs=rule.costs
	restored.start=rule.start
	store_rule(restored)
	render()

func edit_stock(value: int) -> void:
	if resource_id>=2:
		Catalog.find(economy().extra,resource_id).stock=value
	else:
		economy()["ore" if resource_id==0 else "gas"]=value
	if draft.economy==Harvest.DEFAULT:
		draft.erase("economy")
	summary()

func set_cost(value: int) -> void:
	var rule := Harvest.lookup(harvest_owner(),resource_id).duplicate(true)
	rule.costs=rule.costs.filter(func(pair): return pair[0]!=cost_id)
	if value>0:
		rule.costs.append([cost_id,value])
	store_rule(rule)

func current_cost() -> int:
	for pair in Harvest.lookup(harvest_owner(),resource_id).costs:
		if pair[0]==cost_id:
			return pair[1]
	return 0

func select_cost(id: int) -> void:
	cost_id=id
	inputs.price.set_value_no_signal(current_cost())

func harvesting_page() -> void:
	var names := Harvest.names(draft)
	if not names.has(resource_id):
		resource_id=0
	var rule := Harvest.lookup(harvest_owner(),resource_id)
	var data: Dictionary=draft.get("economy",Harvest.DEFAULT)
	var bar := row(details)
	inputs.resource=menu(bar,names,resource_id,choose_resource,200)
	button(bar,"+ Add resource",new_resource).disabled=data.extra.size()>=Harvest.MAX_EXTRA
	button(bar,"Remove",confirm_removal).disabled=resource_id<2
	button(bar,"Reset gathering",reset_harvest)
	line(details,"MAP SETTINGS    /    Shared by all teams",ACCENT)
	var h := row(details)
	var stock: int=data.ore if resource_id==0 else data.gas
	if resource_id>=2:
		var r := Catalog.find(data.extra,resource_id)
		stock=r.stock
		var title_edit := LineEdit.new()
		title_edit.text=r.name
		title_edit.max_length=16
		title_edit.custom_minimum_size.x=162
		title_edit.text_changed.connect(rename_resource)
		h.add_child(title_edit)
		inputs.resource_name=title_edit
		var palette := {}
		for i in Harvest.COLORS.size():
			palette[i]=Harvest.COLOR_NAMES[i]
		inputs.tint=menu(h,palette,r.tint,func(i): r.tint=i,112)
		button(h,"Place deposits (%d)"%r.nodes.size(),place_nodes)
	line(h,"Per deposit",DIM,90)
	inputs.stock=number(h,stock,1,999999,edit_stock)
	if resource_id<2:
		line(h,"Explicit CHK quantities take priority." if scenario else "Use the Ore or Gas brush to place deposits.")
	var owner := harvest_owner()
	var label: String=owner.get("name","Map default")
	line(details,"GATHERING    /    "+label,ACCENT)
	var labels := {"load":"Units per trip","ticks":"Ticks per trip","auto":"Auto workers","tail":"Depleted gas","start":"Starting stock"}
	for keys in [["load","ticks"],["auto","tail" if resource_id==1 else "start"]]:
		h=row(details)
		for k in keys:
			line(h,labels[k],DIM,132)
			if k=="start" and resource_id<2:
				inputs.start=number(h,owner.minerals,0,99999,edit_start.bind("minerals"))
			else:
				inputs[k]=number(h,rule[k],1 if k=="ticks" else 0,Harvest.LIMITS[k],edit_harvest.bind(k))
	if resource_id==1:
		h=row(details)
		line(h,"Starting stock",DIM,132)
		inputs.start=number(h,owner.gas,0,99999,edit_start.bind("gas"))
	line(details,"24 ticks = 1 second of gathering. Travel is extra. Set units per trip to 0 to disable harvesting.")
	line(details,"Auto workers limits automatic assignments per deposit. Set 0 for manual orders only.")
	if resource_id==1:
		line(details,"Gas needs a completed refinery. Depleted gas is the yield per trip once the geyser runs dry.")
	if resource_id<2:
		return
	line(details,"ADDITIONAL COSTS    /    "+label,ACCENT)
	var targets := {}
	for id in db:
		if selected.is_empty() or not Factions.member(selected,id).is_empty():
			targets[id]="%s   #%d"%[db[id].name,id]
	for id in tech:
		if selected.is_empty() or id in selected.research:
			targets[id]="Research   "+tech[id].name
	for pair in rule.costs:
		if not targets.has(pair[0]):
			targets[pair[0]]="Removed from roster   #"+str(pair[0])
	if targets.is_empty():
		line(details,"Add F6 objects to assign extra costs.")
		return
	if not targets.has(cost_id):
		cost_id=targets.keys()[0]
	h=row(details)
	inputs.target=menu(h,targets,cost_id,select_cost,300)
	line(h,"Cost per order",DIM,128)
	inputs.price=number(h,current_cost(),0,99999,set_cost)
	line(details,"Costs apply alongside F6 minerals and gas. Use 0 to remove the selected cost.")

func place_nodes() -> void:
	pending=draft.duplicate(true)
	var r := Catalog.find(Harvest.extra(pending),resource_id)
	placement.title="Place deposits   /   "+r.name
	board.setup(pending,map_source)
	board.step={"advance":1}
	board.queue_redraw()
	placement_note.text="%d deposits"%r.nodes.size()
	placement.popup_centered()

func paint_node(p: Vector2i,erase: bool) -> void:
	var r := Catalog.find(Harvest.extra(pending),resource_id)
	var xy := [p.x,p.y]
	if erase:
		r.nodes.erase(xy)
	else:
		for dot in board.dots:
			if dot[1]==p:
				placement_note.text="Choose an unoccupied tile."
				return
		if (not scenario and pending.tiles[p.x+p.y*dimensions.x]!=0) or not Harvest.node_at(pending,p).is_empty():
			placement_note.text="Choose a free field tile."
			return
		var count := 0
		for item in Harvest.extra(pending):
			count+=item.nodes.size()
		if count>=Harvest.MAX_NODES:
			placement_note.text="The map already has %d custom deposits."%count
			return
		r.nodes.append(xy)
	placement_note.text="%d deposits    /    Last tile (%d, %d)"%[r.nodes.size(),p.x,p.y]
	board.queue_redraw()

func keep_nodes() -> void:
	var r := Catalog.find(Harvest.extra(pending),resource_id)
	Catalog.find(Harvest.extra(draft),resource_id).nodes=r.nodes.duplicate(true)
	render()
