extends Node2D

var bestTimeFloat := INF
var bestTimeText := ""
var elapsed_sesion_time : float = 0	# Total run time
var in_rest_area := false	# True in rest areas, where neither timer runs

# 2011X can't be summoned in rest areas or boss fights
func exe_allowed() -> bool:
	return not in_rest_area and not (level > 0 and level % 4 == 0)
var reading_page := false	# the rest tree's page is open
var floor_done := false	# True once this floor's goal is touched or its boss is beaten
var music = false
var rest = false
var musicplaying = false
# Touch controls turn on automatically on phones and tablets
var force_touch_controls := false
# Camera zoom setting
var zoom_level := 1
var zoom_chosen := false   # picked in the pause menu
var effects_enabled := true   # stage atmosphere
var rush_terrain := true   # Sonic Rush Adventure tiles on the terrain
# The music widget only shows for a few seconds when a song starts, and while paused
var music_widget_always := false
# True in a boss arena
var music_locked := false
# Salvage: items brought out this run, and the upgrades they gave
var salvage_items := 0
var owned_items: Array[String] = []   # the lasting upgrades you have, by item file
var meter_bonus := 0                  # extra max meter on top of 100
var full_meter_each_floor := false    # start every floor with a full meter
var boost_bonus := 0                  # % faster boost
var boss_hits := 1                    # how much each hit takes off a boss
const SUPER_BOSS_HITS := 2            # super forms hit bosses this many times harder
const SWIPE_BOSS_HITS := 2            # a swipe hits bosses this many times harder
var boss_damage: int:                 # what a hit takes off right now
	get: return boss_hits * (SUPER_BOSS_HITS if anyone_super() else 1) * (STRONG_BOSS_HITS if strong_hitter() else (SWIPE_BOSS_HITS if anyone_swiping() else 1))

const STRONG := ["Knuckles", "Amy"]     # these hit bosses harder by default
const STRONG_BOSS_HITS := 2             # this many times (a swipe doesn't add to it)
# Is it Knuckles or Amy hitting? (whoever's attacking right now; if nobody is, whoever's playing)
func strong_hitter() -> bool:
	var playing: Array = []
	var attacking: Array = []
	for c in get_tree().get_nodes_in_group("all_characters"):
		if not c.get("is_player") or c.get("is_player_dead"):
			continue
		playing.append(c)
		if c.get("ball") or c.get("swipe") or c.get("is_spinningdash") or c.get("is_boosting"):
			attacking.append(c)
	for c in (attacking if not attacking.is_empty() else playing):
		if STRONG.has(str(c.get_meta("character_id", c.get("character_id")))):
			return true
	return false

func anyone_swiping() -> bool:
	for c in get_tree().get_nodes_in_group("all_characters"):
		if c.get("is_player") and c.get("swipe"):
			return true
	return false
var boss_health_per_player := 0.75    # each extra player
var pit_y := INF                      # falling below this is a bottomless pit
var extra_lives := 0                  # dying with one of these left starts the floor over instead
const RINGS_FOR_LIFE := 100           # every 100 rings you have
var _ring_life_at := RINGS_FOR_LIFE   # the ring count for the next one
var ring_loss_scale := 1.0            # share of the usual rings you lose when hit
var speed_bonus := 0                  # % faster running
var jump_bonus := 0                   # % higher jumps
var meter_scale := 1.0                # share of the usual meter moves use
var fly_bonus := 0                    # Longer Flight items
var trick_meter_bonus := 0            # Trick Meter items
var salvage_stuns := 0                # Stun items: stuns you have each Salvage visit
var salvage_saves := 0                # Survive items
var chaos_emeralds := 0               # Chaos Emeralds got out of Salvage this run
var super_emeralds := 0               # then the Super Emeralds, like Sonic 3 & Knuckles
var runs_beaten := 0                  # how many times you've beaten the final boss and carried on this run

# Carrying on after beating the run: beating Super Metal Sonic or Super Silver gives an emerald
# (a Chaos Emerald, then the Super Emeralds once you've all seven)
func award_emerald(tree: SceneTree) -> void:
	if runs_beaten <= 0 or tree == null:
		return
	var text := ""
	if chaos_emeralds < SUPER_EMERALDS:
		chaos_emeralds += 1
		text = tr("Chaos Emerald!  %d/7") % chaos_emeralds
	elif super_emeralds < SUPER_EMERALDS:
		super_emeralds += 1
		text = tr("Super Emerald!  %d/7") % super_emeralds + (tr("  HYPER!") if super_emeralds >= SUPER_EMERALDS else "")
	else:
		return
	preload("res://Scripts/Level/boss_perk.gd")._note(tree, text)
	var s := AudioStreamPlayer.new()
	s.stream = preload("res://Sounds/SonicSFX/sparklesfx.MP3")
	s.bus = &"SFX"
	s.process_mode = Node.PROCESS_MODE_ALWAYS
	tree.root.add_child(s)
	s.play()
	s.finished.connect(s.queue_free)
var shield_items := 0                 # Shield items you have
var shields_each_floor := 0           # shields you're given fresh on every floor
var shields_left := 0                 # shields you have right now


# How many people are fighting
func player_count() -> int:
	if Net.online:
		return maxi(Net.peers.size(), 1)
	if coop_enabled and charactertwo != "":
		return 2
	return 1


# A boss's health with more players fighting it
func boss_health(base: int) -> int:
	return maxi(roundi(base * (1.0 + boss_health_per_player * (player_count() - 1))), base)


# One of your items, at random, gone (and what it gave you): caught out in Salvage, or by 2011X.
# Emeralds aren't items. Returns what it was ("" if you had none)
func lose_random_item() -> String:
	var mine: Array = owned_items.filter(func(path): return ResourceLoader.exists(path))
	mine.shuffle()
	for path in mine:
		var item = load(path)
		if item and item.has_method("take_back") and (not item.has_method("tradeable") or item.tradeable()):
			item.take_back()
			salvage_items = maxi(salvage_items - 1, 0)
			return item.says() if item.has_method("says") else "an item"
	return ""


