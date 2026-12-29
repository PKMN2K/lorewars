# SPDX-License-Identifier: MIT
# Test one edition per process. Keep the companion ISO beside it for shared media.
extends SceneTree

const PC := preload("res://standalone/pc_map.gd")
const Export := preload("res://standalone/exporter.gd")
const Campaign := Export.Bundle.Campaign
var checks := 0
var failures := 0

func _initialize() -> void:
	call_deferred("run")

func check(value: bool,label: String) -> void:
	checks+=1
	if not value:
		failures+=1
		push_error(label)

func key(node,code: Key,ctrl:=false) -> void:
	var event := InputEventKey.new()
	event.pressed=true
	event.keycode=code
	event.ctrl_pressed=ctrl
	node._input(event)

func playing(player,id: String) -> void:
	check(player.track==id and player.playing,"Playing "+id+" instead of "+player.track)
	if player.track!=id or player.stream==null:
		return
	var audio: AudioStreamWAV=player.stream
	check(audio.stereo and audio.mix_rate==22050 and audio.format==AudioStreamWAV.FORMAT_16_BITS,"PCM format")
	check(PC.Music.fits(id,audio.data),"Exact recording "+id)
	check((audio.loop_mode==AudioStreamWAV.LOOP_FORWARD)==(player.phase in ["menu","briefing"] and id!="BW-radiofreezerg"),"Loop policy "+id)

func listen(player) -> void:
	# Exercise the actual mixer and end-of-stream notification with the
	# headless audio driver. Give the mixer time to apply both seeks.
	var capture := AudioEffectCapture.new()
	capture.buffer_length=1.0
	var slot := AudioServer.get_bus_effect_count(0)
	AudioServer.add_bus_effect(0,capture)
	player.seek(58.0)
	await Engine.get_main_loop().create_timer(0.25).timeout
	capture.clear_buffer()
	await Engine.get_main_loop().create_timer(0.4).timeout
	var stereo := false
	var peak := 0.0
	for frame in capture.get_buffer(capture.get_frames_available()):
		peak=maxf(peak,absf(frame.x))
		stereo=stereo or frame.x!=frame.y
	AudioServer.remove_bus_effect(0,slot)
	check(peak>0.001 and stereo and player.get_playback_position()>58.0,"Non-silent stereo output")
	player.seek(player.stream.get_length()-0.2)
	for attempt in 40:
		await Engine.get_main_loop().create_timer(0.05).timeout
		if player.track=="SC-terran2":
			break
	playing(player,"SC-terran2")

func portable(doc: Dictionary) -> void:
	var path := OS.get_user_data_dir().path_join("music-"+str(Time.get_ticks_usec()))
	check(PC.write(path+".lwpc",doc),"Save PC music")
	print("Wrote portable map")
	var reopened := PC.read(path+".lwpc")
	check(not reopened.is_empty() and reopened.map.music==doc.music and reopened.map.films==doc.films,"Movie and music round trip")
	reopened={}
	DirAccess.remove_absolute(path+".lwpc")
	print("Reopened portable map")
	var second := doc.duplicate()
	second.name="Second map"
	var settings := Export.Bundle.settings("Music")
	var prepared := Export.prepare(settings,[doc,second],false)
	check(prepared.get("music")==doc.music and not prepared.has("error"),"Share recordings in export")
	if prepared.has("data"):
		check(not JSON.parse_string(prepared.data[0].get_string_from_utf8()).has("music"),"Do not inline PCM")
	prepared={}
	var data := {"game_version":1,"settings":settings,"projects":[doc,second]}
	check(Campaign.write_checked(path+".lwgame",data,Campaign.MAX_FILE),"Write multi-map game")
	var saved := Campaign.read(path+".lwgame",Campaign.MAX_FILE)
	check(not saved.is_empty() and saved.projects[0].music==doc.music and saved.projects[1].music==doc.music,"Read shared tracks")
	saved={}
	var f := FileAccess.open(path+".lwgame",FileAccess.READ_WRITE)
	var bytes := 0
	for raw in doc.music.values():
		bytes+=raw.size()
	check(f!=null and f.get_length()<2*bytes,"Only one copy of shared tracks")
	if f:
		f.seek(4096)
		var v := f.get_8()
		f.seek(4096)
		f.store_8(v^1)
		f.close()
		check(Campaign.read(path+".lwgame",Campaign.MAX_FILE).is_empty(),"Reject changed PCM")
	DirAccess.remove_absolute(path+".lwgame")

