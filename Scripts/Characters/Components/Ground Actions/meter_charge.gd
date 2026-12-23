extends Components_Action
# Surge's move where Sonic has the peel out: stand still, hold up, then hold jump and she charges
# her meter with electricity until you let go

## Meter a second while charging (the meter holds 100)
@export var charge_rate := 30.0
## Charging sound (loops; its pitch climbs as the meter fills)
@export var charge_sound: AudioStream = preload("res://Sounds/Salvage/hum_electric.wav")
@export var charge_volume_db := -6.0
## The sound when she starts, and when the meter's full
@export var start_sound: AudioStream = preload("res://misc/lightningsfx.MP3")
@export var full_sound: AudioStream = preload("res://Sounds/SonicSFX/sparklesfx.MP3")
## How big the lightning round her is (1 = about her height)
@export var aura_size := 1.15

const STOPPED := 30.0   # slower than this counts as standing still
# The game's lightning (Neo Metal's): 9 frames, 128 x 300, the hit at the bottom
const AURA_TEX := preload("res://Sprites/Effects/Pack/crackle.png")   # 16 frames of 48, white and blue
const CRACKLE := [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15]   # crackling round her, looping
const BURST := [8, 9, 10, 11, 12, 13, 14, 15]
const GLOW := Color(1.35, 1.45, 1.8)   # she lights up blue-white
const StormFx := preload("res://Scripts/Effects/storm_fx.gd")
## Seconds between lightning out of the sky hitting her while she charges
@export var strike_every := 0.55

var charging := false
var _hum: AudioStreamPlayer2D
var _sfx: AudioStreamPlayer2D
var _aura: Array[Sprite2D] = []
var _t := 0.0
var _was_full := false
var _next_strike := 0.0


func _ready() -> void:
	super._ready()
	_hum = _sound_node(charge_sound, charge_volume_db)
	_sfx = _sound_node(null, -8.0)


func _sound_node(stream: AudioStream, db: float) -> AudioStreamPlayer2D:
	var a := AudioStreamPlayer2D.new()
	a.stream = stream
	a.volume_db = db
	a.bus = &"SFX" if AudioServer.get_bus_index("SFX") >= 0 else &"Master"
	add_child(a)
	return a


func action() -> void:
	if player.is_spinningdash or player.inp_pressed("ui_down"):
		_stop()
		return
	var up: bool = player.inp_pressed("ui_up")
	var ground: bool = player.is_on_floor()
	if charging and not (up and ground and player.inp_pressed("ui_accept")):
		_stop()
		return
	if not charging and absf(player.motion.x) > STOPPED:
		return
	if not (up and ground and player.ball == false and player.next_bounce == false):
		if player.crouch and not charging and not player.inp_pressed("ui_down"):
			player.crouch = false
			player.control_lock = false
		return
	# Holding up: looking up, ready to charge
	player.motion.x = 0
	player.control_lock = true
	player.crouch = true   # no jumping while up is held
	if charging:
		_charging(get_physics_process_delta_time())
		return
	if player.inp_just_pressed("ui_accept"):
		_start()
	elif player.ap.current_animation != "ready":
		player.ap.play("ready")


func _start() -> void:
	charging = true
	_t = 0.0
	_was_full = false
	player.is_ready = true   # stand while charging
	player.ap.play("chargestart")
	_play(_sfx, start_sound, 1.1)
	_hum.pitch_scale = 0.9
	_hum.play()
	_burst()
	_sky_strike(1.0)
	_next_strike = strike_every
	for i in 2:
		var b := _bolt(CRACKLE, aura_size, -1.0 if i == 0 else 1.0)
		_aura.append(b)


func _charging(delta: float) -> void:
	_t += delta
	var most: float = Test.max_meter(player) if Test.is_p2(player) else Test.maxmeter
	player.my_meter = minf(player.my_meter + charge_rate * delta, most)
	var fill: float = clampf(player.my_meter / maxf(most, 1.0), 0.0, 1.0)
	_hum.pitch_scale = lerpf(0.9, 1.5, fill)
	if player.ap.current_animation != "chargestart" and player.ap.current_animation != "charge":
		player.ap.play("charge")
	# crackling round her, quicker as it fills; she flickers bright
	var speed := lerpf(14.0, 24.0, fill)
	for i in _aura.size():
		var b := _aura[i]
		if is_instance_valid(b):
			b.frame = CRACKLE[(int(_t * speed) + i * 8) % CRACKLE.size()]
	var pulse := 0.5 + 0.5 * sin(_t * 30.0)
	player.sprite.modulate = Color.WHITE.lerp(GLOW, 0.35 + 0.4 * pulse)
	_next_strike -= delta
	if _next_strike <= 0.0:
		_next_strike = strike_every * randf_range(0.8, 1.2)
		_sky_strike(0.55)
	if fill >= 1.0 and not _was_full:
		_was_full = true
		_play(_sfx, full_sound, 1.0)
		_burst()
		_sky_strike(1.3)


func _stop() -> void:
	if not charging:
		return
	charging = false
	player.is_ready = false
	player.crouch = false
	player.control_lock = false
	_hum.stop()
	for b in _aura:
		if is_instance_valid(b):
			b.queue_free()
	_aura.clear()
	player.sprite.modulate = Color.WHITE
	_burst()   # lets it go
	player.ap.play("stance")


# Lightning out of the sky (from above the screen) hits her: she's the storm
func _sky_strike(power: float) -> void:
	sky_strike(player, power, power >= 1.0)
	if power >= 1.0:
		_play(_sfx, start_sound, randf_range(1.0, 1.2))


# Also used by her other moves (surge.gd). "at": where it hits (global), her feet if left out
static func sky_strike(player: Node2D, power: float, big := false, at = null) -> void:
	var feet: Vector2 = at if at != null else player.sprite.global_position + Vector2(0, 24.0 * absf(player.sprite.global_scale.y))
	StormFx.whiten(StormFx.sky_bolt(player.get_parent(), feet, 0.9 * power, 0.3))   # white, no blue outline
	StormFx.shake(player, 2.5 * power, 0.15 + 0.1 * power)
	if big:
		StormFx.flash(player, 0.18 * power, 0.15)


# Lightning crackling round her, drawn with the same pixels as her sprite
func _bolt(frames: Array, _size: float, side: float) -> Sprite2D:
	var b := Sprite2D.new()
	b.texture = AURA_TEX
	b.hframes = 16
	b.frame = frames[0]
	var s: Sprite2D = player.sprite
	b.scale = s.scale.abs()   # 1:1 with her pixels
	b.position = s.position + Vector2(side * 10.0, 2.0) * absf(s.scale.y)
	b.flip_h = side > 0.0
	b.z_index = s.z_index + 1
	b.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	StormFx.whiten(b)   # white, no blue outline
	player.add_child(b)
	return b


# A quick flash of lightning that plays once
func _burst() -> void:
	var b := _bolt(BURST, aura_size, 0.0)
	b.flip_v = randf() < 0.5
	var t := 0.0
	while is_instance_valid(b):
		var i := int(t * 24.0)
		if i >= BURST.size():
			b.queue_free()
			return
		b.frame = BURST[i]
		t += get_process_delta_time()
		await get_tree().process_frame


func _play(a: AudioStreamPlayer2D, s: AudioStream, pitch: float) -> void:
	if s == null:
		return
	a.stream = s
	a.pitch_scale = pitch
	a.play()
