extends Node
# Sends custom characters between players

signal arrived(id: String)

const PIECE := 12000          # bytes per message
const PER_FRAME := 3
const WAIT_BEFORE_ASKING_AGAIN := 20.0

var net: Node
var _asked := {}       # id -> when we asked
var _parts := {}       # id -> {"n": count, "got": {i: bytes}, "from": peer}
var _out: Array = []   # pieces to send


func setup(n: Node) -> void:
	net = n


# Someone picked a character
func saw(who: int, id: String, base: String) -> void:
	if not CustomCharacters.is_custom(id) or who == net.my_id:
		return
	CustomCharacters.expect(id, base)
	if _have(id):
		return
	var at: float = _asked.get(id, -1000.0)
	if _now() - at < WAIT_BEFORE_ASKING_AGAIN:
		return
	_asked[id] = _now()
	net.send({"t": "cc_want", "id": id, "to": who})


func handle(m: Dictionary) -> void:
	var who := int(m.get("from", 0))
	var id := str(m.get("id", ""))
	match str(m.get("t", "")):
		"cc_want":
			var bytes := CustomCharacters.pack(id)
			if bytes.is_empty():
				return
			for q in _out:
				if q[0] == who and q[1] == id:
					return   # already on its way
			var n := ceili(float(bytes.size()) / PIECE)
			for i in n:
				_out.append([who, id, i, n, Marshalls.raw_to_base64(bytes.slice(i * PIECE, (i + 1) * PIECE))])
		"cc_part":
			if not _asked.has(id) or _have(id):
				return   # only what we asked for
			var n := int(m.get("n", 0))
			var i := int(m.get("i", -1))
			if n <= 0 or n > ceili(float(CustomCharacters.MAX_PACK + 65536) / PIECE) or i < 0 or i >= n:
				return
			var p: Dictionary = _parts.get(id, {})
			if p.is_empty() or int(p.n) != n:
				p = {"n": n, "got": {}}
				_parts[id] = p
			p.got[i] = Marshalls.base64_to_raw(str(m.get("d", "")))
			if p.got.size() < n:
				return
			var bytes := PackedByteArray()
			for k in n:
				bytes.append_array(p.got[k])
			_parts.erase(id)
			if CustomCharacters.install(id, bytes):
				arrived.emit(id)
			else:
				print("[Net] a custom character from %dP didn't load (%s)" % [who, id])


func _process(_delta: float) -> void:
	var sent := 0
	while not _out.is_empty() and sent < PER_FRAME:
		# Through the server
		var ws: WebSocketPeer = net.get("_ws")
		if ws and ws.get_current_outbound_buffered_amount() > 32000:
			return
		var q: Array = _out.pop_front()
		if not net.peers.has(q[0]):
			continue
		net.send({"t": "cc_part", "to": q[0], "id": q[1], "i": q[2], "n": q[3], "d": q[4]})
		sent += 1


func _have(id: String) -> bool:
	for e in Content.characters():
		if e.id == id:
			return true
	return false


func _now() -> float:
	return Time.get_ticks_msec() / 1000.0
