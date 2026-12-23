extends Node
# After level 8, a Miku drops into the boss arena at half boss health

const SAVED := preload("res://Scripts/Effects/miku_saved.gd")

var generator: Node2D
var chunk: Node
var bosses: Array = []
var miku: Node2D = null
var dropped := false   # only one Miku per fight, even if she gets knocked off
var done := false


func setup(level_generator: Node2D, boss_chunk: Node) -> void:
	generator = level_generator
	chunk = boss_chunk


func _ready() -> void:
	# Every node in the chunk that keeps health
	for n in chunk.find_children("*", "", true, false):
		if "health" in n and "max_health" in n:
			bosses.append(n)
			if n.has_signal("end"):
				n.connect("end", _on_boss_beaten)


func _process(_delta: float) -> void:
	if done or bosses.is_empty():
		return
	if not dropped and _any_at_half():
		_drop_miku()
	elif dropped and _all_beaten():
		_on_boss_beaten()


func _any_at_half() -> bool:
	for b in bosses:
		if not is_instance_valid(b):
			continue
		var mx := float(b.max_health)
		if mx > 0.0 and float(b.health) <= mx * 0.5 and float(b.health) > 0.0:
			return true
	return false


func _all_beaten() -> bool:
	for b in bosses:
		if is_instance_valid(b) and float(b.max_health) > 0.0 and float(b.health) > 0.0:
			return false
		if is_instance_valid(b) and b.has_method("net_more_phases") and b.net_more_phases():
			return false   # out of health, but there's another phase coming
	return true


# Is the Miku that dropped in still with you (not knocked off and lost)
func miku_alive() -> bool:
	return dropped and is_instance_valid(miku) and miku.is_inside_tree() and not miku.has_meta("lost")


func _drop_miku() -> void:
	dropped = true
	miku = SAVED.rescue_scene(generator.miku_scene, Net.shared_rng("boss_miku")).instantiate()   # rarely an OC instead
	generator.add_child(miku)
	miku.scale = Vector2(125, 125)   # same as level_generator's ground Miku
	miku.global_position = _drop_point()


func _drop_point() -> Vector2:
	# Upper middle of the arena, else above the player
	var layer := chunk.find_child("TileMapLayer", true, false) as TileMapLayer
	if layer:
		var r := layer.get_used_rect()
		return layer.to_global(layer.map_to_local(Vector2i(r.position.x + r.size.x / 2, r.position.y + r.size.y / 2 - 3)))
	var ps := get_tree().get_nodes_in_group("active_player")
	if not ps.is_empty():
		return ps[0].global_position + Vector2(0, -300)
	return chunk.global_position


func _on_boss_beaten() -> void:
	if done:
		return
	done = true
	if is_instance_valid(miku) and miku.is_inside_tree() and not miku.has_meta("lost"):
		SAVED.save(miku)
