class_name CustomCharacters
extends RefCounted
# Characters added without Godot

const DIR := "user://characters/"
const ONLINE_DIR := "user://characters_online/"   # ones other players sent, kept for next time
const INFO := "character.txt"
const PICTURES := ["sheet.png", "icon.png", "highlight.png", "hud.png"]
const SOUNDS := ["ogg", "wav", "mp3"]
const MAX_VOICES := 12
const MAX_FILE := 4 * 1024 * 1024
const MAX_PACK := 8 * 1024 * 1024
const MAX_PICTURE := 4096
const ICON_MAX := 1024      # portraits are kept at most this big
const FIT_SHEETS := true    # fix up sheets that don't match the base's layout (fit = off in character.txt skips it)
const GUIDE := Color8(255, 0, 255, 90)   # the template's lines between squares
const BG_TOLERANCE := 30    # how close to the corner colour counts as background

static var _packs := {}     # id -> PackedByteArray
static var _bases := {}     # id -> base character, for one we're still waiting for
static var _sounds := {}    # "cc:<id>/<file>" -> AudioStream
static var _signature := ""
static var problems: Array[String] = []   # folders that didn't load, and why


static func is_custom(id: String) -> bool:
	return id.contains("~")


# Base character to show until a custom one arrives from its player
static func base_for(id: String) -> String:
	return str(_bases.get(id, "Sonic"))


static func expect(id: String, base: String) -> void:
	if is_custom(id) and base != "" and not is_custom(base):
		_bases[id] = base


static func pack(id: String) -> PackedByteArray:
	return _packs.get(id, PackedByteArray())


static func sound(path: String) -> AudioStream:
	return _sounds.get(path)


# Read every folder again, replacing the custom characters in the list
static func load_all(data: GameContent) -> void:
	if data == null:
		return
	var kept: Array[CharacterEntry] = []
	for e in data.characters:
		if e and e.custom_dir == "":
			kept.append(e)
	data.characters = kept
	_packs.clear()
	_sounds.clear()
	problems.clear()
	_signature = signature()
	for folder in _folders(DIR):
		var files := _read_folder(DIR + folder + "/")
		if files.is_empty():
			continue
		var bytes := _pack_files(files)
		var id := _clean(folder) + "~" + _hash(bytes)
		var e := _build(data, id, files, DIR + folder + "/")
		if e:
			_packs[id] = bytes
			data.characters.append(e)
	for folder in _folders(ONLINE_DIR):
		var path := ONLINE_DIR + folder + "/"
		var id := FileAccess.get_file_as_string(path + "id.txt").strip_edges()
		var bytes := FileAccess.get_file_as_bytes(path + "pack.bin")
		if not _id_matches(id, bytes) or _find(data, id):
			continue
		var files := _unpack_files(bytes)
		var e := _build(data, id, files, path)
		if e:
			e.downloaded = true
			_packs[id] = bytes
			data.characters.append(e)


# Something in the characters folder changed since it was read
static func changed() -> bool:
	return signature() != _signature


static func signature() -> String:
	var out := ""
	for folder in _folders(DIR):
		var path := DIR + folder + "/"
		out += folder + ":"
		for f in DirAccess.get_files_at(path):
			out += "%s%d," % [f, FileAccess.get_modified_time(path + f)]
	return out


# A character another player sent us
static func install(id: String, bytes: PackedByteArray) -> CharacterEntry:
	if not _id_matches(id, bytes):
		return null
	var data := Content.data()
	var have := _find(data, id)
	if have:
		return have
	var files := _unpack_files(bytes)
	var path := ONLINE_DIR + _clean(id.get_slice("~", 0)) + "_" + id.get_slice("~", 1) + "/"
	var e := _build(data, id, files, path)
	if e == null:
		return null
	e.downloaded = true
	_packs[id] = bytes
	data.characters.append(e)
	DirAccess.make_dir_recursive_absolute(path)
	var f := FileAccess.open(path + "pack.bin", FileAccess.WRITE)
	if f:
		f.store_buffer(bytes)
		f.close()
	f = FileAccess.open(path + "id.txt", FileAccess.WRITE)
	if f:
		f.store_string(id)
		f.close()
	return e


