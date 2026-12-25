extends Node2D

# Chunk Scenes
@export var chunk_start: PackedScene = preload("res://Scenes/LevelChunks/Chunk_Start.tscn")
@export_file("*.tscn") var chunk_boss_final := "res://Scenes/LevelChunks/Chunk_FinalBoss.tscn"   ## loaded only when it comes up
@export var chunk_end: PackedScene = preload("res://Scenes/LevelChunks/Chunk_End.tscn")
@export_file("*.tscn") var chunk_rest := "res://Scenes/LevelChunks/Chunk_Rest.tscn"   ## loaded only when it comes up
@export_file("*.tscn") var chunk_finalrest := "res://Scenes/LevelChunks/Chunk_RestFinal.tscn"   ## loaded only when it comes up
@export_file("*.tscn") var chunk_tutorial := "res://Scenes/LevelChunks/Chunk_Tutorial.tscn"   ## Level 1 training stage, loaded only then

# Level chunks and boss fights come from res://game_content.tres
var level_chunks: Array[PackedScene] = []

# Miku
@export var miku_scene: PackedScene = preload("res://Scenes/Obstacles/Miku/miku.tscn")

## Flowery phase 2 arena, loaded when phase 1 finishes
@export var chunk_flowery_p2: PackedScene

## Testing a boss
@export var test_boss: PackedScene

# Settings

@export var first_chunk_offset := Vector2(500, 1000)
# Sky routes: pieces that go above a chunk
@export_range(0.0, 1.0) var sky_route_chance := 0.6   ## how often a chunk gets a sky route over it
@export var sky_route_gap := 14.0    ## clear space between a chunk's highest point
## Fewer rings: rings are kept in sets of 3, and no two sets closer than this
@export var ring_spacing := 300.0
## Size of the spring up to a sky route
@export var sky_spring_scale := 1.2
@export var sky_route_max_rise := 42.0   ## no sky route if it would be higher than this above the spring

# Runtime State
var chunks: Array[Node2D] = []
var sky_routes: Array[PackedScene] 
var last_end_position: Vector2
var last_chunk_scene: PackedScene = null
var end_spawned := false

var rng := RandomNumberGenerator.new()

# Persists across scene reloads: the last boss level whose rest area was already shown
static var rest_done_level := -1
static var boss_video_pending := false   # the boss's arrival video plays once, coming from the rest area

@export var minimap_path: NodePath = "CanvasLayer/Minimap"

# Ready
func _ready():
	Pause.current_scene = "Node2D"   # a boss floor sets "Boss" below
	preload("res://Scripts/Effects/warm_up.gd").run.call_deferred(get_tree())   # shaders and pictures ready before they're needed
	Test.note_floor(Test.level)
	var from_salvage := Test.back_from_salvage
	Test.back_from_salvage = false
	rng.randomize()
	if Net.online:
		# Online: every player generates the same floor
		rng.seed = Net.floor_seed()
		seed(rng.seed)
	if Test.level == 0 and not from_salvage:
		rest_done_level = -1  # new run, reset
		Test.salvage_done_level = -1
		Test.market_done_level = -1
		Test.clear_upgrades()
		Test.boss_rotation_order = []   # bosses shuffled fresh each run (not what was left of the last one)
		if Test.has_meta("coop_mvp"):
			Test.remove_meta("coop_mvp")   # co-op race wins / saves / steals, for this run
	else:
		pass   # (no more full meter / free shield every floor: shields are a number you have)
	Test.rest = false  # default; set to true only when a rest chunk spawns
	Test.in_rest_area = false   # set below for rest areas
	GlobalCanvasLayer.tricks = 0   # a combo doesn't carry into the next floor (it could summon 2011X there)
	Test.floor_done = false
	Test.pit_y = INF
	_set_pit.call_deferred()
	if test_boss:
		_spawn_single_chunk(test_boss)
		return
	if Test.boss_rotation_order.is_empty():
		Test.build_boss_rotation()
	level_chunks = Content.level_chunks()
	sky_routes = Content.sky_chunks()
	if Test.playtest_chunk:
		level_chunks = [Test.playtest_chunk]
		Test.playtest_chunk = null   # once; the next floors are normal
	elif not Test.maker_playing and not Net.online:
		level_chunks.append_array(CustomLevel.run_scenes())   # your Level Maker levels, if they're on for runs

	# Playing a level from the level maker: start, your level, the finish
	if Test.maker_playing and not Test.maker_play.is_empty():
		_spawn_start_chunk()
		var mine := CustomLevel.build(Test.maker_play)
		add_child(mine)
		mine.global_position += last_end_position - mine.get_node("Start").global_position
		last_end_position = mine.get_node("End").global_position
		chunks.append(mine)
		_spawn_end_chunk()
		_spawn_miku_on_ground.call_deferred()
		if minimap_path != NodePath() and has_node(minimap_path):
			var parts: Array[Node2D] = chunks.duplicate()
			get_node(minimap_path).build_map(parts)
		return

	if Test.boss_rush:
		_spawn_rush_boss()
	elif Test.level == 0:
		_spawn_rest_level()
	elif Test.level == 1:
		_spawn_tutorial()   # Level 1 is always the training stage
	elif Test.level % 4 == 0:
		_spawn_next_boss_level()
	elif not Test.custom_run.is_empty() and Test.level in CustomLevel.RUN_FLOORS:
		_spawn_run_floor()   # your own run: this floor is your level(s)
	else:
		_spawn_start_chunk()
		_spawn_middle_chunks()
		_spawn_end_chunk()
		_thin_rings()
		_spawn_miku_on_ground.call_deferred()
		if Test.playtest_enemy:
			_spawn_playtest_enemies(Test.playtest_enemy)
			Test.playtest_enemy = null

	if minimap_path != NodePath() and has_node(minimap_path):
		var parts: Array[Node2D] = chunks.duplicate()
		for c in get_children():
			if c is Node2D and c.name.begins_with("SkyRoute"):
				parts.append(c)   # sky routes aren't chunks, but they're part of the floor
		get_node(minimap_path).build_map(parts)


