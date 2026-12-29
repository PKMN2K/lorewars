# SPDX-License-Identifier: MIT
# Optional local catalog test. Play the original briefing timelines, then
# run every enabled transmission on its own without changing the source map.
extends SceneTree

const PC := preload("res://standalone/pc_map.gd")
const Field := preload("res://runtime/battlefield.gd")
const RT := preload("res://runtime/campaign_runtime.gd")
var spoken := 0
var messages := 0
var without_text := 0
var maps := 0
var checks := 0
var failures := 0

func check(ok: bool,label: String) -> void:
	checks+=1
	if not ok:
		failures+=1
		push_error(label)

func _initialize() -> void:
	call_deferred("run")

func exercise(field,m: PC.Scenario) -> void:
	var id := m.member
	var sim=field.sim
	var sec := m.game_sections
	sim.player=sec.OWNR.find(6) if sec.OWNR.has(6) else sec.OWNR.find(2)
	check(sim.player>=0 and sim.player<8,id+" human")
	if sim.player<0 or sim.player>=8:
		return
	var stub := {"campaign_ai":[PackedByteArray(),PackedByteArray()]}
	var recovered := not m.first_intro.is_empty()
	var rt: RT=Field.Battle.FirstStrike.Dialogue.new(sim,m) if recovered else RT.new(sim,m,stub)
	sim.campaign_runtime=rt
	field.intro.restart(field)
	for cue in rt.intro:
		if cue.op!=8:
			continue
		field.intro.advance(field,maxf(0,cue.at-field.intro.elapsed+0.0001)/1000.0)
		var pose: Dictionary=field.intro.slot_pose(field,cue.slot)
		check(field.intro.speaker==cue.slot and pose.get("talking")==true,id+" briefing slot at "+str(cue.at))
		check(rt.audio.has(cue.audio) and field.dialogue[0].stream==rt.audio[cue.audio],id+" voice at "+str(cue.at))
		spoken+=1
	field.stop_dialogue()
	field.intro.active=false
	if recovered:
		# The cartridge uses silent trigger placeholders. check_pc_campaign
		# exercises the five replacement PC lines through the mission rules.
		return
	sec.erase("briefing_records")
	var raw: PackedByteArray=sec.opening_records
	for start in range(0,raw.size(),2400):
		if raw[start+2368]&8:
			continue
		for k in range(start+320,start+2368,32):
			if not raw[k+26]:
				break
			if raw[k+26]!=7 or raw[k+28]&2:
				continue
			# Attach the original 32-byte action to a one-shot Always trigger.
			var unit := raw.decode_u16(k+24)
			var wav := raw.decode_u32(k+8)
			var rec := PackedByteArray()
			rec.resize(2400)
			rec[15]=22
			rec[2372+sim.player]=1
			for i in 32:
				rec[320+i]=raw[k+i]
			sec.opening_records=rec
			rt=RT.new(sim,m,stub)
			sim.campaign_runtime=rt
			rt.run(sim)
			field.process_dialogue()
			var line: Dictionary=field.current_transmission()
			var label := id+" action at "+str(k)
			check(line.get("unit")==unit and line.get("audio")==wav,label+" unit and voice ID")
			var pose: Dictionary=field.transmission_pose()
			check(pose.get("talking")==true and pose.get("frame")==0,label+" start")
			check(rt.audio.has(wav) and field.dialogue[0].stream==rt.audio[wav],label+" voice stream")
			if line.get("text","")=="":
				without_text+=1
			if rt.audio.has(wav) and rt.audio[wav].get_length()>0.15:
				field.process_dialogue(0.125)
				check(field.transmission_pose().get("frame")==1,label+" second frame")
			messages+=1
			field.stop_dialogue()

func run() -> void:
	if not RT.Combat.load_runtime():
		quit(1)
		return
	check(RT.caption("PILOT:\n     On my\n     way.")=={"speaker":"PILOT","text":"On my way."},"indented caption")
	check(RT.caption("Pilot:  On my way.")=={"speaker":"Pilot","text":"On my way."},"inline caption")
	check(RT.caption("Hold here.\n\n  Then move.").text=="Hold here.\nThen move.","preserve paragraph break")
	check(RT.caption("")=={"speaker":"","text":""},"voice only")
	var folder := OS.get_cmdline_user_args()[0]
	var field := Field.new()
	root.add_child(field)
	field.active=false
	field.hide()
	var sim := Field.Battle.new({},null,null,1)
	field.sim=sim
	sim.ai_enabled=false
	sim.actors.clear()
	sim.revealers.clear()
	for i in 228:
		if not sim.types.has(i):
			sim.types[i]={"building":false}
	for name in DirAccess.get_files_at(folder):
		if not name.ends_with(".portraits"):
			continue
		var id := name.get_basename()
		var base := folder.path_join(id)
		var m := PC.Scenario.new()
		check(m.load_data(FileAccess.get_file_as_bytes(base+".chk"),id,id)=="",id+" map")
		if FileAccess.file_exists(base+".intro"):
			m.first_intro=FileAccess.get_file_as_string(base+".intro")
			check(PC.valid_intro(m,m.first_intro),id+" recovered briefing")
		check(m.portraits.install(JSON.parse_string(FileAccess.get_file_as_string(base+".portraits"))),id+" portraits")
		var path := base+".audio.ima"
		var encoded := FileAccess.file_exists(path)
		var audio: Dictionary=JSON.parse_string(FileAccess.get_file_as_string(path if encoded else base+".audio"))
		check(PC.Audio.install(m,audio if encoded else PC.Audio.encode(audio)),id+" audio")
		exercise(field,m)
		maps+=1
		await process_frame
	field.queue_free()
	await process_frame
	check(maps>0 and spoken>0 and messages>0 and without_text>0,"catalog includes portraits and voice-only lines")
	print("PC portraits ",maps," maps, ",spoken," briefing lines, ",messages," isolated transmissions, ",without_text,
		" without text, ",checks," checks, ",failures," failed. Native RTSScenario = ",ClassDB.class_exists("RTSScenario"))
	quit(1 if failures else 0)
