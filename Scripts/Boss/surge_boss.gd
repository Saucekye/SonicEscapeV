extends Node2D
# SURGE THE TENREC: she's the storm. Three moves: a volt dash across the arena (the floor
# crackles behind her), lightning strikes from the sky, and a thunder slam that sends shock waves
# along the floor (jump them). At half health they get a bit quicker. Out of health she won't quit:
# she overloads and lightning rains down until she burns herself out.

@export_group("Fight")
@export var trigger: Area2D                   ## walk into this and her intro starts (like Thragg's)
@export var start_distance := 250.0          ## with no trigger: a player this close starts it
@export var music: AudioStream               ## her boss music (leave empty for none)
@export var music_volume_db := -16.0
@export var sfx_volume_db := -9.0     ## her sounds (thunder, charging...)
@export var hum_volume_db := -14.0    ## the hum while she charges
@export var bolt_volume_db := 0.0     ## her lightning strikes (louder than her other sounds)
@export var sprite_scale := 1.25             ## how big she is (1.25: like Super Silver, a bit bigger than the players so she's easy to hit)
@export var idle_time := Vector2(1.0, 1.6)   ## seconds she waits between attacks (phase 2: 25% less)
@export var hit_grace := 0.35                ## seconds after a hit she can't be hit again
@export var touch_damage := true             ## touching her while she attacks hurts

@export_group("Volt dash")
@export var dash_windup := 0.85           ## how long her path flickers before she goes
@export var dash_speed := 1350.0             ## phase 2: 15% faster
@export var spark_every := 70.0              ## crackling floor every this many pixels
@export var spark_time := 0.8                ## how long it crackles

@export_group("Lightning strikes")
@export var strikes := 3                     ## phase 2: 1 more
@export var strike_warning := 0.95           ## seconds the warning line flickers first
@export var strike_time := 0.35
@export var strike_width := 56.0

@export_group("Thunder slam")
@export var slam_jump := 900.0               ## how hard she jumps
@export var slam_gravity := 2600.0
@export var pulse_speed := 560.0             ## the shock waves along the floor (jump them)
@export var pulse_height := 60.0

@export_group("Moving")
@export var run_speed := 620.0               ## when she runs to a new spot between moves
@export var run_accel := 2600.0
@export var run_brake := 3200.0

@export_range(0.1, 1.0) var health_share := 0.65   ## her health vs the other bosses (was 1.0: too long)

@export_group("Phase 2")
@export_range(0.0, 1.0) var phase2_at := 0.5

@export_group("Overload (out of health)")
@export var overload_time := 4.5             ## seconds of lightning raining down
@export var overload_gap := 0.22             ## a new strike this often

const SHEET := preload("res://Sprites/Characters/Surge/surge.png")
const BLAST_TEX := preload("res://Sprites/Characters/Surge/surgeshockwave.png")
const CRACKLE_TEX := preload("res://Sprites/Effects/Pack/crackle.png")   # lightning aura, white and blue
const FLASH_SHADER := preload("res://misc/flashwhite.gdshader")
const HIT_SFX := preload("res://misc/SA3_554.wav")
const ZAP_SFX := preload("res://Sounds/BossSFX/Fleetway & Kolossos/release.MP3")
const CHARGE_SFX := preload("res://Sounds/BossSFX/Fleetway & Kolossos/charge up.MP3")
const THUNDER_SFX := preload("res://Sounds/BossSFX/NeoMetal/stormsfx.MP3")
const HUM_SFX := preload("res://Sounds/Salvage/hum_electric.wav")
const SUPER_FX := preload("res://Scripts/Characters/super_fx.gd")
const CELL := Vector2(87, 131)   # her sheet's frames; her feet are 95 down
const CEILING := 1600.0          # bolts come down from way above the screen: she's the storm
const HURT_H := 700.0            # how high up a strike hurts
const StormFx := preload("res://Scripts/Effects/storm_fx.gd")

# Her sheet's frames (10 x 9)
const F_STANCE := [0, 1, 2, 3, 4]
const F_RUN := [11, 12, 13, 14, 15, 16]
const F_RUN_FAST := [21, 22, 23, 24, 25, 26, 27, 28]
const F_UP := [5]
const F_DASH := [48, 49, 50]
const F_FLASH := [82, 83, 84, 85, 86, 87]
const F_CHARGE := [74, 75, 76, 77]
const F_BALL := [29, 30, 31, 32]

const F_ARMS := [43]
const F_AIRUP := [63, 64, 65, 66]   # her airspin up jump (not the back-facing 61, 62)
const F_REV := [40, 41, 42]      # her spindash rev (not used: the storm is summoned with her peel-out charge, F_FLASH > F_CHARGE)
const F_PEEL := [57, 58]         # (spindash)
const F_WAIT := [51, 52, 53]
const F_SLAM := [59, 60]
const F_HURT := 69
const F_LAND := 35
const F_CROUCH := [35]
const F_READY := [35]   # her battle pose: the crouch (not the look up, 44)
const F_TURN := [17]
const F_SKID := [78, 79]

