# SPDX-License-Identifier: MIT
# Edit a draft, then return one library to the parent (F6 draft or main editor).
extends ConfirmationDialog

signal applied(book: Dictionary)
const Sprites := preload("res://sprites.gd")
const Preview := preload("res://sprite_preview.gd")
const ACCENT := Color("6fe3c1")
const DIM := Color("a6bbc9")
const WARN := Color("ffd080")
const LIBRARY := 2147483647
const COMPASS := ["E","SE","S","SW","W","NW","N","NE"]
const Native := preload("res://pc_animation.gd")
const EXTRA := {"air":"Air attack","repeat":"Repeat attack","air_repeat":"Repeat air attack","cast":"Cast",
	"recover":"Attack to idle","air_recover":"Air to idle","stop":"Walk to idle","special":"Special 1","special2":"Special 2",
	"built":"Built","burrow":"Burrow","unburrow":"Unburrow"}
var native: Native
var import_button: Button
var target := OptionButton.new()
var state := OptionButton.new()
var sheet := OptionButton.new()
var facing := OptionButton.new()
var preview := Preview.new()
var picker := FileDialog.new()
var saving := FileDialog.new()
var replace: Button
var export_png: Button
var replace_id := 0
var strip_view := Control.new()
var seek := HSlider.new()
var play: Button
var remove: Button
var use_all: Button
var info: Label
var status: Label
var counter: Label
var controls := {}
var groups := {}
var textures := {}
var draft := {}
var source := {}
var current := {}
var playing := true
var elapsed := 0.0
var refreshing := false
var last_sheet := 0

func label(parent: Control,value: String,color:=DIM) -> Label:
	var node := Label.new()
	node.text=value
	node.add_theme_font_size_override("font_size",14)
	node.add_theme_color_override("font_color",color)
	parent.add_child(node)
	return node

func button(parent: Control,value: String,fn: Callable) -> Button:
	var b := Button.new()
	b.text=value
	b.pressed.connect(fn)
	b.mouse_default_cursor_shape=Control.CURSOR_POINTING_HAND
	parent.add_child(b)
	return b

func row(parent: Control) -> HBoxContainer:
	var box := HBoxContainer.new()
	box.add_theme_constant_override("separation",8)
	parent.add_child(box)
	return box

func menu(parent: Control,node: OptionButton,fn: Callable) -> void:
	node.fit_to_longest_item=false
	node.clip_text=true
	node.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	node.item_selected.connect(fn)
	parent.add_child(node)

func number(parent: Control,key: String,caption: String) -> void:
	var cell := VBoxContainer.new()
	cell.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	parent.add_child(cell)
	label(cell,caption)
	var spin := SpinBox.new()
	spin.custom_minimum_size.x=119
	spin.min_value=Sprites.LIMITS[key][0]
	spin.max_value=Sprites.LIMITS[key][1]
	if key=="first":
		spin.min_value=1
		spin.max_value+=1
	spin.value_changed.connect(change.bind(key))
	controls[key]=spin
	cell.add_child(spin)

