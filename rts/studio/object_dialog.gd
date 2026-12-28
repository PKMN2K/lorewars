# SPDX-License-Identifier: MIT
# All tabs share one draft. Apply validates and emits one undoable edit.
extends ConfirmationDialog

signal applied(data: Dictionary,id: int,owner: int)
const SpriteDialog := preload("res://sprite_dialog.gd")
const Sprites := preload("res://sprites.gd")
var art_dialog: SpriteDialog
var art_button: Button
const Catalog := preload("res://catalog.gd")
const Model := preload("res://model.gd")
const Skills := preload("res://ability_defs.gd")
const EffectList := preload("res://effect_list.gd")
var effects: EffectList
var presets := MenuButton.new()
const PAGES := ["Units","Buildings","Weapons","Upgrades","Abilities"]
const SINGULAR := ["Unit","Building","Weapon","Upgrade","Ability"]
const GROUPS := ["Starter objects","Custom objects","Map templates"]
const ACCENT := Color("6fe3c1")
const DIM := Color("9fb7c8")
const WARN := Color("ffd080")
const INK := Color("11202c")
const PANEL := Color("203544")
var draft := {}
var original := {}
var templates := []
var scenario := false
var dimensions := Vector2i.ZERO
var page := 0
var brush_id := -1
var selected := {}
var entries := {}
var nodes := {}
var inputs := {}
var captions := {}
var tabs := []
var tree := Tree.new()
var search := LineEdit.new()
var details := VBoxContainer.new()
var scroll := ScrollContainer.new()
var heading: Label
var status := Label.new()
var references: Label
var owner_box := OptionButton.new()
var new_button: Button
var clone_button: Button
var delete_button: Button
var revert_button: Button
var extra_button: Button
var tech_button: Button
var preview: Label
var preview_level: SpinBox
var grid: GridContainer
var refreshing := false

func button(parent: Control,label: String,callback: Callable) -> Button:
	var b := Button.new()
	b.text=label
	b.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	b.mouse_default_cursor_shape=Control.CURSOR_POINTING_HAND
	b.pressed.connect(callback)
	parent.add_child(b)
	return b

func label_for(parent: Control,value: String,tint: Color,font_size:=14) -> Label:
	var node := Label.new()
	node.text=value
	node.add_theme_color_override("font_color",tint)
	node.add_theme_font_size_override("font_size",font_size)
	parent.add_child(node)
	return node

func style(color: Color) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color=color
	box.set_corner_radius_all(4)
	box.set_content_margin_all(7)
	return box

func _ready() -> void:
	title="LoreWars   /   Object Editor"
	art_dialog=SpriteDialog.new()
	add_child(art_dialog)
	art_dialog.applied.connect(apply_artwork)
	min_size=Vector2i(1010,600)
	ok_button_text="Apply changes"
	dialog_hide_on_ok=false
	confirmed.connect(apply_draft)
	window_input.connect(shortcut)
	var panel := VBoxContainer.new()
	panel.add_theme_constant_override("separation",9)
	add_theme_stylebox_override("panel",style(INK))
	add_child(panel)
	var strip := HBoxContainer.new()
	panel.add_child(strip)
	for i in PAGES.size():
		var b := button(strip,PAGES[i],switch_page.bind(i))
		b.custom_minimum_size.y=40
		b.add_theme_stylebox_override("normal",style(PANEL))
		b.add_theme_stylebox_override("pressed",style(ACCENT))
		b.add_theme_color_override("font_pressed_color",INK)
		b.toggle_mode=true
		tabs.append(b)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation",20)
	row.size_flags_vertical=Control.SIZE_EXPAND_FILL
	panel.add_child(row)
	var nav := VBoxContainer.new()
	row.add_child(nav)
	nav.custom_minimum_size.x=276
	search.placeholder_text="Find by name or ID   Ctrl+F"
	search.clear_button_enabled=true
	search.text_changed.connect(filter_rows)
	nav.add_child(search)
	tree.hide_root=true
	tree.size_flags_vertical=Control.SIZE_EXPAND_FILL
	tree.add_theme_stylebox_override("panel",style(INK))
	tree.add_theme_stylebox_override("selected",style(Color("285967")))
	tree.add_theme_stylebox_override("selected_focus",style(Color("285967")))
	tree.item_selected.connect(on_tree_selection)
	nav.add_child(tree)
	var tools := HBoxContainer.new()
	nav.add_child(tools)
	new_button=button(tools,"New unit",add_current)
	clone_button=button(tools,"Duplicate",duplicate_object)
	clone_button.tooltip_text="Copy the selected object's fields into a new definition. Ctrl+D"
	var edits := HBoxContainer.new()
	nav.add_child(edits)
	revert_button=button(edits,"Revert",revert_object)
	revert_button.tooltip_text="Restore the gameplay fields. Manage artwork separately."
	delete_button=button(edits,"Remove",remove_object)
	presets.text="+ New from preset"
	presets.tooltip_text="Add an independent, editable ability."
	for i in Skills.PRESETS.size():
		presets.get_popup().add_item(Skills.PRESETS[i],i)
	presets.get_popup().id_pressed.connect(add_ability)
	nav.add_child(presets)
	nav.add_child(owner_box)
	var pane := VBoxContainer.new()
	pane.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	row.add_child(pane)
	var header := HBoxContainer.new()
	pane.add_child(header)
	heading=label_for(header,"",Color.WHITE,19)
	heading.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	heading.clip_text=true
	art_button=button(header,"Artwork",edit_artwork)
	art_button.size_flags_horizontal=Control.SIZE_SHRINK_END
	extra_button=button(header,"",context_action)
	extra_button.size_flags_horizontal=Control.SIZE_SHRINK_END
	tech_button=button(header,"Create upgrade",upgrade_selected)
	tech_button.size_flags_horizontal=Control.SIZE_SHRINK_END
	scroll.size_flags_vertical=Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
	pane.add_child(scroll)
	details.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	details.add_theme_constant_override("separation",7)
	scroll.add_child(details)
	references=label_for(pane,"",DIM)
	references.clip_text=true
	status.add_theme_color_override("font_color",WARN)
	status.custom_minimum_size.y=26
	status.clip_text=true
	panel.add_child(status)

