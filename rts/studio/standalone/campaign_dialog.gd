# SPDX-License-Identifier: MIT
extends "export_dialog.gd"
const Campaign := Bundle.Campaign
var routes := []
var files := FileDialog.new()
var extract := FileDialog.new()
var chapter := ConfirmationDialog.new()
var briefing := TextEdit.new()
var dialogue := TextEdit.new()
var carry := CheckBox.new()
var selectors := {}
var roster := VBoxContainer.new()
var hero_boxes := {}
var route_label: Label
var reset := ConfirmationDialog.new()
var seed := {}
var preview
var refreshed := ConfirmationDialog.new()

func _ready() -> void:
	campaign_mode=true
	super._ready()
	title="LoreWars   /   Campaign Editor"
	ok_button_text="Export campaign"
	min_size=Vector2i(1080,662)
	quick.hide()
	races.hide()
	var page=game_title.get_parent().get_parent().get_parent()
	var actions := row(page)
	page.move_child(actions,0)
	button(actions,"New",reset.popup_centered)
	button(actions,"Open campaign…",choose_file.bind(false))
	button(actions,"Save campaign…",choose_file.bind(true))
	button(actions,"Edit chapter…",edit_chapter)
	button(actions,"Update from studio",refreshed.popup_centered)
	button(game_title.get_parent(),"Save selected map as…",save_map)
	button(actions,"Play campaign",play)
	maps.item_activated.connect(func(i): select_map(i); edit_chapter())
	route_label=line(game_title.get_parent(),"",ACCENT)
	route_label.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	route_label.custom_minimum_size.y=76
	line(game_title.get_parent(),"Double-click a map to edit its briefing and routes.")
	add_child(reset)
	reset.dialog_text="Replace the campaign draft with the current studio project?"
	reset.confirmed.connect(start_new)
	add_child(refreshed)
	refreshed.dialog_text="Replace the selected map with the open studio project? Chapter links and dialogue stay in place."
	refreshed.confirmed.connect(replace_map)
	add_child(extract)
	extract.access=FileDialog.ACCESS_FILESYSTEM
	extract.file_mode=FileDialog.FILE_MODE_SAVE_FILE
	extract.add_filter("*.lorewars","LoreWars map")
	extract.file_selected.connect(write_map)
	add_child(files)
	files.access=FileDialog.ACCESS_FILESYSTEM
	files.add_filter("*.lwcampaign","LoreWars campaign")
	files.file_selected.connect(file_selected)
	add_child(chapter)
	chapter.ok_button_text="Apply chapter"
	chapter.min_size=Vector2i(974,560)
	chapter.confirmed.connect(apply_chapter)
	var cols := HBoxContainer.new()
	chapter.add_child(cols)
	cols.add_theme_constant_override("separation",20)
	var left := VBoxContainer.new()
	var right := VBoxContainer.new()
	for col in [left,right]:
		col.size_flags_horizontal=Control.SIZE_EXPAND_FILL
		col.add_theme_constant_override("separation",8)
		cols.add_child(col)
	for edit in [briefing,dialogue]:
		line(left,"MISSION BRIEFING    /    360 characters" if edit==briefing else "DIALOGUE    /    400 characters",ACCENT)
		edit.wrap_mode=TextEdit.LINE_WRAPPING_BOUNDARY
		edit.size_flags_vertical=Control.SIZE_EXPAND_FILL
		edit.placeholder_text="Explain the objective…" if edit==briefing else "One line per speaker…"
		left.add_child(edit)
	line(right,"ROUTES",ACCENT)
	for k in ["win","lose","switch","alternate"]:
		var h := row(right)
		line(h,{"win":"Victory","lose":"Defeat","switch":"Alternate if","alternate":"Then go to"}[k])
		var box := OptionButton.new()
		box.custom_minimum_size.x=285
		box.fit_to_longest_item=false
		box.clip_text=true
		h.add_child(box)
		selectors[k]=box
	selectors.switch.item_selected.connect(func(i): selectors.alternate.disabled=i==0)
	line(right,"An active F12 switch overrides the victory route.")
	carry.text="Carry completed research forward on victory"
	right.add_child(carry)
	line(right,"PERSISTENT HEROES    /    Up to eight",ACCENT)
	line(right,"Place once on Blue. Select the same ID and name in both maps.")
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical=Control.SIZE_EXPAND_FILL
	right.add_child(scroll)
	scroll.add_child(roster)