func _ready() -> void:
	title="LoreWars   /   Sprite and Animation Manager"
	ok_button_text="Apply artwork"
	dialog_hide_on_ok=false
	confirmed.connect(commit)
	var bg := StyleBoxFlat.new()
	bg.bg_color=Color("10202d")
	bg.set_corner_radius_all(6)
	bg.set_content_margin_all(16)
	add_theme_stylebox_override("panel",bg)
	var panel := VBoxContainer.new()
	panel.add_theme_constant_override("separation",12)
	add_child(panel)
	var main := row(panel)
	main.add_theme_constant_override("separation",22)
	main.size_flags_vertical=Control.SIZE_EXPAND_FILL
	var left := VBoxContainer.new()
	left.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	left.add_theme_constant_override("separation",9)
	main.add_child(left)
	var strip := row(left)
	label(strip,"LIVE PREVIEW",ACCENT).size_flags_horizontal=Control.SIZE_EXPAND_FILL
	button(strip,"−",zoom.bind(0.5))
	button(strip,"+",zoom.bind(2.0))
	button(strip,"Backdrop",func(): preview.light=not preview.light; preview.queue_redraw())
	preview.custom_minimum_size=Vector2(410,272)
	preview.size_flags_vertical=Control.SIZE_EXPAND_FILL
	left.add_child(preview)
	strip_view.custom_minimum_size.y=46
	strip_view.texture_filter=CanvasItem.TEXTURE_FILTER_NEAREST
	strip_view.draw.connect(draw_strip)
	strip_view.gui_input.connect(scrub_strip)
	left.add_child(strip_view)
	seek.step=1
	seek.value_changed.connect(scrub)
	left.add_child(seek)
	var playback := row(left)
	button(playback,"‹",step_frame.bind(-1))
	play=button(playback,"Pause",toggle)
	play.custom_minimum_size.x=74
	button(playback,"›",step_frame.bind(1))
	counter=label(playback,"",ACCENT)
	counter.custom_minimum_size.x=98
	menu(playback,facing,turn)
	info=label(left,"")
	info.clip_text=true
	var edit := VBoxContainer.new()
	edit.custom_minimum_size.x=432
	edit.add_theme_constant_override("separation",9)
	main.add_child(edit)
	label(edit,"OBJECT   /   ANIMATION",ACCENT)
	var obj_row := row(edit)
	menu(obj_row,target,pick_target)
	target.size_flags_stretch_ratio=1.7
	menu(obj_row,state,pick_state)
	label(edit,"ARTWORK   /   PNG SHEETS OR NUMBERED FRAMES",ACCENT)
	menu(edit,sheet,bind_sheet)
	var files := row(edit)
	import_button=button(files,"Import PNGs…",browse.bind(false))
	import_button.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	replace=button(files,"Replace…",browse.bind(true))
	replace.tooltip_text="Update every clip using this sheet. Incompatible grids will be rejected."
	export_png=button(files,"Save PNG…",choose_export)
	remove=button(files,"Delete",remove_sheet)
	remove.tooltip_text="Choose Sheet library in the object menu to delete an unused sheet."
	edit.add_child(HSeparator.new())
	var grid := GridContainer.new()
	grid.columns=3
	grid.add_theme_constant_override("h_separation",10)
	grid.add_theme_constant_override("v_separation",9)
	edit.add_child(grid)
	number(grid,"cols","Columns")
	number(grid,"rows","Rows")
	number(grid,"first","First frame")
	number(grid,"count","Frames / facing")
	number(grid,"fps","Frames / sec")
	var dirs := VBoxContainer.new()
	grid.add_child(dirs)
	label(dirs,"Directions")
	var options := OptionButton.new()
	for n in [1,4,8]:
		options.add_item(str(n),n)
	options.item_selected.connect(func(i): change(options.get_item_id(i),"directions"))
	dirs.add_child(options)
	controls.directions=options
	number(grid,"scale","Tile size (%)")
	number(grid,"x","Offset X")
	number(grid,"y","Offset Y")
	use_all=button(edit,"Use all frames",full_range)
	label(edit,"Read left to right, then down. Group frames by facing.\nStart facing east and turn clockwise. Offsets use 32 px per tile.")
	status=label(panel,"",ACCENT)
	status.clip_text=true
	picker.access=FileDialog.ACCESS_FILESYSTEM
	picker.file_mode=FileDialog.FILE_MODE_OPEN_FILES
	picker.use_native_dialog=false
	picker.filters=PackedStringArray(["*.png ; PNG sheets and frames"])
	picker.title="Open a PNG sheet or select a sequence of equal-size PNGs"
	picker.files_selected.connect(import_files)
	add_child(picker)
	saving.access=FileDialog.ACCESS_FILESYSTEM
	saving.file_mode=FileDialog.FILE_MODE_SAVE_FILE
	saving.use_native_dialog=false
	saving.filters=PackedStringArray(["*.png ; PNG sheet"])
	saving.title="Save a copy of this sheet to a new PNG file"
	saving.file_selected.connect(save_png)
	add_child(saving)
	visibility_changed.connect(release_hidden)
	set_process(false)

func release_hidden() -> void:
	set_process(visible)
	if visible:
		return
	textures.clear()
	native=null
	preview.native=null
	preview.texture=null
	preview.current={}
	source={}
	draft={}
	current={}

func say(message: String,warn:=false) -> void:
	status.text=message
	status.tooltip_text=message
	status.add_theme_color_override("font_color",WARN if warn else ACCENT)

func open_draft(doc: Dictionary,id: int,roster: Dictionary={},bank: Native=null) -> void:
	native=bank
	preview.native=bank
	source=doc
	draft=doc.get("sprites",Sprites.empty()).duplicate(true)
	groups.clear()
	textures.clear()
	target.clear()
	last_sheet=0
	replace_id=0
	for item in doc.types+doc.weapons+doc.upgrades+doc.get("abilities",[]):
		target.add_item("%s   /   %s"%[Sprites.category(item).capitalize(),item.name],item.id)
		groups[item.id]=Sprites.states(item)
		if item.id==id:
			target.select(target.item_count-1)
	for kind in roster:
		var row: Dictionary=roster[kind]
		target.add_item("PC #%d   /   %s"%[kind,row.name],kind)
		groups[kind]=Sprites.STATES.building if row.building else Sprites.STATES.unit
		if kind==id:
			target.select(target.item_count-1)
	target.add_item("Sheet library",LIBRARY)
	for asset in draft.sheets:
		var img := Sprites.decode(Marshalls.base64_to_raw(asset.png))
		textures[asset.id]=ImageTexture.create_from_image(img)
		last_sheet=maxi(asset.id,last_sheet)
	preview.zoom=1.0
	playing=true
	update_sheets()
	pick_target(target.selected)
	popup_centered(Vector2i(998,622))

