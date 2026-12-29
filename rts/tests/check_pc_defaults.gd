# SPDX-License-Identifier: MIT
# Run in the isolated release-template folder via run_native.py --pc-defaults.
extends SceneTree

const Export := preload("res://standalone/exporter.gd")
const PC := Export.PC
var checks := 0
var failures := 0

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool,label: String) -> void:
	checks+=1
	if not ok:
		failures+=1
		push_error(label)

func selection(scene) -> String:
	var indices: PackedInt32Array=scene.catalog_list.get_selected_items()
	return "" if indices.is_empty() else scene.available_maps[indices[0]].id

func skip_movie(field) -> void:
	if field.movie!=null:
		var event := InputEventKey.new()
		event.pressed=true
		event.keycode=KEY_ESCAPE
		field.movie._input(event)

func check_launch(player) -> Array:
	while player.scanning:
		await process_frame
	check(player.picker.visible and selection(player)=="SC-C0409","Fresh player opens Boot Camp")
	check(player.menu_music.track=="SC-title","Title music on fresh launch")
	if failures:
		return []
	player.picker.hide()
	player._open_member()
	while player.scanning:
		await process_frame
	check(player.sim!=null and player.battlefield.movie!=null,"Boot Camp opening")
	if player.sim==null:
		return []
	skip_movie(player.battlefield)
	await process_frame
	var field=player.battlefield
	check(field.tutorial_action.is_valid() and field.intro.active,"Tutorial skip in disc player")
	check(field.music.track=="SC-trdyroom" and field.sim.tick==0,"Original briefing before play")
	if not field.tutorial_action.is_valid():
		return []
	var first := PC.capture(player.map,player.art,player.race)
	# Playback was verified above. Avoid retaining two copies of the opening
	# and soundtrack while the disc reader loads the next mission.
	first.erase("music")
	first.erase("films")
	print("Verified Boot Camp")
	first.name="My training"
	field.tutorial_action.call()
	while player.scanning:
		await process_frame
	check(player.map.member=="SC-C0194" and player.sim!=null,"Skip loads Wasteland")
	if player.sim==null:
		return []
	field=player.battlefield
	check(field.movie==null and field.intro.active and field.sim.tick==0,"No repeated opening")
	check(field.sim.combat!=null and field.sim.campaign_runtime.scripted,"Native gameplay enabled")
	check(field.sim.motion!=null and field.sim.types[37].has("strides"),"disc player includes walking data")
	check(not player.map.audio_streams.is_empty() and not player.map.portraits.speakers.is_empty(),"Dialogue and portraits")
	var second := PC.capture(player.map,player.art,2)
	second.erase("films")
	second.erase("music")
	print("Verified Wasteland")
	second.name="My first mission"
	field.sim.campaign_runtime.next_scenario="terran02.scm"
	field.sim.winner=field.sim.player
	field.leave()
	check(player.picker.visible and selection(player)=="SC-C0203","Winning selects next mission")
	player.picker.hide()
	player._lock()
	return [first,second]

func check_game(docs: Array) -> void:
	var settings := Export.Bundle.settings("Defaults")
	var payload := Export.prepare(settings,docs)
	check(not payload.has("error"),str(payload.get("error","Build game")))
	if payload.has("error"):
		return
	var game=load("res://standalone/game.tscn").instantiate()
	game.data=payload.info
	game.preview_maps=payload.projects
	payload={}
	root.add_child(game)
	await process_frame
	check(game.selected==0 and game.project.name==docs[0].name,"F11 preserves authored order")
	game.request_start()
	await process_frame
	skip_movie(game.game)
	check(game.game.tutorial_action.is_valid(),"F11 tutorial enabled after rename")
	check(game.game.sim.motion!=null and game.game.sim.types[37].has("strides"),"F11 motion is on by default")
	if game.game.tutorial_action.is_valid():
		game.game.tutorial_action.call()
		await process_frame
		print("Verified export skip")
	check(game.selected==1 and game.game.movie==null and game.game.intro.active,"F11 jumps directly to briefing")
	check(game.pc_race==2 and game.game.music_side==1,"Saved open slot choice and fixed campaign side")
	game.game.leave()
	await process_frame
	game.select_map(0)
	await process_frame
	game.start_match()
	game.game.sim.campaign_runtime.next_scenario="terran01.scm"
	game.game.sim.winner=(game.game.sim.player+1)%8
	game.game.leave()
	await process_frame
	check(game.selected==0,"No handoff on defeat")
	game.start_match()
	game.game.sim.campaign_runtime.next_scenario="terran01.scm"
	game.game.sim.winner=game.game.sim.player
	game.game.leave()
	await process_frame
	check(game.selected==1,"Renamed F11 maps follow the original victory route")
	print("Verified F11 routing")
	game.queue_free()
	await process_frame
	var chapter := Export.Bundle.Campaign.chapter()
	chapter.win=1
	settings.campaign=[chapter,Export.Bundle.Campaign.chapter()]
	var campaign := Export.prepare(settings,docs)
	check(not campaign.has("error"),str(campaign.get("error","Build campaign")))
	if campaign.has("error"):
		return
	check(not campaign.info.maps[0].has("entry"),"Keep the existing checkpoint key for authored campaigns")
	game=load("res://standalone/game.tscn").instantiate()
	game.data=campaign.info
	game.preview_maps=campaign.projects
	campaign={}
	root.add_child(game)
	await process_frame
	game.request_start()
	check(game.game!=null and not game.briefing.visible,"Skip empty wrapper around original briefing")
	if game.game!=null:
		check(not game.game.tutorial_action.is_valid(),"No shortcut around authored chapter locks")
		game.game.leave()
	game.data.campaign[0].briefing="Custom introduction"
	game.request_start()
	check(game.briefing.visible and game.game==null,"Keep the author's briefing")
	game.queue_free()
	await process_frame

