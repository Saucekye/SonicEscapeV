extends Player
# Surge: Sonic's moves, but holding up + jump charges her meter instead of the peel out

@onready var airspin_component: Node = $Airspin
@onready var flick_component: Node = $Flick
@onready var homingattack_component: Node = $HomingAttack
@onready var airup_component: Node = $Airup
@onready var stomp_component: Node = $Stomp
@onready var trick_component: Node = $Trick
@onready var wall_jump_component: Node = $WallJump
@onready var drop_dash_component: Node = $DropDash
@onready var meter_charge_component: Node = $MeterCharge
@onready var ground_boost_component: Components_Action = $GroundBoost

# She's the storm: lightning out of the sky hits her when she boosts, lets a spin dash go and lands
# a stomp, and hits what she hits
const MeterCharge := preload("res://Scripts/Characters/Components/Ground Actions/meter_charge.gd")
@export var storm_on_moves := true
const BOLT_SFX := preload("res://misc/lightningsfx.MP3")
var _was_boosting := false
var _was_spindash := false
var _stomped := false
var _hit_wait := 0.0
var _zap: AudioStreamPlayer2D


func _ready():
	super._ready()
	boost_sprite.modulate.a = 0.42   # her boost: blue and white, see-through like the others
	_zap = AudioStreamPlayer2D.new()
	_zap.stream = BOLT_SFX
	_zap.volume_db = -10.0
	_zap.bus = &"SFX" if AudioServer.get_bus_index("SFX") >= 0 else &"Master"
	add_child(_zap)
	enemy_hit.connect(func(at: Vector2) -> void:
		if storm_on_moves and _hit_wait <= 0.0:
			_hit_wait = 0.15
			MeterCharge.sky_strike(self, 0.6, false, at)
			_zap_sound(1.3))


func _physics_process(delta):
	super._physics_process(delta)
	if not storm_on_moves or not is_player:
		return
	_hit_wait -= delta
	if is_boosting and not _was_boosting and is_on_floor():
		MeterCharge.sky_strike(self, 0.9, true)
		_zap_sound(1.0)
	_was_boosting = is_boosting
	if _was_spindash and not is_spinningdash and is_on_floor() and absf(motion.x) > 600.0:
		MeterCharge.sky_strike(self, 0.8)
		_zap_sound(1.15)
	_was_spindash = is_spinningdash
	# a stomp: the sky hits where she lands
	if not is_on_floor():
		if ap.current_animation == "stomp":
			_stomped = true
	elif _stomped:
		_stomped = false
		MeterCharge.sky_strike(self, 1.1, true)
		_zap_sound(0.9)


func _zap_sound(pitch: float) -> void:
	_zap.pitch_scale = pitch * randf_range(0.95, 1.05)
	_zap.play()


func handle_air_actions(is_grounded) -> void:
	# Don't Homing Attack if Down + ui_accept are pressed together
	if inp_just_pressed("ui_accept") and not inp_pressed("ui_down"):
		if homingattack_component.has_target():
			homingattack_component.action()
			return

	flick_component.action()
	airspin_component.action()
	airup_component.action()
	stomp_component.action()
	trick_component.action()
	ground_boost_component.air_handler()

func handle_ground_action() -> void:
	# (no drop dash for Surge)
	is_drop_dashing = false
	meter_charge_component.action()
	ground_boost_component.action()


func handle_wall_mechanics() -> void:
	wall_jump_component.action()


func _on_boost_animation_finished() -> void:
	$Boost.play("default")