# A new run: none of the Salvage upgrades
var psychic_carry := {}   # Silver / Sage: character id -> the enemies they were holding (scene paths), into the next floor

func clear_upgrades() -> void:
	psychic_carry.clear()
	salvage_items = 0
	owned_items.clear()
	set_meter_bonus(0)
	full_meter_each_floor = false
	boost_bonus = 0
	boss_hits = 1
	extra_lives = 0
	_ring_life_at = RINGS_FOR_LIFE
	ring_loss_scale = 1.0
	speed_bonus = 0
	jump_bonus = 0
	meter_scale = 1.0
	shields_each_floor = 0
	shield_items = 0
	shields_left = 0
	chaos_emeralds = 0
	super_emeralds = 0
	runs_beaten = 0
	if has_meta("banter_heard"):
		remove_meta("banter_heard")   # a new run: the chatter's all new again
	salvage_stuns = 0
	salvage_saves = 0
	fly_bonus = 0
	trick_meter_bonus = 0
	# Co-op's Player 2 starts with none either
	p2_up = P2_START.duplicate(true)


# CO-OP: each player has their own lives and upgrades. These are Player 1's;
# Player 2's are kept in p2_up under the same names
const PLAYER_UPGRADES := ["owned_items", "meter_bonus", "full_meter_each_floor", "boost_bonus", "boss_hits",
	"extra_lives", "_ring_life_at", "ring_loss_scale", "speed_bonus", "jump_bonus", "meter_scale", "fly_bonus",
	"trick_meter_bonus", "salvage_stuns", "salvage_saves", "shield_items", "shields_each_floor", "shields_left",
	"market_done_level"]
const P2_START := {"owned_items": [], "meter_bonus": 0, "full_meter_each_floor": false, "boost_bonus": 0, "boss_hits": 1,
	"extra_lives": 0, "_ring_life_at": RINGS_FOR_LIFE, "ring_loss_scale": 1.0, "speed_bonus": 0, "jump_bonus": 0,
	"meter_scale": 1.0, "fly_bonus": 0, "trick_meter_bonus": 0, "salvage_stuns": 0, "salvage_saves": 0,
	"shield_items": 0, "shields_each_floor": 0, "shields_left": 0, "market_done_level": -1}
var p2_up := P2_START.duplicate(true)

# Is this co-op's Player 2? (a side-scrolling character or a Salvage player)
func is_p2(p) -> bool:
	if not coop_enabled or Net.online or not (p is Object) or not is_instance_valid(p):
		return false
	var pre = p.get("input_prefix")
	if pre != null:
		return pre == "p2_"
	return p.get("index") == 1

# One of this player's upgrades
func upv(p, f: String):
	return p2_up.get(f, P2_START.get(f)) if is_p2(p) else get(f)

func set_upv(p, f: String, v) -> void:
	if is_p2(p):
		p2_up[f] = v
	else:
		set(f, v)

# Swap Player 2's upgrades in for a moment (to give them an item, or list theirs)
func swap_p2() -> void:
	for f in PLAYER_UPGRADES:
		var mine = get(f)
		set(f, p2_up[f])
		p2_up[f] = mine
	maxmeter = 100 + meter_bonus

# Run f as this player
func as_player(p, f: Callable):
	if not is_p2(p):
		return f.call()
	swap_p2()
	var r = f.call()
	swap_p2()
	return r

# This player's most meter
func max_meter(p = null) -> int:
	return 100 + int(upv(p, "meter_bonus"))

func max_meter_p2() -> int:
	return 100 + int(p2_up.meter_bonus)


# What a move costs after Moves Use Less Meter
func meter_cost(cost: float, p = null) -> float:
	return cost * float(upv(p, "meter_scale"))


# Running speed, with Run Faster
func speed_scale(p = null) -> float:
	return 1.0 + int(upv(p, "speed_bonus")) / 100.0


# Is a player in a super form right now?
func anyone_super() -> bool:
	if not is_inside_tree():
		return false
	if not get_tree().get_nodes_in_group("super_form").is_empty():
		return true
	for p in get_tree().get_nodes_in_group("all_characters"):
		if p.get("is_super"):
			return true
	return false


# Flying drains this much of what it used to
func fly_drain_scale(p = null) -> float:
	return 1.0 / (1.0 + int(upv(p, "fly_bonus")) / 100.0)


# Meter a trick gives, with Trick Meter items
func trick_meter(base: float, p = null) -> float:
	return base * (1.0 + int(upv(p, "trick_meter_bonus")) / 100.0)


const SUPER_EMERALDS := 7
const SUPER_RINGS := 50   # rings you need to turn super


# Jump strength for Jump Higher's extra height
func jump_scale(p = null) -> float:
	return sqrt(1.0 + int(upv(p, "jump_bonus")) / 100.0)


# The ground boost, with Faster Boost
func boost_scale(p = null) -> float:
	return 1.0 + int(upv(p, "boost_bonus")) / 100.0


# Rings lost from this many when hit, after Lose Fewer Rings
# Boss hits hurt more the further down you are (rings and meter you lose), x1 on the first boss floor
var boss_hurt_per_floor := 0.04   # more each floor past the first boss
var boss_hurt_max := 1.6          # at most this much

func boss_hurt_scale() -> float:
	var tree := get_tree()
	if tree == null or tree.get_first_node_in_group("boss_arena") == null:
		return 1.0
	return clampf(1.0 + boss_hurt_per_floor * maxf(boss_floor() - 4, 0), 1.0, boss_hurt_max)

