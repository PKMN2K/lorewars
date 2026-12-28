# SPDX-License-Identifier: MIT
extends SceneTree
const Campaign := preload("res://standalone/campaign.gd")
const Exporter := preload("res://standalone/exporter.gd")
const Bundle := Exporter.Bundle
const Battle := preload("res://match.gd")
var checks := 0
var errors := 0
var path := ""
var temp := ""

func check(ok: bool,message: String) -> void:
	checks+=1
	if not ok:
		errors+=1
		push_error(message)

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	path=OS.get_cmdline_user_args()[0]
	temp=OS.get_user_data_dir().path_join("campaign-%d-%d"%[OS.get_process_id(),Time.get_ticks_usec()])
	DirAccess.make_dir_recursive_absolute(temp)
	var editor=load("res://studio.tscn").instantiate()
	root.add_child(editor)
	await process_frame
	var e := InputEventKey.new()
	e.pressed=true
	e.ctrl_pressed=true
	e.keycode=KEY_F11
	editor._unhandled_key_input(e)
	var d=editor.campaign_dialog
	await process_frame
	check(d.visible and d.entries.size()==1,"Ctrl F11")
	d.choose_file(false)
	d.files.hide()
	d.file_selected(path)
	check(d.entries.size()==3 and d.game_title.text=="Vesper Signal","open sample")
	d.edit_chapter()
	await process_frame
	check(d.chapter.visible and d.hero_boxes[1].button_pressed and d.selectors.switch.selected==1,"chapter fields")
	check(d.size.x<=1280 and d.size.y<=740 and d.chapter.size.x<=1280,"windows fit")
	d.briefing.text="Defend the crossing."
	d.apply_chapter()
	d.chapter.hide()
	d.move_map(1)
	check(d.routes[1].win==0 and d.routes[2].lose==0 and d.routes[1].alternate==2,"remap reorder")
	d.move_map(-1)
	var copy := temp.path_join("edited.lwcampaign")
	d.files.file_mode=FileDialog.FILE_MODE_SAVE_FILE
	d.file_selected(copy)
	d.files.file_mode=FileDialog.FILE_MODE_OPEN_FILE
	d.file_selected(copy)
	check(d.entries.size()==3 and d.routes[0].briefing=="Defend the crossing.","save and reopen")
	var extracted := temp.path_join("map.lorewars")
	d.write_map(extracted)
	check(Campaign.Model.read_project(extracted)==d.entries[0],"extract editable map")
	var before: Array=d.entries.duplicate(true)
	d.file_selected("res://project.godot")
	check(d.entries==before,"invalid open leaves draft intact")
	for change in [{"win":3},{"switch":2},{"heroes":[9999]},{"briefing":"a".repeat(361)},{"win":-1,"switch":0}]:
		var bad: Dictionary=d.settings().duplicate(true)
		bad.campaign[0].merge(change,true)
		check(Exporter.prepare(bad,d.entries).has("error"),"reject "+str(change).left(30))
	var loop: Array=d.routes.duplicate(true)
	loop[2].win=0
	check(Campaign.issue(loop,d.entries)!="","closed loop")
	d.play()
	await process_frame
	var g=d.preview
	check(g.save_path=="" and g.maps.is_item_disabled(1) and not g.teams.visible,"isolated preview and locked missions")
	g.select_map(1)
	check(g.selected==0,"cannot skip ahead")
	g.request_start()
	check(g.briefing.visible and "Mara" in g.briefing_text.get_parsed_text(),"dialogue")
	g.briefing.hide()
	g.start_match()
	g.game.leave()
	check(g.progress==Campaign.initial(),"exit early")
	g.start_match()
	var sim=g.game.sim
	sim.apply_level(0,sim.upgrades[65545],1)
	for i in 1080:
		sim.step()
	check(sim.winner==0,"first victory")
	var health: int=sim.actors[2].hp
	g.game.leave()
	check(g.selected==1 and g.maps.is_item_disabled(2),"normal route")
	var save := temp.path_join("save.json")
	check(Campaign.write_checked(save,g.progress,Campaign.MAX_SAVE),"save checkpoint")
	check(Campaign.load_progress(save,3)==g.progress,"read checkpoint")
	var bad_save: Dictionary=g.progress.duplicate(true)
	bad_save.unlocked["1"].heroes["1/Scout Mara"]=[-1,0,0]
	Campaign.write_checked(save,bad_save,Campaign.MAX_SAVE)
	check(Campaign.load_progress(save,3).is_empty(),"reject bad stats")
	g.start_match()
	g.game.restart()
	sim=g.game.sim
	check(sim.level(0,65545)==1 and sim.level(1,65545)==0 and sim.actors[2].hp==health,"restart restores hero and research")
	check(sim.type_for(0,65542).ground.damage==11 and sim.type_for(1,65542).ground.damage==8,"research applied once")
	for i in 1440: sim.step()
	check(sim.winner==0,"second victory")
	g.game.leave()
	check(g.selected==2,"final mission")
	g.start_match()
	sim=g.game.sim
	sim.selected=[2]
	sim.command(21+6*32,"move")
	for i in 400: sim.step()
	check(sim.winner==0,"escort victory")
	g.game.leave()
	check(g.progress.complete,"campaign finished")
	var checkpoint: Dictionary=g.progress.duplicate(true)
	g.select_map(0)
	g.start_match()
	g.game.sim.winner=1
	g.game.leave()
	check(g.progress==checkpoint,"replay does not overwrite")
	g.start_over()
	g.start_match()
	sim=g.game.sim
	sim.selected=[2]
	sim.command(14+15*32,"move")
	for i in 1080: sim.step()
	check(sim.winner==0 and sim.mission.switches.get(1)==1,"relay switch")
	g.game.leave()
	check(g.selected==2 and g.maps.is_item_disabled(1),"alternate route")
	g.start_match()
	sim=g.game.sim
	sim.remove_actor(sim.actors[2])
	sim.step()
	g.game.leave()
	check(g.selected==1 and not g.progress.complete,"defeat fallback")
	g.start_match()
	sim=g.game.sim
	sim.remove_actor(sim.actors[2])
	sim.step()
	g.game.leave()
	check(g.selected==1 and not g.progress.complete,"retry on defeat")
	g.exit_game()
	await process_frame
	check(d.visible and d.entries==before,"return to editor leaves maps intact")
	var prepared := Exporter.prepare(d.settings(),d.entries)
	var pack := temp.path_join("story.pck")
	check(Exporter.make_pack(pack,prepared)=="" and ProjectSettings.load_resource_pack(pack,false),"export campaign")
	var data := Bundle.manifest()
	check(data.format==2 and data.campaign==d.routes and Bundle.read_map(data,1)==before[1],"manifest and snapshots")
	d.remove_map()
	check(d.routes.size()==2 and d.routes[1].lose==0,"remove and relink")
	editor.queue_free()
	await process_frame
	for file in [copy,save,pack,extracted,temp]:
		DirAccess.remove_absolute(file)
	print("Campaign ",checks," checks, ",errors," failed. Native RTSScenario = ",ClassDB.class_exists("RTSScenario"))
	quit(int(errors>0))
