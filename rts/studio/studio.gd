# SPDX-License-Identifier: MIT
extends Control

const PC := preload("res://standalone/pc_map.gd")
const PCBuilder := preload("res://pc_builder.gd")
var pc_builder: PCBuilder
var pc_new: Button
var pc_options: PopupMenu
var pc_request := {}
var pc_edition := ""
var pc_path := ""

const TriggerDialog := preload("res://trigger_dialog.gd")
var trigger_dialog: TriggerDialog
const ExportDialog := preload("res://standalone/export_dialog.gd")
const Exporter := preload("res://standalone/exporter.gd")
var export_dialog: ExportDialog
const CampaignDialog := preload("res://standalone/campaign_dialog.gd")
var campaign_dialog: CampaignDialog
const FactionDialog := preload("res://faction_dialog.gd")
const FactionPicker := preload("res://faction_picker.gd")
var faction_dialog: FactionDialog
var lineup := ConfirmationDialog.new()
var match_picker := FactionPicker.new()
var lineup_note := Label.new()
const ObjectTemplates := preload("res://object_templates.gd")
const Catalog := preload("res://catalog.gd")
const Sprites := preload("res://sprites.gd")
const SpriteDialog := preload("res://sprite_dialog.gd")
var sprite_dialog: SpriteDialog
var sprite_bank := Sprites.new()
var art_time := 0.0
const RetailUnits := preload("res://retail_units.gd")
const ObjectDialog := preload("res://object_dialog.gd")
const Atlas := preload("res://atlas.gd")
const Model := preload("res://model.gd")
const Scenario := preload("res://scenario.gd")
const Battlefield := preload("res://runtime/battlefield.gd")
const Bridge := preload("res://bridge.gd")
const Cart := preload("res://cartridge.gd")
const Forge := preload("res://forge.gd")
const WHITE := Color("ecf2f6")
const MUTED := Color("96acbd")
const PANEL := Color("172430")
const INSET := Color("101b25")
const LINE := Color("2c4050")
const BRAND := Color("6fe3c1")
const GOLD := Color("f6c771")
const BLUE := Color("6ac5ff")
const RED := Color("ff8569")
const FIELD := [Color("527d64"),Color("2a617f"),Color("6a716e"),Color("be995e"),Color("9d9359"),Color("27665b")]
const MAP_ORIGIN := Vector2(226,135)
const MAP_SIZE := Vector2(800,550)
const GRID := Rect2(MAP_ORIGIN,MAP_SIZE)

var project := Model.fresh()
var map
var sim
var dirty := false
var project_path := ""
var brush := 0
var brush_side := 0
var kind := 1
var object_dialog: ObjectDialog
var retail_dialog: RetailUnits
var retail_brush := -1
var retail_owner := 0
var object_index := {}
var quick_types := []
var overlay_id := -1
var overlay_owner := 0
var terrain_id := 0
var unit_idx := -1
var layer := "Terrain"
var fog_player := 0
var location_idx := 0
var forge := Forge.new()
var erase_fog := false
var offset := Vector2i.ZERO
var cell_size := 25
var hover := Vector2i(-1,-1)
var stroke := {}
var dragging := false
var drag_from := Vector2i.ZERO
var drag_camera := false
var pan_from := Vector2.ZERO
var pan_base := Vector2i.ZERO
var undo := []
var redo := []
var notice := "Choose a brush and drag to paint. Right-click to erase."
var controls: Control
var dialog: FileDialog
var picker: ConfirmationDialog
var catalog_list: ItemList
var picker_info: Label
var guard: ConfirmationDialog
var pending: Callable
var action := ""
var available_maps := []
var catalog_target := -1
var opened_terran := false
var rom := ""
var worker := Thread.new()
var scanning := false
var battlefield
var race := 1
var standalone := false
var grids := true
var fields := {}
var hint_color := MUTED

var art
var unlock: ConfirmationDialog
var password_field: LineEdit
var tiles_dialog: ConfirmationDialog
var tile_list: ItemList
var session_key := ""
var pending_key := ""
var pc_archive := ""
var locked_member := ""
var downloading := false
var unit_palette := false
var build_dialog: ConfirmationDialog
var build_mode: OptionButton
var build_note: Label
var build_source := ""
var building_rom := false
var menu_music := Battlefield.Music.new()
var catalog_music := {}
var cinema: Battlefield.Cinematic
var build_name := ""
var rom_storage := {}
const BUILD_TARGETS := ["retail","homebrew","expanded"]

func _ready() -> void:
	add_child(menu_music)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_make_asset_tools()
	make_lineup()
	if not standalone:
		pc_builder=PCBuilder.new()
		add_child(pc_builder)
		pc_builder.requested.connect(func(options): confirm(request_pc_map.bind(options)))
		pc_options=PopupMenu.new()
		add_child(pc_options)
		pc_options.add_item("New map with these assets…",0)
		pc_options.add_item("Import animations and sounds…",7)
		pc_options.add_item("Preview cinematic",8)
		pc_options.add_item("Save project as…",1)
		pc_options.add_item("Save patch…",2)
		pc_options.add_item("Campaign Editor    Ctrl+F11",3)
		pc_options.add_separator()
		pc_options.add_item("Edit in ChkForge",4)
		pc_options.add_item("Show copy",5)
		pc_options.add_item("Reload edits",6)
		pc_options.id_pressed.connect(pc_action)
		trigger_dialog=TriggerDialog.new()
		add_child(trigger_dialog)
		trigger_dialog.applied.connect(apply_triggers)
		campaign_dialog=CampaignDialog.new()
		add_child(campaign_dialog)
		campaign_dialog.exported.connect(func(path): report("Exported campaign   /   "+path,BRAND))
		export_dialog=ExportDialog.new()
		add_child(export_dialog)
		export_dialog.edit_requested.connect(edit_game_map)
		export_dialog.exported.connect(func(path): report("Exported game   /   "+path,BRAND))
		faction_dialog=FactionDialog.new()
		add_child(faction_dialog)
		faction_dialog.applied.connect(apply_factions)
		_make_build_dialog()
		object_dialog=ObjectDialog.new()
		add_child(object_dialog)
		object_dialog.applied.connect(apply_objects)
		sprite_dialog=SpriteDialog.new()
		add_child(sprite_dialog)
		sprite_dialog.applied.connect(apply_sprites)
		retail_dialog=RetailUnits.new()
		add_child(retail_dialog)
		retail_dialog.applied.connect(apply_retail)
	get_tree().auto_accept_quit = false
	controls = Control.new()
	controls.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	controls.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(controls)
	dialog = FileDialog.new()
	dialog.access = FileDialog.ACCESS_FILESYSTEM
	dialog.use_native_dialog = false
	dialog.file_selected.connect(_file_chosen)
	add_child(dialog)
	picker = ConfirmationDialog.new()
	picker.title = "StarCraft 64   /   Choose a scenario"
	picker.ok_button_text = "Open map"
	var panel := VBoxContainer.new()
	picker_info = Label.new()
	panel.add_child(picker_info)
	catalog_list = ItemList.new()
	catalog_list.custom_minimum_size = Vector2(620,360)
	catalog_list.item_activated.connect(func(_i): picker.hide(); _open_member())
	panel.add_child(catalog_list)
	if not standalone:
		pc_new=Button.new()
		pc_new.text="New PC map…"
		pc_new.pressed.connect(func(): picker.hide(); pc_builder.begin(pc_edition))
		pc_new.hide()
		panel.add_child(pc_new)
	picker.add_child(panel)
	picker.confirmed.connect(_open_member)
	add_child(picker)
	guard = ConfirmationDialog.new()
	guard.title = "Discard unsaved changes?"
	guard.dialog_text = "Save first if you want to keep your edits."
	guard.ok_button_text = "Discard"
	guard.confirmed.connect(func(): pending.call())
	add_child(guard)
	get_window().files_dropped.connect(_drop)
	rebuild()
	var args := OS.get_cmdline_user_args()
	if not standalone and DisplayServer.get_name()=="headless" and not args.is_empty() and args[0] in ["--export-game","--export-campaign"]:
		call_deferred("export_from_args",args)

func export_from_args(args: PackedStringArray) -> void:
	var result := Exporter.from_args(args)
	print(JSON.stringify(result))
	get_tree().quit(1 if result.has("error") else 0)

func pc_action(id: int) -> void:
	match id:
		0: pc_builder.begin(map.member.left(2),map.tileset)
		1: choose("pc_save")
		2: choose("delta")
		3: edit_campaign()
		4: _start_forge()
		5: _reveal_forge()
		6: _reload_forge()
		7: choose("animate")
		8: preview_cinematic()

func play_menu_music() -> void:
	if map!=null and PC.is_pc(map.member):
		menu_music.select(map.member,map.music,"menu")
	else:
		menu_music.select(pc_edition,catalog_music,"menu")

func preview_cinematic() -> void:
	if map==null or map.films.is_empty() or cinema!=null or sim!=null:
		return
	menu_music.silence()
	cinema=Battlefield.Cinematic.new()
	add_child(cinema)
	cinema.finished.connect(func():
		cinema=null
		play_menu_music())
	if not cinema.play(map.member,map.films):
		report("The original movie could not be opened.",GOLD)

func show_pc_options() -> void:
	pc_options.set_item_disabled(pc_options.get_item_index(8),map.films.is_empty())
	for id in [4,5,6]:
		pc_options.set_item_disabled(pc_options.get_item_index(id),Catalog.has_content(map.objects) if id==4 else forge.working_file.is_empty())
	pc_options.position=Vector2i(22,333)
	pc_options.popup()

func request_pc_map(options: Dictionary) -> void:
	if options.local:
		create_pc_map(options,art)
	else:
		pc_request=options
		start_scan(catalog_rom,options.entry)

func create_pc_map(options: Dictionary,atlas: Atlas,tracks: Dictionary={}) -> void:
	if atlas==null or atlas.frames.size()!=228:
		report("Reopen the selected source with both PC games together for complete artwork.",GOLD)
		return
	var draft := PCBuilder.create(atlas,options.entry,options.name,options.width,options.height,options.starts)
	if draft==null:
		report("Could not prepare a battlefield from this tileset.",RED)
		return
	if options.reuse and map!=null:
		var assets: Dictionary=map.objects.duplicate(true)
		assets.units=[]
		assets.erase("mission")
		for resource in Catalog.Harvest.extra(assets):
			resource.nodes=[]
		if assets.has("factions"):
			assets.assignments.fill(-1)
		draft.objects=Catalog.overlay(assets,draft.width,draft.height)
		if draft.objects.is_empty():
			report("Could not reuse this catalog on the new field. The previous map is unchanged.",RED)
			return
	draft.music=map.music if options.local and map!=null else tracks
	use_scenario(draft,atlas)
	dirty=true
	report("New PC map. F6 adds objects, F8 imports sprites and F11 builds your game.",BRAND)

func save_pc(path: String) -> void:
	if path.get_extension().to_lower()!="lwpc":
		path+=".lwpc"
	if PC.write(path,PC.capture(map,art,race)):
		pc_path=path
		dirty=false
		report("Saved "+path.get_file()+" with PC assets and custom definitions.",BRAND)
	else:
		report("Cannot save this PC project. Check the artwork, folder and 32 MiB size limit.",RED)

func export_draft() -> Dictionary:
	if map==null:
		return project
	if not PC.is_pc(map.member):
		report("Open a PC map or LoreWars project for desktop export.",GOLD)
		return {}
	var doc := PC.capture(map,art,race)
	if doc.is_empty():
		report("Keep StarCraft and Brood War together and reopen the map to include shared art.",GOLD)
	return doc