func rings_lost(loss: int, p = null) -> int:
	if loss <= 0:
		return 0
	# at least one: "lose fewer rings" on 1 or 2 rings used to round down to none, so hits did nothing
	return maxi(1, roundi(loss * float(upv(p, "ring_loss_scale"))))

func set_meter_bonus(bonus: int) -> void:
	meter_bonus = bonus
	maxmeter = 100 + bonus
	meter = minf(meter, maxmeter)
var salvage_done_level := -1   # the floor whose rest area you've already been into Salvage from
var market_done_level := -1   # the floor whose rest area you've had your free item from
var salvage_danger := false   # this Salvage was entered from the Rewrite tree
var back_from_salvage := false   # the next floor to load is the rest area Salvage brought you back to
var crt_enabled := false   # analog CRT look over the whole game
var jumpscares := true     # off in Settings, no Sonic.exe
var crt: CanvasLayer
var mobile = force_touch_controls or OS.has_feature("mobile") or OS.has_feature("web_android") or OS.has_feature("web_ios")
var touch_controls_v2 := false	# true while the new touch controls
var touch_style := 0	# Touch controls
var touch_size := 1.0	# every touch control, times this
var touch_layout := {}	# moved / resized controls: name -> {"pos": from its corner, "s": size}
# How moving on a phone feels (Settings > Touch)
const TOUCH_DEFAULTS := {
	"stick_sens": 0.5,     # 0..1, how little a push turns into left / right
	"down_sens": 0.5,      # 0..1, the same for up / down
	"fixed_stick": false,  # the stick stays put instead of starting where your thumb lands
	"opacity": 0.38,       # the controls when not pressed
	"reach": 1.0,          # how far round a button a press still counts
	"haptics": true,       # short buzz on presses
	"diagonals": true,     # D-pad corners press two directions
	"spin_auto": false,    # Auto Spindash: hold Spin and it revs by itself (off: mash Spin)
	"boost_hold": true,    # holding Boost starts it again if something stopped it
	"look_sens": 1.0,      # Salvage: how fast dragging turns you
}
var touch_opts := {}

func topt(key: String) -> Variant:
	return touch_opts.get(key, TOUCH_DEFAULTS[key])

func set_topt(key: String, value: Variant) -> void:
	touch_opts[key] = value
	save_touch_layout()

const SETTINGS_PATH := "user://settings.cfg"

func save_touch_layout() -> void:
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	cfg.set_value("controls", "touch_size", touch_size)
	cfg.set_value("controls", "touch_layout", touch_layout)
	cfg.set_value("controls", "touch_opts", touch_opts)
	cfg.save(SETTINGS_PATH)

func save_touch_style(style: int) -> void:
	touch_style = style
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)          # keep anything else that's in there
	cfg.set_value("controls", "touch_style", style)
	cfg.save(SETTINGS_PATH)

# Voice chat online
var voice_mode := 1   # on by default
var mic_volume := 1.0       # how loud your mic is sent
var voices_volume := 1.0    # how loud the other players' voices are


# The microphone or speakers the game uses
func save_audio_device(which: String, device: String) -> void:
	if which == "input":
		AudioServer.input_device = device
	else:
		AudioServer.output_device = device
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	cfg.set_value("audio", which + "_device", device)
	cfg.save(SETTINGS_PATH)


func save_voice_level(key: String, value: float) -> void:
	set(key, value)
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	cfg.set_value("audio", key, value)
	cfg.save(SETTINGS_PATH)


# The saved devices, if they're still plugged in
func _load_audio_devices(cfg: ConfigFile) -> void:
	mic_volume = float(cfg.get_value("audio", "mic_volume", 1.0))
	voices_volume = float(cfg.get_value("audio", "voices_volume", 1.0))
	var mic := str(cfg.get_value("audio", "input_device", ""))
	if mic != "" and AudioServer.get_input_device_list().has(mic):
		AudioServer.input_device = mic
	var out := str(cfg.get_value("audio", "output_device", ""))
	if out != "" and AudioServer.get_output_device_list().has(out):
		AudioServer.output_device = out

func save_voice_mode(mode: int) -> void:
	voice_mode = mode
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	cfg.set_value("controls", "voice_mode", mode)
	cfg.save(SETTINGS_PATH)

# Salvage seen from above instead of first person
var salvage_top_down := false
var salvage_look := 1.0   # Salvage look sensitivity

func save_salvage_look(v: float) -> void:
	salvage_look = clampf(v, 0.2, 3.0)
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	cfg.set_value("controls", "salvage_look", salvage_look)
	cfg.save(SETTINGS_PATH)


func save_top_down(on: bool) -> void:
	salvage_top_down = on
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	cfg.set_value("controls", "salvage_top_down", on)
	cfg.save(SETTINGS_PATH)

# Local co-op
var coop_enabled := false
var coop_ring_steal := true   # boosting into your partner knocks a few of their rings to you

func save_coop_ring_steal(on: bool) -> void:
	coop_ring_steal = on
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	cfg.set_value("controls", "coop_ring_steal", on)
	cfg.save(SETTINGS_PATH)

var coop_test_pads: Array = []	# automated tests only

func save_coop(on: bool) -> void:
	coop_enabled = on
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	cfg.set_value("controls", "coop", on)
	cfg.save(SETTINGS_PATH)

# Actions the characters read
const PLAYER_ACTIONS := ["ui_left", "ui_right", "ui_up", "ui_down", "ui_accept", "airspin", "airup", "trick", "crouch", "dash"]

