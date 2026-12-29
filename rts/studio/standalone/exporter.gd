# SPDX-License-Identifier: MIT
# Desktop export. Only these scripts and validated project data enter the game.
extends RefCounted

const Movies := preload("res://runtime/movie_bank.gd")
const Bridge := preload("res://bridge.gd")
const Bundle := preload("res://standalone/bundle.gd")
const PC := Bundle.PC
const Model := preload("res://model.gd")
const Battle := preload("res://match.gd")
const TARGETS := ["Windows","Linux"]
const TEMPLATES := ["StarCraft64X.exe","StarCraft64X"]
# Unmodified v0.1.0 release templates. A local build may also use its own binary.
const HASHES := ["a67c4f39fb2c74db9624679d6b7ae43b53dbb0e06d27d44267daef25c465db52",
	"33de5aab26cfb9435e5396e4628c3cc0f3e56ce078bfa85188536599fd0183d0"]
const CORE := ["standalone/pc_map.gd","scenario.gd","retail.gd","chk_layout.gd","atlas.gd","pc_animation.gd",
		"runtime/combat.gd","runtime/campaign_runtime.gd","runtime/native/hashes.gd","runtime/native/dll.bin","runtime/native/so.bin",
	"standalone/campaign.gd","standalone/game.tscn","standalone/game.gd","standalone/bundle.gd",
	"project_features.gd","trigger_defs.gd","runtime/mission.gd","runtime/first_strike.gd","model.gd","catalog.gd","match.gd","sprites.gd","ability_defs.gd","harvest_defs.gd","race_extensions.gd","faction_kit.gd","faction_defs.gd","faction_picker.gd",
	"runtime/abilities.gd","runtime/factions.gd","runtime/field.gd","runtime/rules.gd",
	"runtime/economy.gd","runtime/research.gd","runtime/briefing_panel.gd","runtime/mission_audio.gd","runtime/pc_portraits.gd","runtime/music_bank.gd","runtime/music.gd","runtime/movie_bank.gd","runtime/cinematic.gd","runtime/pc_research.gd","runtime/pc_ordnance.gd","runtime/pc_powers.gd","runtime/pc_motion.gd","runtime/pc_path.gd","runtime/pc_crowd.gd","runtime/pc_traffic.gd","runtime/transport.gd","runtime/battlefield.gd"]
const MAGIC := 0x43504447 # Godot's self-contained PCK trailer.
const CHUNK := 1024*1024

static func local_target() -> int:
	return 0 if OS.get_name()=="Windows" else 1

static func default_template(target: int) -> String:
	var path := OS.get_executable_path().get_base_dir().path_join(TEMPLATES[target])
	if FileAccess.file_exists(path):
		return path
	if target==local_target() and not OS.has_feature("editor") and ClassDB.class_exists("RTSScenario"):
		return OS.get_executable_path()
	return ""

static func filename(title: String,target: int) -> String:
	var stem := ""
	for c in title.strip_edges():
		if c in "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-":
			stem+=c
		elif not stem.is_empty() and not stem.ends_with("-"):
			stem+="-"
	stem=stem.trim_suffix("-")
	var upper := stem.to_upper()
	if upper in ["CON","AUX","NUL","PRN"] or (upper.length()==4 and upper.left(3) in ["COM","LPT"] and upper.right(1).is_valid_int()):
		stem+="-Game"
	if stem.is_empty() or stem.begins_with("-"):
		stem="Game"+stem
	return stem+(".exe" if target==0 else "")

static func template_error(path: String,target: int) -> String:
	if path.is_empty() or not FileAccess.file_exists(path):
		return "Select "+TEMPLATES[target]+" from the "+TARGETS[target]+" x64 installation."
	var fingerprint := FileAccess.get_sha256(path)
	if not fingerprint.is_empty() and fingerprint==HASHES[target]:
		return ""
	if target==local_target() and not OS.has_feature("editor") and ClassDB.class_exists("RTSScenario"):
		if not fingerprint.is_empty() and fingerprint==FileAccess.get_sha256(OS.get_executable_path()):
			return ""
	return "Choose an unmodified "+TARGETS[target]+" x64 LoreWars player template."

