class_name CustomLevel
extends RefCounted
# A level made in the Level Maker: its data, saving it, sharing it as a code or a file,
# and building it into a level chunk the game can play

const FOLDER := "user://levels/"
const SETTINGS := "user://level_maker.cfg"
const CODE_START := "SEL1-"            # level codes start with this
const FILE_EXT := "json"
const VERSION := 1

const TILESET := preload("res://Tileset/TestTilesBlue.tres")
const MAP_SCRIPT := preload("res://Scripts/UI/map.gd")
const TILE := 16.0
const LEVEL_SCALE := 0.8               # the same as the game's own chunks: Level (0.8) / TileMapLayer (3)
const TILEMAP_SCALE := 3.0
const CELL := TILE * LEVEL_SCALE * TILEMAP_SCALE   # one grid square in the world (38.4)

const DEFAULT_W := 160
const DEFAULT_H := 40
const MAX_W := 600
const MAX_H := 120

# Grid squares: what each letter is
const EMPTY := "."
const GROUND := "#"
const UP_LOW := "a"      # slope going up to the right, low half
const UP_HIGH := "b"     # and its high half
const DOWN_HIGH := "c"   # slope going down to the right, high half
const DOWN_LOW := "d"    # and its low half
const SLOPE_TILES := {"a": Vector2i(2, 3), "b": Vector2i(3, 3), "c": Vector2i(0, 3), "d": Vector2i(1, 3)}
const CUSTOM := "t"      # any tile from the tileset, picked by hand (its tile is in data.custom)
const LETTERS := [EMPTY, GROUND, UP_LOW, UP_HIGH, DOWN_HIGH, DOWN_LOW, CUSTOM]

# Things to place: scene, which part of the chunk it goes in, nudge from the square's centre (in squares)
const OBJECTS := {
	"rings": ["res://Scenes/Obstacles/Rings/ring_strand.tscn", "Rings", Vector2(0, 0)],
	"ring": ["res://Scenes/Obstacles/Rings/Rings.tscn", "Rings", Vector2(0, 0)],
	"loop2": ["res://Scenes/Obstacles/Loop/loop2.tscn", "Level", Vector2(0, 0)],
	"spring": ["res://Scenes/Obstacles/Spring/Spring.tscn", "Level", Vector2(0, 0.2)],
	"loop": ["res://Scenes/Obstacles/Loop/loop.tscn", "Level", Vector2(0, -4.33)],
	"pawn": ["res://Scenes/Obstacles/Enemies/enemy.tscn", "Enemies", Vector2(0, 0)],
	"flapper": ["res://Scenes/Obstacles/Enemies/enemyfly.tscn", "Enemies", Vector2(0, 0)],
	"rail": ["res://Scenes/Obstacles/Rail/Rail.tscn", "Rails", Vector2(0, 0)],
}
# Other scenes the game's own levels use that count as these
const SAME_AS := {"res://Templates/Enemy/Enemy_Ground.tscn": "pawn", "res://Templates/Enemy/Enemy_Flying.tscn": "flapper"}
# Settings kept from the game's own levels (a spring's push and angle)
const KEEP_PROPS := ["spring_velocity", "ignore_rotation", "independent_rotation", "force_player_roll"]


# The looks you can pick (the backgrounds are the ones listed in game_content.tres)
const STYLE_NAMES := {1: "Blue night", 2: "Warm sunset", 4: "Purple", 5: "Red dusk"}
const TILE_CHOICES := [[0, "Match background"], [1, "Blue night"], [2, "Warm sunset"], [4, "Purple"], [5, "Red dusk"],
	[-1, "Classic"], [-2, "Classic dark"], [-3, "Classic blue"], [-4, "Classic red"], [-5, "Classic white"]]

static func background_names() -> Array:
	var out := []
	for e in Content.data().level_backgrounds:
		out.append(STYLE_NAMES.get(int(e.style), e.scene.resource_path.get_file().get_basename() if e and e.scene else "Background"))
	return out


# The background this floor should have, if a Level Maker level picked one (-1: the floor's own)
static func floor_background() -> int:
	var d := {}
	if Test.maker_playing and not Test.maker_play.is_empty():
		d = Test.maker_play
	elif not Test.custom_run.is_empty():
		var levels := run_floor(Test.custom_run, Test.level)
		if not levels.is_empty():
			d = levels[0]
	return int(d.get("bg", -1))


# A new, blank level: flat ground along the bottom, start on the left, finish on the right
static func blank(level_name := "My Level") -> Dictionary:
	var rows := []
	for y in DEFAULT_H:
		rows.append((GROUND if y >= DEFAULT_H - 4 else EMPTY).repeat(DEFAULT_W))
	return {"v": VERSION, "name": level_name, "w": DEFAULT_W, "h": DEFAULT_H, "rows": rows,
		"objects": [], "start": [3, DEFAULT_H - 5], "goal": [DEFAULT_W - 4, DEFAULT_H - 5], "bg": -1, "tiles": 0, "custom": {}}


