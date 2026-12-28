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
	for mode in 2:
		var path:=args[1].path_join("retail.n64" if mode==0 else "homebrew.n64")
		editor.build_mode.select(mode)
		editor._show_build_dialog()
		valid=valid and editor.build_dialog.visible and "2 units edited" in editor.build_note.text
		editor.build_dialog.hide()
		editor._choose_build_file()
		valid=valid and editor.action=="build_output"
		editor.dialog.hide()
		editor._file_chosen(path)
		while editor.scanning:
			await process_frame
		print(editor.notice)
		valid=valid and FileAccess.file_exists(path) and editor.notice.begins_with("Built ")
		valid=valid and editor.dirty and editor.undo.size()==undo_size and editor.map.encode()==expected
		editor._build_rom(path)
		valid=valid and not editor.scanning and "protected" in editor.notice
	editor.map.fog[0]^=1
	editor._show_build_dialog()
	valid=valid and not editor.build_dialog.visible and "fog" in editor.notice
	if not valid:
		push_error("An editor build or draft preservation check failed.")
	else:
		print("ROM builds, additions, undo, skirmish, patch reload and source guards passed.")
	quit(0 if valid else 1)