static func map_error(doc: Dictionary) -> String:
	if doc.is_empty():
		return "Choose a valid .lorewars project."
	var hq := [false,false]
	for row in doc.units:
		var pick: int=doc.get("assignments",[-1,-1])[row[1]]
		if row[0]==0 or (pick>=0 and Model.Catalog.find(doc.factions,pick).hq==row[0]):
			hq[row[1]]=true
	if not (hq[0] and hq[1]):
		return doc.name+" needs an Outpost for each team."
	if doc.has("factions"):
		var battle := Battle.new(doc)
		if not battle.start_error.is_empty():
			return doc.name+" — "+battle.start_error
	return ""

static func read_project(path: String) -> Dictionary:
	match path.get_extension().to_lower():
		"lwpc":
			var state := PC.read(path)
			if not state.is_empty():
				return PC.capture(state.map,state.art,state.race)
		"lorewars":
			return Model.read_project(path)
	return {}

static func game_project(path: String) -> Dictionary:
	var raw := Bundle.Campaign.read(path,Bundle.Campaign.MAX_FILE)
	if raw.get("game_version")!=1 or not raw.get("settings") is Dictionary or raw.settings.has("campaign") or not raw.get("projects") is Array:
		return {"error":"Choose a LoreWars game project (.lwgame)."}
	return prepare(raw.settings,raw.projects,false)

static func menu_settings(info: Dictionary) -> Dictionary:
	var s := Bundle.settings(info.title)
	for key in s:
		s[key]=info[key]
	return s

# Complete older PC projects on a private playback copy. No source paths,
# archive access or reader scripts are needed by the resulting executable.
static func apply_pc_defaults(state: Dictionary,sources: Dictionary) -> void:
	var m: PC.Scenario=state.map
	var disc := m.member.left(2)
	var path: String=sources.get(disc,"")
	if path.get_extension().to_lower()!="iso":
		return
	var art: PC.Atlas=state.art
	var campaign := m.member.contains("-C")
	var animations: Dictionary=art.packet.get("animations",{})
	var needs_bank := not animations.has("research") or not animations.has("sounds") or not animations.has("campaign_ai")
	var needs_stride: bool= art.native!=null and art.native.has(0) and not art.native.image_for(0).clips.get("move",{}).has("stride")
	needs_bank=needs_bank or needs_stride
	var needs_scene := campaign and (m.audio_packet.is_empty() or m.portraits.packet.is_empty() or (m.films.is_empty() and not Movies.route(m.member).is_empty()))
	var needs_music := m.music.size()<(7 if campaign else 19 if disc=="SC" else 20)
	if not (needs_bank or needs_scene or needs_music):
		return
	# The recovered layout has a separate password-protected source. It can
	# use verified tileset data without unlocking any other files.
	var entry := disc+"-T"+str(m.tileset) if m.digest==Battle.FirstStrike.DIGEST else m.member
	var result := Bridge.run(path,entry,Bridge.script_path())
	var packet: Dictionary=result.get("art",{})
	if packet.get("table")!=art.packet.table or packet.get("play")!=art.packet.play:
		return
	if entry.contains("-T"):
		if result.get("entry")!=entry or result.get("tileset")!=m.tileset:
			return
	elif result.get("map",{}).get("id")!=entry or result.map.get("sha256")!=m.digest:
		return
	if needs_bank and packet.has("animations"):
		var updated := art.packet.duplicate()
		updated.animations=animations.merged(packet.animations)
		# Supply missing stride timing only when the old pose keys still match.
		if needs_stride:
			var images: Dictionary=updated.animations.images.duplicate(true)
			for id in images:
				var walk: Dictionary=images[id].clips.get("move",{})
				var source: Dictionary=packet.animations.images.get(id,{}).get("clips",{}).get("move",{})
				if not walk.has("stride") and source.has("stride") and walk.keys==source.keys:
					walk.stride=source.stride
			updated.animations.images=images
		var atlas := PC.Atlas.new()
		if atlas.decode(updated):
			state.art=atlas
	if result.has("music"):
		m.music=m.music.merged(result.music)
	if m.films.is_empty() and result.has("films") and Movies.valid(m.member,result.films):
		m.films=result.films
	if m.portraits.packet.is_empty() and result.has("portraits"):
		m.portraits.install(result.portraits)
	if m.first_intro.is_empty() and result.has("first_intro") and PC.valid_intro(m,result.first_intro):
		m.first_intro=result.first_intro
	if m.audio_packet.is_empty() and result.has("mission_sounds"):
		var clips := PC.Audio.encode(result.mission_sounds)
		if clips.size()==result.mission_sounds.size():
			PC.Audio.install(m,clips)