# --- Grid ---------------------------------------------------------------

static func cell(data: Dictionary, x: int, y: int) -> String:
	if y < 0 or y >= int(data.h) or x < 0 or x >= int(data.w):
		return EMPTY
	return str(data.rows[y])[x]


static func set_cell(data: Dictionary, x: int, y: int, what: String) -> void:
	if y < 0 or y >= int(data.h) or x < 0 or x >= int(data.w):
		return
	var row: String = data.rows[y]
	data.rows[y] = row.substr(0, x) + what + row.substr(x + 1)


static func solid(data: Dictionary, x: int, y: int) -> bool:
	if y >= int(data.h):
		return true   # below the bottom counts as ground, so the bottom row has no edge
	return cell(data, x, y) != EMPTY


# A hand-picked tile: [atlas x, atlas y, alternative (flips)]
static func set_custom(data: Dictionary, x: int, y: int, tile: Array) -> void:
	if not data.has("custom"):
		data.custom = {}
	data.custom["%d,%d" % [x, y]] = tile
	set_cell(data, x, y, CUSTOM)


static func custom_at(data: Dictionary, x: int, y: int) -> Array:
	return (data.get("custom", {}) as Dictionary).get("%d,%d" % [x, y], [2, 1, 0])


static func _paint_one(data: Dictionary, map: TileMapLayer, x: int, y: int) -> void:
	var c := cell(data, x, y)
	if c == EMPTY:
		map.erase_cell(Vector2i(x, y))
	elif c == CUSTOM:
		var t := custom_at(data, x, y)
		map.set_cell(Vector2i(x, y), 0, Vector2i(int(t[0]), int(t[1])), int(t[2]))
	else:
		map.set_cell(Vector2i(x, y), 0, tile_for(data, x, y))


# Which tile a ground square shows: the box's edges and corners where it meets the air
static func tile_for(data: Dictionary, x: int, y: int) -> Vector2i:
	var c := cell(data, x, y)
	if SLOPE_TILES.has(c):
		return SLOPE_TILES[c]
	var up := solid(data, x, y - 1)
	var down := solid(data, x, y + 1)
	var left := solid(data, x - 1, y) or x == 0
	var right := solid(data, x + 1, y) or x == int(data.w) - 1
	var col := 2 if (left and right) else (1 if not left else 3)
	var row := 1 if (up and down) else (0 if not up else 2)
	if left and right and not up:
		row = 0
	return Vector2i(col, row)


static func paint_tiles(data: Dictionary, map: TileMapLayer) -> void:
	map.clear()
	for y in int(data.h):
		var row: String = data.rows[y]
		for x in int(data.w):
			if row[x] != EMPTY:
				_paint_one(data, map, x, y)


# Repaint a square and its neighbours (their edges may have changed)
static func paint_around(data: Dictionary, map: TileMapLayer, x: int, y: int) -> void:
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			var cx := x + dx
			var cy := y + dy
			if cx < 0 or cy < 0 or cx >= int(data.w) or cy >= int(data.h):
				continue
			_paint_one(data, map, cx, cy)


# Squares to world, inside a chunk
static func to_world(c: Vector2) -> Vector2:
	return c * CELL


# --- Building a playable chunk -------------------------------------------

static func build(data: Dictionary, for_editor := false) -> Node2D:
	var root := Node2D.new()
	root.name = "CustomLevel"
	var level := Node2D.new()
	level.name = "Level"
	level.scale = Vector2.ONE * LEVEL_SCALE
	root.add_child(level)
	var map := TileMapLayer.new()
	map.name = "TileMapLayer"
	map.scale = Vector2.ONE * TILEMAP_SCALE
	map.tile_set = TILESET
	if not for_editor:
		map.set_script(MAP_SCRIPT)   # the game's own terrain dressing and minimap
		if int(data.get("tiles", 0)) != 0:
			map.set_meta("skin", int(data.tiles))
	level.add_child(map)
	paint_tiles(data, map)
	for part in ["Rings", "Enemies", "Rails"]:
		var n := Node2D.new()
		n.name = part
		root.add_child(n)
	add_objects(data, root)
	var start := Marker2D.new()
	start.name = "Start"
	start.position = to_world(Vector2(data.start[0] + 0.5, data.start[1] + 1))
	root.add_child(start)
	var end := Marker2D.new()
	end.name = "End"
	end.position = to_world(Vector2(data.goal[0] + 0.5, data.goal[1] + 1))
	root.add_child(end)
	_own(root, root)
	return root


