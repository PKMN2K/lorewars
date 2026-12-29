# SPDX-License-Identifier: MIT
# Pass the Highwater and Stormwatch projects after --.
extends SceneTree

const Exporter := preload("res://standalone/exporter.gd")
const Bundle := preload("res://standalone/bundle.gd")
const Model := preload("res://model.gd")
const Routes := preload("res://runtime/campaign_runtime.gd")
var checks := 0
var errors := 0

func check(ok: bool,message: String) -> void:
	checks+=1
	if not ok:
		errors+=1
		push_error(message)

func _initialize() -> void:
	call_deferred("run")

func invalid(settings: Dictionary,maps: Array) -> bool:
	return Exporter.prepare(settings,maps).has("error")

func validation() -> void:
	var sources := {"SC":"source-01.zip.001","BW":"local.ISO"}
	check(Exporter.Bridge.default_source({})=="","No automatic download without local sources")
	check(Exporter.Bridge.default_source(sources)=="local.ISO","Prefer an unlocked disc")
	sources.SC="local2.iso"
	check(Exporter.Bridge.default_source(sources)=="local2.iso","Base game first for a complete pair")
	var rows := [{"entry":"SC-M0001","name":"Terran01"},{"entry":"BW-C0192","name":"Terran01"},
		{"entry":"SC-C0194","name":"Changed title"},{"entry":"SC-C0409","name":"Training"},{"entry":"BW-C0030","name":"Opening"}]
	check(Routes.first_mission(rows,"SC")==3 and Routes.first_mission(rows,"BW")==4,"First campaigns in each edition")
	check(Routes.first_mission(rows.slice(0,3),"SC")==2,"Missing tutorial falls back to Wasteland")
	check(Routes.scenario_index(rows,3,"Terran01.scm")==2,"Same edition even with renamed maps")
	check(Routes.scenario_index(rows,4,"Terran01.scx")==1,"Keep expansion routes separate")
	check(Routes.scenario_index(rows,0,"Terran01.scm")==-1,"No multiplayer campaign route")
	check(Routes.scenario_index(rows,3,"../Terran01.scm")==-1,"Reject paths")
	check(Routes.scenario_index(rows,2,"Terran01.scm")==-1,"No self target")
	rows.append({"entry":"SC-C0194","name":"Other version"})
	check(Routes.scenario_index(rows,3,"Terran01.scm")==-1,"Do not guess between duplicate missions")
	check(Routes.scenario_index([{"id":"BW-C0260"},{"id":"BW-C0301"}],0,"terran05b.scx")==1,"Disc picker alternate route")
	var settings := Bundle.settings("River / Watch")
	var small := Model.fresh(false)
	check(not invalid(settings,[small]),"minimal project")
	check(invalid(settings,[]),"empty selection")
	var many := []
	for i in 17:
		var one := small.duplicate(true)
		one.name=str(i)
		many.append(one)
	check(invalid(settings,many) and not invalid(settings,many.slice(0,16)),"map count")
	check(invalid(Bundle.settings("  "),[small]),"blank game title")
	check(invalid(Bundle.settings("A".repeat(49)),[small]),"long title")
	check(invalid(Bundle.settings("broken\nname"),[small]),"control characters")
	check(invalid(settings.merged({"theme":3},true),[small]),"invalid theme")
	check(invalid(settings.merged({"allow_races":"yes"},true),[small]),"invalid race option")
	check(invalid(settings,[{}]),"invalid map")
	check(invalid(settings,[small,small.merged({"name":" new SECTOR "},true)]),"duplicate title")
	check(invalid(settings,[small.merged({"name":"  "},true)]),"blank map name")
	check(invalid(settings,[small.merged({"name":"one\ntwo"},true)]),"multiline map name")
	var dirty := small.duplicate(true)
	dirty.source=Model.SOURCE_US
	dirty.private_path="/local/test"
	var clean := Exporter.prepare(settings.merged({"private_path":"test"}),[dirty])
	var restored: Dictionary=JSON.parse_string(clean.data[0].get_string_from_utf8())
	check(not clean.info.has("private_path") and not restored.has("private_path") and restored.source=="" and Model.validate(restored)==Model.validate(small),"strip source and unrelated data")
	check(dirty.source==Model.SOURCE_US and dirty.has("private_path"),"immutable input")
	dirty.units.pop_back()
	check(invalid(settings,[dirty]),"missing red outpost")
	dirty=small.duplicate(true)
	dirty.units.pop_front()
	check(invalid(settings,[dirty]),"missing blue outpost")
	check(Exporter.filename("../a:b / C",0)=="a-b-C.exe","portable filename")
	check(Exporter.filename("con",1)=="con-Game","reserved name")
	check(Exporter.filename("Lpt9",0)=="Lpt9-Game.exe","reserved port")
	check(Exporter.filename("...",0)=="Game.exe","empty filename fallback")
	check(Exporter.filename("海岸",1)=="Game","Unicode title fallback")
	check(Exporter.from_args(["--export-game"]).has("error"),"incomplete arguments")
	check(Exporter.build("relative",0,"",settings,[small]).has("error"),"reject relative folder")
	check(not Exporter.template_error("res://model.gd",0).is_empty(),"reject a non-player file")