static func prepare(settings: Dictionary,projects: Array,playable:=true,sources: Dictionary={}) -> Dictionary:
	if not Bundle.valid_settings(settings):
		return {"error":"Enter a game title and check the menu settings."}
	if projects.is_empty() or projects.size()>Bundle.MAX_MAPS:
		return {"error":"Select between 1 and %d maps."%Bundle.MAX_MAPS}
	var info := menu_settings(settings)
	info.title=info.title.strip_edges()
	info.format=1
	info.maps=[]
	var data := []
	var total := 0
	var names := {}
	var normalized := []
	var atlases := []
	var shared := {}
	var films := {}
	var music := {}
	for project in projects:
		var doc := {}
		var meta := {}
		if project is Dictionary and project.has("pc_version"):
			var state := PC.unpack(project)
			if state.is_empty():
				return {"error":"A PC project is damaged or missing its terrain or unit data."}
			if playable:
				apply_pc_defaults(state,sources)
				var battle := Battle.new({},state.map,state.art,state.race)
				if battle.start_error!="":
					return {"error":state.map.title+" — "+battle.start_error}
				var scripted: bool=battle.mission!=null or (battle.campaign_runtime!=null and battle.campaign_runtime.scripted)
				if not battle.participants.has(battle.player) and not scripted:
					return {"error":state.map.title+" needs a playable starting force or a mission."}
				if battle.cpu.is_empty() and not scripted:
					return {"error":state.map.title+" needs an opponent or an F12 mission."}
			doc=PC.capture(state.map,state.art,state.race)
			doc.name=doc.name.strip_edges()
			# Pack normalized scenario data and share identical artwork across
			# maps. Exclude source paths, archive credentials and editor state.
			var art_bytes := JSON.stringify(doc.art).to_utf8_buffer()
			var key := Bundle.digest(art_bytes)
			if not shared.has(key):
				shared[key]=atlases.size()
				atlases.append(art_bytes)
				info.get_or_add("atlases",[]).append({"bytes":art_bytes.size(),"sha256":key})
				total+=art_bytes.size()
			meta.atlas=shared[key]
			# Authored routes don't need the disc index. Keep their manifest
			# stable so unchanged builds still find their existing checkpoints.
			if not settings.has("campaign"):
				meta.entry=doc.entry
		else:
			doc=Model.validate(project)
			var issue := map_error(doc)
			if doc.is_empty() or (playable and issue!=""):
				return {"error":issue}
			doc.name=doc.name.strip_edges()
			doc.source=""
		if not Bundle.valid_text(doc.name,40) or names.has(doc.name.to_lower()):
			return {"error":"Each map needs a unique, single-line name."}
		names[doc.name.to_lower()]=true
		normalized.append(doc)
		var record := doc.duplicate()
		record.erase("art")
		if record.has("music"):
			music.merge(record.music)
			record.erase("music")
		if record.has("films"):
			films.merge(record.films)
			record.erase("films")
		var bytes := JSON.stringify(record).to_utf8_buffer()
		total+=bytes.size()
		if bytes.size()>(PC.LIMIT if meta.has("atlas") else Model.Catalog.LIMIT) or total>Bundle.MAX_BYTES:
			return {"error":"The build exceeds its map size limit or 64 MiB of combined data."}
		data.append(bytes)
		meta.merge({"name":doc.name,"bytes":bytes.size(),"sha256":Bundle.digest(bytes)})
		info.maps.append(meta)
	if settings.has("campaign"):
		var routes := Bundle.Campaign.validate(settings.campaign,normalized.size())
		var issue := Bundle.Campaign.issue(routes,normalized)
		if issue!="":
			return {"error":issue}
		info.format=2
		info.quick_start=false
		info.allow_races=false
		info.campaign=routes
	if not atlases.is_empty():
		info.format=3
	return {"info":info,"data":data,"bytes":total,"atlases":atlases,"projects":normalized,"films":films,"music":music}