static func add_objects(data: Dictionary, root: Node2D) -> Array:
	var made := []
	for o in data.objects:
		var n := make_object(o)
		if n == null:
			continue
		var info: Array = OBJECTS[o.t]
		var parent := root.get_node_or_null(str(info[1])) as Node2D
		if parent == null:
			parent = root
		parent.add_child(n)
		var at := to_world(Vector2(float(o.x) + 0.5, float(o.y) + 0.5) + info[2])   # in the level root's space
		n.position = at if parent == root else parent.transform.affine_inverse() * at
		made.append(n)
	return made


static func make_object(o: Dictionary) -> Node2D:
	if not OBJECTS.has(o.get("t", "")):
		return null
	var scene := load(OBJECTS[o.t][0]) as PackedScene
	if scene == null:
		return null
	var n := scene.instantiate() as Node2D
	if o.has("r"):
		n.rotation = float(o.r)
	if o.has("sc"):
		n.scale = Vector2(float(o.sc[0]), float(o.sc[1]))
	for k in (o.get("props", {}) as Dictionary):
		if k in KEEP_PROPS:
			var v = o.props[k]
			n.set(k, Vector2(v[0], v[1]) if v is Array else v)
	if o.t == "rail" and o.has("pts"):
		# the game's own curved rails: every point, in squares, from the first
		var c2 := Curve2D.new()
		for pt in o.pts:
			c2.add_point(to_world(Vector2(float(pt[0]) - float(o.x), float(pt[1]) - float(o.y))))
		(n as Path2D).curve = c2
	elif o.t == "rail":
		# a straight rail from where you started dragging to where you let go
		var c := Curve2D.new()
		c.add_point(Vector2.ZERO)
		c.add_point(to_world(Vector2(float(o.get("x2", o.x + 4)) - float(o.x), float(o.get("y2", o.y)) - float(o.y))))
		(n as Path2D).curve = c
	return n


# Owners, so it can be packed into a scene (instanced things keep their own insides)
static func _own(n: Node, root: Node) -> void:
	for c in n.get_children():
		c.owner = root
		if c.scene_file_path == "":
			_own(c, root)


static func pack(data: Dictionary) -> PackedScene:
	var root := build(data)
	var scene := PackedScene.new()
	scene.pack(root)
	root.free()
	return scene


# --- Checking a level --------------------------------------------------------

# Anything wrong with it, or ""
static func problem(data: Dictionary) -> String:
	if not _ground_near(data, int(data.start[0]), int(data.start[1])):
		return "The start needs ground under it."
	if not _ground_near(data, int(data.goal[0]), int(data.goal[1])):
		return "The finish needs ground under it."
	if int(data.goal[0]) <= int(data.start[0]):
		return "The finish has to be to the right of the start."
	return ""


static func _ground_near(data: Dictionary, x: int, y: int) -> bool:
	for dy in range(0, 3):
		if solid(data, x, y + dy) and y + dy < int(data.h):
			return true
	return false