# Builds each co-op player's own controls from the current bindings
func setup_coop_actions() -> Array:
	var pads: Array = Input.get_connected_joypads()
	if not coop_test_pads.is_empty():
		pads = coop_test_pads
	var p1_pad := -1
	var p2_pad := -1
	if pads.size() >= 2:
		p1_pad = pads[0]
		p2_pad = pads[1]
	elif pads.size() == 1:
		p2_pad = pads[0]
	for action in PLAYER_ACTIONS:
		if not InputMap.has_action(action):
			continue
		for prefix in ["p1_", "p2_"]:
			var copy: String = prefix + action
			if InputMap.has_action(copy):
				InputMap.erase_action(copy)
			InputMap.add_action(copy, InputMap.action_get_deadzone(action))
		for e in InputMap.action_get_events(action):
			if e is InputEventKey:
				InputMap.action_add_event("p1_" + action, e.duplicate())
			elif e is InputEventJoypadButton or e is InputEventJoypadMotion:
				if p1_pad >= 0:
					var e1: InputEvent = e.duplicate()
					e1.device = p1_pad
					InputMap.action_add_event("p1_" + action, e1)
		# Player 2's own binds (their controller, or keys if they've set some)
		for e in p2_events(action):
			if e is InputEventKey:
				InputMap.action_add_event("p2_" + action, e.duplicate())
			elif p2_pad >= 0:
				var e2: InputEvent = e.duplicate()
				e2.device = p2_pad
				InputMap.action_add_event("p2_" + action, e2)
	return [p1_pad, p2_pad]

# Progress, kept in the same file under [progress]
var deepest_floor := 0
var times_beaten := 0
var last_score := 0     # the last run's score, for a head start
var best_score := 0
const HEAD_START_SCORE := 1500   # score for each floor of head start

func _load_progress() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) != OK:
		return
	bestTimeFloat = float(cfg.get_value("progress", "best_time", INF))
	if bestTimeFloat < INF:
		bestTimeText = "BEST TIME: " + _format_time(bestTimeFloat)
	deepest_floor = int(cfg.get_value("progress", "deepest_floor", 0))
	times_beaten = int(cfg.get_value("progress", "times_beaten", 0))
	last_score = int(cfg.get_value("progress", "last_score", 0))
	best_score = int(cfg.get_value("progress", "best_score", 0))

func save_progress() -> void:
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)          # keep anything else that's in there
	if bestTimeFloat < INF:
		cfg.set_value("progress", "best_time", bestTimeFloat)
	cfg.set_value("progress", "deepest_floor", deepest_floor)
	cfg.set_value("progress", "times_beaten", times_beaten)
	cfg.set_value("progress", "last_score", last_score)
	cfg.set_value("progress", "best_score", best_score)
	cfg.save(SETTINGS_PATH)

# A floor started
func note_floor(floor_number: int) -> void:
	if floor_number > deepest_floor and not playtesting:
		deepest_floor = floor_number
		save_progress()

# A run ended, its score kept for a head start next time
func note_run_end() -> void:
	if playtesting:
		return
	last_score = maxi(run_score(1).total, run_score(2).total if coop_enabled else 0)   # co-op: the better of the two
	best_score = maxi(best_score, last_score)
	save_progress()

# The furthest floor your saved score can start you on, never past your highest floor or a boss floor
# What you can spend: your last run's score, never more than your best
func head_start_score() -> int:
	return mini(last_score, best_score)

# Online the host passes everyone's score added up and the deepest anyone got
func head_start_floor(score := -1, deepest := -1) -> int:
	if score < 0:
		score = head_start_score()
	if deepest < 0:
		deepest = deepest_floor
	var f := 1 + score / HEAD_START_SCORE
	f = mini(f, deepest)
	while f % 4 == 0:
		f -= 1
	return f if f > 1 else 0

# The game was beaten
func note_beaten() -> void:
	times_beaten += 1
	save_progress()

# A setting from the pause menu, kept under [settings]
func save_setting(key: String, value: Variant) -> void:
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	cfg.set_value("settings", key, value)
	cfg.save(SETTINGS_PATH)

func load_setting(key: String, default: Variant) -> Variant:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) != OK:
		return default
	return cfg.get_value("settings", key, default)

static func _format_time(t: float) -> String:
	var total_cs := int(round(t * 100.0))
	return "%d:%02d:%02d" % [total_cs / 6000, (total_cs / 100) % 60, total_cs % 100]

# Rebindable actions
const KEYBIND_ACTIONS := ["ui_accept", "airspin", "airup", "trick", "ui_left", "ui_right", "ui_up", "ui_down"]

func save_keybinds() -> void:
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)          # keep anything else that's in there
	for action in KEYBIND_ACTIONS:
		if not InputMap.has_action(action):
			continue
		var list := []
		for e in InputMap.action_get_events(action):
			var d := _event_to_dict(e)
			if not d.is_empty():
				list.append(d)
		cfg.set_value("keybinds", action, list)
	cfg.save(SETTINGS_PATH)

# Salvage's keys
const SALVAGE_KEY_ACTIONS := ["forward", "back", "left", "right", "jump", "sprint", "crouch", "interact", "map", "trick", "stun",
	"note_left", "note_down", "note_up", "note_right"]   # the last four: the rhythm game's arrows

func save_salvage_key(action: String, e: InputEvent) -> void:
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	var d := _event_to_dict(e)
	if not d.is_empty():
		cfg.set_value("salvage_keys", action, d)
		cfg.save(SETTINGS_PATH)

func salvage_key(action: String) -> InputEvent:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) != OK or not cfg.has_section_key("salvage_keys", action):
		return null
	return _dict_to_event(cfg.get_value("salvage_keys", action))

func clear_salvage_keys() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) == OK and cfg.has_section("salvage_keys"):
		cfg.erase_section("salvage_keys")
		cfg.save(SETTINGS_PATH)

