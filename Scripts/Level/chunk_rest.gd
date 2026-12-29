extends Node2D

@onready var character1 = $CharacterBody2D
@onready var character2 = $CharacterBody2D2

func _ready():
	_hide_walls()
	add_child(preload("res://Scripts/Level/rest_motes.gd").new())   # pale motes drifting by
	randomize()
	if Net.online:
		seed(Net.floor_seed() + 7)   # same rest-stop visitors for every online player

	# Disable both first
	disable_character(character1)
	disable_character(character2)

	# Keep both disabled on levels 0, 20, and 24
	if Test.level == 0 or Test.level == 20 or Test.level == 24:
		return

	# Character 2 is ALWAYS enabled on every other floor
	enable_character(character2)

	# Character 1 has a 50% chance to also be enabled
	if randi() % 2 == 0:
		enable_character(character1)
	
	# DIsable music in rest area of boss rush
	if Test.boss_rush:
		Test.boss_rush_count += 1
		GlobalSignals.disable_music_player.emit(true)
		Test.music_locked = true


func disable_character(character: CharacterBody2D):
	character.visible = false
	character.process_mode = Node.PROCESS_MODE_DISABLED

	var collision = character.get_node_or_null("CollisionShape2D")
	if collision:
		collision.disabled = true


func enable_character(character: CharacterBody2D):
	character.visible = true
	character.process_mode = Node.PROCESS_MODE_INHERIT

	var collision = character.get_node_or_null("CollisionShape2D")
	if collision:
		collision.disabled = false



# The side walls still block you, they just aren't drawn: open sky past them instead (phones see further out)
func _hide_walls() -> void:
	var layer := get_node_or_null("Level/TileMapLayer") as TileMapLayer
	if layer == null:
		return
	var dress: ColorRect = null
	for i in 10:   # the arena look is put on a frame or two after this
		await get_tree().process_frame
		if not is_instance_valid(layer):
			return
		dress = layer.get_node_or_null("ArenaDress") as ColorRect
		if dress:
			break
	if dress == null or not (dress.material is ShaderMaterial):
		return
	var mat := dress.material as ShaderMaterial
	var occ := mat.get_shader_parameter("occ") as ImageTexture
	if occ == null:
		return
	var img := occ.get_image()
	var origin := Vector2i(mat.get_shader_parameter("occ_origin"))
	var used := layer.get_used_rect()
	# The floor under the middle, then the walls either side of it
	var cx := used.position.x + used.size.x / 2
	var floor_y := -1
	for y in range(used.position.y + used.size.y / 2, used.end.y):
		if layer.get_cell_source_id(Vector2i(cx, y)) != -1:
			floor_y = y
			break
	if floor_y == -1:
		return
	var left := cx
	while left > used.position.x and layer.get_cell_source_id(Vector2i(left - 1, floor_y - 1)) == -1:
		left -= 1
	var right := cx
	while right < used.end.x - 1 and layer.get_cell_source_id(Vector2i(right + 1, floor_y - 1)) == -1:
		right += 1
	for cell in layer.get_used_cells():
		if cell.y < floor_y and (cell.x < left or cell.x > right):
			img.set_pixel(cell.x - origin.x, cell.y - origin.y, Color.BLACK)
	occ.update(img)