# Fixes up data from a code or a file, or {} if it isn't a level
static func clean(d) -> Dictionary:
	if not (d is Dictionary) or not d.has("rows") or not d.has("w") or not d.has("h"):
		return {}
	var w := clampi(int(d.w), 8, MAX_W)
	var h := clampi(int(d.h), 8, MAX_H)
	var rows := []
	for y in h:
		var row := str(d.rows[y]) if y < (d.rows as Array).size() else ""
		var good := ""
		for x in w:
			var ch := row[x] if x < row.length() else EMPTY
			good += ch if ch in LETTERS else EMPTY
		rows.append(good)
	var objects := []
	for o in d.get("objects", []):
		if o is Dictionary and OBJECTS.has(str(o.get("t", ""))):
			var keep := {"t": str(o.t), "x": clampf(float(o.get("x", 0)), 0, w), "y": clampf(float(o.get("y", 0)), 0, h)}
			if o.has("x2"):
				keep.x2 = clampf(float(o.x2), 0, w)
				keep.y2 = clampf(float(o.y2), 0, h)
			if o.has("r"):
				keep.r = float(o.r)
			if o.get("sc") is Array and (o.sc as Array).size() == 2:
				keep.sc = [clampf(float(o.sc[0]), -8, 8), clampf(float(o.sc[1]), -8, 8)]
			if o.get("pts") is Array:
				keep.pts = (o.pts as Array).slice(0, 64).map(func(p): return [float(p[0]), float(p[1])] if p is Array and p.size() == 2 else [0.0, 0.0])
			if o.get("props") is Dictionary:
				var pr := {}
				for k in o.props:
					if k in KEEP_PROPS:
						pr[k] = o.props[k]
				keep.props = pr
			objects.append(keep)
	# hand-picked tiles: "x,y" -> [atlas x, atlas y, alternative]
	var custom := {}
	var src = d.get("custom", {})
	var list := []
	if src is Dictionary:
		for k in src:
			var xy := str(k).split(",")
			if xy.size() == 2 and src[k] is Array:
				list.append([int(xy[0]), int(xy[1])] + Array(src[k]))
	elif src is Array:
		list = src
	for e in list:
		if e is Array and e.size() >= 5:
			var cx := int(e[0])
			var cy := int(e[1])
			if cx >= 0 and cy >= 0 and cx < w and cy < h:
				custom["%d,%d" % [cx, cy]] = [clampi(int(e[2]), 0, 63), clampi(int(e[3]), 0, 255), clampi(int(e[4]), 0, 7)]
	for y in h:
		var row: String = rows[y]
		if row.contains(CUSTOM):
			for x in w:
				if row[x] == CUSTOM and not custom.has("%d,%d" % [x, y]):
					row = row.substr(0, x) + GROUND + row.substr(x + 1)
			rows[y] = row
	var start: Array = d.get("start", [3, h - 5])
	var goal: Array = d.get("goal", [w - 4, h - 5])
	return {"v": VERSION, "name": str(d.get("name", "Level")).substr(0, 40), "w": w, "h": h, "rows": rows, "custom": custom,
		"bg": clampi(int(d.get("bg", -1)), -1, 32), "tiles": clampi(int(d.get("tiles", 0)), -5, 8),
		"objects": objects, "start": [clampi(int(start[0]), 0, w - 1), clampi(int(start[1]), 0, h - 1)],
		"goal": [clampi(int(goal[0]), 0, w - 1), clampi(int(goal[1]), 0, h - 1)]}


static func _custom_list(custom: Dictionary) -> Array:
	var out := []
	for k in custom:
		var xy := str(k).split(",")
		out.append([int(xy[0]), int(xy[1])] + Array(custom[k]))
	return out


# SLOPES & CURVES: the tileset's own shapes (the ones the game's levels are drawn with), whole:
# [name, atlas rect (x, y, wide, tall)]
const SHAPES := [
	["Gentle up", Rect2i(2, 3, 2, 1)], ["Gentle down", Rect2i(0, 3, 2, 1)],
	["Steep up", Rect2i(5, 3, 1, 1)], ["Steep down", Rect2i(4, 3, 1, 1)],
	["Peak", Rect2i(4, 3, 2, 1)], ["Small hump", Rect2i(10, 7, 4, 1)], ["Sharp peak", Rect2i(14, 7, 2, 1)],
	["Shallow dip", Rect2i(4, 8, 12, 2)], ["Red ramp", Rect2i(0, 8, 4, 2)],
	["Valley", Rect2i(0, 11, 16, 5)], ["Curve down", Rect2i(0, 11, 8, 5)], ["Curve up", Rect2i(8, 11, 8, 5)],
	["Hill", Rect2i(0, 83, 16, 3)], ["Big hill", Rect2i(0, 86, 16, 5)],
	["Bowl", Rect2i(0, 76, 16, 7)], ["Bowl left", Rect2i(0, 76, 8, 7)], ["Bowl right", Rect2i(8, 76, 8, 7)],
	["Arch", Rect2i(0, 59, 16, 10)], ["Round platform", Rect2i(2, 47, 12, 12)],
	["Wall curve left", Rect2i(0, 16, 8, 16)], ["Wall curve right", Rect2i(8, 16, 8, 16)],
]


# A shape as a piece to stamp: its bottom left goes where you tap. Flipped: mirrored side to side
static func shape_piece(r: Rect2i, flip := false) -> Dictionary:
	var src := TILESET.get_source(0) as TileSetAtlasSource
	var d := {"w": r.size.x, "h": r.size.y, "rows": [], "custom": {}, "objects": [], "start": [0, r.size.y - 1]}
	for y in r.size.y:
		d.rows.append(EMPTY.repeat(r.size.x))
	for y in r.size.y:
		for x in r.size.x:
			var at := r.position + Vector2i(x, y)
			if not src.has_tile(at) or Rect2i(4, 69, 9, 12).has_point(at):
				continue   # (that's the palm tree and flower in the middle of the big circle, not ground)
			var tx := (r.size.x - 1 - x) if flip else x
			var alt := 1 if flip and src.has_alternative_tile(at, 1) else 0
			set_custom(d, tx, y, [at.x, at.y, alt])
	return d