static func notice_path(leaf: String) -> String:
	var embedded := "res://notices/"+leaf
	if FileAccess.file_exists(embedded):
		return embedded
	return ProjectSettings.globalize_path("res://").path_join("../chkforge/" if leaf.begins_with("Mapping") else "../../").path_join(leaf).simplify_path()

static func make_pack(path: String,bundle: Dictionary) -> String:
	var pack := PCKPacker.new()
	if pack.pck_start(path)!=OK:
		return "Could not create temporary game data."
	var config := ConfigFile.new()
	config.set_value("application","config/name",bundle.info.title)
	config.set_value("application","run/main_scene","res://standalone/game.tscn")
	config.set_value("application","config/custom_user_dir_name",filename(bundle.info.title,1))
	config.set_value("application","config/use_custom_user_dir",true)
	config.set_value("display","window/size/viewport_width",1280)
	config.set_value("display","window/size/viewport_height",760)
	config.set_value("display","window/stretch/mode","canvas_items")
	config.set_value("display","window/stretch/aspect","keep")
	config.set_value("rendering","renderer/rendering_method","gl_compatibility")
	config.set_value("rendering","environment/defaults/default_clear_color",Color("09151d"))
	var files := {"res://project.godot":config.encode_to_text().to_utf8_buffer(),
		"res://.godot/global_script_class_cache.cfg":"list=[]\n".to_utf8_buffer(),
		Bundle.MANIFEST:JSON.stringify(bundle.info).to_utf8_buffer()}
	files[PC.Music.INDEX]=FileAccess.get_file_as_bytes(PC.Music.index_path())
	for id in bundle.get("music",{}):
		if not PC.Music.fits(id,bundle.music[id]):
			return "Invalid music recording."
		files[PC.Music.path(id)]=bundle.music[id]
	for id in bundle.get("music_paths",{}):
		if not PC.Music.index().has(id) or pack.add_file(PC.Music.path(id),bundle.music_paths[id])!=OK:
			return "Could not include soundtrack recording "+id+"."
	files[Movies.INDEX]=FileAccess.get_file_as_bytes(Movies.index_path())
	for clip in bundle.get("films",{}):
		files[Movies.path(clip)]=bundle.films[clip]
	for clip in bundle.get("movie_paths",{}):
		if pack.add_file(Movies.path(clip),bundle.movie_paths[clip])!=OK:
			return "Could not include campaign movie "+clip+"."
	for entry in CORE:
		var src: String="res://"+entry
		if not FileAccess.file_exists(src):
			return "Editor installation is missing "+entry+"."
		files[src]=FileAccess.get_file_as_bytes(src)
	for leaf in Bundle.NOTICES:
		var src := notice_path(leaf)
		if not FileAccess.file_exists(src):
			return "Missing notice file "+leaf+"."
		files["res://notices/"+leaf]=FileAccess.get_file_as_bytes(src)
	for i in bundle.data.size():
		files[Bundle.record_path(i)]=bundle.data[i]
	for i in bundle.atlases.size():
		files[Bundle.atlas_path(i)]=bundle.atlases[i]
	for key in files:
		if files[key].is_empty() or pack.add_file_from_buffer(key,files[key])!=OK:
			return "Could not include "+key+" in the game."
	if pack.flush()!=OK:
		return "Could not finish the game data."
	return ""

static func append_file(dest: FileAccess,path: String) -> bool:
	var src := FileAccess.open(path,FileAccess.READ)
	if not src:
		return false
	var left := src.get_length()
	while left>0:
		var size := mini(CHUNK,left)
		var buf := src.get_buffer(size)
		if buf.size()!=size or not dest.store_buffer(buf):
			return false
		left-=size
	return true

static func embed(path: String,template: String,pck: String) -> String:
	var out := FileAccess.open(path,FileAccess.WRITE)
	if not out or not append_file(out,template):
		return "Could not copy the player. Check available disk space."
	while out.get_position()%8:
		if not out.store_8(0):
			return "Could not align the game data."
	var start := out.get_position()
	if not append_file(out,pck):
		return "Could not write the game data."
	var length := out.get_position()-start
	if not out.store_64(length) or not out.store_32(MAGIC):
		return "Could not finish the game file."
	out.close()
	var check := FileAccess.open(path,FileAccess.READ)
	if not check or check.get_length()!=start+length+12:
		return "The exported file is incomplete."
	check.seek(start)
	if check.get_32()!=MAGIC:
		return "Invalid embedded game data."
	check.seek_end(-12)
	if check.get_64()!=length or check.get_32()!=MAGIC:
		return "The game footer is incomplete."
	return ""