# The game's version in a corner of the menus ("V. 0.99"), from Project Settings > Application > Config > Version
func add_version_label(to: Node) -> void:
	var holder := Control.new()
	holder.name = "Version"
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.set_anchors_preset(Control.PRESET_FULL_RECT)
	var label := Label.new()
	label.text = tr("V. ") + str(ProjectSettings.get_setting("application/config/version", ""))
	label.add_theme_font_size_override("font_size", 16)
	label.add_theme_color_override("font_outline_color", Color.BLACK)
	label.add_theme_constant_override("outline_size", 6)
	label.modulate.a = 0.7
	label.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	label.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	label.grow_vertical = Control.GROW_DIRECTION_BEGIN
	label.position -= Vector2(10, 6)
	holder.add_child(label)
	if to is CanvasLayer:
		to.add_child(holder)
		return
	var layer := CanvasLayer.new()   # over the rest of the screen
	layer.layer = 5
	layer.add_child(holder)
	to.add_child.call_deferred(layer)


# CO-OP: Player 2 sets their own binds; until they do, it's the controller buttons from the normal ones
var p2_binds := {}   # action -> [events]

func p2_events(action: String) -> Array:
	if p2_binds.has(action) and not p2_binds[action].is_empty():
		return p2_binds[action]
	var out := []
	if InputMap.has_action(action):
		for e in InputMap.action_get_events(action):
			if e is InputEventJoypadButton or e is InputEventJoypadMotion:
				out.append(e)
	return out

func save_p2_binds() -> void:
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	for action in p2_binds:
		var list := []
		for e in p2_binds[action]:
			var d := _event_to_dict(e)
			if not d.is_empty():
				list.append(d)
		cfg.set_value("keybinds_p2", action, list)
	cfg.save(SETTINGS_PATH)
	_refresh_coop_actions()

func clear_p2_binds() -> void:
	p2_binds.clear()
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) == OK and cfg.has_section("keybinds_p2"):
		cfg.erase_section("keybinds_p2")
		cfg.save(SETTINGS_PATH)
	_refresh_coop_actions()

# Mid co-op: the new binds work straight away
func _refresh_coop_actions() -> void:
	if InputMap.has_action("p2_ui_accept"):
		setup_coop_actions()


func clear_saved_keybinds() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) == OK and cfg.has_section("keybinds"):
		cfg.erase_section("keybinds")
		cfg.save(SETTINGS_PATH)

func _load_keybinds() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) != OK:
		return
	if cfg.has_section("keybinds_p2"):
		for action in cfg.get_section_keys("keybinds_p2"):
			var evs := []
			for d in cfg.get_value("keybinds_p2", action, []):
				var e := _dict_to_event(d)
				if e:
					evs.append(e)
			p2_binds[action] = evs
	if not cfg.has_section("keybinds"):
		return
	for action in KEYBIND_ACTIONS:
		if not InputMap.has_action(action) or not cfg.has_section_key("keybinds", action):
			continue
		var events := []
		for d in cfg.get_value("keybinds", action, []):
			var e := _dict_to_event(d)
			if e:
				events.append(e)
		if events.is_empty():
			continue                 # never leave an action with nothing bound
		InputMap.action_erase_events(action)
		for e in events:
			InputMap.action_add_event(action, e)

func _event_to_dict(e: InputEvent) -> Dictionary:
	if e is InputEventKey:
		return {"type": "key", "keycode": e.keycode, "physical": e.physical_keycode}
	if e is InputEventJoypadButton:
		return {"type": "joy_button", "button": e.button_index}
	if e is InputEventJoypadMotion:
		return {"type": "joy_axis", "axis": e.axis, "value": e.axis_value}
	if e is InputEventMouseButton:
		return {"type": "mouse", "button": e.button_index}
	return {}

func _dict_to_event(d) -> InputEvent:
	if not d is Dictionary:
		return null
	match d.get("type", ""):
		"key":
			var k := InputEventKey.new()
			k.keycode = int(d.get("keycode", 0))
			k.physical_keycode = int(d.get("physical", 0))
			return k if (k.keycode != 0 or k.physical_keycode != 0) else null
		"mouse":
			var mb := InputEventMouseButton.new()
			mb.button_index = int(d.get("button", 1))
			return mb
		"joy_button":
			var b := InputEventJoypadButton.new()
			b.button_index = int(d.get("button", 0))
			return b
		"joy_axis":
			var m := InputEventJoypadMotion.new()
			m.axis = int(d.get("axis", 0))
			m.axis_value = float(d.get("value", 1.0))
			return m
	return null

func _load_touch_style() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) == OK:
		touch_style = int(cfg.get_value("controls", "touch_style", 0))
		touch_size = clampf(float(cfg.get_value("controls", "touch_size", 1.0)), 0.5, 2.0)
		var tl = cfg.get_value("controls", "touch_layout", {})
		touch_layout = tl if tl is Dictionary else {}
		var to = cfg.get_value("controls", "touch_opts", {})
		touch_opts = to if to is Dictionary else {}
		coop_enabled = bool(cfg.get_value("controls", "coop", false))
		coop_ring_steal = bool(cfg.get_value("controls", "coop_ring_steal", true))
		salvage_top_down = bool(cfg.get_value("controls", "salvage_top_down", false))
		salvage_look = clampf(float(cfg.get_value("controls", "salvage_look", 1.0)), 0.2, 3.0)
		voice_mode = int(cfg.get_value("controls", "voice_mode", 1))
		_load_audio_devices(cfg)
		jumpscares = bool(cfg.get_value("settings", "jumpscares", true))
var end = false
var rings = 0
var p2_rings := 0	# co-op Player 2's rings
var p2_meter: float = 100	# co-op Player 2's meter
var mikus_saved := 0	# Mikus brought to the goal
const MIKU_SCORE := 1000
var p2_mikus_saved := 0	# co-op: Player 2's own score
var p2_tricks_done := 0
var tricks_done := 0	# Air tricks done this run
var super_start := false   # secret code on character select: Sonic is Super the whole run
var died_this_run := false   # any death, extra life or pit, rules out an S
const TRICK_SCORE := 50
const ITEM_SCORE := 500   # each item you still have at the end of the run
const RANK_S := 25000     # the score you need for each rank
const RANK_A := 15000
const RANK_B := 11000


