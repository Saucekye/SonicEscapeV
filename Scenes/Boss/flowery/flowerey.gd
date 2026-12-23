extends Node2D

signal health_changed(current: int, maximum: int)
# Same signal the other bosses use to drive the boss HP bar
signal update_health_bar(boss_health: int, boss_max_health: int)
signal phase_changed(new_phase: int)
signal defeated
signal end # emitted on death; the chunk's level script listens to this
signal lunge_done
# Halfway transition internals (the transition waits for both before showing the heart)
signal voices_finished
signal wipe_finished
signal phase1_finished(hp: int) # the finale is over: the level generator loads phase 2
# Lilypad chain: how many jumps in a row the heart has made (0 = not jumping). Use it to speed attacks up.
signal lilypad_chain_changed(count: int)

enum State { INACTIVE, INTRO, IDLE, ATTACKING, TRANSITION, DYING }


# ---------------- TUNING ----------------
# Inspector layout (every group is a dropdown):
#   General                    health, bar, music, chase, flow, rewards
#   Phase 1                    every attack so far (Jarona, Jarona 2, Jarona 3)
#   Middle Point (Transition)  parry + exit, voices, screen wipe, background stripes, the heart section and the finale
#   Phase 2                    empty for now, no attacks yet
#   Debug                      testing helpers

# =====================================================================
@export_group("General")
# =====================================================================
@export_subgroup("Health")
# true: health is computed like the other bosses, clamp(Test.level * 2, 15, 50).
# false: the max_health value below is used as is.
@export var scale_health_with_level: bool = true
@export_range(0.1, 1.0) var health_share := 0.65   ## his health vs the other bosses (was 1.0: too long)
@export var max_health: int = 30
# Phase 2's health bar, as a fraction of phase 1's max_health. In phase 1 his health never drops below 1:
# reaching 1 HP starts the middle point (transition).
@export_range(0.05, 1.0, 0.05) var phase2_health_fraction: float = 0.5

@export_subgroup("Phases")
@export var phase_thresholds: Array[float] = [0.5]
# One entry per phase: element 0 = Phase 1, element 1 = Phase 2
@export var idle_times: Array[float] = [3.0, 1.8]
@export var hits_to_interrupt_idle: int = 3

@export_subgroup("Fight Flow")
# true: the fight starts as soon as the scene loads.
# false: it waits until begin_fight() is called (e.g. from the level intro's "start" signal).
@export var auto_start: bool = true
# Where Flowery waits while idling and returns to between lunges.
# Add a Marker2D named "IdlePoint" under this node and move it where you want him.
# If there is none, he uses the position his sprite has when the fight starts.
@export var home_return_time: float = 0.4

@export_subgroup("Music")
# Song + synced lyrics (FloweryLyrics node). Started with the fight, faded out on death.
@export var lyrics: FloweryLyrics
# true: the song keeps playing through the whole middle point (the transition).
# false: it fades out when the transition starts.
@export var keep_music_during_transition: bool = true
# true: the lyrics text is drawn over the black screen of the transition.
# Only the text label moves (into its own CanvasLayer above the black); the song is not touched.
@export var show_lyrics_over_black: bool = true

@export_subgroup("Running (like the Sonic Advance 2 bosses)")
# While the fight is on you're always running: the floor flies by, let go and you keep running in place,
# hold right to get ahead, left to drop back
@export var run_speed: float = 600.0 ## how fast the floor goes by
@export var run_phase_bonus: float = 0.15 ## faster each phase (0.15 = +15%)
@export var catch_up: bool = true ## between attacks he drops back to you, hangs there (hit him!), then races ahead
@export var catch_up_gap: float = 120.0 ## how far ahead of you he stops when he drops back
@export_range(0.0, 1.0, 0.05) var catch_up_drop: float = 1.0 ## how far down toward you he comes (0 = stays up, 1 = right above your head)
@export var catch_up_extra_time: float = 1.2 ## he waits this much longer when he drops back, so there's time to hit him
@export var float_px: float = 4.0 ## he floats up and down this many of his pixels, always (never dead still)
@export var catch_up_hitbox: float = 1.8 ## his hitbox is this much bigger while he's down by you
# His wind pushes you back like Super Silver's and Super Metal's (running into it you only feel some of it)
@export var wind_push: float = 370.0 ## how hard it pushes you back toward the wall
@export var gust_push: float = 1.8 ## a gust pushes this many times harder
const WIND_COLS := [Color(1.0, 0.62, 0.8, 0.85), Color(1.0, 0.95, 0.75, 0.7), Color(1.0, 1.0, 1.0, 0.6)]   # petal pink, pale gold, white
var _wind: Node2D

@export_subgroup("Trail")
# A constant trail behind him, pushed to the left so it looks like he is always moving to the right.
@export var trail_enabled: bool = true
@export var trail_interval: float = 0.04 # seconds between one copy and the next
@export var trail_life: float = 0.4 # how long each copy lasts
@export var trail_drift: float = 160.0 # px each copy is pushed to the left during its life
@export var trail_color: Color = Color(1.0, 1.0, 1.0, 0.4) # tint + starting opacity of the copies (with rainbow on, only its opacity is used)
@export var trail_rainbow: bool = true # each copy gets the next colour of the rainbow
@export var trail_rainbow_speed: float = 1.0 # full rainbow cycles per second
@export_range(0.0, 1.0, 0.05) var trail_rainbow_saturation: float = 0.7 # lower = paler colours

@export_subgroup("Rewards (blue attacks)")
# ONE reward for every blue attack the player breaks: the Jarona 3 blue block (stomp / attack) and
# anything the heart breaks with a dash. Same counters as picking up a ring.
@export var heart_break_rings: int = 1 # rings (Test.rings) granted for breaking ANY blue attack
@export var heart_break_meter: int = 5 # meter (Test.meter) granted with it, like picking up a ring
@export var heart_break_ring_sound: AudioStream
# Free rings (Test.rings) the moment the fight reaches its middle point.
@export var middle_point_rings: int = 10


# =====================================================================
@export_subgroup("Audio Buses")
@export var sfx_bus: StringName = &"SFX"
## Flowery's sound effects, this much quieter than the files (dB)
@export var sfx_trim_db := -7.0

@export_subgroup("Intro")
@export var intro_enabled: bool = true
@export var intro_delay: float = 1.0 # seconds before the intro starts
@export var intro_players_fly_in: bool = true # off when the players walk in themselves (the dark room intro)
@export var intro_anim: StringName = &"Floweridle" # Flowery's phase 1 intro animation
@export var intro_voice: AudioStream
@export var phase2_intro_anim: StringName = &"Floweridle"
@export var phase2_intro_voice: AudioStream
@export var intro_player_ball_anim: StringName = &"ball" # animation names on the PLAYER
@export var intro_player_run_anim: StringName = &"Dash max"
@export var intro_start_height: float = 350.0 # how far above the ground they fly in from
@export var intro_jump_time: float = 0.8
@export var intro_jump_height: float = 150.0 # extra bulge of the arc
@export var intro_run_time: float = 0.8
@export var intro_run_distance: float = 200.0 # how much of the way is run after landing

@export_subgroup("Camera")
@export var arena_camera: Camera2D # empty: the first Camera2D in the arena
@export var hide_side_walls_on_wide_screens: bool = true

@export_group("Phase 1")
# =====================================================================
@export_subgroup("Attack: Jarona (homing lunge)")
@export var jarona1Count: int = 4
@export var jarona1StartSpeed: float = 600.0
@export var jarona1SpeedIncrease: float = 100.0
@export var jarona1SpeedDecrease: float = 150.0
@export var jarona1MinSpeed: float = 300.0
@export var jarona1MaxSpeed: float = 1600.0
@export var jarona1MaxLungeTime: float = 2.0 # safety: lunge ends after this long even without a hit
@export var jarona1RecoilDistance: float = 140.0
@export var jarona1RecoilTime: float = 0.3
@export var jarona_voice_lines: Array[AudioStream] = []


@export_subgroup("Attack: Jarona 2 (lunge + hitboxes)")
# Homing lunge + summoned hitboxes, spawned after each punch. Uses the Jarona lunge settings above.
@export var jarona2HitboxScene: PackedScene # an Area2D scene; if empty, a placeholder circle (with no animation) is built in code
@export var jarona2HitboxAnim: StringName = &"" # played when the hitbox spawns; empty = autoplay, else the first non-RESET animation
@export var jarona2HitboxLaunchAnim: StringName = &"" # optional: played when it launches forward
@export var jarona2HitboxRadius: float = 28.0 # placeholder only
@export var jarona2HitboxSpread: float = 90.0 # distance of each hitbox from his centre, perpendicular to the lunge
@export var jarona2BackDistance: float = 120.0 # how far past the idle point they drift
@export var jarona2BackTime: float = 0.35 # drift back + settle on the player's altitude, then launch immediately
@export var jarona2LockOffsetMin: float = 0.0 # px above/below the player's altitude (0 = exact)
@export var jarona2LockOffsetMax: float = 90.0
@export var jarona2ForwardSpeed: float = 700.0
@export var jarona2ForwardDistance: float = 1800.0
@export var jarona2FlipToDirection: bool = false # flip the hitbox to face its travel direction (assumes the art faces right)

@export_subgroup("Attack: Jarona 3 (walls)")
# Walls of three hitboxes: ground + ceiling always hurt, the middle one breaks when the player stomps/attacks it
# (and grants the shared reward from General > Rewards).
# Positions below use the arena's coordinates (the same numbers the editor shows for nodes in the arena scene).
@export var jarona3Count: int = 3 # how many walls per attack
@export var jarona3Spacing: float = 500.0 # distance in px between one wall and the next
@export var jarona3Speed: float = 500.0
@export var jarona3SpaceNode: NodePath # node whose coordinates the four numbers below use. Empty = Flowery's parent (the arena)
@export var jarona3StartX: float = 2000.0 # x where each wall appears
@export var jarona3EndX: float = 500.0 # x where it is removed
@export var jarona3GroundY: float = 700.0 # y of the floor: the bottom of the ground block sits here
@export var jarona3CeilingY: float = 70.0 # y of the ceiling: the top of the ceiling block sits here
@export var jarona3WindupTime: float = 0.5 # Flowery's windup before the first wall
@export var jarona3TelegraphTime: float = 0.4 # each wall shows up faded and harmless this long before it launches
@export var jarona3HitboxWidth: float = 60.0 # thickness of the ground/ceiling blocks (the safe block uses its texture's width when it has one)
@export var jarona3MiddleSizeMin: float = 60.0 # height of the middle block (random between min and max)
@export var jarona3MiddleSizeMax: float = 160.0
@export var jarona3MiddleHeightMin: float = 150.0 # centre of the middle block, px above the ground (random between min and max)
@export var jarona3MiddleHeightMax: float = 400.0

@export_subgroup("Attack: Jarona 3 (wall art)")
# Leave empty to keep the placeholder rectangles (red = hurts, blue = safe/breakable).
# The collision box always matches the block size.
enum WallArt { STRETCH, TILE } # STRETCH: art is scaled to fill the block. TILE: art repeats at its own size.
@export var jarona3HurtTexture: Texture2D # ground + ceiling blocks (width = jarona3HitboxWidth)
@export var jarona3SafeTexture: Texture2D # middle block: keeps the texture's own width, only its height changes
@export var jarona3SafeTint: Color = Color(0.4, 0.7, 1.0) # tint applied to the safe texture (white = no tint); also the colour of the break particles
@export var jarona3ArtMode: WallArt = WallArt.STRETCH
@export var jarona3FlipToDirection: bool = false # mirror the wall to face its travel direction (assumes the art faces right)


# =====================================================================
@export_group("Middle Point (Transition)")
# =====================================================================
@export_subgroup("1. Parry, Exit & Voices")
# When his health reaches 1 (it never goes lower in phase 1) he gets parried and leaves the screen.
@export var halfway_transition: bool = true
@export var parried_anim: StringName = &"Deflected" # the "parried" animation (the one the recoil already uses)
@export var parried_hold_time: float = 0.5 # how long he stays on screen playing it before leaving
@export var exit_direction: Vector2 = Vector2.RIGHT # direction he flies off in (to the right, off screen)
@export var exit_margin: float = 300.0 # extra distance past the screen edge
@export var exit_time: float = 0.9
@export var transition_voice_1: AudioStream # played first...
@export var transition_voice_2: AudioStream # ...and this one right after it
# true: the real player nodes are paused during the transition (the heart is controlled instead),
# so they can't walk off or get hurt behind the black screen.
@export var freeze_players_during_transition: bool = true

@export_subgroup("1b. Surge (drags the player up)")
# After he leaves to the right he surges up from below the screen, right under the player, and carries
# the player (every player character) off the top of the screen. The screen wipe starts after this.
@export var surge_enabled: bool = true
@export var surge_texture: Texture2D # his look while he rises (empty = his normal sprite)
@export var surge_scale: Vector2 = Vector2.ONE
@export var surge_z_index: int = 10 # drawn above the players
@export var surge_time: float = 1.1
@export var surge_start_margin: float = 40.0 # extra distance below the screen where he starts
@export var surge_exit_margin: float = 150.0 # how far above the top edge the player ends up
@export var surge_sound: AudioStream

@export_subgroup("2. Screen Wipe")
# The rectangles that cover the screen, then it stays black.
@export var transition_layer: int = 5 # CanvasLayer index of the black overlay (the lyrics use this + 1, the heart this + 2)
@export var wipe_start_delay: float = 0.0 # seconds after the surge ends (or after he leaves, if the surge is off)
@export var wipe_rect_count: int = 5
@export var wipe_stagger: float = 0.3 # delay between one rectangle and the next
@export var wipe_grow_time: float = 0.9 # time each rectangle takes to grow past the screen
@export var wipe_max_tilt_deg: float = 6.0 # each rectangle is randomly rotated up to this many degrees either way
@export var wipe_line_width: float = 18.0
# Outline colour of each rectangle in order (the outer ones come first). Repeats if there are fewer colours than rectangles.
@export var wipe_outline_colors: Array[Color] = [Color(0.6, 0.6, 0.6), Color.WHITE, Color.WHITE, Color.WHITE, Color.WHITE]

@export_subgroup("2b. Background Stripes")
# Vertical stripes that scroll left across the black screen, so it looks like the heart is always running right.
# They move at a fixed speed. Every consecutive lilypad bounce makes them faster (the same chain counter the
# attacks use), and they settle back to the normal speed once the heart stops jumping. They live on the black
# overlay, so they are behind the lyrics, the heart and every attack. With lilypad_hold_screen_x on, the distance
# of each jump is also added on top, exactly like it is for the pads and the cacti.
@export var stripes_enabled: bool = true
@export var stripes_color: Color = Color(0.3, 0.3, 0.3, 1.0)
@export var stripes_width: float = 14.0
@export var stripes_spacing: float = 210.0 # distance from the centre of one stripe to the next
@export var stripes_speed: float = 160.0 # px/s to the left at the normal (fixed) speed
@export var stripes_chain_boost: float = 0.4 # extra speed per consecutive bounce (0.4 = +40% for each jump in the chain)
@export var stripes_max_multiplier: float = 3.5 # cap on the speed-up, as a multiple of stripes_speed
@export var stripes_smoothing: float = 6.0 # how quickly the speed follows the chain (higher = snappier, lower = more gradual)
@export var stripes_fade_in: float = 0.6 # seconds the stripes take to fade in once the screen is black

@export_subgroup("3. Heart: Look & Spawn")
# The heart the player controls during the transition. There is no box: the screen edges are its limits.
@export var heart_texture: Texture2D # put the heart image here (it is never rotated or flipped, so draw it facing right)
@export var heart_scale: Vector2 = Vector2.ONE
@export var heart_fade_time: float = 0.8
# Intro: the heart fades in POINTING DOWN in the colour of the current player character (their music_color),
# hangs there, then glows as it turns to face right and turns back into its own (orange) colours.
# The player can only move once that is over. Draw the heart in its final colours (orange): the colour
# of the player character is painted over it during the intro.
@export var heart_intro_hold: float = 0.7 # seconds it hangs there pointing down
@export var heart_turn_time: float = 0.6 # seconds the turn + glow + colour change take
@export var heart_glow_color: Color = Color(1.0, 0.85, 0.5, 1.0) # colour of the glow
@export var heart_awaken_sound: AudioStream # played as it glows and turns
@export var heart_edge_margin: float = 0.0 # extra px kept between the heart and the screen edges
@export_range(0.1, 1.0, 0.05) var heart_hitbox_scale: float = 0.8 # hurtbox size relative to the heart's size

@export_subgroup("3. Heart: Movement")
# Free movement in all four directions, no gravity
@export var heart_speed: float = 260.0

@export_subgroup("3. Heart: Charge & Dash")
# Hold the charge button, release to dash right. A tap = weak dash, a longer hold = stronger dash.
@export_range(0.0, 1.0, 0.05) var heart_charge_burst: float = 0.5 # charge shoots up to this fast, then fills slowly
@export var heart_charge_time: float = 0.6 # seconds to fill from the burst point to full
@export var heart_charge_move_factor: float = 0.2 # walk speed multiplier at full charge
@export var heart_charge_color: Color = Color(1.0, 1.0, 0.3) # the heart tints towards this while charging
@export_range(0.0, 1.0, 0.05) var heart_weak_dash_threshold: float = 0.3 # below this charge the dash is a weak hop
@export var heart_weak_dash_speed: float = 350.0
@export var heart_dash_speed_min: float = 700.0 # strong dash at the threshold
@export var heart_dash_speed_max: float = 1500.0 # strong dash at full charge
@export var heart_dash_hold_time: float = 0.15 # full speed this long, then it decelerates
@export var heart_dash_decel: float = 4500.0
@export var heart_dash_steer: float = 0.5 # moving while dashing (fraction of walk speed)
@export var heart_dash_cooldown_max: float = 0.5 # after a weak dash
@export var heart_dash_cooldown_min: float = 0.17 # after a full dash

@export_subgroup("3. Heart: Dash Attack")
# The dash is an attack: it breaks BLUE attacks (like a regular character's jump/stomp does) and
# flies through them. Everything else still hurts, even during the dash.
# What breaking a blue attack gives is set in General > Rewards (blue attacks).
@export var heart_weak_dash_attacks: bool = false # true: the weak hop breaks blue attacks too
@export var heart_dash_invulnerable: bool = false # true: the dash is also immune to non-blue attacks

@export_subgroup("3. Heart: Damage")
# When the heart is hurt, every player character is hurt too
@export var heart_iframes_time: float = 1.0
@export var heart_hurt_sound_window: float = 0.5 # seconds the players' own sounds (their hurt sound) are let through after the heart is hurt; the rest of the time they are silent

@export_subgroup("3. Heart: Sounds")
@export var heart_charge_sound: AudioStream # optional: loops while charging, pitch rises with charge
@export var heart_dash_light_sound: AudioStream
@export var heart_dash_heavy_sound: AudioStream

@export_subgroup("3. Heart: Hint")
# Hint shown on screen (behind the heart) until the first dash. The finale's "Press Z" prompt uses the same font, size and colour.
@export var dash_hint_text: String = "press and hold Z"
@export var dash_hint_text_touch: String = "press and hold Jump"   ## on a phone (no Z there)
@export var dash_hint_text_pad: String = "press and hold A"       ## with a controller
@export var touch_dead_zone := 0.15     ## phone stick: free 360 movement, this little dead zone (the platforming one is much bigger)
@export var dash_hint_font: Font # optional
@export var dash_hint_font_size: int = 28
@export var dash_hint_color: Color = Color(1, 1, 1, 0.55)
@export_range(0.0, 1.0, 0.05) var dash_hint_screen_y: float = 0.4 # vertical position, as a fraction of the screen height

@export_subgroup("3. Heart: Controls")
# The heart is never rotated or flipped.
@export var heart_action_left: StringName = &"ui_left"
@export var heart_action_right: StringName = &"ui_right"
@export var heart_action_up: StringName = &"ui_up"
@export var heart_action_down: StringName = &"ui_down"
@export var heart_action_charge: StringName = &"ui_accept" # Z: hold to charge, release to dash (also the finale's timing press)

@export_subgroup("3. Heart: Lilypads")
# Touching a lilypad BOUNCES the heart forward: it is invincible, rises, grows and keeps its dash
# trail. Landing on another lilypad bounces it again. Aiming the dash onto the pads is up to the player.
@export var lilypad_enabled: bool = true
@export var lilypad_texture: Texture2D # put the lilypad image here
@export var lilypad_color: Color = Color(0.4, 0.7, 1.0) # blue tint on every lilypad (white = no tint, the texture's own colours)
@export var lilypad_scale: Vector2 = Vector2.ONE
@export var lilypad_size_multiplier: float = 2.0 # on top of lilypad_scale (2.0 = double size; the hitbox grows with it)
@export var lilypad_lock_heart: bool = true # the heart can't walk until it lands on the first lilypad
@export var lilypad_first_distance: float = 240.0 # how far in front of the heart the first lilypad stops
@export var lilypad_slide_time: float = 0.8
@export var lilypad_bounce_distance: float = 300.0 # how far forward (right) a bounce carries the heart; pads placed this far apart line up
# true: while jumping the heart stays at the same x on the screen and EVERYTHING ELSE (pads, cacti, every node in
# the group "heart_hazard", the trail, the background stripes) scrolls left by the distance of the jump instead. The movement between
# the heart and the attacks is exactly the same as before, it just looks like the screen is moving, not the heart.
@export var lilypad_hold_screen_x: bool = true
@export var lilypad_next_pad_range: float = 900.0 # a pad up to this far (x) beyond the pad you bounce off counts as "the next pad": the jump is calculated to land dead centre on it
@export var lilypad_hop_speed: float = 750.0 # px/s of a jump at "100%" speed (see Lilypad Speed-up for the first jump and the gains)
@export var lilypad_hop_time_min: float = 0.15 # a jump never lasts less than this...
@export var lilypad_hop_time_max: float = 1.5 # ...or more than this
@export var lilypad_jump_height: float = 110.0 # how high (px) the heart rises on screen at the top of the jump
@export var lilypad_jump_scale: float = 0.5 # extra size at the top of the jump (0.5 = 50% bigger)
@export var lilypad_shadow_color: Color = Color(0.45, 0.28, 0.12, 0.9) # shadow left on the ground under the jumping heart
@export var lilypad_land_squash: Vector2 = Vector2(1.2, 0.7) # the pad squashes by this when landed on
@export var lilypad_land_cooldown: float = 0.15 # pause before the next charge after the last landing
@export var lilypad_jump_sound: AudioStream
@export var lilypad_land_sound: AudioStream
@export_subgroup("3. Heart: Lilypad Attack")
# Starts after the heart has bounced on the first lilypad: the heart is pushed back to the left, then
# this attack repeats: ONE lilypad followed by rows of full-height cacti (the Jarona 3 wall art:
# "Hurt texture" + "Art mode" in Phase 1 > Jarona 3 (wall art)). Bounce on the pad to jump over them.
@export var lilypad_attack_enabled: bool = true
@export var lilypad_attack_count: int = 10 # how many times the pattern repeats
# The pads are placed so the heart can chain from one to the next: each pad sits after the previous pattern's
# cacti, close enough in x to be landed on, and never higher/lower than the heart can strafe in time.
@export var lilypad_attack_landing_margin: float = 120.0 # px between the last cactus row and the NEXT pad's left edge (this sets the time between patterns)
@export_range(0.1, 1.0, 0.05) var lilypad_attack_reach_safety: float = 0.8 # only this fraction of the strafe distance is ever asked of the player
@export var lilypad_attack_start_delay: float = 0.8 # pause after the push-back, before the first pattern
@export var lilypad_attack_speed: float = 320.0 # px/s everything moves left
@export var lilypad_attack_cactus_rows: int = 3
@export var lilypad_attack_cactus_width: float = 60.0
@export var lilypad_attack_cactus_extra_height: float = 50.0 # added to the screen height (half above, half below)
@export var lilypad_attack_cactus_gap: float = 20.0 # space between one cactus row and the next
@export var lilypad_attack_pad_gap: float = 80.0 # space between the pad's right edge and the first cactus row
@export_range(0.0, 1.0, 0.05) var lilypad_attack_pad_y_min: float = 0.2 # the pad appears at a random height between these two (fractions of the screen)
@export_range(0.0, 1.0, 0.05) var lilypad_attack_pad_y_max: float = 0.8
@export_range(0.0, 1.0, 0.05) var lilypad_pushback_x: float = 0.2 # where the heart is pushed to (fraction of the screen width); also used by the deflected shots' push-back
@export var lilypad_pushback_time: float = 0.5

@export_subgroup("3. Heart: Lilypad Speed-up")
# Each consecutive jump raises get_chain_speed_multiplier(); it resets once the heart stops jumping.
# Nothing uses it yet: future attacks should multiply their speed by it.
# Jump speed: the first jump is slow (it does NOT keep the dash's speed), every consecutive jump is faster.
# The landing spot never changes (exactly on the next pad), so a faster jump just lasts less time: the
# heart rises and falls faster instead of overshooting.
@export_range(0.05, 1.0, 0.05) var lilypad_first_jump_speed: float = 0.4 # first jump, as a fraction of lilypad_hop_speed
@export var lilypad_speeds_up := false   ## hopping pad to pad speeds things up (jumps, walking, the stripes, attacks). Off: always the first jump's speed
@export var lilypad_jump_speed_gain: float = 0.3 # added to that fraction for every consecutive jump
@export var lilypad_jump_speed_max: float = 2.0 # cap, as a fraction of lilypad_hop_speed
# Free (up/down/left/right) movement also speeds up with every consecutive jump.
@export var lilypad_strafe_gain: float = 0.2 # walk speed +20% per consecutive jump
@export var lilypad_strafe_max: float = 2.0 # cap, as a multiple of heart_speed
# Steering up/down while in the air, at the heart's normal strafe speed (the chain bonus included).
@export var lilypad_air_strafe: bool = true
# The jump is never shorter than the time the heart needs to strafe (at its real strafe speed) up or down
# to the next pad, plus this much for reaction time, so a pad can always be reached.
@export var lilypad_reaction_time: float = 0.25
@export var lilypad_chain_speed_step: float = 0.15 # added per consecutive jump
@export var lilypad_chain_speed_max: float = 2.0
@export var lilypad_chain_grace: float = 0.8 # seconds standing still before the chain resets


