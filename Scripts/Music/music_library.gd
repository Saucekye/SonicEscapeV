class_name MusicLibrary
extends RefCounted
# Custom songs and playlists

const USER_FOLDER := "user://music"
const SAVE_PATH := "user://playlists.cfg"
const EXTENSIONS := ["mp3", "ogg", "wav"]
const GAME_SOUNDTRACK := ""   # the "playing" value for the game's own songs

static var _cache := {}       # id -> AudioStream


# The folders your songs are read from
static func folders() -> Array[String]:
	var out: Array[String] = [ProjectSettings.globalize_path(USER_FOLDER)]
	if not OS.has_feature("editor") and not OS.has_feature("web"):
		var next_to_exe := OS.get_executable_path().get_base_dir().path_join("Music")
		if DirAccess.dir_exists_absolute(next_to_exe):
			out.append(next_to_exe)
	return out


# Phones and the web version have no folder to open: songs are added with ADD SONGS
static func can_open_folder() -> bool:
	return not OS.has_feature("web") and not OS.has_feature("mobile")


# Picked songs, copied into your music folder. How many went in
static func add_files(paths: Array) -> int:
	DirAccess.make_dir_recursive_absolute(USER_FOLDER)
	var n := 0
	for p in paths:
		var bytes := FileAccess.get_file_as_bytes(p)
		if bytes.is_empty() or not str(p).get_extension().to_lower() in EXTENSIONS:
			continue
		var f := FileAccess.open(USER_FOLDER.path_join(str(p).get_file()), FileAccess.WRITE)
		if f:
			f.store_buffer(bytes)
			f.close()
			n += 1
		if str(p).begins_with(FilePicker.IMPORTS):
			DirAccess.remove_absolute(p)
	return n


static func is_yours(id: String) -> bool:
	return id.begins_with("file:" + ProjectSettings.globalize_path(USER_FOLDER))


# Gone from the folder and every playlist
static func delete_song(id: String) -> void:
	if not is_yours(id):
		return
	DirAccess.remove_absolute(id.substr(5))
	_cache.erase(id)
	for name in playlist_names():
		var ids := playlist(name)
		if id in ids:
			while id in ids:
				ids.erase(id)
			save_playlist(name, ids)


static func open_folder() -> void:
	DirAccess.make_dir_recursive_absolute(USER_FOLDER)
	OS.shell_open(ProjectSettings.globalize_path(USER_FOLDER))


# Your song files
static func your_songs() -> Array:
	DirAccess.make_dir_recursive_absolute(USER_FOLDER)
	var out: Array = []
	for folder in folders():
		_scan(folder, out, 0)
	out.sort_custom(func(a, b): return str(a.name).naturalnocasecmp_to(str(b.name)) < 0)
	return out


static func _scan(folder: String, out: Array, depth: int) -> void:
	var dir := DirAccess.open(folder)
	if dir == null:
		return
	for f in dir.get_files():
		if f.get_extension().to_lower() in EXTENSIONS:
			out.append({"id": "file:" + folder.path_join(f), "name": f.get_basename()})
	if depth < 2:
		for d in dir.get_directories():
			_scan(folder.path_join(d), out, depth + 1)


# The game's own songs
static func game_songs(pool: Array) -> Array:
	var out: Array = []
	for s in pool:
		if s is Resource and s.resource_path != "":
			out.append({"id": "game:" + s.resource_path, "name": s.resource_path.get_file().get_basename()})
	return out


static func name_of(id: String) -> String:
	return id.substr(id.find(":") + 1).get_file().get_basename()


