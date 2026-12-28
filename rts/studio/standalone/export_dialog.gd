# SPDX-License-Identifier: MIT
extends ConfirmationDialog

signal exported(path: String)
signal edit_requested(index: int)
var campaign_mode := false
var game_file := ""
var editing := -1
var project_picker: FileDialog
const Exporter := preload("res://standalone/exporter.gd")
const Bundle := preload("res://standalone/bundle.gd")
const Model := preload("res://model.gd")
const ACCENT := Color("6fe3c1")
const DIM := Color("afc6d6")
const WARN := Color("ffcd86")
var entries := []
var current := -1
var maps := ItemList.new()
var game_title := LineEdit.new()
var creator := LineEdit.new()
var tagline := LineEdit.new()
var map_name := LineEdit.new()
var theme_box := OptionButton.new()
var quick := CheckBox.new()
var races := CheckBox.new()
var target := OptionButton.new()
var template := LineEdit.new()
var folder := LineEdit.new()
var up: Button
var down: Button
var remove: Button
var status: Label
var count: Label
var output: Label
var panel := FileDialog.new()

func line(parent: Control,value: String,color:=DIM) -> Label:
	var label := Label.new()
	label.text=value
	label.clip_text=true
	label.add_theme_color_override("font_color",color)
	label.add_theme_font_size_override("font_size",14)
	label.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	parent.add_child(label)
	return label

func row(parent: Control) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation",10)
	parent.add_child(h)
	return h

func button(parent: Control,label: String,fn: Callable) -> Button:
	var b := Button.new()
	b.text=label
	b.pressed.connect(fn)
	b.mouse_default_cursor_shape=Control.CURSOR_POINTING_HAND
	b.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	parent.add_child(b)
	return b

func field(parent: Control,label: String,edit: LineEdit,limit: int) -> void:
	line(parent,label)
	edit.max_length=limit
	edit.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	parent.add_child(edit)

func _ready() -> void:
	title="LoreWars   /   Export Game"
	dialog_hide_on_ok=false
	ok_button_text="Export game"
	confirmed.connect(build_game)
	min_size=Vector2i(980,600)
	var bg := StyleBoxFlat.new()
	bg.bg_color=Color("11202c")
	bg.set_content_margin_all(14)
	add_theme_stylebox_override("panel",bg)
	var page := VBoxContainer.new()
	page.add_theme_constant_override("separation",8)
	add_child(page)
	if not campaign_mode:
		var actions := row(page)
		button(actions,"Open game project…",choose_project.bind(false))
		button(actions,"Save game project…",choose_project.bind(true))
		button(actions,"Edit selected map",func(): edit_requested.emit(current))
		project_picker=FileDialog.new()
		project_picker.access=FileDialog.ACCESS_FILESYSTEM
		project_picker.add_filter("*.lwgame","LoreWars game project")
		project_picker.file_selected.connect(on_project_path)
		add_child(project_picker)
	var body := row(page)
	body.add_theme_constant_override("separation",24)
	body.size_flags_vertical=Control.SIZE_EXPAND_FILL
	var left := VBoxContainer.new()
	var right := VBoxContainer.new()
	for column in [left,right]:
		column.size_flags_horizontal=Control.SIZE_EXPAND_FILL
		column.add_theme_constant_override("separation",6)
		body.add_child(column)
	line(left,"TITLE SCREEN",ACCENT)
	field(left,"Game title",game_title,48)
	game_title.text_changed.connect(func(_s): update_output())
	field(left,"Creator or studio",creator,48)
	field(left,"Menu tagline",tagline,90)
	creator.placeholder_text="Optional"
	tagline.placeholder_text="Optional"
	var style := row(left)
	line(style,"Accent colour")
	for i in Bundle.THEMES.size():
		theme_box.add_item(Bundle.THEMES[i])
	theme_box.item_selected.connect(set_accent)
	theme_box.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	style.add_child(theme_box)
	quick.text="Start the first map immediately"
	races.text="Allow race selection on supported maps"
	races.button_pressed=true
	left.add_child(quick)
	left.add_child(races)
	count=line(right,"MAP ORDER",ACCENT)
	maps.size_flags_vertical=Control.SIZE_EXPAND_FILL
	maps.item_selected.connect(select_map)
	right.add_child(maps)
	var tools := row(right)
	button(tools,"+ Add maps",browse.bind(FileDialog.FILE_MODE_OPEN_FILES))
	up=button(tools,"Up",move_map.bind(-1))
	down=button(tools,"Down",move_map.bind(1))
	remove=button(tools,"Remove",remove_map)
	field(right,"Selected map name in this game",map_name,40)
	map_name.text_changed.connect(rename_map)
	line(right,"Each map is a copy inside this project.")
	page.add_child(HSeparator.new())
	var runtime := row(page)
	for name_ in Exporter.TARGETS:
		target.add_item(name_+" x64")
	target.item_selected.connect(choose_target)
	runtime.add_child(target)
	template.editable=false
	template.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	runtime.add_child(template)
	button(runtime,"Player template…",browse.bind(FileDialog.FILE_MODE_OPEN_FILE)).size_flags_horizontal=Control.SIZE_SHRINK_END
	var dest := row(page)
	folder.editable=false
	folder.placeholder_text="Select a folder for the finished game"
	folder.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	dest.add_child(folder)
	button(dest,"Output folder…",browse.bind(FileDialog.FILE_MODE_OPEN_DIR)).size_flags_horizontal=Control.SIZE_SHRINK_END
	output=line(page,"",ACCENT)
	status=line(page,"")
	status.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	status.custom_minimum_size.y=40
	add_child(panel)
	panel.access=FileDialog.ACCESS_FILESYSTEM
	panel.files_selected.connect(add_files)
	panel.file_selected.connect(func(path): set_template(path))
	panel.dir_selected.connect(func(path): folder.text=path; folder.tooltip_text=path; update_output())
	choose_target(Exporter.local_target())