# The game's own lightning (Neo Metal's): 9 frames, 128 x 300, the hit at the bottom.
# 0 = the warning line, 1 = it starts, 2-4 = the strike, 5-8 = it breaks up and fades
const BOLT_TEX := preload("res://misc/Effect 6.png")
const BOLT_SFX := preload("res://misc/lightningsfx.MP3")
const BOLT_SIZE := Vector2(128, 300)
const B_WARN := [0]
const B_STRIKE := [1, 2, 3, 4, 5, 6, 7, 8]
const B_CRACKLE := [5, 6, 7]
const B_LIVE := [2, 3, 4]

signal end
signal boss_defeated
signal update_health_bar(boss_health: int, boss_max_health: int)

var max_health: int
var health: int
var dying := false
var phase2 := false

var _sprite: Sprite2D
var _hitbox: Area2D
var _touch: Area2D
var _music: AudioStreamPlayer
var _sfx: AudioStreamPlayer
var _sfx2: AudioStreamPlayer
var _hum: AudioStreamPlayer
var _started := false
var _anim: Array = F_STANCE
var _anim_fps := 8.0
var _anim_t := 0.0
var _once := false          # play _anim once, then _then (looping), or hold the last frame
var _then: Array = []
var _then_fps := 8.0
var _grace := 0.0
var _floor_y := 0.0
var _left := 0.0
var _right := 0.0
var _busy := false
var _last_attack := ""
var _target: Node2D
var _finale := false
var _intro := false
var _storm_t := 1.5


func _ready() -> void:
	add_child(preload("res://Scripts/Level/lab_background.gd").new())   # her fight's in a sci-fi lab
	max_health = Test.boss_health(maxi(int(round(min(75, max(10, Test.boss_floor() * 2)) * health_share)), 6))
	health = max_health
	_sprite = Sprite2D.new()
	_sprite.texture = SHEET
	_sprite.hframes = 10
	_sprite.vframes = 9
	_sprite.scale = Vector2.ONE * sprite_scale
	_sprite.position = Vector2(0, -(95.0 - CELL.y * 0.5 + 1.0) * sprite_scale)   # feet on the floor
	var mat := ShaderMaterial.new()
	mat.shader = FLASH_SHADER
	_sprite.material = mat
	_sprite.visible = false   # she comes down with the lightning in her intro
	add_child(_sprite)
	_hitbox = _area(Vector2(46, 62) * sprite_scale, "Enemy")   # a little roomier than her body: easy to land hits
	_hitbox.name = "Hitbox"
	_hitbox.area_entered.connect(_on_hitbox_area_entered)
	_touch = _area(Vector2(34, 50) * sprite_scale, "enemyattack")
	_touch.monitorable = false
	_music = _player_node(&"Music")
	_music.stream = music
	_music.volume_db = music_volume_db
	var bus := &"SFX" if AudioServer.get_bus_index("SFX") >= 0 else &"Master"
	_sfx = _player_node(bus)
	_sfx2 = _player_node(bus)
	_sfx.volume_db = sfx_volume_db
	_sfx2.volume_db = sfx_volume_db
	_hum = _player_node(bus)
	_hum.stream = HUM_SFX
	_hum.volume_db = hum_volume_db
	_find_arena.call_deferred()
	if trigger:
		trigger.area_entered.connect(func(area: Area2D) -> void:
			if area.is_in_group("Player"):
				begin_fight())


func _player_node(bus: StringName) -> AudioStreamPlayer:
	var a := AudioStreamPlayer.new()
	a.bus = bus
	add_child(a)
	return a


func _area(size: Vector2, group: String) -> Area2D:
	var a := Area2D.new()
	a.add_to_group(group)
	a.collision_layer = 0xFFFFFFFF
	a.collision_mask = 0xFFFFFFFF
	var c := CollisionShape2D.new()
	var r := RectangleShape2D.new()
	r.size = size
	c.shape = r
	c.position = Vector2(0, -size.y * 0.5)
	a.add_child(c)
	add_child(a)
	return a


# The floor under her and the walls either side (the level's own ground only, not players or things)
func _ground_ray(space: PhysicsDirectSpaceState2D, from: Vector2, to: Vector2) -> Dictionary:
	var skip: Array[RID] = []
	for i in 12:
		var hit := space.intersect_ray(PhysicsRayQueryParameters2D.create(from, to, 0xFFFFFFFF, skip))
		if hit.is_empty() or hit.collider is TileMapLayer or hit.collider is StaticBody2D:
			return hit
		skip.append(hit.rid)
	return {}