# =====================================================================
@export_subgroup("3. Heart: Bomb Flowers")
# Attack 2, right after the lilypads: a flower appears at the far right, a projectile hits it and it bursts into
# spinning bullets. This repeats; each flower appears sooner and bursts sooner than the one before.
@export var bomb_enabled: bool = true
@export var bomb_flower_texture: Texture2D # the flower
@export var bomb_flower_scale: Vector2 = Vector2.ONE
@export var bomb_projectile_texture: Texture2D # what is shot at the flower (it points to the right in the image)
@export var bomb_projectile_scale: Vector2 = Vector2.ONE
@export var bomb_bullet_texture: Texture2D # each bullet of the burst
@export var bomb_bullet_scale: Vector2 = Vector2.ONE
@export_range(0.0, 1.0, 0.05) var bomb_blue_chance: float = 0.25 # chance for EACH bullet of a burst to be blue (a dash breaks blue ones)
@export var bomb_bullet_blue_texture: Texture2D # blue bullets use this (empty = the normal bullet texture, tinted blue)
@export var bomb_blue_color: Color = Color(0.3, 0.7, 1.0)
@export var bomb_bullet_hit_size: Vector2 = Vector2(28.0, 28.0) # the part of a bullet that hurts (px)
@export var bomb_reticle_texture: Texture2D # drawn on top of each flower while it waits to be shot
@export var bomb_reticle_scale: Vector2 = Vector2.ONE
@export var bomb_reticle_close_in: float = 1.8 # the reticle starts this many times bigger and shrinks onto the flower (1 = no shrinking)
@export var bomb_reticle_spin: float = 0.0 # radians per second (0 = it doesn't turn)
@export var bomb_tick_sound: AudioStream # a very short sound, repeated faster and faster until the flower is shot
@export var bomb_tick_start_interval: float = 0.4 # seconds between ticks when the flower appears...
@export var bomb_tick_end_interval: float = 0.06 # ...and right before the shot
@export var bomb_tick_start_pitch: float = 1.0 # pitch of the first tick (1 = the sound as it is)...
@export var bomb_tick_end_pitch: float = 2.0 # ...rising to this one right before the shot (2 = an octave higher)
@export var bomb_launch_sound: AudioStream # the noise when the projectile is sent
@export var bomb_explode_sound: AudioStream
@export var bullet_sfx_db := -9.0   ## the heart section's bullets (bomb ticks, launches, bursts, deflects): quieter (was 0)
@export var bomb_explode_volume_db: float = -8.0 # 0 = as loud as the file; -8 dB is about 60% quieter (several burst at once, so keep it low)
@export var bomb_start_delay: float = 1.0 # pause after the lilypads before the first flower
@export var bomb_flower_count: int = 4
@export var bomb_flower_margin: float = 120.0 # distance from the right edge of the screen
@export_range(0.0, 1.0, 0.05) var bomb_y_min: float = 0.15 # flowers appear at a random height between these (fractions of the screen)
@export_range(0.0, 1.0, 0.05) var bomb_y_max: float = 0.85
@export var bomb_min_y_gap: float = 140.0 # a flower is never closer in height than this to the one before it
@export var bomb_first_interval: float = 2.6 # seconds from the first flower to the second
@export_range(0.3, 1.0, 0.01) var bomb_interval_factor: float = 0.75 # every interval is this fraction of the one before (faster and faster)
@export var bomb_min_interval: float = 0.25
@export var bomb_fuse: float = 1.5 # seconds from a flower appearing to the projectile being sent
@export_range(0.3, 1.0, 0.01) var bomb_fuse_factor: float = 0.92 # every fuse is this fraction of the one before
@export var bomb_min_fuse: float = 0.4
@export var bomb_projectile_speed: float = 1100.0
@export var bomb_projectile_speed_gain: float = 1.15 # the projectile gets this much faster for every flower
@export var bomb_projectile_from: Vector2 = Vector2.UP # side of the screen it is shot from (UP = from above)
@export var bomb_bullet_count: int = 8
@export var bomb_bullet_speed: float = 340.0
@export var bomb_bullet_speed_gain: float = 1.04 # the bullets get this much faster for every flower
@export var bomb_bullet_spin: float = 8.0 # radians per second

@export_subgroup("3. Heart: Word Walls")
# Attack 3, after the last bomb flower has exploded: lanes of words, stacked end to end with small gaps between
# them, move left across the screen. The words in a lane scroll VERTICALLY (round and round), in pulses: they
# slide, pause, slide... Neighbouring lanes scroll in opposite directions (one up, the next down).
# Some words are blue: a dash breaks them (and gives a ring).
@export var word_attack_enabled: bool = true
@export var word_list: Array[String] = ["IMAGE", "DREAM", "QUANTITY", "KNIFE", "DOOR"] # the words that appear
@export var word_wall_count: int = 3 # how many columns go by before the attack is over
@export var word_blue_chance: float = 0.2 # chance for each word to be blue
@export var word_start_delay: float = 1.0 # pause after the last flower, before the first column
@export var word_wall_speed: float = 240.0 # px/s the columns move left
@export var word_wall_spacing: float = 420.0 # px from one column to the next
@export var word_wall_gap: float = 80.0 # empty space between two words of a column (px); the heart has to fit through it
@export var word_rotation_degrees: float = 90.0 # 90 = the words read downwards, along the lane (as in the reference image); 0 = normal horizontal text
@export var word_scroll_speed: float = 220.0 # average px/s the words scroll up or down
@export var word_scroll_move_time: float = 0.9 # seconds it scrolls...
@export var word_scroll_pause_time: float = 0.5 # ...then pauses (0 = one smooth continuous flow)
@export var word_scroll_reverses: bool = false # true: after every pause a lane goes the other way (up, then down, then up...)
@export var word_font: Font # empty = the default font
@export var word_font_size: int = 48
@export var word_color: Color = Color.WHITE
@export var word_blue_color: Color = Color(0.3, 0.7, 1.0)

@export_subgroup("3. Heart: Ricochet Shots")
# Attack 4, after the word walls: blue projectiles come in from the far RIGHT of the screen and fly in a straight
# line to the far LEFT. No bouncing and no homing. Every shot is faster than the one before.
#   - the shot hits the heart (the heart is hurt) -> it carries on and flies off the screen to the LEFT
#   - the heart dashes into it -> it is deflected and flies off the screen to the RIGHT (the heart is pushed back,
#     like the first lilypad landing)
# A dash does NOT break them. The attack is over once every shot has left the screen.
# (The "ricochet" names are kept so the values already set in the Inspector and the scene survive.)
@export var ricochet_enabled: bool = true
@export var ricochet_texture: Texture2D # the projectile (it points to the right in the image; it is turned to face left while it flies)
@export var ricochet_scale: Vector2 = Vector2.ONE
@export var ricochet_hit_size: Vector2 = Vector2(32.0, 32.0) # the part of the projectile that hurts / gets dashed (px)
@export var ricochet_color: Color = Color(0.3, 0.7, 1.0) # placeholder colour (used when there is no texture)
@export var ricochet_deflect_sound: AudioStream # played when the heart dashes into a shot
@export_range(0.0, 1.0, 0.05) var ricochet_spawn_y_min: float = 0.2 # height at which a shot comes in from the right (fractions of the screen height)
@export_range(0.0, 1.0, 0.05) var ricochet_spawn_y_max: float = 0.8
@export var ricochet_start_delay: float = 1.0 # pause after the word walls, before the first shot
@export var ricochet_count: int = 8
@export var ricochet_first_interval: float = 1.6 # seconds from the first shot to the second
@export_range(0.3, 1.0, 0.01) var ricochet_interval_factor: float = 0.88 # every interval is this fraction of the one before
@export var ricochet_min_interval: float = 0.4
@export var ricochet_start_speed: float = 380.0 # px/s of the first shot
@export var ricochet_speed_gain: float = 1.12 # every shot is this much faster than the last
@export var ricochet_max_speed: float = 1400.0
@export var ricochet_flyoff_direction: Vector2 = Vector2.RIGHT # where a shot flies off to when the heart's dash deflects it
@export var ricochet_flyoff_speed: float = 1600.0
@export var ricochet_hit_flyoff_direction: Vector2 = Vector2.LEFT # where a shot flies off to after it hits the heart
@export var ricochet_hit_flyoff_speed: float = 1600.0

@export_subgroup("3. Heart: Rising Bullets")
# Attack 5, after every shot of attack 4 is gone: rows of bullets start below the screen and rise. The bullets of a
# row sit side by side with gaps, and scroll HORIZONTALLY (round and round) in pulses, like the words do, only
# turned a quarter: they slide, pause, slide... Neighbouring rows scroll in opposite directions (one left, the next
# right). Some bullets are blue: a dash breaks them (shared reward from General > Rewards).
@export var rise_enabled: bool = true
@export var rise_bullet_texture: Texture2D # the bullet
@export var rise_bullet_scale: Vector2 = Vector2.ONE
@export var rise_bullet_blue_texture: Texture2D # blue bullets use this (empty = the normal texture, tinted blue)
@export_range(0.0, 1.0, 0.05) var rise_blue_chance: float = 0.2 # chance for each bullet to be blue
@export var rise_blue_color: Color = Color(0.3, 0.7, 1.0)
@export var rise_bullet_hit_size: Vector2 = Vector2(28.0, 28.0) # the part of a bullet that hurts (px); x is also the bullet's slot width
@export var rise_row_count: int = 3 # how many rows go by before the attack is over
@export var rise_start_delay: float = 1.0 # pause after the last shot of attack 4, before the first row
@export var rise_speed: float = 240.0 # px/s the rows rise
@export var rise_row_spacing: float = 380.0 # px from one row to the next
@export var rise_bullet_gap: float = 90.0 # empty space between two bullets of a row (px); the heart has to fit through it
@export var rise_scroll_speed: float = 220.0 # average px/s the bullets scroll left or right
@export var rise_scroll_move_time: float = 0.9 # seconds it scrolls...
@export var rise_scroll_pause_time: float = 0.5 # ...then pauses (0 = one smooth continuous flow)
@export var rise_scroll_reverses: bool = false # true: after every pause a row goes the other way

@export_subgroup("4. Finale: Voice & Lunge")
# After the last attack: Flowery waits OFF SCREEN to the right and says his line, then lunges at the heart straight
# from off screen. The heart is frozen (and can't be hurt) from the moment he lunges. Everything here is drawn on
# the heart's layer, above the black.
@export var finale_enabled: bool = true
@export var finale_boss_texture: Texture2D # his look in the whole finale (empty = a copy of his normal sprite)
@export var finale_boss_scale: Vector2 = Vector2.ONE # only used with finale_boss_texture
# false: the art is used as drawn. true: mirrored. He comes in from the right, so he should face LEFT. If he faces the
# wrong way, flip this. It applies to the whole finale (waiting, lunge, clash, being shot off).
@export var finale_boss_flip: bool = false
@export var finale_voice: AudioStream # his line before the lunge
@export var finale_voice_pause: float = 0.6 # how long he waits when there is no voice line
@export var finale_offscreen_margin: float = 100.0 # extra px past the right edge where he waits, so none of him shows
@export var finale_lunge_time: float = 0.3 # the lunge from off screen to the heart: short = quick
@export var finale_clash_gap: float = 90.0 # px between the heart and him when they clash
@export var finale_clash_sound: AudioStream # played on impact
@export var finale_music_fade: float = 0.8 # seconds the song and lyrics fade out for, starting at the impact

@export_subgroup("4. Finale: Clash")
# The heart is swapped for the character's spindash animation. It is taken from an AnimatedSprite2D inside the
# current player that has an animation called finale_spindash_anim; or set finale_spindash_frames to use your own.
@export var finale_spindash_frames: SpriteFrames # optional override (empty = look it up on the player)
@export var finale_spindash_anim: StringName = &"spindash"
@export var finale_spindash_scale: Vector2 = Vector2.ONE
@export var finale_shake_amount: float = 4.0 # px each way the two shake while they clash (multiplied by the zoom)
@export var finale_shake_interval: float = 0.03 # seconds between one shake step and the next
# Clash zoom: the two are scaled up around their midpoint and moved into the top part of the screen,
# so the timing meter and the prompt get the bottom part to themselves. When the press is made the zoom goes back
# to normal while he is knocked away (see "4. Finale: Push").
@export var finale_zoom_enabled: bool = true
@export var finale_zoom: float = 2.0 # how much bigger the two get (1 = no zoom)
@export_range(0.0, 1.0, 0.05) var finale_zoom_focus_y: float = 0.3 # screen height where the pair is centred (0.3 = middle of the top 60%)
@export var finale_zoom_in_time: float = 0.35
@export var finale_zoom_out_time: float = 0.25 # the zoom going back to normal after the press
@export_range(0.0, 1.0, 0.05) var finale_meter_screen_y: float = 0.78 # meter height when zoomed (bottom 40% starts at 0.6)
# The timing meter below them: a texture, and a white marker of the same height that scrolls from the left edge
# to the centre (reaches it after finale_marker_time) and carries on to the right edge if Z is never pressed.
@export var finale_meter_texture: Texture2D # empty = a plain dark bar with a red centre line
@export var finale_meter_scale: Vector2 = Vector2.ONE
@export var finale_meter_size: Vector2 = Vector2(520.0, 48.0) # placeholder bar size (no texture)
@export var finale_meter_offset_y: float = 140.0 # px below the clash (only used when the zoom is off)
@export var finale_marker_width: float = 14.0
@export var finale_marker_time: float = 1.6 # seconds for the marker to reach the centre
@export var finale_meter_fade: float = 0.3 # fade in, before the marker starts
@export var finale_prompt_text: String = "Press Z" # under the meter (font, size and colour: Heart > Hint)
@export var finale_press_sound: AudioStream
@export var finale_result_hold: float = 0.6 # how long the stopped marker stays before the meter goes away
# Rings = lerp(min, max, closeness ^ curve). Closeness is 1 at the centre and 0 at either edge (or no press).
@export var finale_rings_min: int = 0
@export var finale_rings_max: int = 20
@export var finale_closeness_curve: float = 2.0 # 1 = linear, higher = only a press very near the centre pays well

@export_subgroup("4. Finale: Hit & Push")
# The press (or the marker running out): the character dashes straight onto him (drawn on top of him, with their
# boost effect in their own colour) and he is shot off. He is thrown to finale_stop_pos (fast at first, slowing down)
# while the zoom goes back to normal and the "camera" follows him: the character stays where the hit was, so it is
# left behind off the left edge while speed lines rush past. The fight stops there.
@export var finale_hit_time: float = 0.12 # the character's dash onto him: short = quick
@export var finale_hit_boost: bool = true # the player's "Boost" effect, tinted with their music_color, while they dash
@export var finale_hit_sound: AudioStream # played when the character hits him
@export var finale_push_texture: Texture2D # his look while he is shot off (empty = he keeps his clash look). Same facing as the clash art.
@export var finale_push_scale: Vector2 = Vector2.ONE
@export var finale_drift_time: float = 5.0 # seconds he drifts for before he stops at finale_stop_pos (the centre by default)
@export var finale_stop_pos: Vector2 = Vector2(0.5, 0.5) # where he ends up (fractions of the screen width and height)
@export var finale_left_behind_time: float = 1.6 # how long the character takes to fall off the left edge
@export var finale_speed_lines: bool = true
@export var finale_line_color: Color = Color(1.0, 1.0, 1.0, 0.5)

@export_subgroup("4. Finale: Video & White Fade")
# The video is added to the scene when the knockback starts: it is loaded and PAUSED on its first frame, parked off
# the right edge of the screen (no separate picture needed). During the LAST finale_video_slide_time seconds of his
# drift (the one where he slows down) that first frame slides in from the right, slowing down together with him, and
# the speed lines fade out over the same time. It lands exactly when he stops in the centre, covering the whole
# background (he stays in front of it). Then the video starts playing, and the screen fades to white during the
# LAST finale_white_fade_time seconds of the video (needs finale_video_length, see below).
# Godot only plays Ogg Theora video (.ogv), not .mp4: convert it first and drop the .ogv here.
@export var finale_video: VideoStream # the animation (a .ogv file); empty = no video, it goes straight to the white fade
@export var finale_video_length: float = 0.0 # length of the video in seconds. TYPE IT IN: Godot can't read it from .ogv files. Needed to start the white fade in the last moments of the video (0 = the fade starts only after the video has ended)
@export var finale_video_slide_time: float = 2.0 # the first frame slides in during the last this-many seconds of finale_drift_time (not longer than the drift itself)
@export var finale_video_start_delay: float = 0.0 # pause between the video covering the screen and it starting to play
@export var finale_video_volume_db: float = 0.0
@export var finale_white_fade_time: float = 0.25 # the fade to white takes this long and ends together with the video (the last 0.25 s)

@export_subgroup("5. After the Finale")
# true: the fight ENDS when the finale is over (like a normal defeat: tricks, "defeated" and "end" are emitted, he is
# removed). Use this while Phase 2 isn't finished, so Flowery can sit in the normal boss pool.
# false: phase1_finished is emitted instead and the level generator loads phase 2.
@export var finale_ends_fight: bool = true
@export var finale_end_fade: float = 0.6 # seconds the white takes to fade away (revealing the level) before the fight ends

@export_group("Phase 2")
# =====================================================================
# No attacks yet. When Phase 2 gets its own attacks, put each one in a subgroup here
# (@export_subgroup("Attack: ...")) and add it to the second list in attack_pools.


# =====================================================================
@export_group("Debug")
# =====================================================================
# Bug testing: anything other than "None" makes him use only that attack, in any phase.
@export_enum("None", "attack_Jarona", "attack_Jarona2", "attack_Jarona3") var debug_force_attack: String = "None"
# Testing shortcut: jump the "intro" animation straight to its last frame instead of playing it.
@export var skip_intro: bool = false
@export var debug_hurt_with_h: bool = false # testing: press H to hurt the heart
@export var debug_spawn_test_hazards: bool = false # testing: blue and red blocks fly in from the right
@export var debug_extra_lilypads: int = 0 # testing: this many extra lilypads in a row after the first one

# Everything below is not exported.
@export_group("")


# ---------------- STATE ----------------
var state: State = State.INACTIVE
var health: int
var phase: int = 0
var hits_while_idle: int = 0
var active_player: CharacterBody2D

var _attack_token: int = 0
var _active_tween: Tween
var _lunging: bool = false
var _lunge_hit_player: bool = false
var _deflected: bool = false
var _lunge_dir: Vector2 = Vector2.ZERO
var _lunge_speed: float = 0.0
var _lunge_time_left: float = 0.0
var _last_voice_line: AudioStream
var _last_attack: StringName = &""
var _fight_requested: bool = false
var _home_position: Vector2
var _phase1_done: bool = false # phase1_finished has been emitted (it only ever is once)

# Online
var _sync: Node = null # boss_sync, only set in online games
var _rng := RandomNumberGenerator.new() # attack randomness, seeded by the host online
var _target_id: int = 0 # the player he is going after (chosen by the host)
var _lunge_id: int = 0
var _net_anim: StringName = &""
var _net_anim_count: int = 0
var _net_seen_anim: int = -1
var _net_pos: Vector2 = Vector2.ZERO
var _net_has_pos: bool = false
var _net_lunge_attack: bool = false # (client) copying one of the host's lunge attacks
var _net_saw_attack: bool = false
var _out: bool = false # we died: no heart, just watching
var _done_here: bool = false # our heart attacks are over
var _done_players: Dictionary = {}
var _send_left: float = 0.0
var _ghost_send_left: float = 0.0
var _ghosts: Dictionary = {} # player id -> {"node", "pos", "age"}
var _finale_begun: bool = false
var _performer: int = 0
var _performer_pos: Vector2 = Vector2.ZERO # fraction of the screen
var _finale_sends: int = 0
var _press: float = -1.0
# Shared attacks (everything after the lilypads)
var _srng := RandomNumberGenerator.new()
var _shared: bool = false
var _shared_seed: int = 0
var _running_stage: int = -1
var _catch_up_tween: Tween
var _lunge_ramp := 0.0       # 0..1: how up to speed a lunge is
var _float_t := 0.0          # his float: he never hangs dead still
var _float_base := Vector2.INF
const FloweryRun := preload("res://Scenes/Boss/flowery/flowery_run.gd")
var _my_ready: int = -1 # the stage we are waiting to start
var _ready_players: Dictionary = {}
var _go_stage: int = -1
var _go_seed: int = 0
var _stage_send_left: float = 0.0
var _world_send_left: float = 0.0
var _mirror_pads: Array = []
var _mirror_cacti: Array = []
var _mirror_age: float = 0.0

# Halfway transition
var _transition_started: bool = false
var _voices_done: bool = false
var _wipe_done: bool = false
var _wipe_layer: CanvasLayer
var _heart_layer: CanvasLayer
var _heart: Node2D
var _heart_active: bool = false
var _heart_color_mat: ShaderMaterial
var _bomb_flowers_alive: int = 0
var _heart_iframes: float = 0.0
var _charge: float = 0.0 # 0..1
var _charging: bool = false
var _dashing: bool = false
var _dash_strong: bool = false
var _dash_speed: float = 0.0
var _dash_time: float = 0.0
var _dash_cooldown: float = 0.0
var _dash_cooldown_len: float = 0.0
var _squash: Vector2 = Vector2.ONE
var _afterimage_timer: float = 0.0
var _test_hazard_timer: float = 0.0
var _charge_sfx: AudioStreamPlayer
var _dash_hint: Label
var _dash_hint_done: bool = false
var _pinned: Dictionary = {} # player node -> the screen position it is held at
var _muted_audio: Dictionary = {} # audio player node (inside a player) -> its normal volume
var _hurt_audio_token: int = 0

# Lilypads
var _lilypads: Array = []
var _heart_locked: bool = false
var _hopping: bool = false
var _hop_t: float = 0.0
var _hop_dur: float = 0.4
var _hop_from: Vector2 = Vector2.ZERO
var _hop_target: Vector2 = Vector2.ZERO
var _hop_scale: float = 1.0
var _hop_lift: float = 0.0
var _hop_disp: float = 0.0 # how far the jump has carried the heart forward so far (the world is shifted by this)
var _hop_air_speed: float = 0.0
var _attack_pad_spacing: float = 0.0 # distance between consecutive pads of the attack (keeps them in "next pad" range)
var _last_pad_y: float = -1.0
var _hop_steer: float = 0.0 # how far the player has steered the landing spot up/down during this jump
var _heart_forced: bool = false # controls off while the heart is being pushed back
var _lily_attack_started: bool = false
var _trail_timer: float = 0.0
var _trail_paused: bool = false
var _trail_hue: float = 0.0
var _hop_shadow: Polygon2D
var lilypad_chain: int = 0
var _chain_idle: float = 0.0
var _lyrics_layer: CanvasLayer
var _lyrics_old_parent: Node
var _lyrics_old_index: int = 0
var _lyrics_old_position: Vector2 = Vector2.ZERO

# Finale
var _finale_started: bool = false # the heart can't be hurt from here on
var _clash_shaking: bool = false
var _shake_nodes: Array = []
var _shake_bases: Array = []
var _shake_timer: float = 0.0
var _shake_zoom: float = 1.0 # current clash zoom (the shake is scaled by it)
var _zoom_saved: Array = [] # one entry per zoomed node: [node, position before the zoom, scale before the zoom]
var _speed_lines_on: bool = false
var _lines_timer: float = 0.0
var _lines_strength: float = 1.0 # 1 = full speed lines, 0 = none (faded out while the video slides in)
var _finale_video: VideoStreamPlayer # the finale video: paused on its first frame, off screen, until it slides in
var _finale_video_ready: bool = false # true once the first frame has been decoded and the video is paused
var _finale_white: ColorRect # the white that fades in at the very end of the finale (faded back out when the fight ends)

# One list per phase. Phase 2 has no attacks yet: add them to the second list when they exist.
var attack_pools: Array = [
	[&"attack_Jarona", &"attack_Jarona2", &"attack_Jarona3"],
	[],
]

# ---------------- NODES (names match the scene tree) ----------------
@onready var sprite: Sprite2D = $Sprite2D
@onready var anim: AnimationPlayer = $Sprite2D/AnimationPlayer
@onready var hit_box: Area2D = $Sprite2D/HitBox
@onready var attack_box: Area2D = $Sprite2D/AttackBox
@onready var timer: Timer = $Timer
@onready var voice_player: AudioStreamPlayer = $AudioStreamPlayer
@onready var hit_sfx: Array[AudioStreamPlayer] = [$hitsfx, $hitsfx2]
@onready var idle_point: Marker2D = get_node_or_null("IdlePoint")


# One rectangle of the screen wipe: black fill + coloured outline, centred on its own origin.
# Growing "half_size" redraws it.
class TransitionRect extends Node2D:
	var half_size: Vector2 = Vector2.ZERO:
		set(value):
			half_size = value
			queue_redraw()
	var line_width: float = 18.0
	var line_color: Color = Color.WHITE

	func _draw() -> void:
		var r := Rect2(-half_size, half_size * 2.0)
		draw_rect(r, Color.BLACK, true)
		draw_rect(r, line_color, false, line_width)


# The vertical stripes that scroll left across the black screen. They move at "base_speed" times a multiplier that
# is asked from "speed_multiplier" every frame (the boss answers with the lilypad chain) and eased towards, so the
# speed-up and slow-down are smooth. "shift()" lets the lilypad jumps push them along with the rest of the world.
class HeartStripes extends Node2D:
	var stripe_width: float = 14.0
	var spacing: float = 210.0
	var color: Color = Color(0.3, 0.3, 0.3, 1.0)
	var base_speed: float = 160.0
	var screen_size: Vector2 = Vector2(1152.0, 648.0)
	var speed_multiplier: Callable # returns the current speed multiplier (1.0 = normal)
	var smoothing: float = 6.0
	var offset: float = 0.0 # where the first stripe sits (always between 0 and spacing)
	var _mult: float = 1.0

	func _ready() -> void:
		add_to_group("heart_stripes")

	func _process(delta: float) -> void:
		var target := 1.0
		if speed_multiplier.is_valid():
			target = speed_multiplier.call()
		_mult = lerpf(_mult, target, 1.0 - exp(-maxf(smoothing, 0.01) * delta))
		offset = fposmod(offset - base_speed * _mult * delta, spacing)
		queue_redraw()

	# Pushes the stripes sideways (dx < 0 = left), like the rest of the world during a jump
	func shift(dx: float) -> void:
		offset = fposmod(offset + dx, spacing)

	func _draw() -> void:
		var x := offset - spacing
		while x < screen_size.x + spacing:
			draw_rect(Rect2(x - stripe_width * 0.5, 0.0, stripe_width, screen_size.y), color, true)
			x += spacing


# An attack for the heart, in screen coordinates. Blue ones are broken by a dash, the rest always hurt.
# Any node can be a heart attack: add it to the group "heart_hazard", give it
#   get_hazard_rect() -> Rect2   (screen coordinates)
# and, optionally, a "blue" property and an on_heart_dash_break() method (it should remove itself;
# without that method the node is simply freed).
# A blue hazard with a "deflects" property set to true is not broken by a dash: the dash pushes the heart back
# and calls the hazard's fly_off(speed) instead (see HeartRicochet).
class HeartHazard extends Node2D:
	var size: Vector2 = Vector2(40.0, 40.0)
	var blue: bool = false
	var velocity: Vector2 = Vector2(-300.0, 0.0)
	var texture: Texture2D # optional art (stretched to the size, or tiled)
	var tile: bool = false

	func _ready() -> void:
		add_to_group("heart_hazard")

	func _process(delta: float) -> void:
		position += velocity * delta
		if position.x < -size.x:
			queue_free()

	func get_hazard_rect() -> Rect2:
		return Rect2(global_position - size * 0.5, size)

	func _draw() -> void:
		if texture:
			draw_texture_rect(texture, Rect2(-size * 0.5, size), tile)
			return
		var col := Color(0.3, 0.7, 1.0) if blue else Color(1.0, 0.3, 0.4)
		draw_rect(Rect2(-size * 0.5, size), col, true)