# The run's score as it stands
# who: 1 = Player 1, 2 = co-op's Player 2 (time and items count for both)
func run_score(who := 1) -> Dictionary:
	var minutes := elapsed_sesion_time / 60.0
	# Full time bonus up to 10 minutes, then 2000 less for every 5 minutes after
	var time_bonus: int = 10000 if minutes <= 10 else maxi(10000 - (int((int(minutes) - 10) / 5) * 2000), 0)
	var p2 := who == 2
	var ring_bonus: int = (p2_rings if p2 else rings) * 100
	var miku_bonus: int = (p2_mikus_saved if p2 else mikus_saved) * MIKU_SCORE
	var trick_bonus: int = (p2_tricks_done if p2 else tricks_done) * TRICK_SCORE
	var item_bonus: int = owned_items.size() * ITEM_SCORE   # the Salvage items you've kept
	var total: int = time_bonus + ring_bonus + miku_bonus + trick_bonus + item_bonus
	var rank := "S" if total >= RANK_S and not died_this_run else ("A" if total >= RANK_A else ("B" if total >= RANK_B else ("C" if total >= 4000 else ("D" if total >= 2000 else "E"))))
	return {"time": time_bonus, "rings": ring_bonus, "mikus": miku_bonus, "tricks": trick_bonus, "items": item_bonus, "total": total, "rank": rank}


var meter = 100
var maxmeter = 100
var scene_loaded = false
var trick = ""
var quit = false
var ridenemies = false
var fail = false
var final = false
var level = 0
var complete = false
var current_background : int = 0
var current_background_name : String = ""
var current_character_index : int = 0

var characterone: String = ""
var charactertwo: String = ""
var characterthree: String = ""
var characterfour: String = ""   # up to 4 picks

const FORMATION_OFFSETS := [   # each follower's place behind the leader
	Vector2(-75, 0),
	Vector2(-145, 0),
	Vector2(-215, 0),
]

const FORMATION_STOP_RANGE := 20.0          # Distance from target slot where AI stops closing in
const FORMATION_SEPARATION_DISTANCE := 66.0  # Min distance AI followers keep from each other
const FORMATION_SEPARATION_STRENGTH := 1.5   ## How hard followers push apart when too close

var boss_rotation_order: Array = []
var rng := RandomNumberGenerator.new()

# Set by the editor's Play buttons
var playtest_chunk: PackedScene = null
var playtest_arena: PackedScene = null
var playtest_look: Texture2D = null      # Play on a Miku look or an OC
var playtest_rescue_is_oc := false
var playtest_enemy: PackedScene = null
var playtesting := false   # started from the Sonic Escape panel's Play
var super_kept := {}   # players (by input prefix) who were Super when the floor ended: Super again on the next

# SALVAGE MODE: just Salvage, over and over, each escape a harder facility (it goes by the floor number)
var salvage_mode := false
var salvage_round := 1
const SALVAGE_START_FLOOR := 2     # the first one's facility, as on floor 2
const SALVAGE_FLOOR_STEP := 3      # each escape: this many floors harder
const SALVAGE_MAX_FLOOR := 80
const SALVAGE_BEST := "user://salvage_mode.cfg"

func salvage_floor(round_n: int) -> int:
	return mini(SALVAGE_START_FLOOR + (round_n - 1) * SALVAGE_FLOOR_STEP, SALVAGE_MAX_FLOOR)


func start_salvage_mode() -> void:
	salvage_mode = true
	boss_rush = false
	salvage_round = 1
	clear_upgrades()
	rings = 0
	level = salvage_floor(1)


func salvage_best() -> int:
	var cfg := ConfigFile.new()
	cfg.load(SALVAGE_BEST)
	return int(cfg.get_value("best", "escapes", 0))


func note_salvage_escapes(n: int) -> void:
	if n > salvage_best():
		var cfg := ConfigFile.new()
		cfg.set_value("best", "escapes", n)
		cfg.save(SALVAGE_BEST)


# BOSS RUSH: every boss back to back, then Neo Metal Sonic and Super Silver
@export var boss_rush := false
@export var boss_rush_count : int = 0 ## Count the number bosses defeated.
var rush_step := 0           # which boss you're on
var rush_rested := -1        # the boss you've had the rest area before
# The order, easiest first (by their arena). Bosses not listed here come after these, before Neo Metal Sonic
const RUSH_ORDER := ["Chunk_Boss1.tscn", "Chunk_Boss3.tscn", "Chunk_Boss2.tscn", "Chunk_Boss_DeltaRune.tscn", "Chunk_Boss4.tscn", "Chunk_BossSurge.tscn"]   # Surge last: right before Neo Metal Sonic
const RUSH_FLOOR := 12       # the floor number the rotation bosses are fought on (all of them allowed by then)

const RUSH_HEALTH_FLOOR := 38   # bosses' health goes by the floor (2 a floor, up to 75): in a boss rush they're all at the most

# The rotation bosses (switched on), easiest first
func rush_bosses() -> Array:
	var list := Content.bosses().filter(func(e): return e.only_floor == 0)
	list.sort_custom(func(a, b):
		var ia := RUSH_ORDER.find(a.arena_file.get_file())
		var ib := RUSH_ORDER.find(b.arena_file.get_file())
		return (ia if ia >= 0 else 99) < (ib if ib >= 0 else 99))
	return list


# The floor number bosses work their health out from
func boss_floor() -> int:
	return RUSH_HEALTH_FLOOR if boss_rush else level