func _make_build_dialog() -> void:
	build_dialog = ConfirmationDialog.new()
	build_dialog.title = "Build N64 ROM"
	build_dialog.ok_button_text = "Choose output…"
	var panel := VBoxContainer.new()
	panel.custom_minimum_size.x = 510
	panel.add_theme_constant_override("separation",12)
	build_mode = OptionButton.new()
	build_mode.add_item("Retail cartridge   ·   Original size (32 MiB)")
	build_mode.add_item("Homebrew   ·   RealityDevKit preview")
	build_mode.add_item("Expanded retail   ·   Map and custom units (64 MiB)")
	build_mode.item_selected.connect(_build_details)
	panel.add_child(build_mode)
	build_note = Label.new()
	build_note.custom_minimum_size.x=510
	build_note.size.x=510
	build_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	panel.add_child(build_note)
	var help := Label.new()
	help.text = "Choose a new file. Your original ROM stays unchanged.\nUse Save patch separately to keep an editable copy."
	panel.add_child(help)
	build_dialog.add_child(panel)
	build_dialog.confirmed.connect(_choose_build_file)
	add_child(build_dialog)

func _build_details(index: int) -> void:
	var delta: Dictionary = map.changes()
	var summary := "%s   ·   %d tiles changed   ·   %d units edited" % [map.title,delta.terrain.size(),delta.units.size()+delta.get("added",[]).size()+map.objects.units.size()]
	if not map.retail.is_empty():
		summary+="   ·   Slots edited  %d"%map.retail.size()
	var detail := "Start the original game and choose this map. Its compressed data must fit the original slot."
	if index==2:
		detail = "Places the map in a new 32 MiB bank. Use F6 to place custom units and F8 to assign Idle sprites."
		if not map.objects.types.is_empty():
			var ids := Catalog.index(map.objects.types).keys()
			ids.sort()
			var names := PackedStringArray()
			for i in mini(ids.size(),4):
				names.append("%d  %s"%[256+i,object_index[ids[i]].name])
			if ids.size()>4:
				names.append("+%d more"%(ids.size()-4))
			summary+="\nNew IDs    "+"    ·    ".join(names)
			detail = "Includes custom names, sprites and placements. Ground units use Marine behavior and stats, air units use Wraith behavior and stats. F6 combat and production settings stay on desktop. Use 8 MiB RAM. Start a fresh mission."
	if index!=1 and not rom_storage.is_empty():
		summary+="\nMap slot   %d bytes     ·     Trailing zeros   %d bytes (reserved)"%[rom_storage.stored_bytes,rom_storage.trailing_zeros]
	if index==1:
		detail = "Launch this map directly in the native N64 preview. Uses cartridge graphics and data. Campaign scripts and cinematics are unavailable."
	build_note.text = summary+"\n\n"+detail
	build_dialog.ok_button_text = "Choose output…" if FileAccess.file_exists(rom) else "Choose US ROM…"

func _rom_unit_problem() -> String:
	var doc: Dictionary=map.objects
	if not Catalog.has_content(doc) and doc.units.is_empty():
		return ""
	if doc.has("mission") or doc.has("abilities") or doc.has("factions") or doc.has("economy") or not doc.weapons.is_empty() or not doc.upgrades.is_empty():
		return "Save a patch first. Custom weapons, upgrades, abilities, races, resources and triggers require desktop play."
	if doc.types.is_empty() or doc.types.size()>64:
		return "Use 1–64 custom units in F6 for an expanded ROM."
	if doc.units.is_empty() or map.units.size()+doc.units.size()>Scenario.MAX_PLACED:
		return "Place at least one F6 unit. Keep all placements within the 700 record limit."
	for t in doc.types:
		if t.role>=2:
			return "Custom buildings require desktop play. Choose Ground or Air for "+t.name+"."
		if not Scenario.Retail.valid_name(t.name):
			return "Use printable ASCII for the N64 unit name "+t.name+"."
		if Sprites.clip(doc.get("sprites",Sprites.empty()),t.id,"idle").is_empty():
			return "Open F8 and assign an Idle sprite to "+t.name+"."
	return ""

func _show_build_dialog() -> void:
	if map==null or not map.member.begins_with("008/") or scanning or sim!=null:
		report("Open a cartridge map before building a ROM.",GOLD)
		return
	var delta: Dictionary = map.changes()
	if not delta.fog.is_empty() or not delta.locations.is_empty():
		report("Save a patch first, then undo fog and location edits before building a ROM.",GOLD)
		return
	var problem := _rom_unit_problem()
	if not problem.is_empty():
		report(problem,GOLD)
		return
	var extended: bool=not map.objects.types.is_empty()
	for mode in [0,1]:
		build_mode.set_item_disabled(mode,extended)
	if extended:
		build_mode.select(2)
	_build_details(build_mode.selected)
	build_dialog.popup_centered(Vector2i(585,342))

func _choose_build_file() -> void:
	build_source = rom if FileAccess.file_exists(rom) else ""
	choose("build_source" if build_source.is_empty() else "build_output")

func _build_rom(path: String) -> void:
	if scanning or map==null or not map.member.begins_with("008/") or build_source.is_empty():
		return
	if FileAccess.file_exists(path):
		report("Choose a new filename. Existing files are protected.",RED)
		return
	var target: String=BUILD_TARGETS[build_mode.selected]
	if not map.objects.types.is_empty() and target!="expanded":
		report("Choose Expanded retail for new unit IDs and sprites.",GOLD)
		return
	var build := {"target":target,"path":path,"patch":map.changes()}
	var error := worker.start(Bridge.run.bind(build_source,map.member,Bridge.script_path(),"",false,build))
	if error!=OK:
		report("Could not start the ROM builder.",RED)
		return
	scanning = true
	building_rom = true
	build_name = path.get_file()
	rebuild()
	report("Building "+path.get_file()+" from a verified US cartridge…",GOLD)

func _make_asset_tools() -> void:
	unlock = ConfirmationDialog.new()
	unlock.title = "Game Assets"
	unlock.confirmed.connect(_unlock)
	unlock.canceled.connect(func(): password_field.clear(); pc_archive=""; locked_member=""; pc_request={})
	var panel := VBoxContainer.new()
	var help := Label.new()
	help.name = "Details"
	panel.add_child(help)
	password_field = LineEdit.new()
	password_field.secret = true
	password_field.placeholder_text = "Archive password"
	password_field.max_length = 128
	password_field.text_submitted.connect(func(_v): unlock.hide(); _unlock())
	panel.add_child(password_field)
	unlock.add_child(panel)
	add_child(unlock)
	tiles_dialog = ConfirmationDialog.new()
	tiles_dialog.ok_button_text = "Use tile"
	tile_list = ItemList.new()
	tile_list.custom_minimum_size = Vector2(820,470)
	tile_list.max_columns = 0
	tile_list.fixed_column_width = 68
	tile_list.fixed_icon_size = Vector2i(48,48)
	tile_list.icon_mode = ItemList.ICON_MODE_TOP
	tile_list.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	tile_list.item_activated.connect(func(_i): tiles_dialog.hide(); _choose_tile())
	tiles_dialog.confirmed.connect(_choose_tile)
	tiles_dialog.add_child(tile_list)
	add_child(tiles_dialog)

func _pc_archive(path: String, member := "") -> void:
	pc_archive = path
	locked_member = member
	unlock.title = "PC Game Assets"
	var help: Label = unlock.find_child("Details",true,false)
	help.text = "Unlock locally. Keep both archive sets together.\nThe password lasts for this session."
	if not locked_member.is_empty() and not locked_member.contains("-T"):
		unlock.title = "First Strike"
		help.text = "Enter the Game Assets password for the StarCraft 64 layout.\nThe PC disc supplies the artwork and gameplay tables."
	unlock.ok_button_text = "Unlock"
	password_field.clear()
	unlock.popup_centered(Vector2i(570,161))
	password_field.grab_focus()

func _pc_file(path: String) -> void:
	if path.get_extension().to_lower() in ["zip","001"]:
		confirm(_pc_archive.bind(path))
	else:
		confirm(start_scan.bind(path,""))

func _assets() -> void:
	locked_member = ""
	pc_archive = ""
	unlock.title = "Game Assets"
	if not session_key.is_empty():
		_show_catalog()
		return
	var cached := FileAccess.file_exists(Bridge.local_assets().path_join("Catalog.zip"))
	var help: Label = unlock.find_child("Details",true,false)
	help.text = ("Open the encrypted ZIPs on this computer." if cached else "Download six encrypted ZIPs from GitHub (27 MB).") + "\nThe password stays on this computer for this session."
	unlock.ok_button_text = "Unlock" if cached else "Download and unlock"
	password_field.clear()
	unlock.popup_centered(Vector2i(514,161))
	password_field.grab_focus()

func _unlock() -> void:
	if password_field.text.is_empty():
		report("Enter the Game Assets password to unlock the maps.",GOLD)
		return
	var path := pc_archive if not pc_archive.is_empty() else Bridge.local_assets()
	pending_key = password_field.text
	password_field.clear()
	downloading = pc_archive.is_empty() and not FileAccess.file_exists(path.path_join("Catalog.zip"))
	pc_archive = ""
	var member := locked_member
	locked_member = ""
	start_scan(path,member)

func clear_source() -> void:
	menu_music.silence()
	catalog_music={}
	pc_request={}
	pc_edition=""
	locked_member = ""
	pc_archive = ""
	session_key = ""
	pending_key = ""
	catalog_rom = ""
	requested_rom = ""
	available_maps.clear()
	catalog_target=-1
	opened_terran=false
	catalog_list.clear()
	tile_list.clear()
	art = null
	rom = ""
	forge.working_file = ""

func clear_source_and_rebuild() -> void:
	clear_source()
	rebuild()
	report("Game Assets locked.",BRAND)

func _lock() -> void:
	if not standalone:
		export_dialog.entries.clear()
		campaign_dialog.entries.clear()
		campaign_dialog.routes.clear()
		campaign_dialog.seed={}
	reset_project(Model.fresh(),"")
	report("Game Assets locked. The encrypted ZIPs are available offline.",BRAND)

func _palette(show_units := false) -> void:
	if art==null or (show_units and unit_idx<0):
		return
	unit_palette = show_units
	tile_list.clear()
	tile_list.fixed_column_width = 172 if show_units else 68
	tile_list.fixed_icon_size = Vector2i(68,68) if show_units else Vector2i(48,48)
	tile_list.max_text_lines = 2 if show_units else 1
	tiles_dialog.ok_button_text = "Set unit type" if show_units else "Use tile"
	var seen := {}
	if show_units:
		seen = art.frames
	else:
		for t in map.tiles:
			seen[t] = true
		if PC.is_pc(map.member):
			# Original maps begin with only a handful of tiles. Offer the
			# entire PC set, suppressing identical CV5 variants.
			var known := {}
			for id in art.table.size()/2:
				var mega: int=art.table.decode_u16(2*id)
				var key: int=mega*2+int(bool(art.play.groups[id/16]&128))
				if mega and not known.has(key):
					seen[id]=true
					known[key]=true
	var ids := seen.keys()
	ids.sort()
	for t in ids:
		var area: Rect2 = art.frames[t] if show_units else art.tile(t)
		if not area.has_area():
			continue
		var icon := AtlasTexture.new()
		icon.atlas = art.units if show_units else art.terrain
		icon.region = area
		var label := "%d   %s" % [t,unit_label(t)] if show_units else str(t)
		var idx := tile_list.add_item(label,icon)
		tile_list.set_item_metadata(idx,t)
		if t==(map.units[unit_idx][2] if show_units else terrain_id):
			tile_list.select(idx)
	if show_units:
		tiles_dialog.title = "Unit types   /   %d entries" % tile_list.item_count
	else:
		tiles_dialog.title = "%s   /   %d tiles" % [Atlas.ERA[map.tileset],tile_list.item_count]
	tiles_dialog.popup_centered()
	tile_list.ensure_current_is_visible()

