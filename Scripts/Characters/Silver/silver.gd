extends Player
# Silver: plays like Cream, but the airspin button is psychokinesis (grab an enemy, then throw it)

@onready var fly_component: Node = $Fly
@onready var psycho_component: Node = $Psychokinesis
@onready var stomp_component: Node = $Stomp
@onready var trick_component: Node = $Trick

# His boost effect: Sonic's, in his cyan (he had a tiny one with no burst at the start)
const BOOST_TEX := preload("res://Sprites/Effects/psychicboosteffect.png")
const SHOCK_TEX := preload("res://Sprites/Effects/psychicshockwave.png")

func _ready() -> void:
	super._ready()
	var sf := SpriteFrames.new()
	for a in [["default", BOOST_TEX, 15.0, true], ["shockwave", SHOCK_TEX, 25.0, false]]:
		if not sf.has_animation(a[0]):
			sf.add_animation(a[0])
		sf.set_animation_speed(a[0], a[2])
		sf.set_animation_loop(a[0], a[3])
		for i in 4:
			var at := AtlasTexture.new()
			at.atlas = a[1]
			at.region = Rect2(96 * i, 0, 96, 144)
			sf.add_frame(a[0], at)
	boost_sprite.sprite_frames = sf
	boost_sprite.scale = Vector2(0.017250001, 0.018625)   # same as Sonic's
	boost_sprite.modulate = Color(1, 1, 1, 0.32156864)
	boost_sprite.position = Vector2(-0.04, 0.0)
	boost_sprite.play("default")
	# the burst plays once, then the trail loops (it used to stop on the burst's last frame)
	boost_sprite.animation_finished.connect(func():
		if boost_sprite.animation == &"shockwave":
			boost_sprite.play("default"))


func handle_air_actions(_is_grounded) -> void:
	fly_component.action()
	psycho_component.action()
	stomp_component.action()
	trick_component.action()

func handle_ground_action() -> void:
	psycho_component.action()

func handle_wall_mechanics() -> void:
	pass


# Psychokinesis works on rails too (the other air moves don't)
func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	if grinding and is_player and not is_player_dead:
		psycho_component.action()