func save_map() -> void:
	var pc: bool=entries[current].has("pc_version")
	extract.clear_filters()
	extract.add_filter("*.lwpc" if pc else "*.lorewars","LoreWars project")
	extract.current_file=Exporter.filename(entries[current].name,1)+(".lwpc" if pc else ".lorewars")
	extract.popup_centered_ratio(0.75)

func write_map(path: String) -> void:
	var pc: bool=entries[current].has("pc_version")
	var extension := "lwpc" if pc else "lorewars"
	if path.get_extension().to_lower()!=extension:
		path+="."+extension
	var ok := Bundle.PC.write(path,entries[current]) if pc else Model.write_project(path,entries[current])
	if ok:
		message("Map saved. Open it in studio to edit. Use Update from studio when ready.",ACCENT)
	else:
		message("Choose a writable location and a valid map name.",WARN)

func open_draft(project: Dictionary) -> void:
	seed=project.duplicate(true)
	if routes.is_empty():
		start_new()
	else:
		popup_centered()

func start_new() -> void:
	routes=[Campaign.chapter()]
	super.open_draft(seed)
	message("Add maps and edit their routes. Save the campaign separately from the studio map.")

func replace_map() -> void:
	entries[current]=seed.duplicate(true)
	refresh(current)
	message("Updated this chapter’s map. Check its hero IDs and triggers.")

func add_files(paths: PackedStringArray) -> void:
	var old := entries.size()
	super.add_files(paths)
	for i in range(old,entries.size()):
		if routes[i-1].win==-1:
			routes[i-1].win=i
		routes.append(Campaign.chapter())
	refresh(current)

func move_map(delta: int) -> void:
	var to := current+delta
	if to>=0 and to<entries.size():
		var order := range(entries.size())
		order.insert(to,order.pop_at(current))
		routes=Campaign.remap(routes,order)
		super.move_map(delta)

func remove_map() -> void:
	if entries.size()>1:
		var order := range(entries.size())
		order.remove_at(current)
		routes=Campaign.remap(routes,order)
		super.remove_map()
		message("Links to the removed map now end the campaign or retry. Review the remaining routes.",WARN)

func destination(i: int,fallback: String) -> String:
	return fallback if i<0 else "%02d   %s"%[i+1,entries[i].name]

func select_map(index: int) -> void:
	super.select_map(index)
	if current>=routes.size():
		return
	var c: Dictionary=routes[current]
	route_label.text="Victory   →   "+destination(c.win,"Finish campaign")+"\nDefeat   →   "+destination(c.lose,"Retry")
	if c.switch:
		route_label.text+="\nSwitch %d   →   "%c.switch+destination(c.alternate,"Finish campaign")

func edit_chapter() -> void:
	var c: Dictionary=routes[current]
	chapter.title="Chapter %02d   /   %s"%[current+1,entries[current].name]
	briefing.text=c.briefing
	dialogue.text=c.dialogue
	carry.button_pressed=c.research
	for k in selectors:
		var box: OptionButton=selectors[k]
		box.clear()
		if k=="switch":
			box.add_item("No alternate route")
			for i in range(1,33):
				box.add_item("Switch %d is on"%i)
			box.select(c.switch)
		else:
			box.add_item("Retry" if k=="lose" else "Finish campaign")
			for i in entries.size():
				box.add_item(destination(i,""))
			box.select(c[k]+1)
	selectors.alternate.disabled=c.switch==0
	hero_boxes.clear()
	for node in roster.get_children():
		roster.remove_child(node)
		node.queue_free()
	var available := Campaign.choices(entries[current])
	for id in available:
		var box := CheckBox.new()
		box.text="%s   #%d"%[available[id],id]
		box.button_pressed=id in c.heroes
		roster.add_child(box)
		hero_boxes[id]=box
	if available.is_empty():
		line(roster,"No unique Blue troops placed on this map.")
	chapter.popup_centered()