func _choose_tile() -> void:
	var selected := tile_list.get_selected_items()
	var name_key := "u2" if unit_palette else "tile"
	if not selected.is_empty() and fields.has(name_key):
		fields[name_key].value = tile_list.get_item_metadata(selected[0])
	tile_list.clear()

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		confirm(menu_music.quit_application)

func _exit_tree() -> void:
	if worker.is_started():
		worker.wait_to_finish()

func confirm(callback: Callable) -> void:
	if scanning:
		report("Wait for the scan to finish.",GOLD)
	elif dirty:
		pending = callback
		guard.popup_centered()
	else:
		callback.call()

func report(message: String, tint := MUTED) -> void:
	notice = message
	hint_color = tint
	queue_redraw()

func style(color: Color, radius := 6) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = color
	box.set_corner_radius_all(radius)
	return box

func put_button(label: String, x: int, y: int, w: int, callback: Callable, active := false, tall := 34) -> Button:
	var node := Button.new()
	node.text = label
	node.position = Vector2(x,y)
	node.size = Vector2(w,tall)
	node.focus_mode = Control.FOCUS_NONE
	node.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	node.add_theme_font_size_override("font_size",14)
	node.add_theme_color_override("font_color",INSET if active else WHITE)
	node.add_theme_color_override("font_hover_color",INSET if active else WHITE)
	node.add_theme_color_override("font_pressed_color",WHITE)
	node.add_theme_stylebox_override("normal",style(BRAND if active else Color("273a4a")))
	node.add_theme_stylebox_override("hover",style(BRAND.lightened(0.15) if active else Color("39556b")))
	node.add_theme_stylebox_override("pressed",style(Color("33657a")))
	node.pressed.connect(callback)
	controls.add_child(node)
	return node

func put_spin(key: String, x: int, y: int, w: int, limits: Vector2i, value: int, callback: Callable) -> void:
	var input := SpinBox.new()
	input.position = Vector2(x,y)
	input.size = Vector2(w,34)
	input.min_value = limits.x
	input.max_value = limits.y
	input.value = value
	input.update_on_text_changed = false
	var field := input.get_line_edit()
	field.add_theme_font_size_override("font_size",15)
	field.add_theme_color_override("font_color",WHITE)
	field.add_theme_stylebox_override("normal",style(INSET))
	input.value_changed.connect(func(v): callback.call(int(v)))
	fields[key] = input
	controls.add_child(input)

func unit_label(id: int) -> String:
	if map.retail.has(id) and not map.retail[id][7].is_empty():
		return map.retail[id][7]
	return art.labels[id] if art!=null and id>=0 and id<art.labels.size() else "Type %d"%id

func edit_sprites() -> void:
	if scanning or sim!=null or standalone:
		return
	if map!=null and PC.is_pc(map.member) and art!=null:
		var roster := ObjectTemplates.Rules.from_tables(art)
		ObjectTemplates.Rules.overrides(roster,map.game_sections)
		var selected := overlay_id
		if selected<0 and unit_idx>=0:
			selected=map.units[unit_idx][2]
		sprite_dialog.open_draft(map.objects,selected,roster,art.native)
	else:
		sprite_dialog.open_draft(project if map==null else map.objects,kind if map==null else overlay_id)

func apply_sprites(book: Dictionary) -> void:
	var before := snapshot()
	var doc: Dictionary=project if map==null else map.objects
	Sprites.assign(doc,book)
	if map!=null and JSON.stringify(map.changes(),"\t").to_utf8_buffer().size()>Catalog.LIMIT:
		map.restore(before)
		report("Artwork exceeds the 8 MiB patch budget. Try smaller sheets.",GOLD)
		return
	record(before)
	rebuild()
	report("Artwork applied. Save the project or patch to keep it. F5 starts a playtest.",BRAND)

func edit_retail() -> void:
	if map==null or sim!=null or scanning:
		return
	var id := retail_brush
	var team := retail_owner
	if id<0 and unit_idx>=0:
		id=map.units[unit_idx][2]
		team=map.units[unit_idx][3]
	retail_dialog.open_draft(map,art,id,team)

func apply_retail(rows: Array,id: int,team: int) -> void:
	var before := snapshot()
	var error: String=map.set_retail(rows)
	if not error.is_empty():
		report(error,RED)
		return
	record(before)
	overlay_id=-1
	retail_brush=id
	retail_owner=team
	layer="Units"
	rebuild()
	if id>=0:
		report("Place %s for owner %d with left-click. Right-click or Esc stops placing."%[unit_label(id),team],BRAND)
	else:
		report("%d edited retail slots on this map. Save patch to keep these changes."%map.retail.size(),BRAND)

func edit_objects() -> void:
	if map==null:
		object_dialog.open_draft(project,kind,Vector2i(Model.W,Model.H),brush_side)
	else:
		object_dialog.open_draft(map.objects,overlay_id,Vector2i(map.width,map.height),overlay_owner,
			ObjectTemplates.from_map(art,map.game_sections))

func edit_triggers() -> void:
	if sim==null and not standalone and not scanning:
		trigger_dialog.open_draft(project if map==null else map.objects,map)

func apply_triggers(data: Dictionary) -> void:
	var before := snapshot()
	if map==null:
		project=data
	else:
		map.objects=data
		if JSON.stringify(map.changes(),"\t").to_utf8_buffer().size()>Catalog.LIMIT:
			map.restore(before)
			report("Combined changes exceed the 8 MiB patch budget.",GOLD)
			return
	record(before)
	rebuild()
	report("Triggers applied. F5 tests the mission. "+("Save patch" if map!=null else "Save")+" to keep it.",BRAND)

func edit_game_map(index: int) -> void:
	# The game owns a snapshot of every map. Never redirect Ctrl+S to an
	# external source project when the selected snapshot is opened.
	if index<0 or index>=export_dialog.entries.size():
		return
	var doc: Dictionary=export_dialog.entries[index]
	if doc.has("pc_version"):
		var state := PC.unpack(doc)
		if state.is_empty():
			export_dialog.message("Check the selected map name and artwork.",GOLD)
			return
		clear_source()
		race=state.race
		use_scenario(state.map,state.art)
	else:
		var draft := Model.validate(doc)
		if draft.is_empty():
			export_dialog.message("Check the selected map name and definitions.",GOLD)
			return
		reset_project(draft,"")
	export_dialog.editing=index
	export_dialog.hide()
	report("Editing a game project. F11 returns to the map list. Ctrl+S saves the game project.",BRAND)

func edit_campaign() -> void:
	if sim==null and not standalone and not scanning:
		var doc := export_draft()
		if not doc.is_empty():
			campaign_dialog.open_draft(doc)

func edit_export() -> void:
	if sim==null and not standalone and not scanning:
		var doc := export_draft()
		if not doc.is_empty():
			export_dialog.open_draft(doc)

func edit_factions() -> void:
	if sim!=null or standalone or scanning:
		return
	if map==null:
		faction_dialog.open_draft(project,Vector2i(Model.W,Model.H))
	else:
		faction_dialog.open_draft(map.objects,Vector2i(map.width,map.height),map)

func apply_factions(data: Dictionary) -> void:
	var before := snapshot()
	if map==null:
		project=data
	else:
		map.objects=data
		if JSON.stringify(map.changes(),"\t").to_utf8_buffer().size()>Catalog.LIMIT:
			map.restore(before)
			report("The patch exceeds 8 MiB. Reduce the artwork or roster.",GOLD)
			return
	record(before)
	rebuild()
	report("Race settings applied. F5 tests the matchup. Save to keep the changes.",BRAND)

func edit_abilities() -> void:
	edit_objects()
	object_dialog.switch_page(4)

func apply_objects(data: Dictionary,id: int,owner: int) -> void:
	var before := snapshot()
	if map==null:
		project=data
		brush_side=owner
		kind=id
		brush=id+5
	else:
		retail_brush=-1
		map.objects=data
		if (data.has("mission") or data.has("sprites") or data.has("abilities") or data.has("factions")) and JSON.stringify(map.changes(),"\t").to_utf8_buffer().size()>Catalog.LIMIT:
			map.restore(before)
			report("Combined changes exceed the 8 MiB patch budget. Try smaller sheets.",GOLD)
			return
		if id>=0:
			layer="Units"
		overlay_id=id
		overlay_owner=owner
	record(before)
	rebuild()
	if map==null:
		report("Left-click to place. Right-click to remove.",BRAND)
	elif id>=0:
		report("Owner %d   /   Place %s with left-click. Right-click removes a custom object."%[owner,object_index[id].name],BRAND)
	else:
		report("Select a map unit or open the Object Editor to add a type.")

func place_overlay(at: Vector2i,erase: bool) -> void:
	if not Catalog.Harvest.node_at(map.objects,at).is_empty():
		report("Move the resource in F10 before placing a unit here.",GOLD)
		return
	var before := snapshot()
	var rows: Array=map.objects.units
	var found := rows.find_custom(func(a): return a[2]==at.x and a[3]==at.y)
	if erase:
		if found>=0:
			rows.remove_at(found)
	elif found<0:
		for u in map.units:
			if Vector2i(int(u[0])/32,int(u[1])/32)==at:
				report("Choose a free tile away from map units.",GOLD)
				return
		rows.append([overlay_id,overlay_owner,at.x,at.y])
	record(before)