func edit_artwork() -> void:
	if selected.is_empty() or selected.id<0:
		return
	collect()
	art_dialog.open_draft(draft,selected.id)

func apply_artwork(book: Dictionary) -> void:
	Sprites.assign(draft,book)
	update_art_button()
	status.text="Artwork staged. Apply changes to keep it with this Object Editor draft."

func update_art_button() -> void:
	art_button.visible=not selected.is_empty() and selected.id>=0
	if art_button.visible:
		var count: int=draft.get("sprites",Sprites.empty()).clips.filter(func(c): return c.object==selected.id).size()
		art_button.text="Artwork  ·  %d"%count if count else "Artwork"

func shortcut(event: InputEvent) -> void:
	if art_dialog.visible:
		return
	if event is InputEventKey and event.pressed and not event.echo and event.keycode==KEY_F8:
		edit_artwork()
		set_input_as_handled()
		return
	if not event is InputEventKey or not event.pressed or event.echo or not (event.ctrl_pressed or event.meta_pressed):
		return
	match event.keycode:
		KEY_F:
			search.grab_focus()
			search.select_all()
		KEY_D:
			if not selected.is_empty():
				duplicate_object()
		_: return
	set_input_as_handled()

func open_draft(data: Dictionary,id: int,board: Vector2i,team: int,source: Array=[]) -> void:
	draft=data.duplicate(true)
	original=data
	templates=source
	scenario=not draft.has("schema")
	dimensions=board
	owner_box.clear()
	for i in (8 if scenario else 2):
		owner_box.add_item("Place for owner %d"%i if scenario else ["Blue team","Red team"][i])
	owner_box.select(team)
	brush_id=id
	selected={}
	var initial := Catalog.find(draft.types,id)
	page=category(initial) if not initial.is_empty() else 0
	refresh(id)
	popup_centered(Vector2i(1100,658))

func category(t: Dictionary) -> int:
	if t.has("steps"):
		return 4
	if t.has("role"):
		return 1 if t.role>=2 else 0
	return 3 if t.has("researcher") else 2

func table() -> String:
	return ["types","types","weapons","upgrades","abilities"][page]

func switch_page(index: int) -> void:
	collect()
	page=index
	refresh()

func filter_rows(_text: String) -> void:
	if refreshing:
		return
	collect()
	refresh(selected.get("id",-1),false)