# A new character from pictures anywhere on the computer
static func create(char_name: String, base_id: String, sheet_path: String, portrait_path: String, voices: Array = [], pixel: int = 0) -> String:
	var clean := _clean(char_name.replace(" ", "_"))
	if clean == "":
		return "Type a name first"
	var sheet := Image.load_from_file(sheet_path)
	if sheet == null or sheet.is_empty():
		return "%s isn't a picture the game can read" % sheet_path.get_file()
	if sheet.get_width() > MAX_PICTURE or sheet.get_height() > MAX_PICTURE:
		return str(TranslationServer.translate("That sheet is too big (%d pixels at most)")) % MAX_PICTURE
	var fitted := check_sheet(sheet, base_id, pixel)   # fixed up to fit, so it plays right
	sheet = fitted.image
	var portrait: Image = null
	if portrait_path != "":
		portrait = Image.load_from_file(portrait_path)
		if portrait == null or portrait.is_empty():
			return "%s isn't a picture the game can read" % portrait_path.get_file()
		_shrink(portrait, ICON_MAX)
	DirAccess.make_dir_recursive_absolute(DIR)
	_write_readme()
	var folder := DIR + clean + "/"
	var n := 1
	while DirAccess.dir_exists_absolute(folder):
		n += 1
		folder = DIR + "%s%d/" % [clean, n]
	DirAccess.make_dir_recursive_absolute(folder)
	if sheet.save_png(folder + "sheet.png") != OK:
		return "Couldn't save into the characters folder"
	if portrait:
		portrait.save_png(folder + "icon.png")
	for v in voices.slice(0, MAX_VOICES):
		var bytes := FileAccess.get_file_as_bytes(v)
		if not bytes.is_empty() and bytes.size() <= MAX_FILE and str(v).get_extension().to_lower() in SOUNDS:
			var vf := FileAccess.open(folder + str(v).get_file().validate_filename(), FileAccess.WRITE)
			if vf:
				vf.store_buffer(bytes)
				vf.close()
	var f := FileAccess.open(folder + INFO, FileAccess.WRITE)
	if f:
		var txt := (EXAMPLE_INFO % base_id).replace("name = My Character", "name = " + char_name.strip_edges().substr(0, 24))
		var canvas: Vector2i = fitted.canvas
		if canvas != Vector2i.ZERO:
			txt += "\n# One square of the sheet, in game pixels (the sheet's already been fitted)\ncanvas = %dx%d\n" % [canvas.x, canvas.y]
		f.store_string(txt)
		f.close()
	return ""


# A built-in character's sheet, to draw your own over (empty if it can't be read)
static func template_png(base_id: String) -> PackedByteArray:
	var base := Content.character(base_id)
	if base == null or base.scene == null:
		return PackedByteArray()
	var node := base.scene.instantiate()
	var spr := node.get_node_or_null("Sprite2D") as Sprite2D
	var img: Image = spr.texture.get_image() if spr and spr.texture else null
	var hf := spr.hframes if spr else 1
	var vf := spr.vframes if spr else 1
	node.free()
	if img == null:
		return PackedByteArray()
	if img.is_compressed():
		img.decompress()
	img.convert(Image.FORMAT_RGBA8)
	# Faint lines between the squares, to draw inside (the game takes them back out)
	var cw := img.get_width() / maxi(1, hf)
	var ch := img.get_height() / maxi(1, vf)
	for y in img.get_height():
		for x in img.get_width():
			if (x % cw == 0 or y % ch == 0) and img.get_pixel(x, y).a < 0.05:
				img.set_pixel(x, y, GUIDE)
	return img.save_png_to_buffer()


# One of yours as a .zip, to send to someone (empty if it can't be made)
static func share_zip(id: String) -> PackedByteArray:
	var e := _find(Content.data(), id)
	if e == null or e.custom_dir == "" or e.downloaded:
		return PackedByteArray()
	var folder := e.custom_dir.trim_suffix("/").get_file()
	var tmp := "user://share.zip"
	var zip := ZIPPacker.new()
	if zip.open(tmp) != OK:
		return PackedByteArray()
	var files := _read_folder(e.custom_dir.trim_suffix("/") + "/")
	for f in files:
		zip.start_file(folder + "/" + f)
		zip.write_file(files[f])
		zip.close_file()
	zip.close()
	var bytes := FileAccess.get_file_as_bytes(tmp)
	DirAccess.remove_absolute(tmp)
	return bytes


# Characters from a .zip (one folder each, or the files loose). Says how it went
static func import_zip(path: String) -> String:
	var zip := ZIPReader.new()
	if zip.open(path) != OK:
		return "%s isn't a .zip the game can open" % path.get_file()
	var groups := {}    # folder in the zip -> {file name: bytes}
	for f in zip.get_files():
		var low := f.get_file().to_lower()
		if not (low == INFO or low in PICTURES or low.get_extension() in SOUNDS):
			continue
		var bytes := zip.read_file(f)
		if bytes.size() > MAX_FILE:
			continue
		var key := f.get_base_dir()
		if not groups.has(key):
			groups[key] = {}
		groups[key][low] = bytes
	zip.close()
	DirAccess.make_dir_recursive_absolute(DIR)
	_write_readme()
	var added := 0
	for key in groups:
		var files: Dictionary = groups[key]
		if not files.has("sheet.png"):
			continue
		var clean := _clean(str(key).get_file())
		if clean == "":
			clean = _clean(path.get_file().get_basename())
		if clean == "":
			clean = "Character"
		var folder := DIR + clean + "/"
		var n := 1
		while DirAccess.dir_exists_absolute(folder):
			n += 1
			folder = DIR + "%s%d/" % [clean, n]
		DirAccess.make_dir_recursive_absolute(folder)
		for name in files:
			var out := FileAccess.open(folder + name, FileAccess.WRITE)
			if out:
				out.store_buffer(files[name])
				out.close()
		added += 1
	if added == 0:
		return "No sheet.png in that .zip"
	return ""


static func delete(id: String) -> void:
	var e := _find(Content.data(), id)
	if e == null or e.custom_dir == "" or not e.custom_dir.begins_with(DIR):
		return
	var folder := e.custom_dir.trim_suffix("/") + "/"
	for f in DirAccess.get_files_at(folder):
		DirAccess.remove_absolute(folder + f)
	DirAccess.remove_absolute(folder)