# A picture (or a plain circle when there is no texture) for the bomb flowers and their projectile.
class HeartArt extends Node2D:
	var texture: Texture2D
	var fallback_radius: float = 40.0
	var fallback_color: Color = Color.WHITE
	var ring: bool = false # placeholder drawn as a reticle (ring + cross) instead of a filled circle

	func _draw() -> void:
		if texture:
			draw_texture(texture, -texture.get_size() * 0.5)
		elif ring:
			draw_arc(Vector2.ZERO, fallback_radius, 0.0, TAU, 32, fallback_color, 3.0)
			for k in 4:
				var d := Vector2.from_angle(k * PI * 0.5)
				draw_line(d * fallback_radius * 0.6, d * fallback_radius * 1.3, fallback_color, 3.0)
		else:
			draw_circle(Vector2.ZERO, fallback_radius, fallback_color)


# A bullet that hurts the heart (it is in the group "heart_hazard"). It spins while it flies.
class HeartBullet extends Node2D:
	var velocity: Vector2 = Vector2.ZERO
	var spin: float = 0.0 # radians per second
	var hit_size: Vector2 = Vector2(28.0, 28.0)
	var texture: Texture2D
	var blue: bool = false # blue: a dash breaks it instead of it hurting the heart
	var blue_color: Color = Color(0.3, 0.7, 1.0)
	var bounds: Rect2 = Rect2() # it is removed once it leaves this area

	func _ready() -> void:
		add_to_group("heart_hazard")

	func _process(delta: float) -> void:
		position += velocity * delta
		rotation += spin * delta
		if not bounds.has_point(position):
			queue_free()

	func get_hazard_rect() -> Rect2:
		return Rect2(global_position - hit_size * 0.5, hit_size)

	func _draw() -> void:
		if texture:
			draw_texture(texture, -texture.get_size() * 0.5)
		else:
			draw_circle(Vector2.ZERO, hit_size.x * 0.5, blue_color if blue else Color(1.0, 0.3, 0.4))
			draw_line(Vector2.ZERO, Vector2(hit_size.x * 0.5, 0.0), Color.WHITE, 2.0) # shows the spin


# A blue projectile that flies in a straight line (no bouncing, no homing). A dash does not break it: the hazard
# check calls fly_off() on it and pushes the heart back (it leaves to the right). If it hits the heart instead,
# the check calls fly_off() too and it carries on to the left. Once fly_off() has been called it stops being a hazard.
# (The class keeps the name HeartRicochet, and its group "heart_ricochet", so the rest of the script is unchanged.)
class HeartRicochet extends Node2D:
	var texture: Texture2D # points to the right
	var hit_size: Vector2 = Vector2(32.0, 32.0)
	var blue: bool = true
	var deflects: bool = true # a dash deflects it instead of breaking it
	var color: Color = Color(0.3, 0.7, 1.0) # placeholder colour
	var velocity: Vector2 = Vector2.ZERO
	var flying_off: bool = false
	var bounds: Rect2 = Rect2() # it is removed once it leaves this area

	func _ready() -> void:
		add_to_group("heart_hazard")
		add_to_group("heart_ricochet")
		rotation = velocity.angle() # it never turns again, so this is only needed once

	func _process(delta: float) -> void:
		position += velocity * delta
		if not bounds.has_point(position):
			queue_free()

	# Sent flying (hit the heart, or deflected by a dash): it stops being a hazard and flies off.
	func fly_off(direction: Vector2, fly_speed: float) -> void:
		flying_off = true
		deflects = false
		remove_from_group("heart_hazard")
		var d := direction.normalized()
		if d == Vector2.ZERO:
			d = Vector2.LEFT
		velocity = d * fly_speed
		rotation = velocity.angle()

	func get_hazard_rect() -> Rect2:
		return Rect2(global_position - hit_size * 0.5, hit_size)

	func _draw() -> void:
		if texture:
			draw_texture(texture, -texture.get_size() * 0.5)
		else:
			draw_circle(Vector2.ZERO, hit_size.x * 0.5, color)
			draw_line(Vector2.ZERO, Vector2(hit_size.x * 0.5, 0.0), Color.WHITE, 2.0) # shows where it points


# One word of a word wall: a hazard whose hitbox is the size of the text. Blue ones are broken by a dash.
class HeartWord extends Node2D:
	var text: String = ""
	var font: Font
	var font_size: int = 48
	var color: Color = Color.WHITE
	var blue: bool = false
	var size: Vector2 = Vector2(100.0, 50.0)

	func _ready() -> void:
		add_to_group("heart_hazard")

	func get_hazard_rect() -> Rect2:
		return Rect2(global_position - size * 0.5, size)

	func _draw() -> void:
		var f: Font = font if font else ThemeDB.fallback_font
		var ts := f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
		var pos := Vector2(-ts.x * 0.5, -ts.y * 0.5 + f.get_ascent(font_size))
		f.draw_string_outline(get_canvas_item(), pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, 6, Color.BLACK)
		f.draw_string(get_canvas_item(), pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)


# A lane of words stacked end to end. It moves left; its words scroll vertically (wrapping round) in pulses.
class HeartWordWall extends Node2D:
	var words: Array = []
	var offsets: Array = [] # where each word's centre sits along the lane (from the start of the loop)
	var speed: float = 240.0
	var span: float = 1000.0 # total length of the loop: where the words wrap round
	var top: float = 0.0 # y where the loop starts (off screen)
	var scroll: float = 0.0
	var scroll_speed: float = 220.0
	var move_time: float = 0.9
	var pause_time: float = 0.5
	var reverses: bool = false
	var dir: float = 1.0 # +1 = down, -1 = up
	var free_x: float = -200.0 # removed once its words are left of this
	var _t: float = 0.0

	func get_x() -> float:
		for w in words:
			if is_instance_valid(w):
				return w.global_position.x
		return position.x

	func _process(delta: float) -> void:
		position.x -= speed * delta

		# Scroll for move_time (smooth start and stop), pause, repeat
		_t += delta
		if _t >= move_time + pause_time:
			_t -= move_time + pause_time
			if reverses:
				dir = -dir
		if _t < move_time:
			# sin shape: its average is 2/PI, so PI/2 makes the average speed equal scroll_speed
			scroll += dir * scroll_speed * (PI * 0.5) * sin(PI * _t / maxf(move_time, 0.01)) * delta

		var alive := 0
		for i in words.size():
			var w = words[i]
			if not is_instance_valid(w):
				continue
			alive += 1
			w.position.y = top + fposmod(offsets[i] + scroll, span)
		if alive == 0 or get_x() < free_x:
			queue_free()


# One bullet of a rising row: a hazard with a hitbox of hit_size. Blue ones are broken by a dash.
class HeartRiseBullet extends Node2D:
	var texture: Texture2D
	var hit_size: Vector2 = Vector2(28.0, 28.0)
	var blue: bool = false
	var blue_color: Color = Color(0.3, 0.7, 1.0)

	func _ready() -> void:
		add_to_group("heart_hazard")

	func get_hazard_rect() -> Rect2:
		return Rect2(global_position - hit_size * 0.5, hit_size)

	func _draw() -> void:
		if texture:
			draw_texture(texture, -texture.get_size() * 0.5)
		else:
			draw_circle(Vector2.ZERO, hit_size.x * 0.5, blue_color if blue else Color(1.0, 0.3, 0.4))


# A row of bullets side by side. It rises; its bullets scroll horizontally (wrapping round) in pulses.
# (The word wall turned a quarter: it moves up instead of left and scrolls sideways instead of up and down.)
class HeartRiseRow extends Node2D:
	var items: Array = []
	var offsets: Array = [] # where each bullet's centre sits along the row (from the start of the loop)
	var speed: float = 240.0 # px/s it rises
	var span: float = 1000.0 # total length of the loop: where the bullets wrap round
	var left: float = 0.0 # x where the loop starts (off screen)
	var scroll: float = 0.0
	var scroll_speed: float = 220.0
	var move_time: float = 0.9
	var pause_time: float = 0.5
	var reverses: bool = false
	var dir: float = 1.0 # +1 = right, -1 = left
	var free_y: float = -200.0 # removed once it is above this
	var _t: float = 0.0

	func _process(delta: float) -> void:
		position.y -= speed * delta

		# Scroll for move_time (smooth start and stop), pause, repeat
		_t += delta
		if _t >= move_time + pause_time:
			_t -= move_time + pause_time
			if reverses:
				dir = -dir
		if _t < move_time:
			# sin shape: its average is 2/PI, so PI/2 makes the average speed equal scroll_speed
			scroll += dir * scroll_speed * (PI * 0.5) * sin(PI * _t / maxf(move_time, 0.01)) * delta

		var alive := 0
		for i in items.size():
			var b = items[i]
			if not is_instance_valid(b):
				continue
			alive += 1
			b.position.x = left + fposmod(offsets[i] + scroll, span)
		if alive == 0 or position.y < free_y:
			queue_free()


# A lilypad, in screen coordinates (centred on its origin). It can drift with "velocity".
class HeartLilypad extends Node2D:
	var size: Vector2 = Vector2(140.0, 60.0)
	var texture: Texture2D
	var velocity: Vector2 = Vector2.ZERO

	func _process(delta: float) -> void:
		position += velocity * delta
		if position.x < -size.x:
			queue_free()

	func get_pad_rect() -> Rect2:
		return Rect2(position - size * 0.5, size)

	func _draw() -> void:
		if texture:
			draw_texture_rect(texture, Rect2(-size * 0.5, size), false)
			return
		var pts := PackedVector2Array()
		for i in 24:
			pts.append(Vector2(cos(TAU * i / 24.0) * size.x * 0.5, sin(TAU * i / 24.0) * size.y * 0.5))
		draw_colored_polygon(pts, Color.WHITE) # tinted by lilypad_color


# ---------------- LIFECYCLE ----------------
func _ready() -> void:
	_rng.randomize()
	_srng.randomize()
	_setup_camera()
	if scale_health_with_level:
		max_health = maxi(roundi(min(75, max(15, Test.level * 2)) * health_share), 8)
	max_health = Test.boss_health(max_health)
	health = max_health
	timer.one_shot = true
	for s in hit_sfx:
		s.bus = sfx_bus
	_trim_sfx_setup.call_deferred()
	# Guarded so it also works when the scene already has these connected in the editor
	if not timer.timeout.is_connected(_on_timer_timeout):
		timer.timeout.connect(_on_timer_timeout)
	if not hit_box.area_entered.is_connected(_on_hit_box_area_entered):
		hit_box.area_entered.connect(_on_hit_box_area_entered)
	if not attack_box.area_entered.is_connected(_on_attack_box_area_entered):
		attack_box.area_entered.connect(_on_attack_box_area_entered)
	if not attack_box.body_entered.is_connected(_on_attack_box_body_entered):
		attack_box.body_entered.connect(_on_attack_box_body_entered)
	attack_box.monitoring = false
	_connect_end_to_level()
	if auto_start:
		begin_fight.call_deferred()


func _exit_tree() -> void:
	# Safety: never leave the game stuck in slow motion, or the players frozen
	Engine.time_scale = 1.0
	FloweryRun.stop(get_tree())
	_unfreeze_players()


# The chunk's level script handles "end" in _on_node_2d_end. Connecting it from code means
# the level still ends if the editor connection was lost when the boss was swapped.
func _connect_end_to_level() -> void:
	var level := get_parent()
	if level == null or not level.has_method("_on_node_2d_end"):
		return
	var handler := Callable(level, "_on_node_2d_end")
	if not end.is_connected(handler):
		end.connect(handler)


# Call this to start the fight. Safe to call more than once: only the first call counts.
func begin_fight() -> void:
	if _fight_requested:
		return
	_fight_requested = true
	_start_fight()


func _start_fight() -> void:
	# Wait until the player exists
	_resync_player()
	while active_player == null:
		await get_tree().process_frame
		_resync_player()

	# Read after the chunk has been placed in the level, not in _ready
	_home_position = sprite.global_position
	sprite.global_position = _home()

	GlobalSignals.disable_boss_ui.emit(false) # show the boss HP bar, like the other bosses
	_emit_health()
	if lyrics:
		lyrics.start()
	if intro_enabled:
		await play_intro(intro_anim, intro_voice)
		if state != State.INTRO:
			return
	_enter_idle()


func _process(delta: float) -> void:
	_resync_player()
	_online_process(delta)
	_update_trail(delta)
	_hold_players()
	_update_clash_shake(delta)
	_update_speed_lines(delta)


# ---------------- ONLINE ----------------
# Every machine runs this script. The host picks the attack, its seed, his health and the middle point.
func net_setup(sync: Node) -> void:
	_sync = sync


func _online() -> bool:
	return _sync != null and _sync.net.online


func _is_client() -> bool:
	return _online() and not _sync.net.is_host


# The player characters this machine is responsible for
func _my_players() -> Array:
	if not _online():
		return BossTargets.everyone(get_tree())
	if _sync.net.spectating:
		return []
	var me = _sync.net._local_player()
	return [me] if me else []


func net_fight_started() -> bool:
	return _fight_requested


func net_in_middle() -> bool:
	return _transition_started


# (Client) the host started an attack
func net_event(m: Dictionary) -> void:
	if m.has("hx"):
		_net_hitboxes(m)
		return
	var attack := StringName(str(m.get("n", "")))
	if _transition_started or state == State.INACTIVE or state == State.INTRO or state == State.DYING:
		return
	if not String(attack).begins_with("attack_") or not has_method(attack):
		return
	# Drop whatever we were still doing and follow the host
	timer.stop()
	if _active_tween and _active_tween.is_valid():
		_active_tween.kill()
	_end_lunge()
	attack_box.set_deferred("monitoring", false)
	_rng.seed = int(m.get("s", 0))
	_last_attack = attack
	_net_lunge_attack = attack == &"attack_Jarona" or attack == &"attack_Jarona2"
	_net_saw_attack = false
	if _net_lunge_attack:
		_begin_attack() # movement, animation and hurt box come from the host
	else:
		call(attack)


# (Client) the host's health
func net_set_health(value: int) -> void:
	if halfway_transition:
		value = maxi(value, _transition_hp()) # locked at 1 hp: a host's number can never defeat phase 1
	health = value
	_emit_health()
	if health <= 0 and state != State.DYING:
		_die()


# (Client) the host reached the middle point
func net_start_middle() -> void:
	if _transition_started or state == State.INACTIVE or state == State.DYING:
		return
	health = _transition_hp()
	_emit_health()
	_start_transition()


func _run_attack(attack: StringName) -> void:
	_last_attack = attack
	if _online():
		var attack_seed := randi()
		_rng.seed = attack_seed
		_sync.send_boss_event(self, {"n": String(attack), "s": attack_seed})
	call(attack)


# ---------------- ONLINE: TARGET AND POSITION ----------------
func _is_down(id: int) -> bool:
	return _sync.net._down.has(id) or _sync.net._exe_caught.has(id)


# A player's character on this screen (ours, or their puppet)
func _player_node(id: int) -> Node2D:
	if id == _sync.net.my_id:
		return _sync.net._local_player()
	var p = _sync.net._puppets.get(id)
	if p and is_instance_valid(p.node):
		return p.node
	return null


# (Host) go after whoever alive is closest right now
func _choose_target() -> void:
	if not _online() or _is_client():
		return
	var best := INF
	for key in _sync.net.peers:
		var id := int(key)
		var node := _player_node(id)
		if _is_down(id) or node == null:
			continue
		var d := sprite.global_position.distance_squared_to(node.global_position)
		if d < best:
			best = d
			_target_id = id


# Where attacks aim (the same player on every screen)
func _aim_node() -> Node2D:
	if _online():
		var node := _player_node(_target_id)
		if node:
			return node
	return active_player


func _aim_node_or_local() -> Node2D:
	var node := _player_node(_target_id)
	return node if node else _sync.net._local_player()


func net_state() -> Dictionary:
	return {"x": sprite.global_position.x, "y": sprite.global_position.y, "an": String(_net_anim),
		"n": _net_anim_count, "l": _lunging, "k": _lunge_id, "at": state == State.ATTACKING, "tg": _target_id}


# (Client) show him exactly where the host has him
func net_apply_state(d: Dictionary) -> void:
	if d.is_empty() or state == State.INACTIVE or state == State.INTRO or state == State.DYING or _transition_started:
		return
	_net_pos = Vector2(float(d.x), float(d.y))
	_net_has_pos = true
	_target_id = int(d.tg)
	if int(d.n) != _net_seen_anim:
		_net_seen_anim = int(d.n)
		if anim.has_animation(StringName(str(d.an))):
			anim.play(StringName(str(d.an)))
	if not _net_lunge_attack:
		return
	if int(d.k) != _lunge_id:
		_lunge_id = int(d.k)
		_lunge_hit_player = false
		_play_voice(jarona_voice_lines)
	attack_box.set_deferred("monitoring", bool(d.l))
	if bool(d.at):
		_net_saw_attack = true
	elif _net_saw_attack:
		_net_lunge_attack = false
		_enter_idle()


# (Client) Jarona 2's hitboxes, from where the host threw them
func _net_hitboxes(m: Dictionary) -> void:
	if _transition_started or state == State.INACTIVE or state == State.DYING:
		return
	sprite.global_position = Vector2(float(m.hx), float(m.hy))
	_lunge_dir = Vector2(float(m.dx), float(m.dy))
	_target_id = int(m.tg)
	_rng.seed = int(m.s)
	_summon_hitboxes()


func _net_lunge_hit() -> void:
	if _is_client():
		_sync.send_boss_message(self, {"k": "hit", "l": _lunge_id})


# ---------------- ONLINE: HEARTS AND ENDING ----------------
func net_message(m: Dictionary) -> void:
	if not _online():
		return
	var from := int(m.get("from", 0))
	match str(m.get("k", "")):
		"hit": # (host) a client was hit by the lunge
			if not _is_client() and int(m.l) == _lunge_id and _lunging:
				_lunge_hit_player = true
				_end_lunge()
		"heart":
			_update_ghost(from, m)
		"done":
			_done_players[from] = true
		"ready":
			_ready_players[from] = int(m.n)
		"go":
			_start_stage(int(m.n), int(m.s))
		"world":
			_update_mirror(from, m)
		"finale":
			_begin_net_finale(int(m.who), Vector2(float(m.x), float(m.y)))
		"press":
			if from == _performer:
				_press = float(m.c)


# Another player's heart: faded, in their colour, can't touch anything
func _update_ghost(id: int, m: Dictionary) -> void:
	if _finale_begun or _heart_layer == null or not is_instance_valid(_heart_layer):
		return
	var pos := Vector2(float(m.x), float(m.y)) * _screen_rect().size
	if not _ghosts.has(id) or not is_instance_valid(_ghosts[id].node):
		var node := _make_heart()
		var tint: Color = _sync.net.TAG_COLORS[clampi(id - 1, 0, _sync.net.TAG_COLORS.size() - 1)]
		tint.a = 0.45
		node.modulate = tint
		node.position = pos
		_heart_layer.add_child(node)
		_ghosts[id] = {"node": node, "pos": pos, "age": 0.0}
	_ghosts[id].pos = pos
	_ghosts[id].age = 0.0


func _clear_ghosts() -> void:
	for id in _ghosts:
		if is_instance_valid(_ghosts[id].node):
			_ghosts[id].node.queue_free()
	_ghosts.clear()


# ---------------- ONLINE: SHARED ATTACKS ----------------
func _living_ids() -> Array:
	var ids: Array = []
	for key in _sync.net.peers:
		if not _is_down(int(key)):
			ids.append(int(key))
	return ids


func _process_stages(delta: float) -> void:
	_stage_send_left -= delta
	var send := _stage_send_left <= 0.0
	if send:
		_stage_send_left = 0.25
	if _my_ready > _running_stage and not _out:
		_ready_players[_sync.net.my_id] = _my_ready
		if send:
			_sync.send_boss_message(self, {"k": "ready", "n": _my_ready})
	if _is_client():
		return
	# (Host) start the next attack once every living player is waiting for it
	var next := _go_stage + 1
	var living := _living_ids()
	if next < 4 and not living.is_empty() and living.all(func(id): return int(_ready_players.get(id, -1)) >= next):
		_go_stage = next
		_go_seed = randi()
		_sync.send_boss_message(self, {"k": "go", "n": _go_stage, "s": _go_seed})
		_start_stage(_go_stage, _go_seed)
	elif send and _go_stage >= 0: # repeated, in case it was lost
		_sync.send_boss_message(self, {"k": "go", "n": _go_stage, "s": _go_seed})


# Everyone, dead or alive, runs the same attack from the same seed
func _start_stage(stage: int, shared_seed: int) -> void:
	if stage <= _running_stage or _finale_begun or _heart == null or not is_instance_valid(_heart):
		return
	_running_stage = stage
	if not _shared:
		_shared = true
		_clear_mirror()
		_clear_lilypads()
	_shared_seed = shared_seed
	_srng.seed = shared_seed
	match stage:
		0: await _bomb_flowers_sequence()
		1: await _run_word_attack()
		2: await _run_ricochet_attack()
		3: await _run_rising_attack()
	if _out or stage != _running_stage or _finale_begun:
		return
	if stage < 3:
		_my_ready = stage + 1
	else:
		_done_here = true


# ---------------- ONLINE: WATCHING THE LILYPADS ----------------
# While dead players exist, the lowest numbered living player sends what is on their screen
func _process_mirror(delta: float) -> void:
	if _shared:
		return
	_mirror_age += delta
	if _out and _mirror_age > 0.6:
		_clear_mirror()
	_world_send_left -= delta
	if _out or _world_send_left > 0.0:
		return
	_world_send_left = 0.05
	var living := _living_ids()
	if living.is_empty() or living.min() != _sync.net.my_id or living.size() == _sync.net.peers.size():
		return
	var size := _screen_rect().size
	var pads: Array = []
	for pad in _lilypads:
		if is_instance_valid(pad):
			pads.append([pad.position.x / size.x, pad.position.y / size.y])
	var cacti: Array = []
	for h in get_tree().get_nodes_in_group("heart_hazard"):
		if h is HeartHazard and is_instance_valid(h):
			cacti.append([h.position.x / size.x, h.position.y / size.y, h.size.x, h.size.y])
	_sync.send_boss_message(self, {"k": "world", "p": pads, "c": cacti})


# (Dead) draw it
func _update_mirror(from: int, m: Dictionary) -> void:
	if not _out or _shared or _heart == null or not is_instance_valid(_heart):
		return
	var living := _living_ids()
	if living.is_empty() or living.min() != from:
		return
	_mirror_age = 0.0
	var size := _screen_rect().size
	_mirror_pads = _mirror_pads.filter(func(n): return is_instance_valid(n))
	_mirror_cacti = _mirror_cacti.filter(func(n): return is_instance_valid(n))
	var pads: Array = m.p
	while _mirror_pads.size() < pads.size():
		var pad := spawn_lilypad(Vector2.ZERO)
		_lilypads.erase(pad) # just a picture
		_mirror_pads.append(pad)
	while _mirror_pads.size() > pads.size():
		_mirror_pads.pop_back().queue_free()
	for i in pads.size():
		_mirror_pads[i].position = Vector2(float(pads[i][0]), float(pads[i][1])) * size
	var cacti: Array = m.c
	while _mirror_cacti.size() < cacti.size():
		var cactus := HeartHazard.new()
		cactus.blue = false
		cactus.velocity = Vector2.ZERO
		cactus.size = Vector2(float(cacti[_mirror_cacti.size()][2]), float(cacti[_mirror_cacti.size()][3]))
		cactus.texture = jarona3HurtTexture
		cactus.tile = jarona3ArtMode == WallArt.TILE
		_heart_layer.add_child(cactus)
		_heart_layer.move_child(cactus, _heart.get_index())
		_mirror_cacti.append(cactus)
	while _mirror_cacti.size() > cacti.size():
		_mirror_cacti.pop_back().queue_free()
	for i in cacti.size():
		_mirror_cacti[i].position = Vector2(float(cacti[i][0]), float(cacti[i][1])) * size


func _clear_mirror() -> void:
	for node in _mirror_pads + _mirror_cacti:
		if is_instance_valid(node):
			node.queue_free()
	_mirror_pads.clear()
	_mirror_cacti.clear()


# True when the heart attacks must stop here
func _attacks_over() -> bool:
	return not is_inside_tree() or _heart == null or not is_instance_valid(_heart) or (_out and not _shared)


func _lily_over() -> bool:
	return _attacks_over() or _shared


# We died: take our heart and our attacks off the screen
func _drop_heart() -> void:
	_out = true
	_finale_started = true # nothing can hurt it now
	_charging = false
	_hopping = false
	_stop_charge_sound()
	_dismiss_dash_hint()
	if _hop_shadow != null and is_instance_valid(_hop_shadow):
		_hop_shadow.visible = false
	if _shared:
		return # the shared attacks stay on screen for us to watch
	# Our own lilypad section goes: we watch another player's instead
	for c in _heart_layer.get_children():
		if c != _heart and c != _dash_hint:
			c.queue_free()
	_lilypads.clear()
	_ghosts.clear()
	_hop_shadow = null


func _online_process(delta: float) -> void:
	if not _online():
		return
	if _is_client() and _net_has_pos and not _transition_started and state != State.DYING:
		sprite.global_position = sprite.global_position.lerp(_net_pos, minf(delta * 20.0, 1.0))
	if _heart == null or not is_instance_valid(_heart) or _finale_begun:
		_resend_finale(delta)
		return

	if _sync.net.spectating and not _out:
		_drop_heart()
	if _out:
		_heart_active = false
		_heart.visible = false

	# Our heart, for the others
	_ghost_send_left -= delta
	if _heart_active and _ghost_send_left <= 0.0:
		_ghost_send_left = 0.05
		var at := _heart.position / _screen_rect().size
		_sync.send_boss_message(self, {"k": "heart", "x": at.x, "y": at.y})

	for id in _ghosts.keys():
		var g: Dictionary = _ghosts[id]
		if not is_instance_valid(g.node):
			_ghosts.erase(id)
			continue
		g.age += delta
		g.node.position = g.node.position.lerp(g.pos, minf(delta * 18.0, 1.0))
		g.node.visible = g.age < 0.5 and not _is_down(id)

	# Say we're done (repeated, in case a message is lost)
	_send_left -= delta
	if _done_here and not _out and _send_left <= 0.0:
		_send_left = 0.5
		_done_players[_sync.net.my_id] = true
		_sync.send_boss_message(self, {"k": "done"})

	_process_stages(delta)
	_process_mirror(delta)

	if not _is_client():
		_check_everyone_done()


# (Host) once every living player is done: pick who performs the ending
func _check_everyone_done() -> void:
	var living: Array = []
	for key in _sync.net.peers:
		var id := int(key)
		if _is_down(id):
			continue
		if not _done_players.has(id):
			return
		living.append(id)
	if living.is_empty():
		return
	var who: int = _sync.net.my_id if living.has(_sync.net.my_id) else living.max()
	var pos := _heart.position / _screen_rect().size
	if who != _sync.net.my_id:
		pos = Vector2(0.3, 0.5)
		if _ghosts.has(who):
			pos = _ghosts[who].pos / _screen_rect().size
	_finale_sends = 20
	_begin_net_finale(who, pos)


func _resend_finale(delta: float) -> void:
	if _is_client() or _finale_sends <= 0:
		return
	_send_left -= delta
	if _send_left <= 0.0:
		_send_left = 0.5
		_finale_sends -= 1
		_sync.send_boss_message(self, {"k": "finale", "who": _performer, "x": _performer_pos.x, "y": _performer_pos.y})


