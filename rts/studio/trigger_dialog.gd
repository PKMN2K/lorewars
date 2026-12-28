# SPDX-License-Identifier: MIT
extends ConfirmationDialog

signal applied(data: Dictionary)
const Model := preload("res://model.gd")
const Catalog := preload("res://catalog.gd")
const Defs := preload("res://trigger_defs.gd")
const MapPicker := preload("res://trigger_map.gd")
const Features := preload("res://project_features.gd")
const ACCENT := Color("6fe3c1")
const GOLD := Color("ffcd86")
const DIM := Color("afc6d6")
const PRESETS := ["Message","Briefing","Timed wave","Reach an area","Survive for 60s","Lose headquarters"]
const HELP := {"start":"Checked once before the first tick.","after":"Checked once at this time. Failed conditions skip it.",
	"every":"First check after one full interval. Repeats until the match ends.",
	"when":"Runs once, as soon as the conditions pass.",
	"edge":"Runs again only after the conditions become false, then true."}

var doc := {}
var mission := {}
var scenario := false
var kinds := {}
var mobile := {}
var tech := {}
var resources := {}
var current := -1
var group := "actions"
var index := -1
var rule_list := ItemList.new()
var preset := OptionButton.new()
var end_mode := OptionButton.new()
var middle := VBoxContainer.new()
var inspector := VBoxContainer.new()
var board := MapPicker.new()
var lists := {}
var count: Label
var status: Label
var inputs := {}
var title_box: LineEdit
var timing: SpinBox
var tools := []
var add: Button

func clear(parent: Control) -> void:
	for child in parent.get_children():
		parent.remove_child(child)
		child.queue_free()

func label(parent: Control,value: String,color:=DIM,width:=0) -> Label:
	var node := Label.new()
	node.text=value
	node.tooltip_text=value
	node.clip_text=true
	node.add_theme_color_override("font_color",color)
	node.add_theme_font_size_override("font_size",14)
	if width:
		node.custom_minimum_size.x=width
	else:
		node.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	parent.add_child(node)
	return node

func hint(parent: Control,value: String) -> Label:
	var l := label(parent,value)
	l.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	return l

func row(parent: Control) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation",6)
	parent.add_child(h)
	return h

func button(parent: Control,value: String,fn: Callable) -> Button:
	var b := Button.new()
	b.text=value
	b.add_theme_font_size_override("font_size",14)
	b.pressed.connect(fn)
	b.mouse_default_cursor_shape=Control.CURSOR_POINTING_HAND
	b.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	parent.add_child(b)
	return b

func options(parent: Control,box: OptionButton,items: Dictionary,value: Variant,fn: Callable) -> OptionButton:
	box.fit_to_longest_item=false
	box.clip_text=true
	box.add_theme_font_size_override("font_size",14)
	box.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	for key in items:
		box.add_item(items[key])
		box.set_item_metadata(box.item_count-1,key)
		if key==value:
			box.select(box.item_count-1)
	box.item_selected.connect(func(i): fn.call(box.get_item_metadata(i)))
	parent.add_child(box)
	return box

func numbered(items: Array) -> Dictionary:
	var out := {}
	for i in items.size():
		out[i]=items[i]
	return out

func spin(parent: Control,value: int,lim: Array,fn: Callable) -> SpinBox:
	var field := SpinBox.new()
	field.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	field.min_value=lim[0]
	field.max_value=lim[1]
	field.value=value
	field.value_changed.connect(func(v): fn.call(int(v)))
	parent.add_child(field)
	return field

func line_edit(parent: Control,value: String,limit: int,fn: Callable) -> LineEdit:
	var field := LineEdit.new()
	field.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	field.max_length=limit
	field.text=value
	field.text_changed.connect(fn)
	field.text_submitted.connect(func(_s): field.release_focus())
	parent.add_child(field)
	return field

