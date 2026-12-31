extends Node
# Stand still long enough and the team talks to each other: a few lines in speech bubbles over their heads.
# Alone, your character mutters something. Any move or button and they stop.
# Added by player_controller.gd. All the lines are at the bottom.

@export var idle_time := 6.0           ## seconds standing still before someone talks
@export var again_after := 14.0        ## seconds before the next chat (if you're still standing there), up to 1.8x that
@export var quiet := 0.35              ## chance, when someone would talk, nobody does: a quiet moment
@export var quiet_time := Vector2(12.0, 25.0)   ## how long a quiet moment lasts (seconds, between)
@export var line_time := 2.6           ## how long each line stays (plus a bit for long ones)
@export var type_speed := 45.0         ## letters a second
@export var reach := 700.0             ## teammates further than this don't join in

const FONT := preload("res://Fonts/diest64.ttf")
const COLORS := {
	"Sonic": Color(0.35, 0.6, 1.0), "Tails": Color(1.0, 0.72, 0.3), "Knuckles": Color(1.0, 0.38, 0.35),
	"Amy": Color(1.0, 0.5, 0.75), "Rouge": Color(0.85, 0.6, 1.0), "Blaze": Color(0.75, 0.5, 1.0),
	"Cream": Color(1.0, 0.82, 0.6), "MetalSonic": Color(1.0, 0.3, 0.3), "Silver": Color(0.5, 1.0, 0.92),
	"Sage": Color(0.35, 0.85, 1.0), "Surge": Color(0.65, 0.88, 1.0),
}
const NAMES := {"MetalSonic": "Metal Sonic"}
const MOVE_ACTIONS := ["ui_left", "ui_right", "ui_up", "ui_down", "ui_accept", "airspin", "trick", "airup", "crouch"]

var _still := 0.0
var _talking := false
var _bubble: Node2D
var _speaker: Node2D
var _recent: Array = []


func _process(delta: float) -> void:
	var lead := get_tree().get_first_node_in_group("active_player") as CharacterBody2D
	if lead == null or not _calm(lead):
		_still = 0.0
		if _talking:
			_stop()
		if _gathered:
			_release()
		return
	_still += delta
	if not _talking and _still >= idle_time:
		if randf() < quiet:
			# a quiet moment: nobody says anything for a while, they just hang out
			_still = idle_time - randf_range(quiet_time.x, quiet_time.y)
		else:
			_still = idle_time - again_after * randf_range(1.0, 1.8)   # the next chat waits a while
			_chat(lead)
	if _bubble and is_instance_valid(_speaker):
		_place(_bubble, _speaker)
	# once they've walked over, they turn to whoever's talking
	if _talking and is_instance_valid(_speaker):
		for c in _cast:
			if c != _speaker and _free(c) and absf(c.motion.x) < 10.0:
				_look(c, _speaker.global_position.x)


# Standing there doing nothing, with nothing else going on
func _calm(p: CharacterBody2D) -> bool:
	if p.get("is_player_dead") or not p.is_on_floor() or absf(p.motion.x) > 5.0 or absf(p.motion.y) > 50.0:
		return false
	for a in MOVE_ACTIONS:
		if p.inp_pressed(a):
			return false
	if Pause.visible or Pause.current_scene == "Boss" or get_tree().paused or Engine.time_scale < 1.0:
		return false
	if p.get("super_showing"):
		return false
	if Test.level > 0 and Test.level % 4 == 0 and not Test.in_rest_area:
		return false   # a boss floor
	return true


func _team(lead: Node2D) -> Array:
	var out := [lead]
	for c in get_tree().get_nodes_in_group("all_characters"):
		if c != lead and c is Node2D and c.is_visible_in_tree() and not c.get("is_player_dead") \
				and c.global_position.distance_to(lead.global_position) < reach and not out.has(c):
			out.append(c)
	return out


static func _id(c: Node) -> String:
	return str(c.get_meta("character_id", c.get("character_id")))


# --- Picking what to say ---

func _chat(lead: Node2D) -> void:
	var team := _team(lead)
	var by_id := {}
	for c in team:
		by_id[_id(c)] = c
	# Everything that could be said right now, with who'd say it. Particular ones (these two, this group,
	# this moment) come up more than the any-of-them ones
	var chats: Array = []   # [key, weight, script]
	for g in GROUPS:
		if _all_here(g.who, by_id):
			chats.append([g.lines[0][1], 3.0, _cast_named(g.lines, by_id)])
	for pair in PAIRS:
		if _all_here(pair.who, by_id):
			chats.append([pair.lines[0][1], 3.0, _cast_named(pair.lines, by_id)])
	var cast: Array = team.duplicate()
	cast.shuffle()
	if lead.get("my_rings") != null and int(lead.my_rings) == 0:
		cast.erase(lead)
		cast.push_front(lead)   # the one with no rings brings it up
	for c in MOMENTS:
		if _moment(c.when, lead) and cast.size() >= int(c.get("needs", 1)):
			chats.append([c.lines[0][1], 4.0, _cast_roles(c.lines, cast)])
	for st in STORIES:
		if by_id.has(st.teller) and team.size() >= int(st.get("needs", 2)):
			var listeners: Array = team.filter(func(x): return _id(x) != st.teller)
			listeners.shuffle()
			chats.append([st.lines[0][1], 2.5, _cast_roles(st.lines, [by_id[st.teller]] + listeners)])
	if team.size() >= 4:
		for g4 in ANY_FOUR:
			chats.append([g4[0][1], 1.5, _cast_roles(g4, cast)])
	if team.size() >= 3:
		for g3 in ANY_GROUP:
			var roles: Array = []
			for i in g3.size():
				roles.append([i % 3, g3[i]])
			chats.append([g3[0], 1.0, _cast_roles(roles, cast)])
	if team.size() > 1:
		for a in team:
			for line in ASK.get(_id(a), ASK.Sonic):
				var b: Node2D = team.filter(func(x): return x != a).pick_random()
				chats.append([line, 0.6, [[a, line], [b, (REPLY.get(_id(b), REPLY.Sonic) as Array).pick_random()]]])
	for line in SOLO.get(_id(lead), SOLO.Sonic):
		chats.append([line, 0.5 if team.size() > 1 else 1.0, [[lead, line]]])
	_rescue_chats(team, chats)
	# Nothing said twice this run till everything that fits has been heard
	var heard := _heard()
	var fresh: Array = chats.filter(func(c): return not heard.has(c[0]))
	if fresh.is_empty():
		for c in chats:
			heard.erase(c[0])   # heard it all with these friends here: start over
		fresh = chats
	if fresh.is_empty():
		return
	var total := 0.0
	for c in fresh:
		total += float(c[1])
	var r := randf() * total
	var pick: Array = fresh[0]
	for c in fresh:
		r -= float(c[1])
		if r <= 0.0:
			pick = c
			break
	heard[pick[0]] = true
	_play(pick[2])


# --- Miku (or an OC in her place): carried, or close by, they talk to her and she talks back ---

const SAVED := preload("res://Scripts/Effects/miku_saved.gd")
@export var rescue_weight := 3.5   ## how much more likely a chat with Miku / an OC is than the rest, when she's there

static func _is_rescue(n: Node) -> bool:
	return n is CharacterBody2D and SAVED.is_rescue(n)

static func _is_miku(n: Node) -> bool:
	return n.is_in_group("Miku")

# Every Miku / OC near you, and who's carrying her (null if nobody)
func _rescues(team: Array) -> Array:
	var out: Array = []
	var lead: Node2D = team[0]
	var found: Array = []
	for c in team:
		var h = c.get("held_item")
		if is_instance_valid(h) and h is Node and _is_rescue(h) and not found.has(h):
			found.append(h)
			out.append([h, c])
	var scene := get_tree().current_scene
	if scene:
		for n in scene.find_children("*", "CharacterBody2D", true, false):
			if found.has(n) or not _is_rescue(n) or not n.is_visible_in_tree() or n.get("knocked_off") or n.get("is_spinning"):
				continue
			if n.global_position.distance_to(lead.global_position) < reach:
				found.append(n)
				out.append([n, null])
	return out

func _rescue_chats(team: Array, chats: Array) -> void:
	for r in _rescues(team):
		var her: Node2D = r[0]
		var carrier: Node2D = r[1]
		var miku := _is_miku(her)
		# the one carrying her (or anyone, if nobody is) says something to her, and she answers
		var talkers: Array = [carrier] if carrier else team
		for c in talkers:
			var id := _id(c)
			var held_lines: Dictionary = MIKU_HELD if miku else OC_HELD
			var near_lines: Dictionary = MIKU_NEAR if miku else OC_NEAR
			if carrier:
				for l in held_lines.get(id, held_lines.ANY):
					chats.append([l[0], rescue_weight, _rescue_script(l, c, her)])
			for l in near_lines.get(id, near_lines.ANY):
				chats.append([l[0], rescue_weight * (0.5 if carrier else 1.0), _rescue_script(l, c, her)])
		# she starts one herself
		for l in (MIKU_SAYS if miku else OC_SAYS):
			if carrier or not l[0].begins_with("@"):
				var other: Node2D = carrier if carrier else team.pick_random()
				chats.append([l[0], rescue_weight * 0.7, _rescue_script(l, her, other, true)])

# A rescue chat's lines alternate: first speaker, then the other, and so on ("@" at the start: only when carried)
func _rescue_script(lines: Array, a: Node2D, b: Node2D, _she_starts := false) -> Array:
	var out: Array = []
	for i in lines.size():
		out.append([a if i % 2 == 0 else b, (lines[i] as String).trim_prefix("@")])
	return out


func _all_here(who: Array, by_id: Dictionary) -> bool:
	for w in who:
		if not by_id.has(w):
			return false
	return true


func _cast_named(lines: Array, by_id: Dictionary) -> Array:
	var out: Array = []
	for l in lines:
		out.append([by_id[l[0]], l[1]])
	return out


func _cast_roles(lines: Array, cast: Array) -> Array:
	var out: Array = []
	for l in lines:
		out.append([cast[int(l[0]) % cast.size()], l[1]])
	return out


# What's been said this run (kept on Test, so it lasts from floor to floor; a new run clears it)
func _heard() -> Dictionary:
	if not Test.has_meta("banter_heard"):
		Test.set_meta("banter_heard", {})
	return Test.get_meta("banter_heard")


func _moment(when: String, lead: Node2D) -> bool:
	match when:
		"rest":
			return Test.in_rest_area
		"boss_next":
			return not Test.in_rest_area and Test.level % 4 == 3
		"after_boss":
			return Test.level % 4 == 1 and Test.level > 1
		"deep":
			return Test.level >= 12 and not Test.in_rest_area
		"early":
			return Test.level <= 2 and not Test.in_rest_area
		"broke":
			return lead.get("my_rings") != null and int(lead.my_rings) == 0
		"rich":
			return lead.get("my_rings") != null and int(lead.my_rings) >= 100
	return false


