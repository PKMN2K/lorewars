# SPDX-License-Identifier: MIT
# Pass a private US image or ZIP and an empty output directory.
extends SceneTree

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var args := OS.get_cmdline_user_args()
	print("Native RTSScenario = ",ClassDB.class_exists("RTSScenario"))
	if args.size() not in [2,3]:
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
	var example: String = args[2] if args.size()==3 else get_script().resource_path.get_base_dir().path_join("../examples/Scout-Flight.lwpatch")
	editor._load_patch(example)
	if editor.map.objects.types.size()!=2:
		push_error(editor.notice)
		quit(1)
		return
	var original: Dictionary=editor.map.changes()
	var before: PackedByteArray=editor.map.encode()
	var valid: bool=original.version==6 and original.objects.units.size()==2
	valid=valid and not editor.map.save_as(args[1].path_join("unsupported.chk"),true)
	editor.build_mode.select(0)
	editor._show_build_dialog()
	await process_frame
	print(editor.build_note.text)
	valid=valid and editor.build_dialog.visible and editor.build_mode.selected==2
	valid=valid and editor.build_mode.is_item_disabled(0) and editor.build_mode.is_item_disabled(1)
	valid=valid and "3 units edited" in editor.build_note.text
	valid=valid and "256  Rover" in editor.build_note.text and "257  Kestrel" in editor.build_note.text
	editor.build_dialog.hide()
	editor._choose_build_file()
	editor.dialog.hide()
	var path := args[1].path_join("Scout-Flight.n64")
	editor._file_chosen(path)
	while editor.scanning:
		await process_frame
	print(editor.notice)
	valid=valid and "2 new IDs" in editor.notice and FileAccess.file_exists(path)
	valid=valid and editor.map.encode()==before and editor.map.changes()==original
	editor._build_rom(path)
	valid=valid and not editor.scanning and "protected" in editor.notice
	editor.history(false)
	editor._show_build_dialog()
	valid=valid and editor.build_dialog.visible and not editor.build_mode.is_item_disabled(0) and not editor.build_mode.is_item_disabled(1)
	editor.build_dialog.hide()
	editor.history(true)
	valid=valid and editor.map.changes()==original
	editor.edit_objects()
	valid=valid and editor.object_dialog.visible
	editor.object_dialog.hide()
	editor.edit_sprites()
	valid=valid and editor.sprite_dialog.visible
	editor.sprite_dialog.hide()
	editor.map.objects.erase("sprites")
	editor._show_build_dialog()
	valid=valid and not editor.build_dialog.visible and "Idle" in editor.notice
	if not valid:
		push_error("Expanded-unit editor regression")
	quit(0 if valid else 1)