func _ready() -> void:
	title="LoreWars   /   Trigger Editor"
	min_size=Vector2i(1170,642)
	dialog_hide_on_ok=false
	ok_button_text="Apply triggers"
	confirmed.connect(apply_draft)
	var bg := StyleBoxFlat.new()
	bg.bg_color=Color("11202c")
	bg.set_content_margin_all(12)
	add_theme_stylebox_override("panel",bg)
	var main := VBoxContainer.new()
	add_child(main)
	var body := row(main)
	body.add_theme_constant_override("separation",16)
	body.size_flags_vertical=Control.SIZE_EXPAND_FILL
	var nav := VBoxContainer.new()
	nav.custom_minimum_size.x=244
	nav.add_theme_constant_override("separation",8)
	body.add_child(nav)
	count=label(nav,"TRIGGERS",ACCENT)
	rule_list.size_flags_vertical=Control.SIZE_EXPAND_FILL
	rule_list.add_theme_font_size_override("font_size",14)
	rule_list.item_selected.connect(select_rule)
	nav.add_child(rule_list)
	var bar := row(nav)
	tools=[button(bar,"Up",move_rule.bind(-1)),button(bar,"Down",move_rule.bind(1)),
		button(bar,"Copy",copy_rule),button(bar,"Delete",remove_rule)]
	label(nav,"NEW TRIGGER",ACCENT)
	options(nav,preset,numbered(PRESETS),0,func(_n): pass)
	add=button(nav,"+ Add trigger",new_rule)
	nav.add_child(HSeparator.new())
	label(nav,"MATCH ENDS",ACCENT)
	options(nav,end_mode,{0:"Skirmish or trigger",1:"Triggers only"},0,func(i): mission.scripted=bool(i))
	hint(nav,"Triggers run from top to bottom. The first Victory or Defeat ends play.")
	middle.custom_minimum_size.x=430
	middle.add_theme_constant_override("separation",7)
	body.add_child(middle)
	var right := VBoxContainer.new()
	right.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	body.add_child(right)
	label(right,"STEP SETTINGS",ACCENT)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical=Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
	right.add_child(scroll)
	inspector.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	inspector.add_theme_constant_override("separation",7)
	scroll.add_child(inspector)
	board.custom_minimum_size.y=192
	board.clip_contents=true
	board.picked.connect(pick_point)
	right.add_child(board)
	main.add_child(HSeparator.new())
	status=label(main,"")

func notice(value: String,color:=DIM) -> void:
	status.text=value
	status.tooltip_text=value
	status.add_theme_color_override("font_color",color)

func open_draft(source: Dictionary,map=null) -> void:
	doc=source.duplicate(true)
	mission=doc.get("mission",{"rules":[],"scripted":false})
	scenario=map!=null
	board.setup(doc,map)
	kinds=Defs.choices(doc,scenario,false)
	mobile=Defs.choices(doc,scenario,true)
	resources=preload("res://harvest_defs.gd").names(doc)
	tech.clear()
	for u in doc.upgrades:
		tech[u.id]=u.name
	end_mode.select(int(mission.scripted))
	refresh(0)
	notice("Desktop scenario triggers are stored in Save patch." if scenario else "F5 playtests your changes after Apply. Save the project to keep them.")
	popup_centered()

func entry(op: String) -> Dictionary:
	var values := {"resource":0,"team":-1 if scenario else 0,"cmp":0,"count":1,"seconds":10,"level":1,
		"duration":5,"slot":1,"text":"New objective" if op=="objective" else "New message",
		"x":board.dims.x/2,"y":board.dims.y/2,"radius":2,"advance":0,
		"tx":board.dims.x/4,"ty":board.dims.y/2,"state":1,"amount":100,"minerals":50,"gas":0,
		"kind":mobile.keys().front() if op=="spawn" and not mobile.is_empty() else -1,
		"tech":tech.keys().front() if not tech.is_empty() else -1}
	var result := {"op":op}
	for key in Defs.FIELDS[op]:
		result[key]=values[key]
	return result

func available(op: String) -> bool:
	if op=="spawn" and mobile.is_empty():
		notice("Create a mobile unit in F6 before adding reinforcements.",GOLD)
		return false
	if op=="upgrade" and tech.is_empty():
		notice("Create an upgrade in F6 before testing research.",GOLD)
		return false
	return true

