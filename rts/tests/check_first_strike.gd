# SPDX-License-Identifier: MIT
# Local test. Use one damaged StarCraft ISO, Data ZIP or .001 and the map bank.
extends SceneTree

const Scenario := preload("res://scenario.gd")
const Battle := preload("res://match.gd")
var checks := 0
var failures := 0

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, label: String) -> void:
	checks+=1
	if not ok:
		failures+=1
		push_error(label)

func unlock(scene, phrase: String) -> void:
	check(scene.unlock.visible and scene.password_field.secret,"local secret prompt")
	scene.unlock.hide()
	scene.password_field.text=phrase
	scene._unlock()
	check(scene.password_field.text.is_empty() and not scene.downloading,"offline read and cleared prompt")

func play(scene) -> void:
	var art=scene.art
	var m=scene.map
	check(m.member=="SC-C0049" and m.digest==Battle.FirstStrike.DIGEST and m.encode()==m.source,"fixed identity")
	check(m.width==96 and m.height==96 and m.units.size()==121 and m.tileset==4,"First Strike layout")
	check(not m.game_sections.has("UNIx") and m.game_sections.has("UNIS"),"classic tables only")
	check(art.tile_pixels==32 and art.frames.size()==228 and art.tile(m.tiles[0]).size==Vector2(32,32),"PC graphics")
	check(Scenario.fingerprint(art.play.units)=="b18b41bd6f05967f77d018718f00eca17f3ed4659b09c60a1e055f5cd5eac5ce","PC units")
	check(Scenario.fingerprint(art.play.motion)=="91dcbbacd6ed5d92ccd0295bb863cd90126f7958b9cecc392ab5c4978ff319de","PC movement")
	check(Scenario.fingerprint(art.play.weapons)=="a071d9403c0e9cc7fc8ad571f231df384cd7bc2ae1b0f022c7ffed764d4147c3","PC weapons")
	if not scene.standalone:
		scene.toggle_test()
	var sim=scene.sim
	check(sim!=null and sim.mission!=null and sim.mission.scripted,"active campaign objectives")
	if sim==null or sim.mission==null:
		return
	check(sim.player==7 and sim.credits[7]==400 and sim.gas[7]==100,"campaign start")
	check(sim.types[65].shield==80 and sim.types[65].hp==80 and sim.types[65].ground.damage==8,"PC zealot balance")
	check(not sim.qualified(7,61) and 61 not in sim.training_menu[160],"no expansion production")
	check(sim.mission.objectives.size()==2 and not sim.mission.objectives[1].complete,"start before rescue")
	var fenix=sim.actors.filter(func(a):return a.type==77)[0]
	var nexus=sim.actors.filter(func(a):return a.type==154)[0]
	for i in 96:
		sim.step()
	check(sim.tick>=96 and sim.winner<0,"simulation advances")
	sim.spawn(65,sim.player,fenix.cell)
	for i in 24:
		sim.step()
	check(fenix.team==sim.player and sim.mission.objectives[1].complete,"rescue Fenix")
	sim.spawn(65,sim.player,nexus.cell)
	for i in 24:
		sim.step()
	var gateway=sim.actors.filter(func(a):return a.type==160)[0]
	check(nexus.team==sim.player and gateway.team==sim.player,"rescue Antioch")
	check(gateway.disabled,"Gateway needs power")
	var pylon_at=sim.cell(sim.point(gateway.cell)+Vector2i(4,0))
	sim.spawn(156,sim.player,pylon_at)
	for i in 12:
		sim.step()
	check(sim.owns(sim.player,160) and sim.qualified(sim.player,65),"Pylon powers Gateway")
	for actor in sim.actors:
		if actor.team==0 and actor.data.building:
			actor.hp=0
	sim.step()
	check(sim.winner==7 and sim.mission.objectives[2].complete,"victory with Zerg troops still alive")
	var loss=Battle.new({},m,art)
	for actor in loss.actors:
		if actor.type==77:
			actor.hp=0
	loss.step()
	check(loss.winner==0,"Fenix loss")
	var wiped=Battle.new({},m,art)
	for actor in wiped.actors:
		if actor.team==7:
			actor.hp=0
	wiped.step()
	check(wiped.winner==0,"loss of entire player force")
	scene.toggle_test()

func run() -> void:
	var args:=OS.get_cmdline_user_args()
	var phrase:=OS.read_string_from_stdin().strip_edges()
	var player:bool="player" in args
	var packed:=args[0].get_extension().to_lower()!="iso"
	var scene=load("res://player.tscn" if player else "res://studio.tscn").instantiate()
	root.add_child(scene)
	await process_frame
	if not player:
		scene._drop(PackedStringArray([args[0]]))
	if packed:
		unlock(scene,phrase)
	while scene.scanning:
		await process_frame
	var rows:Array=scene.available_maps
	var i:int=rows.find_custom(func(row):return row.id=="SC-C0049")
	check(rows.size()==97 and i==0 and rows[1].id=="SC-C0059","catalog and stable map IDs "+scene.notice)
	if i>=0:
		check(rows[i].title.contains("First Strike") and rows[i].title.contains("N64 layout"),"visible source")
		scene.catalog_list.select(i)
		scene.picker.hide()
		scene._open_member()
		if not packed:
			unlock(scene,phrase)
		while scene.scanning:
			await process_frame
		check(scene.map!=null and scene.art!=null,"open First Strike "+scene.notice)
		if scene.map!=null and scene.art!=null:
			play(scene)
		scene._lock()
		check(scene.session_key.is_empty() and scene.pending_key.is_empty() and scene.map==null,"locked")
	scene.queue_free()
	await process_frame
	print("First Strike ", "player " if player else "editor ",checks," checks, ",failures," failed. Native RTSScenario = ",ClassDB.class_exists("RTSScenario"))
	quit(1 if failures else 0)
