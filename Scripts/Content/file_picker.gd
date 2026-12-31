class_name FilePicker
extends RefCounted
# Picking and saving files on PC, phones and the web version
# Picked files are copied into user://imports so every platform reads them the same way

const IMPORTS := "user://imports/"
const PICTURES := ["png", "jpg", "jpeg", "webp"]
const SONGS := ["mp3", "ogg", "wav"]
const MIME := {"png": "image/png", "jpg": "image/jpeg", "jpeg": "image/jpeg", "webp": "image/webp",
	"mp3": "audio/mpeg", "ogg": "audio/ogg", "wav": "audio/wav", "zip": "application/zip", "json": "application/json"}

static var _keep := []        # web callbacks have to stay alive
static var _dialog: FileDialog


# done gets an Array of paths you can read (empty if nothing picked)
static func pick(host: Node, types: Array, what: String, done: Callable, multiple := false) -> void:
	if OS.has_feature("web"):
		_web_pick(types, done, multiple)
		return
	var d := _get_dialog(host)
	d.file_mode = FileDialog.FILE_MODE_OPEN_FILES if multiple else FileDialog.FILE_MODE_OPEN_FILE
	d.title = str(TranslationServer.translate("Pick ")) + what
	_set_filters(d, types, what)
	_connect(d, func(paths: PackedStringArray) -> void: done.call(_copy_in(paths, types)))
	d.popup_centered_ratio(0.7)


# Copies left over from picking
static func clear() -> void:
	for f in DirAccess.get_files_at(IMPORTS):
		DirAccess.remove_absolute(IMPORTS + f)


# done gets "" when saved, or what went wrong
static func save(host: Node, bytes: PackedByteArray, file_name: String, done: Callable) -> void:
	var ext := file_name.get_extension().to_lower()
	if OS.has_feature("web"):
		JavaScriptBridge.download_buffer(bytes, file_name, MIME.get(ext, "application/octet-stream"))
		done.call("")
		return
	var d := _get_dialog(host)
	d.file_mode = FileDialog.FILE_MODE_SAVE_FILE
	d.title = str(TranslationServer.translate("Save ")) + file_name
	d.current_file = file_name
	_set_filters(d, [ext], ext.to_upper())
	_connect(d, func(paths: PackedStringArray) -> void:
		var f := FileAccess.open(paths[0], FileAccess.WRITE)
		if f == null:
			done.call("Couldn't save there")
			return
		f.store_buffer(bytes)
		f.close()
		done.call(""))
	d.popup_centered_ratio(0.7)


static func _get_dialog(host: Node) -> FileDialog:
	if not is_instance_valid(_dialog):
		_dialog = FileDialog.new()
		_dialog.use_native_dialog = true
		_dialog.access = FileDialog.ACCESS_FILESYSTEM
	if _dialog.get_parent() != host:
		if _dialog.get_parent():
			_dialog.get_parent().remove_child(_dialog)
		host.add_child(_dialog)
	return _dialog


static func _set_filters(d: FileDialog, types: Array, what: String) -> void:
	d.clear_filters()
	var mimes: Array = types.map(func(t): return MIME.get(t, ""))
	d.add_filter(", ".join(types.map(func(t): return "*." + t)), what, ",".join(mimes.filter(func(m): return m != "")))


# One answer per pick, whichever way it's picked
static func _connect(d: FileDialog, on_paths: Callable) -> void:
	for s in ["file_selected", "files_selected", "canceled"]:
		for c in d.get_signal_connection_list(s):
			d.disconnect(s, c.callable)
	d.file_selected.connect(func(p: String) -> void: on_paths.call(PackedStringArray([p])), CONNECT_ONE_SHOT)
	d.files_selected.connect(on_paths, CONNECT_ONE_SHOT)


# Phones hand back links, not files: copy them in
static func _copy_in(paths: PackedStringArray, types: Array) -> Array:
	var out := []
	for p in paths:
		var bytes := FileAccess.get_file_as_bytes(p)
		if bytes.is_empty():
			continue
		var path := _store(p.uri_decode().get_file(), bytes, types)
		if path != "":
			out.append(path)
	return out


static func _store(file_name: String, bytes: PackedByteArray, types: Array) -> String:
	var ext := file_name.get_extension().to_lower()
	if not ext in types:
		ext = kind_of(bytes)        # no name or a wrong one: go by what's inside
		if not ext in types:
			return ""
		file_name = (file_name.get_basename() if file_name.get_basename() != "" else "file") + "." + ext
	file_name = file_name.validate_filename()
	DirAccess.make_dir_recursive_absolute(IMPORTS)
	var f := FileAccess.open(IMPORTS + file_name, FileAccess.WRITE)
	if f == null:
		return ""
	f.store_buffer(bytes)
	f.close()
	return IMPORTS + file_name


# What a file is, from its first bytes
static func kind_of(b: PackedByteArray) -> String:
	if b.size() < 12:
		return ""
	if b[0] == 0x89 and b[1] == 0x50:
		return "png"
	if b[0] == 0xFF and b[1] == 0xD8:
		return "jpg"
	if b.slice(0, 4).get_string_from_ascii() == "RIFF":
		return "webp" if b.slice(8, 12).get_string_from_ascii() == "WEBP" else "wav"
	if b.slice(0, 4).get_string_from_ascii() == "OggS":
		return "ogg"
	if b.slice(0, 3).get_string_from_ascii() == "ID3" or (b[0] == 0xFF and (b[1] & 0xE0) == 0xE0):
		return "mp3"
	if b[0] == 0x50 and b[1] == 0x4B:
		return "zip"
	return ""


# The web version: the browser's own file picker
static func _web_pick(types: Array, done: Callable, multiple: bool) -> void:
	JavaScriptBridge.eval("""
	window.sePick = function(accept, multiple, cb) {
		var i = document.createElement('input');
		i.type = 'file'; i.accept = accept; i.multiple = multiple; i.style.display = 'none';
		document.body.appendChild(i);
		i.onchange = async function() {
			var out = [];
			for (const f of i.files) {
				const b = new Uint8Array(await f.arrayBuffer());
				let s = '';
				for (let k = 0; k < b.length; k += 0x8000) s += String.fromCharCode.apply(null, b.subarray(k, k + 0x8000));
				out.push(f.name, btoa(s));
			}
			i.remove();
			cb(JSON.stringify(out));
		};
		i.click();
	};""", true)
	var cb := JavaScriptBridge.create_callback(func(args: Array) -> void:
		var list = JSON.parse_string(str(args[0]))
		var out := []
		if list is Array:
			for k in range(0, list.size() - 1, 2):
				var path := _store(str(list[k]), Marshalls.base64_to_raw(str(list[k + 1])), types)
				if path != "":
					out.append(path)
		done.call(out))
	_keep.append(cb)
	var accept := ",".join(types.map(func(t): return "." + t) + types.map(func(t): return MIME.get(t, "")).filter(func(m): return m != ""))
	JavaScriptBridge.get_interface("window").sePick(accept, multiple, cb)