func _begin_net_finale(who: int, pos: Vector2) -> void:
	if _finale_begun or _heart == null or not is_instance_valid(_heart):
		return
	_finale_begun = true
	_performer = who
	_performer_pos = pos
	_clear_ghosts()
	_clear_lilypads()
	# The ending shows the performer's heart, in the same place for everyone
	_heart_active = false
	_finale_started = true
	_hopping = false
	_charging = false
	_stop_charge_sound()
	if _hop_shadow != null and is_instance_valid(_hop_shadow):
		_hop_shadow.visible = false
	_heart.position = pos * _screen_rect().size
	_heart.scale = Vector2(absf(heart_scale.x), absf(heart_scale.y))
	_heart.rotation = 0.0
	_heart.modulate.a = 1.0
	_heart.visible = true
	_run_finale()


func _is_performer() -> bool:
	return not _online() or _performer == _sync.net.my_id


# Whose character appears in the ending
func _finale_player() -> Node:
	if _online():
		var node := _player_node(_performer)
		if node:
			return node
	var p: Node = get_tree().get_first_node_in_group("active_player")
	return p if p != null else active_player


func _attacks_finished() -> void:
	if not _online():
		await _run_finale()
	elif not _out:
		_done_here = true


# ---------------- CAMERA ----------------
# A running section: the side walls must never show, on PC or phone.
func _setup_camera() -> void:
	var cam := arena_camera
	if cam == null and get_parent():
		var found := get_parent().find_children("*", "Camera2D", true, false)
		if not found.is_empty():
			cam = found[0] as Camera2D
	if cam == null:
		push_warning("Flowery: no arena camera found, set arena_camera in the Inspector")
		return
	cam.set_meta("touch_fitted", true) # the touch controls won't zoom this one out
	if not hide_side_walls_on_wide_screens:
		return
	# Screens wider than the game's own shape would see further sideways: zoom in to match
	var view := get_viewport().get_visible_rect().size
	var base_aspect := float(ProjectSettings.get_setting("display/window/size/viewport_width")) \
			/ float(ProjectSettings.get_setting("display/window/size/viewport_height"))
	var wider := (view.x / view.y) / base_aspect
	if wider <= 1.001:
		return
	var bottom := cam.offset.y + view.y * 0.5 / cam.zoom.y # keep the floor where it is
	cam.zoom *= wider
	cam.offset.y = bottom - view.y * 0.5 / cam.zoom.y


# ---------------- INTRO ----------------
# Flowery plays an animation and a voice line while the players jump in from the left and run.
# Phase 1 calls it from _start_fight(). For phase 2: await play_intro(phase2_intro_anim, phase2_intro_voice)
func play_intro(boss_anim: StringName, voice: AudioStream) -> void:
	state = State.INTRO
	timer.stop()
	for p in _my_players():
		if p is Node2D and is_instance_valid(p) and intro_players_fly_in:
			_player_entrance(p) # runs on its own: waits off screen, then flies in
	if intro_delay > 0.0:
		await get_tree().create_timer(intro_delay).timeout
		if state != State.INTRO:
			return
	_play_anim(boss_anim)
	var length := intro_jump_time + intro_run_time
	if anim.has_animation(boss_anim):
		length = maxf(length, anim.get_animation(boss_anim).length)
	if voice:
		voice_player.stream = voice
		voice_player.play()
		length = maxf(length, voice.get_length())
	await (Engine.get_main_loop() as SceneTree).create_timer(length).timeout


func _player_entrance(p: Node2D) -> void:
	var goal := p.global_position
	if _online(): # side by side instead of on top of each other
		goal.x -= 60.0 * (_sync.net.my_id - 1)

	var was_physics := p.is_physics_processing()
	var was_process := p.is_processing()
	p.set_physics_process(false) # no gravity or controls while we move them
	p.set_process(false)
	# An AnimationTree would keep overriding the animations we play
	var trees: Array = []
	for tree in p.find_children("*", "AnimationTree", true, false):
		if tree.active:
			tree.active = false
			trees.append(tree)

	# Land on the ground: find it below where they are
	if p is CharacterBody2D:
		var from: Transform2D = p.global_transform
		from.origin = goal
		var hit := KinematicCollision2D.new()
		if p.test_move(from, Vector2.DOWN * 3000.0, hit):
			goal.y += hit.get_travel().y

	var view: Rect2 = get_viewport().get_canvas_transform().affine_inverse() * get_viewport().get_visible_rect()
	var start := Vector2(view.position.x - 120.0, goal.y - intro_start_height)
	var land := Vector2(maxf(goal.x - intro_run_distance, start.x), goal.y)
	var sprite_node := p.get_node_or_null("Sprite2D") as Sprite2D
	if sprite_node:
		sprite_node.flip_h = false # facing right
	var ball: Array = [intro_player_ball_anim, finale_spindash_anim, &"jump"]
	var running: Array = [intro_player_run_anim, &"running", &"sprint"]

	# 1) flying down in an arc, as a ball
	p.global_position = start
	var jump := p.create_tween()
	if intro_delay > 0.0:
		jump.tween_interval(intro_delay)
	jump.tween_method(_intro_arc.bind(p, start, land, ball), 0.0, 1.0, maxf(intro_jump_time, 0.01))
	await jump.finished
	if not is_instance_valid(p):
		return

	# 2) running forward
	var run := p.create_tween()
	run.tween_method(_intro_run.bind(p, land, goal, running), 0.0, 1.0, maxf(intro_run_time, 0.01))
	await run.finished
	if not is_instance_valid(p):
		return

	if p is CharacterBody2D:
		p.velocity = Vector2.ZERO
	for tree in trees:
		if is_instance_valid(tree):
			tree.active = true
	p.set_physics_process(was_physics)
	p.set_process(was_process)


func _intro_arc(t: float, p: Node2D, start: Vector2, land: Vector2, names: Array) -> void:
	var x := lerpf(start.x, land.x, t)
	var y := lerpf(start.y, land.y, t * t) - sin(t * PI) * intro_jump_height # speeds up into the ground
	p.global_position = Vector2(x, y)
	_keep_player_anim(p, names)


func _intro_run(t: float, p: Node2D, land: Vector2, goal: Vector2, names: Array) -> void:
	p.global_position = land.lerp(goal, t)
	_keep_player_anim(p, names)


# Plays the first of these names the player has (ignoring upper/lower case), and keeps it playing
func _keep_player_anim(p: Node, names: Array) -> void:
	var players := p.find_children("*", "AnimationPlayer", true, false)
	for wanted in names:
		for ap in players:
			for full_name in ap.get_animation_list():
				if String(full_name).get_file().to_lower() == String(wanted).to_lower():
					if ap.current_animation != full_name or not ap.is_playing():
						ap.play(full_name)
					return
	if not p.has_meta("intro_warned_" + String(names[0])):
		p.set_meta("intro_warned_" + String(names[0]), true)
		var seen: Array = []
		for ap in players:
			seen.append_array(Array(ap.get_animation_list()))
		push_warning("Flowery: no '%s' animation on the player. It has: %s" % [names[0], seen])


# ---------------- TRAIL ----------------
# Copies of his sprite that get pushed left and fade out, so he looks like he is always running right.
func _update_trail(delta: float) -> void:
	if not trail_enabled or _trail_paused:
		return
	if state == State.INACTIVE or state == State.DYING:
		return
	if not sprite.visible or sprite.texture == null:
		return
	_trail_timer -= delta
	if _trail_timer > 0.0:
		return
	_trail_timer = trail_interval

	var g := Sprite2D.new()
	g.texture = sprite.texture
	g.hframes = sprite.hframes
	g.vframes = sprite.vframes
	g.frame = sprite.frame
	g.region_enabled = sprite.region_enabled
	g.region_rect = sprite.region_rect
	g.centered = sprite.centered
	g.offset = sprite.offset
	g.flip_h = sprite.flip_h
	g.flip_v = sprite.flip_v
	g.top_level = true # stays in the world instead of following him
	add_child(g)
	g.global_transform = sprite.global_transform
	g.z_as_relative = sprite.z_as_relative
	g.z_index = sprite.z_index - 1 # behind him
	g.modulate = trail_color
	if trail_rainbow:
		_trail_hue = fposmod(_trail_hue + trail_interval * trail_rainbow_speed, 1.0)
		g.modulate = Color.from_hsv(_trail_hue, trail_rainbow_saturation, 1.0, trail_color.a)
	var tw := g.create_tween().set_parallel(true)
	tw.tween_property(g, "global_position:x", g.global_position.x - trail_drift, trail_life)
	tw.tween_property(g, "modulate:a", 0.0, trail_life)
	tw.chain().tween_callback(g.queue_free)


func _physics_process(delta: float) -> void:
	_float_t += delta
	if sprite:
		if _float_base == Vector2.INF:
			_float_base = sprite.offset
		sprite.offset.y = _float_base.y + (0.0 if _lunging else roundf(sin(_float_t * 2.4) * float_px))
	_push_player_left(delta)
	_home_in(delta)
	_keep_off_ceiling()
	_move_heart(delta)


# During the fight he never goes up by the ceiling (his exit into the middle part still flies him off the top)
@export var ceiling_margin: float = 170.0 ## he stays at least this far below the top of the screen while fighting
func _keep_off_ceiling() -> void:
	if sprite == null or not (state == State.IDLE or state == State.ATTACKING):
		return
	var view: Rect2 = get_viewport().get_canvas_transform().affine_inverse() * get_viewport().get_visible_rect()
	var top := view.position.y + ceiling_margin
	if sprite.global_position.y < top:
		sprite.global_position.y = lerpf(sprite.global_position.y, top, 0.35)


# ---------------- CHASE PUSH ----------------
func _push_player_left(delta: float) -> void:
	var speed := run_speed * (1.0 + phase * run_phase_bonus)
	FloweryRun.floor_speed(get_parent(), speed)
	if state == State.INACTIVE or state == State.INTRO or state == State.TRANSITION or state == State.DYING \
			or active_player == null or not is_instance_valid(active_player):
		FloweryRun.stop(get_tree())
		if is_instance_valid(_wind):
			_wind.visible = false
		return
	# Online each machine runs only its own players
	var players: Array = _my_players() if _online() else BossTargets.ours(get_tree())
	FloweryRun.run(players, speed, delta)
	# and his wind pushes you back (it eases off while he's dropped back to you)
	if not is_instance_valid(_wind):
		_wind = preload("res://Scenes/LevelChunks/psychic_wind.gd").new()
		_wind.px = 1.125
		_wind.cols = WIND_COLS
		add_child(_wind)
	_wind.visible = true
	var calm := 0.3 if _catch_up_tween and _catch_up_tween.is_valid() and _catch_up_tween.is_running() else 1.0
	_wind.push(players, wind_push, gust_push, delta, calm)


# ---------------- PLAYER TRACKING ----------------
func _resync_player() -> void:
	if _online():
		# Host: the chosen target. Clients: our own player (for the hurt checks)
		var node: Node2D = _sync.net._local_player() if _is_client() else _aim_node_or_local()
		active_player = node as CharacterBody2D
		return
	# With more than one player it takes turns going after each
	var p := BossTargets.pick(self)
	if p:
		active_player = p as CharacterBody2D


# ---------------- HOME POSITION ----------------
func _home() -> Vector2:
	if idle_point:
		return idle_point.global_position
	return _home_position


# Moves the sprite back to the idle point. Stored in _active_tween so _die() can kill it.
func _return_home() -> void:
	_active_tween = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)   # eases into place
	_active_tween.tween_property(sprite, "global_position", _home(), home_return_time * 1.4)
	await _active_tween.finished


# ---------------- HEALTH UI ----------------
# The bar shows his whole health pool. In phase 1 his health stops at 1 (see _transition_hp),
# so the bar is almost empty when the middle point starts.
func _emit_health() -> void:
	health_changed.emit(health, max_health)
	update_health_bar.emit(health, max_health)


# ---------------- ATTACK LOOP ----------------
func _enter_idle() -> void:
	if state == State.DYING or state == State.TRANSITION:
		return
	state = State.IDLE
	hits_while_idle = 0
	_play_anim(&"Floweridle")
	timer.start(idle_times[min(phase, idle_times.size() - 1)])
	if catch_up and not _is_client():
		var t := timer.wait_time + catch_up_extra_time
		_catch_up_tween = FloweryRun.catch_up(self, sprite, _home(), active_player, t, catch_up_gap, catch_up_drop,
				hit_box.get_node_or_null("CollisionShape2D"), catch_up_hitbox)
		if _catch_up_tween:
			timer.start(t)


func _on_timer_timeout() -> void:
	if state == State.IDLE:
		_pick_next_attack()


func _pick_next_attack() -> void:
	if _is_client():
		return # the host chooses
	timer.stop()
	if debug_force_attack != "None" and has_method(debug_force_attack):
		_run_attack(StringName(debug_force_attack))
		return
	var pool: Array = attack_pools[min(phase, attack_pools.size() - 1)].duplicate()
	if pool.is_empty():
		# This phase has no attacks yet: just wait and check again
		_enter_idle()
		return
	if pool.size() > 1:
		pool.erase(_last_attack)
	_run_attack(pool.pick_random())


# ---------------- ATTACK HELPERS ----------------
func _begin_attack() -> int:
	timer.stop()
	_stop_catch_up()
	state = State.ATTACKING
	_attack_token += 1
	return _attack_token


func _stale(token: int) -> bool:
	return token != _attack_token or state != State.ATTACKING


func _end_attack(token: int) -> void:
	if _stale(token):
		return
	_enter_idle()


# Plays an animation only if it exists, so a typo gives a warning instead of an error.
func _play_anim(anim_name: StringName) -> void:
	_net_anim = anim_name
	_net_anim_count += 1
	if anim.has_animation(anim_name):
		anim.play(anim_name)
	else:
		push_warning("Flowery: missing animation '%s'" % anim_name)


# Waits for the animation length with a timer instead of "animation_finished",
# so a missing or looping animation can never freeze the fight.
func _play_and_wait(anim_name: StringName) -> void:
	if not anim.has_animation(anim_name):
		push_warning("Flowery: missing animation '%s'" % anim_name)
		return
	_net_anim = anim_name
	_net_anim_count += 1
	anim.play(anim_name)
	await get_tree().create_timer(anim.current_animation_length).timeout


# ---------------- REWARD (shared by every blue attack that gives rings) ----------------
# One place for the reward: Jarona 3's blue block and every blue attack the heart dashes through.
# Same counters as the ring script (rings + meter), values from General > Rewards.
func _grant_break_reward() -> void:
	Test.rings += heart_break_rings
	Test.meter += heart_break_meter
	_play_heart_sfx(heart_break_ring_sound)


# ---------------- VOICE ----------------
func _play_voice(lines: Array[AudioStream]) -> void:
	if lines.is_empty():
		return
	var choices := lines.duplicate()
	if choices.size() > 1:
		choices.erase(_last_voice_line)
	_last_voice_line = choices.pick_random()
	voice_player.stream = _last_voice_line
	voice_player.play()


# ---------------- ATTACK: JARONA ----------------
func attack_Jarona() -> void:
	var t := _begin_attack()
	var speed := jarona1StartSpeed
	var telegraphAttack := 0.5

	for i in jarona1Count:
		_choose_target()
		_resync_player()
		if active_player == null:
			break

		_play_anim(&"jaronaWindup")
		await get_tree().create_timer(telegraphAttack).timeout
		if _stale(t): return

		_choose_target()
		_resync_player()
		if active_player == null:
			break

		_lunge_dir = (active_player.global_position - sprite.global_position).normalized()
		_lunge_speed = speed
		_lunge_time_left = jarona1MaxLungeTime
		_lunge_hit_player = false
		_deflected = false
		_lunging = true
		_lunge_ramp = 0.0
		_lunge_id += 1
		attack_box.set_deferred("monitoring", true)

		_play_voice(jarona_voice_lines) # random clip on every lunge
		_play_anim(&"Jarona")
		await lunge_done

		attack_box.set_deferred("monitoring", false)
		if _stale(t): return

		if _deflected:
			await _recoil()
			if _stale(t): return

		# Back to the idle point before the next lunge starts
		await _return_home()
		if _stale(t): return

		# Player got hurt: ease off. Parried or timed out: speed up.
		if _lunge_hit_player:
			speed = max(speed - jarona1SpeedDecrease, jarona1MinSpeed)
			telegraphAttack = min(telegraphAttack + 0.08, 0.5)
		else:
			speed = min(speed + jarona1SpeedIncrease, jarona1MaxSpeed)
			telegraphAttack = max(telegraphAttack - 0.08, 0.15)

		await (Engine.get_main_loop() as SceneTree).create_timer(0.15).timeout
		if _stale(t): return

	await _play_and_wait(&"Idle")
	if _stale(t): return
	_end_attack(t)


# ---------------- ATTACK: JARONA 2 (lunge + summoned hitboxes) ----------------
func attack_Jarona2() -> void:
	var t := _begin_attack()
	var speed := jarona1StartSpeed
	var telegraphAttack := 0.5

	for i in jarona1Count:
		_choose_target()
		_resync_player()
		if active_player == null:
			break

		_play_anim(&"jaronaWindup")
		await get_tree().create_timer(telegraphAttack).timeout
		if _stale(t): return

		_choose_target()
		_resync_player()
		if active_player == null:
			break

		_lunge_dir = (active_player.global_position - sprite.global_position).normalized()
		_lunge_speed = speed
		_lunge_time_left = jarona1MaxLungeTime
		_lunge_hit_player = false
		_deflected = false
		_lunging = true
		_lunge_ramp = 0.0
		_lunge_id += 1
		attack_box.set_deferred("monitoring", true)

		_play_voice(jarona_voice_lines)
		_play_anim(&"Jarona")
		await lunge_done

		attack_box.set_deferred("monitoring", false)
		if _stale(t): return

		# The punch is over: the hitboxes appear now and fly while he recovers
		_summon_hitboxes()

		if _deflected:
			await _recoil()
			if _stale(t): return

		await _return_home()
		if _stale(t): return

		if _lunge_hit_player:
			speed = max(speed - jarona1SpeedDecrease, jarona1MinSpeed)
			telegraphAttack = min(telegraphAttack + 0.08, 0.5)
		else:
			speed = min(speed + jarona1SpeedIncrease, jarona1MaxSpeed)
			telegraphAttack = max(telegraphAttack - 0.08, 0.15)

		await (Engine.get_main_loop() as SceneTree).create_timer(0.15).timeout
		if _stale(t): return

	await _play_and_wait(&"recoverJarona")
	if _stale(t): return

	_end_attack(t)


# ---------------- ATTACK: JARONA 3 (walls of hitboxes) ----------------
func attack_Jarona3() -> void:
	var t := _begin_attack()
	_resync_player()
	if active_player == null:
		_end_attack(t)
		return

	# Walls travel from StartX to EndX
	var dir := Vector2.RIGHT if jarona3EndX > jarona3StartX else Vector2.LEFT

	_play_anim(&"jaronaWindup")
	await get_tree().create_timer(jarona3WindupTime).timeout
	if _stale(t): return

	for i in jarona3Count:
		_spawn_wall(dir)
		if i < jarona3Count - 1:
			# Every wall moves at the same speed, so a time gap of spacing / speed gives a constant distance
			await (Engine.get_main_loop() as SceneTree).create_timer(jarona3Spacing / maxf(jarona3Speed, 1.0)).timeout
			if _stale(t): return

	await _play_and_wait(&"recoverJarona")
	if _stale(t): return
	_end_attack(t)


func _ground_y() -> float:
	return jarona3GroundY


func _ceiling_y() -> float:
	return jarona3CeilingY


# The node whose coordinate space the Jarona 3 numbers are in: the one set in the Inspector,
# otherwise Flowery's parent (the arena).
func _wall_host() -> Node:
	var n: Node = null
	if not jarona3SpaceNode.is_empty():
		n = get_node_or_null(jarona3SpaceNode)
	if n == null:
		n = get_parent()
	return n


# One wall = a ground block, a ceiling block and a breakable middle block, moving together.
func _spawn_wall(dir: Vector2) -> void:
	var spawn_x := jarona3StartX
	var ground_y := _ground_y()
	var ceiling_y := _ceiling_y()

	# Middle block: random size and height, kept between the ground and ceiling blocks
	var mid_size := _rng.randf_range(minf(jarona3MiddleSizeMin, jarona3MiddleSizeMax), maxf(jarona3MiddleSizeMin, jarona3MiddleSizeMax))
	var mid_height := _rng.randf_range(minf(jarona3MiddleHeightMin, jarona3MiddleHeightMax), maxf(jarona3MiddleHeightMin, jarona3MiddleHeightMax))
	# The middle block has to fit between the ceiling and the ground
	mid_size = minf(mid_size, maxf(ground_y - ceiling_y, 0.0))
	var mid_y := clampf(ground_y - mid_height, ceiling_y + mid_size * 0.5, ground_y - mid_size * 0.5)
	var mid_top := mid_y - mid_size * 0.5
	var mid_bottom := mid_y + mid_size * 0.5

	var wall := Node2D.new()
	# The wall lives in the arena (Flowery's parent), not under Flowery, so his own position can't
	# affect it. Every number here is in the arena's coordinates, like the editor shows them.
	_wall_host().add_child(wall)
	wall.position = Vector2(spawn_x, 0.0)
	wall.add_to_group("jarona_hitbox") # so _die() clears it
	wall.modulate.a = 0.35 # telegraph: faded and harmless until it launches
	if jarona3FlipToDirection:
		wall.scale.x = 1.0 if dir.x > 0.0 else -1.0

	# Shared by the three blocks: the wall hurts the player once at most
	var wave := {"hit": false}
	# Hurt blocks start at the ceiling and at the ground and end where the middle block begins,
	# so their size is calculated and nothing overlaps
	var ceiling_h := mid_top - ceiling_y
	if ceiling_h >= 1.0:
		_add_wall_piece(wall, wave, spawn_x, ceiling_y + ceiling_h * 0.5, ceiling_h, false)
	var ground_h := ground_y - mid_bottom
	if ground_h >= 1.0:
		_add_wall_piece(wall, wave, spawn_x, mid_bottom + ground_h * 0.5, ground_h, false)
	if mid_size >= 1.0:
		_add_wall_piece(wall, wave, spawn_x, mid_y, mid_size, true)

	var tw := wall.create_tween()
	tw.tween_interval(jarona3TelegraphTime)
	tw.tween_callback(_arm_wall.bind(wall))
	tw.tween_property(wall, "position:x",
		jarona3EndX,
		absf(jarona3EndX - spawn_x) / maxf(jarona3Speed, 1.0))
	tw.tween_callback(wall.queue_free)


func _add_wall_piece(wall: Node2D, wave: Dictionary, x: float, center_y: float, height: float, breakable: bool) -> void:
	var piece := Area2D.new()

	# The safe block keeps its texture's own thickness; only its height is randomised
	var width := jarona3HitboxWidth
	if breakable and jarona3SafeTexture:
		width = float(jarona3SafeTexture.get_width())

	var shape := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = Vector2(width, height)
	shape.shape = rect
	piece.add_child(shape)

	piece.add_child(_make_wall_visual(Vector2(width, height), breakable))

	# Same layers as his lunge hitbox so it detects the player the same way
	piece.collision_layer = attack_box.collision_layer
	piece.collision_mask = attack_box.collision_mask
	if breakable:
		# Also detect the player's attacks, the same ones that hurt Flowery's own hit box
		piece.collision_mask |= hit_box.collision_mask
	piece.monitoring = false # switched on when the wall launches
	piece.monitorable = false
	piece.area_entered.connect(_on_wall_area_entered.bind(piece, wave, breakable))
	piece.body_entered.connect(_on_wall_body_entered.bind(piece, wave, breakable))

	wall.add_child(piece)
	piece.position = Vector2(x - wall.position.x, center_y)


# Builds the look of one block: a texture, or the placeholder rectangle.
func _make_wall_visual(size: Vector2, breakable: bool) -> Node2D:
	var tex: Texture2D = jarona3SafeTexture if breakable else jarona3HurtTexture

	if tex:
		var s := Sprite2D.new()
		s.texture = tex
		if breakable:
			s.modulate = jarona3SafeTint
		if jarona3ArtMode == WallArt.TILE:
			s.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
			s.region_enabled = true
			s.region_rect = Rect2(Vector2.ZERO, size)
		else:
			s.scale = size / tex.get_size()
		return s

	# Placeholder: red = always hurts, blue = safe/breakable
	var half := size * 0.5
	var poly := Polygon2D.new()
	poly.polygon = PackedVector2Array([
		Vector2(-half.x, -half.y), Vector2(half.x, -half.y),
		Vector2(half.x, half.y), Vector2(-half.x, half.y),
	])
	poly.color = Color(0.3, 0.8, 1.0, 0.8) if breakable else Color(1.0, 0.3, 0.4, 0.8)
	return poly


func _arm_wall(wall: Node2D) -> void:
	if not is_instance_valid(wall):
		return
	wall.modulate.a = 1.0
	for piece in wall.get_children():
		if piece is Area2D:
			piece.set_deferred("monitoring", true)


func _on_wall_area_entered(area: Area2D, piece: Area2D, wave: Dictionary, breakable: bool) -> void:
	if piece.has_meta(&"broken"):
		return

	# Stomping or attacking the middle block breaks it (same groups that interrupt Flowery)
	if breakable and area.is_in_group("Playerattack"):
		_break_wall_piece(piece)
		if area.is_in_group("Player"):
			var p = area.get_parent()
			if "can_stomp" in p:
				p.can_stomp = true
			if "bounce" in p:
				p.bounce = 0
		return

	if wave["hit"] or not area.is_in_group("Player"):
		return
	wave["hit"] = true
	_hurt_player(area)


func _on_wall_body_entered(body: Node2D, piece: Area2D, wave: Dictionary, breakable: bool) -> void:
	if body != active_player or wave["hit"]:
		return
	if breakable:
		# Give a stomp one physics frame to break the block before the body counts as a hit
		await get_tree().physics_frame
		if not is_instance_valid(piece) or piece.has_meta(&"broken") or wave["hit"]:
			return
	wave["hit"] = true
	_hurt_player(body)


func _break_wall_piece(piece: Area2D) -> void:
	if piece.has_meta(&"broken"):
		return
	piece.set_meta(&"broken", true)
	piece.set_deferred("monitoring", false)
	_grant_break_reward() # the blue block pays out once (guarded by the "broken" meta above)
	_spawn_break_particles(piece)
	piece.queue_free()


# Small blue burst where the safe block was.
# The particles live in the arena (not in the piece), because the piece is freed right away.
func _spawn_break_particles(piece: Area2D) -> void:
	# Cover the block's area; the first child of each piece is its CollisionShape2D
	var size := Vector2(40.0, 40.0)
	var col := piece.get_child(0) as CollisionShape2D
	if col and col.shape is RectangleShape2D:
		size = (col.shape as RectangleShape2D).size

	var p := CPUParticles2D.new()
	_wall_host().add_child(p)
	p.global_position = piece.global_position
	_setup_break_particles(p, size)


# Shared look of the blue break burst (used by the walls and by the heart's dash).
func _setup_break_particles(p: CPUParticles2D, size: Vector2) -> void:
	p.one_shot = true
	p.explosiveness = 1.0 # all particles at once = explosion
	p.amount = 18
	p.lifetime = 0.45
	p.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	p.emission_rect_extents = size * 0.5
	p.direction = Vector2.ZERO
	p.spread = 180.0 # any direction
	p.gravity = Vector2.ZERO
	p.initial_velocity_min = 120.0
	p.initial_velocity_max = 260.0
	p.damping_min = 150.0 # slows them down so it reads as a pop
	p.damping_max = 250.0
	p.scale_amount_min = 3.0
	p.scale_amount_max = 6.0
	p.color = jarona3SafeTint # same blue as the block

	# Fade out each particle over its own life
	var grad := Gradient.new()
	grad.set_color(0, Color(1, 1, 1, 1))
	grad.set_color(1, Color(1, 1, 1, 0))
	p.color_ramp = grad

	p.finished.connect(p.queue_free)
	p.emitting = true


