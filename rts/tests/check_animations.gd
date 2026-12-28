# SPDX-License-Identifier: MIT
# Run with the Afterglow project path after --.
extends SceneTree
const Sprites := preload("res://sprites.gd")
const Match := preload("res://match.gd")
var checks := 0
var errors := 0

func check(ok: bool,what: String) -> void:
	checks+=1
	if not ok:
		errors+=1
		push_error(what)

func _initialize() -> void:
	call_deferred("run")

func exercise(view) -> void:
	view.paused=true
	var sim=view.sim
	var bank=view.sprites
	check(bank.textures.size()==4 and bank.library.clips.size()==19,"sample library")
	var craft: Dictionary=sim.actors.filter(func(a): return a.type==65537 and a.team==0)[0]
	var lab: Dictionary=sim.actors.filter(func(a): return a.type==65536 and a.team==0)[0]
	check(view.actor_clip(craft).state=="idle","idle art")
	check(sim.walk(craft,craft.cell+1) and view.actor_clip(craft).state=="move","moving clip")
	check(craft.facing==Vector2i.RIGHT and view.actor_clip(craft).directions==8,"movement facing")
	craft.move=0
	var enemy_id: int=sim.spawn(65537,1,craft.cell+sim.width)
	var other: Dictionary=sim.actors[enemy_id]
	sim.reveal()
	var before: int=other.hp+other.shield
	sim.shoot(craft,other,craft.data.air)
	check(view.actor_clip(craft).state=="attack" and craft.facing==Vector2i.DOWN,"shot and aim")
	check(view.effects.size()==2 and view.effects[0].clip.state=="muzzle" and view.effects[1].clip.state=="impact","weapon animations")
	check(other.hp+other.shield<before,"effects preserve immediate damage")
	sim.tick+=Sprites.duration(view.actor_clip(craft))
	check(view.actor_clip(craft).state=="idle","one-shot ends")
	sim.hit(other,10000000,4)
	check(view.effects.back().clip.state=="death","death effect")
	var count: int=view.effects.size()
	var distant: Dictionary=sim.actors.filter(func(a): return a.type==65537 and a.team==1 and a.hp>0)[0]
	sim.hit(distant,10000000,4)
	check(view.effects.size()==count,"fog hides death")
	lab.left=lab.data.time
	check(view.actor_clip(lab).state=="construct","construction")
	var build: Dictionary=view.actor_clip(lab)
	check(Sprites.frame_at(build,view.clip_time(lab,build))==0,"first construction stage")
	lab.left=1
	check(Sprites.frame_at(build,view.clip_time(lab,build))==build.count-1,"last construction stage")
	lab.left=0
	sim.credits[0]=999
	check(sim.research(0,65539) and view.actor_clip(lab).state=="active","research animation")
	lab.research.left=1
	sim.research_tick(lab)
	check(view.effects.back().clip.state=="complete" and view.actor_clip(lab).state=="idle","research completion")
	check(bank.get_clip(65539,"icon").count==4,"animated research icon")
	view.queue_redraw()

func run() -> void:
	var editor=load("res://studio.tscn").instantiate()
	var player=load("res://player.tscn").instantiate()
	root.add_child(editor)
	root.add_child(player)
	editor.load_file(OS.get_cmdline_user_args()[0])
	if not editor.project.has("sprites") or player.sim==null:
		push_error("Sample failed to load")
		quit(1)
		return
	editor.edit_sprites()
	var d=editor.sprite_dialog
	d.target.select(d.target.get_item_index(65537))
	d.pick_target(d.target.selected)
	d.state.select(1)
	d.pick_state(1)
	check(d.current.object==65537 and d.current.state=="move","custom ID and state picker")
	d.turn(5)
	d.step_frame(2)
	check(d.preview.heading==5 and d.preview.frame==2,"preview frame and heading")
	d.hide()
	editor.toggle_test()
	exercise(editor.battlefield)
	exercise(player.battlefield)
	await process_frame
	check(editor.sim.actors==player.sim.actors and editor.battlefield.effects==player.battlefield.effects,"matching editor and player")
	var plain: Dictionary=editor.project.duplicate(true)
	Sprites.assign(plain,Sprites.empty())
	var control := Match.new(plain)
	var with_art := Match.new(editor.project)
	for i in 120:
		control.step()
		with_art.step()
	check(control.actors==with_art.actors and control.credits==with_art.credits,"art independent simulation")
	editor.battlefield.restart()
	check(editor.battlefield.effects.is_empty(),"clear effects on restart")
	editor.queue_free()
	player.queue_free()
	await process_frame
	print("Animation playback ",checks," checks, ",errors," failed. Native RTSScenario = ",ClassDB.class_exists("RTSScenario"))
	quit(1 if errors else 0)