func _find_arena() -> void:
	var space := get_world_2d().direct_space_state
	var down := {}
	for i in 60:   # the level's collision can take a few frames to exist
		await (Engine.get_main_loop() as SceneTree).physics_frame
		down = _ground_ray(space, global_position + Vector2(0, -300), global_position + Vector2(0, 1500))
		if down:
			break
	_floor_y = down.position.y if down else global_position.y
	global_position.y = _floor_y
	_left = global_position.x - 900.0
	_right = global_position.x + 900.0
	var found_l := false
	var found_r := false
	for up in [60.0, 160.0, 260.0]:
		var mid := Vector2(global_position.x, _floor_y - up)
		var l := _ground_ray(space, mid, mid + Vector2(-3000, 0))
		var r := _ground_ray(space, mid, mid + Vector2(3000, 0))
		if l and (not found_l or l.position.x > _left):
			_left = l.position.x
			found_l = true
		if r and (not found_r or r.position.x < _right):
			_right = r.position.x
			found_r = true
	var st := get_parent().get_node_or_null("Start") as Node2D
	var en := get_parent().get_node_or_null("End") as Node2D
	if st and en:
		_left = maxf(_left, minf(st.global_position.x, en.global_position.x))
		_right = minf(_right, maxf(st.global_position.x, en.global_position.x))
	_left += 60.0
	_right -= 60.0


func _process(delta: float) -> void:
	_grace = maxf(_grace - delta, 0.0)
	_anim_t += delta
	if _anim.size() > 0:
		var i := int(_anim_t * _anim_fps)
		if _once and i >= _anim.size():
			if _then.size() > 0:
				_play(_then, _then_fps)
				i = 0
			else:
				i = _anim.size() - 1
		_sprite.frame = _anim[i % _anim.size()]
	if not _started and not dying:
		_wait_for_player()
	elif not _busy and not dying and not _finale:
		_next_attack()
	if _started and not _intro and not dying:
		_storm(delta)


func _wait_for_player() -> void:
	if trigger:
		return   # the trigger starts it
	for p in BossTargets.everyone(get_tree()):
		if is_instance_valid(p) and p.global_position.distance_to(global_position) < start_distance:
			begin_fight()
			return


func begin_fight() -> void:
	if _started:
		return
	_started = true
	_busy = true
	_intro = true
	if music:
		_music.play()
	# INTRO: the sky marks the spot, lightning crashes down, she's crouched in it crackling,
	# then she stands and throws her arms out with a thunderclap
	_face(_player_x())
	var hint := Node2D.new()
	get_parent().add_child(hint)
	hint.global_position = global_position
	var line := _bolt(hint, Vector2.ZERO, CEILING, 0.0, B_WARN, 1.0, true, 0.14)
	var blink := line.create_tween().set_loops()
	blink.tween_property(line, "modulate:a", 0.25, 0.08)
	blink.tween_property(line, "modulate:a", 0.8, 0.08)
	StormFx.flash(self, 0.12, 0.3, Color(0.3, 0.4, 0.7))   # the sky darkens a moment
	await _wait(0.8)
	if is_instance_valid(hint):   # (may be gone already)
		hint.queue_free()
	_sound2(BOLT_SFX)
	_sound(THUNDER_SFX)
	var fx := Node2D.new()
	get_parent().add_child(fx)
	fx.global_position = global_position
	_bolt(fx, Vector2.ZERO, CEILING, 0.0, B_STRIKE, 14.0, false, 0.45)
	StormFx.flash(self, 0.55, 0.35)
	StormFx.shake(self, 12.0, 0.45)
	await _wait(0.12)
	_sprite.visible = true
	_play(F_FLASH, 14.0, true, F_CHARGE, 14.0)
	_hum.play()
	_floor_spark(global_position.x - 40, 0.8)
	_floor_spark(global_position.x + 40, 0.8)
	await _wait(1.3)
	_hum.stop()
	if is_instance_valid(fx):   # (may be gone already)
		fx.queue_free()
	await _pose(F_CROUCH, 0.12)
	await _pose(F_READY, 0.15)
	_play(F_FLASH, 14.0, true, F_CHARGE, 16.0)   # her peel-out charge (the meter charge), not the spindash
	_sound(THUNDER_SFX)
	_spark_burst(global_position + Vector2(0, -50), 1.6)
	GlobalSignals.emit_signal("camerashake")
	GlobalSignals.disable_boss_ui.emit(false)
	update_health_bar.emit(health, max_health)
	await _wait(1.0)
	await _pose(F_READY, 0.15)
	_intro = false
	_busy = false


# --- Picking what to do -----------------------------------------------------------

func _next_attack() -> void:
	_busy = true
	var moves := ["dash", "strikes", "slam"]
	moves.erase(_last_attack)
	var pick: String = moves[randi() % moves.size()]
	_last_attack = pick
	match pick:
		"dash": await _volt_dash()
		"strikes": await _lightning_strikes()
		"slam": await _thunder_slam()
	if dying or _finale or not is_inside_tree():
		return
	_play(F_STANCE, 8.0)
	var idle := randf_range(idle_time.x, idle_time.y) * (0.75 if phase2 else 1.0)
	await _wait(idle * 0.35)
	# not stuck against a wall: she runs out to a better spot
	if pick != "dash" and (global_position.x - _left < 150.0 or _right - global_position.x < 150.0):
		await _run_to(_spot_away_from_player())
	await _turn_to(_player_x())   # keeps an eye on you
	await _wait(idle * 0.65)
	_busy = false


