# SPDX-License-Identifier: MIT
# Exercise playback and portable banks without shipping any disc samples.
extends SceneTree
const Music := preload("res://runtime/music.gd")
const Bank := Music.Bank
const Bundle := preload("res://standalone/bundle.gd")
var checks := 0
var failures := 0

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool,label: String) -> void:
	checks+=1
	if not ok:
		push_error(label)
		failures+=1

func run() -> void:
	var original := Bank.index()
	check(original.size()==35,"Missing music index")
	var fixture := {}
	Bank.catalog={}
	for id in ["SC-title","BW-title","SC-zerg1","BW-zerg2","BW-zerg3","BW-zrdyroom","BW-radiofreezerg"]:
		var data := PackedByteArray()
		data.resize(88200)
		data[1]=fixture.size()+1
		Bank.catalog[id]={"bytes":data.size(),"sha256":Bundle.digest(data)}
		fixture[id]=data
	var player := Music.new()
	root.add_child(player)
	player.select("SC-C0431",{},"menu")
	check(not player.playing and player.track=="","No title without assets")
	player.select("SC-C0431",fixture,"menu")
	var first := player.stream
	player.select("SC-C0203",fixture,"menu")
	check(player.playing and first==player.stream,"Browsing preserves title playback")
	player.select("BW-C0030",fixture,"menu")
	check(player.track=="BW-title" and player.stream!=first,"Switching editions changes title")
	var event := InputEventKey.new()
	event.pressed=true
	event.ctrl_pressed=true
	event.keycode=KEY_M
	Engine.get_main_loop().root.push_input(event)
	check(player.volume_db<=-80,"Keyboard mute")
	player.select("SC-C0431",fixture,"briefing",0)
	check(player.track=="BW-zrdyroom" and player.volume_db<=-80,"Mute follows scene change")
	Engine.get_main_loop().root.push_input(event)
	check(player.volume_db>-80,"Keyboard unmute")
	player.select("SC-C0431",{"SC-zerg1":fixture["SC-zerg1"]},"battle",0)
	player.next_track()
	check(player.playlist==["SC-zerg1"] and player.playing,"Loop available music without expansion")
	player.select("SC-C0431",fixture,"battle",0)
	check(player.playlist==["SC-zerg1","BW-zerg2","BW-zerg3"],"Companion recordings fill missing tracks")
	player.select("SC-C0431",fixture,"battle",1)
	check(not player.playing,"No cross-race fallback")
	player.select("BW-C0030",fixture,"menu")
	var voice := AudioStreamPlayer.new()
	player.add_child(voice)
	voice.stream=player.stream
	voice.play()
	voice.stream_paused=true
	var pending := Music.stop_playback(Engine.get_main_loop().root)
	check(pending.size()==2,"Collect both title and paused speech playback")
	check(not player.playing and player.stream==null and voice.stream==null,"Release audio on application close")
	player.queue_free()
	var path := OS.get_user_data_dir().path_join("music-bank-"+str(Time.get_ticks_usec()))
	var doc := {"entry":"SC-C0431","music":{"BW-zrdyroom":fixture["BW-zrdyroom"]}}
	check(Bank.write(path,doc,4096),"Write a recovery recording")
	check(Bank.read(FileAccess.open(path,FileAccess.READ),4096,0)==doc,"Read a recovery recording")
	doc.music["BW-title"]=fixture["BW-title"]
	check(not Bank.write(path,doc,4096),"Reject unrelated expansion music")
	DirAccess.remove_absolute(path)
	Bank.catalog=original
	# These rapid switches all happen in one frame. Give the mixer time to
	# finish releasing the stopped streams before the test process exits.
	await Engine.get_main_loop().create_timer(0.35).timeout
	check(pending.all(func(ref): return ref.get_ref()==null),"Stopped playback was released by the mixer")
	print("Music ",checks," checks, ",failures," failed. Native RTSScenario = ",ClassDB.class_exists("RTSScenario"))
	quit(1 if failures else 0)
