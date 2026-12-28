# SPDX-License-Identifier: MIT
# Run against a local USA cartridge with an empty output directory.
extends SceneTree

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	print("Native RTSScenario = ", ClassDB.class_exists("RTSScenario"))
	var args := OS.get_cmdline_user_args()
	if args.size()!=2:
		push_error("Pass a local US cartridge and empty output directory.")
		quit(1)
		return
	var editor = load("res://studio.tscn").instantiate()
	root.add_child(editor)
	await process_frame
	editor.start_scan(args[0],"008/008")
	while editor.scanning:
		await process_frame
	if editor.map==null:
		push_error(editor.notice)
		quit(1)
		return
	var before: Dictionary=editor.snapshot()
	for y in range(52,55):
		for x in range(50,55):
			editor.map.tiles[y*64+x]=98+(x+y)%4
	editor.map.units[8]=[1888,1856,5,1]
	editor.record(before)
	editor._map_mode("Units")
	editor.unit_idx=8
	editor.add_native_unit(Vector2i(61,60))
	editor.set_unit_field(7,2)
	var expected: PackedByteArray=editor.map.encode()
	var delta: Dictionary=editor.map.changes()
	var valid: bool=delta.version==4 and delta.added==[[1968,1936,7,1]]
	valid=valid and editor.map.save_as(args[1].path_join("test.lwpatch"),false)
	valid=valid and editor.map.save_as(args[1].path_join("test.chk"),true)
	editor.remove_native_unit()
	valid=valid and editor.map.changes().version==3
	editor.history(false)
	valid=valid and editor.map.changes()==delta
	editor.map.restore(before)
	editor._load_patch(args[1].path_join("test.lwpatch"))
	valid=valid and editor.map.encode()==expected
	editor.toggle_test()
	valid=valid and editor.sim!=null
	editor.toggle_test()
	var undo_size: int=editor.undo.size()
	for mode in 3:
		var path:=args[1].path_join(editor.BUILD_TARGETS[mode]+".n64")
		editor.build_mode.select(mode)
		editor._show_build_dialog()
		valid=valid and editor.build_dialog.visible and "2 units edited" in editor.build_note.text
		valid=valid and editor.build_dialog.size.y<=760 and editor.build_dialog.size.x<=1280
		if mode==2:
			valid=valid and "32 MiB bank" in editor.build_note.text and editor.rom_storage.stored_bytes>0
		editor.build_dialog.hide()
		editor._choose_build_file()
		valid=valid and editor.action=="build_output"
		editor.dialog.hide()
		editor._file_chosen(path)
		while editor.scanning:
			await process_frame
		print(editor.notice)
		valid=valid and FileAccess.file_exists(path) and editor.notice.begins_with("Built ")
		if mode==2:
			valid=valid and "0x02000000" in editor.notice and FileAccess.open(path,FileAccess.READ).get_length()==67108864
		valid=valid and editor.dirty and editor.undo.size()==undo_size and editor.map.encode()==expected
		editor._build_rom(path)
		valid=valid and not editor.scanning and "protected" in editor.notice
	# Use the real catalog and UI controls, with an unplaced infantry hero.
	editor.edit_retail()
	await process_frame
	var panel=editor.retail_dialog
	panel.filter.select(1)
	panel.search.text="020"
	panel.refresh()
	valid=valid and panel.visible and panel.selected==20 and panel.list.item_count==1
	print("Slot ",panel.selected,"  hero matches ",panel.list.item_count,"  panel ",panel.size)
	panel.rename_field.text="Vanguard"
	for i in 6:
		panel.values[i].value=[275,0,4,390,95,25][i]
	panel.owner_picker.select(1)
	panel.place.pressed.emit()
	valid=valid and not panel.visible and editor.retail_brush==20 and editor.map.units.size()==19
	editor.add_native_unit(Vector2i(57,60))
	editor.add_native_unit(Vector2i(57,60))
	var variant: Dictionary=editor.map.changes()
	var edited: PackedByteArray=editor.map.encode()
	valid=valid and variant.version==5 and variant.added==[[1968,1936,7,1],[1840,1936,20,1]]
	valid=valid and variant.get("retail",[])==[[20,275,0,4,390,95,25,"Vanguard"]]
	print("Variant settings ",variant.get("retail",[]),"  added ",variant.added)
	valid=valid and editor.map.save_as(args[1].path_join("Vanguard.lwpatch"),false)
	valid=valid and editor.map.save_as(args[1].path_join("variant.chk"),true)
	editor.history(false)
	editor.history(false)
	valid=valid and editor.map.encode()==expected
	editor.history(true)
	editor.history(true)
	valid=valid and editor.map.encode()==edited
	editor.map.restore(before)
	editor._load_patch(args[1].path_join("Vanguard.lwpatch"))
	valid=valid and editor.map.encode()==edited
	editor.toggle_test()
	var t: Dictionary=editor.sim.types[20]
	print("F5 slot 20 ",t.name," ",t.hp," HP  armor ",t.armor)
	valid=valid and t.name=="Vanguard" and t.hp==275 and t.armor==4 and t.cost==95 and t.gas==25 and t.time==390
	valid=valid and editor.sim.actors.any(func(a): return a.type==20 and a.team==1 and a.hp==275*256)
	editor.toggle_test()
	for mode in [2,0,1]:
		editor.build_mode.select(mode)
		var path:=args[1].path_join(["variant32.n64","variantHome.n64","variant.n64"][mode])
		editor._build_rom(path)
		while editor.scanning:
			await process_frame
		print(editor.notice)
		valid=valid and FileAccess.file_exists(path) and editor.notice.begins_with("Built ")
	editor.map.fog[0]^=1
	editor._show_build_dialog()
	valid=valid and not editor.build_dialog.visible and "fog" in editor.notice
	if not valid:
		push_error("An editor build or draft preservation check failed.")
	else:
		print("ROM builds, additions, undo, skirmish, patch reload and source guards passed.")
	quit(0 if valid else 1)