# Somewhere in the arena a good way from you
func _spot_away_from_player() -> float:
	var px := _player_x()
	var a := clampf(px - randf_range(260.0, 420.0), _left + 40.0, _right - 40.0)
	var b := clampf(px + randf_range(260.0, 420.0), _left + 40.0, _right - 40.0)
	return a if absf(a - px) > absf(b - px) else b


# Runs over to x: speeds up, her run picks up into her fast run, then she brakes
# (skidding if she was going fast) and settles
func _run_to(x: float) -> void:
	if absf(x - global_position.x) < 20.0:
		return
	await _turn_to(x)
	var dir := signf(x - global_position.x)
	var speed := 0.0
	var skidding := false
	while is_inside_tree() and not dying and not _finale:
		var d := get_process_delta_time()
		var left_to_go := absf(x - global_position.x)
		if left_to_go < 3.0:
			break
		var brake_at := speed * speed / (2.0 * run_brake)
		if left_to_go <= brake_at + 4.0:
			speed = maxf(move_toward(speed, 0.0, run_brake * d), 90.0)
			if speed > 300.0 and not skidding:
				skidding = true
				_play(F_SKID, 14.0)
		else:
			speed = move_toward(speed, run_speed, run_accel * d)
			if speed > 420.0:
				_play(F_RUN_FAST, 10.0 + speed / 60.0)
			else:
				_play(F_RUN, 8.0 + speed / 50.0)
		global_position.x = move_toward(global_position.x, x, speed * d)
		await BossTargets.frame(Engine.get_main_loop())
	global_position.x = x
	_face(_player_x())
	await _pose(F_READY, 0.12)


# VOLT DASH: the sky hits her, she lights up white and crackles, then shoots across the arena
# (the floor sparks behind her) and skids to a stop at the far side
func _volt_dash() -> void:
	var to_right := _player_x() > global_position.x
	await _turn_to(_player_x())
	await _pose(F_CROUCH, 0.12)
	_play(F_FLASH, 14.0, true, F_CHARGE, 14.0)
	_channel()
	_sound(CHARGE_SFX)
	_hum.play()
	var goal := _right if to_right else _left
	_floor_warning(global_position.x, goal, dash_windup)   # her path lights up: get off the floor
	await _wait(dash_windup)
	_sound(ZAP_SFX)
	_play(F_DASH, 18.0)
	_touch.monitorable = touch_damage
	var top := dash_speed * (1.15 if phase2 else 1.0)
	var speed := 0.0
	var braking := false
	const BRAKE := 4200.0
	var last := global_position.x
	while is_inside_tree() and not dying and not _finale:
		var d := get_process_delta_time()
		var left_to_go := absf(goal - global_position.x)
		if left_to_go < 2.0:
			break
		if not braking and left_to_go <= speed * speed / (2.0 * BRAKE) + 4.0:
			braking = true
			_play(F_SKID, 14.0)
			_hum.stop()
		speed = maxf(move_toward(speed, 0.0 if braking else top, (BRAKE if braking else top / 0.15) * d), 100.0)
		global_position.x = move_toward(global_position.x, goal, speed * d)
		if absf(global_position.x - last) >= spark_every and not braking:
			last = global_position.x
			_floor_spark(global_position.x, spark_time)
		await BossTargets.frame(Engine.get_main_loop())
	_touch.monitorable = false
	_hum.stop()
	await _pose([F_SKID[1]], 0.25)
	await _pose(F_READY, 0.15)


# LIGHTNING STRIKES: arms up, the sky hits her, marks a few spots (one on you), then they get hit
func _lightning_strikes() -> void:
	await _turn_to(_player_x())
	await _pose(F_READY, 0.12)
	_play(F_FLASH, 14.0, true, F_CHARGE, 16.0)   # her peel-out charge (the meter charge), not the spindash
	_channel()
	_sound(CHARGE_SFX)
	var spots := [clampf(_player_x(), _left, _right)]
	for i in strikes + (1 if phase2 else 0) - 1:
		spots.append(randf_range(_left, _right))
	for x in spots:
		_strike(x, strike_warning)
		await _wait(0.2)
	await _wait(strike_warning + strike_time)
	await _pose(F_READY, 0.15)