# ---------------- LUNGE (shared by both Jarona attacks) ----------------
# Steers toward the player every physics frame while a lunge is active.
func _home_in(delta: float) -> void:
	if not _lunging:
		return
	if active_player == null or not is_instance_valid(active_player):
		_end_lunge()
		return

	var to_player := active_player.global_position - sprite.global_position
	_lunge_ramp = minf(_lunge_ramp + delta / 0.25, 1.0)   # gets up to speed over a moment
	var step := _lunge_speed * lerpf(0.35, 1.0, _lunge_ramp * _lunge_ramp) * delta
	if to_player.length() <= step:
		sprite.global_position = active_player.global_position
	else:
		_lunge_dir = to_player.normalized() # also keeps the recoil direction correct
		sprite.global_position += _lunge_dir * step

	_lunge_time_left -= delta
	if _lunge_time_left <= 0.0:
		_end_lunge()


func _end_lunge() -> void:
	if _lunging:
		_lunging = false
		lunge_done.emit.call_deferred()

func _deflect() -> void:
	_deflected = true
	if _active_tween and _active_tween.is_valid():
		_active_tween.kill()
	_end_lunge()


func _recoil() -> void:
	_play_anim(&"Deflected")
	var tween := create_tween().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(sprite, "global_position", sprite.global_position - _lunge_dir * jarona1RecoilDistance, jarona1RecoilTime)
	await tween.finished
	await (Engine.get_main_loop() as SceneTree).create_timer(0.25).timeout


# ---------------- PLAYER DAMAGE ----------------
# Finds whoever can be hurt: the node itself, or its nearest parent that has hurt()
func _hurt_player(node: Node) -> bool:
	var n := node
	while n != null and n != get_tree().root:
		if n.has_method("hurt"):
			n.hurt()
			return true
		n = n.get_parent()
	return false


func _on_attack_box_area_entered(area: Area2D) -> void:
	if state != State.ATTACKING or _lunge_hit_player:
		return
	if area.is_in_group("Player"):
		_lunge_hit_player = true
		_hurt_player(area)
		_net_lunge_hit()
		_end_lunge()


func _on_attack_box_body_entered(body: Node2D) -> void:
	if state != State.ATTACKING or _lunge_hit_player or body != active_player:
		return
	_lunge_hit_player = true
	_hurt_player(body)
	_net_lunge_hit()
	_end_lunge()


# ---------------- SUMMONED HITBOXES ----------------
func _summon_hitboxes() -> void:
	# At the end of a punch he is standing on the player, so use the lunge direction
	var forward: Vector2 = _lunge_dir if _lunge_dir.length() > 0.01 else Vector2.LEFT
	var back := -forward
	var side := forward.orthogonal()

	if _online() and not _is_client():
		var hitbox_seed := randi()
		_rng.seed = hitbox_seed
		_sync.send_boss_event(self, {"hx": sprite.global_position.x, "hy": sprite.global_position.y,
			"dx": _lunge_dir.x, "dy": _lunge_dir.y, "tg": _target_id, "s": hitbox_seed})

	for s in [-1.0, 1.0]:
		var offset: Vector2 = side * s * jarona2HitboxSpread
		var hb := _make_hitbox()
		add_child(hb)
		hb.global_position = sprite.global_position + offset
		_play_hitbox_anim(hb, jarona2HitboxAnim)

		# One hitbox ends up above the player's altitude, the other below
		var lock_offset: float = s * _rng.randf_range(jarona2LockOffsetMin, jarona2LockOffsetMax)
		var back_x: float = (_home() + back * jarona2BackDistance + offset).x

		# Single tween: drift back AND settle on the player's altitude at the same time.
		# When it ends, the hitbox is behind Flowery at the player's height, so it launches immediately.
		var tw := hb.create_tween()
		tw.tween_method(_drift_back.bind(hb, hb.global_position, back_x, lock_offset), 0.0, 1.0, jarona2BackTime)
		tw.tween_callback(_send_hitbox_forward.bind(hb))


# t goes 0 -> 1. X heads to the spot behind Flowery, Y heads to the player's *current* altitude,
# so the height is always up to date and exactly locked on arrival (t = 1).
func _drift_back(t: float, hb: Area2D, start: Vector2, back_x: float, lock_offset: float) -> void:
	if not is_instance_valid(hb):
		return
	var e := sin(t * PI * 0.5) # sine ease-out
	var target_y := start.y
	if active_player and is_instance_valid(_aim_node()):
		target_y = _aim_node().global_position.y + lock_offset
	hb.global_position = Vector2(
		lerpf(start.x, back_x, e),
		lerpf(start.y, target_y, e)
	)


# Altitude is locked by now: travel in a perfectly horizontal line, no homing
func _send_hitbox_forward(hb: Area2D) -> void:
	if not is_instance_valid(hb):
		return

	hb.set_deferred("monitoring", true) # only dangerous once launched

	var dir := Vector2.LEFT
	if active_player and is_instance_valid(_aim_node()):
		if _aim_node().global_position.x > hb.global_position.x:
			dir = Vector2.RIGHT

	if jarona2FlipToDirection:
		hb.scale.x = absf(hb.scale.x) * (1.0 if dir.x > 0.0 else -1.0)
	_play_hitbox_anim(hb, jarona2HitboxLaunchAnim)

	var tw := hb.create_tween()
	tw.tween_property(hb, "global_position:x",
		hb.global_position.x + dir.x * jarona2ForwardDistance,
		jarona2ForwardDistance / jarona2ForwardSpeed)
	tw.tween_callback(hb.queue_free)


func _make_hitbox() -> Area2D:
	var hb: Area2D
	var is_placeholder := false
	if jarona2HitboxScene:
		hb = jarona2HitboxScene.instantiate() as Area2D
		if hb == null:
			push_warning("Flowery: jarona2HitboxScene's root must be an Area2D")
			hb = Area2D.new()
			is_placeholder = true
	else:
		push_warning("Flowery: jarona2HitboxScene is empty, using the placeholder (it has no animation)")
		hb = Area2D.new()
		is_placeholder = true

	if is_placeholder:
		var shape := CollisionShape2D.new()
		var circle := CircleShape2D.new()
		circle.radius = jarona2HitboxRadius
		shape.shape = circle
		hb.add_child(shape)
		# Placeholder visual so you can see it; assign a scene for real art
		var poly := Polygon2D.new()
		var pts := PackedVector2Array()
		for i in 16:
			pts.append(Vector2.RIGHT.rotated(TAU * i / 16.0) * jarona2HitboxRadius)
		poly.polygon = pts
		poly.color = Color(1.0, 0.3, 0.4, 0.8)
		hb.add_child(poly)

	# Use the same layers as his lunge hitbox so it detects the player the same way
	hb.collision_layer = attack_box.collision_layer
	hb.collision_mask = attack_box.collision_mask
	hb.monitoring = false # switched on when it launches
	hb.monitorable = false
	hb.add_to_group("jarona_hitbox")
	hb.area_entered.connect(_on_summoned_hitbox_area_entered.bind(hb))
	hb.body_entered.connect(_on_summoned_hitbox_body_entered.bind(hb))
	return hb


# Plays an animation on whatever animation node the hitbox scene contains.
# An empty name uses the autoplay animation, otherwise the first one that isn't RESET.
func _play_hitbox_anim(hb: Node, anim_name: StringName) -> void:
	var players := hb.find_children("*", "AnimationPlayer", true, false)
	var sprites := hb.find_children("*", "AnimatedSprite2D", true, false)
	if players.is_empty() and sprites.is_empty():
		if anim_name != &"":
			push_warning("Flowery: hitbox has no AnimationPlayer or AnimatedSprite2D to play '%s'" % anim_name)
		return

	for node in players:
		var ap := node as AnimationPlayer
		var pick: StringName = anim_name
		if pick == &"" or not ap.has_animation(pick):
			if pick != &"":
				push_warning("Flowery: hitbox has no animation '%s'" % pick)
			pick = &""
			if ap.autoplay != "" and ap.has_animation(StringName(ap.autoplay)):
				pick = StringName(ap.autoplay)
			else:
				for n in ap.get_animation_list():
					if n != "RESET":
						pick = StringName(n)
						break
		if pick != &"":
			ap.play(pick)
			return

	for node in sprites:
		var spr := node as AnimatedSprite2D
		if spr.sprite_frames == null:
			continue
		var pick: StringName = anim_name
		if pick == &"" or not spr.sprite_frames.has_animation(pick):
			pick = &""
			var names := spr.sprite_frames.get_animation_names()
			if names.size() > 0:
				pick = StringName(names[0])
		if pick != &"":
			spr.play(pick)
			return


# Deliberately ignores the boss's state: it hurts the player even while he is idle or attacking
func _on_summoned_hitbox_area_entered(area: Area2D, hb: Area2D) -> void:
	if hb.has_meta(&"hit") or not area.is_in_group("Player"):
		return
	hb.set_meta(&"hit", true) # each hitbox hurts once
	_hurt_player(area)


func _on_summoned_hitbox_body_entered(body: Node2D, hb: Area2D) -> void:
	if hb.has_meta(&"hit") or body != active_player:
		return
	hb.set_meta(&"hit", true)
	_hurt_player(body)


func _clear_hitboxes() -> void:
	for hb in get_tree().get_nodes_in_group("jarona_hitbox"):
		hb.queue_free()


# ---------------- DAMAGE ----------------
# Mirrors the other bosses: thrown items ("item") and player attacks ("Playerattack")
# both hurt the boss, and a stomp (area also in "Player") makes the player bounce.
func _on_hit_box_area_entered(area: Area2D) -> void:
	if not (state in [State.IDLE, State.ATTACKING]):
		return

	if area.is_in_group("item"):
		take_damage(1)
		area.get_parent().queue_free()

	if area.is_in_group("Playerattack"):
		take_damage(1)
		if area.is_in_group("Player"):
			var p = area.get_parent()
			if "can_stomp" in p:
				p.can_stomp = true
			if "bounce" in p:
				p.bounce = 0


# The HP the fight locks at in phase 1. Reaching it triggers the halfway transition.
func _transition_hp() -> int:
	return 1


func take_damage(amount: int = 1) -> void:
	if state == State.DYING or state == State.INTRO or state == State.INACTIVE or state == State.TRANSITION:
		return

	# Until the transition has happened, health can't drop below _transition_hp() (1)
	var use_transition := halfway_transition and not _transition_started
	# With the halfway transition on, phase 1 never goes below the lock (1 hp), before AND after the transition
	var min_health := _transition_hp() if halfway_transition else 0
	health = max(health - amount, min_health)
	_emit_health()
	hit_sfx.pick_random().play()
	_flash()

	if health <= 0:
		_die()
		return

	if use_transition and health <= min_health:
		if not _is_client():
			_start_transition() # clients wait for the host
		return

	if _lunging:
		_deflect()

	_update_phase()

	if state == State.IDLE and hits_to_interrupt_idle > 0:
		hits_while_idle += 1
		if hits_while_idle >= hits_to_interrupt_idle:
			_pick_next_attack()


func _flash(duration: float = 0.1) -> void:
	var mat := sprite.material as ShaderMaterial
	if mat == null:
		return
	mat.set_shader_parameter("flash_amount", 1.0)
	await get_tree().create_timer(duration).timeout
	mat.set_shader_parameter("flash_amount", 0.0)


# ---------------- PHASES ----------------
func _update_phase() -> void:
	if halfway_transition and not _transition_started:
		return # phase 2 is its own scene now; don't switch attack pools mid-bar
	var ratio := health / float(max_health)
	var new_phase := 0
	for threshold in phase_thresholds:
		if ratio <= threshold:
			new_phase += 1
	if new_phase != phase:
		phase = new_phase
		phase_changed.emit(phase)
		_on_phase_started(phase)


func _on_phase_started(_new_phase: int) -> void:
	pass


# ---------------- HALFWAY TRANSITION ----------------
# Flow:
#   t = 0                 the player gets middle_point_rings free rings
#                         parried animation + voice line 1, then voice line 2 right after it
#   t = parried_hold_time he flies off screen to the right
#   then                  he surges up from below under the player and carries them off the top
#   wipe_start_delay later the rectangles start covering the screen (it ends fully black, then the background stripes fade in)
#   when voice 2 AND the wipe are both done: the heart fades in and the player controls it
#   then                  the attacks (lilypads, bomb flowers, words, straight shots, rising bullets)
#   then                  the finale (voice line, lunge, clash + timing meter, knockback, video, white).
#   then                  finale_ends_fight on: the fight ends (defeated + end). Off: phase1_finished is emitted and the
#                         level generator loads phase 2.
# NOTE: _update_phase() is NOT called here, so phase 2 hasn't started yet. When you add the
# next part, call _update_phase() once the transition is over.
func _start_transition() -> void:
	if _transition_started:
		return
	_transition_started = true
	state = State.TRANSITION
	# Keep the phone controls above the black screen and the heart
	get_tree().call_group_flags(SceneTree.GROUP_CALL_DEFERRED, "touch_controls", "lift_above", transition_layer + 3)
	_attack_token += 1 # cancels whatever attack was running
	timer.stop()
	attack_box.set_deferred("monitoring", false)
	hit_box.set_deferred("monitoring", false)
	_clear_hitboxes()
	if _active_tween and _active_tween.is_valid():
		_active_tween.kill()
	_end_lunge()
	if freeze_players_during_transition:
		_freeze_players.call_deferred() # deferred: we may be inside a physics callback right now

	# Reaching the middle point is worth some free rings
	Test.rings += middle_point_rings
	_play_heart_sfx(heart_break_ring_sound)

	_keep_music_playing()

	voice_player.stop()
	_play_anim(parried_anim)

	_voices_done = false
	_wipe_done = false
	_play_transition_voices() # runs in parallel

	await get_tree().create_timer(parried_hold_time).timeout
	await _exit_screen()
	await _surge_grab()
	_delayed_wipe() # runs in parallel with the rest of the voices

	# Wait for whichever of the two is still running
	if not _voices_done:
		await voices_finished
	if not _wipe_done:
		await wipe_finished
	_spawn_heart()


# The phase 1 song (FloweryLyrics) keeps going through the whole middle point.
# Nothing here ever stops it, and the node is set to keep running even if one of its parents is
# paused or frozen (a paused parent also pauses any AudioStreamPlayer below it).
# With keep_music_during_transition off it fades out instead.
func _keep_music_playing() -> void:
	if lyrics == null:
		return
	if keep_music_during_transition:
		lyrics.process_mode = Node.PROCESS_MODE_ALWAYS
	else:
		lyrics.stop(0.8)


# The lyrics have to show over the black screen. The black screen is a CanvasLayer at
# transition_layer, so the lyrics' RichTextLabel (only the text, not the FloweryLyrics node or the
# song) is moved into its own CanvasLayer just above it. It keeps the exact same place on screen,
# and the lyrics script keeps writing to it as before. The heart is one layer higher still.
func _raise_lyrics_above_wipe() -> void:
	if lyrics == null or not keep_music_during_transition or not show_lyrics_over_black:
		return
	var label := lyrics.label
	if label == null or _lyrics_layer != null:
		return

	var screen_pos := label.get_global_transform_with_canvas().origin
	_lyrics_old_parent = label.get_parent()
	_lyrics_old_index = label.get_index()
	_lyrics_old_position = label.position

	_lyrics_layer = CanvasLayer.new()
	_lyrics_layer.layer = transition_layer + 1
	add_child(_lyrics_layer)
	label.reparent(_lyrics_layer, false)
	label.global_position = screen_pos # the new layer has no offset, so this is the same spot on screen


# Puts the lyrics label back where it was. Not called anywhere yet: use it when the transition
# ends and the black screen goes away.
func _restore_lyrics_layer() -> void:
	if _lyrics_layer == null:
		return
	var label := lyrics.label if lyrics else null
	if label and is_instance_valid(label) and is_instance_valid(_lyrics_old_parent):
		label.reparent(_lyrics_old_parent, false)
		_lyrics_old_parent.move_child(label, _lyrics_old_index)
		label.position = _lyrics_old_position
	_lyrics_layer.queue_free()
	_lyrics_layer = null


# Two voice lines, one after the other. Uses the stream length instead of "finished"
# so an empty slot can never freeze the transition.
func _play_transition_voices() -> void:
	for line in [transition_voice_1, transition_voice_2]:
		if line == null:
			continue
		voice_player.stream = line
		voice_player.play()
		await get_tree().create_timer(line.get_length()).timeout
	_voices_done = true
	voices_finished.emit()


func _delayed_wipe() -> void:
	await get_tree().create_timer(wipe_start_delay).timeout
	await _play_screen_wipe()


# He flies off in exit_direction until he is past the edge of the screen.
func _exit_screen() -> void:
	var vp := get_viewport()
	var view: Rect2 = vp.get_canvas_transform().affine_inverse() * vp.get_visible_rect()
	var dir := exit_direction.normalized()
	if dir == Vector2.ZERO:
		dir = Vector2.UP
	var target := sprite.global_position + dir * (view.size.length() + exit_margin)
	# Plain ease-in (no wind-up: a "back" ease would first push him the opposite way)
	_active_tween = create_tween().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	_active_tween.tween_property(sprite, "global_position", target, exit_time)
	await _active_tween.finished


# He comes up from below the screen right under the player and drags every player character up
# and off the top of the screen. His look is surge_texture (or his normal sprite if it is empty).
func _surge_grab() -> void:
	if not surge_enabled:
		return
	var players: Array = []
	for p in _my_players():
		if p is Node2D and is_instance_valid(p):
			players.append(p)
	if players.is_empty():
		return
	_trail_paused = true # the trail only makes sense while he moves sideways

	var lead: Node2D = active_player if players.has(active_player) else players[0]
	var vp := get_viewport()
	var view: Rect2 = vp.get_canvas_transform().affine_inverse() * vp.get_visible_rect()

	var visual: Node2D
	var made_visual := false
	var half_h := 100.0
	if surge_texture:
		var s := Sprite2D.new()
		s.texture = surge_texture
		s.scale = surge_scale
		s.top_level = true
		s.z_as_relative = false
		s.z_index = surge_z_index
		add_child(s)
		visual = s
		made_visual = true
		sprite.visible = false
		half_h = surge_texture.get_height() * absf(surge_scale.y) * 0.5
	else:
		visual = sprite
		if sprite.texture:
			half_h = sprite.texture.get_height() / float(maxi(sprite.vframes, 1)) * absf(sprite.global_scale.y) * 0.5

	var lead_start := lead.global_position
	var starts: Array = []
	for p in players:
		starts.append(p.global_position)

	var start_y := view.end.y + half_h + surge_start_margin
	var end_y := view.position.y - surge_exit_margin + half_h # his top ends this far above the screen
	visual.global_position = Vector2(lead_start.x, start_y)
	_play_heart_sfx(surge_sound)

	var tw := create_tween().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	var step := func(t: float) -> void:
		var y := lerpf(start_y, end_y, t)
		visual.global_position.y = y
		# Once his top reaches the player they ride on it (the others keep their offset from the lead)
		var lifted := maxf(0.0, lead_start.y - (y - half_h))
		for i in players.size():
			if is_instance_valid(players[i]):
				players[i].global_position.y = starts[i].y - lifted
				if _pinned.has(players[i]):
					_pinned[players[i]] = players[i].global_position # the hold follows them up
	tw.tween_method(step, 0.0, 1.0, surge_time)
	await tw.finished

	if made_visual:
		if is_instance_valid(visual):   # (may be gone already)
			visual.queue_free()
		sprite.visible = true


# Nested, slightly rotated rectangles grow past the screen one after another, then a plain
# black rect stays. Everything is drawn on its own CanvasLayer, so the camera doesn't matter.
func _play_screen_wipe() -> void:
	_wipe_layer = CanvasLayer.new()
	_wipe_layer.layer = transition_layer
	add_child(_wipe_layer)
	_raise_lyrics_above_wipe()

	var vp_size := get_viewport().get_visible_rect().size
	var center := vp_size * 0.5
	# Big enough to cover the screen whatever the rotation
	var final_half := Vector2.ONE * vp_size.length() * 0.6

	for i in wipe_rect_count:
		var r := TransitionRect.new()
		r.position = center
		r.rotation = deg_to_rad(randf_range(-wipe_max_tilt_deg, wipe_max_tilt_deg))
		r.line_width = wipe_line_width
		if not wipe_outline_colors.is_empty():
			r.line_color = wipe_outline_colors[i % wipe_outline_colors.size()]
		_wipe_layer.add_child(r) # later rectangles are drawn on top, so they look nested
		var tw := r.create_tween()
		tw.tween_interval(i * wipe_stagger)
		tw.tween_property(r, "half_size", final_half, wipe_grow_time)\
			.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)

	var total := maxi(wipe_rect_count - 1, 0) * wipe_stagger + wipe_grow_time
	await get_tree().create_timer(total).timeout

	# The screen stays black
	var black := ColorRect.new()
	black.color = Color.BLACK
	black.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_wipe_layer.add_child(black)
	black.set_anchors_preset(Control.PRESET_FULL_RECT)

	# The stripes go on top of the black (added after it), still below the lyrics and the heart
	_spawn_stripes()

	_wipe_done = true
	wipe_finished.emit()


# ---------------- TRANSITION: BACKGROUND STRIPES ----------------
# The scrolling stripes on the black screen. See "2b. Background Stripes" in the Inspector.
func _spawn_stripes() -> void:
	if not stripes_enabled or _wipe_layer == null or not is_instance_valid(_wipe_layer):
		return
	var s := HeartStripes.new()
	s.stripe_width = stripes_width
	s.spacing = maxf(stripes_spacing, 1.0)
	s.color = stripes_color
	s.base_speed = stripes_speed
	s.smoothing = stripes_smoothing
	s.screen_size = get_viewport().get_visible_rect().size
	s.speed_multiplier = _stripes_speed_multiplier
	s.modulate.a = 0.0
	_wipe_layer.add_child(s)
	s.create_tween().tween_property(s, "modulate:a", 1.0, maxf(stripes_fade_in, 0.01))


# 1.0 at the normal speed; every consecutive lilypad bounce adds stripes_chain_boost, up to stripes_max_multiplier.
# It drops back to 1.0 on its own when the chain resets (the heart stops jumping), and the stripes ease towards it.
func _stripes_speed_multiplier() -> float:
	return minf(1.0 + stripes_chain_boost * float(_speed_chain()), maxf(stripes_max_multiplier, 1.0))


# ---------------- TRANSITION: PLAYER HEART ----------------
func _spawn_heart() -> void:
	_heart_layer = CanvasLayer.new()
	_heart_layer.layer = transition_layer + 2 # above the black overlay and the lyrics
	add_child(_heart_layer)

	# The hint goes in first so it is drawn behind the heart
	_spawn_dash_hint()

	# The heart starts in the middle of the screen
	_heart = _make_heart()
	_heart_layer.add_child(_heart)
	_heart.position = _heart_limits().get_center()
	_heart.modulate.a = 0.0
	_spawn_lilypads()

	# Intro: pointing down, painted in the player character's colour (the texture faces right, so +90 degrees = down)
	_heart.rotation = PI * 0.5
	_heart_color_mat = _make_recolor_material(_player_heart_color())
	_heart.material = _heart_color_mat

	# Fades in, hangs there, then glows and turns; the player gets control only after that
	var tw := _heart.create_tween()
	tw.tween_property(_heart, "modulate:a", 1.0, heart_fade_time)
	tw.tween_interval(heart_intro_hold)
	tw.tween_callback(_heart_awaken)
	tw.tween_interval(heart_turn_time)
	tw.tween_callback(func(): _heart_active = true)


# The colour of the character the player is using (music_color on the player, as the music visualizer uses it).
func _player_heart_color() -> Color:
	var p: Node = get_tree().get_first_node_in_group("active_player")
	if p == null:
		p = active_player
	if p != null and p.get("music_color") is Color:
		return p.get("music_color")
	return Color.WHITE


# Paints the heart in one colour (keeping its shading); "amount" 1 = fully painted, 0 = its own colours.
func _make_recolor_material(tint: Color) -> ShaderMaterial:
	var sh := Shader.new()
	sh.code = """shader_type canvas_item;
uniform vec4 tint : source_color = vec4(1.0);
uniform float amount : hint_range(0.0, 1.0) = 1.0;
void fragment() {
	float l = max(COLOR.r, max(COLOR.g, COLOR.b));
	COLOR.rgb = mix(COLOR.rgb, tint.rgb * l, amount);
}"""
	var mat := ShaderMaterial.new()
	mat.shader = sh
	mat.set_shader_parameter("tint", tint)
	mat.set_shader_parameter("amount", 1.0)
	return mat


# The heart glows, turns to face right and goes back to its own (orange) colours.
func _heart_awaken() -> void:
	if _heart == null or not is_instance_valid(_heart):
		return
	_play_heart_sfx(heart_awaken_sound)
	var t := maxf(heart_turn_time, 0.01)

	# The glow: a bigger, additive copy that flashes and fades out
	var glow := _heart.duplicate() as Node2D
	_heart_layer.add_child(glow)
	_heart_layer.move_child(glow, _heart.get_index())
	var add := CanvasItemMaterial.new()
	add.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	glow.material = add
	glow.position = _heart.position
	glow.self_modulate = heart_glow_color
	glow.modulate.a = 0.0
	var gt := glow.create_tween().set_parallel(true)
	gt.tween_property(glow, "rotation", 0.0, t).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	gt.tween_property(glow, "scale", glow.scale * 1.8, t)
	var flash := glow.create_tween()
	flash.tween_property(glow, "modulate:a", 1.0, t * 0.25)
	flash.tween_property(glow, "modulate:a", 0.0, t * 0.75)
	flash.tween_callback(glow.queue_free)

	# The heart itself: turn to face right, colour of the character -> its own colours
	var ht := _heart.create_tween().set_parallel(true)
	ht.tween_property(_heart, "rotation", 0.0, t).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	if _heart_color_mat:
		ht.tween_property(_heart_color_mat, "shader_parameter/amount", 0.0, t)


# The whole screen (the heart's CanvasLayer has no camera or offset, so these are screen pixels).
func _screen_rect() -> Rect2:
	return Rect2(Vector2.ZERO, get_viewport().get_visible_rect().size)


# Where the heart's centre is allowed to be: the screen, minus the heart's own size.
func _heart_limits() -> Rect2:
	var ex := _heart_extent()
	return _screen_rect().grow(-heart_edge_margin).grow_individual(-ex.x, -ex.y, -ex.x, -ex.y)


# Half the heart's size, used to keep it inside the screen.
func _heart_extent() -> Vector2:
	var base := Vector2(10.0, 10.0) # same radius as the placeholder circle
	if heart_texture:
		base = heart_texture.get_size() * 0.5
	return base * Vector2(absf(heart_scale.x), absf(heart_scale.y))


