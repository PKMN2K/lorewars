# SPDX-License-Identifier: MIT
# A portable library of PNG sheets. Clips reference stable object and sheet IDs.
# Never load an external path or instantiate a resource while reading a project.
extends RefCounted

const MAX_BYTES := 4*1024*1024
const MAX_PIXELS := 8*1024*1024
const SIDE := 2048
const MAX_FRAMES := 1024
const MAX_SHEETS := 128
const MAX_CLIPS := 4096
const STATES := {
	"unit":["idle","move","attack","death"],
	"building":["idle","construct","active","attack","death"],
	"weapon":["muzzle","impact"],
	"upgrade":["icon","complete"],
	"ability":["icon","cast","projectile","impact","buff"]
}
const LIMITS := {"object":[0,2147483646],"sheet":[1,2147483646],"cols":[1,1024],"rows":[1,1024],
	"first":[0,1023],"count":[1,1024],"fps":[1,24],"directions":[1,8],"scale":[10,400],"x":[-64,64],"y":[-64,64]}
var textures := {}
var bindings := {}
var library: Dictionary = {}

static func empty() -> Dictionary:
	return {"sheets":[],"clips":[]}

static func category(item: Dictionary) -> String:
	if item.has("steps"):
		return "ability"
	if item.has("role"):
		return "building" if item.role>=2 else "unit"
	return "upgrade" if item.has("researcher") else "weapon"

static func states(item: Dictionary) -> Array:
	return STATES[category(item)]

static func assign(doc: Dictionary,book: Dictionary) -> void:
	if book.sheets.is_empty():
		doc.erase("sprites")
	else:
		doc.sprites=book
	preload("res://project_features.gd").refresh(doc)

static func clip(book: Dictionary,id: int,state: String) -> Dictionary:
	for c in book.clips:
		if c.object==id and c.state==state:
			return c
	return {}

static func remove_object(doc: Dictionary,id: int) -> void:
	if doc.has("sprites"):
		doc.sprites.clips=doc.sprites.clips.filter(func(c): return c.object!=id)

static func copy_object(doc: Dictionary,from: int,to: int) -> void:
	if doc.has("sprites"):
		for c in doc.sprites.clips.duplicate():
			if c.object==from:
				var next: Dictionary=c.duplicate()
				next.object=to
				doc.sprites.clips.append(next)

static func make_clip(id: int,state: String,sheet: int,cols:=1,rows:=1) -> Dictionary:
	return {"object":id,"state":state,"sheet":sheet,"cols":cols,"rows":rows,"first":0,
		"count":cols*rows,"fps":8,"directions":1,"scale":100,"x":0,"y":0}

static func integer(n: Variant,low: int,high: int) -> bool:
	return (n is int or n is float) and n>=low and n<=high and n==int(n)

# Bound dimensions before asking the PNG decoder to allocate any pixels.
static func dimensions(data: PackedByteArray) -> Vector2i:
	if data.size()<33 or data.size()>MAX_BYTES or data.slice(0,16).hex_encode()!="89504e470d0a1a0a0000000d49484452":
		return Vector2i.ZERO
	var header := data.slice(16,24)
	header.reverse()
	var w := header.decode_u32(4)
	var h := header.decode_u32(0)
	return Vector2i(w,h) if w>=1 and w<=SIDE and h>=1 and h<=SIDE else Vector2i.ZERO

static func decode(data: PackedByteArray) -> Image:
	var size := dimensions(data)
	if size==Vector2i.ZERO:
		return null
	var img := Image.new()
	if img.load_png_from_buffer(data)!=OK or img.get_size()!=size:
		return null
	img.convert(Image.FORMAT_RGBA8)
	return img

static func grid_ok(c: Dictionary,size: Vector2i) -> bool:
	return c.directions in [1,4,8] and c.cols*c.rows<=MAX_FRAMES and size.x%c.cols==0 and size.y%c.rows==0 and c.first+c.count*c.directions<=c.cols*c.rows

# Normalize JSON into plain data and reject duplicate and dangling references.
static func validate(book: Variant,doc: Dictionary,scenario:=false) -> Dictionary:
	if not book is Dictionary or not book.get("sheets") is Array or not book.get("clips") is Array:
		return {}
	if book.sheets.is_empty() or book.sheets.size()>MAX_SHEETS or book.clips.size()>MAX_CLIPS:
		return {}
	var sizes := {}
	var out := empty()
	var bytes := 0
	var pixels := 0
	for s in book.sheets:
		if not s is Dictionary or not integer(s.get("id"),1,2147483646) or sizes.has(int(s.id)):
			return {}
		if not s.get("name") is String or s.name.length()>48 or s.name.strip_edges().is_empty() or not s.get("png") is String:
			return {}
		if s.png.length()>4*((MAX_BYTES+2)/3) or s.png.length()%4:
			return {}
		var data := Marshalls.base64_to_raw(s.png)
		var size := dimensions(data)
		bytes+=data.size()
		pixels+=size.x*size.y
		if bytes>MAX_BYTES or pixels>MAX_PIXELS or size==Vector2i.ZERO or decode(data)==null:
			return {}
		sizes[int(s.id)]=size
		out.sheets.append({"id":int(s.id),"name":s.name,"png":s.png})
	var objects := {}
	# CHK overlays reserve IDs 0..227 for the built-in roster. Custom
	# definitions begin at 65536. Ordinary projects retain their own IDs.
	if scenario:
		for kind in 228:
			objects[kind]=["idle","move","attack","construct","active","death"]
	for t in doc.types+doc.weapons+doc.upgrades+doc.get("abilities",[]):
		objects[t.id]=states(t)
	var seen := {}
	for row in book.clips:
		if not row is Dictionary or not row.get("state") is String:
			return {}
		var c := {"state":row.state}
		for k in LIMITS:
			if not integer(row.get(k),LIMITS[k][0],LIMITS[k][1]):
				return {}
			c[k]=int(row[k])
		if not sizes.has(c.sheet) or not c.state in objects.get(c.object,[]) or not grid_ok(c,sizes[c.sheet]):
			return {}
		var used: Dictionary=seen.get_or_add(c.object,{})
		if used.has(c.state):
			return {}
		used[c.state]=true
		out.clips.append(c)
	return out