# THUNDER SLAM: crouches, springs up in her airspin up jump, the sky hits her at the top
# and she stomps right down like a stone: shock waves run both ways along the floor (jump them). Twice in phase 2.
func _thunder_slam() -> void:
	await _turn_to(_player_x())
	for n in (2 if phase2 else 1):
		if dying or _finale or not is_inside_tree():
			return
		# charges up crouched (the floor crackles round her) before she springs
		_play(F_CHARGE, 14.0)
		_hum.play()
		_sound(CHARGE_SFX)
		await _wait(0.45 if n == 0 else 0.3)
		_hum.stop()
		_play(F_AIRUP, 20.0, true, [F_AIRUP[-1]], 1.0)   # springs up in her airspin up
		_touch.monitorable = touch_damage
		var vy := -slam_jump
		var reached_top := false
		while is_inside_tree() and not dying and not _finale:
			var d := get_process_delta_time()
			vy += slam_gravity * d
			if vy >= 0.0 and not reached_top:
				reached_top = true
				# at the top the sky hits her and she goes straight into her stomp, right down
				_play(F_SLAM, 14.0)
				_channel(0.7)
				# where the shock waves will run: both ways from under her
				_floor_warning(global_position.x, _left - 40.0, 0.45)
				_floor_warning(global_position.x, _right + 40.0, 0.45)
				await _wait(0.18)
				vy = 500.0
			global_position.y += vy * d
			if reached_top:
				vy += slam_gravity * 1.2 * d
			if global_position.y >= _floor_y:
				global_position.y = _floor_y
				break
			await BossTargets.frame(Engine.get_main_loop())
		_touch.monitorable = false
		_sound(THUNDER_SFX)
		StormFx.shake(self, 9.0, 0.3)
		_blast(global_position + Vector2(0, -20), 1.3)
		_scorch(global_position.x, 1.6)
		for side in [-1.0, 1.0]:
			_pulse(side)
		await _pose(F_CROUCH, 0.3)
		await _pose(F_READY, 0.15)
		if n == 0 and phase2:
			await _wait(0.35)


# --- Electric things --------------------------------------------------------------

# A flickering warning line along the floor from x to x2 (where something's about to come through)
func _floor_warning(x: float, x2: float, time: float) -> void:
	var length := absf(x2 - x)
	if length < 10.0:
		return
	var w := Node2D.new()
	get_parent().add_child(w)
	w.global_position = Vector2(x, _floor_y - 10.0)
	var line := _bolt(w, Vector2.ZERO, length, PI * 0.5 * signf(x2 - x), B_WARN, 1.0, true, 225.0 / length)   # same width as the sky warnings
	var blink := line.create_tween().set_loops()
	blink.tween_property(line, "modulate:a", 0.2, 0.07)
	blink.tween_property(line, "modulate:a", 0.9, 0.07)
	await _wait(time)
	if is_instance_valid(w):
		w.queue_free()


# The sky hits her: she's the storm
func _channel(power := 1.0) -> void:
	StormFx.sky_bolt(get_parent(), Vector2(global_position.x, _floor_y), 0.6 * power, 0.35)   # through her, down to the floor
	_sound2(BOLT_SFX)
	StormFx.flash(self, 0.2 * power, 0.15)
	StormFx.shake(self, 6.0 * power, 0.25)
	_spark_burst(global_position + Vector2(0, -30), 1.0 * power)


# Now and then lightning cracks somewhere in the sky behind the fight
func _storm(delta: float) -> void:
	_storm_t -= delta
	if _storm_t > 0.0:
		return
	_storm_t = randf_range(2.2, 4.5) * (0.6 if phase2 else 1.0)
	var x := randf_range(_left - 200.0, _right + 200.0)
	var b := StormFx.sky_bolt(get_parent(), Vector2(x, _floor_y), 0.5, 0.45)   # every bolt reaches the ground
	b.z_index = -2
	b.modulate = Color(1, 1, 1, 0.55)
	StormFx.flash(self, 0.08, 0.2)
	StormFx.shake(self, 1.5, 0.15)


func _hazard(size: Vector2, at: Vector2) -> Area2D:
	var a := Area2D.new()
	a.add_to_group("enemyattack")
	a.add_to_group("electric_attack")   # her lightning: Surge (playing her) doesn't feel it
	a.add_to_group("surge_shock")
	a.collision_layer = 0xFFFFFFFF
	a.collision_mask = 0xFFFFFFFF
	a.monitoring = false
	var c := CollisionShape2D.new()
	var r := RectangleShape2D.new()
	r.size = size
	c.shape = r
	a.add_child(c)
	get_parent().add_child(a)
	a.global_position = at
	return a


# A bolt of the game's lightning at the characters' pixel size: its hit at "at" (local to host),
# "length" long, pointing "angle" away (0 = straight up, snapped to quarter turns so the pixels stay clean)
func _bolt(host: Node2D, at: Vector2, length: float, angle: float, frames: Array, fps: float, loop := true, _thick := 1.0, flip := false) -> Node2D:
	var b := StormFx.pixel_bolt(host, host.to_global(at), length, int(roundf(angle / (PI / 2.0))), frames[0], flip)
	_animate_bolt(b, frames, fps, loop)
	return b