func _make_heart() -> Node2D:
	var n: Node2D
	if heart_texture:
		var s := Sprite2D.new()
		s.texture = heart_texture
		n = s
	else:
		push_warning("Flowery: heart_texture is empty, using a placeholder circle")
		var poly := Polygon2D.new()
		var pts := PackedVector2Array()
		for i in 16:
			pts.append(Vector2.RIGHT.rotated(TAU * i / 16.0) * 10.0)
		poly.polygon = pts
		poly.color = Color(1.0, 0.55, 0.1)
		n = poly
	# The heart is never rotated or flipped: it always faces right (as drawn in the texture)
	n.rotation = 0.0
	n.scale = Vector2(absf(heart_scale.x), absf(heart_scale.y))
	return n


# Orange heart controls, in screen space (the screen edges are the limits):
#   arrows        move freely in all four directions, no gravity (slower while charging)
#   charge        hold to charge, release to dash right (longer hold = stronger dash)
func _move_heart(delta: float) -> void:
	if not _heart_active or _heart == null or not is_instance_valid(_heart):
		return

	var ex := _heart_extent()
	var limits := _heart_limits()
	var pos := _heart.position

	# Blink while invincible
	if _heart_iframes > 0.0:
		_heart_iframes -= delta
		_heart.visible = int(_heart_iframes * 20.0) % 2 == 0
	else:
		_heart.visible = true

	if debug_hurt_with_h and Input.is_key_pressed(KEY_H):
		hurt_heart()

	if debug_spawn_test_hazards:
		_test_hazard_timer -= delta
		if _test_hazard_timer <= 0.0:
			_test_hazard_timer = 1.4
			_spawn_test_hazard()

	_update_heart_charge(delta)

	var dir := Input.get_vector(heart_action_left, heart_action_right, heart_action_up, heart_action_down)
	var touch := _touch_stick()
	if touch != Vector2.ZERO:
		dir = touch   # phone: the stick itself, any angle, any amount
	if _heart_locked:
		dir = Vector2.ZERO # locked in place until the first lilypad is reached

	if _hopping:
		pos = _update_hop(delta, pos, dir)
	elif _dashing:
		_dash_time += delta
		if _dash_time > heart_dash_hold_time:
			_dash_speed = maxf(_dash_speed - heart_dash_decel * delta, 0.0)
		# Dashes to the right; the arrows can still steer it a little
		pos += Vector2(_dash_speed, 0.0) * delta + dir * heart_speed * get_strafe_multiplier() * heart_dash_steer * delta

		if _dash_strong:
			_afterimage_timer -= delta
			if _afterimage_timer <= 0.0:
				_afterimage_timer = 0.03
				_spawn_heart_afterimage()

		# Ends when it has slowed to a stop or hits the edge of the screen
		if _dash_speed <= 40.0 or pos.x >= limits.end.x:
			_dashing = false
			_dash_cooldown = _dash_cooldown_len
	else:
		_dash_cooldown = maxf(_dash_cooldown - delta, 0.0)
		var move_speed := heart_speed * get_strafe_multiplier()
		if _charging:
			move_speed *= lerpf(1.0, heart_charge_move_factor, _charge)
		pos += dir * move_speed * delta
		_tick_chain_reset(delta)

	# Keep it inside the screen
	pos = pos.clamp(limits.position, limits.end)
	# While jumping the heart is drawn higher than its real (ground) position; the shadow stays on the ground
	_heart.position = pos + Vector2(0.0, -_hop_lift)
	_update_hop_shadow(pos)

	# Touching a lilypad (walking or dashing into it) bounces the heart
	if not _hopping and _heart_active:
		var touched := _pad_under(pos)
		if touched != null:
			_bounce_off(touched, pos)

	# Squash and stretch settles back to normal; a jump makes the heart bigger
	_squash = _squash.lerp(Vector2.ONE, 1.0 - exp(-delta * 14.0))
	_heart.scale = Vector2(absf(heart_scale.x), absf(heart_scale.y)) * _squash * _hop_scale

	if not _hopping: # invincible while jumping
		_check_heart_hazards(pos, ex)


func _update_heart_charge(delta: float) -> void:
	var held := Input.is_action_pressed(heart_action_charge)
	var can_charge := not _dashing and not _hopping and not _heart_forced and _dash_cooldown <= 0.0

	# Every fresh press starts from zero
	if can_charge and Input.is_action_just_pressed(heart_action_charge):
		_charge = 0.0
		_charging = true
		_start_charge_sound()

	if _charging and held:
		if _charge < heart_charge_burst:
			# Quick start: closes a third of the gap every 1/30 s
			_charge += (1.0 - _charge) * (1.0 - pow(0.67, delta * 30.0))
			_charge = minf(_charge, heart_charge_burst)
		else:
			_charge = move_toward(_charge, 1.0, delta * (1.0 - heart_charge_burst) / maxf(heart_charge_time, 0.01))
		if _charge_sfx:
			_charge_sfx.pitch_scale = lerpf(0.6, 2.0, _charge)
	elif _charging:
		# Released: any charge dashes, a bigger one dashes harder
		_charging = false
		_stop_charge_sound()
		_start_heart_dash(_charge)
		_charge = 0.0

	# Tint towards the charge colour; flicker once fully charged
	var tint := Color.WHITE.lerp(heart_charge_color, _charge)
	if _charging and _charge >= 1.0 and int(Time.get_ticks_msec() / 60.0) % 2 == 0:
		tint = Color.WHITE
	_heart.self_modulate = tint


func _start_heart_dash(charge: float) -> void:
	_dismiss_dash_hint()

	_dash_strong = charge >= heart_weak_dash_threshold
	if _dash_strong:
		var t := inverse_lerp(heart_weak_dash_threshold, 1.0, charge)
		_dash_speed = lerpf(heart_dash_speed_min, heart_dash_speed_max, t)
		_squash = Vector2(1.7, 0.55)
		_play_heart_sfx(heart_dash_heavy_sound if charge > 0.7 else heart_dash_light_sound)
	else:
		_dash_speed = heart_weak_dash_speed
		_squash = Vector2(1.25, 0.85)
		_play_heart_sfx(heart_dash_light_sound)
	_dash_cooldown_len = lerpf(heart_dash_cooldown_max, heart_dash_cooldown_min, charge)
	_dash_time = 0.0
	_dashing = true
	_afterimage_timer = 0.0


func _start_charge_sound() -> void:
	_stop_charge_sound()
	if heart_charge_sound == null:
		return
	_charge_sfx = AudioStreamPlayer.new()
	_charge_sfx.stream = heart_charge_sound
	_charge_sfx.volume_db = -12.0
	_charge_sfx.bus = sfx_bus
	add_child(_charge_sfx)
	_charge_sfx.finished.connect(_charge_sfx.play) # loops even if the stream isn't set to loop
	_charge_sfx.play()


func _stop_charge_sound() -> void:
	if _charge_sfx and is_instance_valid(_charge_sfx):
		_charge_sfx.stop()
		_charge_sfx.queue_free()
	_charge_sfx = null


func _play_heart_sfx(stream: AudioStream, pitch: float = 1.0, volume_db: float = 0.0) -> void:
	if stream == null:
		return
	var p := AudioStreamPlayer.new()
	p.stream = stream
	p.pitch_scale = maxf(pitch, 0.01)
	p.volume_db = volume_db
	p.bus = sfx_bus
	add_child(p)
	p.finished.connect(p.queue_free)
	p.play()


# ---------------- TRANSITION: LILYPADS ----------------
# Creates a lilypad (also usable by future attacks). Pads live in the heart's layer, behind the heart.
func spawn_lilypad(pos: Vector2, velocity: Vector2 = Vector2.ZERO) -> HeartLilypad:
	var pad := HeartLilypad.new()
	pad.texture = lilypad_texture
	pad.modulate = lilypad_color
	var base := Vector2(140.0, 60.0)
	if lilypad_texture:
		base = lilypad_texture.get_size()
	pad.size = base * Vector2(absf(lilypad_scale.x), absf(lilypad_scale.y)) * lilypad_size_multiplier
	pad.velocity = velocity
	pad.position = pos
	_heart_layer.add_child(pad)
	_heart_layer.move_child(pad, _heart.get_index()) # behind the heart
	_lilypads.append(pad)
	return pad


# Slides the first pad in right in front of the heart and (optionally) locks the heart until it lands.
func _spawn_lilypads() -> void:
	if not lilypad_enabled:
		return
	var rect := _screen_rect()
	var y := _heart.position.y
	var count := 1 + maxi(debug_extra_lilypads, 0)
	for i in count:
		var target_x := _heart.position.x + lilypad_first_distance + lilypad_bounce_distance * i # exactly where a bounce lands, so the pads line up
		var pad := spawn_lilypad(Vector2(rect.end.x + pad_half_width() + 40.0 * i, y))
		var tw := pad.create_tween()
		tw.tween_interval(0.1 * i)
		tw.tween_property(pad, "position:x", target_x, lilypad_slide_time) \
			.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_heart_locked = lilypad_lock_heart


func pad_half_width() -> float:
	var w := 140.0
	if lilypad_texture:
		w = lilypad_texture.get_size().x
	return w * absf(lilypad_scale.x) * lilypad_size_multiplier * 0.5


# A lilypad the heart is touching (the heart's hurtbox against the pad's rectangle).
func _pad_under(pos: Vector2) -> HeartLilypad:
	_lilypads = _lilypads.filter(func(p): return is_instance_valid(p))
	var half := _heart_extent() * heart_hitbox_scale
	var heart_rect := Rect2(pos - half, half * 2.0)
	for p in _lilypads:
		if p.get_pad_rect().intersects(heart_rect):
			return p
	return null


# The heart touched a pad: the pad dips and the heart bounces forward.
func _bounce_off(pad: HeartLilypad, from: Vector2) -> void:
	_bounce_pad(pad)
	_play_heart_sfx(lilypad_jump_sound)
	_heart_locked = false
	_dashing = false
	_hopping = true
	_set_chain(lilypad_chain + 1) # this jump counts: the speeds below depend on it

	_hop_from = from # the ground position (the drawn heart is higher while jumping)
	_hop_t = 0.0
	_hop_disp = 0.0
	_hop_steer = 0.0
	_hop_air_speed = heart_speed * get_strafe_multiplier() # real up/down speed for this jump
	var speed := maxf(lilypad_hop_speed * _jump_speed_factor(), 1.0)

	var next := _find_next_pad(pad, from)
	var dist: float
	if next != null:
		# Calculated landing: the heart ends up exactly on the centre of the next pad (x axis).
		# The pad may be drifting (velocity), so its position at landing time is used.
		# Shortest allowed jump: enough time to strafe to the pad's height, plus reaction time.
		var d0 := next.position.x - from.x
		var half_h := next.size.y * 0.5
		var dy_needed := maxf(absf(next.position.y - from.y) - half_h * 0.5, 0.0) # landing anywhere on the pad's body is enough
		var dur_min := dy_needed / maxf(_hop_air_speed, 1.0) + lilypad_reaction_time
		var vx := next.velocity.x
		var dur := maxf(clampf(absf(d0) / speed, lilypad_hop_time_min, lilypad_hop_time_max), dur_min)
		for i in 4: # the duration depends on the distance, which depends on the duration: a few passes settle it
			dist = d0 + vx * dur
			dur = maxf(clampf(absf(dist) / speed, lilypad_hop_time_min, lilypad_hop_time_max), dur_min)
		dist = d0 + vx * dur
		_hop_dur = dur
	else:
		# Nothing to land on: a fixed distance in front of the pad you bounced off
		dist = pad.position.x + lilypad_bounce_distance - from.x
		_hop_dur = clampf(absf(dist) / speed, lilypad_hop_time_min, lilypad_hop_time_max)

	var land_x := from.x + dist
	if not lilypad_hold_screen_x:
		land_x = minf(land_x, _heart_limits().end.x) # the heart really travels, so the screen edge stops it
	_hop_target = Vector2(land_x, from.y) # the player strafes to the pad's height
	_squash = Vector2(0.8, 1.3)
	_afterimage_timer = 0.0


# The closest pad ahead of the one that was bounced off, within lilypad_next_pad_range.
func _find_next_pad(current: HeartLilypad, from: Vector2) -> HeartLilypad:
	_lilypads = _lilypads.filter(func(p): return is_instance_valid(p))
	var best: HeartLilypad = null
	var best_dx := INF
	for p in _lilypads:
		if p == current:
			continue
		var dx: float = p.position.x - current.position.x
		if dx < 8.0 or dx > maxf(lilypad_next_pad_range, _attack_pad_spacing + 60.0) or p.position.x <= from.x + 8.0:
			continue
		if dx < best_dx:
			best_dx = dx
			best = p
	return best


# Moves everything that is not the heart sideways (dx < 0 = left): lilypads, every hazard, the trail, the stripes.
# Anything that should react to the jumps only has to be in the group "heart_hazard".
func _shift_world(dx: float) -> void:
	if is_zero_approx(dx):
		return
	for h in get_tree().get_nodes_in_group("heart_hazard"):
		if is_instance_valid(h) and h is Node2D:
			h.global_position.x += dx
	for p in _lilypads:
		if is_instance_valid(p):
			p.position.x += dx
	for f in get_tree().get_nodes_in_group("heart_scroll"):
		if is_instance_valid(f) and f is Node2D:
			f.global_position.x += dx
	for g in get_tree().get_nodes_in_group("heart_ghost"):
		if is_instance_valid(g) and g is Node2D:
			g.position.x += dx
	for s in get_tree().get_nodes_in_group("heart_stripes"):
		if is_instance_valid(s) and s.has_method("shift"):
			s.shift(dx)


# Jump speed as a fraction of lilypad_hop_speed: slow on the first jump, faster on each consecutive one.
# The chain count the speeds go by: none when hopping doesn't speed things up
func _speed_chain() -> int:
	return lilypad_chain if lilypad_speeds_up else 0


func _jump_speed_factor() -> float:
	return minf(lilypad_first_jump_speed + lilypad_jump_speed_gain * maxf(float(_speed_chain() - 1), 0.0), lilypad_jump_speed_max)


# Walk speed multiplier: 1.0 normally, higher while the heart keeps jumping.
func get_strafe_multiplier() -> float:
	return minf(1.0 + lilypad_strafe_gain * _speed_chain(), lilypad_strafe_max)


# Moves the heart along the jump. Size follows a half sine (up, then back down); the dash trail stays on.
func _update_hop(delta: float, pos: Vector2, dir: Vector2) -> Vector2:
	_hop_t += delta / maxf(_hop_dur, 0.01)
	var t := clampf(_hop_t, 0.0, 1.0)
	pos = _hop_from.lerp(_hop_target, t)
	if lilypad_hold_screen_x:
		# The heart keeps its x; the world moves back by the distance it would have travelled
		var disp := (_hop_target.x - _hop_from.x) * t
		_shift_world(-(disp - _hop_disp))
		_hop_disp = disp
		pos.x = _hop_from.x
	if lilypad_air_strafe:
		# The heart's real strafe speed; the jump lasts long enough to reach the next pad at this speed
		_hop_steer += dir.y * _hop_air_speed * delta
		pos.y += _hop_steer # whatever the player steered by is kept, so the landing spot moves with it
	var arc := sin(PI * t)
	_hop_scale = 1.0 + lilypad_jump_scale * arc
	_hop_lift = lilypad_jump_height * arc

	_afterimage_timer -= delta
	if _afterimage_timer <= 0.0:
		_afterimage_timer = 0.03
		_spawn_heart_afterimage()

	if _hop_t >= 1.0:
		_land_hop(pos)
	return pos


func _land_hop(pos: Vector2) -> void:
	_hopping = false
	_hop_scale = 1.0
	_hop_lift = 0.0
	_squash = Vector2(1.35, 0.7)
	_play_heart_sfx(lilypad_land_sound)

	# Landed on another pad: bounce again (unless it is stuck against the screen edge)
	var moved := _hop_from.distance_to(_hop_target) > 8.0
	var next := _pad_under(pos) if moved else null
	if next != null:
		_bounce_off(next, pos)
	else:
		_dash_cooldown = lilypad_land_cooldown
		_chain_idle = lilypad_chain_grace
		_on_first_bounce_done()


# ---------------- TRANSITION: LILYPAD ATTACK ----------------
# Called whenever a bounce chain ends; only the first one starts the attack.
func _on_first_bounce_done() -> void:
	if _lily_attack_started:
		return
	_lily_attack_started = true
	if lilypad_attack_enabled:
		_run_lilypad_attack() # runs on its own (the bomb flowers follow it)
	else:
		_run_bomb_attack()


# Pushes the heart back to the left (controls off meanwhile). Used by the first lilypad push-back and by the
# deflected shots. With never_forward the heart is only ever pushed back, never forward if it is already
# further left than the push-back point.
func _pushback_heart(never_forward: bool = false) -> void:
	if _heart == null or not is_instance_valid(_heart) or _heart_forced:
		return
	_heart_forced = true
	_heart_locked = true
	_charging = false
	_charge = 0.0
	_stop_charge_sound()
	if _dashing:
		_dashing = false
		_dash_cooldown = _dash_cooldown_len
	var limits := _heart_limits()
	var target_x := clampf(_screen_rect().size.x * lilypad_pushback_x, limits.position.x, limits.end.x)
	if never_forward:
		target_x = minf(target_x, _heart.position.x)
	var tw := _heart.create_tween()
	tw.tween_property(_heart, "position:x", target_x, lilypad_pushback_time) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	await tw.finished
	if _attacks_over():
		return
	_heart_forced = false
	_heart_locked = false


func _run_lilypad_attack() -> void:
	# 1) push the heart back to the left (controls off meanwhile) and clear the intro pads
	_clear_lilypads()
	await _pushback_heart()
	if _lily_over():
		return

	# 2) the pattern, repeated
	await (Engine.get_main_loop() as SceneTree).create_timer(lilypad_attack_start_delay).timeout
	var spacing := _pattern_spacing()
	_attack_pad_spacing = spacing
	_last_pad_y = -1.0
	var prev_pad: HeartLilypad = null
	for i in lilypad_attack_count:
		var spawn_x := _screen_rect().end.x + pad_half_width() + 60.0
		var x := spawn_x
		if prev_pad != null:
			# Wait until the previous pad has moved far enough, then place the new one at EXACTLY
			# "spacing" from it. Spacing is measured from the previous pad, not from a timer, so every
			# pad + cacti combo is the same distance from the next whatever the jumps do to the scroll.
			while is_instance_valid(prev_pad) and prev_pad.position.x + spacing > spawn_x:
				await (Engine.get_main_loop() as SceneTree).process_frame
				if _lily_over():
					return
			if is_instance_valid(prev_pad):
				x = prev_pad.position.x + spacing
		if _lily_over():
			return
		prev_pad = _spawn_lilypad_pattern(spacing, x)

	# 3) once the last combo has gone by, the next attack
	while is_instance_valid(prev_pad):
		await (Engine.get_main_loop() as SceneTree).process_frame
		if _lily_over():
			return
	_attack_pad_spacing = 0.0
	await _run_bomb_attack()


# Distance from one pad's centre to the next pad's centre: half a pad, the gap, the cactus rows,
# the landing margin, then half of the next pad.
func _pattern_spacing() -> float:
	var rows := maxi(lilypad_attack_cactus_rows, 0)
	var cacti := rows * lilypad_attack_cactus_width + maxi(rows - 1, 0) * lilypad_attack_cactus_gap
	return pad_half_width() + lilypad_attack_pad_gap + cacti + lilypad_attack_landing_margin + pad_half_width()


# How far up or down the next pad may be from this one so the heart can strafe there in time.
# Uses the same numbers as the jump itself (jump speed and strafe speed for the chain it is likely to be at,
# the drifting of the pads, the reaction time) and keeps a safety margin.
func _max_pad_dy(spacing: float) -> float:
	var chain := lilypad_chain + 2 if lilypad_speeds_up else 0 # chain count when the heart jumps off the previous pad (worst case: later = shorter jumps)
	var factor := minf(lilypad_first_jump_speed + lilypad_jump_speed_gain * float(maxi(chain - 1, 0)), lilypad_jump_speed_max)
	var jump_speed := maxf(lilypad_hop_speed * factor, 1.0)
	var strafe := heart_speed * minf(1.0 + lilypad_strafe_gain * float(chain), lilypad_strafe_max)
	var vx := -lilypad_attack_speed
	# The heart lands in the middle of a pad, so the next pad is "spacing" away when it jumps again
	var dur := clampf(spacing / jump_speed, lilypad_hop_time_min, lilypad_hop_time_max)
	for i in 4:
		var dist := spacing + vx * dur
		dur = clampf(absf(dist) / jump_speed, lilypad_hop_time_min, lilypad_hop_time_max)
	return maxf(strafe * (dur - lilypad_reaction_time) * lilypad_attack_reach_safety, 0.0)


# One lilypad followed by rows of cacti, all drifting left together.
func _spawn_lilypad_pattern(spacing: float, x: float) -> HeartLilypad:
	var rect := _screen_rect()
	var limits := _heart_limits()
	var vel := Vector2(-lilypad_attack_speed, 0.0)

	# Height: random inside the allowed band, but never further from the previous pad than the heart can strafe
	var y_low := lerpf(limits.position.y, limits.end.y, minf(lilypad_attack_pad_y_min, lilypad_attack_pad_y_max))
	var y_high := lerpf(limits.position.y, limits.end.y, maxf(lilypad_attack_pad_y_min, lilypad_attack_pad_y_max))
	if _last_pad_y >= 0.0:
		var dy := _max_pad_dy(spacing)
		y_low = maxf(y_low, _last_pad_y - dy)
		y_high = minf(y_high, _last_pad_y + dy)
		if y_low > y_high: # the band and the reach don't overlap: stay as close to the previous pad as the band allows
			y_low = clampf(_last_pad_y, lerpf(limits.position.y, limits.end.y, minf(lilypad_attack_pad_y_min, lilypad_attack_pad_y_max)), lerpf(limits.position.y, limits.end.y, maxf(lilypad_attack_pad_y_min, lilypad_attack_pad_y_max)))
			y_high = y_low
	var y := randf_range(y_low, y_high)
	_last_pad_y = y
	var pad_half := pad_half_width()
	var pad := spawn_lilypad(Vector2(x, y), vel)

	# The cacti are the ones from the wall attack: same texture, full height of the screen
	var w := lilypad_attack_cactus_width
	var first_x := x + pad_half + lilypad_attack_pad_gap + w * 0.5
	for i in lilypad_attack_cactus_rows:
		var cactus := HeartHazard.new()
		cactus.blue = false
		cactus.size = Vector2(w, rect.size.y + lilypad_attack_cactus_extra_height)
		cactus.velocity = vel
		cactus.texture = jarona3HurtTexture
		cactus.tile = jarona3ArtMode == WallArt.TILE
		cactus.position = Vector2(first_x + (w + lilypad_attack_cactus_gap) * i, rect.size.y * 0.5)
		_heart_layer.add_child(cactus)
		_heart_layer.move_child(cactus, _heart.get_index()) # behind the heart
	return pad


# ---------------- TRANSITION: ATTACK CHAIN + BOMB FLOWERS ----------------
# The attacks after the lilypads, one after the other:
#   attack 2  the bomb flowers
#   attack 3  the word walls
#   attack 4  the straight shots (right to left, faster and faster)
#   attack 5  the rising bullets
#   finale    voice line, lunge, clash + timing meter, knockback, video, white, then phase1_finished
# Each one starts once the one before it is completely over. Add the next part at the end of this list.
func _run_bomb_attack() -> void:
	if _online():
		if not _out:
			_my_ready = 0 # wait for the others, then the host starts it for everyone
		return
	await _bomb_flowers_sequence()
	await _run_word_attack()
	await _run_ricochet_attack()
	await _run_rising_attack()
	await _attacks_finished()


func _bomb_flowers_sequence() -> void:
	if not bomb_enabled:
		return
	await get_tree().create_timer(bomb_start_delay).timeout
	var interval := bomb_first_interval
	var fuse := bomb_fuse
	var proj_speed := bomb_projectile_speed
	var bullet_speed := bomb_bullet_speed
	var last_y := -1.0
	var count := maxi(bomb_flower_count, 0)
	for i in count:
		if _attacks_over():
			return
		var y := _bomb_random_y()
		for attempt in 8: # not at the same height as the last flower
			if last_y < 0.0 or absf(y - last_y) >= bomb_min_y_gap:
				break
			y = _bomb_random_y()
		last_y = y
		# The burst is turned half a step more each time, so consecutive bursts leave different gaps
		var angle_offset := float(i) * TAU / float(maxi(bomb_bullet_count, 1)) * 0.5
		_run_bomb_flower(y, fuse, proj_speed, bullet_speed, angle_offset) # runs on its own
		if i < count - 1:
			await (Engine.get_main_loop() as SceneTree).create_timer(interval).timeout
		# Faster and faster
		interval = maxf(interval * bomb_interval_factor, bomb_min_interval)
		fuse = maxf(fuse * bomb_fuse_factor, bomb_min_fuse)
		proj_speed *= bomb_projectile_speed_gain
		bullet_speed *= bomb_bullet_speed_gain
	# Done once the last flower has exploded
	while _bomb_flowers_alive > 0:
		await (Engine.get_main_loop() as SceneTree).process_frame
		if _attacks_over():
			return


func _bomb_random_y() -> float:
	var limits := _heart_limits()
	return _srng.randf_range(
		lerpf(limits.position.y, limits.end.y, minf(bomb_y_min, bomb_y_max)),
		lerpf(limits.position.y, limits.end.y, maxf(bomb_y_min, bomb_y_max)))


# One flower: it appears, waits, gets hit by a projectile and bursts.
func _run_bomb_flower(y: float, fuse: float, proj_speed: float, bullet_speed: float, angle_offset: float) -> void:
	_bomb_flowers_alive += 1
	await _bomb_flower_body(y, fuse, proj_speed, bullet_speed, angle_offset)
	_bomb_flowers_alive -= 1


