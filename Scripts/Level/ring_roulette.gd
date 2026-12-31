extends VBoxContainer
# Ring Roulette: the regular rest tree's market. Press up on the tree, pick Ring Roulette, bet 20 / 50 / 100 rings.
# The ring spins, slows down, and pays out: an item, a rare item, a jackpot, or nothing.
# Bigger bets, better odds. Every spin costs a bit more than the last. Opened by tree.gd.

signal closed

@export var bets := [20, 50, 100]               ## what the three bets cost to start with
@export var raise := 1.25                       ## every spin, the prices go up this much
## Odds for each bet: [nothing, half your rings back, an item, a rare item, jackpot]
@export var odds := [
	[0.35, 0.15, 0.40, 0.09, 0.01],
	[0.20, 0.07, 0.45, 0.21, 0.07],
	[0.08, 0.02, 0.33, 0.40, 0.17],
]
@export var rare_from := 20                     ## items costing this much in Salvage count as rare
@export var ring_scale := 4                     ## the ring's size on the page (whole pixels)

const RING := preload("res://Sprites/Obstacles/Rings/ringsheet-sheet.png")   # 7 frames: 0-3 spin, 4-6 collect
const SPIN_SOUND := preload("res://Sounds/SonicSFX/rev.MP3")
const RING_SOUND := preload("res://Sounds/Obstacles/Rings/ringsfx.MP3")
const WIN_SOUND := preload("res://Sounds/SonicSFX/sparklesfx.MP3")
const NOTHING_SOUND := preload("res://Sounds/SonicSFX/Trick.wav")

static var _spins := 0          # this rest area's spins (prices go up)
static var _spins_level := -1

var who: Node                   # whoever's playing (co-op: whoever opened the page)
var _ring: Sprite2D
var _have: Label
var _result: Label
var _buttons: Array[Button] = []
var _busy := false
var _t := 0.0
var _fps := 8.0
var _sfx: AudioStreamPlayer
const SFX_DB := -12.0   # its sounds (were full volume: too loud)


func _ready() -> void:
	if _spins_level != Test.level:
		_spins_level = Test.level
		_spins = 0
	add_theme_constant_override("separation", 10)
	var title := Label.new()
	title.text = "Ring Roulette"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 34)
	title.add_theme_color_override("font_color", Color(1.0, 0.85, 0.3))
	title.add_theme_color_override("font_outline_color", Color.BLACK)
	title.add_theme_constant_override("outline_size", 8)
	add_child(title)
	# the ring itself (the game's own ring)
	var holder := Control.new()
	holder.custom_minimum_size = Vector2(0, 25 * ring_scale + 8)
	add_child(holder)
	_ring = Sprite2D.new()
	_ring.texture = RING
	_ring.hframes = 7
	_ring.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_ring.scale = Vector2.ONE * ring_scale
	holder.add_child(_ring)
	holder.resized.connect(func(): _ring.position = (holder.size * 0.5).round())
	_result = _label(" ", 24)
	_have = _label("", 20)
	for i in bets.size():
		var b := Button.new()
		b.add_theme_font_size_override("font_size", 22)
		b.custom_minimum_size.x = 420
		b.pressed.connect(_spin.bind(i))
		add_child(b)
		_buttons.append(b)
	var back := Button.new()
	back.text = "Back"
	back.add_theme_font_size_override("font_size", 22)
	back.pressed.connect(func(): if not _busy: closed.emit())
	add_child(back)
	_buttons.append(back)
	_sfx = AudioStreamPlayer.new()
	_sfx.volume_db = SFX_DB
	_sfx.bus = &"SFX" if AudioServer.get_bus_index("SFX") >= 0 else &"Master"
	add_child(_sfx)
	_refresh()
	(_buttons[0] if not _buttons[0].disabled else _buttons[-1]).grab_focus.call_deferred()


func _label(text: String, size: int) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.add_theme_constant_override("outline_size", 6)
	add_child(l)
	return l


var rings: int:
	get: return who.my_rings if is_instance_valid(who) else Test.rings
	set(v):
		if is_instance_valid(who):
			who.my_rings = v
		else:
			Test.rings = v


func _price(i: int) -> int:
	return int(roundf(bets[i] * pow(raise, _spins) / 5.0) * 5.0)


func _refresh() -> void:
	var names := ["Small bet", "Big bet", "All in"]
	_have.text = tr("You have %d rings") % rings
	for i in bets.size():
		_buttons[i].text = "%s  -  %d rings" % [names[i], _price(i)]
		_buttons[i].disabled = _busy or rings < _price(i)
	_buttons[-1].disabled = _busy


func _process(delta: float) -> void:
	_t += delta * _fps
	_ring.frame = int(_t) % 4


func _play(s: AudioStream, pitch := 1.0) -> void:
	_sfx.stream = s
	_sfx.pitch_scale = pitch
	_sfx.play()


# --- A spin ---

func _spin(i: int) -> void:
	if _busy or rings < _price(i):
		return
	var bet := _price(i)
	rings -= bet
	_spins += 1
	_busy = true
	_result.text = " "
	var focus := get_viewport().gui_get_focus_owner()
	_refresh()
	# it spins up, then winds down
	_play(SPIN_SOUND, 1.4)
	var tw := create_tween()
	tw.tween_property(self, "_fps", 20.0, 0.3)
	tw.tween_property(self, "_fps", 6.0, 0.8).set_ease(Tween.EASE_OUT)
	await tw.finished
	_fps = 8.0
	# what it lands on
	var roll := randf()
	var what := 0
	var acc := 0.0
	for k in odds[i].size():
		acc += float(odds[i][k])
		if roll <= acc:
			what = k
			break
	match what:
		0:
			_show("Nothing this time", Color(0.75, 0.75, 0.8))
			_play(NOTHING_SOUND, 0.6)
		1:
			var back := bet / 2
			rings += back
			_show(tr("+%d rings back") % back, Color.WHITE)
			_play(RING_SOUND)
		2, 3:
			var item = _pick(what == 3)
			if item:
				_give(item)
				_show(("Rare: " if what == 3 else "") + item.says(), Color.WHITE)
				_play(WIN_SOUND, 1.2 if what == 3 else 1.0)
		4:
			var item = _pick(true)
			rings += bet * 2
			if item:
				_give(item)
			_show(tr("Jackpot: +%d rings%s") % [bet * 2, (", " + item.says()) if item else ""], Color(1.0, 0.85, 0.3))
			_play(WIN_SOUND, 1.5)
	_busy = false
	_refresh()
	if focus is Button and not focus.disabled:
		focus.grab_focus()
	else:
		_buttons[-1].grab_focus()


func _show(text: String, col: Color) -> void:
	_result.text = text
	_result.add_theme_color_override("font_color", col)
	_result.modulate.a = 0.0
	create_tween().tween_property(_result, "modulate:a", 1.0, 0.15)


# A random item from Salvage's list (rare or not)
func _pick(rare: bool):
	var pool := []
	for k in preload("res://Scripts/Level/boss_perk.gd").salvage_items():
		if k.effect in [SalvageItem.Effect.SKIP_FLOORS, SalvageItem.Effect.FULL_METER_EACH_FLOOR]:
			continue
		if (k.cost >= rare_from) == rare:
			pool.append(k)
	return pool.pick_random() if not pool.is_empty() else null


func _give(kind) -> void:
	Test.salvage_items += 1
	if kind.effect == SalvageItem.Effect.RINGS:
		rings += kind.amount
	else:
		Test.as_player(who, kind.give)
