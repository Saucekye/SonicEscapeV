class_name BossTargets
# Who a boss goes after

const SWITCH_EVERY := 5.0   # seconds a boss stays on one player

static var _turn := 0       # for the one-off askers


# Everyone a boss can go after, always in the same order
static func everyone(tree: SceneTree) -> Array:
	var out: Array = []
	if tree == null:
		return out   # the boss has left the scene
	var puppets := {}
	for id in Net._puppets:
		var n = Net._puppets[id].get("node")
		if is_instance_valid(n):
			puppets[n] = id
	for p in tree.get_nodes_in_group("Player"):
		if is_instance_valid(p) and not puppets.has(p) and p.get("is_player") == true \
				and not p.get("is_player_dead") and not p.has_meta("downed") and ((p as CanvasItem).visible or _riding(p)):
			out.append(p)
	if Net.online and Net.is_host:
		var ids: Array = puppets.values()
		ids.sort()
		for id in ids:
			var n: Node2D = Net._puppets[id].node
			if n.visible:
				out.append(n)
	return out


# Hidden inside something they ride
static func _riding(p) -> bool:
	var v = p.get("tornado")
	return v != null and is_instance_valid(v)


# Our own players
static func ours(tree: SceneTree) -> Array:
	return everyone(tree).filter(func(p): return not is_remote(p))


# Another player's character, shown here
static func is_remote(p) -> bool:
	if not is_instance_valid(p):
		return false
	for id in Net._puppets:
		if Net._puppets[id].get("node") == p:
			return true
	return false


# The player this boss
static func pick(asker: Node) -> Node2D:
	var list := everyone(asker.get_tree())
	if list.is_empty():
		return null
	if list.size() == 1:
		return list[0]
	var now := Time.get_ticks_msec() / 1000.0
	var cur = asker.get_meta("bt_target") if asker.has_meta("bt_target") else null
	if is_instance_valid(cur) and list.has(cur) and now < float(asker.get_meta("bt_until", 0.0)):
		return cur
	var i: int
	if asker.has_meta("bt_i"):
		i = (int(asker.get_meta("bt_i")) + 1) % list.size()
	else:
		i = _turn % list.size()   # a new asker: the next one in line
		_turn += 1
	asker.set_meta("bt_i", i)
	asker.set_meta("bt_target", list[i])
	asker.set_meta("bt_until", now + SWITCH_EVERY)
	return list[i]


static var _pull_sent := 0.0


# Move one of our players
static func pull(p: Node2D, by: Vector2) -> void:
	if is_instance_valid(p) and not is_remote(p):
		p.global_position += by


# A boss's pull on every player at once, towards where it is
static func pull_everyone(tree: SceneTree, toward: Vector2, strength: float, delta: float) -> void:
	if Net.online and not Net.is_host:
		return
	for p in everyone(tree):
		if not is_remote(p):
			var dir: Vector2 = (toward - p.global_position).normalized()
			pull(p, dir * strength * delta)
	if Net.online:
		var now := Time.get_ticks_msec() / 1000.0
		if now - _pull_sent >= 0.15:
			_pull_sent = now
			Net.send({"t": "bpull", "x": snappedf(toward.x, 0.1), "y": snappedf(toward.y, 0.1), "s": strength})


# The next frame the game isn't paused, so a boss waits out the pause menu
static func frame(tree: SceneTree) -> void:
	if tree == null:   # boss left the scene, don't spin forever
		tree = Engine.get_main_loop()
	await tree.process_frame
	while tree.paused:
		await tree.process_frame


static func physics_frame(tree: SceneTree) -> void:
	await tree.physics_frame
	while tree.paused:
		await tree.physics_frame