func run() -> void:
	var args := OS.get_cmdline_user_args()
	var path := args[0]
	var edition := args[1]
	var player := args[2]=="player"
	var scene=load("res://player.tscn" if player else "res://studio.tscn").instantiate()
	root.add_child(scene)
	await process_frame
	# The player opens a supplied disc automatically. The editor waits for a selection.
	if not scene.scanning and scene.catalog_rom!=path:
		scene.start_scan(path,"")
	while scene.scanning:
		await process_frame
	playing(scene.menu_music,edition+"-title")
	if player:
		var selection: PackedInt32Array=scene.catalog_list.get_selected_items()
		var first := "SC-C0409" if edition=="SC" else "BW-C0030"
		check(selection.size()==1 and scene.available_maps[selection[0]].id==first,"Default opening mission for "+edition)
	check(scene.menu_music.stream!=null and scene.menu_music.stream.loop_end*4==PC.Music.index()[edition+"-title"].bytes,"Loop full title")
	scene.picker.hide()
	var ids := ["SC-C0203","SC-C0431"] if edition=="SC" else ["BW-C0030","BW-C0503"]
	for id in ids:
		print("Importing ",id)
		scene.start_scan(path,id)
		while scene.scanning:
			await process_frame
		check(scene.map!=null and scene.map.member==id,"Read "+id+" "+scene.notice)
		if scene.map==null or scene.map.member!=id:
			break
		print("Imported ",id)
		var snapshot := {}
		if not player:
			playing(scene.menu_music,edition+"-title")
			if id=="SC-C0203":
				snapshot=PC.capture(scene.map,scene.art,scene.race)
			scene.toggle_test()
		var field=scene.battlefield
		field.set_process(false)
		check(not scene.menu_music.playing,"Menu stopped")
		if id=="BW-C0030":
			check(field.movie!=null and not field.music.playing,"Exclusive opening audio")
			if field.movie!=null:
				key(field.movie,KEY_ESCAPE)
				await process_frame
		var race: String={"SC-C0203":"terran","BW-C0030":"protoss"}.get(id,"zerg")
		var prefix := edition+"-"+race
		var ready := ("BW" if id=="SC-C0431" else edition)+"-"+race[0]+"rdyroom"
		check(field.intro.active and field.sim.tick==0,"Briefing before simulation")
		playing(field.music,ready)
		key(field,KEY_SPACE)
		field._process(0.05)
		check(field.music.stream_paused,"Pause ready room")
		key(field,KEY_R)
		playing(field.music,ready)
		key(field,KEY_ENTER)
		playing(field.music,prefix+"1")
		check(field.music.playlist.size()==3,"Three songs for "+id)
		key(field,KEY_SPACE)
		field._process(0.05)
		check(field.music.stream_paused,"Pause battle music")
		key(field,KEY_SPACE)
		field._process(0.0)
		check(not field.music.stream_paused,"Resume battle music")
		key(field.music,KEY_M,true)
		check(field.music.volume_db<-70,"Mute")
		key(field.music,KEY_M,true)
		check(field.music.volume_db>-30,"Unmute")
		field.music.mix(false,true,0.3)
		check(field.music.volume_db<-15,"Duck for speech")
		field.music.mix(false,false,1.0)
		check(field.music.volume_db>-13,"Recover backing level")
		if id=="BW-C0503":
			key(field.music,KEY_J,true)
			playing(field.music,"BW-radiofreezerg")
		for n in [2,3,1]:
			var base := "BW-zerg" if id=="SC-C0431" and n>1 else prefix
			# Let the audio server retire the previous stream between transitions.
			await process_frame
			field.music.finished.emit()
			playing(field.music,base+str(n))
		if id=="SC-C0203":
			await listen(field.music)
		field.sim.winner=(field.sim.player+1)%8
		field._process(0.05)
		playing(field.music,edition+"-"+race[0]+"defeat")
		field.music.finished.emit()
		check(not field.music.playing,"Result does not repeat")
		field.restart()
		key(field,KEY_ENTER)
		field.sim.winner=field.sim.player
		field._process(0.05)
		if id=="SC-C0203":
			check(field.movie!=null and not field.music.playing,"Exclusive victory movie")
			if field.movie!=null:
				key(field.movie,KEY_ESCAPE)
		playing(field.music,("BW" if id=="SC-C0431" else edition)+"-"+race[0]+"vict")
		field.leave()
		check(not field.music.playing,"Field stopped on exit")
		playing(scene.menu_music,edition+"-title")
		await process_frame
		scene._lock()
		check(not scene.menu_music.playing and scene.catalog_music.is_empty(),"Lock releases music")
		await process_frame
		if not snapshot.is_empty():
			# Verify the portable document independently of the open map,
			# unlocked sources, rendered textures and playing channels.
			portable(snapshot)
			print("Saved and reopened music")
		print("Music flow ",id," checks ",checks," failures ",failures)
	scene.queue_free()
	await process_frame
	print("Native RTSScenario = ",ClassDB.class_exists("RTSScenario"),"  Music ",edition," ",args[2]," checks ",checks," failed ",failures)
	quit(1 if failures else 0)