const EXAMPLE_INFO := """# Your character. Paint over sheet.png (keep every pose in the same square) and icon.png.
# Lines starting with # are notes

# The name on the screens
name = My Character

# Whose moves you get, and whose sheet layout yours follows
based_on = %s

# Colour when hovered on the character select screen
color = #ff4040

# How fast and how high, compared with the base character
speed = 1.0
jump = 1.0

# The game fixes up a sheet that doesn't match the layout. off to use it as it is
fit = on

# How many of your pixels make one game pixel (2 = drawn twice as detailed). 0 works it out
pixel = 0
"""

const README := """CUSTOM CHARACTERS

Every folder in here is a character. Pick them from the CUSTOM window on the
character select screen. Online, the others get yours from you automatically, so
they see you as it too.

The easy way: CUSTOM, then NEW, then pick your sprite sheet (and a portrait and
voice lines if you like). IMPORT takes a .zip of character folders, SHARE makes
one of yours. Or make a folder here yourself with:
  sheet.png       the sprite sheet, in the same layout as the character whose moves
                  it has (TEMPLATE in the NEW window saves theirs to draw over). A
                  bigger sheet with the same grid shows in more detail. If it
                  doesn't match, the game fits it on: a solid background is taken
                  out, a sheet of another size is fitted square by square (bigger
                  squares are fine, the character just stands bigger), and a
                  single picture is used for every move.
  character.txt   the name, whose moves you get (based_on), colour, speed and jump
  icon.png        the portrait (made from the sheet if you leave it out)
  highlight.png   the big picture once you've picked it (the portrait if left out)
  hud.png         the picture by your rings (the portrait if left out)
  .ogg/.wav/.mp3  voice lines, said now and then like the others' (up to 12)

After changing files here, click back into the game window on the character
select screen to see them.
"""


static func make_folder() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)
	_write_readme()


static func _write_readme() -> void:
	if FileAccess.file_exists(DIR + "README.txt"):
		return
	var f := FileAccess.open(DIR + "README.txt", FileAccess.WRITE)
	if f:
		f.store_string(README)
		f.close()


# BUILDING ONE

static func _build(data: GameContent, id: String, files: Dictionary, dir: String) -> CharacterEntry:
	var folder := id.get_slice("~", 0)
	if not files.has("sheet.png"):
		problems.append("%s: no sheet.png" % folder)
		return null
	var info := _info(_text(files.get(INFO, PackedByteArray())))
	var base := _built_in(data, str(info.get("based_on", info.get("base", "Sonic"))))
	if base == null:
		base = _built_in(data, "Sonic")
	if base == null or base.scene == null:
		return null
	var node := base.scene.instantiate()
	var spr := node.get_node_or_null("Sprite2D") as Sprite2D
	if spr == null or spr.texture == null:
		node.free()
		return null
	var sheet := _picture(files["sheet.png"])
	if sheet == null:
		node.free()
		problems.append("%s: sheet.png isn't a picture the game can read" % folder)
		return null
	var grid := Vector2i(spr.texture.get_size())
	var canvas := _canvas_info(info)   # bigger (or smaller) squares than the base's
	if canvas != Vector2i.ZERO and sheet.get_width() % spr.hframes == 0 and sheet.get_height() % spr.vframes == 0:
		grid = canvas * Vector2i(spr.hframes, spr.vframes)
	elif FIT_SHEETS and str(info.get("fit", "on")).to_lower() != "off" and _needs_tidy(sheet, grid):
		var tpl := spr.texture.get_image()
		if tpl.is_compressed():
			tpl.decompress()
		var px := int(info.get("pixel", "0")) if str(info.get("pixel", "")).is_valid_int() else 0
		var fitted := tidy(sheet, tpl, spr.hframes, spr.vframes, _stance_frame(node), px)
		sheet = fitted.image
		grid = (fitted.canvas as Vector2i) * Vector2i(spr.hframes, spr.vframes)
	spr.texture = _fit_sheet(sheet, grid)
	# The portrait: icon.png, or the first pose from the sheet
	var portrait: Image = _picture(files.get("icon.png", PackedByteArray()))
	var from_sheet := portrait == null
	var pose := _pose(sheet, spr.hframes, spr.vframes, _stance_frame(node))
	if from_sheet:
		portrait = pose
	var e := CharacterEntry.new()
	e.id = id
	e.custom_dir = dir
	e.base_id = base.id
	e.display_name = str(info.get("name", folder)).strip_edges().substr(0, 24)
	if e.display_name == "":
		e.display_name = folder
	e.select_icon = base.select_icon
	e.select_icon_active = _fit_picture(portrait, _size_of(base.select_icon_active, Vector2i(2654, 1758)))
	var big: Image = _picture(files.get("highlight.png", PackedByteArray()))
	if big == null:
		big = _padded(_big_pixels(_outlined(pose), 6), 2.4) if from_sheet else portrait   # the pose, big and sharp, all of it in view
	e.select_highlight = _fit_picture(big, _size_of(base.select_highlight, Vector2i(3850, 3489)))
	e.hover_color = _colour(info, base.hover_color)
	if e.hover_color != base.hover_color and "music_color" in node:
		node.music_color = e.hover_color
	var hud: Image = _picture(files.get("hud.png", PackedByteArray()))
	if "icon_character" in node:
		if hud == null:
			# By your rings
			hud = _placed(_bust(pose), _size_of(node.icon_character, Vector2i(2654, 1758)), 0.8, 0.14) if from_sheet else portrait
		node.icon_character = _fit_picture(hud, _size_of(node.icon_character, Vector2i(2654, 1758)))
	if "character_id" in node:
		node.character_id = id
	# Set the color of the custom character's trail as the hover color
	node.override_trail_color = e.hover_color
	# Speed and jump, a little either way
	var speed := clampf(float(info.get("speed", "1")), 0.5, 1.5) if str(info.get("speed", "1")).is_valid_float() else 1.0
	var jump := clampf(float(info.get("jump", "1")), 0.5, 1.6) if str(info.get("jump", "1")).is_valid_float() else 1.0
	if speed != 1.0:
		for key in ["max_speed", "acc", "BASE_MAX_SPEDD", "MAX_SPEED", "ABOSLUTE_MAX_SPEED", "MAX_LOW_SPEED"]:
			if key in node:
				node.set(key, node.get(key) * speed)
	if jump != 1.0 and "jump_height" in node:
		node.jump_height *= jump
	# Voice lines
	var voices: Array = []
	var names: Array = files.keys()
	names.sort()
	for f in names:
		if voices.size() >= MAX_VOICES or not str(f).get_extension().to_lower() in SOUNDS:
			continue
		var s := _sound(files[f], str(f).get_extension().to_lower())
		if s:
			var path := "cc:%s/%s" % [id, f]
			s.set_meta("cc_path", path)
			_sounds[path] = s
			voices.append(s)
	if not voices.is_empty() and "audio_files" in node:
		node.audio_files = voices
	node.set_meta("base_scene", base.scene.resource_path)   # whose character it really is (the Miku radar checks)
	var scene := PackedScene.new()
	var err := scene.pack(node)
	node.free()
	if err != OK:
		return null
	e.scene = scene
	return e


