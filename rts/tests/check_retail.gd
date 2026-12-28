# SPDX-License-Identifier: MIT
extends SceneTree

const Scenario := preload("res://scenario.gd")
var errors := 0
var checks := 0

func check(ok: bool,detail: String) -> void:
	checks+=1
	if not ok:
		push_error(detail)
		errors+=1

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var editor = load("res://studio.tscn").instantiate()
	root.add_child(editor)
	await process_frame
	editor._demo_chk()
	var m=editor.map
	var original: PackedByteArray=m.encode()
	var panel=editor.retail_dialog
	var key := InputEventKey.new()
	key.pressed=true
	key.keycode=KEY_F7
	editor._unhandled_key_input(key)
	await process_frame
	check(panel.visible and panel.selected==0 and panel.size.x<=1280 and panel.size.y<=760,"F7 and layout")
	panel.values[0].value=210
	panel.hide()
	check(m.encode()==original and m.retail.is_empty() and editor.undo.is_empty(),"cancel is atomic")
	editor.edit_retail()
	panel.rename_field.text="Badé"
	panel.commit(false)
	check(panel.visible and m.retail.is_empty(),"invalid name keeps draft open")
	panel.rename_field.text="Scouts"
	panel.values[0].value=93
	panel.search.text="Zealot"
	panel.refresh()
	check(panel.list.item_count==1 and panel.selected==65 and panel.values[1].editable,"slot filter and shields")
	panel.copy_stats(panel.copy.get_item_index(0))
	check(panel.values[0].value==93,"copy current draft stats")
	panel.values[1].value=77
	panel.owner_picker.select(2)
	panel.commit(true)
	check(m.retail.size()==2 and m.retail[0][1]==93 and m.retail[65][2]==77,"multi-edit draft")
	check(editor.undo.size()==1 and editor.retail_brush==65 and editor.layer=="Units","one undo and armed brush")
	var delta: Dictionary=m.changes()
	var raw: PackedByteArray=m.encode()
	check(delta.version==5 and not delta.has("added"),"version 5 without placements")
	check(m.apply_changes(JSON.parse_string(JSON.stringify(delta))) and raw==m.encode(),"stat-only JSON round trip")
	var next := Scenario.new()
	check(next.load_data(raw,"reopen").is_empty() and next.encode()==raw,"raw CHK round trip")
	editor.toggle_test()
	check(editor.sim.types[0].name=="Scouts" and editor.sim.types[0].hp==93 and editor.sim.types[65].shield==77,"playtest settings")
	editor.toggle_test()
	for edit in [[delta.retail[0],delta.retail[0]],[],[[true,1,2,3,4,5,6,""]],[[4,1,2,256,4,5,6,""]]]:
		var bad := delta.duplicate(true)
		bad.terrain=[[0,123]]
		bad.retail=edit
		check(not m.apply_changes(bad) and m.encode()==raw,"invalid patch retained live map")
	editor.edit_retail()
	panel.reset_slot()
	panel.commit(false)
	check(m.retail.size()==1 and not m.retail.has(65),"restore a single slot")
	editor.history(false)
	check(m.encode()==raw,"undo reset")
	editor.history(false)
	check(m.encode()==original and m.retail.is_empty(),"undo group restores source")
	editor.history(true)
	check(m.encode()==raw,"redo")
	editor.edit_retail()
	panel.search.text="no such slot"
	panel.refresh()
	check(panel.place.disabled,"no hidden brush on empty results")
	panel.hide()
	print("Retail slots ",checks," checks, ",errors," failed. Native RTSScenario = ",ClassDB.class_exists("RTSScenario"))
	quit(1 if errors else 0)