func open_draft(project: Dictionary) -> void:
	if editing>=0 and editing<entries.size():
		entries[editing]=project.duplicate(true)
		refresh(editing)
		update_output()
		popup_centered()
		return
	game_file=""
	entries=[project.duplicate(true)]
	game_title.text=project.name
	creator.clear()
	tagline.clear()
	set_accent(0)
	quick.button_pressed=false
	races.button_pressed=true
	refresh(0)
	update_output()
	popup_centered()

func message(value: String,color:=DIM) -> void:
	status.text=value
	status.tooltip_text=value
	status.add_theme_color_override("font_color",color)

func choose_project(saving: bool) -> void:
	project_picker.file_mode=FileDialog.FILE_MODE_SAVE_FILE if saving else FileDialog.FILE_MODE_OPEN_FILE
	project_picker.title="Save game project" if saving else "Open game project"
	project_picker.current_file=(game_file.get_file() if game_file!="" else Exporter.filename(game_title.text,1)+".lwgame") if saving else ""
	if game_file!="":
		project_picker.current_dir=game_file.get_base_dir()
	project_picker.popup_centered_ratio(0.75)

func on_project_path(path: String) -> void:
	if project_picker.file_mode==FileDialog.FILE_MODE_SAVE_FILE:
		save_game_project(path)
	else:
		load_game_project(path)

func save_game_project(path: String) -> bool:
	if path.get_extension().to_lower()!="lwgame":
		path+=".lwgame"
	var prepared := Exporter.prepare(game_settings(),entries,false)
	if prepared.has("error"):
		message(prepared.error,WARN)
		return false
	var payload := {"game_version":1,"settings":Exporter.menu_settings(prepared.info),"projects":prepared.projects}
	if not Bundle.Campaign.write_checked(path,payload,Bundle.Campaign.MAX_FILE):
		message("Cannot save the game project. Check the folder and the 65 MiB project limit.",WARN)
		return false
	game_file=path
	message("Saved "+path.get_file()+" with the title screen, map order and editable assets.",ACCENT)
	return true

