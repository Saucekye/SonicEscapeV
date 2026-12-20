extends TileMapLayer

const DEFAULT_TEXTURE: Texture2D = preload("res://Sprites/Tileset/NewTilesetPlatform2-export.png")
const WHITE_TEXTURE: Texture2D = preload("res://Sprites/Tileset/Tileset White.png")
const DARK_BLUE_TEXTURE: Texture2D = preload("res://Sprites/Tileset/Dark Blue.png")
const BLUE_TEXTURE: Texture2D = preload("res://Sprites/Tileset/Blue.png")
const DARK_TEXTURE: Texture2D = preload("res://Sprites/Tileset/Dark.png")
const RED_TEXTURE: Texture2D = preload("res://Sprites/Tileset/Red.png")

# Level Maker levels can pick their ground: a stage's dressed look (its background id),
# or a classic plain sheet (negative, see CLASSIC). 0 goes with the background
const CLASSIC := {-1: DEFAULT_TEXTURE, -2: DARK_TEXTURE, -3: BLUE_TEXTURE, -4: RED_TEXTURE, -5: WHITE_TEXTURE}

func _ready():
	var skin := int(get_meta("skin", 0))
	if skin < 0:
		_classic(skin)   # plain tiles, not dressed
		return
	_swap_texture()
	# Boss arenas and rest stops
	var scene_file: String = owner.scene_file_path.get_file() if owner else ""
	if scene_file.begins_with("Chunk_Boss") or scene_file.begins_with("Chunk_Rest") or scene_file == "Chunk_FinalBoss.tscn":
		preload("res://Scripts/Level/boss_arena.gd").apply.call_deferred(self)
		return
	# Dress the terrain with Sonic Rush Adventure tiles
	preload("res://Scripts/Level/rush_skin.gd").apply.call_deferred(self, skin if skin > 0 else Test.current_background)


func _classic(skin: int) -> void:
	tile_set = tile_set.duplicate()
	var source := tile_set.get_source(0) as TileSetAtlasSource
	if source:
		source.texture = CLASSIC.get(skin, DEFAULT_TEXTURE)
	tile_set.emit_changed()

func _swap_texture():
	if tile_set == null:
		push_error("TileSet is null!")
		return

	# Duplicate so we don’t modify shared resource
	tile_set = tile_set.duplicate()

	if tile_set.get_source_count() == 0:
		push_error("No sources in TileSet!")
		return

	# In your case you only have ONE atlas source, so it's index 0
	var source := tile_set.get_source(0) as TileSetAtlasSource
	if source == null:
		push_error("Source 0 is not a TileSetAtlasSource!")
		return

	# Swap texture
	match Test.current_background:
		1:
			source.texture = DEFAULT_TEXTURE
		2:
			source.texture = DARK_TEXTURE
		3:
			source.texture = BLUE_TEXTURE
		4:
			source.texture = DARK_TEXTURE
		5:
			source.texture = RED_TEXTURE
		6:
			source.texture = WHITE_TEXTURE
		
	tile_set.emit_changed()