func _bomb_flower_body(y: float, fuse: float, proj_speed: float, bullet_speed: float, angle_offset: float) -> void:
	var rect := _screen_rect()
	var flower := _make_art(bomb_flower_texture, bomb_flower_scale, 44.0, Color(1.0, 0.55, 0.8))
	flower.position = Vector2(rect.end.x - bomb_flower_margin, y)
	flower.add_to_group("heart_scroll") # scrolls with the lilypad jumps, like everything else
	var base_scale := flower.scale
	flower.scale = base_scale * 0.3
	flower.modulate.a = 0.0
	var pop := flower.create_tween().set_parallel(true)
	pop.tween_property(flower, "modulate:a", 1.0, 0.25)
	pop.tween_property(flower, "scale", base_scale, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

	# Reticle on top of the flower; it closes in (and can turn) while the fuse burns
	var reticle := _make_art(bomb_reticle_texture, bomb_reticle_scale, 60.0, Color(1.0, 0.2, 0.3))
	reticle.ring = true
	reticle.position = flower.position
	reticle.add_to_group("heart_scroll")
	var reticle_scale := reticle.scale
	reticle.scale = reticle_scale * maxf(bomb_reticle_close_in, 0.01)
	reticle.modulate.a = 0.0
	var rt := reticle.create_tween().set_parallel(true)
	rt.tween_property(reticle, "modulate:a", 1.0, 0.2)
	rt.tween_property(reticle, "scale", reticle_scale, fuse).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	if not is_zero_approx(bomb_reticle_spin):
		rt.tween_property(reticle, "rotation", bomb_reticle_spin * fuse, fuse)

	# The tick sound repeats faster and faster until it is time to shoot
	var elapsed := 0.0
	while elapsed < fuse:
		if not is_instance_valid(flower):
			if is_instance_valid(reticle):
				reticle.queue_free()
			return
		var progress := elapsed / maxf(fuse, 0.01)
		_play_heart_sfx(bomb_tick_sound, lerpf(bomb_tick_start_pitch, bomb_tick_end_pitch, progress), bullet_sfx_db)
		var wait := lerpf(bomb_tick_start_interval, bomb_tick_end_interval, progress)
		wait = minf(maxf(wait, 0.02), fuse - elapsed) # never longer than what is left of the fuse
		await get_tree().create_timer(wait).timeout
		elapsed += wait
	if not is_instance_valid(flower):
		if is_instance_valid(reticle):
			reticle.queue_free()
		return

	# The noise, then the projectile flies in from outside the screen
	_play_heart_sfx(bomb_launch_sound, 1.0, bullet_sfx_db)
	var from := _ray_to_screen_edge(flower.position, bomb_projectile_from, rect) + bomb_projectile_from.normalized() * 60.0
	var proj := _make_art(bomb_projectile_texture, bomb_projectile_scale, 12.0, Color(1.0, 0.9, 0.3))
	proj.position = from
	proj.rotation = (flower.position - from).angle()
	var flight := proj.create_tween()
	flight.tween_property(proj, "position", flower.position, from.distance_to(flower.position) / maxf(proj_speed, 1.0))
	await flight.finished
	if is_instance_valid(proj):
		proj.queue_free()
	if is_instance_valid(reticle):
		reticle.queue_free()
	if not is_instance_valid(flower):
		return
	_explode_flower(flower, bullet_speed, angle_offset)


# The flower disappears and bomb_bullet_count spinning bullets fly out of it in a circle.
func _explode_flower(flower: Node2D, bullet_speed: float, angle_offset: float) -> void:
	var pos := flower.position
	flower.queue_free()
	_play_heart_sfx(bomb_explode_sound, 1.0, bomb_explode_volume_db + bullet_sfx_db)
	var count := maxi(bomb_bullet_count, 1)
	var bounds := _screen_rect().grow(260.0)
	var rng := _srng
	if _online(): # its own seed, so the order flowers burst in doesn't matter
		rng = RandomNumberGenerator.new()
		rng.seed = hash([_shared_seed, snappedf(angle_offset, 0.001)])
	for k in count:
		var b := HeartBullet.new()
		b.blue = rng.randf() < bomb_blue_chance
		b.blue_color = bomb_blue_color
		b.texture = bomb_bullet_texture
		if b.blue and bomb_bullet_blue_texture:
			b.texture = bomb_bullet_blue_texture
		elif b.blue:
			b.self_modulate = bomb_blue_color # no blue texture: the normal one, tinted
		if b.texture:
			b.scale = bomb_bullet_scale
		b.hit_size = bomb_bullet_hit_size
		b.velocity = Vector2.from_angle(angle_offset + TAU * float(k) / float(count)) * bullet_speed
		b.spin = bomb_bullet_spin
		b.bounds = bounds
		b.position = pos
		_heart_layer.add_child(b)
		_heart_layer.move_child(b, _heart.get_index()) # behind the heart


# A texture (or a plain circle if none is set) in the heart's layer, behind the heart.
func _make_art(tex: Texture2D, tex_scale: Vector2, fallback_radius: float, fallback_color: Color) -> HeartArt:
	var a := HeartArt.new()
	a.texture = tex
	a.fallback_radius = fallback_radius
	a.fallback_color = fallback_color
	if tex:
		a.scale = tex_scale
	_heart_layer.add_child(a)
	_heart_layer.move_child(a, _heart.get_index())
	return a


# Where a line from "from" going in direction "dir" leaves the screen.
func _ray_to_screen_edge(from: Vector2, dir: Vector2, rect: Rect2) -> Vector2:
	var d := dir.normalized()
	if d == Vector2.ZERO:
		d = Vector2.UP
	var t := INF
	if d.x > 0.0:
		t = minf(t, (rect.end.x - from.x) / d.x)
	elif d.x < 0.0:
		t = minf(t, (rect.position.x - from.x) / d.x)
	if d.y > 0.0:
		t = minf(t, (rect.end.y - from.y) / d.y)
	elif d.y < 0.0:
		t = minf(t, (rect.position.y - from.y) / d.y)
	return from + d * maxf(t, 0.0)


# ---------------- TRANSITION: WORD WALLS ----------------
func _run_word_attack() -> void:
	if not word_attack_enabled or word_list.is_empty():
		return
	if _attacks_over():
		return
	await get_tree().create_timer(word_start_delay).timeout
	var widest := _word_lane_width()
	var prev: HeartWordWall = null
	for i in maxi(word_wall_count, 0):
		var spawn_x := _screen_rect().end.x + widest * 0.5 + 60.0
		var x := spawn_x
		if prev != null:
			# Same idea as the lilypads: each column is placed exactly "spacing" after the one before
			while is_instance_valid(prev) and prev.get_x() + word_wall_spacing > spawn_x:
				await (Engine.get_main_loop() as SceneTree).process_frame
				if _attacks_over():
					return
			if is_instance_valid(prev):
				x = prev.get_x() + word_wall_spacing
		if _attacks_over():
			return
		prev = _spawn_word_wall(i, x, widest)

	# The attack is over once the last column has gone by
	while is_instance_valid(prev):
		await (Engine.get_main_loop() as SceneTree).process_frame
		if _attacks_over():
			return


func _word_font() -> Font:
	return word_font if word_font else ThemeDB.fallback_font


func _widest_word() -> float:
	var f := _word_font()
	var w := 10.0
	for t in word_list:
		w = maxf(w, f.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, word_font_size).x)
	return w


# True when the words are turned a quarter (90 / 270 degrees): their length then runs up and down.
func _words_sideways() -> bool:
	return int(round(word_rotation_degrees / 90.0)) % 2 != 0


# How wide (x) a lane is, and how long (y) its longest word is.
func _word_lane_width() -> float:
	return _word_font().get_height(word_font_size) if _words_sideways() else _widest_word()


func _word_longest() -> float:
	return _widest_word() if _words_sideways() else _word_font().get_height(word_font_size)


func _spawn_word_wall(index: int, x: float, lane_width: float) -> HeartWordWall:
	var rect := _screen_rect()
	var f := _word_font()
	var gap := maxf(word_wall_gap, 0.0)
	var longest := _word_longest()
	var sideways := _words_sideways()

	var wall := HeartWordWall.new()
	wall.position = Vector2(x, 0.0)
	wall.speed = word_wall_speed
	wall.top = -(longest + gap)
	wall.scroll_speed = word_scroll_speed
	wall.move_time = word_scroll_move_time
	wall.pause_time = word_scroll_pause_time
	wall.reverses = word_scroll_reverses
	wall.dir = 1.0 if index % 2 == 0 else -1.0 # neighbouring lanes scroll in opposite directions
	wall.free_x = -lane_width - 100.0
	_heart_layer.add_child(wall)
	_heart_layer.move_child(wall, _heart.get_index()) # behind the heart

	# Words end to end with the gap between them, until the loop is longer than the screen
	var need := rect.size.y + 2.0 * (longest + gap)
	var total := 0.0
	var last := ""
	while total < need:
		var text: String = word_list[_srng.randi() % word_list.size()]
		if word_list.size() > 1:
			while text == last: # not the same word twice in a row
				text = word_list[_srng.randi() % word_list.size()]
		last = text
		var ts := f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, word_font_size)
		var w := HeartWord.new()
		w.text = text
		w.font = word_font
		w.font_size = word_font_size
		w.rotation = deg_to_rad(word_rotation_degrees)
		w.blue = _srng.randf() < word_blue_chance
		w.color = word_blue_color if w.blue else word_color
		w.size = Vector2(ts.y, ts.x) if sideways else ts # the hitbox is the box the text fills on screen
		wall.add_child(w)
		wall.words.append(w)
		wall.offsets.append(total + w.size.y * 0.5)
		total += w.size.y + gap
	wall.span = total
	wall.scroll = _srng.randf() * total # so neighbouring lanes don't line up
	for i in wall.words.size():
		wall.words[i].position = Vector2(0.0, wall.top + fposmod(wall.offsets[i] + wall.scroll, wall.span))
	return wall


# ---------------- TRANSITION: STRAIGHT SHOTS (the "ricochet" attack) ----------------
# Attack 4: blue projectiles, each one faster than the last. Every shot comes in from just outside the far right edge of
# the screen and flies in a straight line to the far left edge: no bouncing, no homing. If a shot hits the heart it
# carries on to the left (see _check_heart_hazards); if the heart dashes into it, it is deflected and flies off to the
# right (see _deflect_ricochet).
func _run_ricochet_attack() -> void:
	if not ricochet_enabled:
		return
	if _attacks_over():
		return
	await get_tree().create_timer(ricochet_start_delay).timeout
	var interval := ricochet_first_interval
	var speed := ricochet_start_speed
	var count := maxi(ricochet_count, 0)
	for i in count:
		if _attacks_over():
			return
		_spawn_ricochet(speed)
		if i < count - 1:
			await (Engine.get_main_loop() as SceneTree).create_timer(interval).timeout
		# Faster and faster
		interval = maxf(interval * ricochet_interval_factor, ricochet_min_interval)
		speed = minf(speed * ricochet_speed_gain, ricochet_max_speed)

	# The attack is over once every shot has left the screen
	while not (Engine.get_main_loop() as SceneTree).get_nodes_in_group("heart_ricochet").is_empty():
		await (Engine.get_main_loop() as SceneTree).process_frame
		if _attacks_over():
			return


# One shot: it appears just outside the RIGHT edge of the screen, at a random height, and flies straight to the left.
func _spawn_ricochet(speed: float) -> void:
	var rect := _screen_rect()
	var y_lo := rect.size.y * minf(ricochet_spawn_y_min, ricochet_spawn_y_max)
	var y_hi := rect.size.y * maxf(ricochet_spawn_y_min, ricochet_spawn_y_max)

	var r := HeartRicochet.new()
	r.texture = ricochet_texture
	if ricochet_texture:
		r.scale = ricochet_scale
	r.hit_size = ricochet_hit_size
	r.color = ricochet_color
	r.velocity = Vector2.LEFT * speed
	r.bounds = rect.grow(400.0)
	r.position = Vector2(rect.end.x + 60.0, _srng.randf_range(y_lo, y_hi))
	_heart_layer.add_child(r)
	_heart_layer.move_child(r, _heart.get_index()) # behind the heart


# A dash hit a shot: it flies off to the right and the heart is pushed back (like the first lilypad
# landing, but never forward). No reward: the shot is not broken.
func _deflect_ricochet(h: Node) -> void:
	if h.has_method("fly_off"):
		h.fly_off(ricochet_flyoff_direction, ricochet_flyoff_speed)
	_play_heart_sfx(ricochet_deflect_sound, 1.0, bullet_sfx_db)
	_pushback_heart(true) # runs on its own


# ---------------- TRANSITION: RISING BULLETS ----------------
# Attack 5: rows of bullets rise from below the screen. The bullets of a row scroll horizontally in pulses;
# neighbouring rows go opposite ways.
func _run_rising_attack() -> void:
	if not rise_enabled:
		return
	if _attacks_over():
		return
	await get_tree().create_timer(rise_start_delay).timeout
	var prev: HeartRiseRow = null
	for i in maxi(rise_row_count, 0):
		var spawn_y := _screen_rect().end.y + rise_bullet_hit_size.y * 0.5 + 60.0
		var y := spawn_y
		if prev != null:
			# Same idea as the word walls: each row is placed exactly "spacing" after the one before
			while is_instance_valid(prev) and prev.position.y + rise_row_spacing > spawn_y:
				await (Engine.get_main_loop() as SceneTree).process_frame
				if _attacks_over():
					return
			if is_instance_valid(prev):
				y = prev.position.y + rise_row_spacing
		if _attacks_over():
			return
		prev = _spawn_rise_row(i, y)

	# The attack is over once the last row has gone by
	while is_instance_valid(prev):
		await (Engine.get_main_loop() as SceneTree).process_frame
		if _attacks_over():
			return


func _spawn_rise_row(index: int, y: float) -> HeartRiseRow:
	var rect := _screen_rect()
	var w := maxf(rise_bullet_hit_size.x, 1.0)
	var slot := w + maxf(rise_bullet_gap, 0.0) # the room one bullet takes along the row

	var row := HeartRiseRow.new()
	row.position = Vector2(0.0, y)
	row.speed = rise_speed
	row.left = -slot
	row.scroll_speed = rise_scroll_speed
	row.move_time = rise_scroll_move_time
	row.pause_time = rise_scroll_pause_time
	row.reverses = rise_scroll_reverses
	row.dir = 1.0 if index % 2 == 0 else -1.0 # neighbouring rows scroll in opposite directions
	row.free_y = -rise_bullet_hit_size.y - 100.0
	_heart_layer.add_child(row)
	_heart_layer.move_child(row, _heart.get_index()) # behind the heart

	# Bullets side by side with the gap between them, until the loop is longer than the screen
	var count := maxi(ceili((rect.size.x + 2.0 * slot) / slot), 1)
	for k in count:
		var b := HeartRiseBullet.new()
		b.blue = _srng.randf() < rise_blue_chance
		b.blue_color = rise_blue_color
		b.hit_size = rise_bullet_hit_size
		b.texture = rise_bullet_texture
		if b.blue and rise_bullet_blue_texture:
			b.texture = rise_bullet_blue_texture
		elif b.blue:
			b.self_modulate = rise_blue_color # no blue texture: the normal one, tinted
		if b.texture:
			b.scale = rise_bullet_scale
		row.add_child(b)
		row.items.append(b)
		row.offsets.append(float(k) * slot + w * 0.5)
	row.span = float(count) * slot
	row.scroll = _srng.randf() * row.span # so neighbouring rows don't line up
	for i in row.items.size():
		row.items[i].position = Vector2(row.left + fposmod(row.offsets[i] + row.scroll, row.span), 0.0)
	return row


# ---------------- TRANSITION: FINALE ----------------
# After the last attack:
#   1) Flowery slides in from the right, says his line, then lunges at the heart (the heart is frozen and
#      can't be hurt from the lunge on)
#   2) impact: the music and lyrics fade out, the heart is swapped for the character's spindash animation and
#      the two shake. The camera zooms in on them (they fill the top part of the screen); a timing meter and a
#      "Press Z" prompt appear in the bottom part and the player presses Z as the marker passes the centre
#   3) rings by how close the press was to the centre
#   4) he is knocked away: he drifts for finale_drift_time seconds and stops at the centre of the screen, while
#      the camera zooms back out to normal. Then the "camera" follows him while the character is left behind.
#      Towards the end of the drift the video (paused on its first frame) slides in from the right like wind,
#      slowing down with him, while the speed lines fade out.
#   5) once he has stopped and the video covers the whole frame: it plays, and in its last moments the screen
#      quickly fades to white.
# Then the fight ends (finale_ends_fight on) or phase1_finished is emitted (off). _finish_phase1() ALWAYS runs at the
# end, even when the finale is turned off or stops early, so the level never waits forever.
func _finale_alive() -> bool:
	return is_inside_tree() and _heart != null and is_instance_valid(_heart)


# Runs the finale and then always finishes phase 1.
func _run_finale() -> void:
	await _run_finale_body()
	_finish_phase1()


# The finale is over. With finale_ends_fight on, the fight ends here (see _end_fight_after_finale).
# Otherwise: give the players back and tell the level generator to load phase 2.
# phase 2 gets phase2_health_fraction of phase 1's max health as its full bar.
func _finish_phase1() -> void:
	if _phase1_done or not is_inside_tree():
		return
	_phase1_done = true
	_speed_lines_on = false
	if finale_ends_fight:
		_end_fight_after_finale() # runs on its own
		return
	_unfreeze_players() # input back on, audio back, no more pinning
	phase1_finished.emit(maxi(ceili(max_health * phase2_health_fraction), 1))


# Ends the fight at the end of the finale, the same way _die() ends it for the other bosses (tricks, defeated, end,
# queue_free), but without the falling animation: he is already gone. The screen is white at this point, so
# everything is cleared away underneath it and the white then fades out to reveal the level.
func _end_fight_after_finale() -> void:
	state = State.DYING
	_attack_token += 1
	_heart_active = false
	timer.stop()
	voice_player.stop()
	_clear_hitboxes()
	attack_box.set_deferred("monitoring", false)
	if _active_tween and _active_tween.is_valid():
		_active_tween.kill()
	_end_lunge()
	_stop_charge_sound()
	_unfreeze_players() # input back on, audio back, no more pinning
	_restore_lyrics_layer() # the lyrics label goes back to where it was
	GlobalCanvasLayer.tricks += 10 # same reward as the other bosses

	# Everything the transition built, cleared under the white
	var white: ColorRect = _finale_white if (_finale_white != null and is_instance_valid(_finale_white)) else null
	if _wipe_layer != null and is_instance_valid(_wipe_layer):
		_wipe_layer.queue_free()
	if _heart_layer != null and is_instance_valid(_heart_layer):
		for c in _heart_layer.get_children():
			if c != white:
				c.queue_free()
	sprite.visible = false

	if white != null and finale_end_fade > 0.0:
		var tw := white.create_tween()
		tw.tween_property(white, "modulate:a", 0.0, finale_end_fade)
		await tw.finished
		if not is_inside_tree():
			return

	defeated.emit()
	end.emit()
	queue_free()


func _run_finale_body() -> void:
	if not finale_enabled or not _finale_alive():
		return
	_dismiss_dash_hint()
	var rect := _screen_rect()

	# 1) he waits OFF SCREEN to the right, so nothing of him shows while he talks
	var boss := _make_finale_boss()
	_heart_layer.add_child(boss)
	var off_x := rect.end.x + _visual_half_width(boss) + finale_offscreen_margin
	boss.position = Vector2(off_x, _heart.position.y)

	# ...says his line (the stream's length is used, so a missing line can't freeze the fight)...
	voice_player.stop()
	if finale_voice:
		voice_player.stream = finale_voice
		voice_player.play()
		await get_tree().create_timer(finale_voice.get_length()).timeout
	else:
		await (Engine.get_main_loop() as SceneTree).create_timer(finale_voice_pause).timeout
	if not _finale_alive():
		return

	# ...and lunges at the heart straight from off screen. From here the heart is frozen and safe.
	_finale_started = true
	_heart_forced = true
	_heart_locked = true
	_charging = false
	_charge = 0.0
	_dashing = false
	_stop_charge_sound()
	var heart_pos := _heart.position
	var clash_pos := Vector2(minf(heart_pos.x + finale_clash_gap, rect.end.x - 40.0), heart_pos.y)
	boss.position = Vector2(off_x, heart_pos.y) # at the heart's height (still off screen), so the lunge is a straight line
	var lunge := boss.create_tween().set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_IN)
	lunge.tween_property(boss, "position", clash_pos, finale_lunge_time)
	await lunge.finished
	if not _finale_alive():
		return

	# 2) impact: music and lyrics fade out, heart -> the character's ball, shake
	_heart_active = false # stops the heart's movement and blinking
	if lyrics:
		lyrics.stop(finale_music_fade)
	_play_heart_sfx(finale_clash_sound)
	var clasher: Node2D = _make_spindash_visual()
	if clasher != null:
		_heart.visible = false
		clasher.position = heart_pos
		_heart_layer.add_child(clasher)
	else:
		clasher = _heart # no animation found: the heart itself clashes

	# Zoom in on the two first, then shake (the shake bases are taken after the zoom)
	if finale_zoom_enabled:
		await _finale_zoom_in(boss, clasher)
		if not _finale_alive():
			return
	_start_clash_shake([boss, clasher])

	# The timing meter: in the bottom part of the screen when zoomed, otherwise centred below the two
	var meter_center := Vector2((heart_pos.x + clash_pos.x) * 0.5, maxf(heart_pos.y, clash_pos.y) + finale_meter_offset_y)
	if finale_zoom_enabled:
		meter_center = Vector2(rect.size.x * 0.5, rect.size.y * finale_meter_screen_y)
	var closeness := await _finale_timing_meter(meter_center) # returns the moment Z is pressed
	if not _finale_alive():
		return

	# 3) rings by how close the press was to the centre
	var rings := roundi(lerpf(float(finale_rings_min), float(finale_rings_max), pow(closeness, maxf(finale_closeness_curve, 0.01))))
	if rings > 0:
		Test.rings += rings
		_play_heart_sfx(heart_break_ring_sound)

	# 4) the press: the character dashes onto him, then he is shot off with the camera following him
	_stop_clash_shake()
	await _finale_hit(boss, clasher)
	if not _finale_alive():
		return
	await _finale_shoot_off(boss, clasher)
	if not _finale_alive():
		return
	if clasher == _heart:
		clasher.visible = false
	else:
		if is_instance_valid(clasher):   # (may be gone already)
			clasher.queue_free()

	# 5) he has stopped and the video covers the frame: it plays, then a quick fade to white
	await _finale_video_and_white()
	# (phase1_finished is emitted by _finish_phase1(), which _run_finale() calls when this returns)


# The video for the finale. It is added NOW (when the knockback starts), off the right edge of the screen, and
# played for a moment so its first frame gets decoded, then paused on that frame (muted until it really plays).
# This is why no separate picture of the first frame is needed. It sits at the very bottom of the heart's layer:
# behind him, behind the speed lines (those are kept above it).
func _prepare_finale_video() -> void:
	_finale_video = null
	_finale_video_ready = false
	if finale_video == null:
		return
	var rect := _screen_rect()
	var video := VideoStreamPlayer.new()
	video.stream = finale_video
	video.autoplay = false
	video.loop = false
	video.expand = true # stretched over the whole frame
	video.volume_db = -80.0 # silent while it is only showing its first frame
	video.mouse_filter = Control.MOUSE_FILTER_IGNORE
	video.size = rect.size
	video.position = Vector2(rect.end.x, 0.0) # parked off screen to the right
	_heart_layer.add_child(video)
	_heart_layer.move_child(video, 0)
	_finale_video = video

	# A paused player that never ran shows nothing, so it runs for two frames (silently), then stops on the frame
	video.play()
	await get_tree().process_frame
	await (Engine.get_main_loop() as SceneTree).process_frame
	if is_instance_valid(video):
		video.paused = true
	_finale_video_ready = true


# After the drift: the video (already covering the frame, paused on its first frame) plays, then white.
# Layer order on the heart's layer: video (bottom), everything else (him), then the white on top.
func _finale_video_and_white() -> void:
	if not _finale_alive():
		return
	var rect := _screen_rect()
	_speed_lines_on = false # the camera has stopped following him
	_lines_strength = 0.0

	# The white that fades in over everything (added now so it sits above him; the video is underneath)
	var white := ColorRect.new()
	white.color = Color.WHITE
	white.mouse_filter = Control.MOUSE_FILTER_IGNORE
	white.position = rect.position
	white.size = rect.size
	white.modulate.a = 0.0
	_heart_layer.add_child(white)
	_finale_white = white
	var white_tween: Tween = null

	var video: VideoStreamPlayer = _finale_video if (_finale_video != null and is_instance_valid(_finale_video)) else null
	if video != null:
		# Make sure its first frame is ready (it normally has been for seconds by now)
		while not _finale_video_ready:
			await get_tree().process_frame
			if not _finale_alive():
				return
		video.position = Vector2.ZERO # exactly covering the frame, whatever the slide left it at

		if finale_video_start_delay > 0.0:
			await (Engine.get_main_loop() as SceneTree).create_timer(finale_video_start_delay).timeout
			if not _finale_alive() or not is_instance_valid(video):
				return

		# Now it plays for real, from the frame it was paused on
		video.volume_db = finale_video_volume_db
		video.paused = false
		await (Engine.get_main_loop() as SceneTree).process_frame

		# Length of the video: typed in, or asked from the stream (Theora can't report it, so this is usually 0)
		var length := finale_video_length
		if length <= 0.0 and is_instance_valid(video):
			length = video.get_stream_length()
		var fade := maxf(finale_white_fade_time, 0.01)

		# is_playing() turns false when the video reaches its end. A time limit stops it from waiting
		# forever if that never happens.
		var waited := 0.0
		var max_wait := (length + 3.0) if length > 0.0 else 600.0
		while _finale_alive() and is_instance_valid(video) and video.is_playing():
			waited += get_process_delta_time()
			if waited > max_wait:
				break
			# The white fade starts so that it ends together with the video
			if white_tween == null and length > 0.0 and video.get_stream_position() >= length - fade:
				white_tween = _start_white_fade(white, fade)
			await (Engine.get_main_loop() as SceneTree).process_frame
		if not _finale_alive():
			return

	# No length known (or no video): the fade starts now, after the video
	if white_tween == null:
		white_tween = _start_white_fade(white, maxf(finale_white_fade_time, 0.01))
	if white_tween.is_running():
		await white_tween.finished


func _start_white_fade(white: ColorRect, time: float) -> Tween:
	var wt := white.create_tween()
	wt.tween_property(white, "modulate:a", 1.0, time)
	return wt


# Flowery's visual in the finale: finale_boss_texture, or a copy of his normal sprite (its current frame).
func _make_finale_boss() -> Sprite2D:
	var s := Sprite2D.new()
	if finale_boss_texture:
		s.texture = finale_boss_texture
		s.scale = finale_boss_scale
	else:
		s.texture = sprite.texture
		s.hframes = sprite.hframes
		s.vframes = sprite.vframes
		s.frame = sprite.frame
		s.region_enabled = sprite.region_enabled
		s.region_rect = sprite.region_rect
		s.centered = sprite.centered
		s.offset = sprite.offset
		s.scale = sprite.global_scale.abs()
	s.flip_h = finale_boss_flip
	return s


func _visual_half_width(s: Sprite2D) -> float:
	var w := 200.0
	if s.texture:
		w = s.texture.get_width() / float(maxi(s.hframes, 1)) * absf(s.scale.x)
	return w * 0.5


