extends RefCounted
# Beat a boss, get a random perk: one of the Salvage items' lasting upgrades, for each of your players

# Not these: they're money, floor skips, or only for Salvage
const LEFT_OUT := [SalvageItem.Effect.RINGS, SalvageItem.Effect.SKIP_FLOORS, SalvageItem.Effect.STUN, SalvageItem.Effect.SURVIVE]
const NOTE := "Bonus added"   # small, no fanfare
const NOTE_FOR := 1.5         # seconds it stays up


static func give(tree: SceneTree) -> void:
	var pool := _pool()
	if pool.is_empty():
		return
	var players: Array = []
	for p in tree.get_nodes_in_group("all_characters"):
		if p.get("is_player") == true and not players.has(p):
			players.append(p)
	if players.is_empty():
		players.append(null)   # still give Player 1 theirs
	for p in players:
		var item: SalvageItem = pool.pick_random()
		Test.as_player(p, item.give)
		Test.salvage_items += 1
	_note(tree)


static func _pool() -> Array:
	var state := preload("res://Scenes/Salvage/salvage_transition.gd").scene().get_state()
	for i in state.get_node_property_count(0):
		if state.get_node_property_name(0, i) == "item_kinds":
			return (state.get_node_property_value(0, i) as Array).filter(
				func(k): return k is SalvageItem and not LEFT_OUT.has(k.effect))
	return []


# Just a small "Bonus added" near the top that fades
static func _note(tree: SceneTree) -> void:
	var layer := CanvasLayer.new()
	layer.layer = 120
	tree.root.add_child(layer)   # stays up through the floor changing
	var l := Label.new()
	l.text = NOTE
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", 24)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.add_theme_constant_override("outline_size", 5)
	layer.add_child(l)
	var view := tree.root.get_visible_rect().size
	l.size = Vector2(view.x, 0)
	l.position = Vector2(0, view.y * 0.12)
	l.modulate.a = 0.0
	var tw := l.create_tween()
	tw.tween_property(l, "modulate:a", 0.9, 0.2)
	tw.tween_interval(NOTE_FOR)
	tw.tween_property(l, "modulate:a", 0.0, 0.4)
	tw.tween_callback(layer.queue_free)