static func _built_in(data: GameContent, id: String) -> CharacterEntry:
	for e in data.characters:
		if e and e.custom_dir == "" and e.id.to_lower() == id.strip_edges().to_lower().replace(" ", ""):
			return e
	return null


static func _find(data: GameContent, id: String) -> CharacterEntry:
	for e in data.characters:
		if e and e.id == id:
			return e
	return null


static func _size_of(tex: Texture2D, fallback: Vector2i) -> Vector2i:
	return Vector2i(tex.get_size()) if tex else fallback


static func _picture(bytes: PackedByteArray) -> Image:
	if bytes.is_empty():
		return null
	var img := Image.new()
	if img.load_png_from_buffer(bytes) != OK or img.is_empty():
		return null
	if img.get_width() > MAX_PICTURE or img.get_height() > MAX_PICTURE:
		return null
	img.convert(Image.FORMAT_RGBA8)
	return img


# The sheet at its size in game pixels (the base's, or its own canvas)
static func _fit_sheet(img: Image, base: Vector2i) -> ImageTexture:
	var k := float(img.get_width()) / base.x
	if k < 1.0 or absf(img.get_height() - base.y * k) > k + 0.5:   # not the same shape: stretched on
		var ki := clampi(roundi(k), 1, 8)
		img.resize(base.x * ki, base.y * ki, Image.INTERPOLATE_NEAREST)
	var tex := ImageTexture.create_from_image(img)
	if img.get_size() != base:
		tex.set_size_override(base)
	return tex


static func _canvas_info(info: Dictionary) -> Vector2i:
	var c := str(info.get("canvas", "")).to_lower().replace(" ", "")
	if not c.contains("x") or not c.get_slice("x", 0).is_valid_int() or not c.get_slice("x", 1).is_valid_int():
		return Vector2i.ZERO
	var v := Vector2i(int(c.get_slice("x", 0)), int(c.get_slice("x", 1)))
	return v if v.x >= 8 and v.y >= 8 and v.x <= 1024 and v.y <= 1024 else Vector2i.ZERO


# A picture shown where the built-in one would be
static func _fit_picture(src: Image, shape: Vector2i) -> ImageTexture:
	var img := src.duplicate() as Image
	var aspect := float(shape.x) / shape.y
	var w := img.get_width()
	var h := img.get_height()
	var cw := maxi(w, roundi(h * aspect))
	var ch := maxi(h, roundi(w / aspect))
	if cw != w or ch != h:
		var canvas := Image.create_empty(cw, ch, false, Image.FORMAT_RGBA8)
		canvas.blit_rect(img, Rect2i(0, 0, w, h), Vector2i((cw - w) / 2, (ch - h) / 2))
		img = canvas
	var small := img.get_width() < 256
	_shrink(img, ICON_MAX)
	if small:
		# Pixel art: blow it up sharp
		var k := maxi(1, 256 / img.get_width())
		img.resize(img.get_width() * k, img.get_height() * k, Image.INTERPOLATE_NEAREST)
	var tex := ImageTexture.create_from_image(img)
	tex.set_size_override(shape)
	return tex


static func _padded(img: Image, by: float) -> Image:
	var w := roundi(img.get_width() * by)
	var h := roundi(img.get_height() * by)
	var canvas := Image.create_empty(w, h, false, Image.FORMAT_RGBA8)
	canvas.blit_rect(img, Rect2i(Vector2i.ZERO, img.get_size()), (Vector2i(w, h) - img.get_size()) / 2)
	return canvas


