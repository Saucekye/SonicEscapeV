extends Control
# Knuckles and Rouge's Miku radar, like the emerald radar: it lights up and blinks faster the closer a Miku is

## Who gets the radar, by their scene's file name
@export var who: PackedStringArray = ["Knuckles", "Rouge"]
## Further than this, the radar is dark
@export var far := 3000.0
## Closer than this it turns yellow, then red
@export var mid := 1800.0
@export var near := 900.0
## Blinks a second when far, closer and close
@export var blink_far := 1.0
@export var blink_mid := 2.5
@export var blink_near := 6.0
@export var at := Vector2(198, 100)   ## top left of the radar on screen
## Four frames side by side: none near, far, closer, close
@export var icon: Texture2D = preload("res://Sprites/UI/miku_radar.png")
@export var pixel_scale := 2.0

var controller: Node
var distance_fn := Callable()   # Salvage hands it the distance itself
var _t := 0.0
var _show := false
var _dist := INF


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST


func _process(delta: float) -> void:
	_t += delta
	# fades with the rest of the HUD when you've been standing still a while
	var hud_a = GlobalCanvasLayer.get("_hud_alpha")
	modulate.a = float(hud_a) if hud_a != null and not distance_fn.is_valid() else 1.0
	var p := controller.get("current_character") as Node2D if controller else null
	_show = false
	if distance_fn.is_valid():
		_show = not Pause.visible
		_dist = distance_fn.call()
	elif p != null and is_instance_valid(p) and _has_radar(p) and not Pause.visible:
		_show = true
		_dist = _nearest(p)
	queue_redraw()


func _has_radar(p: Node) -> bool:
	var path: String = p.scene_file_path if p.scene_file_path != "" else str(p.get_meta("base_scene", ""))   # custom characters: their base's
	for n in who:
		if n in path:
			return true
	return false


# The nearest Miku still out there to find
func _nearest(p: Node2D) -> float:
	var best := INF
	for m in get_tree().get_nodes_in_group("Miku"):
		if not (m is CharacterBody2D) or not m.is_visible_in_tree() or m.get("is_being_held"):
			continue
		best = minf(best, p.global_position.distance_to(m.global_position))
	return best


func _draw() -> void:
	if not _show or icon == null:
		return
	var frame := 0
	var rate := 0.0
	if _dist <= near:
		frame = 3
		rate = blink_near
	elif _dist <= mid:
		frame = 2
		rate = blink_mid
	elif _dist <= far:
		frame = 1
		rate = blink_far
	# Snaps between lit and unlit, like the emerald radar
	if rate > 0.0 and fmod(_t * rate, 1.0) >= 0.5:
		frame = 0
	var fw := icon.get_width() / 4.0
	var src := Rect2(frame * fw, 0, fw, icon.get_height())
	var dst := Rect2(at, Vector2(fw, icon.get_height()) * pixel_scale)
	draw_texture_rect_region(icon, dst, src)