func refresh(preferred:=-1,reset_search:=true) -> void:
	refreshing=true
	if reset_search:
		search.clear()
	var query := search.text.strip_edges().to_lower().trim_prefix("#")
	var counts := [0,0,0,0,0]
	presets.visible=page==4
	entries.clear()
	nodes.clear()
	tree.clear()
	var root := tree.create_item()
	var folders := {}
	for t in draft.types+draft.weapons+draft.upgrades+draft.get("abilities",[])+templates:
		var section := category(t)
		if t.id>=0:
			counts[section]+=1
		if section!=page or (not query.is_empty() and not query in t.name.to_lower() and not query in str(t.id)):
			continue
		var group := 2 if t.id<0 else 0 if t.id<Catalog.FIRST else 1
		if not folders.has(group):
			var folder := tree.create_item(root)
			folder.set_text(0,GROUPS[group])
			folder.set_custom_color(0,ACCENT)
			folder.set_selectable(0,false)
			folders[group]=folder
		var node := tree.create_item(folders[group])
		node.set_text(0,t.name if t.id<0 else "%s   ·   %d"%[t.name,t.id])
		node.set_metadata(0,t.id)
		nodes[t.id]=node
		entries[t.id]=t
	for i in PAGES.size():
		tabs[i].text="%s   %d"%[PAGES[i],counts[i]]
		tabs[i].set_pressed_no_signal(i==page)
	new_button.text="+ New "+SINGULAR[page].to_lower()
	var id: int=preferred if entries.has(preferred) else (-1 if entries.is_empty() else entries.keys()[0])
	if id!=-1:
		nodes[id].select(0)
		tree.scroll_to_item(nodes[id])
	refreshing=false
	display(entries.get(id,{}))

func on_tree_selection() -> void:
	if refreshing or tree.get_selected()==null:
		return
	collect()
	display(entries[tree.get_selected().get_metadata(0)])

func select_row(index: int) -> void:
	collect()
	var t: Dictionary=draft.types[index]
	page=category(t)
	refresh(t.id)

func section(title_text: String) -> void:
	var label := label_for(details,title_text.to_upper(),ACCENT,12)
	label.add_theme_stylebox_override("normal",style(PANEL))
	grid=GridContainer.new()
	grid.columns=4
	grid.add_theme_constant_override("h_separation",12)
	grid.add_theme_constant_override("v_separation",5)
	details.add_child(grid)

func field(key: String,caption: String,control: Control) -> void:
	var label := label_for(grid,caption,DIM)
	var help: String={
		"weapon":"Edit a shared definition in Weapons or choose Local attack for independent stats.",
		"air_weapon":"Replace the primary attack against aircraft only.",
		"requires":"A completed, powered structure owned by the same player.",
		"after":"Finish every level of this upgrade before starting research.",
		"target":"A weapon upgrade affects every unit and building using it on this team.",
		"levels":"Increasing prices and times apply from the second level onward.",
		"body":"Body size affects the damage taken from explosive and concussive hits.",
		"time":"24 simulation ticks per second. Pausing stops the timer.",
		"delay":"Tenths of a second, rounded to simulation ticks.",
		"minimum":"Targets inside this range cannot be fired on.",
		"splash":"Enemies within half the radius take half damage. The outer ring takes a quarter."
	}.get(key,"")
	label.tooltip_text=help
	control.tooltip_text=help
	label.custom_minimum_size.x=116
	control.custom_minimum_size.x=172
	control.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	grid.add_child(control)
	inputs[key]=control
	captions[key]=label

func number(key: String,caption: String) -> void:
	var limits: Array=Skills.CASTER[key] if Skills.CASTER.has(key) else [Catalog.STATS,Catalog.STATS,Catalog.WEAPON_FIELDS,Catalog.UPGRADE_FIELDS,Skills.FIELDS][page][key]
	var n := SpinBox.new()
	n.min_value=limits[0]
	n.max_value=limits[1]
	n.value=selected[key]
	n.editable=selected.id>=0
	field(key,caption,n)
	n.value_changed.connect(func(v):
		selected[key]=int(v)
		mark_field(key)
		update_preview())

func choices(key: String,caption: String,options: Dictionary) -> void:
	var box := OptionButton.new()
	box.fit_to_longest_item=false
	box.clip_text=true
	box.disabled=selected.id<0
	if not options.has(selected[key]):
		options=options.merged({selected[key]:"Missing #%d"%selected[key]})
	for id in options:
		box.add_item(options[id])
		box.set_item_metadata(box.item_count-1,id)
		if id==selected[key]:
			box.select(box.item_count-1)
	field(key,caption,box)
	box.item_selected.connect(func(_i): option_changed(key))