# Whoever's talking turns to the others, and they turn to listen
func _face(speaker: Node2D, script: Array) -> void:
	var others: Array = []
	for l in script:
		if is_instance_valid(l[0]) and l[0] != speaker and not others.has(l[0]):
			others.append(l[0])
	if others.is_empty():
		return
	var mid := Vector2.ZERO
	for o in others:
		mid += o.global_position
	mid /= others.size()
	_look(speaker, mid.x)
	for o in others:
		_look(o, speaker.global_position.x)


func _look(who: Node2D, x: float) -> void:
	var spr := who.get_node_or_null("Sprite2D") as Sprite2D
	if spr and absf(x - who.global_position.x) > 4.0:
		spr.flip_h = x < who.global_position.x


func _play(script: Array) -> void:
	_talking = true
	_lead = get_tree().get_first_node_in_group("active_player")
	_cast = []
	for l in script:
		if is_instance_valid(l[0]) and not _cast.has(l[0]):
			_cast.append(l[0])
	_lively = randf() < lively and (Test.display == null or Test.display.get("lively_chats") != false)
	_gather()
	if _cast.size() > 1 and _lively:
		await (Engine.get_main_loop() as SceneTree).create_timer(0.5).timeout   # a moment to come over
	for i in script.size():
		var line: Array = script[i]
		if not _talking:
			return
		var who: Node2D = line[0]
		if not is_instance_valid(who):
			break
		_face(who, script)
		_act(who, line[1], script, i)
		await _say(who, line[1])
		if not _talking:
			return
		await (Engine.get_main_loop() as SceneTree).create_timer(0.25).timeout
	_talking = false


# --- The bubble: pixel art at the characters' pixel size, white with a black outline and a little tail ---

const TEXT_PX := 2          ## text pixel size (whole pixels of the characters' size; 2 = easy to read)
const WRAP := 70            ## longest line, in text pixels
const PAD := Vector2i(5, 4) ## space round the text, in pixels
const RADIUS := 4           ## rounded corners, in pixels
const TAIL := 4             ## tail length, in pixels

# Metal Sonic only beeps: any line with real words he gets (the lines anyone can say) turns into beeps,
# keeping its feel ("...", "?", "!")
static var _beep_word: RegEx
func _beeps(text: String) -> String:
	if _beep_word == null:
		_beep_word = RegEx.new()
		_beep_word.compile("^(b+e+p+|b+o+p+|b+z+t+|bwe+e*o+|bwe+p+|bweeeooo)$")
	var words := []
	for w in text.to_lower().split(" ", false):
		var bare := w.strip_edges().trim_prefix("...").rstrip(".,!?~*")
		if bare != "":
			words.append(bare)
	var all_beeps := true
	for w in words:
		if not _beep_word.search(w):
			all_beeps = false
	if all_beeps:
		return text
	var pool := ["beep", "boop", "bzzt", "bweep", "beep"]
	var n := clampi(words.size() / 2, 1, 4)
	var out := []
	for i in n:
		out.append(pool[(hash(text) + i * 7) % pool.size()])
	var said := " ".join(out)
	said = said.substr(0, 1).to_upper() + said.substr(1)
	var t := text.strip_edges()
	var end := "."
	for e in ["?!", "!?", "...", "!", "?"]:
		if t.ends_with(e):
			end = e
			break
	if t.begins_with("..."):
		said = "..." + said.to_lower()
	return said + end


func _say(who: Node2D, text: String) -> void:
	if _id(who).to_lower().replace(" ", "").contains("metal") or str(who.scene_file_path).to_lower().contains("metalsonic"):
		text = _beeps(text)   # Metal Sonic only ever beeps
	else:
		text = tr(text)
	if _bubble:
		_bubble.queue_free()
	var px := _px(who)
	var size := 8 * TEXT_PX
	var lines := _wrap(text, size)
	var bubble := Node2D.new()
	bubble.z_index = 50
	bubble.scale = Vector2.ONE * px
	var pic := Sprite2D.new()
	pic.centered = false
	pic.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	bubble.add_child(pic)
	var words := Label.new()
	words.text = "\n".join(lines)
	words.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED   # already translated
	words.add_theme_font_override("font", FONT)
	words.add_theme_font_size_override("font_size", size)
	words.add_theme_color_override("font_color", Color(0.06, 0.06, 0.1))
	words.add_theme_constant_override("line_spacing", -2 * TEXT_PX)
	words.add_theme_stylebox_override("normal", StyleBoxEmpty.new())   # no padding from the game's theme
	words.add_theme_constant_override("outline_size", 0)
	words.add_theme_constant_override("shadow_offset_x", 0)
	words.add_theme_constant_override("shadow_offset_y", 0)
	words.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	words.position = Vector2(PAD.x, PAD.y - 1)
	words.visible_characters_behavior = TextServer.VC_CHARS_AFTER_SHAPING   # laid out once: nothing shifts as it types
	bubble.add_child(words)
	(who.get_parent() if who.get_parent() else self).add_child(bubble)
	# the box is sized from the words as they're really drawn, so it always covers every letter
	var drawn := words.get_minimum_size()
	words.visible_characters = 0
	# (this font draws each letter a little wider than its spacing, so room for the last one's overhang)
	var box := Vector2i(int(ceil(drawn.x)) + PAD.x * 2 + 4 * TEXT_PX, int(ceil(drawn.y)) + PAD.y * 2 + TEXT_PX)
	pic.texture = _bubble_texture(box)
	bubble.set_meta("box", box)
	_bubble = bubble
	_speaker = who
	_place(bubble, who)
	# GBA style: the box opens in a few hard frames, then the letters tick on one by one
	words.visible = false
	await _steps(pic, box, false)
	if not is_instance_valid(bubble):
		return
	words.visible = true
	var shown := 0
	var total := words.get_total_character_count()
	while shown < total and is_instance_valid(bubble) and _bubble == bubble:
		shown += 1
		words.visible_characters = shown
		var c := words.text.substr(mini(shown - 1, words.text.length() - 1), 1)
		await (Engine.get_main_loop() as SceneTree).create_timer(1.0 / type_speed * (4.0 if c in [".", "!", "?", ","] else 1.0)).timeout   # a beat after punctuation
	await (Engine.get_main_loop() as SceneTree).create_timer(line_time + text.length() * 0.02).timeout
	if is_instance_valid(bubble) and _bubble == bubble:
		await _close(bubble)
		if _bubble == bubble:
			_bubble = null


const STEP_TIME := 1.0 / 30.0   ## each frame of the box opening or closing (2 frames at 60)
const STEPS := [0.34, 0.67]     ## the in-between sizes it goes through

# The box opening (or closing) in steps, growing out of the tail, each step a real pixel box
func _steps(pic: Sprite2D, box: Vector2i, closing: bool) -> void:
	var sizes: Array = STEPS.duplicate()
	if closing:
		sizes.reverse()
	for k in sizes:
		if not is_instance_valid(pic):
			return
		var b := Vector2i(maxi(int(box.x * k), RADIUS * 2 + 12), maxi(int(box.y * k), RADIUS * 2 + 1))
		pic.texture = _bubble_texture(b)
		pic.position = Vector2(0, box.y - b.y)   # the tail stays put
		await (Engine.get_main_loop() as SceneTree).create_timer(STEP_TIME).timeout
	if is_instance_valid(pic) and not closing:
		pic.texture = _bubble_texture(box)
		pic.position = Vector2.ZERO


func _close(bubble: Node2D) -> void:
	var pic := bubble.get_child(0) as Sprite2D
	bubble.get_child(1).visible = false
	await _steps(pic, bubble.get_meta("box"), true)
	if is_instance_valid(bubble):
		bubble.queue_free()


