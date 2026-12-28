# SPDX-License-Identifier: MIT
# Optional integration test. Read the unlock phrase from an anonymous pipe.
extends SceneTree

const Scenario := preload("res://scenario.gd")
const Bridge := preload("res://bridge.gd")
var failures := 0
var checks := 0

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		push_error(label)
		failures += 1

func run() -> void:
	var args := OS.get_cmdline_user_args()
	var key := OS.read_string_from_stdin().trim_suffix("\n").trim_suffix("\r")
	var scene = load("res://studio.tscn").instantiate()
	root.add_child(scene)
	await process_frame
	scene._assets()
	await process_frame
	check(scene.password_field.secret,"password masking")
	scene.unlock.hide()
	var rejected := Bridge.run(args[0],"",Bridge.script_path(),"wrong-test-value")
	check(rejected.has("error") and rejected.error.contains("unlock"),"reject wrong password")
	scene.pending_key = key
	scene.start_scan(args[0],"")
	while scene.scanning:
		await process_frame
	check(scene.available_maps.size()==96,"catalog")
	if scene.available_maps.is_empty():
		print(scene.notice)
		quit(1)
		return
	scene.catalog_list.select(2)
	scene.picker.hide()
	scene._open_member()
	while scene.scanning:
		await process_frame
	check(scene.map!=null and scene.art!=null,"open map from encrypted ZIPs")
	if scene.map==null or scene.art==null:
		print(scene.notice)
		quit(1)
		return
	await process_frame
	check(scene.map.member=="008/00A" and scene.map.encode()==scene.map.source,"identity read")
	check(scene.art.frames.size()==228 and scene.art.terrain.get_width()==1024,"sprites and terrain")
	scene._palette()
	await process_frame
	check(scene.tile_list.item_count>10,"populate visual brush palette")
	scene.tile_list.select(3)
	var selected: int = scene.tile_list.get_item_metadata(3)
	scene.tiles_dialog.hide()
	scene._choose_tile()
	check(scene.terrain_id==selected,"choose tile")
	scene._map_mode("Units")
	scene.cycle_unit(1)
	scene._palette(true)
	await process_frame
	check(scene.tile_list.item_count==228 and not scene.art.labels[0].is_empty(),"unit palette")
	var next_type: int = (scene.map.units[1][2]+1)%228
	scene.tile_list.select(next_type)
	scene.tiles_dialog.hide()
	scene._choose_tile()
	check(scene.map.units[1][2]==next_type,"change selected unit")
	scene.history(false)
	scene.set_unit_field(1 if scene.map.units[1][3]!=1 else 2,3)
	scene._zoom(1)
	await process_frame
	var test := Scenario.new()
	test.load_data(scene.map.source,"original",scene.map.member)
	check(test.apply_changes(scene.map.changes()) and test.encode()==scene.map.encode(),"unit patch")
	scene.history(false)
	check(scene.map.encode()==scene.map.source,"undo restores all bytes")
	var source_hash: String = scene.map.digest
	scene._lock()
	check(scene.session_key.is_empty() and scene.art==null and scene.map==null and scene.available_maps.is_empty(),"lock")
	if args.size()>1:
		scene.start_scan(args[1],"008/00A")
		while scene.scanning:
			await process_frame
		check(scene.map!=null and scene.map.digest==source_hash and scene.art!=null,"direct ROM view")
	scene.queue_free()
	await process_frame
	print("Game Assets ",checks," checks, ",failures," failed. Native RTSScenario = ",ClassDB.class_exists("RTSScenario"))
	quit(1 if failures else 0)