# Below the lowest ground of the floor is a bottomless pit
const PIT_BELOW := 700.0

func _set_pit() -> void:
	var lowest := -INF
	for layer in find_children("*", "TileMapLayer", true, false):
		var used: Rect2i = layer.get_used_rect()
		if used.size == Vector2i.ZERO:
			continue
		var r: Rect2 = layer.get_global_transform() * Rect2(Vector2(used.position * layer.tile_set.tile_size), Vector2(used.size * layer.tile_set.tile_size))
		lowest = maxf(lowest, r.end.y)
	if lowest > -INF:
		Test.pit_y = lowest + PIT_BELOW


# The Sonic Escape panel's Play on an enemy
func _spawn_playtest_enemies(scene: PackedScene) -> void:
	if chunks.size() < 2:
		return
	var from: Vector2 = chunks[0].get_node("End").global_position
	for i in 4:
		var enemy: Node2D = scene.instantiate()
		chunks[1].add_child(enemy)
		enemy.global_position = from + Vector2(350 + 300 * i, -160)

# YOUR OWN RUN: the start piece, your level(s) for this floor, the finish
func _spawn_run_floor() -> void:
	_spawn_start_chunk()
	for d in CustomLevel.run_floor(Test.custom_run, Test.level):
		var mine := CustomLevel.build(d)
		add_child(mine)
		mine.global_position += last_end_position - mine.get_node("Start").global_position
		last_end_position = mine.get_node("End").global_position
		chunks.append(mine)
	_spawn_end_chunk()
	_thin_rings()
	_spawn_miku_on_ground.call_deferred()


# BOSS RUSH: easiest to hardest, a rest area before each one (like Kirby's), then Neo Metal Sonic and Super Silver
func _spawn_rush_boss() -> void:
	var rotation := Test.rush_bosses()
	if Test.level == 0:
		Test.start_boss_rush()   # Restart Run in a boss rush starts the rush again
	elif Test.level % 4 != 0:
		Test.rush_step += 1      # beat one (the floor went up by one): the next
	elif Test.level == 20:
		Test.rush_step = rotation.size() + 1
	# the floor it's on: the rotation bosses on RUSH_FLOOR, then 16 (Neo Metal Sonic) and 20 (the final boss)
	if Test.rush_step < rotation.size():
		Test.level = Test.RUSH_FLOOR
	elif Test.rush_step == rotation.size():
		Test.level = 16
	else:
		Test.level = 20
	# a rest area first, every time
	if Test.rush_rested != Test.rush_step:
		Test.rush_rested = Test.rush_step
		rest_done_level = Test.level
		Test.in_rest_area = true
		Test.rest = true   # its goal comes back to this floor, for the boss
		_spawn_single_chunk(load(chunk_finalrest if Test.level == 20 else chunk_rest))
		return
	rest_done_level = Test.level
	boss_video_pending = true
	if Test.rush_step < rotation.size():
		var e: BossEntry = rotation[Test.rush_step]
		Test.rest = false
		Pause.current_scene = "Boss"
		_add_boss_miku(_spawn_single_chunk(e.arena))
		return
	_spawn_next_boss_level()   # Neo Metal Sonic, then the final boss, the way the run does them