func enumeration(key: String,caption: String,values: Array) -> void:
	var items := {}
	for i in values.size():
		items[i]=values[i]
	choices(key,caption,items)

func named(rows: Array,except:=-1) -> Dictionary:
	var result := {}
	for t in rows:
		if t.id!=except:
			result[t.id]="%s  #%d"%[t.name,t.id]
	return result

func factories(except:=-1) -> Dictionary:
	var options := Catalog.FACTORIES.duplicate() if scenario else {}
	options.merge(named(draft.types.filter(func(t):return t.role>=2),except))
	return options

func type_fields() -> void:
	var t := selected
	var building: bool=t.role>=2
	if building:
		choices("role","Class",{t.role:Catalog.ROLES[t.role]})
		inputs.role.disabled=true
	else:
		enumeration("role","Movement",["Ground","Air"])
	var workers := Catalog.WORKERS if scenario else {7:"Worker"}
	choices("producer","Produced by",{-1:"Placement only"}.merged(workers if building else factories()))
	choices("requires","Requires",{-1:"None"}.merged(factories(t.id)))
	caster_fields()
	section("Stats and production")
	number("hp","Health")
	number("shield","Shields")
	number("armor","Armor")
	enumeration("body","Body size",Catalog.SIZES)
	number("sight","Sight (tiles)")
	if not building:
		number("speed","Speed (px/tick)")
	number("cost","Minerals")
	number("gas","Gas")
	number("time","Build ticks")
	number("capacity","Supply given")
	if not building:
		number("supply","Supply used")
	section("Combat")
	choices("weapon","Primary",{-1:"Local attack"}.merged(named(draft.weapons)))
	var anti_air: Array=draft.weapons.filter(func(w):return w.targets&2)
	choices("air_weapon","Air override",{-1:"Use primary"}.merged(named(anti_air)))
	if t.weapon<0:
		attack_fields()
	else:
		var w := Catalog.find(draft.weapons,t.weapon)
		if not w.is_empty():
			label_for(details,"%s   ·   %d × %d damage   ·   %d tiles   ·   %s"%[w.name,w.hits,w.damage,w.range,Catalog.TARGETS[w.targets]],DIM)

func caster_fields() -> void:
	if selected.id<0:
		return
	section("Abilities   /   Z, X and V")
	if draft.has("abilities"):
		var menu := {-1:"Empty"}.merged(named(draft.abilities))
		for i in Skills.SLOTS.size():
			choices(Skills.SLOTS[i],"Ability "+Skills.KEYS[i],menu)
		number("energy_max","Max energy")
		number("energy_start","Start energy")
		number("regen","Energy / sec")
	var bar := HBoxContainer.new()
	details.add_child(bar)
	var create := button(bar,"+ Create and equip",create_equipped)
	create.tooltip_text="Add a new ability in the first empty slot."
	var edit := button(bar,"Edit abilities",switch_page.bind(4))
	edit.tooltip_text="Open the shared library of abilities."

func create_equipped() -> void:
	collect()
	if draft.next_id>Catalog.LAST:
		status.text="The project has used every available ID."
		return
	for slot in Skills.SLOTS:
		if selected.get(slot,-1)<0:
			Skills.prepare(draft)
			selected[slot]=draft.next_id
			insert(Skills.definition(draft.next_id))
			return
	status.text="Clear one of the three ability slots first."

func add_ability(preset: int) -> void:
	collect()
	if draft.next_id>Catalog.LAST:
		status.text="The project has used every available ID."
		return
	Skills.prepare(draft)
	insert(Skills.definition(draft.next_id,preset))