func _animate_bolt(b: Node2D, frames: Array, fps: float, loop: bool) -> void:
	var t := 0.0
	while is_instance_valid(b):
		var i := int(t * fps)
		if i >= frames.size():
			if not loop:
				b.queue_free()
				return
			i %= frames.size()
		StormFx.set_frame(b, frames[i])
		t += get_process_delta_time()
		await BossTargets.frame(Engine.get_main_loop())


# The floor crackling for a bit
func _floor_spark(x: float, time: float) -> void:
	if x < _left - 30 or x > _right + 30:
		return
	var h := _hazard(Vector2(34, 30), Vector2(x, _floor_y - 15))
	_bolt(h, Vector2(0, 15), 64.0, 0.0, B_CRACKLE, 14.0, true, 2.6)
	var tw := h.create_tween()
	tw.tween_interval(time)
	tw.tween_property(h, "modulate:a", 0.0, 0.2)
	tw.tween_callback(h.queue_free)


# A lightning strike: the warning line first, then the bolt comes down
func _strike(x: float, warning: float) -> void:
	var hint := Node2D.new()
	get_parent().add_child(hint)
	hint.global_position = Vector2(x, _floor_y)
	var line := _bolt(hint, Vector2.ZERO, CEILING, 0.0, B_WARN, 1.0, true, 0.14)
	var blink := line.create_tween().set_loops()
	blink.tween_property(line, "modulate:a", 0.25, 0.08)
	blink.tween_property(line, "modulate:a", 0.8, 0.08)
	await _wait(warning)
	if is_instance_valid(hint):
		hint.queue_free()
	if not is_inside_tree():
		return
	_sound2(BOLT_SFX)
	var h := _hazard(Vector2(strike_width, HURT_H), Vector2(x, _floor_y - HURT_H * 0.5))
	_bolt(h, Vector2(0, HURT_H * 0.5), CEILING, 0.0, B_STRIKE, B_STRIKE.size() / (strike_time + 0.25), false, 0.32)
	StormFx.flash(self, 0.14, 0.1)
	StormFx.shake(self, 5.0, 0.2)
	_floor_spark(x - 40, 0.5)
	_floor_spark(x + 40, 0.5)
	_scorch(x)
	GlobalSignals.emit_signal("camerashake")
	var tw := h.create_tween()
	tw.tween_interval(strike_time)
	tw.tween_callback(func() -> void:
		var c := h.get_child(0) as CollisionShape2D
		if c:
			c.set_deferred("disabled", true))   # the picture fades a moment longer than it hurts
	tw.tween_interval(0.3)
	tw.tween_callback(h.queue_free)


# A shock wave running along the floor
func _pulse(dir: float) -> void:
	var h := _hazard(Vector2(40, pulse_height), Vector2(global_position.x, _floor_y - pulse_height * 0.5))
	_bolt(h, Vector2(-8, pulse_height * 0.5), pulse_height * 1.7, 0.0, B_LIVE, 16.0, true)
	_bolt(h, Vector2(8, pulse_height * 0.5), pulse_height * 1.4, 0.0, [3, 4, 2], 16.0, true, 1.0, true)
	var goal := (_right + 80.0) if dir > 0 else (_left - 80.0)
	var tw := h.create_tween()
	tw.tween_property(h, "global_position:x", goal, absf(goal - h.global_position.x) / pulse_speed)
	tw.tween_callback(h.queue_free)


func _spark_burst(at: Vector2, size: float) -> void:
	# lightning crackling off her, at the characters' pixel size (bigger = a couple more of them)
	var n := 1 if size < 1.2 else 2
	for i in n:
		var c := _anim_fx(CRACKLE_TEX, 16, get_parent(), at + Vector2((i - (n - 1) * 0.5) * 30, 0) - get_parent().global_position, 24.0, false)
		c.flip_h = i == 1


# One of the effects sprite sheets, played at the characters' pixel size ("at" local to host)
func _anim_fx(tex: Texture2D, frames: int, host: Node2D, at: Vector2, fps: float, loop: bool) -> Sprite2D:
	var s := Sprite2D.new()
	s.texture = tex
	s.hframes = frames
	s.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	s.z_index = 2
	host.add_child(s)
	s.position = at
	s.scale = Vector2.ONE * StormFx.PX / maxf(absf(host.global_scale.x), 0.001)
	var tw := s.create_tween()
	if loop:
		tw.set_loops()
	for f in frames:
		tw.tween_callback(s.set.bind("frame", f))
		tw.tween_interval(1.0 / (fps * 1.5))   # effects play a bit faster
	if not loop:
		tw.tween_callback(s.queue_free)
	return s


