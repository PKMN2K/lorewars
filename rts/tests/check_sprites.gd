# SPDX-License-Identifier: MIT
extends SceneTree
const Sprites := preload("res://sprites.gd")
const Model := preload("res://model.gd")
const Catalog := preload("res://catalog.gd")
const Scenario := preload("res://scenario.gd")
const Example := preload("res://example.gd")
const Match := preload("res://match.gd")
var folder := OS.get_user_data_dir().path_join("sprites-"+str(Time.get_ticks_usec()))
var checks := 0
var errors := 0

func check(ok: bool,what: String) -> void:
	checks+=1
	if not ok:
		errors+=1
		push_error(what)

func _initialize() -> void:
	call_deferred("run")

func make_png(name: String,w: int,h: int,color: Color) -> String:
	var img := Image.create(w,h,false,Image.FORMAT_RGBA8)
	img.fill(color)
	img.set_pixel(0,0,Color.TRANSPARENT)
	var path := folder.path_join(name+".png")
	check(img.save_png(path)==OK,"create PNG")
	return path

func test_sheets(paths: PackedStringArray) -> void:
	var data := Sprites.read_files(paths)
	check(data.count==2 and data.cols==2 and data.rows==1,"PNG sequence packing")
	var img := Sprites.decode(Marshalls.base64_to_raw(data.png))
	check(img.get_size()==Vector2i(16,8) and img.get_pixel(0,0).a==0,"transparent margin")
	check(img.get_pixel(3,3)==Color.RED and img.get_pixel(11,3)==Color.BLUE,"natural order")
	var other := make_png("different",8,4,Color.GREEN)
	check(Sprites.read_files(PackedStringArray([paths[0],other])).has("error"),"reject mixed canvases")
	check(Sprites.read_files(PackedStringArray([folder.path_join("missing.png")])).has("error"),"invalid file")
	var c := Sprites.make_clip(0,"idle",1,4,8)
	c.directions=8
	c.count=4
	check(Sprites.grid_ok(c,Vector2i(64,128)),"direction blocks fit")
	check(Sprites.region(c,Vector2i(64,128),6,3)==Rect2(32,48,16,16),"facing cells wrap")
	check(Sprites.frame_at(c,2)==0 and Sprites.frame_at(c,3)==1 and Sprites.frame_at(c,12)==0,"tick clock")
	check(Sprites.direction(Vector2i.DOWN,8)==2 and Sprites.direction(Vector2i.UP,4)==3,"facing order")
	c.first=1
	check(not Sprites.grid_ok(c,Vector2i(64,128)),"range overrun")

func invalid(p: Dictionary) -> void:
	var book: Dictionary=p.sprites
	var wrong := p.duplicate(true)
	wrong.schema=3
	check(Model.validate(wrong).is_empty(),"old schema cannot silently lose art")
	for pair in [["object",2222],["object",true],["state","construct"],["sheet",2],["cols",0],["rows",3],["directions",2],["count",3],["fps",0],["scale",401],["first",-1],["y",65]]:
		wrong=p.duplicate(true)
		wrong.sprites.clips[0][pair[0]]=pair[1]
		check(Model.validate(wrong).is_empty(),"reject bad clip "+pair[0])
	for key in ["clips","sheets"]:
		wrong=p.duplicate(true)
		wrong.sprites[key].append(book[key][0])
		check(Model.validate(wrong).is_empty(),"reject repeated "+key)
	wrong=p.duplicate(true)
	var data := Marshalls.base64_to_raw(book.sheets[0].png)
	data[16]=1
	wrong.sprites.sheets[0].png=Marshalls.raw_to_base64(data)
	check(Model.validate(wrong).is_empty(),"reject oversized PNG header")
	wrong=p.duplicate(true)
	wrong.sprites.sheets[0].png="file:///image.png"
	check(Model.validate(wrong).is_empty(),"reject linked artwork")

func test_scenario(book: Dictionary) -> void:
	var m := Scenario.new()
	var data := Example.make()
	m.load_data(data,"Dry Run")
	var obj := Catalog.definition(Catalog.FIRST,0,true)
	m.objects.types.append(obj)
	m.objects.next_id+=1
	m.objects.units.append([obj.id,0,8,12])
	var library := book.duplicate(true)
	library.clips[0].object=obj.id
	Sprites.assign(m.objects,library)
	var doc := m.changes()
	var original := Scenario.new()
	original.load_data(data,"Dry Run")
	check(doc.version==6 and original.apply_changes(JSON.parse_string(JSON.stringify(doc))),"version 6 standalone art patch")
	check(original.encode()==data and not original.save_as(folder.path_join("raw.chk"),true),"protect raw CHK")
	var prior := original.current()
	doc.objects.sprites.clips[0].count=1024
	check(not original.apply_changes(doc) and original.current()==prior,"bad art patch is atomic")
	m.units.append([48,48,0,0])
	m.set_retail([[0,75,0,0,120,30,0,"Recon"]])
	check(original.apply_changes(m.changes()) and original.encode()==m.encode(),"native changes and art coexist")
	var patch := folder.path_join("sprite.lwpatch")
	check(m.save_as(patch,false),"write art patch")
	var player=load("res://player.tscn").instantiate()
	root.add_child(player)
	player.open_scenario(data,"Dry Run","")
	player._load_patch(patch)
	check(player.sim!=null and player.battlefield.sprites.get_clip(obj.id,"idle").count==2,"player loads custom overlay artwork")
	check(player.battlefield.sprites.get_clip(0,"idle").is_empty(),"no native ID collision")
	player.queue_free()