# A part of a level: the squares from a to b (both included), with what's in them; its top left is its start
static func cut(data: Dictionary, a: Vector2i, b: Vector2i) -> Dictionary:
	var lo := Vector2i(clampi(mini(a.x, b.x), 0, int(data.w) - 1), clampi(mini(a.y, b.y), 0, int(data.h) - 1))
	var hi := Vector2i(clampi(maxi(a.x, b.x), 0, int(data.w) - 1), clampi(maxi(a.y, b.y), 0, int(data.h) - 1))
	var w := hi.x - lo.x + 1
	var h := hi.y - lo.y + 1
	var d := {"w": w, "h": h, "rows": [], "custom": {}, "objects": [], "start": [0, 0]}
	for y in h:
		d.rows.append(str(data.rows[lo.y + y]).substr(lo.x, w))
		for x in w:
			if cell(data, lo.x + x, lo.y + y) == CUSTOM:
				d.custom["%d,%d" % [x, y]] = custom_at(data, lo.x + x, lo.y + y).duplicate()
	for o in data.objects:
		if float(o.x) >= lo.x and float(o.x) < hi.x + 1 and float(o.y) >= lo.y and float(o.y) < hi.y + 1:
			var c: Dictionary = o.duplicate(true)
			c.x = float(c.x) - lo.x
			c.y = float(c.y) - lo.y
			if c.has("x2"):
				c.x2 = float(c.x2) - lo.x
				c.y2 = float(c.y2) - lo.y
			if c.has("pts"):
				c.pts = (c.pts as Array).map(func(p): return [float(p[0]) - lo.x, float(p[1]) - lo.y])
			d.objects.append(c)
	return d


# Empty the squares from a to b, and take out what's in them
static func clear_box(data: Dictionary, a: Vector2i, b: Vector2i, fill := EMPTY) -> void:
	var lo := Vector2i(mini(a.x, b.x), mini(a.y, b.y))
	var hi := Vector2i(maxi(a.x, b.x), maxi(a.y, b.y))
	for y in range(lo.y, hi.y + 1):
		for x in range(lo.x, hi.x + 1):
			if x >= 0 and y >= 0 and x < int(data.w) and y < int(data.h):
				set_cell(data, x, y, fill)
				(data.get("custom", {}) as Dictionary).erase("%d,%d" % [x, y])
	if fill == EMPTY:
		data.objects = data.objects.filter(func(o): return not (float(o.x) >= lo.x and float(o.x) < hi.x + 1 and float(o.y) >= lo.y and float(o.y) < hi.y + 1))


# How often each tile turns up in the game's own levels, most used first: [atlas x, atlas y, flips]
static var _used: Array = []
static func game_tiles() -> Array:
	if not _used.is_empty():
		return _used
	var count := {}
	for pc in game_pieces():
		var root: Node = (pc[1] as PackedScene).instantiate()
		var map := root.get_node_or_null("Level/TileMapLayer") as TileMapLayer
		if map:
			for c in map.get_used_cells():
				var k := [map.get_cell_atlas_coords(c).x, map.get_cell_atlas_coords(c).y, map.get_cell_alternative_tile(c)]
				count[k] = int(count.get(k, 0)) + 1
		root.free()
	_used = count.keys()
	_used.sort_custom(func(x, y): return count[x] > count[y])
	return _used


# --- The game's own levels, as pieces ---------------------------------------------------

# Every level piece the game has: [name, scene]
static func game_pieces() -> Array:
	var out := []
	for sc in Content.level_chunks():
		out.append([sc.resource_path.get_file().get_basename().replace("Chunk_", "Level "), sc])
	for sc in Content.sky_chunks():
		out.append([sc.resource_path.get_file().get_basename().replace("Chunk_", "Sky "), sc])
	return out


