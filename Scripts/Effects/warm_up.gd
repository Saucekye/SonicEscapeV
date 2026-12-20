extends Node
# Phones and the web build their shaders and send pictures to the graphics card the first time
# each one is drawn, which can hitch for a moment mid-game (transforming, the first boost, a hit).
# So the first floor draws each of them once, too small and faint to see, while it's loading in.

const SHADERS := "res://Shaders/"
const KEEP_FRAMES := 3   # frames they're drawn for
# Pictures that turn up suddenly in the middle of play
const PICTURES := [
	"res://Sprites/Characters/Sonic/supersonic-sheet.png",
	"res://Sprites/Characters/Sonic/supersonic2-sheet.png",
	"res://Sprites/Characters/Sonic/hypersonic-sheet.png",
	"res://Sprites/Effects/Super/scratch_heavy.png",
	"res://Sprites/Effects/Super/scratch_light.png",
	"res://Sprites/Effects/Super/spark_heavy.png",
]

static var _done := false


static func run(tree: SceneTree) -> void:
	if _done or tree == null or tree.current_scene == null:
		return
	_done = true
	var w := new()
	tree.current_scene.add_child(w)


func _ready() -> void:
	var layer := CanvasLayer.new()
	layer.layer = -100   # under everything
	add_child(layer)
	var tiny := PlaceholderTexture2D.new()
	tiny.size = Vector2(2, 2)
	var at := Vector2(4, 4)
	# every shader in the game's Shaders folder, and the additive blend
	var mats: Array = [preload("res://Scripts/Characters/super_fx.gd").add_material()]
	for f in DirAccess.get_files_at(SHADERS):
		var path := SHADERS + f.trim_suffix(".remap")
		if path.get_extension() != "gdshader" or not ResourceLoader.exists(path):
			continue
		var sh := load(path) as Shader
		if sh and sh.get_mode() == Shader.MODE_CANVAS_ITEM:
			var m := ShaderMaterial.new()
			m.shader = sh
			mats.append(m)
	for m in mats:
		var s := Sprite2D.new()
		s.texture = tiny
		s.material = m
		s.position = at
		s.modulate.a = 0.01
		layer.add_child(s)
	for p in PICTURES:
		if ResourceLoader.exists(p):
			var s := Sprite2D.new()
			s.texture = load(p)
			s.scale = Vector2.ONE * 2.0 / maxf(s.texture.get_width(), 1.0)
			s.position = at
			s.modulate.a = 0.01
			layer.add_child(s)
	for i in KEEP_FRAMES:
		await get_tree().process_frame
	queue_free()
