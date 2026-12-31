extends RefCounted
# Beat a boss, pick a perk: one of three of the Salvage items' lasting upgrades, for each of your players
# (kept Miku safe: you pick twice). Online the game doesn't stop: there's a timer, and if it runs out
# you get one of the three at random.

# Not these: they're money, floor skips, or only for Salvage
const LEFT_OUT := [SalvageItem.Effect.RINGS, SalvageItem.Effect.SKIP_FLOORS, SalvageItem.Effect.STUN, SalvageItem.Effect.SURVIVE]
const NOTE := "Bonus added"   # small, no fanfare
const NOTE_FOR := 1.5         # seconds it stays up


const CHOICES := 3
const ONLINE_TIME := 10.0   ## online: seconds to pick before one's picked for you


# Three cards, pick one (count times). Waits till you've picked
static func choose(tree: SceneTree, count := 1) -> void:
	if tree == null:
		return
	if _pool().size() < 2:
		give(tree, count)
		return
	var was_paused := tree.paused
	if not Net.online:
		tree.paused = true   # (online the game can't stop: a timer instead)
	for i in count:
		var pick = await _cards(tree, i, count)
		if pick != null:
			_give_item(tree, pick)
	tree.paused = was_paused
	_note(tree)


static func _give_item(tree: SceneTree, item: SalvageItem) -> void:
	var players: Array = []
	for p in tree.get_nodes_in_group("all_characters"):
		if p.get("is_player") == true and not players.has(p):
			players.append(p)
	if players.is_empty():
		players.append(null)
	for p in players:
		Test.as_player(p, item.give)
		Test.salvage_items += 1


static func _cards(tree: SceneTree, round_i: int, rounds: int):
	var pool: Array = _pool().duplicate()
	pool.shuffle()
	var offer: Array = pool.slice(0, mini(CHOICES, pool.size()))
	var layer := CanvasLayer.new()
	layer.layer = 121
	layer.process_mode = Node.PROCESS_MODE_ALWAYS
	tree.root.add_child(layer)
	var view := tree.root.get_visible_rect().size
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.6)
	dim.size = view
	layer.add_child(dim)
	var title := Label.new()
	title.text = str(TranslationServer.translate("Pick a bonus")) + (str(TranslationServer.translate("  (%d of %d - you kept Miku safe!)")) % [round_i + 1, rounds] if rounds > 1 else "")
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 34)
	title.add_theme_color_override("font_outline_color", Color.BLACK)
	title.add_theme_constant_override("outline_size", 6)
	title.size = Vector2(view.x, 50)
	title.position = Vector2(0, view.y * 0.16)
	layer.add_child(title)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 28)
	layer.add_child(row)
	var theme = preload("res://Scripts/UI/rush_theme.gd").build()
	var card_size := Vector2(minf(250.0, (view.x - 120.0) / 3.0), 230.0)
	var buttons: Array = []
	var picked := [null]
	var done := [false]
	var timed := Net.online
	var left := [ONLINE_TIME]
	var base_title := title.text
	if timed:
		title.text = base_title + str(TranslationServer.translate("  %d")) % int(ceil(left[0]))
	for item in offer:
		var b := Button.new()
		b.theme = theme
		b.custom_minimum_size = card_size
		b.focus_mode = Control.FOCUS_ALL
		b.text = item.says()   # just what it does, no name
		b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		b.add_theme_font_size_override("font_size", 22)
		if item.texture:
			b.icon = item.texture
			b.expand_icon = true
			b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
			b.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
			b.add_theme_constant_override("icon_max_width", 96)
		b.pressed.connect(func():
			if done[0]:
				return
			done[0] = true
			picked[0] = item)
		row.add_child(b)
		buttons.append(b)
	row.reset_size()
	row.position = Vector2((view.x - row.size.x) * 0.5, view.y * 0.3)
	# wait a moment so a button still held from the fight doesn't pick for you
	await tree.create_timer(0.35, true, false, true).timeout
	if not buttons.is_empty():
		buttons[0].grab_focus()
	while not done[0] and is_instance_valid(layer):
		await tree.process_frame
		if timed:
			left[0] -= tree.root.get_process_delta_time()
			title.text = base_title + str(TranslationServer.translate("  %d")) % maxi(int(ceil(left[0])), 0)
			if left[0] <= 0.0:
				done[0] = true
				picked[0] = offer.pick_random()   # out of time: one of them for you
	if is_instance_valid(layer):
		layer.queue_free()
	return picked[0]


static func give(tree: SceneTree, count := 1) -> void:
	if tree == null:
		return
	for i in count - 1:
		_give_one(tree, false)
	_give_one(tree, true)


static func _give_one(tree: SceneTree, note: bool) -> void:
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
	if note:
		_note(tree)


static func _pool() -> Array:
	return salvage_items().filter(func(k): return not LEFT_OUT.has(k.effect))


# The items Salvage can have. Only their own small files are loaded (from the list of what
# Salvage's scene uses), not the whole Salvage scene, so beating a boss doesn't freeze the game
static var _items: Array = []
static func salvage_items() -> Array:
	if not _items.is_empty():
		return _items
	const SALVAGE := "res://Scenes/Salvage/salvage.tscn"
	for dep in ResourceLoader.get_dependencies(SALVAGE):
		var path: String = dep.get_slice("::", dep.get_slice_count("::") - 1)   # "uid::type::path" or just the path
		if path.begins_with("uid://"):
			path = ResourceUID.get_id_path(ResourceUID.text_to_id(path))
		if not path.contains("/Salvage/Items/"):
			continue
		var k = load(path)
		if k is SalvageItem:
			_items.append(k)
	return _items


# Just a small "Bonus added" near the top that fades
static func _note(tree: SceneTree, text := NOTE) -> void:
	var layer := CanvasLayer.new()
	layer.layer = 120
	tree.root.add_child(layer)   # stays up through the floor changing
	var l := Label.new()
	l.text = text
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