# One of the game's own level pieces, turned into Level Maker data (every tile and thing kept)
static func from_chunk(scene: PackedScene, margin_top := 6, margin_side := 2) -> Dictionary:
	var root := scene.instantiate() as Node2D
	if root == null:
		return {}
	var map := root.get_node_or_null("Level/TileMapLayer") as TileMapLayer
	if map == null:
		root.free()
		return {}
	var cells := map.get_used_cells()
	if cells.is_empty():
		root.free()
		return {}
	var lo := cells[0]
	var hi := cells[0]
	for c in cells:
		lo = Vector2i(mini(lo.x, c.x), mini(lo.y, c.y))
		hi = Vector2i(maxi(hi.x, c.x), maxi(hi.y, c.y))
	var shift := Vector2i(margin_side, margin_top) - lo
	var w := mini(hi.x - lo.x + 1 + margin_side * 2, MAX_W)
	var h := mini(hi.y - lo.y + 1 + margin_top + 1, MAX_H)
	var d := {"v": VERSION, "name": "Copy of " + scene.resource_path.get_file().get_basename(), "w": w, "h": h,
		"rows": [], "objects": [], "custom": {}, "bg": -1, "tiles": 0}
	for y in h:
		d.rows.append(EMPTY.repeat(w))
	for c in cells:
		var at := c + shift
		if at.x < w and at.y < h:
			set_custom(d, at.x, at.y, [map.get_cell_atlas_coords(c).x, map.get_cell_atlas_coords(c).y, map.get_cell_alternative_tile(c)])
	# from the piece's space to our squares
	var to_map := (_in_root(map) * Transform2D(0.0, Vector2.ONE * TILE, 0.0, Vector2.ZERO)).affine_inverse()
	var square := func(p: Vector2) -> Vector2: return to_map * p - Vector2(lo) + Vector2(margin_side, margin_top)
	for n in root.find_children("*", "Node2D", true, false):
		var path: String = n.scene_file_path
		var t := ""
		for k in OBJECTS:
			if OBJECTS[k][0] == path:
				t = k
		t = SAME_AS.get(path, t)
		if t == "" or not (n is Node2D):
			continue
		var xf := _in_root(n)
		var info: Array = OBJECTS[t]
		var at: Vector2 = square.call(xf.origin) - Vector2(0.5, 0.5) - info[2]
		var o := {"t": t, "x": snappedf(at.x, 0.01), "y": snappedf(at.y, 0.01)}
		if absf(xf.get_rotation()) > 0.001:
			o.r = snappedf(xf.get_rotation(), 0.0001)
		var parent_scale := LEVEL_SCALE if info[1] == "Level" else 1.0
		var sc: Vector2 = xf.get_scale() / parent_scale
		o.sc = [snappedf(sc.x, 0.001), snappedf(sc.y, 0.001)]
		var props := {}
		for k in KEEP_PROPS:
			if k in n:
				var v = n.get(k)
				props[k] = [v.x, v.y] if v is Vector2 else v
		if not props.is_empty():
			o.props = props
		if t == "rail" and (n as Path2D).curve:
			var pts := []
			var curve := (n as Path2D).curve
			for i in curve.point_count:
				var p: Vector2 = square.call(xf * curve.get_point_position(i))
				pts.append([snappedf(p.x, 0.01), snappedf(p.y, 0.01)])
			o.pts = pts
			o.x = pts[0][0]
			o.y = pts[0][1]
		d.objects.append(o)
	for m in [["Start", "start"], ["End", "goal"]]:
		var mk := root.get_node_or_null(m[0]) as Node2D
		if mk:
			var at: Vector2 = square.call(_in_root(mk).origin)
			var mx := clampi(floori(at.x), 0, w - 1)
			var my := clampi(floori(at.y) - 1, 0, h - 1)
			# sat on the ground right under it, so it joins up with the pieces either side
			for yy in range(maxi(my - 2, 0), h):
				if cell(d, mx, yy) != EMPTY:
					my = maxi(yy - 1, 0)
					break
			d[m[1]] = [mx, my]
		else:
			d[m[1]] = [margin_side, h - 2] if m[1] == "start" else [w - margin_side - 1, h - 2]
	root.free()
	return d


static func _in_root(n: Node) -> Transform2D:
	var xf := Transform2D.IDENTITY
	var at := n
	while at and at.get_parent() != null and at is Node2D and at.get_parent() is Node2D:
		xf = (at as Node2D).transform * xf
		at = at.get_parent()
		if at.get_parent() == null or not (at.get_parent() is Node2D):
			break
	return xf


# Put a piece into a level, its start at the square given (wider if it needs to be)
static func stamp(data: Dictionary, piece: Dictionary, at: Vector2i) -> void:
	var off := at - Vector2i(int(piece.start[0]), int(piece.start[1]))
	# taller if it needs to be: room above (everything moves down) and below
	if off.y < 0:
		var add := mini(-off.y, MAX_H - int(data.h))
		if add > 0:
			_add_rows_top(data, add)
			off.y += add
	var need_h := off.y + int(piece.h)
	if need_h > int(data.h):
		var more := mini(need_h, MAX_H) - int(data.h)
		for i in more:
			data.rows.append(EMPTY.repeat(int(data.w)))
		data.h = int(data.h) + more
	var need_w := off.x + int(piece.w)
	if need_w > int(data.w):
		var more := mini(need_w, MAX_W) - int(data.w)
		for y in int(data.h):
			data.rows[y] = str(data.rows[y]) + EMPTY.repeat(more)
		data.w = int(data.w) + more
	for y in int(piece.h):
		var row: String = piece.rows[y]
		for x in int(piece.w):
			var ch := row[x]
			if ch == EMPTY:
				continue
			var tx := x + off.x
			var ty := y + off.y
			if tx < 0 or ty < 0 or tx >= int(data.w) or ty >= int(data.h):
				continue
			if ch == CUSTOM:
				set_custom(data, tx, ty, custom_at(piece, x, y))
			else:
				set_cell(data, tx, ty, ch)
	for o in piece.objects:
		var c: Dictionary = o.duplicate(true)
		c.x = float(c.x) + off.x
		c.y = float(c.y) + off.y
		if c.has("x2"):
			c.x2 = float(c.x2) + off.x
			c.y2 = float(c.y2) + off.y
		if c.has("pts"):
			c.pts = (c.pts as Array).map(func(p): return [float(p[0]) + off.x, float(p[1]) + off.y])
		if c.x >= 0 and c.y >= 0 and c.x < int(data.w) and c.y < int(data.h):
			data.objects.append(c)