func rebuild() -> void:
	for child in controls.get_children():
		controls.remove_child(child)
		child.queue_free()
	fields.clear()
	if scanning:
		queue_redraw()
		return
	if sim==null:
		put_button("New",186,18,51,func(): confirm(_new_project))
		put_button("Open",243,18,59,func(): choose("open"))
		put_button("Game Assets",308,18,103,_assets,true)
		put_button("ROM",417,18,48,func(): choose("rom"))
		put_button("PC ISO",471,18,65,func(): choose("iso")).tooltip_text="Open a PC ISO or encrypted Data ZIP. Keep both games together for shared art."
		var pc := map!=null and PC.is_pc(map.member)
		put_button("Save project" if pc else "Save patch" if map!=null else "Save",543,18,109,save)
		put_button("Undo",665,18,68,history.bind(false))
		put_button("Redo",741,18,68,history.bind(true))
		put_button("Grid",817,18,60,_grid,grids)
		object_index=Catalog.index(project.types if map==null else map.objects.types)
		sprite_bank.load_book(project if map==null else map.objects)
		put_button("Abilities   F9",513,86,105,edit_abilities,false,32).tooltip_text="Create spells and equip them on units or buildings"
		put_button("Sprites   F8",411,86,96,edit_sprites,false,32).tooltip_text="Open the Sprite and Animation Manager"
		put_button("Races   F10",624,86,92,edit_factions,false,32).tooltip_text="Set up custom races and starting forces"
		put_button("Triggers   F12",722,86,125,edit_triggers,false,32).tooltip_text="Create mission events, conditions and actions"
		if map == null:
			put_button("Export Game   F11",853,86,173,edit_export,true,32).tooltip_text="Create a standalone Windows or Linux game"
			if not object_index.has(kind):
				kind=0
				brush=0
			var selected_type: Dictionary=object_index[kind]
			put_button("Save as",889,18,94,func(): choose("save"))
			put_button("Playtest   F5",1080,18,170,toggle_test,true)
			if not session_key.is_empty():
				put_button("Lock",992,18,78,clear_source_and_rebuild)
			for i in Model.LABELS.size():
				var tool := Model.GAS_BRUSH if i==5 else i
				put_button(Model.LABELS[i],54,132+i*38,135,set_brush.bind(tool),brush==tool)
			quick_types=project.types.slice(0,4)
			if selected_type not in quick_types:
				quick_types[3]=selected_type
			for i in quick_types.size():
				var t: Dictionary=quick_types[i]
				put_button(t.name,54,410+i*43,135,set_brush.bind(t.id+5),brush==t.id+5).clip_text=true
			put_button("Object Editor    F6",21,664,167,edit_objects,true)
			put_button("Blue",21,621,80,set_side.bind(0),brush_side==0)
			put_button("Red",108,621,80,set_side.bind(1),brush_side==1)
			var linked := Catalog.find(project.weapons,selected_type.weapon)
			for i in 5:
				var key: String=Model.KEYS[i]
				var shared := not linked.is_empty() and key in ["damage","range","delay"]
				var value: int=linked[key] if shared else selected_type[key]
				put_spin(key,1144,233+i*55,104,Vector2i(Model.MINIMA[i],Model.MAXIMA[i]),value,set_stat.bind(i))
				if shared:
					fields[key].editable=false
					fields[key].tooltip_text="Edit "+linked.name+" in Object Editor → Weapons."
			var name_edit := LineEdit.new()
			name_edit.position = Vector2(1061,159)
			name_edit.size = Vector2(187,36)
			name_edit.max_length = 16
			name_edit.text = object_index[kind].name
			name_edit.text_submitted.connect(func(_n): name_edit.release_focus())
			name_edit.focus_exited.connect(func(): rename_kind(name_edit.text))
			controls.add_child(name_edit)
			put_button("Try CHK layers",1063,568,185,func(): confirm(_demo_chk))
			put_button("Campaign Editor",1063,611,185,edit_campaign,true).tooltip_text="Campaign Editor   /   Ctrl+F11"
			put_button("Sample map",1063,654,185,func(): confirm(_sample))
		else:
			unit_idx=clampi(unit_idx,0,map.units.size()-1) if not map.units.is_empty() else -1
			if not object_index.has(overlay_id):
				overlay_id=-1
			if pc:
				put_button("Export Game   F11",853,86,173,edit_export,true,32).tooltip_text="Build a single executable with the current PC map and assets"
			else:
				var build_button := put_button("Build N64 ROM",853,86,173,_show_build_dialog,true,32)
				build_button.disabled = not map.member.begins_with("008/")
				build_button.tooltip_text = "Open a verified cartridge map first." if build_button.disabled else "Build a private retail or homebrew cartridge image."
			put_button("Load patch",891,18,114,func(): choose("patch"))
			var copy := put_button("Save CHK copy",1014,18,142,func(): choose("copy"))
			copy.disabled=Catalog.has_content(map.objects)
			if copy.disabled:
				copy.tooltip_text="Custom definitions require Save patch."
			if not session_key.is_empty():
				put_button("Lock",1164,18,85,func(): confirm(_lock))
			elif not available_maps.is_empty():
				put_button("Maps",1164,18,85,_show_catalog)
			for i in 4:
				var label: String = ["Terrain","Units","Locations","Fog"][i]
				var layer_button := put_button(label,22,144+i*39,166,_map_mode.bind(label),layer==label)
				layer_button.disabled = (i==2 and map.locations.is_empty()) or (i==3 and map.fog.is_empty())
			if layer=="Terrain":
				put_spin("tile",22,334,117 if art!=null else 165,Vector2i(0,65535),terrain_id,_set_tile)
				if art!=null:
					put_button("Tile palette",22,374,166,_palette,false,30)
			elif layer=="Units":
				put_button("Object Editor    F6",22,336,166,edit_objects,true)
				put_button("Retail Units    F7",22,375,166,edit_retail,retail_brush>=0,30)
				if overlay_id>=0 or retail_brush>=0:
					put_button("Select map units",1062,541,185,_map_mode.bind("Units"))
				elif art!=null and unit_idx>=0:
					put_button("Choose unit type",1062,541,185,_palette.bind(true))
			elif layer=="Fog":
				put_spin("fog",22,334,165,Vector2i(1,8),fog_player+1,func(v): fog_player = v-1; queue_redraw())
			elif layer=="Locations":
				put_spin("location",22,334,165,Vector2i(1,map.locations.size()),location_idx+1,func(v): location_idx = v-1; queue_redraw())
			put_button("−",22,414,44,_zoom.bind(-1))
			put_button("Fit",73,414,64,_fit)
			put_button("+",144,414,44,_zoom.bind(1))
			if pc:
				put_button("PC project   …",22,505,166,show_pc_options).tooltip_text="New map, Save as, patches and ChkForge"
				put_button("Save patch",22,546,166,func(): choose("delta"))
				put_button("Campaign Editor",22,587,166,edit_campaign)
			else:
				var forge_button := put_button("Edit in ChkForge",22,505,166,_start_forge)
				forge_button.disabled=copy.disabled
				forge_button.tooltip_text=copy.tooltip_text
				put_button("Show copy",22,546,166,_reveal_forge).disabled = forge.working_file.is_empty()
				put_button("Reload edits",22,587,166,_reload_forge).disabled = forge.working_file.is_empty()
			put_button("Skirmish   F5",22,646,166,toggle_test,true)
			put_button(["Zerg","Terran","Protoss"][race]+"   ›",1062,653,185,cycle_race)
			put_button("Previous",1062,202,89,cycle_unit.bind(-1))
			put_button("Next",1158,202,89,cycle_unit.bind(1))
			if unit_idx >= 0:
				var limits := [map.width*32-1,map.height*32-1,227 if unit_idx>=map.original_units.size() else 65535,11]
				for i in 4:
					put_spin("u"+str(i),1136,276+i*52,112,Vector2i(0,limits[i]),map.units[unit_idx][i],set_unit_field.bind(i))
				put_button("Center unit",1062,498,185,_center)
	queue_redraw()

func _grid() -> void:
	grids = not grids
	rebuild()

func _new_project() -> void:
	reset_project(Model.fresh(false),"")

func _sample() -> void:
	reset_project(Model.fresh(),"")

func reset_project(data: Dictionary, path: String) -> void:
	if not standalone:
		export_dialog.editing=-1
	project = data
	project_path = path
	map = null
	pc_path=""
	clear_source()
	brush = 0
	kind = 1
	offset = Vector2i.ZERO
	cell_size = 25
	reset_history()
	report("Standalone project ready. Select a unit brush to edit its stats.",BRAND)

func reset_history() -> void:
	sim = null
	undo.clear()
	redo.clear()
	stroke = {}
	dragging = false
	dirty = false
	rebuild()

func snapshot() -> Dictionary:
	return map.current() if map!=null else project.duplicate(true)

func record(before: Dictionary) -> void:
	if before.is_empty() or before == snapshot():
		return
	undo.append(before)
	if undo.size()>40:
		undo.pop_front()
	redo.clear()
	dirty = true
	queue_redraw()

func history(forward: bool) -> void:
	if sim!=null or scanning:
		return
	var src: Array = redo if forward else undo
	var dst: Array = undo if forward else redo
	if src.is_empty():
		report("Nothing to redo." if forward else "Nothing to undo.")
		return
	dst.append(snapshot())
	var value: Dictionary = src.pop_back()
	if map!=null:
		retail_brush=-1
		map.restore(value)
	else:
		project = value
	dirty = true
	rebuild()
	report("Edit restored." if forward else "Edit undone.",BRAND)

func set_brush(v: int) -> void:
	brush = v
	if brush>=5:
		kind = brush-5
	rebuild()
	report("Left-click to place. Right-click to remove." if v>=5 else "Drag to paint. Right-click to erase.")

func set_side(v: int) -> void:
	brush_side = v
	rebuild()

func set_stat(value: int, index: int) -> void:
	var before := snapshot()
	object_index[kind][Model.KEYS[index]] = value
	record(before)

func rename_kind(txt: String) -> void:
	var name_text := txt.strip_edges()
	if name_text.is_empty() or name_text==object_index[kind].name:
		return
	var before := snapshot()
	object_index[kind].name = name_text
	record(before)
	call_deferred("rebuild")

func _map_mode(mode: String) -> void:
	retail_brush=-1
	overlay_id=-1
	layer = mode
	rebuild()
	match layer:
		"Terrain": report("Right-click to sample a tile. Drag to paint.")
		"Units": report("Select a unit. Right-click a tile to move the selected unit.")
		"Locations": report("Choose a slot and drag to set its bounds. Location 64 stays untouched.")
		"Fog": report("Paint fog for one player. Right-click to clear it.")

func _set_tile(v: int) -> void:
	terrain_id = v
	queue_redraw()

func set_unit_field(v: int, index: int) -> void:
	if map == null or unit_idx < 0:
		return
	var before := snapshot()
	map.units[unit_idx][index] = v
	record(before)

func occupied(at: Vector2i) -> bool:
	for existing in map.units:
		if Vector2i(int(existing[0])/32,int(existing[1])/32)==at:
			return true
	return false

func add_native_unit(at: Vector2i) -> void:
	if map==null or not inside(at) or map.unit_start<=0 or map.units.size()>=Scenario.MAX_PLACED:
		report("A UNIT section and fewer than 700 placements are required.",GOLD)
		return
	var row: Array=map.units[unit_idx] if unit_idx>=0 else [0,0,0,0]
	if retail_brush>=0:
		row=[0,0,retail_brush,retail_owner]
		if occupied(at):
			report("That tile already has a unit. Pick another tile.",GOLD)
			return
	if row[2]>227 or row[3]>11:
		report("Choose a native type and owner before placing a unit.",GOLD)
		return
	var before := snapshot()
	map.units.append([at.x*32+16,at.y*32+16,row[2],row[3]])
	unit_idx=map.units.size()-1
	record(before)
	rebuild()
	if retail_brush>=0:
		report("Placed %s. Click to place another, or press Esc to select units."%unit_label(retail_brush),BRAND)
		return
	report("New placement. Choose a type and owner or press Delete to remove it.",BRAND)

func remove_native_unit() -> void:
	if unit_idx<0 or unit_idx<map.original_units.size():
		report("Existing records can be moved or changed. Delete removes new placements only.",GOLD)
		return
	var before := snapshot()
	map.units.remove_at(unit_idx)
	record(before)
	rebuild()

func cycle_unit(direction: int) -> void:
	if map.units.is_empty():
		return
	retail_brush=-1
	overlay_id=-1
	unit_idx = posmod(unit_idx+direction,map.units.size())
	layer = "Units"
	_center()
	rebuild()

func _center() -> void:
	var u: Array = map.units[unit_idx]
	offset = Vector2i(int(u[0])/32,int(u[1])/32) - visible_cells()/2
	clamp_offset()
	queue_redraw()

func visible_cells() -> Vector2i:
	return Vector2i(MAP_SIZE/float(cell_size))

func clamp_offset() -> void:
	if map == null:
		offset = Vector2i.ZERO
		return
	offset = offset.clamp(Vector2i.ZERO,(Vector2i(map.width,map.height)-visible_cells()).max(Vector2i.ZERO))

func _zoom(dir: int) -> void:
	var anchor := hover if inside(hover) else offset + visible_cells()/2
	var old := cell_size
	cell_size = clampi(cell_size+dir*maxi(1,cell_size/4),2,50)
	offset = anchor - Vector2i(Vector2(anchor-offset)*float(old)/cell_size)
	clamp_offset()
	queue_redraw()