func menu_flow(dir: String,projects: Array) -> void:
	var s := Bundle.settings("The \"Crossing\"")
	s.tagline="Find the way across."
	s.creator="Test"
	s.theme=2
	var data := Exporter.prepare(s,projects)
	check(data.info.maps.size()==2 and data.data.size()==2,"map records")
	var pack := dir.path_join("menu.pck")
	check(Exporter.make_pack(pack,data)=="","pack the menu")
	check(ProjectSettings.load_resource_pack(pack,false),"mount game data")
	var info := Bundle.manifest()
	check(info.title==s.title and info.creator==s.creator and info.tagline==s.tagline,"menu settings")
	check(Bundle.read_map(info,0)==projects[0] and Bundle.read_map(info,1)==projects[1],"all project fields survive")
	check(Bundle.read_map(info,-1).is_empty() and Bundle.read_map(info,2).is_empty(),"map bounds")
	for field in ["name","sha256","bytes"]:
		var changed := info.duplicate(true)
		changed.maps[0][field]=1 if field=="bytes" else "invalid"
		check(Bundle.read_map(changed,0).is_empty(),"check record "+field)
	var menu=load("res://standalone/game.tscn").instantiate()
	root.add_child(menu)
	await process_frame
	check(menu.accent==Bundle.PALETTE[2] and menu.maps.item_count==2 and menu.teams.visible,"initial map and theme")
	check(menu.sprites.textures.size()==4,"menu artwork")
	menu.show_teams()
	check(menu.lineup.visible and menu.picker.choices==projects[0].assignments,"saved line-up")
	menu.picker.choose(2,0)
	menu.picker.choose(1,1)
	menu.lineup.confirmed.emit()
	menu.lineup.hide()
	menu.start.pressed.emit()
	check(menu.game!=null and not menu.menu.visible and menu.game.game_title==s.title,"start from menu")
	check(menu.game.sim.races[0]==projects[0].assignments[1] and menu.project.assignments==projects[0].assignments,"line-up overrides are transient")
	menu.game.restart()
	check(menu.game.sim.races[0]==projects[0].assignments[1],"restart selections")
	menu.game.leave()
	await process_frame
	check(menu.game==null and menu.menu.visible,"back to menu")
	menu.maps.item_selected.emit(1)
	check(not menu.teams.visible and menu.picks.is_empty() and menu.project.name=="Stormwatch","switch maps")
	menu.maps.item_activated.emit(1)
	check(menu.game.sim.abilities.size()==4 and menu.game.sprites.textures.size()==4,"spells and artwork")
	menu.game.leave()
	await process_frame
	menu.data.allow_races=false
	menu.select_map(0)
	check(not menu.teams.visible and menu.picks==projects[0].assignments,"fixed line-up")
	menu.queue_free()
	await process_frame
	DirAccess.remove_absolute(pack)