func run() -> void:
	DirAccess.make_dir_recursive_absolute(folder)
	var paths := PackedStringArray([make_png("frame10",8,8,Color.BLUE),make_png("frame2",8,8,Color.RED)])
	test_sheets(paths)
	var e=load("res://studio.tscn").instantiate()
	root.add_child(e)
	await process_frame
	var key := InputEventKey.new()
	key.pressed=true
	key.keycode=KEY_F8
	e._unhandled_key_input(key)
	var dlg=e.sprite_dialog
	await process_frame
	check(dlg.visible and dlg.size.x<=1280 and dlg.size.y<=760 and dlg.key_name()=="idle","F8 panel")
	dlg.import_files(paths)
	dlg.import_files(paths)
	check(dlg.draft.sheets.size()==1 and dlg.current.count==2,"sheet deduplication")
	dlg.step_frame(1)
	check(not dlg.playing and dlg.preview.frame==1,"scrub and pause")
	var click := InputEventMouseButton.new()
	click.position=Vector2(4,12)
	click.pressed=true
	click.button_index=MOUSE_BUTTON_LEFT
	dlg.scrub_strip(click)
	check(dlg.preview.frame==0,"click filmstrip")
	var saved := folder.path_join("copy.png")
	dlg.save_png(saved)
	var png := FileAccess.get_file_as_bytes(saved)
	check(png==Marshalls.base64_to_raw(dlg.draft.sheets[0].png),"export whole sheet")
	dlg.state.select(1)
	dlg.pick_state(1)
	dlg.sheet.select(1)
	dlg.bind_sheet(1)
	check(dlg.current.state=="move" and dlg.current.count==2 and dlg.draft.clips.size()==2,"reuse sheet grid")
	dlg.replace_id=1
	dlg.import_files(PackedStringArray([make_png("bad-grid",9,8,Color.YELLOW)]))
	check(dlg.draft.sheets[0].png==Marshalls.raw_to_base64(png),"incompatible replacement is atomic")
	dlg.replace_id=1
	dlg.import_files(PackedStringArray([make_png("good-grid",16,8,Color.GREEN)]))
	check(dlg.draft.sheets[0].png!=Marshalls.raw_to_base64(png) and dlg.current.count==2 and dlg.draft.clips[0].sheet==1,"update shared sheet in place")
	dlg.save_png(saved)
	check(FileAccess.get_file_as_bytes(saved)==png,"never overwrite exported artwork")
	dlg.controls.rows.value=3
	dlg.commit()
	check(dlg.visible and e.project.schema==3,"invalid grid stays open")
	dlg.hide()
	check(e.undo.is_empty() and not e.project.has("sprites"),"cancel discards artwork")
	e.edit_sprites()
	dlg.import_files(paths)
	dlg.controls.fps.value=12
	dlg.controls.x.value=-2
	dlg.commit()
	check(e.project.schema==4 and e.project.sprites.clips[0].fps==12 and e.undo.size()==1,"transactional apply")
	check(e.sprite_bank.get_clip(1,"idle").x==-2,"map bank")
	e.history(false)
	check(e.project.schema==3 and e.sprite_bank.bindings.is_empty(),"undo import")
	e.history(true)
	check(e.sprite_bank.textures.size()==1,"redo import")
	invalid(e.project)
	test_scenario(e.project.sprites)
	var file := folder.path_join("portable.lorewars")
	check(Model.write_project(file,e.project),"save portable art")
	for path in paths:
		DirAccess.remove_absolute(path)
	check(Model.read_project(file)==e.project,"project survives deleted source PNGs")
	e.edit_objects()
	var obj=e.object_dialog
	obj.duplicate_object()
	var copy_id: int=obj.selected.id
	check(not Sprites.clip(obj.draft.sprites,copy_id,"idle").is_empty(),"duplicate references sheet")
	obj.edit_artwork()
	var sub=obj.art_dialog
	sub.controls.fps.value=4
	sub.commit()
	check(Sprites.clip(obj.draft.sprites,copy_id,"idle").fps==4 and Sprites.clip(obj.draft.sprites,1,"idle").fps==12,"independent clips")
	obj.remove_object()
	check(Sprites.clip(obj.draft.sprites,copy_id,"idle").is_empty(),"remove cleans up clips")
	obj.hide()
	check(e.project==Model.read_project(file),"cancel F6 draft")
	e.edit_sprites()
	dlg.target.select(dlg.target.item_count-1)
	dlg.pick_target(dlg.target.selected)
	dlg.sheet.select(1)
	dlg.bind_sheet(1)
	dlg.remove_sheet()
	check(dlg.draft.sheets.size()==1,"cannot delete a linked sheet")
	dlg.target.select(dlg.target.get_item_index(1))
	dlg.pick_target(dlg.target.selected)
	dlg.sheet.select(0)
	dlg.bind_sheet(0)
	dlg.target.select(dlg.target.item_count-1)
	dlg.pick_target(dlg.target.selected)
	dlg.sheet.select(1)
	dlg.bind_sheet(1)
	dlg.remove_sheet()
	dlg.commit()
	check(e.project==Model.fresh(),"removing final sheet restores legacy schema")
	for name in DirAccess.get_files_at(folder):
		DirAccess.remove_absolute(folder.path_join(name))
	DirAccess.remove_absolute(folder)
	e.queue_free()
	await process_frame
	print("Sprites ",checks," checks, ",errors," failed. Native RTSScenario = ",ClassDB.class_exists("RTSScenario"))
	quit(1 if errors else 0)