func _blast(at: Vector2, size: float) -> void:
	var s := Sprite2D.new()
	s.texture = BLAST_TEX
	s.hframes = 4
	s.scale = Vector2.ONE * StormFx.PX   # same pixels as the characters
	s.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	get_parent().add_child(s)
	s.global_position = at
	var tw := s.create_tween()
	tw.tween_property(s, "frame", 3, 0.3)
	tw.tween_property(s, "modulate:a", 0.0, 0.2)
	tw.tween_callback(s.queue_free)


# --- Getting hit ------------------------------------------------------------------

func _on_hitbox_area_entered(area: Area2D) -> void:
	if not _started or _intro or dying or _finale or _grace > 0.0:
		return
	var by_item: bool = area.is_in_group("item") and preload("res://Scripts/Effects/item_hit.gd").counts(area, self)
	if not (area.is_in_group("Playerattack") or by_item):
		return
	_grace = hit_grace
	if area.is_in_group("Player") and is_instance_valid(area.get_parent()):
		area.get_parent().set("can_stomp", true)
		area.get_parent().set("bounce", 0)
	if by_item:
		preload("res://Scripts/Effects/item_hit.gd").consume(area.get_parent(), self)
	_take(Test.boss_damage)


func _take(amount: int) -> void:
	health = maxi(health - amount, 0)
	update_health_bar.emit(health, max_health)
	_sound2(HIT_SFX)
	var m := _sprite.material as ShaderMaterial
	m.set_shader_parameter("flash_amount", 1.0)
	get_tree().create_timer(0.1, false).timeout.connect(func() -> void:
		if is_instance_valid(m):
			m.set_shader_parameter("flash_amount", 0.0))
	if not phase2 and health <= max_health * phase2_at and health > 0:
		phase2 = true
		_spark_burst(global_position + Vector2(0, -50), 1.5)
		_power_up()
	if health <= 0:
		_out_of_health()


# --- How it looks ----------------------------------------------------------------

# A scorch mark where lightning hit the floor: a few burnt pixels and embers that blink out in steps
func _scorch(x: float, size := 1.0) -> void:
	if x < _left - 30 or x > _right + 30:
		return
	var px := StormFx.PX
	var mark := Node2D.new()
	mark.z_index = 1
	get_parent().add_child(mark)
	mark.global_position = (Vector2(x, _floor_y) / px).round() * px
	var w := int(9 * size)
	for i in w * 2:
		var r := ColorRect.new()
		r.color = Color(0.07, 0.07, 0.12)
		var bit := randi_range(1, 3)
		r.size = Vector2(bit, 1) * px
		r.position = Vector2(randi_range(-w, w - bit), -1 if randf() < 0.25 else 0) * px
		r.mouse_filter = Control.MOUSE_FILTER_IGNORE
		mark.add_child(r)
	for i in int(4 * size):
		var e := ColorRect.new()
		e.color = Color(0.7, 0.9, 1.0) if randf() < 0.6 else Color.WHITE
		e.size = Vector2.ONE * px
		e.position = Vector2(randi_range(-w, w), -randi_range(1, 4)) * px
		e.mouse_filter = Control.MOUSE_FILTER_IGNORE
		e.set_meta("ember", true)
		mark.add_child(e)
	var tw := mark.create_tween()
	for k in 6:   # embers blink out one beat at a time
		tw.tween_interval(0.18)
		tw.tween_callback(func() -> void:
			for c in mark.get_children():
				if c.has_meta("ember") and randf() < 0.45:
					c.visible = false)
	tw.tween_interval(1.2)
	for a in [0.6, 0.3]:   # the burn fades in hard steps
		tw.tween_callback(mark.set.bind("modulate", Color(1, 1, 1, a)))
		tw.tween_interval(0.25)
	tw.tween_callback(mark.queue_free)


# Half health: she powers up. A beat frozen, a flash, then she crackles for the rest of the fight
var _power_aura: Node2D

func _power_up() -> void:
	StormFx.flash(self, 0.75, 0.45, Color(0.85, 0.95, 1.0))
	StormFx.shake(self, 12.0, 0.5)
	_sound(THUNDER_SFX)
	_channel(1.3)
	Engine.time_scale = 0.05
	await (Engine.get_main_loop() as SceneTree).create_timer(0.14, true, false, true).timeout
	if Engine.time_scale < 0.1:
		Engine.time_scale = 1.0
	if not is_inside_tree() or dying or _finale or is_instance_valid(_power_aura):
		return
	_power_aura = Node2D.new()
	_power_aura.z_index = -1   # behind her
	add_child(_power_aura)
	_power_aura.position = Vector2(0, -40) * sprite_scale
	for i in 2:
		var c := _anim_fx(CRACKLE_TEX, 16, _power_aura, Vector2((i * 2 - 1) * 10, i * 8 - 4), 20.0 + i * 4.0, true)
		c.modulate.a = 0.8
		c.z_index = -1


# --- The end: a few words, then she overloads ------------------------------------------