func ability_fields() -> void:
	enumeration("aim","Target",Skills.AIMS)
	enumeration("layer","Affects",Skills.LAYERS)
	number("reach","Range (tiles)")
	number("energy","Energy cost")
	number("cooldown","Cooldown ticks")
	number("projectile","Shot px/tick")
	inputs.projectile.tooltip_text="Zero resolves instantly. A positive speed delays impact by travel time."
	choices("unlock","Research first",{-1:"None"}.merged(named(draft.upgrades)))
	preview=label_for(details,"",ACCENT)
	preview.clip_text=true
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation",8)
	details.add_child(bar)
	var list := OptionButton.new()
	list.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	list.fit_to_longest_item=false
	list.add_item("Equip on a unit or building…")
	for t in draft.types:
		var taken := false
		var free := -1
		for i in Skills.SLOTS.size():
			if t[Skills.SLOTS[i]]==selected.id:
				taken=true
			if free<0 and t[Skills.SLOTS[i]]<0:
				free=i
		if not taken and free>=0:
			list.add_item("%s    ·    %s    #%d"%[t.name,Skills.KEYS[free],t.id])
			list.set_item_metadata(list.item_count-1,[t.id,free])
	list.disabled=list.item_count<=1
	list.item_selected.connect(func(index):
		if index>0:
			var pair: Array=list.get_item_metadata(index)
			equip(pair[0],pair[1]))
	bar.add_child(list)
	label_for(bar,"Change slots on Units or Buildings.",DIM,13)
	section("Effects   /   24 ticks per second")
	label_for(details,"Point targets use nearby allies, nearby enemies or the caster. Areas center on impact.",DIM,13)
	effects=EffectList.new()
	effects.sequence=selected.steps
	effects.add_theme_constant_override("separation",7)
	details.add_child(effects)
	effects.rebuild()

func equip(id: int,slot: int) -> void:
	collect()
	var unit := Catalog.find(draft.types,id)
	if unit.is_empty() or slot<0 or slot>=Skills.SLOTS.size() or unit[Skills.SLOTS[slot]]>=0:
		return
	for key in Skills.SLOTS:
		if unit[key]==selected.id:
			return
	unit[Skills.SLOTS[slot]]=selected.id
	display(selected)
	status.text="Equipped %s on %s   /   %s"%[selected.name,unit.name,Skills.KEYS[slot]]

func attack_fields() -> void:
	var targets := {1:"Ground",2:"Air",3:"Both"}
	if page!=2:
		targets={0:"None"}.merged(targets)
	choices("targets","Targets",targets)
	enumeration("damage_type","Damage type",Catalog.DAMAGE)
	number("damage","Damage")
	number("hits","Hits per attack")
	number("range","Range (tiles)")
	number("delay","Delay (0.1 s)")
	if page==2:
		number("minimum","Min range")
		number("splash","Splash (tiles)")
		label_for(details,"Splash hits enemies on the same movement layer. Zero disables it.",DIM)

func update_preview() -> void:
	if preview==null:
		return
	if page==2:
		var frames := roundi(selected.delay*2.4)
		preview.text="%d damage per volley   ·   %d ticks   ·   %.1f damage/s before armor"%[
			selected.hits*selected.damage,frames,selected.hits*selected.damage*24.0/frames]
	elif page==4:
		var travel := "Instant" if not selected.projectile or selected.aim==Skills.SELF else "%d px/tick"%selected.projectile
		preview.text="%d energy   ·   %.2f s cooldown   ·   %s   ·   %s"%[selected.energy,selected.cooldown/24.0,travel,Skills.AIMS[selected.aim]]
		inputs.reach.editable=selected.aim!=Skills.SELF
		inputs.projectile.editable=selected.aim!=Skills.SELF
	elif page==3:
		preview_level.max_value=selected.levels
		var n := int(preview_level.value)-1
		var quote := Catalog.quote(selected,n)
		preview.text="%d minerals   ·   %d gas   ·   %.1f s"%[quote.cost,quote.gas,quote.time/24.0]
		if selected.effect==5:
			preview.text+="   ·   −%d ticks"%(selected.amount*(n+1))
		else:
			preview.text+="   ·   +%d %s"%[selected.amount*(n+1),Catalog.EFFECTS[selected.effect].to_lower()]

func upgrade_fields() -> void:
	var u := selected
	number("levels","Max level")
	choices("researcher","Research at",factories())
	choices("requires","Requires",{-1:"None"}.merged(factories()))
	choices("after","Finish first",{-1:"None"}.merged(named(draft.upgrades,u.id)))
	var targets := named(draft.types)
	for w in draft.weapons:
		targets[w.id]="Weapon   /   "+w.name+"  #"+str(w.id)
	choices("target","Affects",targets)
	section("Effect per level")
	enumeration("effect","Attribute",Catalog.EFFECTS)
	number("amount","Increase")
	label_for(details,"Range and sight use tiles. Faster attacks subtract cooldown ticks. Speed uses px/tick.",DIM,13)
	section("Research cost   /   24 ticks per second")
	for key in ["cost","gas","time"]:
		var caption: String={"cost":"Minerals","gas":"Gas","time":"Ticks"}[key]
		number(key,caption)
		number(key+"_step","+ per level")
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation",12)
	details.add_child(row)
	label_for(row,"Preview level",DIM)
	preview_level=SpinBox.new()
	preview_level.min_value=1
	preview_level.max_value=u.levels
	preview_level.custom_minimum_size.x=84
	row.add_child(preview_level)
	preview_level.value_changed.connect(func(_v): update_preview())
	preview=label_for(row,"",ACCENT)
	preview.clip_text=true
	preview.size_flags_horizontal=Control.SIZE_EXPAND_FILL

