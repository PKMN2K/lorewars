# SPDX-License-Identifier: MIT
# Optional integration test with sibling PC discs. Use the actual reader,
# editor or player, isolated CHK victory/defeat actions and a portable project.
extends SceneTree
const PC := preload("res://standalone/pc_map.gd")
const Exporter := preload("res://standalone/exporter.gd")
const Bundle := Exporter.Bundle
var checks := 0
var failures := 0

func _initialize() -> void:
	call_deferred("run")

func check(value: bool,label: String) -> void:
	checks+=1
	if not value:
		failures+=1
		push_error(label)

func key(target,code: Key) -> void:
	var e := InputEventKey.new()
	e.pressed=true
	e.keycode=code
	target._input(e)

func playback(movie,name: String) -> void:
	check(movie!=null and movie.clip==name,name+" started")
	if movie==null:
		return
	movie.set_process(false)
	check(movie.audio.playing and movie.samples==23520 and movie.picture.get_height()==308,"first stereo packet")
	var first: int=movie.frame
	movie.advance_to(0.2)
	check(movie.frame>first and movie.samples>23520,"frame and sound advance")
	key(movie,KEY_SPACE)
	var frozen: int=movie.frame
	movie.advance_to(0.4)
	check(movie.paused and movie.audio.stream_paused and frozen==movie.frame,"pause")
	key(movie,KEY_SPACE)
	check(not movie.paused and not movie.audio.stream_paused,"resume")
	key(movie,KEY_R)
	check(movie.frame==0 and movie.samples==23520 and movie.elapsed==0,"rewind")
	if name.begins_with("pre"):
		check(movie.picture.get_width()==640,"title card width")
		key(movie,KEY_RIGHT)
		check(movie.clip==movie.route.clips[1] and movie.picture.get_width()==320,"title to widescreen film")
	key(movie,KEY_ESCAPE)
	check(movie.closed and not movie.audio.playing and movie.state.is_empty(),"stop and release")

func outcome(field,op: int) -> void:
	var sections: Dictionary=field.scenario.game_sections
	var original: PackedByteArray=sections.opening_records
	var rec := PackedByteArray()
	rec.resize(2400)
	rec[15]=22 # Always
	rec[346]=op # Victory or Defeat
	rec[2372+field.sim.player]=1
	sections.opening_records=rec
	field.restart()
	sections.opening_records=original
	key(field,KEY_ENTER)
	field._process(0.1)
	check(field.sim.winner>=0 and (field.sim.winner==field.sim.player)==(op==1),"triggered outcome")

func portable(scene,folder: String) -> void:
	var doc := PC.capture(scene.map,scene.art,scene.race)
	doc.erase("music") # Exercise the pre-soundtrack LWM1 envelope by itself.
	var path := folder.path_join("movie-"+str(Time.get_ticks_usec())+".lwpc")
	check(PC.write(path,doc),"save portable PC project")
	var restored := PC.read(path)
	check(not restored.is_empty() and restored.map.films==doc.films,"portable movie bytes")
	restored={}
	DirAccess.remove_absolute(path)
	var body := {"game_version":1,"settings":Bundle.settings("Cinema"),"projects":[doc]}
	var blob := PC.Movies.encode(body,Bundle.Campaign.MAX_FILE)
	var decoded := PC.Movies.decode(blob,Bundle.Campaign.MAX_FILE)
	check(not decoded.is_empty() and decoded.projects[0].films==doc.films,"game project round trip")
	decoded={}
	blob[-1]^=1
	check(PC.Movies.decode(blob,Bundle.Campaign.MAX_FILE).is_empty(),"reject changed movie bytes")
	blob.clear()
	var prepared := Exporter.prepare(body.settings,[doc])
	check(prepared.get("films")==doc.films and not prepared.has("error"),"export packs original movies once")
	if prepared.has("data"):
		check(not JSON.parse_string(prepared.data[0].get_string_from_utf8()).has("films"),"separate movie and map budgets")

func run() -> void:
	var args := OS.get_cmdline_user_args()
	var player := args[2]=="player"
	var scene=load("res://player.tscn" if player else "res://studio.tscn").instantiate()
	root.add_child(scene)
	await process_frame
	# The player treats the first path argument as a dropped disc.
	# Let that initial catalog scan finish before selecting a mission.
	while scene.scanning:
		await process_frame
	if scene.picker.visible:
		scene.picker.hide()
	for id in ["SC-C0203","BW-C0030","BW-C0439"]:
		scene.start_scan(args[0] if id.begins_with("SC") else args[1],id)
		while scene.scanning:
			await process_frame
		check(scene.map!=null and scene.map.member==id and not scene.map.films.is_empty(),"import "+id+" "+scene.notice)
		if scene.map==null or scene.map.member!=id or scene.map.films.is_empty():
			break
		var route := PC.Movies.route(id)
		if not player:
			if id=="SC-C0203":
				portable(scene,OS.get_user_data_dir())
			scene.pc_action(8)
			playback(scene.cinema,route.clips[0])
			check(scene.cinema==null and scene.sim==null,"preview returns to map")
			scene.toggle_test()
		var field=scene.battlefield
		field.set_process(false)
		if route.when=="opening":
			check(not field.intro.active and field.sim.tick==0,"opening precedes briefing")
			field._process(0.3)
			check(field.sim.tick==0,"movie freezes combat")
			playback(field.movie,route.clips[0])
			check(field.movie==null and field.intro.active and field.sim.tick==0,"start briefing")
			key(field,KEY_ENTER)
			field.restart()
			check(field.movie==null and field.intro.active,"restart skips opening")
		else:
			check(field.movie==null and field.intro.active,"normal briefing")
			outcome(field,2)
			check(field.movie==null,"no movie on defeat")
			outcome(field,1)
			playback(field.movie,route.clips[0])
			field._process(0.2)
			check(field.movie==null and field.sim.winner==field.sim.player,"victory only once")
			field.restart()
			check(not field.victory_shown and field.intro.active,"new attempt")
		field.leave()
		await process_frame
		print("Cinematic ",id," ",checks," checks")
	scene.queue_free()
	await Engine.get_main_loop().create_timer(0.35).timeout
	print("PC cinema ",args[2]," ",checks," checks, ",failures," failed. Native RTSScenario = ",ClassDB.class_exists("RTSScenario"))
	quit(1 if failures or checks<20 else 0)