func _out_of_health() -> void:
	if _finale or dying:
		return
	_finale = true
	_busy = true
	_touch.monitorable = false
	_hum.stop()
	get_tree().call_group("EnemyProjectile", "queue_free")
	get_tree().call_group("surge_shock", "queue_free")
	var tw := create_tween()
	tw.tween_property(self, "global_position:y", _floor_y, 0.25)
	_play([F_HURT], 1.0)
	await _wait(0.7)
	_play(F_WAIT, 6.0)
	if Net.online:
		_defeated()
		return
	if is_inside_tree():
		_overload()


# Lightning everywhere until she burns out. Stay on the move.
func _overload() -> void:
	await _pose(F_CROUCH, 0.15)
	_play(F_FLASH, 14.0, true, F_CHARGE, 16.0)
	_hum.play()
	_sound(THUNDER_SFX)
	_channel(1.2)
	var aura := Node2D.new()
	add_child(aura)
	aura.position = Vector2(0, -40)
	for i in 3:
		var c := _anim_fx(CRACKLE_TEX, 16, aura, Vector2((i - 1) * 18, 0), 24.0, true)
		c.flip_h = i == 2
	await _wait(0.4)
	_play(F_FLASH, 14.0, true, F_CHARGE, 16.0)   # her peel-out charge (the meter charge), not the spindash
	var t := 0.0
	var aim := true
	while t < overload_time and is_inside_tree():
		# every other one at you, the rest anywhere
		var x := clampf(_player_x(), _left, _right) if aim else randf_range(_left, _right)
		aim = not aim
		_strike(x, 0.6)
		if int(t / overload_gap) % 5 == 0:
			_channel(0.7)
		t += overload_gap
		_sprite.modulate = Color(1.3, 1.5, 1.9) if int(t * 10) % 2 == 0 else Color.WHITE
		await _wait(overload_gap)
	_hum.stop()
	_sprite.modulate = Color.WHITE
	if is_instance_valid(aura):
		aura.queue_free()
	await _pose(F_CHARGE, 0.6, 6.0)   # sparking out
	if not is_inside_tree():
		return   # you went down during it: the floor's already restarting
	_defeated()


func _defeated(by: Node2D = null) -> void:
	if not is_inside_tree():
		return
	dying = true
	if is_instance_valid(_power_aura):
		_power_aura.queue_free()
	GlobalCanvasLayer.tricks += 10
	_music.stop()
	_hum.stop()
	boss_defeated.emit()
	get_tree().call_group("EnemyProjectile", "queue_free")
	get_tree().call_group("surge_shock", "queue_free")
	SUPER_FX.vfx("spark", global_position + Vector2(0, -40), get_parent(), 3.0)
	_blast(global_position + Vector2(0, -40), 3.0)
	_spark_burst(global_position + Vector2(0, -40), 2.0)
	_sound2(ZAP_SFX)
	GlobalSignals.emit_signal("camerashake")
	_play([F_HURT], 1.0)
	var away := -1.0 if (by and by.global_position.x > global_position.x) else 1.0
	var vel := Vector2(away * 450.0, -650.0)
	var t := 0.0
	while t < 1.6 and is_inside_tree():
		var d := get_process_delta_time()
		t += d
		vel.y += 1400.0 * d
		global_position += vel * d
		_sprite.rotation += away * 10.0 * d
		await BossTargets.frame(Engine.get_main_loop())
	if not is_inside_tree():
		return   # the floor's gone (you went down): nothing to finish
	end.emit()
	queue_free()


# --- Little things ------------------------------------------------------------------

func _player() -> Node2D:
	_target = BossTargets.pick(self)
	return _target


func _player_x() -> float:
	var p := _player()
	return p.global_position.x if p else global_position.x


func _face(x: float) -> void:
	_sprite.flip_h = x < global_position.x


func _play(frames: Array, fps: float, once := false, then: Array = [], then_fps := 8.0) -> void:
	if _anim == frames and not once and not _once:
		return
	_anim = frames
	_anim_fps = fps
	_anim_t = 0.0
	_once = once
	_then = then
	_then_fps = then_fps


# Turns round to face x: a quick in-between frame, not a snap
func _turn_to(x: float) -> void:
	if (x < global_position.x) == _sprite.flip_h or absf(x - global_position.x) < 4.0:
		return
	var was := _anim
	var fps := _anim_fps
	_play(F_TURN, 1.0)
	await _wait(0.07)
	_sprite.flip_h = x < global_position.x
	_play(was, fps)


# A short pose, then on to the next
func _pose(frames: Array, time: float, fps := 12.0) -> void:
	_play(frames, fps)
	await _wait(time)


func _wait(t: float) -> Signal:
	return get_tree().create_timer(t, false).timeout


func _sound(s: AudioStream) -> void:
	_sfx.stream = s
	_sfx.play()


func _sound2(s: AudioStream) -> void:
	_sfx2.volume_db = bolt_volume_db if s == BOLT_SFX else sfx_volume_db
	_sfx2.stream = s
	_sfx2.play()