func _fit() -> void:
	cell_size = clampi(floori(minf(800.0/map.width,550.0/map.height)),2,40)
	offset = Vector2i.ZERO
	queue_redraw()

func choose(mode: String) -> void:
	if scanning or sim!=null:
		return
	action = mode
	var saving := mode in ["save","delta","copy","build_output","pc_save"]
	dialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE if saving else FileDialog.FILE_MODE_OPEN_FILE
	dialog.clear_filters()
	dialog.current_file = ""
	match mode:
		"forge":
			dialog.title = "Choose the trusted ChkForge executable to launch"
			dialog.add_filter("*.exe" if OS.get_name()=="Windows" else "*","ChkForge")
		"open":
			dialog.title = "Open project or raw scenario"
			if standalone:
				dialog.add_filter("*.lorewars,*.lwpc,*.chk","LoreWars projects, PC projects and CHK maps")
			else:
				dialog.add_filter("*.lwgame,*.lorewars,*.lwpc,*.chk","LoreWars game, map or PC project")
		"pc_save":
			dialog.title="Save PC project with assets"
			dialog.add_filter("*.lwpc","LoreWars PC project")
			dialog.current_file=Exporter.filename(map.title,1)+".lwpc"
		"build_output":
			dialog.title = "Build a new N64 ROM"
			dialog.add_filter("*.n64,*.z64,*.v64","N64 cartridge image")
			var prefix: String=["Edited-","LoreWars-","Expanded-"][build_mode.selected]
			dialog.current_file = prefix+map.title.validate_filename()+".n64"
		"iso","animate":
			dialog.title = "StarCraft or Brood War  /  Open a PC ISO, Data ZIP or .001 from Source Files"
			if mode=="animate":
				dialog.title="Import animations and sounds  /  Choose the matching "+("Brood War" if map.member.begins_with("BW-") else "StarCraft")+" source"
			dialog.add_filter("*.iso,*.ISO,*.zip,*.ZIP,*.001","PC ISO, ZIP or first source part")
			var sources := Bridge.source_files()
			if not sources.is_empty():
				dialog.current_dir = sources
		"rom","build_source":
			dialog.title = "Open StarCraft 64 USA cartridge"
			dialog.add_filter("*.z64,*.n64,*.v64,*.zip","Nintendo 64 images or ZIP")
		"save":
			dialog.title = "Save standalone project"
			dialog.add_filter("*.lorewars","lorewars project")
			dialog.current_file = project.name.validate_filename()+".lorewars"
		"delta","patch":
			dialog.title = "Save edits in a new patch" if saving else "Load a patch for this map"
			dialog.add_filter("*.lwpatch","lorewars changes")
			if saving:
				dialog.current_file = "edits.lwpatch"
		"copy":
			dialog.title = "Write a new private CHK copy"
			dialog.add_filter("*.chk","Raw scenario")
			dialog.current_file = "edited.chk"
	dialog.popup_centered(Vector2i(860,540))

func save() -> void:
	if sim!=null or scanning:
		return
	if not standalone and export_dialog.editing>=0:
		var doc := export_draft()
		if doc.is_empty():
			return
		export_dialog.entries[export_dialog.editing]=doc.duplicate(true)
		if export_dialog.game_file.is_empty():
			edit_export()
			export_dialog.choose_project(true)
		elif export_dialog.save_game_project(export_dialog.game_file):
			dirty=false
			report(export_dialog.status.text,BRAND)
		else:
			report(export_dialog.status.text,RED)
		return
	if map!=null and PC.is_pc(map.member):
		if pc_path.is_empty():
			choose("pc_save")
		else:
			save_pc(pc_path)
	elif map != null:
		choose("delta")
	elif project_path.is_empty():
		choose("save")
	else:
		save_project(project_path)

func save_project(path: String) -> void:
	if Model.write_project(path,project):
		project_path = path
		dirty = false
		report("Saved "+path.get_file(),BRAND)
	else:
		report("Project could not be saved. Check the extension and folder permissions.",RED)

func _file_chosen(path: String) -> void:
	match action:
		"forge": _launch_forge(path)
		"save": save_project(path)
		"pc_save": save_pc(path)
		"delta","copy":
			if map.save_as(path,action=="copy"):
				if not PC.is_pc(map.member):
					dirty=false
				report("Saved "+path.get_file()+". Original unchanged.",BRAND)
			else:
				report("Use a new filename and a writable folder. Existing files are protected.",RED)
		"patch": confirm(_load_patch.bind(path))
		"build_source":
			build_source = path
			choose.call_deferred("build_output")
		"build_output": _build_rom(path)
		"rom": confirm(start_scan.bind(path,""))
		"iso": _pc_file(path)
		"animate":
			var entry: String=map.member.left(2)+"-T"+str(map.tileset)
			if map.member.contains("-C") and map.member!="SC-C0049":
				entry=map.member
				pc_request={"refresh":true,"entry":entry}
			if path.get_extension().to_lower()=="iso":
				start_scan(path,entry)
			else:
				_pc_archive(path,entry)
		"open": confirm(load_file.bind(path))

func _drop(paths: PackedStringArray) -> void:
	if paths.is_empty() or cinema!=null or (pc_builder!=null and (pc_builder.visible or pc_options.visible)) or (campaign_dialog!=null and (campaign_dialog.visible or campaign_dialog.preview!=null)) or (trigger_dialog!=null and trigger_dialog.visible) or (export_dialog!=null and export_dialog.visible) or lineup.visible or (faction_dialog!=null and faction_dialog.visible) or (sprite_dialog!=null and sprite_dialog.visible) or (object_dialog!=null and object_dialog.visible) or (retail_dialog!=null and retail_dialog.visible) or scanning or (build_dialog!=null and build_dialog.visible) or sim!=null or dialog.visible or picker.visible or guard.visible or unlock.visible or tiles_dialog.visible:
		return
	if paths[0].get_file().to_lower() in ["starcraft-data.zip","broodwar-data.zip","source-01.zip","source-02.zip","source-01.zip.001","source-02.zip.001"]:
		_pc_file(paths[0])
		return
	match paths[0].get_extension().to_lower():
		"z64","v64","n64","zip","iso": confirm(start_scan.bind(paths[0],""))
		"lorewars","lwpc","lwgame","chk": confirm(load_file.bind(paths[0]))
		"lwpatch":
			if map!=null:
				confirm(_load_patch.bind(paths[0]))
		_: report("Drop a PC ISO, ROM or ZIP, raw CHK map or LoreWars project.",GOLD)

func load_file(path: String) -> void:
	if not standalone and path.get_extension().to_lower()=="lwgame":
		if export_dialog.load_game_project(path):
			export_dialog.popup_centered()
		else:
			report(export_dialog.status.text,RED)
		return
	if path.get_extension().to_lower()=="lwpc":
		var state := PC.read(path)
		if state.is_empty():
			report("Invalid or incomplete PC project. The current draft is unchanged.",RED)
			return
		if standalone:
			Exporter.apply_pc_defaults(state,Bridge.pc_sources())
		clear_source()
		race=state.race
		use_scenario(state.map,state.art)
		pc_path=path
		report("PC project loaded. F5 tests the map. F11 builds a game.",BRAND)
		if standalone:
			toggle_test()
		return
	if path.get_extension().to_lower()=="chk":
		var file := FileAccess.open(path,FileAccess.READ)
		if file == null or file.get_length() > Scenario.MAX_FILE:
			report("Map could not be read or exceeds 8 MiB.",RED)
			return
		if open_scenario(file.get_buffer(file.get_length()),path.get_file(),""):
			clear_source()
			rebuild()
			if standalone:
				toggle_test()
		return
	if path.get_extension().to_lower() != "lorewars":
		report("Choose a .lorewars or .chk file.",RED)
		return
	var p := Model.read_project(path)
	if p.is_empty():
		report("Invalid project. The active draft is unchanged.",RED)
		return
	reset_project(p,path)
	if standalone:
		toggle_test()

func _load_patch(path: String) -> void:
	var file := FileAccess.open(path,FileAccess.READ)
	if file==null or file.get_length()>8*1024*1024:
		report("Cannot open this patch.",RED)
		return
	var before := snapshot()
	if map.apply_changes(JSON.parse_string(file.get_as_text())):
		retail_brush=-1
		record(before)
		rebuild()
		report("Patch applied to the source map. Undo restores your previous draft.",BRAND)
	else:
		report("Patch rejected. Check the source map, archive entry and patch data.",RED)

func open_scenario(data: PackedByteArray, display_name: String, entry: String, tracks: Dictionary={}) -> bool:
	var candidate := Scenario.new()
	var problem := candidate.load_data(data,display_name,entry)
	if not problem.is_empty():
		report(problem,RED)
		return false
	candidate.music=tracks
	use_scenario(candidate,null)
	report("Tile IDs are shown in false color. Right-click to sample, drag to paint.",BRAND)
	return true

func use_scenario(candidate: Scenario,atlas: Atlas) -> void:
	if not standalone:
		export_dialog.editing=-1
	pc_path=""
	map = candidate
	if not standalone:
		play_menu_music()
	retail_brush=-1
	rom_storage = {}
	overlay_id=-1
	overlay_owner=0
	art = atlas
	tile_list.clear()
	hover = Vector2i(-1,-1)
	unit_idx = 0 if not map.units.is_empty() else -1
	terrain_id = map.tiles[0]
	layer = "Terrain"
	location_idx = 0
	forge.working_file = ""
	_fit()
	reset_history()

var requested_rom := ""
var requested_id := ""
var catalog_rom := ""

func start_scan(path: String, member: String) -> void:
	if scanning:
		return
	requested_rom = path
	requested_id = member
	var key := pending_key if member.is_empty() or not pending_key.is_empty() else session_key
	if not member.is_empty():
		pending_key = ""
	if downloading:
		key = ""
	var result := worker.start(Bridge.run.bind(path,member,Bridge.script_path(),key,downloading))
	if result!=OK:
		pending_key = ""
		downloading = false
		pc_request={}
		report("Could not start the resource reader.",RED)
		return
	scanning = true
	rebuild()
	if downloading:
		report("Downloading encrypted Game Assets from GitHub…",GOLD)
	elif path.get_extension().to_lower()=="iso":
		report("Reading PC disc locally…",GOLD)
	elif not key.is_empty():
		report("Verifying Game Assets and reading the encrypted ZIPs locally…",GOLD)
	else:
		report("Reading cartridge locally with StarCraft64-recomp…",GOLD)

