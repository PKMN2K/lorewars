# SPDX-License-Identifier: MIT
# Only the verified recovered layout uses these mission rules. The normal
# desktop match owns pathfinding, combat, fog, production and rescue proximity.
extends "res://runtime/mission.gd"

const DIGEST := "b6497872b4d912c3bcd9a6aae199f4b1d61f4e6f4660aad46836e91beb0fca6f"
const ZERG := 0
const ANTIOCH := 1
const FENIX := 77
const NEXUS := 154
var base_rescued := false

# Only the media is shared with the PC campaign runtime. Never execute the
# cartridge's separate economy, defeat, AI or unit creation actions here.
class Dialogue extends "res://runtime/campaign_runtime.gd":
	var sent := {}

	func _init(sim,m) -> void:
		super(sim,m,{"campaign_ai":[PackedByteArray(),PackedByteArray()]})
		scripted=true
		if not m.first_intro.is_empty():
			var data := Marshalls.base64_to_raw(m.first_intro)
			var original := strings
			strings=data.slice(2400)
			read_briefing(sim,data.slice(0,2400))
			strings=original

	func run(sim) -> void:
		if not transmission.is_empty() and sim.tick>=transmission.until:
			transmission={}

	# These IDs are from the pinned layout's STR. Its TRIG actions point
	# to a silent placeholder, but the matching PC filenames are still in STR.
	func say(sim,subtitle: int,voice: int) -> void:
		if sent.has(voice):
			return
		sent[voice]=true
		var voiced := audio.has(voice)
		var seconds: float=audio[voice].get_length() if voiced else 5.0
		# At victory simulation ticks stop. Let the speech clock finish the line.
		var duration := 0 if sim.winner>=0 and voiced else ceili(seconds*sim.HZ)
		transmission=caption(read_text(subtitle))
		transmission.merge({"unit":77,"at":sim.tick,"until":sim.tick+duration,"audio":voice if voiced else 0})
		if voiced:
			cues.append([voice,1,transmission])
			played+=1

var dialogue: Dialogue

func _init(sim,m) -> void:
	super({"scripted":true,"rules":[]})
	if sim.combat!=null and (not m.first_intro.is_empty() or m.portraits.speakers.has(FENIX)):
		dialogue=Dialogue.new(sim,m)
		sim.campaign_runtime=dialogue
	sim.credits[sim.player]=400
	sim.gas[sim.player]=100
	sim.credits[ZERG]=4000
	sim.gas[ZERG]=4000
	# Brood War production slots are unused in the base PC DATs.
	sim.allowed=sim.allowed.duplicate()
	for kind in [34,58,60,61,62,63,103]:
		for team in 8:
			sim.allowed[team*228+kind]=0
			sim.allowed[2964+team*228+kind]=0
		for menu in sim.training_menu.values():
			menu.erase(kind)
	objectives[1]={"text":"Meet Fenix at Antioch and keep him alive.","complete":false}
	objectives[2]={"text":"Destroy all Zerg buildings.","complete":false}
	sim.note="First Strike   /   O toggles objectives."

func evaluate(sim) -> void:
	super.evaluate(sim)
	if sim.winner>=0:
		return
	var alive := false
	var army := false
	var enemy_base := false
	var unpowered := false
	for a in sim.actors:
		if a.hp<=0 or a.resource:
			continue
		if a.type==FENIX:
			alive=true
			if a.team==sim.player and not objectives[1].complete:
				objectives[1].complete=true
				if dialogue!=null:
					dialogue.say(sim,13,42)
				notify_player(sim,"Fenix has joined your force.",4)
		if a.team==sim.player:
			army=true
			if a.type==160 and a.disabled:
				unpowered=true
			# Proximity to the rescuable Nexus gives control of Antioch.
			if a.type==NEXUS and not base_rescued:
				base_rescued=true
				for b in sim.actors:
					if b.team==ANTIOCH and b.hp>0:
						b.team=sim.player
						b.data=sim.type_for(sim.player,b.type)
				sim.recount()
				sim.reveal()
				notify_player(sim,"You now control Antioch.",4)
		elif a.team==ZERG and a.data.building:
			enemy_base=true
	if not alive or not army:
		sim.winner=ZERG
		sim.note="Fenix fell." if not alive else "Your force was destroyed."
	elif not enemy_base:
		objectives[2].complete=true
		sim.winner=sim.player
		if dialogue!=null:
			dialogue.say(sim,17,37)
	elif dialogue!=null and objectives[1].complete and base_rescued and dialogue.transmission.is_empty():
		if not sim.owns(sim.player,64) and not dialogue.sent.has(40):
			dialogue.say(sim,15,40)
		elif sim.owns(sim.player,64) and not dialogue.sent.has(39):
			dialogue.say(sim,20,39)
		elif unpowered and sim.owns(sim.player,162) and not dialogue.sent.has(41):
			dialogue.say(sim,24,41)
