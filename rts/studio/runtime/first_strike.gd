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

func _init(sim) -> void:
	super({"scripted":true,"rules":[]})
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
	for a in sim.actors:
		if a.hp<=0 or a.resource:
			continue
		if a.type==FENIX:
			alive=true
			if a.team==sim.player and not objectives[1].complete:
				objectives[1].complete=true
				notify_player(sim,"Fenix has joined your force.",4)
		if a.team==sim.player:
			army=true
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