# Boss Rotation
func _spawn_next_boss_level():
	# Level 24 is the rest after the final boss; its goal proceeds normally
	if Test.level == 24:
		Test.in_rest_area = true
		_spawn_single_chunk(load(chunk_rest))
		Test.rest = false
		return

	# First visit to a boss level: spawn the rest area.
	# Its goal should reload the level WITHOUT incrementing Test.level (see Test.rest below).
	if rest_done_level != Test.level:
		rest_done_level = Test.level
		Test.in_rest_area = true
		boss_video_pending = true
		if Test.level == 20:
			Test.rest = true
			_spawn_single_chunk(load(chunk_finalrest))	
		else:
			Test.rest = true
			_spawn_single_chunk(load(chunk_rest))
		return

	# Second visit (after the rest goal reloaded the level): spawn the boss
	Test.rest = false
	Pause.current_scene = "Boss"

	if Test.level % 20 == 0:
		_add_boss_miku(_spawn_single_chunk(load(chunk_boss_final)))
		return

	if Test.playtest_arena:
		_add_boss_miku(_spawn_single_chunk(Test.playtest_arena))
		Test.playtest_arena = null   # once; the next floors are normal
		return
	var bosses := Content.bosses()
	# A boss that owns this floor (Neo Metal Sonic on 16) always comes here
	for e in bosses:
		# (carrying on after the run: it comes back on the same floor of every 20, Neo Metal Sonic on 36, 56...)
		if e.only_floor > 0 and (e.only_floor == Test.level or (Test.level > 20 and Test.level % 20 == e.only_floor % 20)):
			_add_boss_miku(_spawn_single_chunk(e.arena))
			return
	if Test.boss_rotation_order.is_empty():
		Test.build_boss_rotation()
	# The next boss in the order that's allowed this early (some only come after level 8),
	# leaving out the ones that own a floor of their own
	var pick := -1
	for i in Test.boss_rotation_order.size():
		var e: BossEntry = bosses[Test.boss_rotation_order[i] % bosses.size()]
		if e.only_floor == 0 and Test.level > e.after_level:
			pick = i
			break
	if pick < 0:
		# none left in the rotation that's allowed this early: shuffle again and take one that is
		# (never a boss before its floor - the Deltarune fight, Surge: after level 8)
		Test.build_boss_rotation()
		for i in Test.boss_rotation_order.size():
			var e2: BossEntry = bosses[Test.boss_rotation_order[i] % bosses.size()]
			if e2.only_floor == 0 and Test.level > e2.after_level:
				pick = i
				break
	if pick < 0:
		# still nothing allowed: the one that unlocks earliest
		var best := INF
		for i in Test.boss_rotation_order.size():
			var e3: BossEntry = bosses[Test.boss_rotation_order[i] % bosses.size()]
			if e3.only_floor == 0 and e3.after_level < best:
				best = e3.after_level
				pick = i
		pick = maxi(pick, 0)
	var index: int = Test.boss_rotation_order.pop_at(pick)
	var boss_chunk := _spawn_single_chunk(bosses[index % bosses.size()].arena)
	_add_boss_miku(boss_chunk)

# After level 8, a Miku drops into boss arenas
func _add_boss_miku(chunk: Node) -> void:
	if Test.level <= 8 or chunk == null or chunk.has_meta("no_miku"):
		return
	var watcher = preload("res://Scripts/Level/boss_miku.gd").new()
	watcher.name = "BossMiku"
	watcher.setup(self, chunk)
	add_child(watcher)