# Rows of air on top: everything in the level moves down
static func _add_rows_top(data: Dictionary, n: int) -> void:
	for i in n:
		data.rows.insert(0, EMPTY.repeat(int(data.w)))
	data.h = int(data.h) + n
	var moved := {}
	for k in data.get("custom", {}):
		var xy := str(k).split(",")
		moved["%d,%d" % [int(xy[0]), int(xy[1]) + n]] = data.custom[k]
	data.custom = moved
	data.start = [data.start[0], int(data.start[1]) + n]
	data.goal = [data.goal[0], int(data.goal[1]) + n]
	for o in data.objects:
		o.y = float(o.y) + n
		if o.has("y2"):
			o.y2 = float(o.y2) + n
		if o.has("pts"):
			o.pts = (o.pts as Array).map(func(p): return [p[0], float(p[1]) + n])


# --- Codes and files ---------------------------------------------------------

# The rows squashed: "12#3." is twelve ground then three air
static func _squash(rows: Array) -> Array:
	var out := []
	for row in rows:
		var s := ""
		var i := 0
		var r: String = row
		while i < r.length():
			var ch := r[i]
			var n := 1
			while i + n < r.length() and r[i + n] == ch:
				n += 1
			s += (str(n) if n > 1 else "") + ch
			i += n
		out.append(s)
	return out


static func _unsquash(rows: Array) -> Array:
	var out := []
	for row in rows:
		var s := ""
		var num := ""
		for ch in str(row):
			if ch >= "0" and ch <= "9":
				num += ch
			else:
				s += ch.repeat(int(num) if num != "" else 1)
				num = ""
		out.append(s)
	return out


static func to_json(data: Dictionary) -> String:
	var d := data.duplicate(true)
	d.rows = _squash(d.rows)
	d.custom = _custom_list(d.get("custom", {}))
	return JSON.stringify(d)


static func from_json(text: String) -> Dictionary:
	var d = JSON.parse_string(text)
	if not (d is Dictionary) or not d.has("rows"):
		return {}
	d.rows = _unsquash(d.rows)
	return clean(d)


static func to_code(data: Dictionary) -> String:
	var raw := to_json(data).to_utf8_buffer()
	var packed := raw.compress(FileAccess.COMPRESSION_DEFLATE)
	return CODE_START + str(raw.size()) + "-" + Marshalls.raw_to_base64(packed)


static func from_code(code: String) -> Dictionary:
	code = code.strip_edges().replace("\n", "").replace(" ", "")
	if not code.begins_with(CODE_START):
		return {}
	var rest := code.substr(CODE_START.length())
	var dash := rest.find("-")
	if dash < 0:
		return {}
	var size := int(rest.substr(0, dash))
	if size <= 0 or size > 2000000:
		return {}
	var packed := Marshalls.base64_to_raw(rest.substr(dash + 1))
	if packed.is_empty():
		return {}
	var raw := packed.decompress(size, FileAccess.COMPRESSION_DEFLATE)
	return from_json(raw.get_string_from_utf8())


# --- Your saved levels ---------------------------------------------------------

static func file_name(level_name: String) -> String:
	var n := level_name.validate_filename().strip_edges()
	return (n if n != "" else "Level") + "." + FILE_EXT


static func save(data: Dictionary) -> void:
	DirAccess.make_dir_recursive_absolute(FOLDER)
	var f := FileAccess.open(FOLDER + file_name(str(data.name)), FileAccess.WRITE)
	if f:
		f.store_string(to_json(data))
		f.close()


static func saved() -> Array:
	var out := []
	if not DirAccess.dir_exists_absolute(FOLDER):
		return out
	for f in DirAccess.get_files_at(FOLDER):
		if f.get_extension() == FILE_EXT:
			var d := from_json(FileAccess.get_file_as_string(FOLDER + f))
			if not d.is_empty():
				out.append(d)
	out.sort_custom(func(a, b): return str(a.name).naturalnocasecmp_to(str(b.name)) < 0)
	return out