func load_game_project(path: String) -> bool:
	var result := Exporter.game_project(path)
	if result.has("error"):
		message(result.error,WARN)
		return false
	editing=-1
	game_file=path
	entries=result.projects
	game_title.text=result.info.title
	creator.text=result.info.creator
	tagline.text=result.info.tagline
	set_accent(int(result.info.theme))
	quick.button_pressed=result.info.quick_start
	races.button_pressed=result.info.allow_races
	refresh(0)
	update_output()
	message("Opened "+path.get_file()+". Edit a map or export this game.",ACCENT)
	return true

func update_output() -> void:
	output.text="Single executable    /    "+Exporter.filename(game_title.text,target.selected)
	message("Includes maps, artwork and gameplay. Players need no editor, discs or game installation." if template.text!="" else "Select "+Exporter.TEMPLATES[target.selected]+" from the "+Exporter.TARGETS[target.selected]+" x64 installation.")

func set_accent(index: int) -> void:
	theme_box.select(index)
	theme_box.add_theme_color_override("font_color",Bundle.PALETTE[index])
	output.add_theme_color_override("font_color",Bundle.PALETTE[index])

func choose_target(index: int) -> void:
	target.select(index)
	set_template(Exporter.default_template(index))

func set_template(path: String) -> void:
	template.text=path
	template.tooltip_text=path
	template.placeholder_text="Locate "+Exporter.TEMPLATES[target.selected]
	update_output()

func browse(mode: int) -> void:
	panel.file_mode=mode
	panel.clear_filters()
	panel.current_file=""
	match mode:
		FileDialog.FILE_MODE_OPEN_FILES:
			panel.title="Add LoreWars projects"
			panel.add_filter("*.lorewars,*.lwpc","LoreWars and PC projects")
		FileDialog.FILE_MODE_OPEN_FILE:
			panel.title="Choose "+Exporter.TEMPLATES[target.selected]
		FileDialog.FILE_MODE_OPEN_DIR:
			panel.title="Choose game output folder"
	panel.popup_centered_ratio(0.75)

func add_files(paths: PackedStringArray) -> void:
	if entries.size()+paths.size()>Bundle.MAX_MAPS:
		message("Include up to %d maps."%Bundle.MAX_MAPS,WARN)
		return
	var added := []
	for path in paths:
		var doc := Exporter.read_project(path)
		if doc.is_empty():
			message("Could not load "+path.get_file()+". Choose valid .lwpc or .lorewars projects.",WARN)
			return
		added.append(doc)
	entries.append_array(added)
	refresh(entries.size()-1)
	message("Set unique map names and arrange the list in play order.")

func refresh(index: int) -> void:
	maps.clear()
	for i in entries.size():
		maps.add_item("%02d     %s"%[i+1,entries[i].name])
	count.text="MAP ORDER    /    %d OF %d"%[entries.size(),Bundle.MAX_MAPS]
	maps.select(index)
	maps.ensure_current_is_visible()
	select_map(index)

func select_map(index: int) -> void:
	current=index
	map_name.text=entries[index].name
	up.disabled=index==0
	down.disabled=index==entries.size()-1
	remove.disabled=entries.size()<2

func rename_map(value: String) -> void:
	entries[current].name=value
	maps.set_item_text(current,"%02d     %s"%[current+1,value])

func move_map(delta: int) -> void:
	var index := current+delta
	if index>=0 and index<entries.size():
		if editing==current:
			editing=index
		elif editing==index:
			editing=current
		entries.insert(index,entries.pop_at(current))
		refresh(index)

func remove_map() -> void:
	if entries.size()>1:
		if editing==current:
			editing=-1
		elif editing>current:
			editing-=1
		entries.remove_at(current)
		refresh(mini(current,entries.size()-1))

func game_settings() -> Dictionary:
	var settings := Bundle.settings(game_title.text)
	settings.creator=creator.text.strip_edges()
	settings.tagline=tagline.text.strip_edges()
	settings.theme=theme_box.selected
	settings.quick_start=quick.button_pressed
	settings.allow_races=races.button_pressed
	return settings

func build_game() -> void:
	if folder.text=="":
		browse(FileDialog.FILE_MODE_OPEN_DIR)
		return
	var result := Exporter.build(folder.text,target.selected,template.text,game_settings(),entries)
	if result.has("error"):
		message(result.error,WARN)
		return
	hide()
	exported.emit(result.path)
