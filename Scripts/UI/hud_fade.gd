extends Node
# While you're on the move, the timer and music box fade out of the way.
# They come back when you stop or pause.

const TARGETS := ["CanvasLayer/Sprite2D/Timer", "CanvasLayer/Sprite2D/BestTime", "CanvasLayer/Sprite2D/Node2D"]
const FADED := 0.12        # how see-through they get
const AFTER := 2.5         # seconds of running before they fade
const ENABLED := true

var _nodes: Array[CanvasItem] = []
var _moving_for := 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	await get_tree().process_frame
	var scene := (Engine.get_main_loop() as SceneTree).current_scene
	for p in TARGETS:
		var n := scene.get_node_or_null(p) as CanvasItem
		if n:
			_nodes.append(n)


func _process(delta: float) -> void:
	if not ENABLED or _nodes.is_empty():
		return
	var moving := false
	for ch in get_tree().get_nodes_in_group("all_characters"):
		if ch is CharacterBody2D and not ch.is_in_group("AICharacters"):
			moving = ch.velocity.length() > 120.0
			break
	_moving_for = _moving_for + delta if moving else 0.0
	var show := get_tree().paused or _moving_for < AFTER
	var want := 1.0 if show else FADED
	for n in _nodes:
		if is_instance_valid(n):
			n.modulate.a = move_toward(n.modulate.a, want, delta * (4.0 if show else 1.5))