func finish_scan(result: Dictionary) -> void:
	scanning = false
	if building_rom:
		building_rom = false
		rebuild()
		if result.has("error"):
			report(result.error,RED)
		elif result.has("built"):
			var detail := "%d MiB   ·   %d terrain edits   ·   %d unit edits"%[int(result.size)/1048576,result.tiles,result.units]
			if result.get("retail",0):
				detail+="   ·   Slots edited  %d"%result.retail
			if result.built=="expanded":
				if result.storage.has("custom_ids"):
					detail+="   ·   %d new IDs   ·   %d sprite bytes"%[result.storage.custom_ids.size(),result.storage.sprite_bytes]
				else:
					detail+="   ·   Map moved to 0x%08X"%int(result.storage.output_offset)
			report("Built "+build_name+"   ·   "+detail+"   ·   Original unchanged.",BRAND)
		else:
			report("The builder did not confirm a verified output.",RED)
		return
	rebuild()
	downloading = false
	var creation := pc_request
	pc_request={}
	if result.has("error"):
		pending_key = ""
		report(result.error,RED)
		return
	if result.get("installed",false):
		start_scan(requested_rom,"")
		return
	if not creation.is_empty() and not creation.has("refresh"):
		var atlas := Atlas.new()
		if result.get("order")!="pc" or result.get("entry")!=creation.entry or result.get("tileset")!=int(creation.entry[4]) or not atlas.decode(result.get("art",{})):
			report("Unable to load this PC tileset. The current map is unchanged.",RED)
			return
		create_pc_map(creation,atlas,result.get("music",{}))
		return
	if (requested_id.contains("-T") or creation.has("refresh")) and map!=null and art!=null and PC.is_pc(map.member):
		var packet: Dictionary=result.get("art",{})
		var upgraded := Atlas.new()
		var original: Dictionary=art.packet.duplicate()
		original.animations=packet.get("animations")
		var entry: String=result.get("map",{}).get("id","") if creation.has("refresh") else result.get("entry","")
		if entry!=requested_id or packet.get("table")!=art.packet.table or packet.get("play")!=art.packet.play or not upgraded.decode(original):
			report("Select the matching PC source. The current map is unchanged.",RED)
			return
		if creation.has("refresh"):
			if map.member!=requested_id or result.get("map",{}).get("sha256")!=map.digest:
				report("The source mission differs from this project. No changes made.",RED)
				return
			var portraits := PC.Portraits.new()
			if not portraits.install(result.get("portraits",{})) or not PC.valid_intro(map,result.get("first_intro","")):
				report("Mission portraits could not be imported. No changes made.",RED)
				return
			var audio: Dictionary=result.get("mission_sounds",{})
			if not audio.is_empty():
				var clips := PC.Audio.encode(audio)
				if clips.size()!=audio.size() or not PC.Audio.install(map,clips):
					report("Mission audio could not be imported. No changes made.",RED)
					return
			if result.has("films"):
				map.films=result.films
			if not portraits.packet.is_empty():
				map.portraits=portraits
			if result.has("first_intro"):
				map.first_intro=result.first_intro
		if result.has("music"):
			map.music=result.music
			play_menu_music()
		art=upgraded
		dirty=true
		rebuild()
		report(result.get("music_note","Imported available animations, portraits, audio and movies. Save to keep them."),GOLD if result.has("music_note") else BRAND)
		return
	if requested_id.is_empty():
		if result.get("maps",[]).is_empty():
			report("No editable CHK maps were recognized in this revision.",GOLD)
			return
		session_key = pending_key
		pending_key = ""
		available_maps = result.maps
		catalog_target=-1
		opened_terran=false
		catalog_music=result.get("music",{})
		pc_edition=result.revision.right(2) if result.get("order")=="pc" else ""
		picker.title = "Game Assets   /   Choose a scenario" if not session_key.is_empty() else "StarCraft 64   /   Choose a scenario"
		catalog_rom = requested_rom
		picker_info.text = "%d maps   ·   %d archive entries   ·   %d unsupported candidates" % [available_maps.size(),result.resources,result.skipped]
		if result.get("order")=="pc":
			picker.title = result.game + "   /   Choose a scenario"
			picker_info.text = "%d maps   ·   C  Campaign   ·   M  Multiplayer" % available_maps.size()
			if result.has("note"):
				picker_info.text += "   ·   " + str(result.note)
			report("PC data opened read-only. Choose a map.",BRAND)
		else:
			report("Game Assets unlocked. Select a map." if not session_key.is_empty() else "Verified USA cartridge. Choose a map to start editing.",BRAND)
		rebuild()
		_show_catalog()
	else:
		var bytes := Marshalls.base64_to_raw(result.payload)
		if Scenario.fingerprint(bytes)!=result.map.sha256 or result.map.id != requested_id:
			report("Resource verification failed.",RED)
			return
		var atlas := Atlas.new()
		if result.get("order")=="pc" and result.get("basic",false):
			atlas = null
		elif not atlas.decode(result.get("art",{})):
			report("Could not read terrain or sprites. The current draft is unchanged.",RED)
			return
		if open_scenario(bytes,display_map(result.map),requested_id,result.get("music",{})):
			if result.has("first_intro") and PC.valid_intro(map,result.first_intro):
				map.first_intro=result.first_intro
			map.films=result.get("films",{})
			if not map.portraits.install(result.get("portraits",{})):
				result.note="Campaign portraits unavailable. Using unit artwork."
			if result.has("mission_sounds"):
				var clips := PC.Audio.encode(result.mission_sounds)
				if clips.size()!=result.mission_sounds.size() or not PC.Audio.install(map,clips):
					result.note="Campaign audio unavailable. Text and timing retained."
			rom = requested_rom
			rom_storage = result.get("storage",{})
			art = atlas
			grids = false
			rebuild()
			if result.has("music_note"):
				report(result.music_note,GOLD)
			elif result.has("note"):
				report(result.note,GOLD)
			else:
				report("Right-click to sample terrain. F5 tests the mission or skirmish. Choose a race for open starting slots.",BRAND)
			if standalone:
				toggle_test()

func display_map(item: Dictionary) -> String:
	return item.title if not item.title.is_empty() else "Map "+item.id

func _show_catalog() -> void:
	menu_music.select(pc_edition,catalog_music,"menu")
	if not standalone:
		pc_new.visible=pc_edition in ["SC","BW"]
	catalog_list.clear()
	for item in available_maps:
		catalog_list.add_item("%s     %s     ·     %s     ·     %d × %d     ·     %d units" % [item.id,display_map(item),Atlas.ERA[int(item.tileset)],item.width,item.height,item.units])
	if not available_maps.is_empty():
		var index := catalog_target
		if standalone and index<0:
			index=Battlefield.Battle.CampaignRuntime.first_mission(available_maps,pc_edition)
		catalog_list.select(maxi(0,index))
		picker.popup_centered()
		catalog_list.ensure_current_is_visible()

func _open_member() -> void:
	var selection := catalog_list.get_selected_items()
	if selection.is_empty():
		return
	var row: Dictionary = available_maps[selection[0]]
	if row.get("needs_password",false):
		confirm(_pc_archive.bind(catalog_rom,row.id))
	else:
		confirm(start_scan.bind(catalog_rom,row.id))

func cycle_race() -> void:
	race=(race+1)%3
	if not standalone and map!=null and PC.is_pc(map.member):
		dirty=true
	rebuild()
	report("Race selection applies to open starting slots.",BRAND)

func make_lineup() -> void:
	lineup.title="Choose races"
	lineup.ok_button_text="Start match"
	lineup.dialog_hide_on_ok=false
	var panel := VBoxContainer.new()
	panel.custom_minimum_size.x=770
	panel.add_theme_constant_override("separation",14)
	var heading := Label.new()
	heading.text="Choose this match’s lineup. The saved team defaults will stay unchanged."
	heading.add_theme_color_override("font_color",BRAND)
	panel.add_child(heading)
	panel.add_child(match_picker)
	lineup_note.add_theme_color_override("font_color",GOLD)
	lineup_note.clip_text=true
	panel.add_child(lineup_note)
	lineup.add_child(panel)
	lineup.confirmed.connect(play_lineup)
	add_child(lineup)

func play_lineup() -> void:
	begin_match(project if map==null else {},map,art,match_picker.choices)
	if sim!=null:
		lineup.hide()

func begin_match(draft: Dictionary,scenario,atlas,picks: Array=[]) -> void:
	if sim!=null or scanning:
		return
	dragging=false
	drag_camera=false
	controls.hide()
	menu_music.silence()
	battlefield=Battlefield.new()
	if standalone:
		battlefield.skip_opening=opened_terran and scenario!=null and scenario.member=="SC-C0194"
		opened_terran=scenario!=null and scenario.member=="SC-C0409"
	add_child(battlefield)
	battlefield.restarted.connect(_sync_match)
	battlefield.departed.connect(_end_match)
	battlefield.open(draft,scenario,atlas,race,standalone,picks)
	if sim.start_error!="":
		var issue: String=sim.start_error
		battlefield.leave()
		lineup_note.text=issue
		report(issue,RED)
	queue_redraw()

func _sync_match() -> void:
	sim=battlefield.sim

func _end_match() -> void:
	sim=null
	battlefield=null
	play_menu_music()
	controls.show()
	rebuild()
	report("Skirmish ended. Your map and statistics are unchanged.",BRAND)

func toggle_test() -> void:
	if sim!=null:
		battlefield.leave()
		return
	if map==null:
		var teams := [false,false]
		for unit in project.units:
			if unit[0]==0:
				teams[unit[1]]=true
		if not (teams[0] and teams[1]):
			report("Place an outpost for each team first.",RED)
			return
	var doc: Dictionary=project if map==null else map.objects
	if doc.has("factions"):
		match_picker.setup(doc)
		lineup_note.text="Owners need a start location or a placed custom HQ." if map!=null else "Each Outpost marks a base. Existing troops stay on the map."
		lineup.reset_size()
		lineup.popup_centered()
		return
	begin_match(project if map==null else {},map,art)

func _process(_delta: float) -> void:
	if not standalone and menu_music.stream!=null and menu_music.stream_paused!=(campaign_dialog.preview!=null):
		menu_music.stream_paused=campaign_dialog.preview!=null
	if not standalone and sim==null and not scanning and (not sprite_bank.bindings.is_empty() or (art!=null and art.native!=null)):
		var prior := int(art_time*24)
		art_time+=_delta
		if int(art_time*24)!=prior:
			queue_redraw()
	if scanning and not worker.is_alive():
		finish_scan(worker.wait_to_finish())

func _unhandled_key_input(event: InputEvent) -> void:
	if cinema!=null or standalone or pc_builder.visible or pc_options.visible or campaign_dialog.visible or campaign_dialog.preview!=null or trigger_dialog.visible or export_dialog.visible or lineup.visible or faction_dialog.visible or object_dialog.visible or sprite_dialog.visible or retail_dialog.visible or build_dialog.visible or not event is InputEventKey or not event.pressed or event.echo or scanning or unlock.visible or tiles_dialog.visible or picker.visible or guard.visible or dialog.visible:
		return
	if event.keycode == KEY_F5:
		toggle_test()
	elif sim!=null:
		return
	elif event.keycode==KEY_F12:
		edit_triggers()
	elif event.keycode==KEY_F11 and (event.ctrl_pressed or event.meta_pressed):
		edit_campaign()
	elif event.keycode==KEY_F11:
		edit_export()
	elif event.keycode==KEY_F10:
		edit_factions()
	elif event.keycode==KEY_F9:
		edit_abilities()
	elif event.keycode==KEY_F8:
		edit_sprites()
	elif event.keycode==KEY_F7:
		edit_retail()
	elif event.keycode==KEY_ESCAPE and map!=null and retail_brush>=0:
		_map_mode("Units")
	elif event.keycode==KEY_F6:
		edit_objects()
	elif event.ctrl_pressed or event.meta_pressed:
		match event.keycode:
			KEY_Z: history(event.shift_pressed)
			KEY_Y: history(true)
			KEY_S:
				if event.shift_pressed and map!=null and PC.is_pc(map.member):
					choose("pc_save")
				else:
					save()
			KEY_O: choose("open")
			KEY_N: confirm(_new_project)
	elif event.keycode==KEY_DELETE and map!=null and layer=="Units" and overlay_id<0:
		remove_native_unit()
	elif event.keycode == KEY_G:
		_grid()

func inside(p: Vector2i) -> bool:
	return Model.in_bounds(p) if map==null else p.x>=0 and p.y>=0 and p.x<map.width and p.y<map.height