func start_boss_rush() -> void:
	boss_rush = true
	boss_rush_count = 0
	rush_step = 0
	rush_rested = -1
	level = RUSH_FLOOR
	clear_upgrades()
	boss_rotation_order = []


# LEVEL MAKER: the level being made, and the one being played from it
var maker_data: Dictionary = {}
var maker_play: Dictionary = {}
var custom_run: Array = []   # playing your own run: its levels (the normal floors come from these)
var maker_playing := false   # playing a level from the maker: the goal, quitting and game over go back to it
const MAKER_SCENE := "res://Scenes/LevelMaker/level_maker.tscn"
var playtest_form := ""         # "Super", "Super Sonic 2" or "Hyper": every floor starts in it
var playtest_endless := false   # and it never runs out


# Bump this to put everyone's sound settings back to the defaults once
const AUDIO_RESET := 1

func _reset_audio_once() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) != OK:
		return
	if int(cfg.get_value("settings", "audio_reset", 0)) >= AUDIO_RESET:
		return
	for key in ["music_volume", "sfx_volume"]:
		if cfg.has_section_key("settings", key):
			cfg.erase_section_key("settings", key)
	for key in ["mic_volume", "voices_volume"]:
		if cfg.has_section_key("audio", key):
			cfg.erase_section_key("audio", key)
	cfg.set_value("settings", "audio_reset", AUDIO_RESET)
	cfg.save(SETTINGS_PATH)


var display: Node   # display_settings.gd


# The voice-line echo
const VOICE_ECHO_BUS := "VoiceEcho"

func _make_voice_echo() -> void:
	if AudioServer.get_bus_index(VOICE_ECHO_BUS) != -1:
		return
	AudioServer.add_bus()
	var i := AudioServer.bus_count - 1
	AudioServer.set_bus_name(i, VOICE_ECHO_BUS)
	AudioServer.set_bus_send(i, "SFX" if AudioServer.get_bus_index("SFX") != -1 else "Master")
	var echo := AudioEffectDelay.new()
	echo.dry = 1.0
	echo.tap1_active = true
	echo.tap1_delay_ms = 110.0
	echo.tap1_level_db = -8.0
	echo.tap1_pan = -0.15
	echo.tap2_active = true
	echo.tap2_delay_ms = 230.0
	echo.tap2_level_db = -14.0
	echo.tap2_pan = 0.15
	echo.feedback_active = true
	echo.feedback_delay_ms = 340.0
	echo.feedback_level_db = -22.0
	AudioServer.add_bus_effect(i, echo)


func _ready() -> void:
	_make_voice_echo()
	display = preload("res://Scripts/UI/display_settings.gd").new()
	display.name = "Display"
	add_child(display)
	add_child(preload("res://Scripts/UI/pad_cursor.gd").new())   # a controller works the mouse-made screens
	_reset_audio_once()
	_apply_playtest()
	_load_touch_style()
	_load_keybinds()   # rebound keys carry over between runs
	_load_progress()
	# Red / white / black buttons, dropdowns, toggles and sliders on every screen
	get_tree().root.theme = preload("res://Scripts/UI/rush_theme.gd").build_global()
	# Analog CRT over everything
	crt = preload("res://Scripts/UI/crt_overlay.gd").new()
	add_child(crt)
	print(mobile)
	get_tree().paused = false
	Pause.current_scene = "Node2D"
	meter = 100
	music = true
	
	# Ensure scene is fully loaded before proceeding
	await ensure_scene_loaded()
	
	# Initialize variables (fix: remove redundant var declarations)

	
	# Set up mobile controls
	if mobile == true:
		if has_node("CanvasLayer/TouchScreenButton"):
			$CanvasLayer/TouchScreenButton.visible = true
	
	# Mark scene as ready
	scene_loaded = true
	
	# Call any initialization that should happen after loading
	initialize_scene()
	


# The Sonic Escape panel's Play buttons leave a note in user://playtest.cfg
func _apply_playtest() -> void:
	const NOTE := "user://playtest.cfg"
	if not OS.has_feature("editor") or not FileAccess.file_exists(NOTE):
		return
	var cfg := ConfigFile.new()
	cfg.load(NOTE)
	DirAccess.remove_absolute(NOTE)
	playtesting = true
	characterone = str(cfg.get_value("play", "character", "Sonic"))
	charactertwo = str(cfg.get_value("play", "partner", ""))
	playtest_form = str(cfg.get_value("play", "form", ""))
	playtest_endless = bool(cfg.get_value("play", "endless", false))
	if playtest_form == "Super Sonic 2" and charactertwo == "":
		charactertwo = "Sage"   # he needs her in the party
	if playtest_form != "":
		chaos_emeralds = SUPER_EMERALDS
		super_emeralds = SUPER_EMERALDS if playtest_form == "Hyper" else 0
	characterthree = ""
	characterfour = ""
	level = 2
	match str(cfg.get_value("play", "mode", "")):
		"boss":
			level = 4
			playtest_arena = load(str(cfg.get_value("play", "arena", "")))
			load("res://Scripts/Level/level_generator.gd").rest_done_level = 4   # straight into the fight
		"level":
			playtest_chunk = load(str(cfg.get_value("play", "chunk", "")))
		"enemy":
			playtest_enemy = load(str(cfg.get_value("play", "enemy", "")))   # a row of them near the start
		"rescue":
			playtest_look = load(str(cfg.get_value("play", "look", "")))
			playtest_rescue_is_oc = bool(cfg.get_value("play", "is_oc", false))
	print("Playtest: %s as %s %s" % [cfg.get_value("play", "mode", ""), playtest_form, characterone])