static func _shrink(img: Image, longest: int) -> void:
	var big := maxi(img.get_width(), img.get_height())
	if big > longest:
		var f := float(longest) / big
		img.resize(maxi(1, roundi(img.get_width() * f)), maxi(1, roundi(img.get_height() * f)), Image.INTERPOLATE_LANCZOS)


static func _colour(info: Dictionary, fallback: Color) -> Color:
	var c := str(info.get("color", info.get("colour", "")))
	return Color.html(c) if Color.html_is_valid(c) else fallback


# Which pose the character stands in
static func _stance_frame(node: Node) -> int:
	var ap := node.find_child("AnimationPlayer", false, false) as AnimationPlayer
	if ap == null or not ap.has_animation("stance"):
		return 0
	var a := ap.get_animation("stance")
	for t in a.get_track_count():
		if str(a.track_get_path(t)) == "Sprite2D:frame" and a.track_get_key_count(t) > 0:
			return int(a.track_get_key_value(t, 0))
	return 0


# One pose from the sheet, cropped to what's drawn
static func _pose(sheet: Image, hframes: int, vframes: int, frame: int) -> Image:
	var fw := sheet.get_width() / maxi(1, hframes)
	var fh := sheet.get_height() / maxi(1, vframes)
	var cell := Vector2i(frame % maxi(1, hframes), frame / maxi(1, hframes))
	var pose := sheet.get_region(Rect2i(cell.x * fw, cell.y * fh, fw, fh))
	var used := pose.get_used_rect()
	if used.size.x <= 0 or used.size.y <= 0:
		pose = sheet.get_region(Rect2i(0, 0, fw, fh))
		used = pose.get_used_rect()
	if used.size.x > 0 and used.size.y > 0:
		pose = pose.get_region(used)
	return pose


# A one-pixel black outline round what's drawn, like the sprites in the game
static func _outlined(img: Image) -> Image:
	var w := img.get_width()
	var h := img.get_height()
	var out := Image.create_empty(w + 2, h + 2, false, Image.FORMAT_RGBA8)
	for y in h:
		for x in w:
			if img.get_pixel(x, y).a > 0.3:
				for d in [Vector2i(0, 1), Vector2i(2, 1), Vector2i(1, 0), Vector2i(1, 2)]:
					out.set_pixelv(Vector2i(x, y) + d, Color.BLACK)
	out.blend_rect(img, Rect2i(Vector2i.ZERO, img.get_size()), Vector2i.ONE)
	return out


# A picture on a see-through canvas the shape of `shape`
static func _placed(img: Image, shape: Vector2i, fill: float, right: float) -> Image:
	var h := roundi(img.get_height() / fill)
	var w := maxi(roundi(h * float(shape.x) / shape.y), img.get_width())
	var canvas := Image.create_empty(w, h, false, Image.FORMAT_RGBA8)
	var x := clampi((w - img.get_width()) / 2 + roundi(w * right), 0, w - img.get_width())
	canvas.blit_rect(img, Rect2i(Vector2i.ZERO, img.get_size()), Vector2i(x, h - img.get_height()))
	return canvas


# The top of a pose
static func _bust(pose: Image) -> Image:
	var h := maxi(1, roundi(pose.get_height() * 0.55))
	var bust := pose.get_region(Rect2i(0, 0, pose.get_width(), h))
	var used := bust.get_used_rect()
	if used.size.x > 0 and used.size.y > 0:
		bust = bust.get_region(Rect2i(used.position.x, 0, used.size.x, h))
	return bust


static func _big_pixels(img: Image, k: int) -> Image:
	var big := img.duplicate() as Image
	big.resize(img.get_width() * k, img.get_height() * k, Image.INTERPOLATE_NEAREST)
	return big


static func _sound(bytes: PackedByteArray, ext: String) -> AudioStream:
	if bytes.is_empty():
		return null
	match ext:
		"ogg":
			return AudioStreamOggVorbis.load_from_buffer(bytes)
		"wav":
			return AudioStreamWAV.load_from_buffer(bytes)
		"mp3":
			var mp3 := AudioStreamMP3.new()
			mp3.data = bytes
			return mp3 if mp3.get_length() > 0.0 else null
	return null


# character.txt
static func _info(text: String) -> Dictionary:
	var out := {}
	for line in text.split("\n"):
		line = line.strip_edges()
		if line == "" or line.begins_with("#") or line.begins_with(";") or not line.contains("="):
			continue
		var key := line.get_slice("=", 0).strip_edges().to_lower().replace(" ", "_")
		var value := line.substr(line.find("=") + 1).strip_edges().trim_prefix("\"").trim_suffix("\"")
		out[key] = value
	return out


static func _text(bytes: PackedByteArray) -> String:
	return bytes.get_string_from_utf8() if not bytes.is_empty() else ""


# FILES

static func _folders(dir: String) -> PackedStringArray:
	if not DirAccess.dir_exists_absolute(dir):
		return PackedStringArray()
	var out := PackedStringArray()
	for d in DirAccess.get_directories_at(dir):
		if not d.begins_with(".") and _clean(d) != "":
			out.append(d)
	out.sort()
	return out