func cursor_cell(pos: Vector2) -> Vector2i:
	if not GRID.has_point(pos):
		return Vector2i(-1,-1)
	var rel := Vector2i((pos-MAP_ORIGIN)/float(cell_size))
	if rel.x>=visible_cells().x or rel.y>=visible_cells().y:
		return Vector2i(-1,-1)
	return offset+rel

func _gui_input(event: InputEvent) -> void:
	if sim!=null or scanning or not event is InputEventMouse:
		return
	hover = cursor_cell(event.position)
	if event is InputEventMouseMotion:
		if drag_camera:
			offset = pan_base - Vector2i((event.position-pan_from)/float(cell_size))
			clamp_offset()
		elif dragging and inside(hover):
			if map==null:
				Model.paint(project,hover,brush,brush_side,event.button_mask & MOUSE_BUTTON_MASK_RIGHT != 0)
			elif layer=="Terrain":
				map.tiles[hover.x+hover.y*map.width] = terrain_id
			elif layer=="Locations" or layer=="Fog":
				paint_special(hover)
		queue_redraw()
	if not event is InputEventMouseButton:
		return
	if not event.pressed:
		if event.button_index == MOUSE_BUTTON_MIDDLE:
			drag_camera = false
		if dragging and event.button_index in [MOUSE_BUTTON_LEFT,MOUSE_BUTTON_RIGHT]:
			dragging = false
			record(stroke)
			stroke = {}
		queue_redraw()
		return
	if map!=null and GRID.has_point(event.position):
		if event.button_index == MOUSE_BUTTON_MIDDLE:
			drag_camera = true
			pan_from = event.position
			pan_base = offset
			return
		if event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
			_zoom(1 if event.button_index==MOUSE_BUTTON_WHEEL_UP else -1)
			return
	if not inside(hover) or event.button_index not in [MOUSE_BUTTON_LEFT,MOUSE_BUTTON_RIGHT]:
		return
	var right: bool = event.button_index==MOUSE_BUTTON_RIGHT
	if map!=null:
		if layer=="Terrain" and right:
			terrain_id = map.tiles[hover.y*map.width+hover.x]
			fields.tile.value = terrain_id
		elif layer=="Terrain":
			stroke = snapshot()
			dragging = true
			map.tiles[hover.y*map.width+hover.x] = terrain_id
		elif layer=="Locations" or layer=="Fog":
			stroke = snapshot()
			dragging = true
			drag_from = hover
			erase_fog = right
			paint_special(hover)
		elif overlay_id>=0:
			place_overlay(hover,right)
		elif retail_brush>=0:
			if right:
				_map_mode("Units")
			else:
				add_native_unit(hover)
		elif event.shift_pressed and not right:
			add_native_unit(hover)
		elif right and unit_idx>=0:
			var before := snapshot()
			map.units[unit_idx][0] = hover.x*32+16
			map.units[unit_idx][1] = hover.y*32+16
			record(before)
			rebuild()
		else:
			for i in map.units.size():
				var u: Array = map.units[i]
				if Vector2i(int(u[0])/32,int(u[1])/32)==hover:
					unit_idx = i
					rebuild()
					break
	else:
		stroke = snapshot()
		dragging = true
		Model.paint(project,hover,brush,brush_side,right)
	queue_redraw()

func paint_special(cell: Vector2i) -> void:
	if layer=="Fog" and not map.fog.is_empty():
		var i: int = cell.y * map.width + cell.x
		var bit := 1 << fog_player
		map.fog[i] = (map.fog[i] & (255 ^ bit)) if erase_fog else (map.fog[i] | bit)
	elif layer=="Locations" and not map.locations.is_empty():
		if location_idx==63:
			report("Location 64 is reserved for Anywhere.",GOLD)
			return
		var start := drag_from.min(cell)*32
		var end := (drag_from.max(cell)+Vector2i.ONE)*32
		map.locations[location_idx] = [start.x,start.y,end.x,end.y]
	queue_redraw()

func _start_forge() -> void:
	if forge.launcher.is_empty() or Input.is_key_pressed(KEY_SHIFT):
		choose("forge")
	else:
		_launch_forge(forge.launcher)

func _launch_forge(path: String) -> void:
	var error := forge.prepare(map)
	if error.is_empty():
		error = forge.launch(path)
	rebuild()
	if not error.is_empty():
		report(error,RED)
	else:
		report("Stock ChkForge ignores launch arguments. Click Show copy, drag the CHK into ChkForge, save, then Reload edits.",GOLD)

func _reveal_forge() -> void:
	if OS.shell_show_in_file_manager(forge.working_file)!=OK:
		report(forge.working_file,GOLD)

func _reload_forge() -> void:
	if forge.working_file.is_empty():
		return
	var packet := forge.receive()
	if packet.has("error"):
		report(packet.error,GOLD)
		return
	if Scenario.fingerprint(map.encode())!=forge.before:
		report("Your local edits changed too. Save them and open the ChkForge copy separately.",GOLD)
		return
	var candidate = packet.map
	if candidate.width != map.width or candidate.height != map.height or candidate.tileset != map.tileset:
		report("Map dimensions or tileset changed. Open the working copy as a new project.",GOLD)
		return
	# Accept a merge only when the supported fields reproduce the whole
	# returned file. Never discard opaque sections changed in ChkForge.
	if candidate.units.size()!=map.units.size() or candidate.locations.size()!=map.locations.size() or candidate.fog.size()!=map.fog.size():
		report("Section sizes changed. Use Open on the ChkForge copy to retain every section.",GOLD)
		return
	var before := snapshot()
	var incoming: Dictionary=candidate.current()
	incoming.objects=before.objects
	incoming.retail=before.retail
	map.restore(incoming)
	var delta: Dictionary = map.changes()
	if map.encode()!=candidate.source or not map.apply_changes(delta):
		map.restore(before)
		report("Additional sections changed. Open the ChkForge copy directly to preserve those edits.",GOLD)
		return
	record(before)
	forge.before = candidate.digest
	rebuild()
	report("Imported ChkForge edits. Undo restores the prior map.",BRAND)

func _demo_chk() -> void:
	clear_source()
	open_scenario(preload("res://example.gd").make(),"Dry Run  /  editor fixture","")

func txt(label: String, x: float, y: float, size := 14, tint := WHITE, width := -1) -> void:
	draw_string(ThemeDB.fallback_font,Vector2(x,y),label,HORIZONTAL_ALIGNMENT_LEFT,width,size,tint)

func box(x: float,y: float,w: float,h: float,c: Color) -> void:
	draw_rect(Rect2(x,y,w,h),c)

func poly(origin: Vector2, vertices: Array, color: Color, factor := 1.0) -> void:
	var points := PackedVector2Array()
	for v in vertices:
		points.append(origin + Vector2(v[0],v[1])*factor)
	draw_colored_polygon(points,color)

func _draw() -> void:
	if sim!=null:
		return
	box(0,0,1280,760,INSET)
	box(0,0,1280,70,PANEL)
	box(0,70,1280,1,LINE)
	box(0,71,207,640,PANEL)
	box(1041,71,239,640,PANEL)
	box(0,711,1280,49,PANEL)
	box(0,711,1280,1,LINE)
	poly(Vector2(21,18),[[0,0],[8,0],[8,24],[28,24],[22,32],[0,32]],BRAND)
	poly(Vector2(21,18),[[13,0],[30,0],[24,8],[13,8]],GOLD)
	txt("lorewars",65,44,26,WHITE)
	var name_text := str(project.name) if map==null else str(map.title)
	txt(name_text+("  *" if dirty else ""),226,111,21,WHITE,181)
	if map!=null:
		txt("%d × %d"%[map.width,map.height],1063,139,13,BRAND,180)
	if map==null:
		_draw_standalone_tools()
	else:
		_draw_map_tools()
	draw_rect(GRID.grow(3),LINE,false,2)
	box(226,135,800,550,Color("0c161d"))
	_draw_board()
	if scanning:
		box(0,0,1280,711,Color(0.025,0.06,0.09,0.88))
		if building_rom:
			txt("Building N64 ROM",490,342,27,BRAND)
			txt("Verifying the source, packing data and checking the output…",397,379,16,WHITE)
		else:
			txt("Loading resources",490,342,27,BRAND)
			txt("Fetching encrypted archives…" if downloading else "Checking the archive and reading scenarios…",454,379,16,WHITE)
	txt(notice,22,741,14,hint_color,1030)
	if inside(hover):
		var info := "%d, %d" % [hover.x,hover.y]
		if map!=null:
			info += "   ·   tile %d" % map.tiles[hover.y*map.width+hover.x]
		txt(info,1070,741,14,BRAND,204)

func _draw_standalone_tools() -> void:
	txt("TERRAIN",23,115,13,MUTED)
	for i in Model.LABELS.size():
		tile_icon(i,Vector2(30,149+i*38),10)
	txt("UNITS & BUILDINGS",23,390,13,MUTED)
	for i in quick_types.size():
		token(Vector2(31,427+i*43),quick_types[i].id,brush_side,0.77)
	txt("TEAM",23,605,13,MUTED)
	txt("TYPE PROPERTIES",1063,115,13,MUTED)
	txt("Shared by both teams",1063,140,14,WHITE)
	for i in 5:
		txt(["Health","Damage","Range","Delay","Ore cost"][i],1062,256+i*55,14,WHITE)
	var weapon := Catalog.find(project.weapons,object_index[kind].weapon)
	if weapon.is_empty():
		txt("Range in tiles",1063,525,13,MUTED)
		txt("Delay in 0.1 s ticks",1063,546,13,MUTED)
	else:
		txt(weapon.name,1063,525,13,BRAND,190)
		txt("F6    Edit shared weapon",1063,546,13,MUTED)
	txt("F5    Test or return",1063,708,14,GOLD)

func _draw_map_tools() -> void:
	txt("MAP LAYERS",22,115,13,MUTED)
	var tool: String={"Terrain":"Tile ID","Units":"Pick a unit on the map","Fog":"Player number","Locations":"Location number"}[layer]
	if overlay_id>=0:
		tool="P%d   /   %s"%[overlay_owner,object_index[overlay_id].name]
	elif retail_brush>=0:
		tool="P%d   /   %s"%[retail_owner,unit_label(retail_brush)]
	txt(tool,22,323,14,WHITE,168)
	if art!=null and layer=="Terrain":
		var area: Rect2 = art.tile(terrain_id)
		if area.has_area():
			draw_texture_rect_region(art.terrain,Rect2(151,334,34,34),area)
	elif layer!="Units":
		txt("Zoom",22,396,14,MUTED)
	if layer=="Units" and retail_brush>=0:
		txt("Click to place",22,473,13,BRAND)
		txt("Esc stops placing",22,491,13,MUTED)
	elif layer=="Units" and overlay_id<0:
		txt("Shift+click to add",22,473,13,BRAND)
		txt("Del removes new units",22,491,13,MUTED)
	else:
		txt("Middle-drag to pan",22,473,13,MUTED)
	txt("Skirmish uses map edits",22,697,13,MUTED)
	txt("UNIT PROPERTIES",1063,115,13,MUTED)
	txt("No units" if unit_idx<0 else "Record %d of %d" % [unit_idx+1,map.units.size()],1063,166,18,WHITE)
	if unit_idx>=0:
		var type_id: int = map.units[unit_idx][2]
		if (art!=null and type_id<art.labels.size()) or map.retail.has(type_id):
			txt(unit_label(type_id),1063,189,14,BRAND,190)
		for i in 4:
			txt(["X  px","Y  px","Type ID","Owner"][i],1063,299+i*52,14,WHITE)
		if layer!="Units":
			txt("Owner IDs run from 0 to 11.",1063,562,13,MUTED)
	txt("Tileset %d   ·   %d locations" % [map.tileset,map.locations.size()],1063,612,13,MUTED)
	if art!=null:
		txt(Atlas.ERA[map.tileset]+"   /   Open slots",1063,642,13,BRAND,190)
	else:
		txt("Basic roster   /   No tile data",1063,642,13,GOLD)