# Spawns one chunk as the entire level
func _spawn_single_chunk(scene: PackedScene) -> Node:
	Test.rest = true
	var chunk := scene.instantiate()
	add_child(chunk)
	var start = chunk.get_node("Start").global_position
	chunk.global_position = first_chunk_offset - start
	last_end_position = chunk.get_node("End").global_position
	chunks.append(chunk)
	end_spawned = true
	for n in chunk.find_children("*", "", true, false):
		if n.has_signal("phase1_finished"):
			n.phase1_finished.connect(_swap_to_phase2.bind(chunk, n), CONNECT_ONE_SHOT | CONNECT_DEFERRED)
	return chunk

# Replaces the phase 1 arena with the phase 2 one
func _swap_to_phase2(hp: int, old_chunk: Node, old_boss: Node) -> void:
	# The boss can say which chunk comes next (Fun Gang: Chainsaw Man); Flowery's is set here
	var next: PackedScene = old_boss.get("phase2_chunk") if old_boss.get("phase2_chunk") is PackedScene else chunk_flowery_p2
	if next == null:
		push_error("chunk_flowery_p2 is not set on the level generator")
		# Don't hang on phase 1's white screen: bring everyone back and end the fight
		if old_boss.has_method("_unfreeze_players"):
			old_boss._unfreeze_players()
		Net.revive_all()
		old_boss.end.emit()
		return

	# Our own white screen, since phase 1's disappears with it
	var layer := CanvasLayer.new()
	layer.layer = 95
	add_child(layer)
	var white := ColorRect.new()
	white.color = Color.WHITE
	layer.add_child(white)
	white.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	if old_boss.has_method("_unfreeze_players"):
		old_boss._unfreeze_players()

	var watcher := get_node_or_null("BossMiku")
	if watcher:
		remove_child(watcher)
		watcher.queue_free()

	# Remove the old chunk BEFORE adding the new one
	var index := chunks.find(old_chunk)
	chunks.erase(old_chunk)
	remove_child(old_chunk)
	old_chunk.queue_free()

	var chunk := _spawn_single_chunk(next)
	chunks.erase(chunk)
	chunks.insert(maxi(index, 0), chunk)

	# Phase 2 starts with everyone alive again (online: players who died in phase 1 stop spectating)
	Net.revive_all()

	var start: Vector2 = chunk.get_node("Start").global_position
	var i := 0
	for p in get_tree().get_nodes_in_group("all_characters"):
		if p is Node2D and not p.is_queued_for_deletion() and not str(p.name).begins_with("OnlinePlayer"):
			p.global_position = start + Vector2(-60.0 * i, 0.0)
			if p is CharacterBody2D:
				p.velocity = Vector2.ZERO
			i += 1

	var video_state := {"ready": true}
	for n in chunk.find_children("*", "", true, false):
		if n.has_method("setup_from_phase1"):
			if n.has_signal("video_ready"):
				video_state.ready = false
				n.video_ready.connect(func(): video_state.ready = true, CONNECT_ONE_SHOT)
			n.setup_from_phase1(hp)
			n.begin_fight()

	_add_boss_miku(chunk)
	_set_pit.call_deferred()

	# The white stays up until phase 2's video is on screen (3 s at most, so it can never hang)
	var waited := 0.0
	while not video_state.ready and waited < 3.0 and is_inside_tree():
		await get_tree().process_frame
		waited += get_process_delta_time()

	var fade := white.create_tween()
	fade.tween_property(white, "modulate:a", 0.0, 0.6)
	fade.tween_callback(layer.queue_free)


# The training stage, followed by the normal goal chunk
func _spawn_tutorial():
	var chunk := (load(chunk_tutorial) as PackedScene).instantiate()
	add_child(chunk)
	var start = chunk.get_node("Start").global_position
	chunk.global_position = first_chunk_offset - start
	last_end_position = chunk.get_node("End").global_position
	chunks.append(chunk)
	_spawn_end_chunk()

# Chunk Spawning Functions
func _spawn_rest_level():
	Test.in_rest_area = true
	_spawn_single_chunk(load(chunk_rest))
	Test.rest = false

func _spawn_start_chunk():
	var chunk := chunk_start.instantiate()
	add_child(chunk)
	var start = chunk.get_node("Start").global_position
	chunk.global_position = first_chunk_offset - start
	last_end_position = chunk.get_node("End").global_position
	chunks.append(chunk)

func _spawn_middle_chunks():
	for i in range(Content.data().chunks_per_floor - 2):
		_spawn_next_chunk()

	var sky := 0
	for i in range(1, chunks.size()):
		if rng.randf() < sky_route_chance and _add_sky_route(chunks[i], sky):
			sky += 1