func new_rule() -> void:
	if mission.rules.size()>=Defs.MAX_RULES:
		return
	var r := Defs.rule(PRESETS[preset.selected]+" "+str(mission.rules.size()+1))
	match preset.selected:
		1: r.actions=[entry("objective"),entry("message")]
		2:
			if not available("spawn"): return
			r.event="after"
			var wave := entry("spawn")
			wave.merge({"team":1,"count":3,"advance":1,"x":board.dims.x*3/4},true)
			r.actions=[wave]
		3:
			r.event="when"
			r.conditions=[entry("area")]
			r.actions=[entry("complete"),entry("give")]
		4:
			r.event="after"
			r.seconds=60
			r.actions=[entry("win")]
		5:
			r.event="when"
			r.conditions=[entry("units").merged({"kind":-4,"cmp":1,"count":0},true)]
			r.actions=[entry("lose")]
	mission.rules.append(r)
	refresh(mission.rules.size()-1)

func copy_rule() -> void:
	if current<0 or mission.rules.size()>=Defs.MAX_RULES: return
	var copy: Dictionary=mission.rules[current].duplicate(true)
	copy.name=copy.name.left(33)+" (copy)"
	mission.rules.insert(current+1,copy)
	refresh(current+1)

func move_rule(delta: int) -> void:
	var dest := current+delta
	if current>=0 and dest>=0 and dest<mission.rules.size():
		mission.rules.insert(dest,mission.rules.pop_at(current))
		refresh(dest)

func remove_rule() -> void:
	if current>=0:
		mission.rules.remove_at(current)
		if mission.rules.is_empty():
			end_mode.select(0)
			mission.scripted=false
		refresh(current)

func rule_name(i: int) -> String:
	var r: Dictionary=mission.rules[i]
	return "%02d   %s%s"%[i+1,"" if r.enabled else "Off · ",r.name]

func refresh(i: int) -> void:
	rule_list.clear()
	for n in mission.rules.size():
		rule_list.add_item(rule_name(n))
	count.text="TRIGGERS    /    %d OF %d"%[mission.rules.size(),Defs.MAX_RULES]
	add.disabled=mission.rules.size()>=Defs.MAX_RULES
	select_rule(mini(i,mission.rules.size()-1))

func select_rule(i: int) -> void:
	current=i
	clear(middle)
	lists.clear()
	tools[0].disabled=i<1
	tools[1].disabled=i<0 or i==mission.rules.size()-1
	tools[2].disabled=i<0 or add.disabled
	tools[3].disabled=i<0
	if i<0:
		label(middle,"BUILD A MISSION",ACCENT)
		hint(middle,"Choose a starting trigger on the left and click + Add trigger. Start with Briefing to display an objective.")
		hint(middle,"Add a timed wave or an area condition. Use Triggers only for a custom ending and add Victory and Defeat actions.")
		inspect_step("actions",-1)
		return
	rule_list.select(i)
	rule_list.ensure_current_is_visible()
	var r: Dictionary=mission.rules[i]
	var title_row := row(middle)
	title_box=line_edit(title_row,r.name,40,func(value): r.name=value; rule_list.set_item_text(i,rule_name(i)))
	var enabled := CheckBox.new()
	enabled.text="Enabled"
	enabled.button_pressed=r.enabled
	enabled.toggled.connect(func(on): r.enabled=on; rule_list.set_item_text(i,rule_name(i)))
	title_row.add_child(enabled)
	label(middle,"EVENT",ACCENT)
	var event_row := row(middle)
	options(event_row,OptionButton.new(),Defs.EVENTS,r.event,set_event)
	if r.event in ["after","every"]:
		timing=spin(event_row,r.seconds,[1,86400],func(v): r.seconds=v)
		timing.suffix="sec"
		timing.size_flags_horizontal=Control.SIZE_SHRINK_END
		timing.custom_minimum_size.x=138
	hint(middle,HELP[r.event])
	for key in ["conditions","actions"]:
		var bar := row(middle)
		label(bar,key.to_upper(),ACCENT)
		if key=="conditions":
			options(bar,OptionButton.new(),{0:"All pass",1:"Any pass"},int(r.any),func(n): r.any=bool(n))
		button(bar,"+ Add",add_step.bind(key)).disabled=r[key].size()>=Defs.MAX_ROWS
		var list := ItemList.new()
		list.size_flags_vertical=Control.SIZE_EXPAND_FILL
		list.custom_minimum_size.y=74
		list.add_theme_font_size_override("font_size",14)
		list.item_selected.connect(func(n): inspect_step(key,n))
		lists[key]=list
		middle.add_child(list)
		for step in r[key]:
			list.add_item(summary(step))
	inspect_step("actions",0 if not r.actions.is_empty() else -1)