static func _read_folder(path: String) -> Dictionary:
	var files := {}
	var total := 0
	var names := Array(DirAccess.get_files_at(path))
	names.sort()
	for f in names:
		var low := str(f).to_lower()
		if not (low == INFO or low in PICTURES or low.get_extension() in SOUNDS):
			continue
		var bytes := FileAccess.get_file_as_bytes(path + f)
		if bytes.is_empty() or bytes.size() > MAX_FILE or total + bytes.size() > MAX_PACK:
			continue
		total += bytes.size()
		files[low] = bytes
	return files


static func _pack_files(files: Dictionary) -> PackedByteArray:
	var names: Array = files.keys()
	names.sort()
	var ordered := {}
	for f in names:
		ordered[f] = files[f]
	return var_to_bytes(ordered)


# Files someone sent
static func _unpack_files(bytes: PackedByteArray) -> Dictionary:
	if bytes.is_empty() or bytes.size() > MAX_PACK + 65536:
		return {}
	var v = bytes_to_var(bytes)
	if not (v is Dictionary):
		return {}
	var out := {}
	for k in v:
		var low := str(k).to_lower()
		if not (low == INFO or low in PICTURES or low.get_extension() in SOUNDS):
			continue
		if v[k] is PackedByteArray and v[k].size() <= MAX_FILE:
			out[low] = v[k]
	return out


static func _hash(bytes: PackedByteArray) -> String:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(bytes)
	return ctx.finish().hex_encode().substr(0, 8)


static func _id_matches(id: String, bytes: PackedByteArray) -> bool:
	return is_custom(id) and not bytes.is_empty() and id.get_slice("~", 1) == _hash(bytes) \
			and _clean(id.get_slice("~", 0)) == id.get_slice("~", 0) and id.get_slice("~", 0) != ""


# "My Guy!" -> "MyGuy"
static func _clean(text: String) -> String:
	var out := ""
	for ch in text:
		if (ch >= "a" and ch <= "z") or (ch >= "A" and ch <= "Z") or (ch >= "0" and ch <= "9") or ch == "_":
			out += ch
	return out.substr(0, 24)


# FIXING SHEETS UP
# So a sheet doesn't have to match the template exactly: takes out the background and the
# template's lines, fits a sheet of any size onto the grid, and makes one picture into all the poses

# What the game will play, from a picked sheet. {image, notes}
static func check_sheet(sheet: Image, base_id: String, pixel: int = 0) -> Dictionary:
	var base := Content.character(base_id)
	if base == null or base.scene == null:
		return {"image": sheet, "notes": [], "canvas": Vector2i.ZERO, "pixel": 1}
	var node := base.scene.instantiate()
	var spr := node.get_node_or_null("Sprite2D") as Sprite2D
	if spr == null or spr.texture == null:
		node.free()
		return {"image": sheet, "notes": [], "canvas": Vector2i.ZERO, "pixel": 1}
	var tpl := spr.texture.get_image()
	if tpl.is_compressed():
		tpl.decompress()
	var out := tidy(sheet, tpl, spr.hframes, spr.vframes, _stance_frame(node), pixel)
	node.free()
	return out


static func _needs_tidy(sheet: Image, grid: Vector2i) -> bool:
	var k := maxi(1, roundi(float(sheet.get_width()) / grid.x))
	if sheet.get_size() != grid * k:
		return true
	var c := sheet.get_pixel(0, 0)
	return c.a > 0.98 or (c.a > 0.05 and c.r8 == 255 and c.g8 == 0 and c.b8 == 255)


# pixel: how many of the sheet's pixels make one game pixel (0 works it out)
# Returns {image, notes, canvas (one square, in game pixels), pixel}
static func tidy(sheet: Image, tpl: Image, hf: int, vf: int, stance: int, pixel: int = 0) -> Dictionary:
	var img := sheet.duplicate() as Image
	img.convert(Image.FORMAT_RGBA8)
	tpl = tpl.duplicate() as Image
	tpl.convert(Image.FORMAT_RGBA8)
	var notes: Array[String] = []
	_strip_guides(img)
	if _clear_background(img):
		notes.append("Took out the background")
	var base := tpl.get_size()
	var cell := Vector2i(base.x / maxi(1, hf), base.y / maxi(1, vf))
	var sr := Rect2i((stance % hf) * cell.x, (stance / hf) * cell.y, cell.x, cell.y)
	var tall := _used(tpl, sr).size.y
	if tall <= 0:
		tall = cell.y * 3 / 4
	if _blobs(img) <= 3:
		var pose := img.get_region(img.get_used_rect())
		var p := pixel
		if p <= 0:
			p = _blown_up(pose, Rect2i(Vector2i.ZERO, pose.get_size()))
		if p <= 0:
			p = maxi(1, floori(float(pose.get_height()) / tall + 0.3))
		notes.append("One picture, used for every move")
		return _one_pose(pose, tpl, hf, vf, cell, p, notes)
	var uc := Vector2i(img.get_width() / hf, img.get_height() / vf)
	var p := pixel
	if p <= 0:
		# Worked out from how tall they stand, compared with the base character
		var sq := Rect2i((stance % hf) * uc.x, (stance / hf) * uc.y, uc.x, uc.y)
		p = _blown_up(img, sq)
		if p == 0:
			var mine := _used(img, sq).size.y
			p = maxi(1, floori(float(mine) / tall + 0.3)) if mine > 0 else maxi(1, roundi(float(uc.y) / cell.y))
	p = clampi(p, 1, 8)
	if img.get_size() == base * p:
		return {"image": img, "notes": notes, "canvas": cell, "pixel": p}
	return _fit_grid(img, tpl, hf, vf, cell, uc, p, notes)