func build_boss_rotation():
	rng.randomize()
	if Net.online:
		rng.seed = Net.run_seed   # same boss order for every online player
	boss_rotation_order = range(Content.bosses().size())   # indexes into Content.bosses
	for i in range(boss_rotation_order.size() - 1, 0, -1):
		var j = rng.randi_range(0, i)
		var tmp = boss_rotation_order[i]
		boss_rotation_order[i] = boss_rotation_order[j]
		boss_rotation_order[j] = tmp

# Ensure all nodes and resources are fully loaded
func ensure_scene_loaded() -> void:
	# Wait for the scene tree to be fully ready
	await get_tree().process_frame
	
	# Wait for all child nodes to be ready
	await wait_for_children_ready()
	
	# Optional: Wait for any resources to load
	await wait_for_resources()

# Wait for all child nodes to be ready
func wait_for_children_ready() -> void:
	var children_to_wait = []
	
	# Get all children recursively
	var all_children = get_all_children(self)
	
	for child in all_children:
		if not child.is_node_ready():
			children_to_wait.append(child)
	
	# Wait for each child to be ready
	for child in children_to_wait:
		if is_instance_valid(child):
			await child.ready

# Recursively get all children
func get_all_children(node: Node) -> Array:
	var children = []
	for child in node.get_children():
		children.append(child)
		children.append_array(get_all_children(child))
	return children

# Wait for any resources that might still be loading
func wait_for_resources() -> void:
	# Wait a frame to ensure all resources are processed
	await get_tree().process_frame
	
	# Optional: Check for specific resources if needed
	# For example, if you have textures or audio that need to load:
	"""
	if has_node("SomeSprite"):
		var sprite = $SomeSprite
		while sprite.texture == null:
			await (Engine.get_main_loop() as SceneTree).process_frame
	"""

# Initialize scene after everything is loaded
func initialize_scene() -> void:
	# Put any initialization code here that should run after loading
	pass

# Fixed function name and added null checking
func _on_button_2_pressed() -> void:
	# Ensure scene is loaded before handling input
	if not scene_loaded:
		return
	
	# Check if the TouchScreenButton exists before accessing it
	if not has_node("CanvasLayer/TouchScreenButton"):
		print("TouchScreenButton not found!")
		return
	
	var touch_button = $CanvasLayer/TouchScreenButton
	
	if touch_button.visible == false:
		touch_button.visible = true
		mobile = true
	else:
		touch_button.visible = false
		mobile = false

# Optional: Prevent any gameplay input until scene is loaded
func _input(event: InputEvent) -> void:
	if not scene_loaded:
		get_viewport().set_input_as_handled()
		return

# Alternative simpler approach if you don't need the complex loading
func simple_ready() -> void:
	# Just wait a couple frames to ensure everything is loaded
	await get_tree().process_frame
	await (Engine.get_main_loop() as SceneTree).process_frame
	
	# Initialize variables
	meter = 100
	
	# Set up mobile controls
	if mobile == true and has_node("CanvasLayer/TouchScreenButton"):
		$CanvasLayer/TouchScreenButton.visible = true
	
	scene_loaded = true

func _on_button_pressed() -> void:
	#rings = 0
	meter = 100
	get_tree().reload_current_scene()
	
var _leaving := false

func fade_and_change_scene() -> void:
	if _leaving:
		return
	_leaving = true
	# Alternative approach: Add overlay to viewport to ensure it's cleaned up on scene change
	var overlay_layer = CanvasLayer.new()
	overlay_layer.layer = 1000
	overlay_layer.process_mode = Node.PROCESS_MODE_ALWAYS
	
	var overlay = ColorRect.new()
	overlay.color = Color.BLACK
	overlay.modulate.a = 0.0
	overlay.process_mode = Node.PROCESS_MODE_ALWAYS
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	
	# Add to the main scene tree so it gets cleaned up automatically
	overlay_layer.add_child(overlay)
	get_tree().current_scene.add_child(overlay_layer)
	
	var tween = create_tween()
	tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	
	tween.tween_property(overlay, "modulate:a", 1.0, 1.0).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	
	#if has_node("AudioStreamPlayer"):
	tween.parallel().tween_property(MusicManager, "volume_db", -80.0, 1.0).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	
	await tween.finished
	
	# Scene change will automatically clean up the overlay
	(Engine.get_main_loop() as SceneTree).paused = false
	_leaving = false
	if maker_playing:
		(Engine.get_main_loop() as SceneTree).change_scene_to_file(MAKER_SCENE)   # back to the level maker
		return
	(Engine.get_main_loop() as SceneTree).change_scene_to_file("uid://dwkxx7a6fwjqv")


# 100 rings: an extra life, like the classics
func _check_ring_life() -> void:
	if coop_enabled and p2_rings >= int(p2_up._ring_life_at):
		# Co-op: Player 2's own
		while p2_rings >= int(p2_up._ring_life_at):
			p2_up.extra_lives = int(p2_up.extra_lives) + 1
			p2_up._ring_life_at = int(p2_up._ring_life_at) + RINGS_FOR_LIFE
		for c in get_tree().get_nodes_in_group("coop_players"):
			if is_p2(c) and "sfx" in c and c.sfx:
				c.sfx.pitch_scale = 1.5
				c.sfx.stream = load("res://Sounds/SonicSFX/sparklesfx.MP3")
				c.sfx.play()
	if rings < _ring_life_at:
		return
	while rings >= _ring_life_at:
		extra_lives += 1
		_ring_life_at += RINGS_FOR_LIFE
	var me := get_tree().get_first_node_in_group("active_player") as Node2D
	if me == null:
		return
	if "sfx" in me and me.sfx:
		me.sfx.pitch_scale = 1.5
		me.sfx.stream = load("res://Sounds/SonicSFX/sparklesfx.MP3")
		me.sfx.play()


func _process(delta: float) -> void:
	_check_ring_life()
	if quit == true:
		quit = false
		fade_and_change_scene()
		