func apply_chapter() -> void:
	var c := Campaign.chapter()
	c.briefing=briefing.text
	c.dialogue=dialogue.text
	c.research=carry.button_pressed
	for k in selectors:
		c[k]=selectors[k].selected-(0 if k=="switch" else 1)
	for id in hero_boxes:
		if hero_boxes[id].button_pressed:
			c.heroes.append(id)
	if Campaign.validate([c.merged({"win":-1,"lose":-1,"alternate":-1},true)],1).is_empty():
		message("Shorten the briefing or dialogue and choose up to eight heroes.",WARN)
		chapter.call_deferred("popup_centered")
		return
	routes[current]=c
	select_map(current)
	message("Chapter updated. Save campaign to keep these changes.",ACCENT)

func settings() -> Dictionary:
	var s := Bundle.settings(game_title.text)
	s.creator=creator.text
	s.tagline=tagline.text
	s.theme=theme_box.selected
	s.campaign=routes
	return s

func choose_file(save: bool) -> void:
	files.file_mode=FileDialog.FILE_MODE_SAVE_FILE if save else FileDialog.FILE_MODE_OPEN_FILE
	files.title="Save campaign" if save else "Open campaign"
	files.current_file=Exporter.filename(game_title.text,1)+".lwcampaign" if save else ""
	files.popup_centered_ratio(0.75)

func file_selected(path: String) -> void:
	if files.file_mode==FileDialog.FILE_MODE_SAVE_FILE:
		var prepared := Exporter.prepare(settings(),entries)
		if prepared.has("error"):
			message(prepared.error,WARN)
			return
		if path.get_extension().to_lower()!="lwcampaign":
			path+=".lwcampaign"
		var payload := {"version":1,"settings":settings(),"projects":prepared.projects}
		if Campaign.write_checked(path,payload,Campaign.MAX_FILE):
			message("Saved campaign   /   "+path,ACCENT)
		else:
			message("Cannot write the campaign here. Check file size and folder access.",WARN)
		return
	var data := Campaign.read(path,Campaign.MAX_FILE)
	if data.get("version")!=1 or not data.get("settings") is Dictionary or not data.settings.has("campaign") or not data.get("projects") is Array:
		message("Choose a valid .lwcampaign file.",WARN)
		return
	var prepared := Exporter.prepare(data.settings,data.projects)
	if prepared.has("error"):
		message(prepared.error,WARN)
		return
	entries=prepared.projects
	routes=prepared.info.campaign
	game_title.text=prepared.info.title
	creator.text=prepared.info.creator
	tagline.text=prepared.info.tagline
	set_accent(prepared.info.theme)
	refresh(0)
	update_output()
	message("Loaded "+path.get_file(),ACCENT)

func play() -> void:
	var prepared := Exporter.prepare(settings(),entries,true,Exporter.Bridge.pc_sources())
	if prepared.has("error"):
		message(prepared.error,WARN)
		return
	preview=preload("res://standalone/game.tscn").instantiate()
	preview.data=prepared.info
	preview.preview_maps=prepared.projects
	preview.closed.connect(close_preview)
	hide()
	get_parent().add_child(preview)
	preview.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

func close_preview() -> void:
	preview.queue_free()
	preview=null
	popup_centered()

func build_game() -> void:
	if folder.text=="":
		browse(FileDialog.FILE_MODE_OPEN_DIR)
		return
	var result := Exporter.build(folder.text,target.selected,template.text,settings(),entries)
	if result.has("error"):
		message(result.error,WARN)
		return
	hide()
	exported.emit(result.path)