func run() -> void:
	validation()
	var args := OS.get_cmdline_user_args()
	var editor=load("res://studio.tscn").instantiate()
	root.add_child(editor)
	await process_frame
	editor.load_file(args[0])
	editor.project.name="Unsaved island"
	editor.dirty=true
	var e := InputEventKey.new()
	e.keycode=KEY_F11
	e.pressed=true
	editor._unhandled_key_input(e)
	var w=editor.export_dialog
	await process_frame
	check(w.visible and w.game_title.text=="Unsaved island","F11 includes unsaved draft")
	check(w.size.x<=1280 and w.size.y<=720 and w.maps.size.y>=95,"export window fits the studio")
	w.add_files([args[1],args[0]+".chk"])
	check(w.entries.size()==1,"failed multiselect is atomic")
	w.add_files([args[1]])
	check(w.entries.size()==2 and w.current==1 and w.down.disabled,"add second project")
	w.move_map(-1)
	check(w.entries[0].name=="Stormwatch" and w.up.disabled,"move up")
	w.move_map(1)
	w.remove_map()
	check(w.entries.size()==1 and w.remove.disabled and w.entries[0].name=="Unsaved island","move down and remove")
	w.map_name.text="Highwater"
	w.map_name.text_changed.emit("Highwater")
	w.add_files([args[1]])
	check(w.entries[0].name=="Highwater" and editor.project.name=="Unsaved island" and editor.dirty,"rename only the exported copy")
	w.choose_target(0)
	check(w.output.text.ends_with("Unsaved-island.exe"),"Windows preview")
	w.choose_target(1)
	check(w.output.text.ends_with("Unsaved-island"),"Linux preview")
	var dir := OS.get_user_data_dir().path_join("export-%d-%d"%[OS.get_process_id(),Time.get_ticks_usec()])
	check(DirAccess.make_dir_absolute(dir)==OK,"output directory")
	w.folder.text=dir
	w.game_title.text=" "
	w.build_game()
	check(w.visible and not w.status.text.is_empty() and DirAccess.get_files_at(dir).is_empty(),"invalid draft stays open")
	w.game_title.text="Test River"
	w.quick.button_pressed=true
	w.races.button_pressed=false
	var projects: Array=w.entries.duplicate(true)
	var native := ClassDB.class_exists("RTSScenario")
	if native and OS.get_name()=="Linux" and not OS.has_feature("editor"):
		var exe := dir.path_join("Test-River")
		check(Exporter.template_error(w.template.text,1)=="" and Exporter.template_error(w.template.text,0)!="","platform-specific template")
		w.confirmed.emit()
		check(not w.visible and FileAccess.file_exists(exe),"installed editor writes the executable")
		check(DirAccess.get_files_at(dir).size()==1 and DirAccess.get_directories_at(dir).is_empty(),"single file with no staging data")
		if FileAccess.file_exists(exe):
			var output := []
			var rc := OS.execute(exe,["--headless","--","--verify-game"],output,true)
			var log := "".join(output)
			check(rc==0 and "ERROR:" not in log and "Verified standalone game" in log and "Highwater" in log and "Stormwatch" in log and log.count('"ticks":96')==2,"independent game launch")
			check(OS.execute(exe,["--headless","--quit-after","5"],output,true)==0 and "ERROR:" not in "".join(output),"quick start")
			var sha := FileAccess.get_sha256(exe)
			w.build_game()
			check("Already exists" in w.status.text and FileAccess.get_sha256(exe)==sha,"refuse overwrite")
			DirAccess.remove_absolute(exe)
	check(editor.dirty and editor.project.name=="Unsaved island","draft retained")
	w.hide()
	editor.queue_free()
	await process_frame
	await menu_flow(dir,projects)
	DirAccess.remove_absolute(dir)
	print("Game export ",checks," checks, ",errors," failed. Native RTSScenario = ",native)
	quit(1 if errors else 0)