# Fewer rings: going along in order
func _thin_rings() -> void:
	if ring_spacing <= 0.0:
		return
	var sets: Array = []   # each one 3 rings
	var loose: Array = []
	for n in find_children("*", "CharacterBody2D", true, false):
		if not n.scene_file_path.ends_with("Rings.tscn"):
			continue
		var p: Node = n.get_parent()
		if p.scene_file_path.ends_with("ring_strand.tscn"):
			if p.get_child(0) == n:
				var own: Array = []
				for c in p.get_children():
					if c.scene_file_path.ends_with("Rings.tscn"):
						own.append(c)
				sets.append(own)
		else:
			loose.append(n)
	# Loose rings: join the ones next to each other into lines
	var line_of := {}
	var lines: Array = []
	for r in loose:
		if line_of.has(r):
			continue
		var line: Array = [r]
		line_of[r] = true
		var i := 0
		while i < line.size():
			for o in loose:
				if not line_of.has(o) and o.global_position.distance_to(line[i].global_position) < RING_LINK:
					line_of[o] = true
					line.append(o)
			i += 1
		lines.append(line)
	for line in lines:
		_order_line(line)
		var k := 0
		while k + 3 <= line.size():
			sets.append(line.slice(k, k + 3))
			k += 3
		for left in line.slice(k):   # 1 or 2 left over
			_drop_ring(left)
	var centre := func(grp: Array) -> Vector2:
		return (grp[0].global_position + grp[1].global_position + grp[2].global_position) / 3.0
	sets.sort_custom(func(a, b): return centre.call(a).x < centre.call(b).x)
	var kept: Array[Vector2] = []
	var gap2 := ring_spacing * ring_spacing
	for grp in sets:
		var at: Vector2 = centre.call(grp)
		var close := false
		for i in range(kept.size() - 1, -1, -1):
			if at.x - kept[i].x > ring_spacing:
				break
			if at.distance_squared_to(kept[i]) < gap2:
				close = true
				break
		if close:
			for r in grp:
				_drop_ring(r)
		else:
			kept.append(at)

const RING_LINK := 130.0   # rings closer than this are in the same line

# Put a line of rings in order from one end to the other
func _order_line(line: Array) -> void:
	if line.size() < 3:
		return
	var end: Node = line[0]
	for r in line:   # the ring furthest from any ring is an end
		if r.global_position.distance_squared_to(line[0].global_position) > end.global_position.distance_squared_to(line[0].global_position):
			end = r
	var rest := line.duplicate()
	rest.erase(end)
	line.clear()
	line.append(end)
	while not rest.is_empty():
		var last: Vector2 = line[-1].global_position
		var best: Node = rest[0]
		for r in rest:
			if r.global_position.distance_squared_to(last) < best.global_position.distance_squared_to(last):
				best = r
		rest.erase(best)
		line.append(best)

func _drop_ring(r: Node) -> void:
	r.get_parent().remove_child(r)
	r.queue_free()


const TILE := 38.4   # a chunk tile in world pixels

# Every solid tile of a chunk
func _chunk_solids(chunk: Node, with_rails := true) -> Array:
	var out := []
	for tm in chunk.find_children("*", "TileMapLayer", true, false):
		if not tm.collision_enabled:
			continue
		var half: Vector2 = tm.global_transform.get_scale() * 8.0
		for cell in tm.get_used_cells():
			var td: TileData = tm.get_cell_tile_data(cell)
			if td == null or td.get_collision_polygons_count(0) == 0:
				continue
			var c: Vector2 = tm.to_global(tm.map_to_local(cell))
			out.append(Rect2(c - half, half * 2.0))
	if with_rails:
		# How high the chunk's springs throw you counts as part of it too
		for sp in chunk.find_children("*", "", true, false):
			var v = sp.get("spring_velocity")
			if v is Vector2 and v.y < 0.0 and sp is Node2D:
				var apex: float = v.y * v.y / (2.0 * 2080.0)
				out.append(Rect2(sp.global_position - Vector2(TILE, apex), Vector2(2.0 * TILE, apex)))
		for rail in chunk.find_children("*", "Path2D", true, false):
			for q in rail.curve.get_baked_points():
				out.append(Rect2(rail.to_global(q) - Vector2(4, 4), Vector2(8, 8)))
	return out