# A multi-file import is one atomic operation. Preserve transparent margins.
static func read_files(paths: PackedStringArray) -> Dictionary:
	if paths.is_empty() or paths.size()>MAX_FRAMES:
		return {"error":"Select one sheet or up to 1,024 matching PNG frames."}
	var ordered := Array(paths)
	ordered.sort_custom(func(a,b): return a.get_file().naturalnocasecmp_to(b.get_file())<0)
	var output: Image
	var size := Vector2i.ZERO
	var cols := 1
	var rows := 1
	var total := 0
	for i in ordered.size():
		var file := FileAccess.open(ordered[i],FileAccess.READ)
		if file==null or file.get_length()>MAX_BYTES:
			return {"error":"Choose readable PNG files up to 4 MiB each."}
		total+=file.get_length()
		if total>MAX_BYTES*4:
			return {"error":"The selected PNG sequence exceeds 16 MiB."}
		var frame := decode(file.get_buffer(file.get_length()))
		file.close()
		if frame==null:
			return {"error":"Expected a PNG up to 2048 × 2048 pixels."}
		if i==0:
			size=frame.get_size()
			cols=mini(SIDE/size.x,ordered.size())
			rows=ceili(float(ordered.size())/cols)
			# Prefer an exact rectangle. The final row may have unused cells.
			while cols>1 and ordered.size() % cols and (cols-1)*(SIDE/size.y)>=ordered.size():
				cols-=1
				rows=ceili(float(ordered.size())/cols)
			if rows*size.y>SIDE or cols*rows>MAX_FRAMES:
				return {"error":"The sequence does not fit a 2048 × 2048 sheet."}
			output=Image.create(cols*size.x,rows*size.y,false,Image.FORMAT_RGBA8)
		if frame.get_size()!=size:
			return {"error":"Every PNG frame must have the same dimensions."}
		output.blit_rect(frame,Rect2i(Vector2i.ZERO,size),Vector2i(i%cols,i/cols)*size)
	var data := output.save_png_to_buffer()
	if data.is_empty() or data.size()>MAX_BYTES:
		return {"error":"The packed sheet exceeds the 4 MiB artwork budget."}
	return {"name":ordered[0].get_file().get_basename().left(48),"png":Marshalls.raw_to_base64(data),
		"cols":cols,"rows":rows,"count":ordered.size()}

func load_book(doc: Dictionary) -> void:
	var next: Dictionary=doc.get("sprites",{})
	if is_same(library,next):
		return
	library=next
	textures.clear()
	bindings.clear()
	for sheet in library.get("sheets",[]):
		var img := decode(Marshalls.base64_to_raw(sheet.png))
		if img!=null:
			textures[sheet.id]=ImageTexture.create_from_image(img)
	for c in library.get("clips",[]):
		bindings.get_or_add(c.object,{})[c.state]=c

func get_clip(id: int,state: String) -> Dictionary:
	return bindings.get(id,{}).get(state,{})

static func direction(v: Vector2i,n: int) -> int:
	return posmod(roundi(Vector2(v).angle()*n/TAU),n) if n>1 and v!=Vector2i.ZERO else 0

static func region(c: Dictionary,size: Vector2i,frame: int,heading: int) -> Rect2:
	var cell := Vector2i(size.x/c.cols,size.y/c.rows)
	var idx: int=c.first+posmod(heading,c.directions)*c.count+posmod(frame,c.count)
	return Rect2(Vector2i(idx%c.cols,idx/c.cols)*cell,cell)

static func duration(c: Dictionary) -> int:
	return ceili(c.count*24.0/c.fps) if not c.is_empty() else 0

static func frame_at(c: Dictionary,tick: int) -> int:
	return (maxi(0,tick)*c.fps/24)%c.count

func draw(canvas: CanvasItem,c: Dictionary,at: Vector2,tile: float,tick: int,facing:=Vector2i.RIGHT,tint:=Color.WHITE,icon:=false,clip_rect:=Rect2()) -> bool:
	if c.is_empty() or not textures.has(c.sheet):
		return false
	var texture: Texture2D=textures[c.sheet]
	var src := region(c,Vector2i(texture.get_size()),frame_at(c,tick),direction(facing,c.directions))
	var factor := tile/maxf(src.size.x,src.size.y)
	if not icon:
		factor*=c.scale/100.0
		at+=Vector2(c.x,c.y)*tile/32.0
	var extent := src.size*factor
	var dst := Rect2((at-extent*0.5).round(),extent)
	if clip_rect.has_area():
		var clipped := dst.intersection(clip_rect)
		if not clipped.has_area():
			return true
		src=Rect2(src.position+(clipped.position-dst.position)/factor,clipped.size/factor)
		dst=clipped
	canvas.draw_texture_rect_region(texture,dst,src,tint)
	return true