# The song for an id, or null if it's gone
static func load_song(id: String) -> AudioStream:
	if id.begins_with("game:"):
		var path := id.substr(5)
		return load(path) as AudioStream if ResourceLoader.exists(path) else null
	if not id.begins_with("file:"):
		return null
	if _cache.has(id):
		return _cache[id]
	var path := id.substr(5)
	if not FileAccess.file_exists(path):
		return null
	var stream: AudioStream = null
	match path.get_extension().to_lower():
		"mp3":
			stream = AudioStreamMP3.load_from_file(path)
		"ogg":
			stream = AudioStreamOggVorbis.load_from_file(path)
		"wav":
			stream = AudioStreamWAV.load_from_file(path)
	if stream == null:
		push_warning("Couldn't play this music file: " + path)
		return null
	# Plays once, then the playlist moves on
	if "loop" in stream:
		stream.set("loop", false)
	if stream is AudioStreamWAV:
		(stream as AudioStreamWAV).loop_mode = AudioStreamWAV.LOOP_DISABLED
	stream.take_over_path(path)
	_cache[id] = stream
	return stream


# Playlists
static func _cfg() -> ConfigFile:
	var cfg := ConfigFile.new()
	cfg.load(SAVE_PATH)
	return cfg


# Playlist names, in the order they were made
static func playlist_names() -> Array:
	var cfg := _cfg()
	return Array(cfg.get_value("order", "names", []))


static func playlist(name: String) -> Array:
	return Array(_cfg().get_value("playlists", name, []))


static func save_playlist(name: String, ids: Array) -> void:
	var cfg := _cfg()
	cfg.set_value("playlists", name, ids)
	var names := Array(cfg.get_value("order", "names", []))
	if not name in names:
		names.append(name)
	cfg.set_value("order", "names", names)
	cfg.save(SAVE_PATH)


static func delete_playlist(name: String) -> void:
	var cfg := _cfg()
	if cfg.has_section_key("playlists", name):
		cfg.erase_section_key("playlists", name)
	var names := Array(cfg.get_value("order", "names", []))
	names.erase(name)
	cfg.set_value("order", "names", names)
	if str(cfg.get_value("settings", "playing", GAME_SOUNDTRACK)) == name:
		cfg.set_value("settings", "playing", GAME_SOUNDTRACK)
	cfg.save(SAVE_PATH)


static func rename_playlist(old_name: String, new_name: String) -> bool:
	new_name = new_name.strip_edges()
	if new_name == "" or new_name == old_name or new_name in playlist_names():
		return false
	var cfg := _cfg()
	var ids = cfg.get_value("playlists", old_name, [])
	cfg.erase_section_key("playlists", old_name)
	cfg.set_value("playlists", new_name, ids)
	var names := Array(cfg.get_value("order", "names", []))
	var i := names.find(old_name)
	if i >= 0:
		names[i] = new_name
	cfg.set_value("order", "names", names)
	if str(cfg.get_value("settings", "playing", GAME_SOUNDTRACK)) == old_name:
		cfg.set_value("settings", "playing", new_name)
	cfg.save(SAVE_PATH)
	return true


# A name for a new playlist that isn't taken yet
static func new_name() -> String:
	var names := playlist_names()
	var n := 1
	while ("Playlist %d" % n) in names:
		n += 1
	return "Playlist %d" % n


# Which playlist the levels play
static func playing() -> String:
	var p := str(_cfg().get_value("settings", "playing", GAME_SOUNDTRACK))
	return p if p in playlist_names() else GAME_SOUNDTRACK


static func set_playing(name: String) -> void:
	var cfg := _cfg()
	cfg.set_value("settings", "playing", name)
	cfg.save(SAVE_PATH)


static func shuffle() -> bool:
	return bool(_cfg().get_value("settings", "shuffle", false))


static func set_shuffle(on: bool) -> void:
	var cfg := _cfg()
	cfg.set_value("settings", "shuffle", on)
	cfg.save(SAVE_PATH)


# The songs of the playlist that's playing
static func playing_songs() -> Array:
	var name := playing()
	if name == GAME_SOUNDTRACK:
		return []
	var out: Array = []
	for id in playlist(name):
		var s := load_song(str(id))
		if s:
			out.append(s)
	return out