# How long a sky route is, Start to End
var _sky_lengths := {}
func _sky_length(sc: PackedScene) -> float:
	if _sky_lengths.has(sc):
		return _sky_lengths[sc]
	var state := sc.get_state()
	var at := {}
	for i in state.get_node_count():
		var n := str(state.get_node_name(i))
		if n in ["Start", "End"]:
			for k in state.get_node_property_count(i):
				if state.get_node_property_name(i, k) == "position":
					at[n] = state.get_node_property_value(i, k)
	var length: float = (at.get("End", Vector2.ZERO) - at.get("Start", Vector2.ZERO)).x
	_sky_lengths[sc] = length
	return length


func _add_sky_route(base: Node2D, index: int) -> bool:
	if sky_routes.is_empty() or not base.has_node("Start") or not base.has_node("End"):
		return false
	var bs: Vector2 = base.get_node("Start").global_position
	var be: Vector2 = base.get_node("End").global_position
	var room := be.x - bs.x
	# The longest sky routes that fit, then one of them at random
	var fits := []
	for sc in sky_routes:
		var length := _sky_length(sc)
		if length + 12.0 * TILE <= room:
			fits.append([sc, length])
	if fits.is_empty():
		return false
	var pick: Array = fits[rng.randi_range(0, fits.size() - 1)]
	var length: float = pick[1]
	var solids := _chunk_solids(base)
	var ground := _chunk_solids(base, false)
	# The spring: somewhere in the first part of the chunk with ground under it
	for k in range(int(room * 0.4 / (2.0 * TILE))):
		var sx := bs.x + (2.5 + 2.0 * k) * TILE
		var floor_y := INF
		for r in ground:
			if r.position.x <= sx and r.end.x >= sx:
				floor_y = minf(floor_y, r.position.y)
		if floor_y == INF or not _flat(ground, sx, floor_y):
			continue
		var top := floor_y
		for r in solids:
			if r.end.x >= sx - TILE and r.position.x <= sx + 20.0 * TILE + length:
				top = minf(top, r.position.y)
		var sky_y := minf(top - sky_route_gap * TILE, floor_y - 10.0 * TILE)
		var rise := floor_y - sky_y
		if rise > sky_route_max_rise * TILE:
			continue
		var land_x := sx + maxf(8.0 * TILE, rise * 0.5)
		if land_x + length > be.x:
			break
		var clear := true
		for r in solids:
			if r.end.x >= sx - TILE and r.position.x <= land_x and r.end.y > sky_y and r.position.y < floor_y - 2.0:
				clear = false
				break
		if clear:
			_place_sky_route(pick[0], index, sx, floor_y, land_x, sky_y)
			return true
	return false


# Level ground either side
func _flat(ground: Array, x: float, y: float) -> bool:
	for dx in [-3.0 * TILE, -1.5 * TILE, 1.5 * TILE, 3.0 * TILE]:
		var top := INF
		for r in ground:
			if r.position.x <= x + dx and r.end.x >= x + dx:
				top = minf(top, r.position.y)
		if absf(top - y) > 2.0:
			return false
	return true


func _place_sky_route(scene: PackedScene, index: int, sx: float, floor_y: float, land_x: float, sky_y: float) -> void:
	var rise := floor_y - sky_y
	var route: Node2D = scene.instantiate()
	route.name = "SkyRoute%d" % index
	add_child(route)
	route.global_position += Vector2(land_x, sky_y) - route.get_node("Start").global_position
	# Up and over the edge of its first island
	var g := 2080.0
	var vy := sqrt(2.0 * g * (rise + 2.5 * TILE))
	var t_h := (vy - sqrt(vy * vy - 2.0 * g * rise)) / g
	var dist := land_x - sx
	var held_extra := 0.5 * 330.0 * t_h * t_h
	var vx := (dist - 50.0 - held_extra) / t_h
	var spring: Node2D = preload("res://Scenes/Obstacles/Spring/Spring.tscn").instantiate()
	spring.name = "SkySpring"
	spring.scale = Vector2.ONE * sky_spring_scale
	spring.set("spring_velocity", Vector2(vx, -vy))
	spring.set("show_arc", false)
	route.add_child(spring)
	spring.global_position = Vector2(sx, floor_y - 18.0 * sky_spring_scale)   # its bottom on the ground