static func _strip_guides(img: Image) -> void:
	var d := img.get_data()
	var hit := false
	for i in range(0, d.size(), 4):
		if d[i] == 255 and d[i + 1] == 0 and d[i + 2] == 255 and d[i + 3] < 200:
			d[i + 3] = 0
			hit = true
	if hit:
		img.set_data(img.get_width(), img.get_height(), false, Image.FORMAT_RGBA8, d)


# A solid background (the same colour in all four corners) made see-through, from the edges in
static func _clear_background(img: Image) -> bool:
	var w := img.get_width()
	var h := img.get_height()
	var d := img.get_data()
	var c0 := PackedInt32Array([d[0], d[1], d[2], d[3]])
	for p in [w - 1, (h - 1) * w, h * w - 1]:
		var j: int = p * 4
		if d[j + 3] < 250 or absi(d[j] - c0[0]) + absi(d[j + 1] - c0[1]) + absi(d[j + 2] - c0[2]) > BG_TOLERANCE:
			return false
	if c0[3] < 250:
		return false
	var seen := PackedByteArray()
	seen.resize(w * h)
	var queue := PackedInt32Array()
	for x in w:
		queue.append(x)
		queue.append((h - 1) * w + x)
	for y in h:
		queue.append(y * w)
		queue.append(y * w + w - 1)
	var qi := 0
	while qi < queue.size():
		var p := queue[qi]
		qi += 1
		if seen[p] == 1:
			continue
		seen[p] = 1
		var j := p * 4
		if d[j + 3] < 250 or absi(d[j] - c0[0]) + absi(d[j + 1] - c0[1]) + absi(d[j + 2] - c0[2]) > BG_TOLERANCE:
			continue
		d[j + 3] = 0
		var x := p % w
		if x > 0: queue.append(p - 1)
		if x < w - 1: queue.append(p + 1)
		if p >= w: queue.append(p - w)
		if p < (h - 1) * w: queue.append(p + w)
	img.set_data(w, h, false, Image.FORMAT_RGBA8, d)
	return true


# How many separate drawings are on it (roughly)
static func _blobs(img: Image) -> int:
	var small := img.duplicate() as Image
	var f := minf(1.0, 160.0 / maxi(img.get_width(), img.get_height()))
	small.resize(maxi(1, roundi(img.get_width() * f)), maxi(1, roundi(img.get_height() * f)), Image.INTERPOLATE_NEAREST)
	var w := small.get_width()
	var h := small.get_height()
	var d := small.get_data()
	var seen := PackedByteArray()
	seen.resize(w * h)
	var count := 0
	for start in w * h:
		if seen[start] == 1 or d[start * 4 + 3] < 80:
			continue
		var size := 0
		var queue := PackedInt32Array([start])
		seen[start] = 1
		var qi := 0
		while qi < queue.size():
			var p := queue[qi]
			qi += 1
			size += 1
			var px := p % w
			var py := p / w
			for dy in range(-1, 2):
				for dx in range(-1, 2):
					var nx := px + dx
					var ny := py + dy
					if nx < 0 or ny < 0 or nx >= w or ny >= h:
						continue
					var n := ny * w + nx
					if seen[n] == 0 and d[n * 4 + 3] >= 80:
						seen[n] = 1
						queue.append(n)
		if size >= 3:
			count += 1
	return count


# Pixel art made bigger: every pixel a solid k x k block. Returns k, or 0 if it isn't
static func _blown_up(img: Image, r: Rect2i) -> int:
	var u := _used(img, r)
	if u.size.x < 8 or u.size.y < 8:
		return 0
	for k in [4, 3, 2]:
		var ok := true
		# Blocks line up with the used area's edge
		var y := u.position.y
		while ok and y + k <= u.end.y:
			var x := u.position.x
			while x + k <= u.end.x:
				var c := img.get_pixel(x, y)
				for dy in k:
					for dx in k:
						if not img.get_pixel(x + dx, y + dy).is_equal_approx(c):
							ok = false
							break
					if not ok:
						break
				if not ok:
					break
				x += k
			y += k
		if ok:
			return k
	return 0


static func _used(img: Image, r: Rect2i) -> Rect2i:
	var u := img.get_region(r).get_used_rect()
	return Rect2i(u.position + r.position, u.size)


# Where the template's pose stands in a square: bottom middle (or nothing there)
static func _feet(tpl: Image, r: Rect2i) -> Vector2:
	var u := _used(tpl, r)
	if u.size.x <= 0:
		return Vector2(-1, -1)
	return Vector2(u.position.x + u.size.x * 0.5, u.end.y) - Vector2(r.position)


