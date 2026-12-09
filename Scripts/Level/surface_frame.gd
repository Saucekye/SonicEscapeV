extends RefCounted
# Bends the ground's surface strip round curves and loops, like Sonic Advance's tiles.
# For every solid pixel near a walkable edge: how far in from that edge it is, and how far
# along the edge (so the strip follows the curve instead of being stretched straight down).

const FACING_DOWN := 0.55   # edges facing more downward than this get no strip (undersides)

static var _cache := {}     # mask key -> frame image


const END_SLACK := 1.5      # how far (quarter pixels) the strip may spill past the end of an edge
const F := 4                # worked out at a quarter of the mask's size (smooth enough, much faster)


# mask: the layer's solid pixels; band: how deep the strip and its shadow go (layer pixels)
# Returns an RGBAF image at 1/F size: R = distance in from the edge (999 = none), G = distance along it,
# BA = which way is in
# (both in the mask's own pixels)
static func build(mask: Image, band: int, key: String = "") -> Image:
	if key != "" and _cache.has(key):
		return _cache[key]
	var small := mask.duplicate() as Image
	small.convert(Image.FORMAT_RGBA8)
	small.resize(maxi(1, mask.get_width() / F), maxi(1, mask.get_height() / F), Image.INTERPOLATE_BILINEAR)
	var w := small.get_width()
	var h := small.get_height()
	var data := small.get_data()
	var solid := PackedByteArray()
	solid.resize(w * h)
	for i in w * h:
		solid[i] = 1 if data[i * 4 + 3] > 127 else 0
	band = ceili(float(band) / F) + 1

	# 1. Walkable edge pixels: solid, with open air next to them, not facing down
	var edge := PackedInt32Array()
	var normal := {}   # edge pixel -> which way is in
	var is_edge := PackedByteArray()
	is_edge.resize(w * h)
	for y in h:
		var row := y * w
		for x in w:
			if solid[row + x] == 0:
				continue
			var up := y > 0 and solid[row - w + x] == 1
			var dn := y < h - 1 and solid[row + w + x] == 1
			var lf := solid[row + maxi(x - 1, 0)] == 1      # carries on past the chunk's ends
			var rt := solid[row + mini(x + 1, w - 1)] == 1
			if up and dn and lf and rt:
				continue
			# Which way is open: the air round it, added up
			var n := Vector2.ZERO
			for dy in range(-2, 3):
				var yy := y + dy
				for dx in range(-2, 3):
					if yy < 0 or yy >= h or solid[yy * w + clampi(x + dx, 0, w - 1)] == 0:
						n += Vector2(dx, dy)
			if n.length_squared() < 0.01 or n.normalized().y > FACING_DOWN:
				continue
			edge.append(row + x)
			normal[row + x] = -n.normalized()
			is_edge[row + x] = 1
	# 2. Distance along each run of edge pixels, starting from its left end at that x
	var along := PackedFloat32Array()
	along.resize(w * h)
	var seen := PackedByteArray()
	seen.resize(w * h)
	var order := Array(edge)
	order.sort_custom(func(a, b): return a % w < b % w)   # left ends first
	const STEPS := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1),
		Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1)]
	for start in order:
		if seen[start] == 1:
			continue
		seen[start] = 1
		along[start] = float(start % w) * F
		var queue := [start]
		var qi := 0
		while qi < queue.size():
			var c: int = queue[qi]
			qi += 1
			var cx := c % w
			var cy := c / w
			for d in STEPS:
				var nx: int = cx + d.x
				var ny: int = cy + d.y
				if nx < 0 or ny < 0 or nx >= w or ny >= h:
					continue
				var ni := ny * w + nx
				if is_edge[ni] == 1 and seen[ni] == 0:
					seen[ni] = 1
					along[ni] = along[c] + (1.0 if d.x == 0 or d.y == 0 else 1.4142) * F
					queue.append(ni)

	# Smoothed along the edge, so the strip doesn't wobble
	for pass_i in 6:
		var next_u := {}
		var next_n := {}
		for e in edge:
			var ex: int = e % w
			var ey: int = e / w
			var su: float = along[e]
			var sn: Vector2 = normal[e]
			var cnt := 1.0
			# Which way along goes up, so each neighbour can say what along should be here
			# (a plain average pulls the ends of a run inwards and stretches the strip there)
			var t := Vector2(-sn.y, sn.x)
			var lean := 0.0
			for d in STEPS:
				var nx: int = ex + d.x
				var ny: int = ey + d.y
				if nx >= 0 and ny >= 0 and nx < w and ny < h and is_edge[ny * w + nx] == 1:
					lean += (along[ny * w + nx] - along[e]) * t.dot(Vector2(d))
			if lean < 0.0:
				t = -t
			for d in STEPS:
				var nx: int = ex + d.x
				var ny: int = ey + d.y
				if nx < 0 or ny < 0 or nx >= w or ny >= h:
					continue
				var ni := ny * w + nx
				if is_edge[ni] == 1 and absf(along[ni] - along[e]) < F * 3.0:
					su += along[ni] - t.dot(Vector2(d)) * F
					sn += normal[ni]
					cnt += 1.0
			next_u[e] = su / cnt
			next_n[e] = sn.normalized() if sn.length() > 0.001 else normal[e]
		for e in edge:
			along[e] = next_u[e]
			normal[e] = next_n[e]

	# 3. Spread inwards from the edge: each solid pixel takes its nearest edge pixel
	var dist := PackedFloat32Array()
	dist.resize(w * h)
	dist.fill(999.0)
	var src := PackedInt32Array()
	src.resize(w * h)
	src.fill(-1)
	var queue := Array(edge)
	for e in edge:
		dist[e] = 0.0
		src[e] = e
	var qi := 0
	while qi < queue.size():
		var c: int = queue[qi]
		qi += 1
		var s: int = src[c]
		var sx := s % w
		var sy := s / w
		var cx := c % w
		var cy := c / w
		for d in STEPS:
			var nx: int = cx + d.x
			var ny: int = cy + d.y
			if nx < 0 or ny < 0 or nx >= w or ny >= h:
				continue
			var ni := ny * w + nx
			var nd := Vector2(nx - sx, ny - sy).length()
			if solid[ni] == 0 and (nd > 2.0 or solid[c] == 0):
				continue   # a little way out into the air too, so the edge blends smoothly
			if nd > band or nd >= dist[ni] - 0.01:
				continue
			# Past the end of an edge run: stop square, instead of smearing the last bit of strip round
			var sn: Vector2 = normal[s]
			var off := Vector2(nx - sx, ny - sy)
			if absf(off.dot(Vector2(-sn.y, sn.x))) > END_SLACK + 0.3 * absf(off.dot(sn)):
				continue
			dist[ni] = nd
			src[ni] = s
			queue.append(ni)

	var out := PackedFloat32Array()
	out.resize(w * h * 4)
	for i in w * h:
		var d := dist[i] * F if dist[i] < 900.0 else 999.0
		out[i * 4] = -d if solid[i] == 0 and d < 900.0 else d   # outside the edge: negative
		if src[i] >= 0:
			var nn: Vector2 = normal[src[i]]
			out[i * 4 + 1] = along[src[i]]
			out[i * 4 + 2] = nn.x
			out[i * 4 + 3] = nn.y
		else:
			out[i * 4 + 3] = 1.0
	var img := Image.create_from_data(w, h, false, Image.FORMAT_RGBAF, out.to_byte_array())
	if key != "":
		_cache[key] = img
	return img