func tile_icon(t: int, center: Vector2, r: int) -> void:
	box(center.x-r,center.y-r,r*2,r*2,FIELD[t])
	if t==1:
		draw_line(center-Vector2(r*0.6,0),center+Vector2(r*0.6,0),Color("7cbfc9"),2)
	elif t==5:
		draw_circle(center,6,BRAND)
	elif t==4:
		poly(center,[[-5,2],[-1,-6],[4,-2],[3,4]],GOLD)
	elif t==2:
		poly(center,[[-8,5],[-2,-6],[7,5]],Color("b6bda8"))

func token(c: Vector2,k: int,side: int,s: float) -> void:
	var base := BLUE if side==0 else RED
	var ink := Color("152731")
	var frost := base.lightened(0.38)
	draw_circle(c+Vector2(1,3)*s,11*s,Color(0.03,0.11,0.12,0.43))
	var t: Dictionary=object_index[k]
	var idle := sprite_bank.get_clip(k,"idle")
	if not idle.is_empty():
		draw_arc(c,11*s,0,TAU,24,base,2)
		var icon := c.x<GRID.position.x
		sprite_bank.draw(self,idle,c,25*s,int(art_time*24),Vector2i.RIGHT if side==0 else Vector2i.LEFT,Color.WHITE,icon,Rect2() if icon else GRID)
		draw_circle(c+Vector2(0,10*s),3.5*s,INSET)
		draw_circle(c+Vector2(0,10*s),2.5*s,base)
		return
	if t.role>=2:
		poly(c,[[-14,-7],[-6,-14],[7,-14],[14,-7],[14,9],[6,14],[-7,14],[-14,8]],ink,s)
		poly(c,[[-11,-6],[-6,-11],[6,-11],[11,-6],[11,6],[6,11],[-6,11],[-11,6]],base,s)
		draw_circle(c,7*s,ink)
		draw_circle(c,4*s,frost)
		for v in [Vector2(-11,-11),Vector2(11,-11),Vector2(-11,11),Vector2(11,11)]:
			draw_circle(c+v*s,3*s,ink)
			draw_circle(c+v*s,1.5*s,GOLD)
	elif t.role==1:
		poly(c,[[-12,11],[-7,-5],[0,-14],[7,-5],[12,11],[0,6]],ink,s)
		poly(c,[[-10,8],[-6,-4],[0,-11],[6,-4],[10,8],[0,3]],base,s)
		poly(c,[[-3,1],[0,-7],[3,1],[0,5]],ink,s)
		draw_circle(c+Vector2(0,6*s),2*s,GOLD)
	else:
		var radius := 10 if k==2 else 8
		poly(c,[[-radius,-8],[radius,-8],[radius,8],[-radius,8]],ink,s)
		for d in [-1,1]:
			draw_line(c+Vector2(-radius+1,d*6)*s,c+Vector2(radius-1,d*6)*s,base.darkened(0.28),3*s)
		draw_circle(c,6*s,base)
		var muzzle := c+Vector2(13 if side==0 else -13,0)*s
		draw_line(c,muzzle,ink,5*s)
		draw_line(c,muzzle,frost,2*s)
		draw_circle(c,3*s,ink)

	if k>=Catalog.FIRST:
		draw_circle(c,8*s,ink)
		txt(t.name.left(1).to_upper(),c.x-5*s,c.y+5*s,roundi(13*s),frost)

func draw_unit_frame(id: int,c: Vector2,side: float,tint := Color.WHITE,heading:=8,phase:=0) -> void:
	if art.native!=null and art.native.draw(self,id,"idle",int(art_time*24)+phase,heading,c,side,GRID,tint):
		return
	var src: Rect2 = art.frames[id]
	var scale_by := side/float(art.tile_pixels)
	var dst := Rect2((c-src.size*scale_by*0.5).round(),src.size*scale_by)
	var visible_dst := dst.intersection(GRID)
	var clipped := Rect2(src.position+(visible_dst.position-dst.position)/scale_by,visible_dst.size/scale_by)
	draw_texture_rect_region(art.units,visible_dst,clipped,tint)

func _draw_board() -> void:
	var dims := Vector2i(Model.W,Model.H) if map==null else Vector2i(map.width,map.height)
	var vis := visible_cells().min(dims-offset)
	var start := MAP_ORIGIN
	var side := float(cell_size)
	for y in vis.y:
		for x in vis.x:
			var index := (y+offset.y)*dims.x+x+offset.x
			var p := start+Vector2(x,y)*side
			var t: int = project.tiles[index] if map==null else map.tiles[index]
			var noise := (index*4937+index*index*19)%31
			var bounds := Rect2(p,Vector2.ONE*side)
			if map==null:
				draw_rect(bounds,FIELD[t].darkened(float(noise)/440))
			else:
				var area: Rect2 = art.tile(t) if art!=null else Rect2()
				if area.has_area():
					draw_texture_rect_region(art.terrain,bounds,area)
				else:
					var group := t/16
					draw_rect(bounds,Color.from_hsv(fposmod(group*0.271+0.22,1.0),0.34+float(group%3)*0.07,0.43+(t%16)*0.012))
				if layer=="Fog" and map.fog[index] & (1<<fog_player):
					draw_rect(bounds,Color(0,0,0,0.64))
			if map==null:
				var c := p+Vector2.ONE*(side*0.5)
				match t:
					0:
						if noise%3==0:
							draw_line(c+Vector2(-4,5),c+Vector2(-2,1),Color("80a773"),1.5)
							draw_line(c+Vector2(0,4),c+Vector2(2,2),Color("90b884"),1)
					1:
						draw_line(c+Vector2(-7,noise%5-4),c+Vector2(5,noise%5-4),Color("548ca1"),1.5)
						if x>0 and project.tiles[index-1]==0:
							box(p.x,p.y,3,25,Color("96b48a"))
						if x<31 and project.tiles[index+1]==0:
							box(p.x+22,p.y,3,25,Color("96b48a"))
					2:
						poly(c,[[-11,6],[-6,-8],[5,-10],[11,1],[6,10],[-5,9]],Color("414f4c"))
						poly(c,[[-11,1],[-6,-9],[5,-11],[10,0],[1,5]],Color("9aa18b"))
					3:
						for stripe in 3:
							box(p.x+stripe*8,p.y,2,25,Color("795d41"))
						box(p.x,p.y,25,2,GOLD)
					5:
						draw_circle(c,9,INSET)
						draw_circle(c,6,BRAND)
					4:
						for z in 3:
							var base := c+Vector2(z*6-6,3 if z!=1 else -2)
							poly(base,[[-4,2],[-1,-8],[4,-3],[3,4],[0,7]],GOLD)
							poly(base,[[0,7],[0,-6],[4,-3],[3,4]],Color("bf8443"))
	for resource in Catalog.Harvest.extra(project if map==null else map.objects):
		for xy in resource.nodes:
			var rel := Vector2i(xy[0],xy[1])-offset
			if not Rect2i(Vector2i.ZERO,vis).has_point(rel):
				continue
			var at := start+(Vector2(rel)+Vector2.ONE*0.5)*side
			draw_circle(at,side*0.44,INSET)
			draw_circle(at,side*0.34,Color(Catalog.Harvest.COLORS[resource.tint]))
			if side>=18:
				txt(resource.name.left(1).to_upper(),at.x-4,at.y+4,12,INSET)
	if grids and cell_size>=6:
		for i in vis.x+1:
			draw_line(start+Vector2(i*side,0),start+Vector2(i*side,vis.y*side),Color(0.02,0.08,0.11,0.2))
		for i in vis.y+1:
			draw_line(start+Vector2(0,i*side),start+Vector2(vis.x*side,i*side),Color(0.02,0.08,0.11,0.2))
	if map!=null:
		if layer=="Locations":
			for i in map.locations.size():
				var row: Array = map.locations[i]
				var a := Vector2(row[0],row[1])/32.0
				var b := Vector2(row[2],row[3])/32.0
				var rect := Rect2(start+(a-Vector2(offset))*side,(b-a)*side).abs().intersection(GRID)
				if not rect.has_area() or i==63:
					continue
				var tint := GOLD if i==location_idx else BLUE
				draw_rect(rect,Color(tint,0.20))
				draw_rect(rect,tint,false,2)
				if rect.size.y>18:
					txt(str(i+1),rect.position.x+4,rect.position.y+16,12,WHITE)
		for i in map.units.size():
			var u: Array = map.units[i]
			var c := start+(Vector2(u[0],u[1])/32.0-Vector2(offset))*side
			if not GRID.has_point(c):
				continue
			var r := clampf(side*0.36,1.6,12)
			var tint: Color = [RED,BLUE,BRAND,Color("cd78eb"),Color("ff993b"),Color("a07558"),WHITE,GOLD,Color("66ed73"),Color("dfddaa"),Color("68d8ef"),MUTED][clampi(u[3],0,11)]
			if art!=null and art.frames.has(u[2]):
				var idle := sprite_bank.get_clip(u[2],"idle")
				if not sprite_bank.draw(self,idle,c,side,int(art_time*24),Vector2i.RIGHT,Color.WHITE,false,GRID):
					draw_unit_frame(u[2],c,side,Color.WHITE,8 if u[3]==0 else 24,i*13)
				if layer=="Units":
					draw_arc(c,r+1,0,TAU,20,tint,1.5)
			else:
				draw_circle(c,r+1.5,INSET)
				draw_circle(c,r,tint)
				if cell_size>=28:
					txt(str(u[2]),c.x-6,c.y+4,10,INSET)
			if i==unit_idx and layer=="Units":
				draw_arc(c,r+4,0,TAU,20,WHITE,2)
		for a in map.objects.units:
			var c := start+(Vector2(a[2],a[3])+Vector2(0.5,0.5)-Vector2(offset))*side
			if GRID.has_point(c):
				var tint: Color=[RED,BLUE,BRAND,Color("cd78eb"),Color("ff993b"),Color("a07558"),WHITE,GOLD][a[1]]
				draw_circle(c,side*0.46,INSET)
				draw_arc(c,side*0.40,0,TAU,16,tint,2)
				var idle := sprite_bank.get_clip(a[0],"idle")
				if not idle.is_empty():
					sprite_bank.draw(self,idle,c,side,int(art_time*24),Vector2i.RIGHT,Color.WHITE,false,GRID)
					draw_circle(c+Vector2(0,side*0.4),maxf(2,side*0.11),tint)
				elif side>=18:
					txt(object_index[a[0]].name.left(1).to_upper(),c.x-5,c.y+4,12,tint)
	else:
		for a in project.units:
			token(start+(Vector2(a[2],a[3])+Vector2(0.5,0.5))*side,a[0],a[1],1.0)
	if inside(hover):
		var tile := Rect2(start+Vector2(hover-offset)*side,Vector2.ONE*side)
		var border := WHITE
		if map!=null and retail_brush>=0 and layer=="Units":
			border=RED if occupied(hover) else BRAND
			draw_rect(tile,Color(border,0.24))
			if art!=null and art.frames.has(retail_brush):
				draw_unit_frame(retail_brush,tile.get_center(),side,Color(1,1,1,0.65))
		draw_rect(tile,border,false,1.5)