# A pose put in a square, its feet where the template's are
static func _place(out: Image, pose: Image, scale: float, cell_rect: Rect2i, feet: Vector2) -> void:
	var p := pose.duplicate() as Image
	var sz := Vector2i(maxi(1, roundi(p.get_width() * scale)), maxi(1, roundi(p.get_height() * scale)))
	if sz != p.get_size():
		p.resize(sz.x, sz.y, Image.INTERPOLATE_NEAREST)
	var square := Image.create_empty(cell_rect.size.x, cell_rect.size.y, false, Image.FORMAT_RGBA8)
	var at := Vector2i(roundi(feet.x - sz.x * 0.5), roundi(feet.y) - sz.y)
	square.blend_rect(p, Rect2i(Vector2i.ZERO, sz), at)
	out.blit_rect(square, Rect2i(Vector2i.ZERO, cell_rect.size), cell_rect.position)


# How big the squares need to be (game pixels) for poses this size to stand where the template's do.
# The base's square sits in the middle of the bigger one, so the character stays put
static func _canvas_for(tpl: Image, hf: int, vf: int, cell: Vector2i, sizes: Array) -> Vector2i:
	var need := cell
	for cy in vf:
		for cx in hf:
			var g: Vector2 = sizes[cy * hf + cx]
			if g.x <= 0.0:
				continue
			var f := _feet(tpl, Rect2i(cx * cell.x, cy * cell.y, cell.x, cell.y))
			if f.x < 0.0:
				need.x = maxi(need.x, ceili(g.x))
				need.y = maxi(need.y, ceili(g.y))
				continue
			need.x = maxi(need.x, cell.x + 2 * ceili(maxf(g.x * 0.5 - f.x, f.x + g.x * 0.5 - cell.x)))
			need.y = maxi(need.y, cell.y + 2 * ceili(g.y - f.y))
	need += Vector2i(need.x - cell.x, need.y - cell.y) % 2   # even, so the base's square sits dead centre
	return Vector2i(mini(need.x, cell.x * 4), mini(need.y, cell.y * 4))


# Where a square's feet go in the bigger square, in game pixels
static func _feet_in(tpl: Image, cx: int, cy: int, cell: Vector2i, canvas: Vector2i) -> Vector2:
	var f := _feet(tpl, Rect2i(cx * cell.x, cy * cell.y, cell.x, cell.y))
	if f.x < 0.0:
		return f
	return f + Vector2(canvas - cell) * 0.5


static func _finish(out: Image, canvas: Vector2i, p: int, notes: Array[String]) -> Dictionary:
	if out.get_width() > MAX_PICTURE or out.get_height() > MAX_PICTURE:
		var f := minf(float(MAX_PICTURE) / out.get_width(), float(MAX_PICTURE) / out.get_height())
		out.resize(floori(out.get_width() * f), floori(out.get_height() * f), Image.INTERPOLATE_NEAREST)
	return {"image": out, "notes": notes, "canvas": canvas, "pixel": p}


# Same grid, any size: each pose kept pixel for pixel, its feet where the template's are
static func _fit_grid(img: Image, tpl: Image, hf: int, vf: int, cell: Vector2i, uc: Vector2i, p: int, notes: Array[String]) -> Dictionary:
	var used := []
	var sizes := []
	for cy in vf:
		for cx in hf:
			var u := _used(img, Rect2i(cx * uc.x, cy * uc.y, uc.x, uc.y))
			used.append(u)
			sizes.append(Vector2(u.size) / p if u.size.x > 0 else Vector2.ZERO)
	var canvas := _canvas_for(tpl, hf, vf, cell, sizes)
	var out := Image.create_empty(canvas.x * hf * p, canvas.y * vf * p, false, Image.FORMAT_RGBA8)
	for cy in vf:
		for cx in hf:
			var u: Rect2i = used[cy * hf + cx]
			if u.size.x <= 0:
				continue
			var dst := Rect2i(cx * canvas.x * p, cy * canvas.y * p, canvas.x * p, canvas.y * p)
			var feet := _feet_in(tpl, cx, cy, cell, canvas) * p
			if feet.x < 0.0:   # nothing there in the template: keep it where it was drawn, centred
				feet = Vector2(dst.size) * 0.5 + (Vector2(u.position.x + u.size.x * 0.5, u.end.y) - Vector2(cx * uc.x, cy * uc.y) - Vector2(uc) * 0.5)
			_place(out, img.get_region(u), 1.0, dst, feet)
	if canvas != cell:
		notes.append(str(TranslationServer.translate("Squares %d x %d")) % [canvas.x, canvas.y])
	notes.append(str(TranslationServer.translate("Fitted to the %d x %d grid, %dx detail")) % [hf, vf, p])
	return _finish(out, canvas, p, notes)


# One picture: stood in every pose's spot
static func _one_pose(pose: Image, tpl: Image, hf: int, vf: int, cell: Vector2i, p: int, notes: Array[String]) -> Dictionary:
	var sizes := []
	var g := Vector2(pose.get_size()) / p
	for i in hf * vf:
		sizes.append(g)
	var canvas := _canvas_for(tpl, hf, vf, cell, sizes)
	var out := Image.create_empty(canvas.x * hf * p, canvas.y * vf * p, false, Image.FORMAT_RGBA8)
	for cy in vf:
		for cx in hf:
			var feet := _feet_in(tpl, cx, cy, cell, canvas)
			if feet.x < 0.0:
				continue
			_place(out, pose, 1.0, Rect2i(cx * canvas.x * p, cy * canvas.y * p, canvas.x * p, canvas.y * p), feet * p)
	return _finish(out, canvas, p, notes)