func _spawn_next_chunk():
	if end_spawned:
		return
	var chunk_scene := _pick_random_chunk()
	var chunk := chunk_scene.instantiate()
	add_child(chunk)
	var start = chunk.get_node("Start").global_position
	chunk.global_position += last_end_position - start
	last_end_position = chunk.get_node("End").global_position
	chunks.append(chunk)

func _pick_random_chunk() -> PackedScene:
	if last_chunk_scene != null and level_chunks.size() > 1:
		level_chunks.erase(last_chunk_scene)
	var chosen = level_chunks[rng.randi_range(0, level_chunks.size() - 1)]
	last_chunk_scene = chosen
	return chosen

func _spawn_end_chunk():
	var chunk := chunk_end.instantiate()
	add_child(chunk)
	var start = chunk.get_node("Start").global_position
	chunk.global_position += last_end_position - start
	last_end_position = chunk.get_node("End").global_position
	chunks.append(chunk)
	end_spawned = true

# Miku Spawn Function
func _spawn_miku_on_ground():
	var spawned = false
	# Always Miku here, OCs are for rest areas and boss fights
	var miku = preload("res://Scripts/Effects/miku_saved.gd").rescue_scene(miku_scene, Net.shared_rng("ground_miku") if Net.online else rng, false).instantiate()
	add_child(miku)
	_wait_for_pickup(miku)
	miku.scale = Vector2(125, 125)

	var valid_chunks := []
	if chunks.size() <= 2:
		print("Not enough chunks to spawn Miku")
		miku.global_position = first_chunk_offset
		return
	for i in range(1, chunks.size() - 1):
		valid_chunks.append(chunks[i])

	var player_start_pos = chunks[0].get_node("Start").global_position
	var min_distance := 100

	var attempts := 1000
	while attempts > 0:
		attempts -= 1
		var chunk = valid_chunks[rng.randi_range(0, valid_chunks.size() - 1)]
		var layers = chunk.find_children("*", "TileMapLayer", true, false)
		# A chunk's own ground first
		var main_layer = chunk.get_node_or_null("Level/TileMapLayer")
		if main_layer and rng.randi_range(1, 100) <= 99:
			var only: Array[Node] = [main_layer]
			layers = only
		var target_layers: Array[Node] = []
		var roll = rng.randi_range(1, 100)

		if roll <= 99:
			if layers.size() > 3:
				target_layers = [layers[3]]
		else:
			if layers.size() > 0:
				target_layers.append(layers[0])
			if layers.size() > 1:
				target_layers.append(layers[1])
			target_layers.shuffle()
		if target_layers.is_empty() or target_layers[0].get_used_cells().is_empty():
			target_layers = layers

		for layer in target_layers:
			if layer is TileMapLayer:
				var tilemap := layer as TileMapLayer
				var used = tilemap.get_used_cells()
				if used.is_empty():
					print("used var is empty")
					continue
				var cell = used[rng.randi_range(0, used.size() - 1)]
				var above = cell + Vector2i(0, -1)
				if tilemap.get_cell_source_id(above) == -1:
					var world_pos = tilemap.to_global(tilemap.map_to_local(cell))
					world_pos += Vector2(0, -32 * miku.scale.y)
					if world_pos.distance_to(player_start_pos) >= min_distance:
						miku.global_position = world_pos
						spawned = true
						return

	if(spawned == false):
		print("Failed to spawn Miku in middle chunks far from player")
		miku.global_position = first_chunk_offset


# Picking Miku up: spawns the elevator and the arrow to it
const PICKUP_DISTANCE := 60.0   # match this to Miku's pickup range

func _wait_for_pickup(miku: Node2D) -> void:
	while is_inside_tree() and is_instance_valid(miku):
		await get_tree().physics_frame
		if not is_instance_valid(miku):
			return
		for p in get_tree().get_nodes_in_group("all_characters"):
			if p is Node2D and p.global_position.distance_to(miku.global_position) < PICKUP_DISTANCE:
				_spawn_white_square()
				if not str(p.name).begins_with("OnlinePlayer"):   # only on your own screen
					_run_elevator_arrow(p, miku)
				return


# The elevator (a white square for now)
const SQUARE_SIZE := Vector2(100, 200)