func update_sheets() -> void:
	sheet.clear()
	sheet.add_item("No artwork   /   Use default",0)
	for asset in draft.sheets:
		var size: Vector2=textures[asset.id].get_size()
		sheet.add_item("%s   ·   %d × %d   #%d"%[asset.name,size.x,size.y,asset.id],asset.id)

func pick_target(index: int) -> void:
	state.clear()
	if target.get_item_id(index)!=LIBRARY:
		for key in groups[target.get_item_id(index)]:
			state.add_item(key.capitalize())
		var kind := target.get_item_id(index)
		if native!=null and native.has(kind):
			for key in EXTRA:
				if native.supports(kind,key):
					state.add_item(EXTRA[key])
					state.set_item_metadata(state.item_count-1,key)
	state.disabled=state.item_count==0
	pick_state(state.selected)

func key_name() -> String:
	if state.selected<0:
		return ""
	var key=state.get_item_metadata(state.selected)
	return key if key!=null else state.get_item_text(state.selected).to_lower()

func pick_state(_index: int) -> void:
	var kind := target.get_selected_id()
	var extra := key_name() in EXTRA
	import_button.disabled=extra
	sheet.disabled=extra
	sheet.set_item_text(0,"Original PC artwork" if native!=null and native.has(kind) else "No artwork   /   Use default")
	current=Sprites.clip(draft,target.get_selected_id(),key_name())
	sheet.select(sheet.get_item_index(current.get("sheet",0)))
	show_clip()

func bind_sheet(index: int,cols:=1,rows:=1,count:=-1) -> void:
	var id := sheet.get_item_id(index)
	if not current.is_empty() and current.sheet==id:
		return
	if not current.is_empty():
		draft.clips.erase(current)
	current={}
	if id>0 and not state.disabled:
		current=Sprites.make_clip(target.get_selected_id(),key_name(),id,cols,rows)
		# Reuse the cut of an existing sheet. Each clip remains independent.
		if count<0:
			for c in draft.clips:
				if c.sheet==id:
					current=c.duplicate()
					current.object=target.get_selected_id()
					current.state=key_name()
					if c.object==current.object:
						break
		if count>0:
			current.count=count
		draft.clips.append(current)
	show_clip()

func show_clip() -> void:
	refreshing=true
	for key in controls:
		var control: Control=controls[key]
		if key=="directions":
			control.disabled=current.is_empty()
			control.select(control.get_item_index(current.get(key,1)))
		else:
			control.editable=not current.is_empty()
			control.value=current.get(key,0)+(1 if key=="first" else 0)
	use_all.disabled=current.is_empty()
	remove.disabled=sheet.get_selected_id()<=0 or not state.disabled
	replace.disabled=sheet.get_selected_id()<=0
	export_png.disabled=replace.disabled
	refreshing=false
	preview.heading=0
	refresh_preview()

func change(value: float,key: String) -> void:
	if refreshing or current.is_empty():
		return
	current[key]=int(value)-(1 if key=="first" else 0)
	refresh_preview()

func full_range() -> void:
	if current.is_empty():
		return
	current.first=0
	current.count=clampi(current.cols*current.rows/current.directions,1,Sprites.MAX_FRAMES)
	show_clip()