func display(t: Dictionary) -> void:
	selected=t
	effects=null
	update_art_button()
	preview=null
	preview_level=null
	inputs.clear()
	captions.clear()
	for child in details.get_children():
		details.remove_child(child)
		child.queue_free()
	scroll.scroll_vertical=0
	var readonly: bool=t.is_empty() or t.id<0
	clone_button.disabled=t.is_empty()
	delete_button.disabled=readonly or t.id==0
	revert_button.disabled=readonly or Catalog.find(original.get(table(),[]),t.id).is_empty()
	extra_button.visible=not readonly and page<2
	tech_button.visible=not readonly and page<3
	references.text=""
	if t.is_empty():
		heading.text="No matches" if not search.text.is_empty() else "No "+PAGES[page].to_lower()+" yet"
		status.text="Clear the filter or choose New to create a definition."
		return
	if page<2 and not readonly:
		brush_id=t.id
	heading.text=t.name+("    /    Template" if readonly else "    /    #%d"%t.id)
	status.text="Duplicate a template to edit its basic stats. Art and special behaviors stay with the source." if readonly else "Apply saves all five tabs to the draft. Use Save or Save patch to write the file."
	section("General")
	var edit := LineEdit.new()
	edit.text=t.name
	edit.max_length=16
	edit.editable=not readonly
	field("name","Name",edit)
	edit.text_changed.connect(name_changed)
	if page<2:
		type_fields()
		extra_button.text="Open weapon" if t.weapon>=0 else "Extract weapon"
		extra_button.disabled=t.weapon<0 and t.targets==0
	elif page==2:
		section("Weapon profile")
		attack_fields()
		preview=label_for(details,"",ACCENT)
	elif page==3:
		upgrade_fields()
	else:
		ability_fields()
	update_preview()
	if not readonly:
		for key in inputs:
			mark_field(key)
		var links := PackedStringArray()
		for other in draft.types:
			if t.id in [other.producer,other.requires,other.weapon,other.air_weapon]:
				links.append(other.name)
			for slot in Skills.SLOTS:
				if t.id==other.get(slot,-1):
					links.append(other.name)
		for f in draft.get("factions",[]):
			if Catalog.Factions.uses(f,t.id):
				links.append(f.name+" (F10)")
		for a in draft.get("abilities",[]):
			if a.unlock==t.id:
				links.append(a.name)
		for u in draft.upgrades:
			if t.id in [u.researcher,u.target,u.requires,u.after]:
				links.append(u.name)
		references.text="Used by   ·   "+", ".join(links) if not links.is_empty() else "No other definitions reference this object."
		references.tooltip_text=references.text

func mark_field(key: String) -> void:
	var baseline := Catalog.find(original.get(table(),[]),selected.id)
	var changed: bool=not baseline.has(key) or selected[key]!=baseline[key]
	captions[key].add_theme_color_override("font_color",WARN if changed else DIM)

func name_changed(value: String) -> void:
	selected.name=value.strip_edges()
	heading.text=selected.name+"    /    #%d"%selected.id
	nodes[selected.id].set_text(0,"%s   ·   %d"%[selected.name,selected.id])
	mark_field("name")

func option_changed(key: String) -> void:
	selected[key]=inputs[key].get_selected_metadata()
	mark_field(key)
	if key=="weapon":
		var pos := scroll.scroll_vertical
		collect()
		display(selected)
		scroll.set_deferred("scroll_vertical",pos)
	elif key=="targets" and page<2:
		extra_button.disabled=selected.targets==0
	update_preview()

func collect() -> void:
	if effects!=null:
		effects.collect()
	if selected.is_empty() or selected.id<0:
		return
	for key in inputs:
		var input: Control=inputs[key]
		if input is LineEdit:
			selected[key]=input.text.strip_edges()
		elif input is SpinBox:
			if input.get_line_edit().has_focus():
				input.apply()
			selected[key]=int(input.value)
		elif input is OptionButton:
			selected[key]=input.get_selected_metadata()