func set_event(value: String) -> void:
	var r: Dictionary=mission.rules[current]
	r.event=value
	if value in ["edge","when"] and r.conditions.is_empty():
		r.conditions.append(entry("units"))
	select_rule(current)
	if value in ["edge","when"]:
		inspect_step("conditions",0)

func add_step(key: String) -> void:
	var rows: Array=mission.rules[current][key]
	if rows.size()>=Defs.MAX_ROWS: return
	var n := rows.size()
	if key=="actions" and n and rows.back().op in ["win","lose"]:
		n-=1
	rows.insert(n,entry("units" if key=="conditions" else "message"))
	select_rule(current)
	inspect_step(key,n)

func teams() -> Dictionary:
	if not scenario:
		return {0:"Blue",1:"Red CPU"}
	var result := {-1:"Player"}
	for i in 8:
		result[i]="Owner %d"%i
	return result

func summary(a: Dictionary) -> String:
	var name_: String=Defs.ACTIONS.get(a.op,Defs.CONDITIONS.get(a.op,""))
	var team: String=teams().get(a.get("team",-2),"")
	var cmp: String=["≥","=","≤"][a.get("cmp",0)]
	match a.op:
		"units","area","lost":
			var what: String=kinds.get(a.kind,"?")
			var extra := " near %d, %d"%[a.x,a.y] if a.op=="area" else " lost" if a.op=="lost" else ""
			return "%s · %s%s %s %d"%[team,what,extra,cmp,a.count]
		"balance": return "%s · %s %s %d"%[team,resources[a.resource],cmp,a.amount]
		"grant": return "%s · +%d %s"%[team,a.amount,resources[a.resource]]
		"minerals","gas": return "%s · %s %s %d"%[team,name_,cmp,a.amount]
		"upgrade": return "%s · %s %s %d"%[team,tech.get(a.tech,"?"),cmp,a.level]
		"elapsed": return "Time %s %d s"%[cmp,a.seconds]
		"spawn": return "%s · %d × %s at %d, %d"%[team,a.count,kinds.get(a.kind,"?"),a.x,a.y]
		"give": return "%s · +%d minerals, +%d gas"%[team,a.minerals,a.gas]
		"switch","flag": return "Switch %d · %s"%[a.slot,"On" if a.state else "Off"]
		"ping": return "Ping %d, %d"%[a.x,a.y]
		"message": return "Message · "+a.text
		"objective": return "Objective %d · %s"%[a.slot,a.text]
		"complete": return "Complete objective %d"%a.slot
	return name_

func edit_step(op: String) -> void:
	if available(op):
		var rows: Array=mission.rules[current][group]
		if rows[index].op!=op:
			rows[index]=entry(op)
		lists[group].set_item_text(index,summary(rows[index]))
	inspect_step(group,index)

func move_step(delta: int) -> void:
	var rows: Array=mission.rules[current][group]
	var dest := index+delta
	if dest<0 or dest>=rows.size(): return
	rows.insert(dest,rows.pop_at(index))
	var key := group
	select_rule(current)
	inspect_step(key,dest)

func delete_step() -> void:
	var key := group
	var rows: Array=mission.rules[current][key]
	rows.remove_at(index)
	var dest := mini(index,rows.size()-1)
	select_rule(current)
	inspect_step(key,dest)

func set_value(v: Variant,key: String) -> void:
	var a: Dictionary=mission.rules[current][group][index]
	a[key]=v
	lists[group].set_item_text(index,summary(a))
	board.queue_redraw()
	if key=="advance":
		inspect_step(group,index)

func pick_point(p: Vector2i,target: bool) -> void:
	var prefix := "t" if target else ""
	inputs[prefix+"x"].value=p.x
	inputs[prefix+"y"].value=p.y