func refresh_preview() -> void:
	preview.current={}
	preview.texture=textures.get(sheet.get_selected_id())
	preview.frame=0
	elapsed=0.0
	facing.clear()
	info.text="The outline represents one map tile."
	var kind := target.get_selected_id()
	if current.is_empty() and native!=null and native.has(kind) and not state.disabled:
		var key := key_name()
		var supported := native.supports(kind,key)
		var shown := key if supported else "idle"
		var duration := maxi(1,native.duration(kind,shown))
		var directional: bool=native.image_for(kind).turn or native.has(native.turrets[kind])
		preview.current={"native":kind,"state":shown,"count":duration,"fps":24}
		for d in (32 if directional else 1):
			facing.add_item((COMPASS[(d/4+6)%8] if d%4==0 else "%.2f°"%(d*11.25)) if directional else "Fixed")
		preview.heading=mini(preview.heading,facing.item_count-1)
		facing.select(preview.heading)
		info.text="Original PC   ·   %d ticks at 24 Hz   ·   %.2f s"%[duration,duration/24.0]
		if not supported:
			say("This unit has no "+key+" track. Showing idle artwork.")
		elif key in EXTRA:
			say("Additional PC animation. Choose Idle, Move, Attack or Death to assign a PNG replacement.")
		else:
			say("Previewing original PC artwork. Import a PNG to override it or choose Original PC artwork to restore it.")
	elif current.is_empty():
		if state.disabled:
			say("Manage sheets here. Choose an object above to assign artwork, or create one in F6.")
			if preview.texture!=null:
				preview.current=Sprites.make_clip(0,"idle",sheet.get_selected_id())
				info.text="Whole sheet   ·   %d assignments"%draft.clips.filter(func(c): return c.sheet==sheet.get_selected_id()).size()
		else:
			say("Select or import artwork. Choose No artwork to detach it. Delete unused sheets in Sheet library.")
	else:
		var size := Vector2i(preview.texture.get_size())
		if Sprites.grid_ok(current,size):
			preview.current=current
			info.text="%d × %d px per frame    ·    %.2f s per facing    ·    %d%% tile size"%[size.x/current.cols,size.y/current.rows,float(current.count)/current.fps,current.scale]
			say("%d sheets   ·   %d clips    /    Apply saves all assignments to this draft."%[draft.sheets.size(),draft.clips.size()])
			for i in current.directions:
				facing.add_item(COMPASS[i*8/current.directions] if current.directions>1 else "Fixed")
			preview.heading=mini(preview.heading,current.directions-1)
			facing.select(preview.heading)
		else:
			say("Use an evenly divisible grid and fit every facing within the sheet. Maximum 1,024 cells.",true)
	var count: int=preview.current.get("count",1)
	facing.disabled=facing.item_count<2
	seek.editable=count>1
	seek.set_block_signals(true)
	seek.max_value=count-1
	seek.set_block_signals(false)
	play.disabled=count<=1
	display_frame(0)

func display_frame(n: int) -> void:
	var count: int=preview.current.get("count",1)
	preview.frame=posmod(n,count)
	seek.set_value_no_signal(preview.frame)
	counter.text="  %d / %d"%[preview.frame+1,count]
	play.text="Pause" if playing and count>1 else "Play"
	preview.queue_redraw()
	strip_view.queue_redraw()

func _process(delta: float) -> void:
	if not playing or preview.current.is_empty() or preview.current.count<=1:
		return
	elapsed+=delta*preview.current.fps
	if elapsed>=1.0:
		display_frame(preview.frame+int(elapsed))
		elapsed-=int(elapsed)

func scrub(value: float) -> void:
	playing=false
	elapsed=0.0
	display_frame(int(value))

func step_frame(amount: int) -> void:
	scrub(preview.frame+amount)

func toggle() -> void:
	playing=not playing
	display_frame(preview.frame)

func turn(index: int) -> void:
	preview.heading=index
	preview.queue_redraw()
	strip_view.queue_redraw()

func zoom(factor: float) -> void:
	preview.zoom=clampf(preview.zoom*factor,0.25,4.0)
	preview.queue_redraw()

func strip_range() -> Vector2i:
	var count: int=preview.current.get("count",0)
	var slots := mini(count,maxi(1,int(strip_view.size.x/50)))
	return Vector2i(clampi(preview.frame-slots/2,0,count-slots),slots)

func draw_strip() -> void:
	var span := strip_range()
	for i in span.y:
		var idx := span.x+i
		var rect := Rect2(50*i,0,46,46)
		strip_view.draw_rect(rect,Color("203544"))
		if preview.current.has("native"):
			native.draw(strip_view,preview.current.native,preview.current.state,idx,preview.heading,rect.get_center(),19.0,rect)
		else:
			var src := Sprites.region(preview.current,Vector2i(preview.texture.get_size()),idx,preview.heading)
			var extent := src.size*(39.0/maxf(src.size.x,src.size.y))
			strip_view.draw_texture_rect_region(preview.texture,Rect2((rect.get_center()-extent/2).round(),extent),src)
		if idx==preview.frame:
			strip_view.draw_rect(rect,ACCENT,false,2)