static func exists(path: String) -> bool:
	var parent := DirAccess.open(path.get_base_dir())
	return FileAccess.file_exists(path) or DirAccess.dir_exists_absolute(path) or (parent!=null and parent.is_link(path.get_file()))

static func build(folder: String,target: int,template: String,settings: Dictionary,projects: Array) -> Dictionary:
	if target not in [0,1] or not folder.is_absolute_path() or not DirAccess.dir_exists_absolute(folder):
		return {"error":"Choose an existing output folder and desktop target."}
	var payload := prepare(settings,projects,true,Bridge.pc_sources())
	if payload.has("error"):
		return payload
	var dest := folder.path_join(filename(payload.info.title,target))
	if exists(dest):
		return {"error":"Already exists. Choose a different title or folder.  "+dest}
	var issue := template_error(template,target)
	if issue!="":
		return {"error":issue}
	var stage := folder.path_join(".lw-export-%d-%d"%[OS.get_process_id(),Time.get_ticks_usec()])
	if DirAccess.make_dir_absolute(stage)!=OK:
		return {"error":"Choose a writable output folder."}
	var pck := stage.path_join("data.pck")
	var temp := stage.path_join("game.tmp")
	issue=make_pack(pck,payload)
	if issue=="":
		issue=embed(temp,template,pck)
	if issue=="" and target==1 and OS.get_name()!="Windows":
		if FileAccess.set_unix_permissions(temp,0x1ed)!=OK:
			issue="Cannot set Linux execute permissions in this folder."
	if issue=="" and (exists(dest) or DirAccess.rename_absolute(temp,dest)!=OK):
		issue="Could not publish the file. Choose a new output name or folder."
	for file in [temp,pck,stage]:
		DirAccess.remove_absolute(file)
	if issue!="":
		return {"error":issue}
	return {"path":dest,"maps":payload.info.maps.size(),"sha256":FileAccess.get_sha256(dest)}

# The installed editor can also package saved projects in non-interactive builds.
static func from_args(args: PackedStringArray) -> Dictionary:
	if args.size()==5 and args[0]=="--export-game" and args[1].to_lower() in ["windows","linux"]:
		var saved := game_project(args[4])
		if saved.has("error"):
			return saved
		var platform := 0 if args[1].to_lower()=="windows" else 1
		var player := default_template(platform) if args[2]=="auto" else args[2]
		return build(args[3],platform,player,menu_settings(saved.info),saved.projects)
	if args.size()==5 and args[0]=="--export-campaign" and args[1].to_lower() in ["windows","linux"]:
		var source := Bundle.Campaign.read(args[4],Bundle.Campaign.MAX_FILE)
		if source.get("version")!=1 or not source.get("settings") is Dictionary or not source.settings.has("campaign") or not source.get("projects") is Array:
			return {"error":"Choose a valid .lwcampaign file."}
		var platform := 0 if args[1].to_lower()=="windows" else 1
		var player := default_template(platform) if args[2]=="auto" else args[2]
		return build(args[3],platform,player,source.settings,source.projects)
	if not args.is_empty() and args[0]=="--export-campaign":
		return {"error":"Usage: --export-campaign windows|linux auto|TEMPLATE FOLDER FILE.lwcampaign"}
	if args.size()<6 or args.size()>5+Bundle.MAX_MAPS or args[1].to_lower() not in ["windows","linux"]:
		return {"error":"Usage: --export-game windows|linux auto|TEMPLATE FOLDER FILE.lwgame or FOLDER TITLE MAP.lwpc|MAP.lorewars [...]"}
	var target := 0 if args[1].to_lower()=="windows" else 1
	var template := default_template(target) if args[2]=="auto" else args[2]
	var projects := []
	for path in args.slice(5):
		var doc := read_project(path)
		if doc.is_empty():
			return {"error":"Invalid project: "+path}
		projects.append(doc)
	return build(args[3],target,template,Bundle.settings(args[4]),projects)