func inspect_step(key: String,n: int) -> void:
	group=key
	index=n
	clear(inspector)
	inputs.clear()
	board.hide()
	board.step={}
	board.target_mode=false
	for k in lists:
		lists[k].deselect_all()
	if n<0:
		hint(inspector,"Select a condition or action to edit it. Conditions decide whether a trigger runs. Actions run in list order.")
		return
	var list: ItemList=lists[key]
	list.select(n)
	list.ensure_current_is_visible()
	var rows: Array=mission.rules[current][group]
	var a: Dictionary=rows[n]
	var bar := row(inspector)
	var ops := Defs.ACTIONS if key=="actions" else Defs.CONDITIONS
	options(bar,OptionButton.new(),ops,a.op,edit_step)
	var order := row(inspector)
	button(order,"Up",move_step.bind(-1)).disabled=n==0
	button(order,"Down",move_step.bind(1)).disabled=n==rows.size()-1
	button(order,"Remove",delete_step)
	var menus := {"resource":resources,"team":teams(),"kind":mobile if a.op=="spawn" else kinds,"tech":tech,
		"cmp":numbered(Defs.COMPARISONS),"state":{0:"Off",1:"On"},"advance":{0:"No order",1:"Attack-move"}}
	for field in Defs.FIELDS[a.op]:
		if field in ["x","y","tx","ty"]: continue
		var h := row(inspector)
		label(h,Defs.NAMES[field],DIM,138)
		var fn := set_value.bind(field)
		if menus.has(field):
			inputs[field]=options(h,OptionButton.new(),menus[field],a[field],fn)
		elif field=="text":
			inputs[field]=line_edit(h,a.text,96,fn)
		else:
			inputs[field]=spin(h,a[field],Defs.bounds(a.op,field,board.dims,scenario),fn)
	if a.has("x"):
		board.step=a
		board.show()
		board.queue_redraw()
		if a.get("advance",0):
			options(row(inspector),OptionButton.new(),{0:"Arrival",1:"Target"},0,func(v): board.target_mode=bool(v))
		for prefix in ["","t"]:
			if prefix=="t" and not a.get("advance",0): continue
			var h := row(inspector)
			label(h,"Target" if prefix=="t" else "Position",DIM,75)
			for axis in ["x","y"]:
				var field: String=prefix+axis
				inputs[field]=spin(h,a[field],Defs.bounds(a.op,field,board.dims,scenario),set_value.bind(field))
				inputs[field].prefix=axis.to_upper()
		var text := "Click to place. Right-click sets the red target." if a.get("advance",0) else "Click the map to choose a tile."
		hint(inspector,text+(" Grid shows unit positions." if scenario else ""))
	elif a.op in ["win","lose"]:
		hint(inspector,"Ends the match immediately. Keep this action last.")
	elif a.op in ["message","objective"]:
		hint(inspector,"Up to 96 characters. "+("An objective stays visible until replaced in the same slot." if a.op=="objective" else "Messages expire in simulation time."))
	elif a.op in ["switch","flag"]:
		hint(inspector,"Switches start off. Set a switch in one trigger to control another.")
	elif a.op=="complete":
		hint(inspector,"Marks the current objective in this slot as complete.")

func apply_draft() -> void:
	var ending := false
	for i in mission.rules.size():
		var r: Dictionary=mission.rules[i]
		var why := ""
		if not Defs.valid_text(r.name,40):
			why="Enter a name."
		elif r.event in ["edge","when"] and r.conditions.is_empty():
			why="Add a condition or choose a timed event."
		elif r.actions.is_empty():
			why="Add at least one action."
		for j in r.actions.size():
			var a: Dictionary=r.actions[j]
			if a.has("text") and not Defs.valid_text(a.text,96):
				why="Enter text for action %d."%(j+1)
			if a.op in ["win","lose"]:
				ending=ending or r.enabled
				if j!=r.actions.size()-1: why="Move Victory or Defeat to the end."
		if why!="":
			notice("Trigger %d   /   %s"%[i+1,why],GOLD)
			select_rule(i)
			return
	if mission.scripted and not ending:
		notice("Triggers only needs an enabled Victory or Defeat action.",GOLD)
		return
	if mission.rules.is_empty():
		doc.erase("mission")
	else:
		doc.mission=mission
	Features.refresh(doc)
	var clean := Catalog.overlay(doc,board.dims.x,board.dims.y) if scenario else Model.validate(doc)
	if clean.is_empty():
		notice("Check unit references, amounts and tile positions before applying.",GOLD)
		return
	if JSON.stringify(clean,"\t").to_utf8_buffer().size()>Catalog.LIMIT:
		notice("The project exceeds 8 MiB. Reduce its size before applying.",GOLD)
		return
	hide()
	applied.emit(clean)