func insert(t: Dictionary) -> void:
	if draft.next_id>Catalog.LAST:
		status.text="The project has used every available ID."
		return
	if t.has("role") and draft.has("abilities"):
		t.merge(Skills.DEFAULTS)
	t.id=draft.next_id
	draft.next_id+=1
	page=category(t)
	draft[table()].append(t)
	refresh(t.id)
	inputs.name.grab_focus()
	inputs.name.select_all()

func add_object(role: int) -> void:
	collect()
	insert(Catalog.definition(draft.next_id,role,scenario))

func add_current() -> void:
	collect()
	match page:
		0,1: insert(Catalog.definition(draft.next_id,0 if page==0 else 2,scenario))
		2: insert(Catalog.weapon(draft.next_id))
		3: add_upgrade()
		4: add_ability(0)

func add_upgrade(target:=-1) -> void:
	var sites := factories()
	if target<0:
		target=brush_id
		if target<0 and not draft.types.is_empty():
			target=draft.types[0].id
		if target<0 and not draft.weapons.is_empty():
			target=draft.weapons[0].id
	if target<0 or sites.is_empty():
		status.text="Add a unit, building or weapon for the upgrade to affect."
		return
	var u := Catalog.upgrade(draft.next_id,sites.keys()[0],target)
	var t := Catalog.find(draft.types,target)
	if not t.is_empty() and not t.targets and t.weapon<0 and t.air_weapon<0:
		u.effect=1
	insert(u)

func upgrade_selected() -> void:
	collect()
	add_upgrade(selected.id)

func context_action() -> void:
	collect()
	if selected.weapon>=0:
		page=2
		refresh(selected.weapon)
	elif selected.targets and draft.next_id<=Catalog.LAST:
		var w := Catalog.weapon(draft.next_id)
		for key in ["damage","damage_type","delay","hits","range","targets"]:
			w[key]=selected[key]
		w.name=selected.name.left(11)+" shot"
		selected.weapon=w.id
		insert(w)

func duplicate_object() -> void:
	collect()
	var t := selected.duplicate(true)
	if t.id>=0:
		if draft.next_id<=Catalog.LAST:
			Sprites.copy_object(draft,t.id,draft.next_id)
		t.name=t.name.left(11)+" copy"
	if t.has("role"):
		t.role=mini(t.role,2)
	insert(t)

func revert_object() -> void:
	var base := Catalog.find(original.get(table(),[]),selected.id)
	if not base.is_empty():
		selected.merge(base.duplicate(true),true)
		if selected.has("role") and draft.has("abilities") and not base.has("slot_z"):
			selected.merge(Skills.DEFAULTS,true)
		refresh(selected.id)

func remove_object() -> void:
	collect()
	var id: int=selected.id
	for f in draft.get("factions",[]):
		if Catalog.Factions.uses(f,id):
			status.text="Remove this object from "+f.name+" in the Race Editor (F10) first."
			return
	if Catalog.Triggers.uses(draft,id):
		status.text="Remove references in the Trigger Editor (F12) first."
		return
	if id<=0 or Catalog.in_use(draft,id):
		status.text="Remove placements and links first. The Outpost must remain."
		return
	Sprites.remove_object(draft,id)
	draft[table()].erase(selected)
	Skills.clean(draft)
	if brush_id==id:
		brush_id=-1
	refresh()

func apply_draft() -> void:
	collect()
	for t in draft.types+draft.weapons+draft.upgrades+draft.get("abilities",[]):
		if t.name.is_empty():
			status.text="Enter a name for object #%d."%t.id
			return
	var error := Catalog.combat_error(draft,scenario)
	if not error.is_empty():
		status.text=error
		return
	var clean := Catalog.overlay(draft,dimensions.x,dimensions.y) if scenario else Model.validate(draft)
	if clean.is_empty():
		status.text="Check building links, circular prerequisites and units on blocked terrain."
		return
	if JSON.stringify(clean,"\t").to_utf8_buffer().size()>Catalog.LIMIT:
		status.text="These definitions exceed the 8 MiB file budget."
		return
	hide()
	applied.emit(clean,brush_id if scenario or brush_id>=0 else 0,owner_box.selected)