func _spawn_white_square() -> void:
	if not is_inside_tree() or chunks.size() < 3:
		return   # the level is closing, or there are no middle chunks
	# Online: same spot for every player
	var r: RandomNumberGenerator = Net.shared_rng("white_square") if Net.online else rng

	var indices: Array = range(1, chunks.size() - 1)   # skip the start and end chunks
	while not indices.is_empty():
		var chunk := chunks[indices.pop_at(r.randi_range(0, indices.size() - 1))]
		var solids := _chunk_solids(chunk, false)
		var candidates := solids.duplicate()
		while not candidates.is_empty():
			var tile: Rect2 = candidates.pop_at(r.randi_range(0, candidates.size() - 1))
			var spot := Vector2(tile.get_center().x, tile.position.y)   # top of this tile
			if not _square_fits(solids, spot):
				continue
			var left := _floor_y(spot + Vector2(-SQUARE_SIZE.x / 2.0 + 1.0, 0))
			var middle := _floor_y(spot)
			var right := _floor_y(spot + Vector2(SQUARE_SIZE.x / 2.0 - 1.0, 0))
			# Only flat ground, so no corner floats on a slope or step
			if middle < INF and absf(left - middle) < 0.5 and absf(right - middle) < 0.5:
				_place_white_square(Vector2(spot.x, middle))
				return
	print("No floor spot found for the white square")


func _square_fits(solids: Array, spot: Vector2) -> bool:
	var half := SQUARE_SIZE.x / 2.0
	# Nothing solid where the square goes
	var area := Rect2(spot - Vector2(half, SQUARE_SIZE.y), SQUARE_SIZE).grow(-1.0)
	for s: Rect2 in solids:
		if s.intersects(area):
			return false
	# Ground under both bottom corners, so it doesn't hang off a ledge
	for dx in [-half + 1.0, half - 1.0]:
		var point := spot + Vector2(dx, 1.0)
		if not solids.any(func(s: Rect2): return s.has_point(point)):
			return false
	return true


# Height of the real collision surface near this point (INF if there's none)
func _floor_y(point: Vector2) -> float:
	var query := PhysicsRayQueryParameters2D.create(point + Vector2(0, -1), point + Vector2(0, TILE))
	var hit := get_world_2d().direct_space_state.intersect_ray(query)
	if hit and hit.collider is TileMapLayer:
		return hit.position.y
	return INF


func _place_white_square(spot: Vector2) -> void:
	var square := Polygon2D.new()
	square.name = "WhiteSquare"
	var half := SQUARE_SIZE.x / 2.0
	square.polygon = PackedVector2Array([
		Vector2(-half, -SQUARE_SIZE.y), Vector2(half, -SQUARE_SIZE.y),
		Vector2(half, 0), Vector2(-half, 0)])
	square.color = Color.WHITE
	square.z_index = -1   # behind the player
	add_child(square)
	square.global_position = spot


# The arrow circling the player, pointing at the elevator
const ARROW_RADIUS := 80.0     # distance from the player
const HOLD_DISTANCE := 150.0   # further than this means they're not holding her

func _find_elevator() -> Node2D:
	return get_node_or_null("WhiteSquare") as Node2D


func _run_elevator_arrow(player: Node2D, miku: Node2D) -> void:
	var elevator := _find_elevator()
	var arrow := Polygon2D.new()
	arrow.name = "ElevatorArrow"
	arrow.polygon = PackedVector2Array([   # points right, so rotation 0 = right
		Vector2(18, 0), Vector2(-10, -13), Vector2(-4, 0), Vector2(-10, 13)])
	arrow.color = Color.WHITE
	arrow.z_index = 100
	add_child(arrow)

	while is_inside_tree() and is_instance_valid(player) and is_instance_valid(miku) and is_instance_valid(elevator):
		arrow.visible = player.global_position.distance_to(miku.global_position) < HOLD_DISTANCE
		var dir := player.global_position.direction_to(elevator.global_position)
		arrow.global_position = player.global_position + dir * ARROW_RADIUS
		arrow.rotation = dir.angle()
		var front := Rect2(elevator.global_position - Vector2(SQUARE_SIZE.x / 2.0, SQUARE_SIZE.y), SQUARE_SIZE)
		if arrow.visible and front.has_point(player.global_position):
			_deliver_miku(miku)
			break
		await get_tree().process_frame

	if is_instance_valid(arrow):
		arrow.queue_free()


# Miku reached the elevator: she leaves, and you pick a perk (same as beating a boss)
func _deliver_miku(miku: Node2D) -> void:
	miku.queue_free()
	preload("res://Scripts/Level/boss_perk.gd").choose(get_tree(), 1)   # pick 1 of 3
