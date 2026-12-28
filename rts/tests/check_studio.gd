extends SceneTree

const Model := preload("res://model.gd")
const MapData := preload("res://scenario.gd")
const Cart := preload("res://cartridge.gd")
const Sample := preload("res://example.gd")
const Bridge := preload("res://bridge.gd")
const Match := preload("res://match.gd")
var failures := 0
var checks := 0

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)

func run() -> void:
	var workspace := OS.get_user_data_dir().path_join("test-"+str(Time.get_ticks_usec()))
	DirAccess.make_dir_recursive_absolute(workspace)
	var test_path := workspace.path_join("a.lorewars")
	var p := Model.fresh()
	check(Model.validate(p) == p,"starter map validates")
	check(Model.write_project(test_path,p),"project save")
	check(Model.read_project(test_path)==p,"project reload")
	var wrong := p.duplicate(true)
	wrong.units.append(p.units[0])
	check(Model.validate(wrong).is_empty(),"reject overlapping actors")
	wrong = p.duplicate(true)
	wrong.tiles[0] = -1
	check(Model.validate(wrong).is_empty(),"reject corrupt terrain")
	check(not Model.paint(p,Vector2i(4,14),1,0),"cannot drown outpost")
	check(Model.paint(p,Vector2i(0,0),1,0),"paint channel")
	check(not Model.paint(p,Vector2i(0,0),6,0),"block ground vehicle")
	check(Model.paint(p,Vector2i(0,0),8,0),"allow aircraft")
	var sim := Match.new(Model.fresh())
	var sim2 := Match.new(Model.fresh())
	check(sim.produce(0,1) and sim2.produce(0,1),"train")
	check(sim.credits[0]==55 and not sim.produce(0,2),"pay and reject excess cost")
	var initial: int = sim.actors[2].cell
	sim.command(12+Model.W*9)
	sim2.command(12+Model.W*9)
	for i in 35:
		sim.step()
		sim2.step()
	check(sim.actors[2].cell!=initial,"move order")
	check(sim.actors==sim2.actors,"deterministic ticks")
	for k in 3:
		var data := PackedByteArray()
		data.resize(64)
		data.encode_u32(0,0x40123780)
		var expected := data.duplicate()
		var order: String = ["z64","v64","n64"][k]
		if k==1: data.bswap16()
		if k==2: data.bswap32()
		check(Cart.byte_order(data)==order,"byte order "+order)
		var prefix := workspace.path_join("in valid."+order)
		var dummy := FileAccess.open(prefix,FileAccess.WRITE)
		dummy.store_buffer(data)
		dummy.close()
		check(Cart.inspect(prefix).has("error"),"reject false ROM "+order)
		var answer := Bridge.run(prefix,"",Bridge.script_path())
		check(answer.has("error") and answer.error.begins_with("Unsupported cartridge"),"recomp gate "+order)
		check(FileAccess.get_file_as_bytes(prefix)==data,"never writes ROM")
		Cart.normalize(data,order)
		check(data==expected,"normalize "+order)
	var raw := Sample.make()
	var m := MapData.new()
	check(m.load_data(raw,"synthetic","001/005")=="","CHK fixture")
	check(m.encode()==raw,"preserve all bytes")
	check(m.units.size()==6 and m.locations.size()==64 and m.fog.size()==704,"all layers")
	check(m.load_data(raw.slice(0,-1),"broken")!="" and m.encode()==raw,"transactional decode")
	m.tiles[11] = 3456
	m.units[1][3]=9
	m.units[2][0]=22
	m.fog[0]=79
	m.locations[1]=[1,2,3,4]
	var out := m.encode()
	check(out.decode_u16(m.editor_tiles+22)==3456,"editor TILE matches MTXM")
	check(out[-1]==raw[-1] and out.slice(-20)==raw.slice(-20),"preserve strings")
	check(raw==Sample.make(),"input immutable")
	var delta := m.changes()
	var other := MapData.new()
	other.load_data(raw,"example","001/005")
	check(other.apply_changes(JSON.parse_string(JSON.stringify(delta))) and other.encode()==out,"round-trip patch")
	delta.source_sha256="wrong"
	check(not other.apply_changes(delta) and other.encode()==out,"reject wrong map without mutation")
	delta=m.changes()
	delta.units.append([777,0,0,1,1])
	check(not other.apply_changes(delta) and other.encode()==out,"reject out-of-bounds edits")
	var copy := workspace.path_join("map.chk")
	check(m.save_as(copy,true) and FileAccess.get_file_as_bytes(copy)==out and not m.save_as(copy,true),"never overwrite CHK")
	var ui = load("res://studio.tscn").instantiate()
	root.add_child(ui)
	await process_frame
	ui.set_stat(155,0)
	ui.history(false)
	check(ui.project.types[1].hp==70,"undo stat")
	ui.history(true)
	check(ui.project.types[1].hp==155,"redo stat")
	ui.toggle_test()
	check(ui.sim!=null,"playtest")
	for j in 4:
		ui.sim.step()
	await process_frame
	ui.toggle_test()
	check(ui.sim==null and ui.project.types[1].hp==155,"return to editor")
	ui._demo_chk()
	await process_frame
	check(ui.map.width==32 and ui.map.units.size()==6,"UI CHK open")
	ui._map_mode("Fog")
	ui.paint_special(Vector2i(5,15))
	check(ui.map.fog[15*32+5] & 1==1,"fog brush")
	await process_frame
	ui._map_mode("Locations")
	ui.drag_from=Vector2i(2,3)
	ui.paint_special(Vector2i(6,7))
	check(ui.map.locations[0]==[64,96,224,256],"location drag")
	ui.location_idx=63
	ui.paint_special(Vector2i(3,3))
	check(ui.map.locations[63]==[0,0,1024,704],"protect Anywhere")
	await process_frame
	ui._map_mode("Units")
	ui.cycle_unit(1)
	ui.set_unit_field(6,3)
	check(ui.map.units[1][3]==6,"edit owner")
	await process_frame
	check(ui.forge.prepare(ui.map)=="","create working copy")
	var work_path: String=ui.forge.working_file
	check(ui.forge.receive().has("error"),"unchanged working copy")
	var before: PackedByteArray=ui.map.encode()
	var returned := before.duplicate()
	returned.encode_u16(ui.map.unit_start+4,234)
	var target:= FileAccess.open(work_path,FileAccess.WRITE)
	target.store_buffer(returned)
	target.close()
	ui._reload_forge()
	check(ui.map.units[0][0]==234 and ui.map.encode()==returned,"accept compatible ChkForge changes")
	ui.history(false)
	check(ui.map.encode()==before,"undo ChkForge import")
	ui.history(true)
	var unknown := returned.duplicate()
	unknown[-3]=65
	target=FileAccess.open(work_path,FileAccess.WRITE)
	target.store_buffer(unknown)
	target.close()
	ui._reload_forge()
	check(ui.map.encode()==returned and FileAccess.get_file_as_bytes(work_path)==unknown,"preserve unsupported edits externally")
	DirAccess.remove_absolute(work_path)
	ui.queue_free()
	for f in DirAccess.get_files_at(workspace):
		DirAccess.remove_absolute(workspace.path_join(f))
	DirAccess.remove_absolute(workspace)
	await process_frame
	print("lorewars ",checks," checks, ",failures," failed. Native RTSScenario = ",ClassDB.class_exists("RTSScenario"))
	quit(1 if failures else 0)