# Swaps the heart for the player character playing its "ball" animation.
# The player's sprites are Sprite2D nodes driven by an AnimationPlayer, so the nodes that the animation
# animates are duplicated onto a holder together with a copy of the animation (looping).
# finale_spindash_frames (an AnimatedSprite2D SpriteFrames) still works as an override.
func _make_spindash_visual() -> Node2D:
	if finale_spindash_frames != null and finale_spindash_frames.has_animation(finale_spindash_anim):
		var af := AnimatedSprite2D.new()
		af.sprite_frames = finale_spindash_frames
		af.scale = finale_spindash_scale
		af.animation = finale_spindash_anim
		af.play(finale_spindash_anim)
		return af

	var player: Node = _finale_player()
	if player == null:
		return null

	# Find the AnimationPlayer that has the animation (case-insensitive, any library)
	var src_ap: AnimationPlayer = null
	var src_anim: Animation = null
	var seen: Array[String] = []
	for n in player.find_children("*", "AnimationPlayer", true, false):
		var ap := n as AnimationPlayer
		for full_name in ap.get_animation_list():
			seen.append(String(full_name))
			var short := String(full_name).get_slice("/", String(full_name).get_slice_count("/") - 1)
			if short.to_lower() == String(finale_spindash_anim).to_lower():
				src_ap = ap
				src_anim = ap.get_animation(full_name)
				break
		if src_ap != null:
			break
	if src_ap == null:
		push_warning("Flowery: no '%s' animation found on the player's AnimationPlayers. Found: %s" % [finale_spindash_anim, seen])
		return null

	# The node the animation's track paths start from
	var root: Node = src_ap.get_node_or_null(src_ap.root_node)
	if root == null:
		root = src_ap.get_parent()

	var holder := Node2D.new()
	var root_scale := Vector2.ONE
	if root is Node2D:
		root_scale = (root as Node2D).global_scale.abs() # same on-screen size as the real character
	holder.scale = root_scale * finale_spindash_scale

	var anim := src_anim.duplicate() as Animation
	anim.loop_mode = Animation.LOOP_LINEAR
	var copies := {}
	for i in range(anim.get_track_count() - 1, -1, -1):
		var path := anim.track_get_path(i)
		var top := ""
		if path.get_name_count() > 0:
			top = String(path.get_name(0))
		var target: Node = null
		if top != "" and top != ".." and top != ".":
			target = root.get_node_or_null(NodePath(top))
		if not (target is Node2D):
			anim.remove_track(i) # tracks for anything that isn't copied (hitboxes, methods, sounds...)
			continue
		if not copies.has(top):
			var copy := target.duplicate() as Node2D
			copy.visible = true
			holder.add_child(copy)
			copy.name = top # track paths use this name
			copies[top] = copy

	if copies.is_empty():
		push_warning("Flowery: the '%s' animation doesn't animate any Node2D under the player" % finale_spindash_anim)
		holder.free()
		return null

	var lib := AnimationLibrary.new()
	lib.add_animation(finale_spindash_anim, anim)
	var player_copy := AnimationPlayer.new()
	player_copy.add_animation_library(&"", lib)
	holder.add_child(player_copy) # root_node defaults to its parent, the holder
	player_copy.autoplay = String(finale_spindash_anim) # starts as soon as the holder enters the tree
	return holder


# Scales the two up around their midpoint and moves that midpoint to the middle of the top part of the screen.
# What they were before is kept in _zoom_saved (the knockback uses it to bring the camera back to normal).
func _finale_zoom_in(boss: Node2D, clasher: Node2D) -> void:
	var rect := _screen_rect()
	var z := maxf(finale_zoom, 0.01)
	var mid := (boss.position + clasher.position) * 0.5
	var target := Vector2(rect.size.x * 0.5, rect.size.y * finale_zoom_focus_y)
	_zoom_saved = []
	_shake_zoom = z
	var tw := boss.create_tween().set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	for n in [boss, clasher]:
		_zoom_saved.append([n, n.position, n.scale])
		tw.tween_property(n, "position", target + (n.position - mid) * z, finale_zoom_in_time)
		tw.tween_property(n, "scale", n.scale * z, finale_zoom_in_time)
	await tw.finished

# The press: the character dashes straight onto him (drawn above him), with their boost effect.
func _finale_hit(boss: Sprite2D, clasher: Node2D) -> void:
	clasher.z_index = 1 # on top of him
	if finale_hit_boost:
		_add_finale_boost(clasher)
	var tw := clasher.create_tween().set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_IN)
	tw.tween_property(clasher, "position", boss.position, maxf(finale_hit_time, 0.01))
	await tw.finished
	_play_heart_sfx(finale_hit_sound)


# The player's own "Boost" effect, painted in their music_color, behind the character (it points right: they dash right).
# It is a child of the character's visual, which uses the player's own coordinate space, so the position and scale
# set on the player's Boost node carry over as they are.
func _add_finale_boost(clasher: Node2D) -> void:
	if clasher == _heart:
		return # no ball was found, nothing sensible to attach it to
	var player: Node = _finale_player()
	if player == null:
		return
	var src := player.get_node_or_null("Boost") as AnimatedSprite2D
	if src == null or src.sprite_frames == null:
		return
	var fx := AnimatedSprite2D.new()
	fx.sprite_frames = src.sprite_frames
	fx.centered = src.centered
	fx.offset = src.offset
	fx.position = src.position
	fx.scale = src.scale
	fx.texture_filter = src.texture_filter
	fx.flip_h = false
	var tint = player.get("music_color")
	var mat := _make_recolor_material(tint if tint is Color else Color.WHITE)
	mat.set_shader_parameter("amount", 0.8) # keeps a little of the art's own shading
	fx.material = mat
	clasher.add_child(fx)
	fx.show_behind_parent = true
	var anim_name: StringName = src.animation
	if not src.sprite_frames.has_animation(anim_name):
		anim_name = StringName(src.sprite_frames.get_animation_names()[0])
	fx.play(anim_name)


# The hit lands: he is shot off and the "camera" follows him. He is thrown to finale_stop_pos (fast, slowing down)
# while the zoom goes back to normal. The character stays where the hit was, so it slides off the left edge and
# the speed lines rush past. In the last finale_video_slide_time seconds of the drift the video's first frame slides
# in from the right with the same slowing-down motion, and the speed lines fade out, so it lands as he stops.
func _finale_shoot_off(boss: Sprite2D, clasher: Node2D) -> void:
	var rect := _screen_rect()
	var z := maxf(_shake_zoom, 0.01)

	# The sizes they go back to: what they were before the zoom
	var boss_end_scale: Vector2 = boss.scale / z
	var clasher_end_scale: Vector2 = clasher.scale / z
	if finale_push_texture:
		# His shot-off look: drawn at its own scale (kept zoomed for now, so there is no jump)
		boss.texture = finale_push_texture
		boss.hframes = 1
		boss.vframes = 1
		boss.frame = 0
		boss.region_enabled = false
		boss.centered = true
		boss.offset = Vector2.ZERO
		boss_end_scale = finale_push_scale
		boss.scale = finale_push_scale * z
	_shake_zoom = 1.0
	_zoom_saved = []

	_speed_lines_on = finale_speed_lines
	_lines_strength = 1.0
	var stop := Vector2(rect.size.x * finale_stop_pos.x, rect.size.y * finale_stop_pos.y)
	var zoom_out := maxf(finale_zoom_out_time, 0.01)
	var needs_scale := not is_equal_approx(z, 1.0) or finale_push_texture != null
	var drift := maxf(finale_drift_time, 0.01)

	# The video: parked off screen right, paused on its first frame (see _prepare_finale_video). It slides in
	# during the LAST part of the drift with the same ease-out as him, so both slow down and stop together.
	_prepare_finale_video() # runs on its own
	if _finale_video != null:
		var slide := minf(maxf(finale_video_slide_time, 0.01), drift)
		var st := _finale_video.create_tween().set_parallel(true)
		st.tween_property(_finale_video, "position:x", 0.0, slide) \
			.set_delay(drift - slide).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		# The speed lines fade out over the same stretch
		st.tween_property(self, "_lines_strength", 0.0, slide).set_delay(drift - slide)

	# Him: thrown fast, slowing down until he stops
	var tw := boss.create_tween().set_parallel(true)
	tw.tween_property(boss, "position", stop, drift) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	if needs_scale:
		tw.tween_property(boss, "scale", boss_end_scale, zoom_out) \
			.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)

	# The character: left behind, off the left edge
	var behind := clasher.create_tween().set_parallel(true)
	behind.tween_property(clasher, "position:x", -400.0, maxf(finale_left_behind_time, 0.01)) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	if needs_scale:
		behind.tween_property(clasher, "scale", clasher_end_scale, zoom_out) \
			.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)

	await tw.finished
	if behind.is_valid() and behind.is_running():
		await behind.finished


# The two keep jittering a few px around where they are until _stop_clash_shake().
func _start_clash_shake(nodes: Array) -> void:
	_shake_nodes = nodes
	_shake_bases = []
	for n in nodes:
		_shake_bases.append(n.position)
	_shake_timer = 0.0
	_clash_shaking = true


func _stop_clash_shake() -> void:
	_clash_shaking = false
	for i in _shake_nodes.size():
		if is_instance_valid(_shake_nodes[i]):
			_shake_nodes[i].position = _shake_bases[i]
	_shake_nodes = []
	_shake_bases = []


func _update_clash_shake(delta: float) -> void:
	if not _clash_shaking:
		return
	_shake_timer -= delta
	if _shake_timer > 0.0:
		return
	_shake_timer = maxf(finale_shake_interval, 0.005)
	var a := finale_shake_amount * _shake_zoom
	for i in _shake_nodes.size():
		if is_instance_valid(_shake_nodes[i]):
			_shake_nodes[i].position = _shake_bases[i] + Vector2(randf_range(-a, a), randf_range(-a, a))


# The timing meter: a texture (or a plain bar) with a white marker of the same height that scrolls from the
# left edge to the centre and on to the right edge, and a "Press Z" prompt under it. Returns the closeness of
# the press to the centre: 1 = dead centre, 0 = an edge (or never pressed).
func _finale_timing_meter(center: Vector2) -> float:
	var rect := _screen_rect()
	var bar_size := finale_meter_size
	if finale_meter_texture:
		bar_size = finale_meter_texture.get_size() * Vector2(absf(finale_meter_scale.x), absf(finale_meter_scale.y))
	# Keep the meter (and the prompt under it) on the screen
	center.y = minf(center.y, rect.end.y - bar_size.y * 0.5 - 90.0)
	center.x = clampf(center.x, bar_size.x * 0.5, rect.end.x - bar_size.x * 0.5)

	var meter := Node2D.new()
	meter.position = center
	meter.modulate.a = 0.0
	_heart_layer.add_child(meter)

	if finale_meter_texture:
		var tex := Sprite2D.new()
		tex.texture = finale_meter_texture
		tex.scale = Vector2(absf(finale_meter_scale.x), absf(finale_meter_scale.y))
		meter.add_child(tex)
	else:
		var bar := ColorRect.new()
		bar.color = Color(0.12, 0.12, 0.12, 0.9)
		bar.size = bar_size
		bar.position = -bar_size * 0.5
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		meter.add_child(bar)
		var tick := ColorRect.new()
		tick.color = Color(1.0, 0.3, 0.4)
		tick.size = Vector2(4.0, bar_size.y)
		tick.position = Vector2(-2.0, -bar_size.y * 0.5)
		tick.mouse_filter = Control.MOUSE_FILTER_IGNORE
		meter.add_child(tick)

	# The white marker: same height as the texture
	var mw := maxf(finale_marker_width, 1.0)
	var marker := ColorRect.new()
	marker.color = Color.WHITE
	marker.size = Vector2(mw, bar_size.y)
	marker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var x_left := -bar_size.x * 0.5 + mw * 0.5 # marker centre at the left edge...
	var x_right := bar_size.x * 0.5 - mw * 0.5 # ...and at the right edge (the centre is exactly in between)
	marker.position = Vector2(x_left - mw * 0.5, -bar_size.y * 0.5)
	meter.add_child(marker)

	# "Press Z", same look as the hint at the start of the transition
	var prompt := Label.new()
	prompt.text = finale_prompt_text if _is_performer() else ""
	prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	prompt.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	prompt.mouse_filter = Control.MOUSE_FILTER_IGNORE
	prompt.add_theme_font_size_override("font_size", dash_hint_font_size)
	prompt.add_theme_color_override("font_color", dash_hint_color)
	if dash_hint_font:
		prompt.add_theme_font_override("font", dash_hint_font)
	prompt.size = Vector2(400.0, 50.0)
	prompt.position = Vector2(-200.0, bar_size.y * 0.5 + 12.0)
	meter.add_child(prompt)

	# Fades in, then the marker starts
	var fade := meter.create_tween()
	fade.tween_property(meter, "modulate:a", 1.0, maxf(finale_meter_fade, 0.01))
	await fade.finished
	if not _finale_alive():
		return 0.0

	var total := maxf(finale_marker_time, 0.1) * 2.0 # left edge -> centre -> right edge
	var elapsed := 0.0
	var closeness := 0.0
	while elapsed < total:
		await (Engine.get_main_loop() as SceneTree).process_frame
		if not is_inside_tree():
			return 0.0
		elapsed += get_process_delta_time()
		var t := minf(elapsed / total, 1.0)
		marker.position.x = lerpf(x_left, x_right, t) - mw * 0.5
		if _is_performer():
			if Input.is_action_just_pressed(heart_action_charge):
				closeness = 1.0 - absf(2.0 * t - 1.0)
				break
		elif _press >= 0.0:
			break

	if _online():
		if _is_performer():
			_sync.send_boss_message(self, {"k": "press", "c": closeness})
		else:
			var waited := 0.0
			while _press < 0.0 and waited < 3.0 and is_inside_tree():
				await (Engine.get_main_loop() as SceneTree).process_frame
				waited += get_process_delta_time()
			closeness = maxf(_press, 0.0)

	# The marker stops and flashes; the meter fades away by itself after a moment (the hit doesn't wait for it)
	_play_heart_sfx(finale_press_sound)
	marker.color = Color(1.0, 0.9, 0.3)
	var pf := prompt.create_tween()
	pf.tween_property(prompt, "modulate:a", 0.0, 0.2)
	var out := meter.create_tween()
	out.tween_interval(finale_result_hold)
	out.tween_property(meter, "modulate:a", 0.0, 0.25)
	out.tween_callback(meter.queue_free)
	return closeness


# Thin streaks that rush across the screen from the right: it looks like the camera is following Flowery.
# They fade out (_lines_strength) while the video slides in, and they are drawn above the video but behind him.
func _update_speed_lines(delta: float) -> void:
	if not _speed_lines_on or _heart_layer == null or not is_instance_valid(_heart_layer):
		return
	_lines_timer -= delta
	if _lines_timer > 0.0:
		return
	_lines_timer = 0.03
	if _lines_strength <= 0.01:
		return
	var rect := _screen_rect()
	var line := ColorRect.new()
	line.color = finale_line_color
	line.color.a = finale_line_color.a * randf_range(0.4, 1.0) * _lines_strength
	line.size = Vector2(randf_range(120.0, 380.0), randf_range(2.0, 5.0))
	line.position = Vector2(rect.end.x + 20.0, randf_range(0.0, rect.size.y))
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_heart_layer.add_child(line)
	# Behind everything else on the layer, except the video (which is at the very bottom)
	var line_index := 0
	if _finale_video != null and is_instance_valid(_finale_video):
		line_index = _finale_video.get_index() + 1
	_heart_layer.move_child(line, line_index)
	var tw := line.create_tween()
	tw.tween_property(line, "position:x", -line.size.x - 20.0, randf_range(0.25, 0.5))
	tw.tween_callback(line.queue_free)


# Fades the pads that are on screen out (they stop bouncing the heart straight away).
func _clear_lilypads() -> void:
	for p in _lilypads:
		if is_instance_valid(p):
			var tw: Tween = p.create_tween()
			tw.tween_property(p, "modulate:a", 0.0, 0.3)
			tw.tween_callback(p.queue_free)
	_lilypads.clear()


# The pad dips when the heart lands and springs back.
func _bounce_pad(pad: HeartLilypad) -> void:
	var tw := pad.create_tween()
	pad.scale = lilypad_land_squash
	tw.tween_property(pad, "scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


# A dark oval on the ground under the jumping heart; it shrinks as the heart rises.
func _update_hop_shadow(ground_pos: Vector2) -> void:
	if not _hopping:
		if _hop_shadow and is_instance_valid(_hop_shadow):
			_hop_shadow.visible = false
		return
	if _hop_shadow == null or not is_instance_valid(_hop_shadow):
		_hop_shadow = Polygon2D.new()
		var pts := PackedVector2Array()
		var ex := _heart_extent()
		for i in 16:
			pts.append(Vector2(cos(TAU * i / 16.0) * ex.x, sin(TAU * i / 16.0) * ex.y * 0.4))
		_hop_shadow.polygon = pts
		_hop_shadow.color = lilypad_shadow_color
		_heart_layer.add_child(_hop_shadow)
		_heart_layer.move_child(_hop_shadow, _heart.get_index()) # behind the heart
	_hop_shadow.visible = true
	_hop_shadow.position = ground_pos + Vector2(0.0, _heart_extent().y * 0.6)
	_hop_shadow.scale = Vector2.ONE * (1.0 - 0.4 * clampf(_hop_lift / maxf(lilypad_jump_height, 1.0), 0.0, 1.0))


# The chain resets once the heart has stopped jumping for a moment.
func _tick_chain_reset(delta: float) -> void:
	if lilypad_chain <= 0 or _hopping:
		return
	_chain_idle -= delta
	if _chain_idle <= 0.0:
		_set_chain(0)


func _set_chain(count: int) -> void:
	if count == lilypad_chain:
		return
	lilypad_chain = count
	lilypad_chain_changed.emit(count)


# 1.0 normally; grows with every consecutive jump until the heart stops jumping. For later attacks:
# multiply their speed (or divide their delays) by this.
func get_chain_speed_multiplier() -> float:
	return minf(1.0 + lilypad_chain_speed_step * _speed_chain(), lilypad_chain_speed_max)


# ---------------- TRANSITION: HEART vs ATTACKS ----------------
# Checks every node in the group "heart_hazard" against the heart (see the HeartHazard class).
#  - a dash (strong, or any dash if heart_weak_dash_attacks) breaks BLUE attacks and flies through them
#    (except blue attacks that "deflect": the dash pushes the heart back and the attack flies off instead)
#  - anything else that touches the heart hurts it (hurt_heart handles the invincibility)
#  - a straight shot that hurts the heart stops being a hazard and carries on off the screen to the left
func _check_heart_hazards(pos: Vector2, ex: Vector2) -> void:
	var half := ex * heart_hitbox_scale
	var heart_rect := Rect2(pos - half, half * 2.0)
	var attacking := _dashing and (_dash_strong or heart_weak_dash_attacks)

	for h in get_tree().get_nodes_in_group("heart_hazard"):
		if not is_instance_valid(h) or not h.has_method("get_hazard_rect"):
			continue
		var r: Rect2 = h.get_hazard_rect()
		if not r.intersects(heart_rect):
			continue
		if attacking and h.get("blue") == true:
			if h.get("deflects") == true:
				_deflect_ricochet(h)
			else:
				_break_hazard(h, r)
		elif not (_dashing and heart_dash_invulnerable):
			hurt_heart()
			if h.has_method("fly_off") and h.is_in_group("heart_ricochet"):
				h.fly_off(ricochet_hit_flyoff_direction, ricochet_hit_flyoff_speed)


func _break_hazard(h: Node, r: Rect2) -> void:
	# Breaking ANY blue attack gives the shared reward (General > Rewards), exactly like picking up a ring.
	# The only exception is a lilypad (they are blue too, but bouncing on one is not breaking it).
	if not (h is HeartLilypad):
		_grant_break_reward()
	var p := CPUParticles2D.new()
	_heart_layer.add_child(p)
	p.position = r.get_center()
	_setup_break_particles(p, r.size)
	if h.has_method("on_heart_dash_break"):
		h.on_heart_dash_break()
	else:
		h.remove_from_group("heart_hazard")
		h.queue_free()


# Testing only (debug_spawn_test_hazards): blue and red blocks flying in from the right.
func _spawn_test_hazard() -> void:
	var rect := _screen_rect()
	var h := HeartHazard.new()
	h.blue = randi() % 2 == 0
	h.size = Vector2(40.0, randf_range(60.0, 140.0))
	h.position = Vector2(rect.end.x + h.size.x, rect.end.y - h.size.y * 0.5 - randf_range(0.0, 140.0))
	_heart_layer.add_child(h)
	_heart_layer.move_child(h, _heart.get_index()) # behind the heart


# ---------------- TRANSITION: DASH HINT ----------------
# Faded text on the screen that stays until the first dash.
# The phone's on-screen controls (null on PC)
func _touch_controls() -> Node:
	if not Test.mobile:
		return null
	return get_tree().get_first_node_in_group("touch_controls")


# Where the phone stick is pushed, -1..1, with only a small dead zone (ZERO if not touched)
func _touch_stick() -> Vector2:
	var tc := _touch_controls()
	if tc == null:
		return Vector2.ZERO
	var v: Vector2 = tc.get("_stick_vec")
	if v.length() < touch_dead_zone:
		return Vector2.ZERO
	return v.normalized() * inverse_lerp(touch_dead_zone, 1.0, minf(v.length(), 1.0))


func _spawn_dash_hint() -> void:
	if _dash_hint_done or dash_hint_text.is_empty():
		return
	var rect := _screen_rect()
	_dash_hint = Label.new()
	_dash_hint.text = dash_hint_text
	if _touch_controls():
		_dash_hint.text = dash_hint_text_touch
	elif not Input.get_connected_joypads().is_empty():
		_dash_hint.text = dash_hint_text_pad
	_dash_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_dash_hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_dash_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dash_hint.add_theme_font_size_override("font_size", dash_hint_font_size)
	_dash_hint.add_theme_color_override("font_color", dash_hint_color)
	if dash_hint_font:
		_dash_hint.add_theme_font_override("font", dash_hint_font)
	_dash_hint.size = Vector2(rect.size.x, 60.0)
	_dash_hint.position = Vector2(0.0, rect.size.y * dash_hint_screen_y - 30.0)
	_dash_hint.modulate.a = 0.0
	_heart_layer.add_child(_dash_hint)
	_dash_hint.create_tween().tween_property(_dash_hint, "modulate:a", 1.0, heart_fade_time)


func _dismiss_dash_hint() -> void:
	if _dash_hint_done:
		return
	_dash_hint_done = true
	if _dash_hint and is_instance_valid(_dash_hint):
		var tw := _dash_hint.create_tween()
		tw.tween_property(_dash_hint, "modulate:a", 0.0, 0.3)
		tw.tween_callback(_dash_hint.queue_free)


# Call this from anything that should hurt the heart (walls, bullets...).
# Every player character gets hurt, then the heart is invincible for a moment.
# Nothing can hurt it once the finale's lunge has started.
func hurt_heart() -> void:
	if not _heart_active or _heart_iframes > 0.0 or _hopping or _finale_started:
		return
	if _dashing and heart_dash_invulnerable:
		return
	_heart_iframes = heart_iframes_time
	for p in _my_players():
		if not _hurt_player(p):
			push_warning("Flowery: hurt_heart() could not hurt %s (no hurt() method on it or its parents)" % p)
	_let_hurt_sound_through()


# A fading yellow copy left behind while dashing.
func _spawn_heart_afterimage() -> void:
	var ghost := _heart.duplicate() as Node2D
	_heart_layer.add_child(ghost)
	_heart_layer.move_child(ghost, _heart.get_index()) # behind the real heart
	ghost.add_to_group("heart_ghost") # the jumps scroll the trail left
	ghost.position = _heart.position
	ghost.modulate.a = 0.5
	ghost.self_modulate = heart_charge_color
	var tw := ghost.create_tween()
	tw.tween_property(ghost, "modulate:a", 0.0, 0.25)
	tw.tween_callback(ghost.queue_free)


# Pauses the real players so they can't walk off or get hurt behind the black screen.
# The players are NOT disabled (a disabled player can't take damage properly: its hurt() logic needs to run).
# They keep processing, but can't be steered (input off) and are held at their position every frame.
func _freeze_players() -> void:
	for p in _my_players():
		if p is Node2D and is_instance_valid(p):
			_pinned[p] = p.global_position
			p.set_process_input(false)
			p.set_process_unhandled_input(false)
			p.set_process_unhandled_key_input(false)
	_mute_player_audio()


# The players keep running behind the black screen (so they can be hurt), which would play their footsteps
# and other sounds. Every audio player inside them is silenced; hurt_heart() lets their sounds through
# for a moment so the hurt sound still plays.
func _mute_player_audio() -> void:
	for p in _pinned.keys():
		if not is_instance_valid(p):
			continue
		for a in p.find_children("*", "", true, false):
			if (a is AudioStreamPlayer or a is AudioStreamPlayer2D or a is AudioStreamPlayer3D) and not _muted_audio.has(a):
				_muted_audio[a] = a.volume_db
	_apply_player_mute(true)


func _apply_player_mute(muted: bool) -> void:
	for a in _muted_audio.keys():
		if is_instance_valid(a):
			a.volume_db = -80.0 if muted else _muted_audio[a]


func _let_hurt_sound_through() -> void:
	_hurt_audio_token += 1
	var mine := _hurt_audio_token
	_apply_player_mute(false)
	await get_tree().create_timer(heart_hurt_sound_window).timeout
	if mine == _hurt_audio_token: # not extended by a newer hurt
		_apply_player_mute(true)


func _hold_players() -> void:
	for p in _pinned.keys():
		if not is_instance_valid(p):
			_pinned.erase(p)
			continue
		p.global_position = _pinned[p]
		if p is CharacterBody2D:
			p.velocity = Vector2.ZERO


# Gives the players control back and un-mutes them. Called when phase 1 finishes (_finish_phase1),
# by the level generator when it swaps to phase 2, and when this node leaves the tree. Safe to call many times.
func _unfreeze_players() -> void:
	_apply_player_mute(false)
	_muted_audio.clear()
	for p in _pinned.keys():
		if is_instance_valid(p):
			p.set_process_input(true)
			p.set_process_unhandled_input(true)
			p.set_process_unhandled_key_input(true)
	_pinned.clear()


# ---------------- DEATH ----------------
func _stop_catch_up() -> void:
	if _catch_up_tween and _catch_up_tween.is_valid():
		_catch_up_tween.kill()
	var shape := hit_box.get_node_or_null("CollisionShape2D") as Node2D
	if shape:
		shape.scale = Vector2.ONE


func _die() -> void:
	_stop_catch_up()
	if halfway_transition:
		return # phase 1 only ends through the finale (phase1_finished); it is never a defeat
	state = State.DYING
	_attack_token += 1
	GlobalCanvasLayer.tricks += 10 # same reward as the other bosses
	if lyrics:
		lyrics.stop(0.8)
	timer.stop()
	_clear_hitboxes()
	voice_player.stop()
	attack_box.set_deferred("monitoring", false)
	if _active_tween and _active_tween.is_valid():
		_active_tween.kill()
	_end_lunge()
	_play_anim(&"death")

	# Same death overlay animation the other bosses play, if this scene has it
	var overlay_anim := get_node_or_null("TextureRect/AnimationPlayer") as AnimationPlayer
	if overlay_anim and overlay_anim.has_animation(&"end"):
		overlay_anim.play(&"end")

	Engine.time_scale = 0.25
	var fall := create_tween().set_parallel(true)
	fall.tween_property(sprite, "global_position:y", sprite.global_position.y + 1500, 1.2)\
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	fall.tween_property(sprite, "rotation", sprite.rotation + TAU * 2, 1.2)

	await get_tree().create_timer(0.35, true, false, true).timeout
	Engine.time_scale = 1.0
	await fall.finished

	if end.get_connections().is_empty():
		push_warning("Flowery: 'end' has no listeners, so the level script never learns the boss died")
	defeated.emit()
	end.emit()
	queue_free()


# Flowery's sound effects sit this much under everything else (they were drowning out the song)
func _trim_sfx_setup() -> void:
	for n in find_children("*", "", true, false):
		_trim_sfx(n)
	get_tree().node_added.connect(func(n: Node):
		if is_ancestor_of(n):
			_trim_sfx.call_deferred(n))


func _trim_sfx(n: Node) -> void:
	if not is_instance_valid(n) or n.has_meta("sfx_trimmed"):
		return
	if (n is AudioStreamPlayer or n is AudioStreamPlayer2D) and n.bus == sfx_bus:
		n.set_meta("sfx_trimmed", true)
		n.volume_db += sfx_trim_db