func scrub_strip(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index==MOUSE_BUTTON_LEFT:
		var span := strip_range()
		var index := int(event.position.x/50)
		if index>=0 and index<span.y:
			scrub(span.x+index)

func browse(replacing: bool) -> void:
	replace_id=sheet.get_selected_id() if replacing else 0
	picker.title="Replace this sheet for all linked clips" if replacing else "Open a PNG sheet or select a sequence of equal-size PNGs"
	picker.popup_centered_ratio(0.8)

func chosen_asset() -> Dictionary:
	for s in draft.sheets:
		if s.id==sheet.get_selected_id():
			return s
	return {}

func choose_export() -> void:
	var asset := chosen_asset()
	if not asset.is_empty():
		saving.current_file=asset.name.get_file().validate_filename()+".png"
		saving.popup_centered_ratio(0.8)

func save_png(path: String) -> void:
	var asset := chosen_asset()
	if asset.is_empty() or path.get_extension().to_lower()!="png" or FileAccess.file_exists(path):
		say("Choose a new .png filename. Existing files are protected.",true)
		return
	var data := Marshalls.base64_to_raw(asset.png)
	var file := FileAccess.open(path,FileAccess.WRITE)
	if file==null or not file.store_buffer(data):
		say("Could not write the PNG. Check the destination.",true)
		return
	file.close()
	if FileAccess.get_file_as_bytes(path)!=data:
		say("Could not verify the exported PNG.",true)
		return
	say("Saved a copy of the entire sheet to "+path.get_file()+".")

func replace_sheet(asset_id: int,result: Dictionary) -> void:
	var next := draft.duplicate(true)
	var image := Sprites.decode(Marshalls.base64_to_raw(result.png))
	for c in next.clips:
		if c.sheet==asset_id and not Sprites.grid_ok(c,image.get_size()):
			say("Replacement does not fit the %s grid on object #%d. The original sheet is unchanged."%[c.state,c.object],true)
			return
	for asset in next.sheets:
		if asset.id==asset_id:
			asset.png=result.png
	if Sprites.validate(next,source,not source.has("schema")).is_empty():
		say("Check all clip settings and the artwork budget before replacing this sheet.",true)
		return
	draft=next
	textures[asset_id]=ImageTexture.create_from_image(image)
	update_sheets()
	sheet.select(sheet.get_item_index(asset_id))
	current=Sprites.clip(draft,target.get_selected_id(),key_name())
	show_clip()
	say("Replacement staged for all linked clips. Apply artwork to keep it.")

func import_files(paths: PackedStringArray) -> void:
	var requested := replace_id
	replace_id=0
	var result := Sprites.read_files(paths)
	if result.has("error"):
		say(result.error,true)
		return
	if requested>0:
		replace_sheet(requested,result)
		return
	var id := last_sheet+1
	for asset in draft.sheets:
		if asset.png==result.png:
			id=asset.id
			break
	if id>last_sheet:
		var asset := {"id":id,"name":result.name,"png":result.png}
		var trial := {"sheets":draft.sheets+[asset],"clips":[]}
		if Sprites.validate(trial,source,not source.has("schema")).is_empty():
			say("Artwork limit reached. Keep sheets within 4 MiB combined and 8 megapixels.",true)
			return
		last_sheet=id
		draft.sheets.append(asset)
		textures[id]=ImageTexture.create_from_image(Sprites.decode(Marshalls.base64_to_raw(asset.png)))
		update_sheets()
	sheet.select(sheet.get_item_index(id))
	bind_sheet(sheet.selected,result.cols,result.rows,result.count)

func remove_sheet() -> void:
	var id := sheet.get_selected_id()
	for c in draft.clips:
		if c.sheet==id:
			say("Clear the %s clip on object #%d using No artwork before deleting this sheet."%[c.state,c.object],true)
			return
	draft.sheets=draft.sheets.filter(func(s): return s.id!=id)
	update_sheets()
	pick_state(state.selected)

func commit() -> void:
	for field in controls.values():
		if field is SpinBox and field.get_line_edit().has_focus():
			field.apply()
	for c in draft.clips:
		if not Sprites.grid_ok(c,Vector2i(textures[c.sheet].get_size())):
			target.select(target.get_item_index(c.object))
			pick_target(target.selected)
			state.select(groups[c.object].find(c.state))
			pick_state(state.selected)
			say("Check this clip. Its grid or frame range does not fit the selected sheet.",true)
			return
	var result := Sprites.empty() if draft.sheets.is_empty() else Sprites.validate(draft,source,not source.has("schema"))
	if result.is_empty():
		say("Check the artwork assignments and file budget.",true)
		return
	var check := source.duplicate()
	Sprites.assign(check,result)
	if JSON.stringify(check,"\t").to_utf8_buffer().size()>8*1024*1024:
		say("This draft exceeds the 8 MiB save budget.",true)
		return
	hide()
	applied.emit(result)