func check_strides(doc: Dictionary) -> void:
	var earlier := doc.duplicate(true)
	var bank: Dictionary=earlier.art.animations
	var marine: Dictionary=bank.images[str(int(bank.pictures[0]))].clips.move
	var ling: Dictionary=bank.images[str(int(bank.pictures[37]))].clips.move
	marine.erase("stride")
	ling.erase("stride")
	# Leave a deliberately edited pose intact even with a matching disc.
	ling.keys[0][2]=12
	var prepared := Export.prepare(Export.Bundle.settings("Walk"),[earlier],true,Export.Bridge.pc_sources())
	check(not prepared.has("error"),str(prepared.get("error","Motion upgrade")))
	if not prepared.has("error"):
		var images: Dictionary=prepared.projects[0].art.animations.images
		check(images[str(int(bank.pictures[0]))].clips.move.get("stride",[]).size()==marine.keys.size(),"restore matching strides")
		check(images[str(int(bank.pictures[37]))].clips.move==ling,"respect edited poses")
	check(not marine.has("stride") and not ling.has("stride"),"motion upgrade leaves authoring data alone")

func check_legacy(doc: Dictionary) -> void:
	doc.art=doc.art.duplicate()
	doc.art.erase("animations")
	for key in ["music","films","portraits","audio"]:
		doc.erase(key)
	var plain := Export.prepare(Export.Bundle.settings("Save"),[doc],false)
	check(not plain.has("error") and not plain.projects[0].art.has("animations"),"Save keeps legacy project unchanged")
	plain={}
	var prepared := Export.prepare(Export.Bundle.settings("Play"),[doc],true,Export.Bridge.pc_sources())
	check(not prepared.has("error"),str(prepared.get("error","Legacy export")))
	if not prepared.has("error"):
		var copy: Dictionary=prepared.projects[0]
		check(copy.art.has("animations") and copy.has("audio") and copy.has("portraits"),"Restore missing gameplay and mission assets")
		check(copy.has("music") and copy.has("films"),"Restore music and opening")
		check(copy.name==doc.name and copy.patch==doc.patch and copy.race==doc.race,"Keep authored map data")
	check(not doc.has("music") and not doc.art.has("animations"),"Never mutate the input")

func run() -> void:
	var editor=load("res://studio.tscn").instantiate()
	root.add_child(editor)
	await process_frame
	check(not editor.scanning and not editor.picker.visible,"Editor waits for an explicit choice")
	editor.queue_free()
	await process_frame
	var player=load("res://player.tscn").instantiate()
	root.add_child(player)
	var docs: Array=await check_launch(player)
	player.queue_free()
	await process_frame
	if docs.size()==2:
		await check_game(docs)
		var old: Dictionary=docs[1].duplicate()
		docs.clear()
		await process_frame
		print("Verifying legacy import")
		check_strides(old)
		check_legacy(old)
	print("PC defaults ",checks," checks, ",failures," failed. Native RTSScenario = ",ClassDB.class_exists("RTSScenario"))
	quit(int(failures>0))
