# SPDX-License-Identifier: MIT
# Shared by the PC lobby, campaign preview, test matches and exported games.
extends AudioStreamPlayer

const Bank := preload("res://runtime/music_bank.gd")
const RACES := ["zerg","terran","protoss"]
static var muted := false
var edition := ""
var phase := ""
var track := ""
var playlist := []
var cursor := -1
var bank := {}
var gain := -9.0
var quitting := false

func _ready() -> void:
	finished.connect(next_track)

func _exit_tree() -> void:
	silence()

# stop() schedules removal on the audio thread. Retain only weak references
# so the tree can exit as soon as the mixer releases the last active voice.
static func stop_playback(root: Node) -> Array[WeakRef]:
	var pending: Array[WeakRef]=[]
	for source in root.find_children("*","AudioStreamPlayer",true,false):
		if source.has_stream_playback():
			pending.append(weakref(source.get_stream_playback()))
		source.stop()
		source.stream=null
	return pending

func quit_application() -> void:
	if quitting:
		return
	quitting=true
	var tree := get_tree()
	tree.paused=true
	var pending := stop_playback(get_parent())
	# A suspended audio device must never block window close indefinitely.
	var deadline := Time.get_ticks_msec()+350
	while Time.get_ticks_msec()<deadline and pending.any(func(ref): return ref.get_ref()!=null):
		await tree.process_frame
	tree.quit()

static func side_for(sim,scenario,choice: int) -> int:
	var sides: PackedByteArray=scenario.game_sections.get("SIDE",PackedByteArray())
	if sim.player>=0 and sim.player<sides.size() and sides[sim.player]<3:
		return sides[sim.player]
	return clampi(sim.races.get(sim.player,choice),0,2)

func silence() -> void:
	stop()
	stream=null
	stream_paused=false
	edition=""
	phase=""
	track=""
	playlist.clear()
	cursor=-1
	bank={}

func resolve(name: String) -> String:
	var id := edition+"-"+name
	if edition=="SC" and ("BW-"+name) in Bank.RECOVERY:
		id="BW-"+name
	if Bank.allowed(edition,id) and (bank.has(id) or FileAccess.file_exists(Bank.path(id))):
		return id
	return ""

func select(entry: String,assets: Dictionary,mode: String,side:=1) -> void:
	var disc := entry.left(2)
	# Browsing the maps of one edition should not restart the title.
	if mode=="menu" and phase==mode and disc==edition and not track.is_empty() and (assets.has(track) or FileAccess.file_exists(Bank.path(track))):
		bank=assets
		return
	silence()
	if disc not in ["SC","BW"] or side<0 or side>=RACES.size():
		return
	edition=disc
	bank=assets
	phase=mode
	var race: String=RACES[side]
	var names := []
	match phase:
		"menu": names=["title"]
		"briefing": names=[race[0]+"rdyroom"]
		"battle": names=[race+"1",race+"2",race+"3"]
		"victory": names=[race[0]+"vict"]
		"defeat": names=[race[0]+"defeat"]
	for name in names:
		var id := resolve(name)
		if id!="":
			playlist.append(id)
	gain=-15.0 if phase=="briefing" else -11.0 if phase=="battle" else -8.0
	next_track()

func play_track(id: String) -> bool:
	var raw := Bank.samples(id,bank)
	if raw.is_empty():
		return false
	var sample := AudioStreamWAV.new()
	sample.format=AudioStreamWAV.FORMAT_16_BITS
	sample.stereo=true
	sample.mix_rate=22050
	sample.data=raw
	if phase in ["menu","briefing"] and id!="BW-radiofreezerg":
		sample.loop_mode=AudioStreamWAV.LOOP_FORWARD
		sample.loop_end=raw.size()/4
	track=id
	stream=sample
	volume_db=-80.0 if muted else gain
	play()
	return true

func next_track() -> void:
	# Results are stingers. A bonus track returns to the regular rotation.
	if cursor>=0 and phase in ["victory","defeat"]:
		stop()
		stream=null
		track=""
		return
	while not playlist.is_empty():
		cursor=(cursor+1)%playlist.size()
		if play_track(playlist[cursor]):
			return
		playlist.remove_at(cursor)
		cursor-=1
	stop()
	stream=null
	track=""

func mix(paused: bool,speech: bool,dt: float) -> void:
	if stream==null:
		return
	if stream_paused!=paused:
		stream_paused=paused
	var target := -11.0 if phase=="battle" else -15.0 if phase=="briefing" else -8.0
	if speech:
		target-=7.0
	gain=move_toward(gain,target,dt*(50.0 if speech else 12.0))
	volume_db=-80.0 if muted else gain

func _input(event: InputEvent) -> void:
	if stream==null or not event is InputEventKey or not event.pressed or event.echo or not event.ctrl_pressed:
		return
	match event.keycode:
		KEY_M:
			muted=not muted
			volume_db=-80.0 if muted else gain
		KEY_J:
			if phase not in ["menu","battle"] or edition!="BW" or stream_paused or resolve("radiofreezerg")=="":
				return
			if track=="BW-radiofreezerg":
				next_track()
			else:
				play_track("BW-radiofreezerg")
		_:
			return
	get_viewport().set_input_as_handled()