static func delete(level_name: String) -> void:
	DirAccess.remove_absolute(FOLDER + file_name(level_name))


# Mixed into normal runs as floors
static func in_runs() -> bool:
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS)
	return bool(cfg.get_value("maker", "in_runs", false))


static func set_in_runs(on: bool) -> void:
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS)
	cfg.set_value("maker", "in_runs", on)
	cfg.save(SETTINGS)


static func run_scenes() -> Array[PackedScene]:
	var out: Array[PackedScene] = []
	if not in_runs():
		return out
	for d in saved():
		if problem(d) == "":
			out.append(pack(d))
	return out


# --- Your own runs ---------------------------------------------------------------
# A run is your levels in order, played as the normal floors of a whole run (the bosses, rest areas
# and Salvage stay the same). It needs at least one level for every normal floor of the story.
const RUN_FOLDER := "user://runs/"
const RUN_CODE_START := "SER1-"
const RUN_FLOORS := [2, 3, 5, 6, 7, 9, 10, 11, 13, 14, 15]   # the normal floors of the story run (1 is the training stage)

static func run_min() -> int:
	return RUN_FLOORS.size()


static func blank_run(run_name := "My Run") -> Dictionary:
	return {"v": VERSION, "name": run_name, "levels": []}


# Which of the run's levels make up this floor (more levels than floors: some floors get two, back to back)
static func run_floor(levels: Array, floor_number: int) -> Array:
	var i := RUN_FLOORS.find(floor_number)
	if i < 0 or levels.is_empty():
		return []
	var out := []
	for k in levels.size():
		if k % RUN_FLOORS.size() == i:
			out.append(levels[k])
	return out


static func run_problem(run: Dictionary) -> String:
	var n: int = (run.get("levels", []) as Array).size()
	if n < run_min():
		return str(TranslationServer.translate("A run needs at least %d levels (one for each floor of the story). It has %d.")) % [run_min(), n]
	for d in run.levels:
		var p := problem(d)
		if p != "":
			return "\"%s\": %s" % [d.name, p]
	return ""


static func run_to_json(run: Dictionary) -> String:
	var levels := []
	for d in run.levels:
		var c: Dictionary = d.duplicate(true)
		c.rows = _squash(c.rows)
		c.custom = _custom_list(c.get("custom", {}))
		levels.append(c)
	return JSON.stringify({"v": VERSION, "name": run.name, "levels": levels})


static func run_from_json(text: String) -> Dictionary:
	var d = JSON.parse_string(text)
	if not (d is Dictionary) or not (d.get("levels") is Array):
		return {}
	var levels := []
	for l in d.levels:
		if l is Dictionary and l.has("rows"):
			l.rows = _unsquash(l.rows)
			var c := clean(l)
			if not c.is_empty():
				levels.append(c)
	return {"v": VERSION, "name": str(d.get("name", "Run")).substr(0, 40), "levels": levels}


static func run_to_code(run: Dictionary) -> String:
	var raw := run_to_json(run).to_utf8_buffer()
	return RUN_CODE_START + str(raw.size()) + "-" + Marshalls.raw_to_base64(raw.compress(FileAccess.COMPRESSION_DEFLATE))


static func run_from_code(code: String) -> Dictionary:
	code = code.strip_edges().replace("\n", "").replace(" ", "")
	if not code.begins_with(RUN_CODE_START):
		return {}
	var rest := code.substr(RUN_CODE_START.length())
	var dash := rest.find("-")
	if dash < 0:
		return {}
	var size := int(rest.substr(0, dash))
	if size <= 0 or size > 20000000:
		return {}
	var packed := Marshalls.base64_to_raw(rest.substr(dash + 1))
	if packed.is_empty():
		return {}
	return run_from_json(packed.decompress(size, FileAccess.COMPRESSION_DEFLATE).get_string_from_utf8())


static func save_run(run: Dictionary) -> void:
	DirAccess.make_dir_recursive_absolute(RUN_FOLDER)
	var f := FileAccess.open(RUN_FOLDER + file_name(str(run.name)), FileAccess.WRITE)
	if f:
		f.store_string(run_to_json(run))
		f.close()


static func saved_runs() -> Array:
	var out := []
	if not DirAccess.dir_exists_absolute(RUN_FOLDER):
		return out
	for f in DirAccess.get_files_at(RUN_FOLDER):
		if f.get_extension() == FILE_EXT:
			var r := run_from_json(FileAccess.get_file_as_string(RUN_FOLDER + f))
			if not r.is_empty():
				out.append(r)
	out.sort_custom(func(a, b): return str(a.name).naturalnocasecmp_to(str(b.name)) < 0)
	return out


static func delete_run(run_name: String) -> void:
	DirAccess.remove_absolute(RUN_FOLDER + file_name(run_name))