func _wrap(text: String, size: int) -> Array:
	var lines: Array = []
	var line := ""
	# Japanese has no spaces, so it can break between any two letters
	var gap = "" if TranslationServer.get_locale().begins_with("ja") else " "
	var words = text.split(gap) if gap != "" else Array(text.split(""))
	for w in words:
		var test = w if line == "" else line + gap + w
		if FONT.get_string_size(test, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x > WRAP * TEXT_PX and line != "":
			lines.append(line)
			line = w
		else:
			line = test
	if line != "":
		lines.append(line)
	return lines


# The bubble picture: rounded box, 1 pixel black outline, white inside, tail down on the left
static func _bubble_texture(box: Vector2i) -> Texture2D:
	var w := box.x
	var h := box.y + TAIL
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var inside := func(x: int, y: int) -> bool:
		if x < 0 or y < 0 or x >= w:
			return false
		if y < box.y:
			var cx: float = clampf(x + 0.5, RADIUS, w - RADIUS)
			var cy: float = clampf(y + 0.5, RADIUS, box.y - RADIUS)
			return Vector2(x + 0.5 - cx, y + 0.5 - cy).length() <= RADIUS + 0.01
		# the tail: a little point under the left side
		var d := y - box.y
		var left := 6 + d
		return x >= left and x < left + maxi(TAIL - d, 1) * 2 - d
	for y in h:
		for x in w:
			if not inside.call(x, y):
				continue
			var edge: bool = not inside.call(x - 1, y) or not inside.call(x + 1, y) or not inside.call(x, y - 1) or not inside.call(x, y + 1)
			img.set_pixel(x, y, Color(0.06, 0.06, 0.1) if edge else Color.WHITE)
	return ImageTexture.create_from_image(img)


# Above their head, the tail pointing at them, on the pixel grid
# Miku and the OCs aren't drawn at the characters' size: their bubbles still are (1:1 with the characters' pixels)
func _px(who: Node2D) -> float:
	if _is_rescue(who):
		return 1.125
	var spr := who.get_node_or_null("Sprite2D") as Node2D
	return absf(spr.global_scale.y) if spr else 1.125

func _head(who: Node2D, px: float) -> Vector2:
	var spr := who.get_node_or_null("Sprite2D") as Sprite2D
	if _is_rescue(who) and spr:
		var r := spr.get_rect()
		return spr.to_global(Vector2(0.0, r.position.y + r.size.y * 0.12))   # the top of her head (the sheets have a little room above)
	return ((spr.global_position if spr else who.global_position) as Vector2) + Vector2(0, HEAD_TOP) * px

func _place(bubble: Node2D, who: Node2D) -> void:
	var px := _px(who)
	var head := _head(who, px)
	var box: Vector2i = bubble.get_meta("box")
	var at := head + Vector2(-8.0, -(box.y + TAIL)) * px
	bubble.global_position = (at / px).round() * px


func _exit_tree() -> void:
	_release()


func _stop() -> void:
	_talking = false
	if _bubble and is_instance_valid(_bubble):
		_close(_bubble)
	_bubble = null


# --- Moving about and reacting while they talk ---
# Only the followers walk; the one you're playing stays put (you're standing still), they just turn and react

const SPACING := 50.0     ## how far apart friends stand chatting
const STEP := 36.0        ## a step back
const CLOSE := 34.0       ## walking right up to someone
const WANDER := 0.15      ## chance, each line, that someone not talking wanders round to someone else's other side
@export var lively := 0.65 ## chance a chat's acted out (walking over, their animations); the rest they stay idle.
                          ## The "Lively Chats" setting off: always idle

var _lead: Node2D
var _cast: Array = []
var _gathered := false
var _lively := false      # this chat's acted out

func _free(c) -> bool:
	return is_instance_valid(c) and c != _lead and c is CharacterBody2D and "chat_x" in c and c.get("is_player") == false \
			and not c.get("is_player_dead")

func _walk(c, x: float) -> void:
	if _free(c) and _lively:
		c.chat_x = _safe_x(c, x)
		_gathered = true

# Not off a ledge or through a wall: pull the spot back toward them till there's floor and nothing in the way
func _safe_x(c: CharacterBody2D, x: float) -> float:
	var space := c.get_world_2d().direct_space_state
	var from := c.global_position
	var tx := x
	for k in 6:
		var down := PhysicsRayQueryParameters2D.create(Vector2(tx, from.y - 20.0), Vector2(tx, from.y + 140.0), c.collision_mask, [c.get_rid()])
		var across := PhysicsRayQueryParameters2D.create(from + Vector2(0, -20.0), Vector2(tx, from.y - 20.0), c.collision_mask, [c.get_rid()])
		if not space.intersect_ray(down).is_empty() and space.intersect_ray(across).is_empty():
			return tx
		tx = lerpf(from.x, tx, 0.55)
	return from.x

func _release() -> void:
	_gathered = false
	for c in get_tree().get_nodes_in_group("all_characters"):
		if is_instance_valid(c) and "chat_x" in c:
			c.chat_x = NAN
			c.chat_anim = ""

# Everyone in the chat comes in close, each staying on the side they're on
func _gather() -> void:
	if not is_instance_valid(_lead) or _cast.size() < 2:
		return
	var lx := _lead.global_position.x
	var anchor: Node2D = _lead if _cast.has(_lead) else _cast[0]
	var ax := anchor.global_position.x if anchor != _lead else lx
	var ppl: Array = _cast.filter(func(c): return _free(c) and c != anchor)
	ppl.sort_custom(func(a, b): return absf(a.global_position.x - ax) < absf(b.global_position.x - ax))
	var used := {-1: 0, 1: 0}
	for c in ppl:
		var side := -1 if c.global_position.x < ax else 1
		used[side] += 1
		_walk(c, ax + side * SPACING * used[side])

# Who a line's said to: whoever answers, or whoever spoke before, or the nearest one
func _to(script: Array, i: int, who: Node2D) -> Node2D:
	for j in [i + 1, i - 1, i + 2, i - 2]:
		if j >= 0 and j < script.size() and is_instance_valid(script[j][0]) and script[j][0] != who:
			return script[j][0]
	return null

static var _moods := {}
static func _mood(text: String) -> String:
	if _moods.is_empty():
		var src := {
			"angry": "\\b(shut up|idiot|knucklehead|faker|grr+|how dare|hmph|quit it|stop it|take that back|seriously\\?!)",
			"blush": "(\\bblush|embarrass|flatter|\\byou think so\\?|\\baw+ shucks|^n-no\\b|\\bstop it, you)",
			"love": "\\b(love|cute|crush|handsome|darling|date|kiss|sweetie|my hero|adorable)",
			"shock": "(\\?!|!\\?|\\bwhoa\\b|\\bno way\\b|\\bwait, what\\b)",
			"scared": "\\b(scary|scared|ghost|creepy|afraid|eek|terrif)",
			"sad": "\\b(miss (him|her|them|you|home)|sad|cry|crying|sniff|lonely|alone|i'm sorry for)\\b",
			"gloom": "(^great\\.\\.\\.|\\bfigures\\b|\\bof course\\.|\\bwhy me\\b|\\bdoomed\\b|\\bhopeless\\b)",
			"sigh": "(\\bsigh\\b|\\bugh\\b|\\bwhatever\\b|\\bhaa+h\\b|\\bannoying\\b)",
			"nervous": "(\\b(um+|uh+|sorry|oops|er)\\b|^heh\\.\\.\\.|\\b([a-z])-\\3)",
			"dots": "^\\.\\.\\.",
			"confused": "^(huh|eh|what)\\b[^!]*\\?$",
			"notice": "(^oh!|^ooh|\\bi got it\\b|\\bthat's it!|^wait!|\\bi know!)",
			"leave": "\\b(i'm out|leave me alone|forget it|never mind|i'm leaving|bye|later[.,!])",
			"approach": "(^hey[,!]|\\bpsst\\b|\\bcome here\\b|^listen|^look[,!]|\\bcheck this\\b|between you and me|c'mere)",
			"think": "\\b(hmm+|i wonder|perhaps|do you ever|what is|why do|is it)\\b",
			"proud": "\\b(i'm the best|the fastest|ultimate|perfect|beautiful|gorgeous|treasure|jewel|shiny)\\b",
			"happy": "(\\bha(ha)+|\\bhe(he)+|\\bha!|\\b(yes|awesome|yay|woo+|let's go|cool|nice|best|great)\\b.*!$)",
			"excited": "(!!|\\byes!|\\byay!|\\bwoo+!)",
		}
		for k in src:
			var r := RegEx.new()
			r.compile(src[k])
			_moods[k] = r
	var t := text.to_lower().strip_edges()
	for k in ["angry", "blush", "love", "shock", "scared", "leave", "sad", "gloom", "sigh", "nervous", "dots", "confused", "notice",
			"approach", "think", "proud", "excited", "happy"]:
		if (_moods[k] as RegEx).search(t):
			return k
	return ""

# What they do with what they're saying
func _act(who: Node2D, text: String, script: Array, i: int) -> void:
	var to := _to(script, i, who)
	var away := func(a: Node2D, b: Node2D) -> float: return 1.0 if a.global_position.x >= b.global_position.x else -1.0
	var mood := _mood(text)
	_react(who, to, mood, text)
	match mood:
		"angry":
			_anim(who, "ready", 1.2)   # leaning in
			if to:
				if _free(who):
					_walk(who, to.global_position.x + away.call(who, to) * CLOSE)   # right up in their face
				elif _free(to):
					_walk(to, to.global_position.x + away.call(to, who) * STEP)     # they back off
		"blush":
			_anim(who, "Crouch", 0.7)   # shrinks a bit
			if to and _free(who):
				_walk(who, who.global_position.x + away.call(who, to) * STEP * 0.6)   # a shy step back
		"love":
			_anim(who, "trick1", 0.8)
			_hop(who, 1)
			if to and _free(who):
				_walk(who, to.global_position.x + away.call(who, to) * CLOSE)
		"shock":
			_anim(who, "skid", 0.6)   # rocks back
		"nervous":
			_anim(who, "skid", 0.8)   # leaning back
			if to and _free(who):
				_walk(who, who.global_position.x + away.call(who, to) * STEP)    # a step back
		"dots":
			_anim(who, "wait", 1.6)
		"confused":
			pass
		"scared":
			_anim(who, "Crouch", 1.2)   # ducks
			if to and _free(who):
				_walk(who, to.global_position.x + away.call(who, to) * CLOSE * 0.8)   # sticks close to someone
		"sad":
			_anim(who, "Crouch", 1.4)
		"gloom":
			_anim(who, "wait", 1.6)
		"sigh":
			_anim(who, "wait", 1.4)
		"notice":
			_anim(who, "ready", 0.6)
			_hop(who, 1)
		"proud":
			_anim(who, "trick2", 1.0)   # showing off
		"excited":
			_anim(who, "trick1", 0.7)
			_hop(who, 2)
		"leave":
			if to and _free(who):
				_walk(who, who.global_position.x + away.call(who, to) * STEP * 3.0)   # walks off a bit
		"approach":
			_anim(who, "ready", 0.8)
			if to:
				if _free(who):
					_walk(who, to.global_position.x + away.call(who, to) * CLOSE)
				elif _free(to):
					_walk(to, who.global_position.x + away.call(to, who) * CLOSE)  # they come over to you
		"think":
			_anim(who, "ready", 1.6)   # looking up, thinking
		"happy":
			_hop(who, 2)
			for c in _cast:
				if c != who and randf() < 0.35:
					_hop(c, 1)   # it's catching
	# no particular feeling: still some body language as they talk
	if mood == "" or mood == "leave":
		var t := text.strip_edges()
		if t.ends_with("!"):
			if randf() < 0.5:
				_anim(who, "trick" + str(randi_range(1, 4)), 0.5)   # a bit of a pose
			else:
				_hop(who, 1)
		elif t.ends_with("?"):
			_anim(who, "ready", 0.7)   # leaning in, asking
		elif randf() < 0.4:
			_anim(who, ["ready", "wait"].pick_random(), 0.6)   # a gesture
	# now and then someone not talking wanders round to someone else's other side
	if randf() < WANDER and _cast.size() >= 3:
		var idle: Array = _cast.filter(func(c): return _free(c) and c != who and c != to)
		if not idle.is_empty():
			var w: Node2D = idle.pick_random()
			var o: Node2D = _cast.filter(func(c): return c != w).pick_random()
			_walk(w, o.global_position.x + away.call(o, w) * SPACING)

# How the one it's said to (and the rest) take it
func _react(who: Node2D, to: Node2D, mood: String, text: String) -> void:
	if not _lively or to == null:
		return
	var later := func(c: Node2D, anim: String, secs: float, wait: float) -> void:
		await (Engine.get_main_loop() as SceneTree).create_timer(wait).timeout
		if _talking:
			_anim(c, anim, secs)
	match mood:
		"angry":
			later.call(to, "skid", 0.7, 0.3)      # taken aback
		"love", "proud":
			later.call(to, "Crouch", 0.6, 0.35)   # flustered / unimpressed
		"shock", "scared":
			for c in _cast:
				if c != who and randf() < 0.6:
					later.call(c, "skid", 0.5, randf_range(0.1, 0.3))   # it spreads
		"sad", "gloom":
			later.call(to, "wait", 1.2, 0.4)      # quiet for a moment
		"excited", "happy", "notice":
			later.call(to, "ready", 0.5, 0.3)
		"confused":
			later.call(to, "ready", 0.6, 0.3)     # looking up, thinking how to explain


func _anim(c: Node2D, anim: String, secs: float) -> void:
	if not _lively or not is_instance_valid(c) or not "chat_anim" in c:
		return
	c.chat_anim = anim
	await (Engine.get_main_loop() as SceneTree).create_timer(secs).timeout
	if is_instance_valid(c) and c.chat_anim == anim:
		c.chat_anim = ""

# A little hop on the spot (the picture only, in whole pixels; not you, you're standing still)
func _hop(c: Node2D, times: int) -> void:
	if not _lively or not _free(c) or c.has_meta("hopping"):
		return
	var spr := c.get_node_or_null("Sprite2D") as Sprite2D
	if spr == null:
		return
	c.set_meta("hopping", true)
	var base := spr.offset
	for t in times:
		for h in [2, 4, 5, 5, 4, 2, 0]:
			if not is_instance_valid(spr):
				return
			spr.offset = base + Vector2(0, -h)
			await (Engine.get_main_loop() as SceneTree).create_timer(1.0 / 30.0).timeout
	if is_instance_valid(spr):
		spr.offset = base
	if is_instance_valid(c):
		c.remove_meta("hopping")

const HEAD_TOP := -30.0   ## the top of their head, from the middle of their picture, in their pixels (emotes sit on it)

# ---------------------------------------------------------------------------------------------
# The lines

# Alone
const SOLO := {
	"Sonic": ["I could go for a chili dog right about now.", "Taking five. Even the fastest thing alive needs a breather.", "If this place floods, I'm out. Just saying.", "No Eggman robots in ages. Where'd the big guy go?", "Never thought I'd say it, but... where IS Egghead?"],
	"Tails": ["I left the Tornado parked illegally again...", "Note to self: add cup holders to the Tornado.", "Two tails, zero breaks. That's my life.", "I've been scanning Eggman's old frequencies. Total silence."],
	"Knuckles": ["I don't chuckle. I'd rather flex.", "If Eggman vanishing is one of his tricks... I'm not falling for it.", "Who's guarding the Master Emerald right now? Nobody. Great.", "Eggman gone quiet? That's when you worry."],
	"Amy": ["My tarot cards said Sonic would notice me today!", "Piko Piko Hammer, polished and ready.", "Sonic's probably thinking about me. Probably.", "Even Eggman doesn't deserve to just disappear."],
	"Rouge": ["I can smell a gemstone from a mile away. Ooh.", "Club Rouge doesn't run itself, you know.", "Beauty, brains, and wings. Life's unfair, I know.", "My contacts haven't heard a peep from the Doctor. That's not normal."],
	"Blaze": ["Marine would never stop talking right now.", "I am a princess. I do not 'hang out.'", "The Sol Emeralds feel far away here.", "When a tyrant goes missing, something worse usually took his place."],
	"Cream": ["Mama packed me a sandwich! Cheese ate it.", "I said please and thank you to a Badnik. It didn't say anything back.", "Cheese, don't wander off!", "I hope Mr. Eggman is eating his vegetables, wherever he is."],
	"MetalSonic": ["Beep... boop. Bzzt.", "...beep.", "BEEP BEEP BEEP!", "Bweeeooo...", "...Beep? Boop?"],
	"Silver": ["It's no use! ...Wait, what am I standing here for?", "My time was peaceful, you know. Then Eggman vanished... and it started falling apart.", "I've been tricked into chasing the wrong guy before. Never again.", "Whatever happened when Eggman went missing... it's erasing futures. Mine included."],
	"Sage": ["I wonder if Father's out there somewhere. I hope he's okay.", "Odds of Sonic sitting still for long: 0.3%.", "I calculated a shortcut. Nobody asked."],
	"Surge": ["If Starline was here, I'd zap his glasses right off his beak.", "Kit would've panicked by now.", "Standing around makes my fur go all staticky.", "Eggman's missing? Good. ...Mostly good. Weird, though."],
}

# One of them asks the others...
const ASK := {
	"Sonic": ["Anyone up for chili dogs after this?", "Who's slowing us down? Knuckles?", "Rate my last loop. Go."],
	"Tails": ["Has anyone seen my wrench?", "Who wants a Tornado ride after this?", "Did anyone else notice we keep running in circles?"],
	"Knuckles": ["Anyone else feel like we're being watched?", "Who here can punch through a wall? Just me?", "Wait, are we being tricked right now?"],
	"Amy": ["Does anyone know Sonic's favorite flower?", "Should I make lunch for Sonic? Like, just him?", "Who thinks I'd look cute in a wedding dress?"],
	"Rouge": ["Which one of you is worth robbing?", "Who's buying me something shiny when we're done?", "Anyone seen a big, gullible echidna?"],
	"Blaze": ["Does anyone here take anything seriously?", "Is it always this loud with you all?", "Who decided to stop here?"],
	"Cream": ["Is everyone hungry? I have cookies!", "Can Cheese be on the team too?", "Do you think Mr. Eggman is lonely, wherever he is?"],
	"MetalSonic": ["Beep? Boop?", "Bweep bweep?"],
	"Silver": ["Has anyone actually read a map today?", "Does anyone know what year it is? Asking for me.", "Who's the real threat here? Be honest."],
	"Sage": ["I keep scanning for Father's signal. Nothing yet.", "Who wants their odds of survival? They're not great.", "Who keeps stepping on my hologram?"],
	"Surge": ["Who wants to get zapped? Volunteers?", "Can we go break something?", "Who's the slowest? I'll start the roast."],
}

# ...and another answers
const REPLY := {
	"Sonic": ["Easy. Next question.", "Can't hear you, I'm too fast.", "Only if there's chili dogs."],
	"Tails": ["Technically, yes. Practically, no.", "Let me run the numbers first.", "I'll build something for that!"],
	"Knuckles": ["No. Next.", "I'm not falling for that.", "Do I look like I know?"],
	"Amy": ["Only if Sonic says yes!", "Ask me nicely or meet my hammer.", "Ooh, I love that!"],
	"Rouge": ["Cute question, sugar.", "That'll cost you.", "Not with that attitude, hon."],
	"Blaze": ["...I'll allow it.", "No.", "Why must everything be a contest?"],
	"Cream": ["Okay! Cheese says okay too!", "Um... maybe?", "That sounds fun!"],
	"MetalSonic": ["Bzzt.", "...", "Beep. Boop."],
	"Silver": ["It's no use asking me!", "Sure! ...Wait, what?", "In the future, that's illegal."],
	"Sage": ["Calculating... no.", "Statistically? Absolutely not.", "I'll pretend I didn't hear that."],
	"Surge": ["Whatever. Sure.", "Ugh, fine.", "Zap first, questions later."],
}

# Two of them in particular
const PAIRS := [

	# --- ones who'd never normally hang out ---
	{who = ["Cream", "Surge"], lines = [["Cream", "Miss Surge, your hair is so sparkly!"], ["Surge", "It's static. It hurts if you touch it."], ["Cream", "Can I touch it?"], ["Surge", "...Did you hear the part where it hurts?"], ["Cream", "Ow! ...It's sparkly though!"], ["Surge", "Kid, you're terrifying."]]},
	{who = ["Cream", "MetalSonic"], lines = [["Cream", "Hello, Mr. Metal! Would you like some tea?"], ["MetalSonic", "...Beep?"], ["Cream", "It's chamomile!"], ["MetalSonic", "Beep boop."], ["Cream", "He said yes! Cheese, get the good cups!"], ["MetalSonic", "...Bzzt."]]},
	{who = ["Sage", "Rouge"], lines = [["Rouge", "So you're the AI who can get into anything?"], ["Sage", "In theory."], ["Rouge", "Bank vaults? Museum security?"], ["Sage", "I see where this is going."], ["Rouge", "Partners. Fifty-fifty."], ["Sage", "I'm telling Knuckles."], ["Rouge", "...Sixty-forty?"]]},
	{who = ["Blaze", "Knuckles"], lines = [["Knuckles", "So you guard the Sol Emeralds?"], ["Blaze", "And you guard the Master Emerald."], ["Knuckles", "Huh. We're the same."], ["Blaze", "We are not the same. I have a kingdom."], ["Knuckles", "I have an island!"], ["Blaze", "...Fine. We're a little the same."], ["Knuckles", "Guardians' club. I'll make jackets."]]},
	{who = ["Silver", "Rouge"], lines = [["Rouge", "Ooh, a time traveler. Tell me, what's worth stealing in the future?"], ["Silver", "It used to be nice. Quiet, even."], ["Rouge", "Used to?"], ["Silver", "Since Eggman went missing, futures are just... gone. Whole ones."], ["Rouge", "...Then let's make sure there's still one worth robbing."]]},
	{who = ["Surge", "Blaze"], lines = [["Surge", "Fire, huh? Bet lightning's faster."], ["Blaze", "Speed isn't everything."], ["Surge", "Says the slow one."], ["Blaze", "Says the one whose hair is smoking."], ["Surge", "...It's supposed to do that."]]},
	{who = ["Cream", "Sage"], lines = [["Cream", "Miss Sage, do robots dream?"], ["Sage", "I'm not a robot. But I do run simulations when I'm idle."], ["Cream", "What do you simulate?"], ["Sage", "Mostly... everyone being okay."], ["Cream", "That's a nice dream."], ["Sage", "...Yes. I suppose it is."]]},
	{who = ["Knuckles", "Silver"], lines = [["Knuckles", "Arm wrestle. Right now."], ["Silver", "I'll use my powers."], ["Knuckles", "That's cheating!"], ["Silver", "Your arms are basically superpowers too!"], ["Knuckles", "...Fair. Fine. Both of us, no powers."], ["Silver", "Then you win. Obviously."], ["Knuckles", "I KNOW."]]},
	{who = ["MetalSonic", "Silver"], lines = [["Silver", "Metal, in my future... there are robots like you everywhere."], ["MetalSonic", "Beep."], ["Silver", "They're not as cool, though."], ["MetalSonic", "...Boop."], ["Silver", "Was that a thank you?"], ["MetalSonic", "BEEP."], ["Silver", "It was. I'm keeping it."]]},
	{who = ["Tails", "Blaze"], lines = [["Tails", "Blaze, can I measure how hot your fire gets?"], ["Blaze", "Why?"], ["Tails", "Science!"], ["Blaze", "...Fine. One flame."], ["Tails", "Okay, the thermometer melted. That's a good sign. I think."]]},
	{who = ["Rouge", "Cream"], lines = [["Cream", "Miss Rouge, what's your job?"], ["Rouge", "I'm a... treasure hunter, sweetie."], ["Cream", "Like pirates?!"], ["Rouge", "Sure. Pirates."], ["Cream", "Can I be a pirate too?"], ["Rouge", "Ask your mother first."], ["Cream", "MAMA SAID NO LAST TIME."]]},
	{who = ["Sage", "Blaze"], lines = [["Sage", "You never relax, Blaze. Statistically, it's concerning."], ["Blaze", "Neither do you."], ["Sage", "I'm an AI. I don't need to."], ["Blaze", "And yet you ran a simulation of me relaxing."], ["Sage", "...How did you know that?"], ["Blaze", "You just told me."]]},
	{who = ["MetalSonic", "Amy"], lines = [["Amy", "Metal, you can't kidnap me anymore. We're friends now."], ["MetalSonic", "Beep."], ["Amy", "Friends don't kidnap friends."], ["MetalSonic", "...Boop?"], ["Amy", "Not even a little!"]]},
	{who = ["Surge", "Cream", "MetalSonic"], lines = [["Cream", "Tea party! Miss Surge, Mr. Metal, sit!"], ["Surge", "How did I get roped into this?"], ["MetalSonic", "Beep."], ["Cream", "Pinkies up!"], ["Surge", "...I don't even have a pinky out. I have gloves."], ["MetalSonic", "Bweeeoo."], ["Cream", "Mr. Metal's pinky is perfect!"]]},

	# --- longer ones, some deeper ---
	{who = ["Sage", "Sonic"], lines = [["Sage", "Sonic, can I ask you something?"], ["Sonic", "Shoot."], ["Sage", "Do you think I'm alive?"], ["Sonic", "You laugh at my jokes. Sometimes."], ["Sage", "That's not a scientific answer."], ["Sonic", "You worry about your dad. You worry about us."], ["Sonic", "Sounds pretty alive to me."], ["Sage", "...Thank you. I'll be saving that."]]},
	{who = ["Sage", "Tails"], lines = [["Tails", "Sage, what's it like being made of code?"], ["Sage", "What's it like being made of cells?"], ["Tails", "...I never really think about it."], ["Sage", "Neither do I. Until someone asks."], ["Tails", "Sorry."], ["Sage", "Don't be. I like that you asked."], ["Tails", "We're both just stuff that learned to care, huh?"], ["Sage", "That might be the best definition I've heard."]]},
	{who = ["Sage", "Knuckles"], lines = [["Sage", "Knuckles, you've guarded one rock your whole life."], ["Knuckles", "It's not a ROCK."], ["Sage", "Do you ever wonder if you chose that?"], ["Knuckles", "...I was born to protect it."], ["Sage", "I was built to serve my father. Then I chose something else."], ["Knuckles", "So you're saying I could quit?"], ["Sage", "I'm saying staying means more when it's a choice."], ["Knuckles", "...Huh. I think I still choose the rock."], ["Sage", "It's not a rock."], ["Knuckles", "THANK you."]]},
	{who = ["Sage", "Amy"], lines = [["Amy", "Sage, can an AI fall in love?"], ["Sage", "I don't know. Can a hedgehog chase one for years?"], ["Amy", "Hey!"], ["Sage", "I mean it kindly. You never stop hoping."], ["Sage", "If that's what love looks like... I'd like to understand it."], ["Amy", "...That's actually really sweet."], ["Sage", "...Don't tell anyone I said that."]]},
	{who = ["Sage", "Silver"], lines = [["Silver", "My future was fine. Then Eggman disappeared, and now futures are breaking."], ["Sage", "I've run that simulation. Several times."], ["Silver", "And?"], ["Sage", "Every time, someone refuses to give up. Usually you."], ["Silver", "So the future can change?"], ["Sage", "Futures are just probabilities waiting for someone stubborn."], ["Silver", "...It's no use. I think I'm going to cry."]]},
	{who = ["Sage", "MetalSonic"], lines = [["Sage", "Hello, Metal."], ["MetalSonic", "Beep."], ["Sage", "You were built to be Sonic. I was built to help Father. And now he's gone."], ["MetalSonic", "...Beep boop."], ["Sage", "Yes. I wonder that too. Whether we're more than what we're for."], ["MetalSonic", "Bzzt."], ["Sage", "...I'll take that as a maybe."]]},
	{who = ["Sage", "Surge"], lines = [["Surge", "So Eggman made you. Starline... remade me."], ["Sage", "Different labs. Same kind of story."], ["Surge", "I hate that."], ["Sage", "I used to. Now I think: they made the start. We make the rest."], ["Surge", "...That's annoyingly wise."], ["Sage", "I have a lot of processing time."]]},
	{who = ["Silver", "Blaze"], lines = [["Blaze", "Silver. Do you ever regret coming back here?"], ["Silver", "To the past? Sometimes. It's loud. There's chili dogs."], ["Blaze", "I'm being serious."], ["Silver", "...No. Every time I come back, I get to fix something."], ["Silver", "And sometimes I get to see you."], ["Blaze", "..."], ["Blaze", "Keep your rocks still. They're floating again."]]},
	{who = ["Blaze", "Cream"], lines = [["Cream", "Miss Blaze, is it hard being a princess?"], ["Blaze", "It's hard being responsible for everyone."], ["Cream", "Even when you're tired?"], ["Blaze", "Especially then."], ["Cream", "Who takes care of you, then?"], ["Blaze", "...I've never thought about that."], ["Cream", "Then I will! Cheese too!"], ["Blaze", "...Thank you, Cream."]]},
	{who = ["Surge", "Tails"], lines = [["Tails", "Surge, why are you always so angry?"], ["Surge", "Because Starline turned me into a weapon."], ["Tails", "That's awful."], ["Surge", "Yeah. So I'm angry. It's the one thing that's mine."], ["Tails", "Being a hero could be yours too."], ["Surge", "...Don't push it, fox boy."], ["Surge", "...But maybe."]]},
	{who = ["Sonic", "Knuckles"], lines = [["Knuckles", "Sonic, why do you keep doing this?"], ["Sonic", "Doing what?"], ["Knuckles", "Running at every danger. Every time."], ["Sonic", "Because if I stop, someone else has to."], ["Knuckles", "...That's surprisingly deep."], ["Sonic", "Also it's fun."], ["Knuckles", "There it is."]]},
	{who = ["Sonic", "Tails"], lines = [["Tails", "Sonic, what if one day you're not fast enough?"], ["Sonic", "Then I'll have you."], ["Tails", "What if I'm not smart enough?"], ["Sonic", "Then we'll figure it out together. Like always."], ["Tails", "...You really believe that?"], ["Sonic", "Buddy, I've seen you build a plane out of a toaster."], ["Tails", "It was TWO toasters."]]},
	{who = ["Amy", "Sonic"], lines = [["Amy", "Sonic... why do you always run away from me?"], ["Sonic", "I don't run AWAY. I just... run."], ["Amy", "That's not an answer."], ["Sonic", "...Being still's hard for me, Amy."], ["Amy", "I know. That's why I keep catching up."], ["Sonic", "Heh. You're the only one who can."], ["Amy", "WAS THAT A COMPLIMENT?!"], ["Sonic", "And there goes the moment."]]},
	{who = ["Knuckles", "Rouge"], lines = [["Rouge", "Ever get lonely up on Angel Island, Knuckles?"], ["Knuckles", "Never."], ["Rouge", "Not even a little?"], ["Knuckles", "...Sometimes I talk to the Emerald."], ["Rouge", "Does it talk back?"], ["Knuckles", "No. That's kind of the problem."], ["Rouge", "Aw. Poor lonely knucklehead."], ["Knuckles", "Don't pity me!"], ["Rouge", "Pity? Oh no, hon. I'm enjoying this."]]},
	{who = ["Silver", "Sonic"], lines = [["Silver", "Sonic, do you believe in destiny?"], ["Sonic", "Nope. I believe in running."], ["Silver", "But everything I've seen says the future's set."], ["Sonic", "And how many times have you changed it?"], ["Silver", "...A lot, actually."], ["Sonic", "Then it's not destiny. It's a suggestion."]]},
	{who = ["Tails", "MetalSonic"], lines = [["MetalSonic", "Beep beep boop. Bzzt."], ["Tails", "He says hi. ...I think."]]},
	{who = ["Sonic", "Tails"], lines = [["Tails", "Sonic, you can't swim, right?"], ["Sonic", "I CAN swim. I just choose to sink."]]},
	{who = ["Sage", "Sonic"], lines = [["Sage", "Sonic... you'll help me find him, won't you?"], ["Sonic", "Course. That's what we're here for."], ["Sage", "Even though he's tried to destroy you a hundred times?"], ["Sonic", "Hundred and twelve. And yeah. Even then."]]},
	{who = ["Sage", "Tails"], lines = [["Tails", "Any trace of your dad's signal?"], ["Sage", "Fragments. Something keeps scrambling it."], ["Tails", "Then we unscramble it. Together."], ["Sage", "...Together. I like the sound of that."]]},
	{who = ["Sage", "Knuckles"], lines = [["Knuckles", "So Eggman just... vanished?"], ["Sage", "No messages. No robots. Nothing."], ["Knuckles", "Trust me, he'll turn up. He always does."], ["Sage", "I hope you're right."]]},
	{who = ["Sonic", "Tails"], lines = [["Sonic", "Hey Tails, what's the plan?"], ["Tails", "You run in and I fix everything you break."], ["Sonic", "Classic."]]},
	{who = ["Sonic", "Tails"], lines = [["Tails", "You're... just standing there. You okay?"], ["Sonic", "Yeah! Just enjoying the view for once."], ["Tails", "Huh. Didn't know you did that."], ["Sonic", "Runs feel better after a breather, buddy."]]},
	{who = ["Sonic", "Knuckles"], lines = [["Sonic", "Knux, how many times did Eggman trick you?"], ["Knuckles", "That's... classified."], ["Sonic", "Is it more than ten?"], ["Knuckles", "CLASSIFIED."]]},
	{who = ["Sonic", "Knuckles"], lines = [["Knuckles", "I could beat you in a fight, you know."], ["Sonic", "Sure, if I stood still."], ["Knuckles", "...You ARE standing still."]]},
	{who = ["Sonic", "Amy"], lines = [["Amy", "Sonic! When this is over, it's a date!"], ["Sonic", "Look over there! A distraction!"], ["Amy", "That doesn't even work anymore!"]]},
	{who = ["Sonic", "Amy"], lines = [["Amy", "Sonic, I made you a chili dog!"], ["Sonic", "...Okay, that's actually really sweet."], ["Amy", "Is that a yes to the date?!"], ["Sonic", "I didn't say that!"]]},
	{who = ["Knuckles", "Rouge"], lines = [["Rouge", "Miss me, Knuckles?"], ["Knuckles", "No."], ["Rouge", "You're blushing, knucklehead."], ["Knuckles", "I'm RED. I'm always red!"]]},
	{who = ["Knuckles", "Rouge"], lines = [["Knuckles", "Keep your hands off the Master Emerald."], ["Rouge", "Relax, I'm only looking. ...For now."], ["Knuckles", "ROUGE!"], ["Rouge", "You make it too easy, red."]]},
	{who = ["Blaze", "Silver"], lines = [["Silver", "Blaze, you look... nice today."], ["Blaze", "I look the same every day, Silver."], ["Silver", "Right! Yeah. Nice every day. I mean-"]]},
	{who = ["Blaze", "Silver"], lines = [["Blaze", "Silver, stop floating everything you're nervous."], ["Silver", "I'm not nervous!"], ["Blaze", "That rock has been orbiting you for a minute."]]},
	{who = ["Blaze", "Sonic"], lines = [["Sonic", "So Blaze, ever just... relax?"], ["Blaze", "Once. It was terrible."]]},
	{who = ["Cream", "Tails"], lines = [["Cream", "Tails, can you fly me up to the clouds someday?"], ["Tails", "S-sure! I mean, if you want. No big deal!"], ["Cream", "Cheese, he's blushing!"]]},
	{who = ["Cream", "Amy"], lines = [["Cream", "Amy, how do you know Sonic likes you?"], ["Amy", "Because he runs away. That means he's shy!"], ["Cream", "...Oh. Okay!"]]},
	{who = ["Cream", "Knuckles"], lines = [["Cream", "Mr. Knuckles, why are your fists so big?"], ["Knuckles", "To punch things."], ["Cream", "Even flowers?"], ["Knuckles", "...No. Not flowers."]]},
	{who = ["Sonic", "Silver"], lines = [["Silver", "I used to think you were the Iblis Trigger."], ["Sonic", "And how'd that go?"], ["Silver", "...We don't talk about 2006."]]},
	{who = ["Silver", "Knuckles"], lines = [["Knuckles", "So your thing is just... lifting stuff?"], ["Silver", "With my MIND."], ["Knuckles", "I lift stuff with my arms. Same thing."]]},
	{who = ["Sonic", "Sage"], lines = [["Sage", "Sonic, your strategy is 'run at it.'"], ["Sonic", "And it's undefeated."], ["Sage", "...I hate that the data agrees."]]},
	{who = ["Sage", "Tails"], lines = [["Tails", "Sage, can I look at your code sometime?"], ["Sage", "Only if I get to look at yours."], ["Tails", "I don't HAVE code!"], ["Sage", "Exactly. Unfair."]]},
	{who = ["Sage", "Knuckles"], lines = [["Sage", "Knuckles, I ran the numbers. You're very trickable."], ["Knuckles", "Who told you that?!"], ["Sage", "Every single game."]]},
	{who = ["Sonic", "Surge"], lines = [["Surge", "So you're the famous blue blur."], ["Sonic", "In the flesh. Want an autograph?"], ["Surge", "Want a zap?"], ["Sonic", "I'll pass!"]]},
	{who = ["Surge", "Tails"], lines = [["Surge", "Hey fox boy, scared of lightning?"], ["Tails", "N-no! ...A little."], ["Surge", "Heh. Cute."]]},
	{who = ["Surge", "Knuckles"], lines = [["Surge", "Bet I could take you out with one zap."], ["Knuckles", "Bet my dreads could take a hit."], ["Surge", "That's not how that works."]]},
	{who = ["Surge", "Amy"], lines = [["Amy", "Surge, do you have a crush on anyone?"], ["Surge", "I have a crush on NOT talking about crushes."], ["Amy", "So that's a yes!"]]},
	{who = ["Surge", "Rouge"], lines = [["Rouge", "Love the hair, sparky. Static cling?"], ["Surge", "Love the wings. Bat breath?"], ["Rouge", "Oh, I like her."]]},
	{who = ["Sonic", "MetalSonic"], lines = [["Sonic", "Metal, you still mad about Stardust Speedway?"], ["MetalSonic", "BEEP."], ["Sonic", "It's been like thirty years!"], ["MetalSonic", "BEEEEEP."]]},
	{who = ["Amy", "MetalSonic"], lines = [["Amy", "Don't even THINK about kidnapping me again."], ["MetalSonic", "...boop."], ["Amy", "I'll take that as a yes."]]},
	{who = ["Tails", "Knuckles"], lines = [["Knuckles", "Tails, you sure this is the right way?"], ["Tails", "Positive! ...Like 60% positive."], ["Knuckles", "That's not positive, that's a coin flip!"]]},
	{who = ["Rouge", "Amy"], lines = [["Rouge", "Still chasing the hedgehog, sweetie?"], ["Amy", "Still bugging Knuckles?"], ["Rouge", "Bugging? I'm keeping him on his toes."], ["Rouge", "Someone has to. He'd nap on that Emerald forever."]]},
	{who = ["Rouge", "Sonic"], lines = [["Rouge", "Blue, you ever think about settling down?"], ["Sonic", "Settling? That sounds slow."], ["Rouge", "Amy's gonna love that answer."]]},
	{who = ["Rouge", "Blaze"], lines = [["Rouge", "Those Sol Emeralds, sugar... where'd you say you keep them?"], ["Blaze", "Far away. From you."]]},
	{who = ["Silver", "Sage"], lines = [["Silver", "Sage, can you see the future too?"], ["Sage", "I predict it. You'll say 'It's no use' in five seconds."], ["Silver", "That's ridic- ...it's no use."]]},
	{who = ["Blaze", "Cream"], lines = [["Cream", "Miss Blaze, are princesses ever scared?"], ["Blaze", "Sometimes. We just don't show it."], ["Cream", "I won't tell anyone!"]]},
	{who = ["Blaze", "Amy"], lines = [["Amy", "Blaze, is there anyone special in your world?"], ["Blaze", "...Why is everyone looking at Silver?"]]},
	{who = ["Tails", "Amy"], lines = [["Amy", "Tails, build me a Sonic-tracking radar."], ["Tails", "Amy, that's kind of creepy."], ["Amy", "It's ROMANTIC."]]},
	{who = ["Sonic", "Cream"], lines = [["Cream", "Mr. Sonic, why do you run so much?"], ["Sonic", "Because walking is for people with time."], ["Cream", "...I don't get it, but okay!"]]},
	{who = ["Knuckles", "Amy"], lines = [["Knuckles", "Amy, your hammer's almost as strong as my fists."], ["Amy", "Want to test that?"], ["Knuckles", "...Nope. All good."]]},
	{who = ["Sage", "Surge"], lines = [["Surge", "So your dad's Eggman? Yikes."], ["Sage", "And Starline experimented on you. Bigger yikes."], ["Surge", "...Fair."]]},
	{who = ["Silver", "Surge"], lines = [["Silver", "Surge, could you not zap near me?"], ["Surge", "Could you not float my stuff?"], ["Silver", "That was ONE time!"]]},
	{who = ["MetalSonic", "Knuckles"], lines = [["Knuckles", "Metal, can you beat Sonic yet?"], ["MetalSonic", "Beep boop bzzt."], ["Knuckles", "...I have no idea what that means."]]},
	{who = ["Tails", "Sage"], lines = [["Sage", "Tails, your planes have a 12% crash rate."], ["Tails", "That's because Sonic keeps jumping off them!"]]},
]


# Three or more in particular (all of them have to be here)
const GROUPS := [
	# --- four of them ---
	{who = ["Sonic", "Tails", "Knuckles", "Amy"], lines = [["Amy", "The whole gang's here!"], ["Knuckles", "Great. Now nobody can hear themselves think."], ["Tails", "We should take a picture!"], ["Sonic", "Last picture, Knuckles blinked."], ["Knuckles", "I DID NOT BLINK."], ["Amy", "You blinked in all twelve."]]},
	{who = ["Sonic", "Tails", "Knuckles", "Amy"], lines = [["Tails", "If we had a group name, what would it be?"], ["Sonic", "Team Sonic."], ["Amy", "Team Sonic and Amy!"], ["Knuckles", "Team Knuckles and Some Other Guys."], ["Tails", "...We're never agreeing on this, are we?"]]},
	{who = ["Silver", "Blaze", "Amy", "Cream"], lines = [["Cream", "Should we play a game?"], ["Amy", "Truth or dare!"], ["Silver", "Oh no."], ["Amy", "Silver! Truth: do you like Blaze?"], ["Silver", "I- that's- DARE! I pick dare!"], ["Blaze", "...That's a yes, then."], ["Cream", "Yay!"]]},
	{who = ["Rouge", "Knuckles", "Sonic", "Amy"], lines = [["Rouge", "Amy, you and Blue should go on a date."], ["Amy", "Yes! Yes yes yes!"], ["Sonic", "I didn't agree to-"], ["Amy", "Too late!"], ["Knuckles", "Why would you even start that?"], ["Rouge", "Watching you boys squirm? Best show in town."]]},
	{who = ["Sage", "Tails", "Silver", "Sonic"], lines = [["Sage", "Let's settle this. What's time?"], ["Silver", "Something I keep breaking."], ["Tails", "A dimension we can measure."], ["Sonic", "The thing I'm always ahead of."], ["Sage", "Three answers. All technically correct. I love this group."]]},
	{who = ["Surge", "Rouge", "Blaze", "Amy"], lines = [["Rouge", "Girls only. Finally."], ["Amy", "Let's talk about boys!"], ["Surge", "Let's talk about breaking stuff."], ["Blaze", "Let's talk about literally anything else."], ["Rouge", "...This is why I don't do girls' night."]]},

	# --- longer group ones ---
	{who = ["Sage", "Sonic", "Tails"], lines = [["Sage", "I have a question for the group."], ["Tails", "Uh oh. Is it about quantum physics?"], ["Sage", "It's about friendship."], ["Sonic", "Easy. Next."], ["Sage", "If I was rebuilt with all my memories... would I still be me?"], ["Tails", "...That's way harder than quantum physics."], ["Sonic", "If you still roast me like this? Yeah. It's you."], ["Sage", "Interesting. Friendship is measured in roasts."], ["Tails", "Pretty much."]]},
	{who = ["Sonic", "Tails", "Knuckles"], lines = [["Tails", "Do you guys ever think about how it all started?"], ["Knuckles", "Eggman lied to me and I punched Sonic."], ["Sonic", "Classic first meeting."], ["Tails", "And now we're... family, kind of."], ["Knuckles", "Don't get mushy."], ["Sonic", "Too late. He's already mushy."], ["Knuckles", "...Fine. Family. Kind of."], ["Tails", "I'm writing that down."]]},
	{who = ["Silver", "Blaze", "Sonic"], lines = [["Silver", "Do you think we'd still be friends in every timeline?"], ["Blaze", "In some we're enemies."], ["Sonic", "In some I'm a werehog."], ["Silver", "...What?"], ["Sonic", "Long story. Point is, we always find each other."], ["Blaze", "That's... oddly comforting."]]},
	{who = ["Sage", "Surge", "MetalSonic"], lines = [["Surge", "Hey, it's the 'built by a bad guy' club."], ["Sage", "We should have a meeting."], ["MetalSonic", "Beep."], ["Sage", "Metal moves that our creators don't define us."], ["Surge", "He said all that?"], ["Sage", "I'm paraphrasing."], ["MetalSonic", "...Boop."], ["Surge", "Motion passed, I guess."]]},
	{who = ["Amy", "Cream", "Blaze"], lines = [["Cream", "What do you each want to be when you grow up?"], ["Amy", "Mrs. Sonic the Hedgehog!"], ["Blaze", "I'm already a princess."], ["Cream", "But what do you WANT to be?"], ["Blaze", "...Someone who gets to rest sometimes."], ["Amy", "Aw, Blaze..."], ["Cream", "I want to be someone who makes tea for tired princesses!"]]},
	{who = ["Sonic", "Tails", "Knuckles"], lines = [["Sonic", "Team Sonic, back together!"], ["Knuckles", "I never agreed to a team name."], ["Tails", "You literally have it on a shirt, Knuckles."], ["Knuckles", "...It was a GIFT."]]},
	{who = ["Sonic", "Tails", "Knuckles"], lines = [["Tails", "Okay, the plan is-"], ["Sonic", "Run in!"], ["Knuckles", "Punch stuff!"], ["Tails", "...Yeah. That was the plan."]]},
	{who = ["Sonic", "Tails", "Knuckles"], lines = [["Knuckles", "Who's guarding the Master Emerald?"], ["Tails", "Didn't you leave a note?"], ["Knuckles", "It says 'DON'T.'"], ["Sonic", "Bulletproof."]]},
	{who = ["Amy", "Cream", "Tails"], lines = [["Amy", "Team Rose, assemble!"], ["Cream", "Yay! Tails is on Team Rose now!"], ["Tails", "Wait, since when?"], ["Amy", "Since you didn't run fast enough."]]},
	{who = ["Amy", "Cream", "Sonic"], lines = [["Cream", "Mr. Sonic, Amy made you a card!"], ["Amy", "CREAM! That was a secret!"], ["Sonic", "...Is that a drawing of us getting married?"], ["Amy", "It's ABSTRACT."]]},
	{who = ["Rouge", "MetalSonic", "Knuckles"], lines = [["Rouge", "Team Dark, minus the grump."], ["MetalSonic", "Beep."], ["Knuckles", "Since when are YOU on Team Dark?"], ["Rouge", "Since he stopped talking back. My kind of partner."]]},
	{who = ["Rouge", "Amy", "Blaze"], lines = [["Rouge", "Girls' night after this? I know a club."], ["Amy", "Only if Sonic's invited!"], ["Blaze", "I don't 'club.'"], ["Rouge", "Sugar, you'd look stunning on fire. Literally."]]},
	{who = ["Blaze", "Silver", "Sonic"], lines = [["Sonic", "Hey, it's the future crew!"], ["Silver", "And a princess from another dimension."], ["Blaze", "Must you introduce me like a trading card?"], ["Silver", "...Rare one, though."]]},
	{who = ["Blaze", "Silver", "Amy"], lines = [["Amy", "Silver, you're staring at Blaze again."], ["Silver", "I'm NOT! I'm... checking for threats."], ["Blaze", "Am I the threat?"], ["Amy", "To his heart, maybe!"]]},
	{who = ["Sage", "Sonic", "Knuckles"], lines = [["Sage", "Running a group analysis..."], ["Sage", "Sonic: fast. Knuckles: strong. Both: not reading the manual."], ["Knuckles", "There's a manual?"], ["Sonic", "There's always a manual. Nobody reads it."]]},
	{who = ["Sage", "Sonic", "Amy"], lines = [["Amy", "Sage, are you Eggman's daughter?"], ["Sage", "Technically, yes."], ["Sonic", "So he's a dad now. Weird."], ["Sage", "He was trying his best. Wherever he is now."]]},
	{who = ["Surge", "Sonic", "Tails"], lines = [["Surge", "So which one of you is the brains?"], ["Sonic", "Him."], ["Tails", "Him? Me! Wait-"], ["Surge", "Yeah, that tracks."]]},
	{who = ["Surge", "Knuckles", "Rouge"], lines = [["Rouge", "Ooh, a girl who zaps first? I love her."], ["Surge", "You'd be my second target."], ["Knuckles", "Who's the first?"], ["Surge", "Guess."]]},
	{who = ["Cream", "Silver", "Tails"], lines = [["Cream", "Mr. Silver, can you float Cheese?"], ["Silver", "Sure! ...Gently."], ["Tails", "Careful, last time he floated my whole workbench."], ["Silver", "It's no use! I said sorry!"]]},
	{who = ["Sonic", "Knuckles", "MetalSonic"], lines = [["Knuckles", "Sonic, why is your robot copy hanging out with us?"], ["Sonic", "He's not mine!"], ["MetalSonic", "Beep... boop."], ["Knuckles", "He says he's yours."]]},
	{who = ["Amy", "Rouge", "Knuckles"], lines = [["Amy", "Rouge, are you and Knuckles dating?"], ["Rouge", "Him? Please. He's just fun to wind up."], ["Knuckles", "I can HEAR you!"], ["Rouge", "I know, hon. That's the fun part."]]},
	{who = ["Tails", "Sage", "MetalSonic"], lines = [["Tails", "Robot meetup! ...And me."], ["Sage", "I'm an AI, not a robot."], ["MetalSonic", "Beep."], ["Sage", "And he's... a robot. Fine."]]},
]

# Any three of them (lines go round the group in turn: the 1st one, the 2nd, the 3rd, then the 1st again)
const ANY_GROUP := [
	["Group photo! Everyone squeeze in!", "Who's holding the camera?", "...Nobody. Again."],
	["Does anyone actually miss Eggman?", "...No.", "...A little."],
	["Still no sign of Eggman.", "It's weird. He's never been gone this long.", "...I kind of miss the giant robots."],
	["Who's hungry?", "Always.", "Chili dogs on me! ...Kidding, I'm broke."],
	["Is it just me, or are we going in circles?", "It's just you.", "It's not just you."],
	["What's everyone doing after this?", "Napping.", "Saving the world again, probably."],
	["We should get matching team jackets.", "Absolutely not.", "...What color though?"],
	["Did anyone else hear that?", "Hear what?", "...Okay, nobody move."],
]


# Lines for the moment you're in (role 0, 1, 2: whoever's around; "needs": how many it takes)
const MOMENTS := [
	{when = "rest", needs = 2, lines = [[0, "Finally. A breather."], [1, "Don't get comfy. Next floor's coming."], [0, "Let me have this."]]},
	{when = "rest", needs = 2, lines = [[0, "Anyone else's legs hurt?"], [1, "Mine never hurt."], [0, "Show-off."]]},
	{when = "rest", needs = 2, lines = [[0, "I could stay here forever."], [1, "You said that last rest area."], [0, "And I meant it then too."]]},
	{when = "rest", needs = 2, lines = [[0, "That tree's kind of pretty, huh?"], [1, "It's a tree."], [0, "A PRETTY tree."], [1, "...Okay, it's a pretty tree."]]},
	{when = "rest", needs = 3, lines = [[0, "Snack break. Who brought snacks?"], [1, "I thought YOU did."], [2, "I have one cookie."], [0, "...Split three ways?"], [2, "Absolutely not."]]},
	{when = "rest", needs = 1, lines = [[0, "Quiet here. Kinda nice."]]},
	{when = "boss_next", needs = 2, lines = [[0, "Something big's up ahead. I can feel it."], [1, "Then we go in together."]]},
	{when = "boss_next", needs = 2, lines = [[0, "Rings check before the next fight?"], [1, "...I've got, like, three."], [0, "We're doomed."]]},
	{when = "boss_next", needs = 1, lines = [[0, "Next floor feels... heavy."]]},
	{when = "after_boss", needs = 2, lines = [[0, "That last fight was rough."], [1, "But we're still standing."], [0, "Barely."]]},
	{when = "after_boss", needs = 2, lines = [[0, "Did you see that boss's face when we won?"], [1, "Priceless."]]},
	{when = "deep", needs = 2, lines = [[0, "We've come a long way down."], [1, "And still no sign of the end."], [0, "Then we keep going. Together."]]},
	{when = "deep", needs = 2, lines = [[0, "Do you think anyone's ever made it this far?"], [1, "Maybe. Maybe not."], [1, "Either way, we're here now."]]},
	{when = "early", needs = 2, lines = [[0, "So... where are we even going?"], [1, "Down. Mostly down."], [0, "Great plan."]]},
	{when = "broke", needs = 2, lines = [[0, "Uh... anyone got spare rings?"], [1, "Nope."], [0, "Cool. Cool cool cool."]]},
	{when = "broke", needs = 1, lines = [[0, "Zero rings. This is fine."]]},
	{when = "rich", needs = 2, lines = [[0, "Look at all these rings!"], [1, "Don't drop them all at once this time."]]},
]


# Story time: the teller's role 0, whoever's listening are 1, 2, 3 (needs: how many it takes)
const STORIES := [
	{teller = "Knuckles", needs = 2, lines = [[0, "Did I ever tell you about the time I fought a giant robot alone?"], [1, "Is this the one where Eggman tricked you?"], [0, "...Every story is the one where Eggman tricked me."], [0, "ANYWAY. Giant robot. Huge. Lasers everywhere."], [0, "I punched it once. Just once. It fell over."], [1, "Wow!"], [0, "Turns out it was his coffee machine."], [1, "..."], [0, "He was really upset about it."]]},
	{teller = "Sonic", needs = 2, lines = [[0, "So one time I ran around the whole planet before breakfast."], [1, "No you didn't."], [0, "Okay, half the planet. And it was brunch."], [1, "Still impressive."], [0, "Then I got a chili dog in some little town."], [0, "Best chili dog of my life. Never found that town again."], [1, "That's actually kind of sad."], [0, "I think about it every day."]]},
	{teller = "Tails", needs = 2, lines = [[0, "The first plane I ever built had no wings."], [1, "How did it fly?"], [0, "It didn't. It rolled. Down a hill. Into a lake."], [1, "Oh no."], [0, "Sonic jumped in to save me..."], [0, "...and then I had to save HIM, because he can't swim."], [1, "Classic."], [0, "That's when I learned: always build the wings first."]]},
	{teller = "Amy", needs = 2, lines = [[0, "My tarot cards once told me Sonic and I would get married."], [1, "Oh boy."], [0, "So I did a reading to see WHEN."], [0, "And the card said..."], [1, "Said what?"], [0, "The cat ate it. Before I could look."], [1, "...You have a cat?"], [0, "No! That's what makes it so MYSTERIOUS!"]]},
	{teller = "Rouge", needs = 2, lines = [[0, "Want to hear how I stole a diamond from a moving train?"], [1, "Is that legal to tell us?"], [0, "Sugar, nothing I do is legal to tell you."], [0, "Train's going two hundred miles an hour. Diamond's in the last car."], [0, "I glide in, swap it with a fake, glide out. Thirty seconds."], [1, "Wow."], [0, "Turns out the one I swapped in was real. Theirs was the fake."], [1, "So you... gave them a diamond?"], [0, "We don't talk about that part."]]},
	{teller = "Silver", needs = 2, lines = [[0, "In my time, there was this big tree in the city park."], [1, "Was?"], [0, "I used to sit under it and float little rocks around it. Like a garden."], [0, "After Eggman went missing, something happened. I went back... and the whole park was gone."], [0, "Not wrecked. Just gone. Like it never was."], [1, "...Silver."], [0, "So I planted a seed. Right here, in the past."], [0, "If I fix this, maybe it'll be there again."], [1, "...It will be."]]},
	{teller = "Cream", needs = 2, lines = [[0, "Cheese and I went on an adventure once!"], [1, "Oh yeah? Where'd you go?"], [0, "The garden! We found a really big snail!"], [0, "We named him Mr. Eggman because he was slow and round."], [1, "Pfff-"], [0, "Then he ate Mama's lettuce and we had to say goodbye."], [1, "RIP Mr. Eggman the snail."], [0, "He's not dead! He moved to the neighbor's garden!"]]},
	{teller = "Blaze", needs = 2, lines = [[0, "When I was little, my fire scared everyone at the palace."], [1, "That must've been lonely."], [0, "It was. I thought something was wrong with me."], [0, "Then one day, I used it to light the lanterns for a festival."], [0, "Everyone cheered. For the first time."], [1, "Aw, Blaze."], [0, "...Don't 'aw' me. It's a perfectly normal story."]]},
	{teller = "Sage", needs = 2, lines = [[0, "The first thing I ever remember is a voice saying 'Run diagnostic.'"], [1, "That's... kind of creepy."], [0, "The second thing is Father yelling at a toaster."], [1, "Okay, that's better."], [0, "I've watched that recording 4,812 times."], [1, "Why?"], [0, "Because it's the first time I laughed. I didn't know I could."]]},
	{teller = "Surge", needs = 2, lines = [[0, "Kit and I once broke out of a lab using just a paperclip."], [1, "How?"], [0, "I zapped the paperclip. It zapped the lock. The lock zapped Starline."], [1, "Ha!"], [0, "Best day of my life. His glasses were smoking for an hour."], [1, "Who's Kit?"], [0, "...My partner. He hates when I tell that one."]]},
	{teller = "MetalSonic", needs = 2, lines = [[0, "Beep. Beep boop."], [0, "Bzzt... beep beep. Bweeeooo."], [0, "BEEP!"], [1, "..."], [0, "Beep. Boop."], [1, "...Great story, Metal."], [0, "Beep."]]},
	{teller = "Knuckles", needs = 3, lines = [[0, "Okay, scariest thing that ever happened to me."], [1, "Ooh."], [2, "Was it ghosts?"], [0, "Worse. Someone moved the Master Emerald three inches to the left."], [1, "...That's it?"], [0, "THREE INCHES. I didn't sleep for a week."], [2, "Who moved it?"], [0, "...Me. Sleepwalking."]]},
]

# Any four of them (role 0 to 3: whoever's around)
const ANY_FOUR := [
	[[0, "Okay, everyone. Best food. Go."], [1, "Chili dogs."], [2, "Cake!"], [3, "Anything I don't have to cook."], [0, "This is why we never agree on lunch."]],
	[[0, "Would you rather be super fast or super strong?"], [1, "Fast. Obviously."], [2, "Strong."], [3, "Can I be super asleep?"], [0, "...Honestly, same."]],
	[[0, "If we were a band, who'd be the lead singer?"], [1, "Me."], [2, "Absolutely not you."], [3, "I'll play the drums. Loudly."], [0, "We'd get kicked out of every venue."]],
	[[0, "Four of us, one floor. Who's taking point?"], [1, "Not it."], [2, "Not it!"], [3, "Not- dang."], [0, "Lead the way, champ."]],
	[[0, "Group hug?"], [1, "No."], [2, "Absolutely not."], [3, "...Fine, one second only."], [0, "That was four seconds."], [3, "Shut up."]],
]



# --- Miku (and the OCs who turn up in her place) ---
# Each is a little back-and-forth: the character, then her, then the character... (ANY: anyone without their own)

# Said to Miku while carrying her
const MIKU_HELD := {
	"ANY": [["Hang on tight, Miku!", "Okay! I won't let go!"], ["You doing okay up there?", "Mm-hm! The view's great from here!"]],
	"Sonic": [["Hang on, Miku! Next stop: the goal!", "Not too fast, okay?!", "No promises."], ["Comfy up there?", "You're really fast, you know that?", "Yeah. I know."]],
	"Tails": [["Don't worry, Miku. I've carried heavier stuff. ...I mean that nicely!", "Ehehe. I know you did."]],
	"Knuckles": [["Why am I carrying a pop star?", "Because you're the strongest!", "...Yeah. Yeah, I am."]],
	"Amy": [["Miku, can you sing at my wedding? To Sonic?", "Um... is Sonic coming to the wedding?", "He will be!"]],
	"Rouge": [["Careful with the hair, darling. It's not mine to ruin.", "I'll try! ...Is that a compliment?", "From me? That's a whole review."]],
	"Blaze": [["Stay close, Miku. It isn't safe here.", "I feel safe with you, Blaze!", "...Good. That's good."]],
	"Cream": [["Miss Miku, you're lighter than Cheese!", "Ehehe! Thank you, Cream!"]],
	"MetalSonic": [["Beep.", "Um... hello, Metal!", "...Boop."], ["Bzzt. Beep beep.", "Is that a song? It's kind of catchy!"]],
	"Silver": [["I'm carrying you with my hands this time. Psychokinesis felt rude.", "That's really sweet, Silver!"]],
	"Sage": [["Holding you raises my processing load by 0.2%.", "Sorry!", "...I didn't say I minded."]],
	"Surge": [["Don't touch my hair. It zaps.", "Got it! ...It's really pretty though.", "...Whatever."]],
}

# Said to Miku while she's close by
const MIKU_NEAR := {
	"ANY": [["Miku! You okay?", "I'm okay! Thanks for finding me!"], ["Stick with us, Miku. We'll get you out.", "Okay! I trust you!"]],
	"Sonic": [["Miku! Ready to roll?", "Ready! ...Can we walk a little first?", "Sure. A little."]],
	"Tails": [["Miku, if you need anything, just ask!", "Thank you, Tails! You're so kind."]],
	"Knuckles": [["You're the singer everyone talks about, right?", "That's me!", "...Huh. I thought you'd be taller."]],
	"Amy": [["Miku! Your twin tails are SO cute!", "Thank you! I love your headband!", "Eee! Best friends!"]],
	"Rouge": [["So you're the famous Miku. Love the look, darling.", "Thank you! You're really pretty too!", "I know, hon. But thank you."]],
	"Blaze": [["You're very calm for someone who's lost down here.", "I'm a little scared. But you're all here!"]],
	"Cream": [["Miss Miku! Can you sing Cheese a song?", "Of course! La, la-la, laaa!", "Cheese loves it! Thank you!"]],
	"MetalSonic": [["...Beep?", "Hi, Metal! Beep boop!", "BEEP."]],
	"Silver": [["Your songs are still around in my time, you know.", "Really?! That makes me so happy!"]],
	"Sage": [["Your voice has a 98% pleasantness rating.", "What's the other 2%?", "...Me being jealous."]],
	"Surge": [["So you just... sing? That's your whole thing?", "Mm-hm! It's the best thing!", "...Huh. Must be nice."]],
}

# Miku starts it ("@": only when she's being carried)
const MIKU_SAYS := [
	["@Thank you for carrying me!", "Don't mention it."],
	["@Are we almost at the goal?", "Almost. Hang in there."],
	["I want to sing for everyone when we get out!", "Front row seats. Promise."],
	["Thank you for saving me. Really.", "That's what we do."],
	["Everyone's so nice here!", "You haven't met the robots yet."],
]

# The OCs: nobody knows them yet, and they're their own people (no names: they're someone's character)
const OC_HELD := {
	"ANY": [["Hang on! We'll get you out of here.", "Thanks! I owe you one."], ["You okay up there?", "Yeah! Just don't drop me!"]],
	"Sonic": [["Hold on tight! It's gonna get fast.", "How fast?", "Yes."]],
	"Knuckles": [["You're not one of Eggman's, are you?", "Who's Eggman?", "...Good answer."]],
	"Cream": [["You're very nice to carry!", "Ha! Thanks... I think?"]],
	"MetalSonic": [["Beep.", "...Is he friendly?", "Boop."]],
}

const OC_NEAR := {
	"ANY": [["Hey, new face! Stick with us.", "Thanks! I will."], ["You lost down here too?", "Yeah... Glad I found you all."]],
	"Sonic": [["Never seen you around before. Cool look!", "Thanks! Yours too."]],
	"Tails": [["Don't worry, we'll get you somewhere safe.", "Thank you! You're really nice."]],
	"Amy": [["Ooh, I love your style!", "Aw, thanks!"]],
	"Rouge": [["Haven't seen you around. New in town, sugar?", "Something like that.", "Mysterious. I like it."]],
	"Blaze": [["Stay behind me. It's dangerous here.", "Okay! ...You're really cool, you know."]],
	"Cream": [["Hi! I'm Cream, and this is Cheese!", "Nice to meet you both!"]],
	"Silver": [["Have we met? ...Maybe in another timeline.", "...Maybe?"]],
	"Sage": [["Unknown individual. Scanning... Friendly.", "Uh... hi?"]],
	"Surge": [["Who're you supposed to be?", "Could ask you the same thing.", "...Fair."]],
	"MetalSonic": [["...Beep?", "Um. Beep?", "BOOP."]],
}

const OC_SAYS := [
	["@Thanks for the lift!", "Anytime."],
	["Where even are we?", "Good question. Stick close."],
	["You guys do this a lot?", "More than we'd like."],
	["Thanks for finding me.", "Glad we did."],
]
