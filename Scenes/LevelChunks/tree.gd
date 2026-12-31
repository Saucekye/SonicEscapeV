extends Area2D

var player_inside := false
var musicplay = false
var use_alt := false
var nights = false  # true = show the alternate text set on Label

func _ready():
	$CanvasLayer.add_to_group("hidden_while_paused")   # the pause menu goes over the page, not through it
	$Arrow.visible = false
	$AudioStreamPlayer.play()
	$CanvasLayer/TextSprite.visible = false
	$CanvasLayer/TextSprite2.visible = false
	
	$CanvasLayer/Label.visible = false
	$CanvasLayer/Button.visible = false
	_add_menu_options()
	# Switching while you're here: the one you switch to is the one that counts
	GlobalSignals.switch_new_active_player.connect(func(_p): _recheck_inside.call_deferred())
	# Kept out of the red menu style
	for c in $CanvasLayer.get_children():
		if c is Control:
			c.theme = ThemeDB.get_default_theme()
	$CanvasLayer.child_entered_tree.connect(func(c): if c is Control: c.theme = ThemeDB.get_default_theme())
	
	$CanvasLayer/TextSprite.modulate.a = 0
	$CanvasLayer/TextSprite2.modulate.a = 0
	$CanvasLayer/Label.modulate.a = 0
		
	randomize()
	if randf() <= 0.25 and (Test.level != 0 and Test.level != 24 and Test.level != 20):
		use_alt = true
		nights = false
		$Node2D.visible = false
		$Node2D4.visible = false
		$Sprite2D.visible = false
		$AnimatedSprite2D.visible = true
		$NiGHTS.visible = false
	elif randf() > 0.25 and randf() < 0.5 and (Test.level != 0 and Test.level != 24 and Test.level != 20):
		nights = true
		$Node2D.visible = true
		$Node2D4.visible = true
		$Sprite2D.visible = true
		$AnimatedSprite2D.visible = false
		$NiGHTS.visible = true
	else:
		nights = false
		use_alt = false
		$Node2D.visible = true
		$Node2D4.visible = true
		$Sprite2D.visible = true
		$AnimatedSprite2D.visible = false
		$NiGHTS.visible = false
	if Test.level == 0 and _head_start_max() > 1 and (not Net.online or Net.is_host):   # online only the host picks
		_add_head_start()   # spend your last run's score to start further in
	if use_alt:
		_add_market()   # Rewrite's: trade one of your items for another
	if nights:
		_add_market()
		_market_page()
	elif not use_alt and Test.level != 0 and Test.level != 20 and Test.level != 24:
		_add_roulette()   # the regular rest tree's market: Ring Roulette


func _process(delta):
	# Salvage and Chao Garden show whenever the tree's page is open
	var page_open: bool = $CanvasLayer/Label.visible and $CanvasLayer/Label.modulate.a > 0.5
	# While the page is open you stand still
	Test.reading_page = $CanvasLayer/Label.visible
	for b in _extra_buttons:
		b.visible = page_open and not _market_open
	if _market_open:
		if not page_open:
			_close_market()
		return
	_update_focus()
	# With the page open, up/down move between the buttons
	var up_closes := not page_open or _focus_before == null or _focus_before == _top_button()
	_focus_before = get_viewport().gui_get_focus_owner()
	if player_inside and Input.is_action_just_pressed("ui_up") and up_closes:
		_toggle_page()


# Open or put away the page, with its sound
func _toggle_page() -> void:
	if not $CanvasLayer/Label.visible:
		_shopper = _who_opened()
	toggle_text()
	if use_alt:
		$CanvasLayer/PageSfx.stream = load("res://Sounds/SFX/rewrite-laughing-lol.mp3")
	else:
		$CanvasLayer/PageSfx.stream = load("res://Sounds/SFX/page-flip-01a.mp3")
		$CanvasLayer/PageSfx.play()
	
	# Only change text when opening
	if $CanvasLayer/Label.visible:
		update_text()
		
	if musicplay == false and nights == false:
		$Timer.start()
		
	if nights == true and musicplay == false:
		musicplay = true
		$AudioStreamPlayer2D.stream = load("res://Music/MainMenu/Dreams Dreams _ A-Cappella Ver..mp3")
		$AudioStreamPlayer2D.play()


# Only you count, not the friends following you in and out
func _is_you(area: Area2D) -> bool:
	return area.is_in_group("Player") and area.get_parent() and area.get_parent().get("is_player") == true

func _recheck_inside() -> void:
	if is_inside_tree():
		player_inside = get_overlapping_areas().any(_is_you)
		$Arrow.visible = player_inside

func _on_area_entered(area: Area2D) -> void:
	if _is_you(area):
		player_inside = true
		$Arrow.visible = true

func _on_area_exited(area: Area2D) -> void:
	if _is_you(area):
		player_inside = false
		$Arrow.visible = false
		$CanvasLayer/TextSprite.visible = false   
		$CanvasLayer/TextSprite2.visible = false  
		$CanvasLayer/Label.visible = false
		$CanvasLayer/Button.visible = false
		if use_alt and area.get_parent().is_player:
			$CanvasLayer/PageSfx.play()
			
		
func update_text():
	if use_alt:
		match Test.level:
			4:
				$CanvasLayer/Label.text = "LET'S PLAY A GAME
YOU CAN CHOOSE YOUR FAVORITE THING
THIS CLICHE NEVER DIES
YOU CAN'T RUN AND YOU CAN'T HIDE!"
			8:
				$CanvasLayer/Label.text = "LET YOUR SPIRIT
LEAVE YOUR BODY
I AM GOD
AND YOU'RE NOBODY!"
			12:
				$CanvasLayer/Label.text = "BE NOT AFRAID
IT'S ALL OKAY
LET'S PLAY A GAME
FOR OLD TIME'S SAKE

YOU ARE FLAWED, I AM GOD"
			16:
				$CanvasLayer/Label.text = "YOUR WORLD'S A MIRROR OF YOURSELF,
AND NEVER THE OTHER WAY AROUND!
IN YOUR HAND LAYS ALL OF THEIR CRIES.
FREE WILL ALWAYS HAS A PRICE!"
			28:
				$CanvasLayer/Label.text = "Are you still there? That's a silly question. I know you are! It's hard to let go of things, isn't it? You stubborn head. You see... When you're soaked underwater, all the way down to the bottom, with all this pressure on you, they say it's an excruciating pain when you make contact with the air again. It doesn't hurt to invite the water in. Might even be a relief for your flesh. And, in the end... that's what lasts from it. But fear not! You won't have to worry about this anymore, friend. You're deep down the lake.."
			32:
				$CanvasLayer/Label.text = "IN A LUCID PARADISE
YOU COME HERE TO BREAK THE TIME
I'LL MAKE YOU PROTAGONIST
AFTER WE PLAY HIDE AND SEEK
LEAVE YOUR SORROWS BY THE ENTRANCE
YOU'RE ALREADY ON THE EXIT
ROCKS ARE FALLING FROM THE SKY
ALL YOU CAN FEEL IS SUNSHINE"
			_:
				$CanvasLayer/Label.text = "I AM Sonic :)"
	else:
		match Test.level:
			0:
				$CanvasLayer/Label.text = """CONTROLS

Move: Arrow Keys

Jump: Space / Z

Dash: Shift / X

Trick: A / C

Swap: V


MOVES

Spin Dash: Down & Jump
Roll: Down & Move
Boost: Dash & Forward & 25 Meter Gauge

Kick: (AIR) Jump & Jump
Stomp: (AIR) Down & Dash
Cyclone: (AIR) Dash & Forward & 50 Meter Gauge
Flip: (AIR) Dash & Up & 50 Meter Gauge


WE WILL FIND HIM...
FLOOR 0..."""

			4:
				$CanvasLayer/Label.text = """I lay here
blind,
Yet tracing your silhouette
through the thickest shadows.
mute,
Yet singing your name
inside my silence.
deaf,
Yet feeling your breath
move like music through my ribs.
paralyzed,
Yet letting the wind become my hands,
caressing your skin
in every passing breeze.
dead,
Yet baragaining with light
to let me linger beside you,
I lay here weightless,
because I poured my sight into your eyes,
sewed my ears where yours once strained to
hear,
pressed my voice into your throat,
and on my deathbed
I prayed my last breath
into your lungs.
only so you might have the sense
to spare me a thought.
though I used to hope that you would
see me
the way I saw you,
hear me the way I heard you,
love me
the way I loved you.
But who could love a body
stripped of every limb by love?
who could love a soul
emptied by devotion? ~ Kim"""
			8:
				$CanvasLayer/Label.text = """before I even knew it, my heart had decided.
It saw something I wasn't ready for,
wrote a story I hadn't planned to read.
Not a fleeting chapter, but a forever.
Or so I thought.

I broke down,
under the weight of emotions I never trained for.
And as I unraveled, so did he.
Two souls, two traumas,
crashing into each other,
trying to hold on,
trying to heal.

The first break was an explosion.
The second was a quiet devastation.
Because I saw the man he could become,
the man I wanted beside me
but not yet, not now.
I had to let go of the dream,
had to break my own heart,
before time could do it for me.

But oh, how he knew me.
More than my mother, more than my closest friends.
He held pieces of me no one else had seen.

And now, in moments of triumph,
his name still lingers on my tongue.
When the world feels too much or too little,
it is his absence I still sit with.

Yet, through all the ache,
I have become stronger, wiser, unshaken.
a woman who learned love,
and in losing it,
found herself. ~ Rose"""
			12:
				$CanvasLayer/Label.text = """I do think that it happened the way it was supposed to,
Now you can't hold on to this experience,
this person and feel very, very upset and feel almost
like it was your fault that you lost them.

Or you can realize that it not working taught
you so much more that you would never know beforehand.
It's really difficult when you love somebody,
and you don't want to let them go
because you know it will make your life very different.

It will make you feel more alone.
It will probably expose a lot of the things
that you've been distracting yourself from,
like your lack of self-worth and wrapping your entire identity
into another person just so you can feel less alone."""
			16:
				$CanvasLayer/Label.text = """It feels great to have somebody by your side throughout everything.
It feels great to love them throughout everything, and them loving you back.

It makes you alive.
It makes every action you do for them feel more worth it than the last.
It makes you feel unstoppable.
It makes you complete.

On one very cold day, when that person steps out the front door, your heart sinks.

You start to feel so, so cold.

It makes you stop.
It makes every action feel worse than the last.
It makes you feel vulnerable.
It makes you incomplete.

All that's left to be pondered is how much longer until everything else falls apart. ~ kevin"""
			20:
				$CanvasLayer/Label.text = """		Hang on to your dreams,
		the future is built on dreams
	~ metalsonikfan1

				In Honor of
				
				SilentDProductions
				BlackDevilX
				Etika
				Charlotte"""
			24:
				$CanvasLayer/Label.text = """Life isn't about what you have,
how talented you are,
or even what you are.
				
It's about the relationships you make,
The memories you have,
and the lessons you learn from them.
				
Now go make more memories!"""
			28:
				$CanvasLayer/Label.text = """this really was a sonic escape ~ Neonocto"""
			_:
				$CanvasLayer/Label.text = tr("Current Floor: ") + str(20 - Test.level)

	_center_page()


# The page's text sits in the middle of the screen, shrinking a long one
func _center_page() -> void:
	var label: RichTextLabel = $CanvasLayer/Label
	await get_tree().process_frame   # once it has worked out how tall the text is
	if not is_instance_valid(label):
		return
	var view := get_viewport().get_visible_rect().size
	var tall := float(label.get_content_height())
	label.size.y = tall
	var fit := minf(PAGE_SCALE, (view.y - PAGE_MARGIN * 2.0) / maxf(tall, 1.0))
	label.scale = Vector2(fit, fit)
	label.position = (view - label.size * fit) * 0.5


func _on_timer_timeout() -> void:
	if Test.level > 0 and Test.level != 20:
		if musicplay == false and use_alt == false:
			if Test.level == 24:
				$AudioStreamPlayer2D.stream = load("res://Scenes/Music/0903.MP3")
			$AudioStreamPlayer2D.volume_db = -40  # start very quiet
			$AudioStreamPlayer2D.play()
			
			var tween = create_tween()
			tween.tween_property(
				$AudioStreamPlayer2D,
				"volume_db",
				-10,        # target volume (normal volume)
				2.0         # fade time in seconds
			)
			
			musicplay = true
		
func toggle_text():
	var sprite = $CanvasLayer/TextSprite
	if use_alt:
		sprite = $CanvasLayer/TextSprite2
		
	var label = $CanvasLayer/Label
	
	var tween = create_tween()
	tween.set_parallel(true)

	# If currently invisible → fade in
	if sprite.modulate.a == 0:
		# Hide the button on floor 0 and on floor 24 and beyond
		$CanvasLayer/Button.visible = Test.level != 0 and Test.level < 24 and (not Net.online or Net.is_host)
		sprite.visible = true
		label.visible = true
		
		tween.tween_property(sprite, "modulate:a", 0.66, 0.3)
		tween.tween_property(label, "modulate:a", 1.0, 0.3)
	else:
		# Fade out
		tween.tween_property(sprite, "modulate:a", 0.0, 0.3)
		tween.tween_property(label, "modulate:a", 0.0, 0.3)
		
		# After fade finishes, hide them
		tween.finished.connect(func():
			sprite.visible = false
			label.visible = false
			$CanvasLayer/Button.visible = false
		)


func _on_button_pressed() -> void:
	var sprite = $CanvasLayer/TextSprite
	if use_alt:
		sprite = $CanvasLayer/TextSprite2
		
	var label = $CanvasLayer/Label
	
	var tween = create_tween()
	tween.set_parallel(true)
	GlobalSignals.emit_signal("vision")

	
	tween.tween_property(sprite, "modulate:a", 0.0, 0.3)
	tween.tween_property(label, "modulate:a", 0.0, 0.3)
		
		# After fade finishes, hide them
	tween.finished.connect(func():
		sprite.visible = false
		label.visible = false
		$CanvasLayer/Button.visible = false
		await get_tree().create_timer(3.0).timeout
		(Engine.get_main_loop() as SceneTree).change_scene_to_file("res://FinalCutscene/vision.tscn")
)


# Rest tree options
var _extra_buttons: Array[Button] = []
var _soon_label: Label

const PAGE_SCALE := 1.4      # how big the page's text is
const PAGE_MARGIN := 24.0    # a long page shrinks to keep this much room above and below it
const OPTIONS_AT := Vector2(1296, 488)   # the bottom option

func _add_menu_options() -> void:
	var watch: Button = $CanvasLayer/Button
	watch.position = OPTIONS_AT
	var gap := watch.size.y + 12.0
	var entries := [["Chao\nGarden", "Chao Garden"], ["Salvage", "Salvage"]]
	for i in entries.size():
		var b := watch.duplicate(0) as Button
		b.name = entries[i][1].replace(" ", "")
		b.text = entries[i][0]
		b.position = watch.position - Vector2(0, gap * (i + 1))
		b.visible = false
		var what: String = entries[i][1]
		b.pressed.connect(func(): _coming_soon(what, b))
		if what == "Chao Garden":
			b.disabled = true            # greyed out: not ready yet
			b.focus_mode = Control.FOCUS_NONE
		elif what == "Salvage" and Test.salvage_done_level == Test.level:
			b.disabled = true            # already been in from this rest area
			b.focus_mode = Control.FOCUS_NONE
		watch.get_parent().add_child(b)
		_extra_buttons.append(b)
	# The way out: you can't walk off while the page is open
	var close := watch.duplicate(0) as Button
	close.name = "Close"
	close.text = "Close"
	close.position = watch.position + Vector2(0, gap)
	close.visible = false
	close.pressed.connect(_close_page)
	watch.get_parent().add_child(close)
	_extra_buttons.append(close)
	_soon_label = Label.new()
	_soon_label.name = "ComingSoon"
	_soon_label.add_theme_font_size_override("font_size", 26)
	_soon_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_soon_label.add_theme_constant_override("outline_size", 8)
	_soon_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_soon_label.size = Vector2(400, 40)
	_soon_label.visible = false
	watch.get_parent().add_child(_soon_label)


func _close_page() -> void:
	if $CanvasLayer/Label.visible:
		_toggle_page()


func _exit_tree() -> void:
	_shop_as(false)
	Test.reading_page = false   # leaving the floor with the page up


func _coming_soon(what: String, from: Button) -> void:
	if what == "Salvage":
		if Test.salvage_done_level == Test.level:
			return   # once per rest area		# The Salvage mini game
		# The Rewrite tree's Salvage is a nastier one
		Test.salvage_danger = use_alt
		# Online, 1P takes everyone in together
		if Net.online:
			if Net.is_host:
				Net.start_salvage()
			else:
				_soon_label.position = from.position + Vector2(0, -48)
				_soon_label.size = Vector2(from.size.x, 40)
				_soon_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
				_soon_label.text = "1P starts Salvage"
				_soon_label.visible = true
				_soon_label.modulate.a = 1.0
				var t := _soon_label.create_tween()
				t.tween_interval(1.6)
				t.tween_property(_soon_label, "modulate:a", 0.0, 0.4)
			return
		# Fade to black, the elevator, SALVAGE typed out, then in
		preload("res://Scenes/Salvage/salvage_transition.gd").go(get_tree())
		return


# Controller When the page opens, the top button you can pick gets focus
var _focus_before: Control = null
var _had_focus_page := false


# The buttons you can pick right now, top to bottom
func _pickable_buttons() -> Array[Button]:
	var out: Array[Button] = []
	for b in _extra_buttons + [$CanvasLayer/Button]:
		if b.visible and not b.disabled:
			out.append(b)
	out.sort_custom(func(x, y): return x.position.y < y.position.y)
	return out


func _top_button() -> Button:
	var list := _pickable_buttons()
	return list[0] if not list.is_empty() else null


func _update_focus() -> void:
	var label: Control = $CanvasLayer/Label
	var open: bool = label.visible and label.modulate.a > 0.5
	var list := _pickable_buttons()
	if open and not list.is_empty():
		# Up/down go to the next pickable button
		for i in list.size():
			var b := list[i]
			var me := b.get_path()
			b.focus_neighbor_top = list[i - 1].get_path() if i > 0 else me
			b.focus_neighbor_bottom = list[i + 1].get_path() if i < list.size() - 1 else me
			b.focus_neighbor_left = me
			b.focus_neighbor_right = me
			b.focus_previous = b.focus_neighbor_top
			b.focus_next = b.focus_neighbor_bottom
		var owner := get_viewport().gui_get_focus_owner()
		if not _had_focus_page or not (owner in list):
			list[0].grab_focus()
		_had_focus_page = true
	elif _had_focus_page:
		_had_focus_page = false
		var owner := get_viewport().gui_get_focus_owner()
		if owner and (owner in _extra_buttons or owner == $CanvasLayer/Button):
			owner.release_focus()



# The Klonoa and NiGHTS market
var _market_open := false
var _market: VBoxContainer
var _market_button: Button

const SALVAGE_SCENE := "res://Scenes/Salvage/salvage.tscn"
const MARKET_PAGE := preload("res://Sprites/Obstacles/RestTree/ightlona.png")   # NiGHTS and Klonoa, four frames across
const MARKET_PAGE_FRAMES := 4
const MARKET_WIDTH := 1000.0   # the list's two columns together
const MARKET_COLUMNS := 2


# The market's page
func _market_page() -> void:
	var sprite: AnimatedSprite2D = $CanvasLayer/TextSprite
	var old_height := float(sprite.sprite_frames.get_frame_texture("default", 0).get_height())
	var sheet := MARKET_PAGE
	var frames := SpriteFrames.new()
	frames.set_animation_speed("default", sprite.sprite_frames.get_animation_speed("default"))
	var w := sheet.get_width() / MARKET_PAGE_FRAMES
	for i in MARKET_PAGE_FRAMES:
		var cell := AtlasTexture.new()
		cell.atlas = sheet
		cell.region = Rect2(i * w, 0, w, sheet.get_height())
		frames.add_frame("default", cell)
	sprite.sprite_frames = frames
	var k := old_height / float(sheet.get_height())
	sprite.scale *= k
	# what's drawn with it, like the dark backdrop, stays the size and place it was
	for c in sprite.get_children():
		if c is Control:
			c.scale /= k
			c.position /= k
	sprite.play("default")


func _add_market() -> void:
	var watch: Button = $CanvasLayer/Button
	var b := watch.duplicate(0) as Button
	b.name = "Market"
	b.text = "Market"
	b.position = watch.position - Vector2(0, (watch.size.y + 12.0) * (_extra_buttons.size() + 1))
	b.visible = false
	b.pressed.connect(_open_market)
	var nothing_to_trade := use_alt and not Test.owned_items.any(func(path): return (load(path) as SalvageItem).tradeable())
	if Test.coop_enabled:
		nothing_to_trade = false   # co-op: it depends on who opens it
	if _market_used_up() or nothing_to_trade:
		b.disabled = true   # already picked one here, or nothing of yours to trade
		b.focus_mode = Control.FOCUS_NONE
	watch.get_parent().add_child(b)
	_extra_buttons.append(b)
	_market_button = b


# Head Start, on the first rest tree: your last run's score buys a later floor to start on
func _add_head_start() -> void:
	var watch: Button = $CanvasLayer/Button
	var b := watch.duplicate(0) as Button
	b.name = "HeadStart"
	b.text = "Head\nStart"
	b.position = watch.position - Vector2(0, (watch.size.y + 12.0) * (_extra_buttons.size() + 1))
	b.visible = false
	b.pressed.connect(_open_head_start)
	watch.get_parent().add_child(b)
	_extra_buttons.append(b)


# Online it's everyone's score together
func _head_start_score() -> int:
	return Net.team_score() if Net.online else Test.head_start_score()

func _head_start_max() -> int:
	if Net.online:
		return Test.head_start_floor(Net.team_score(), Net.team_deepest())
	return Test.head_start_floor()


func _open_head_start() -> void:
	if _market_open:
		return
	var label: RichTextLabel = $CanvasLayer/Label
	_market_open = true
	label.self_modulate.a = 0.0
	$CanvasLayer/Button.visible = false
	_market = VBoxContainer.new()
	_market.add_theme_constant_override("separation", 10)
	$CanvasLayer.add_child(_market)
	_market.resized.connect(_center_market)
	var have := Label.new()
	have.text = ("Team score to spend: %d" if Net.online else "Score to spend: %d") % _head_start_score()
	have.add_theme_font_size_override("font_size", 22)
	have.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_market.add_child(have)
	var first: Button = null
	for f in range(2, _head_start_max() + 1):
		if f % 4 == 0:
			continue   # boss floors
		var cost: int = (f - 1) * Test.HEAD_START_SCORE
		var pick := Button.new()
		pick.text = tr("Floor %d   (%d score)") % [20 - f, cost]
		pick.add_theme_font_size_override("font_size", 22)
		pick.pressed.connect(_head_start_to.bind(f, cost))
		_market.add_child(pick)
		if first == null:
			first = pick
	var back := Button.new()
	back.text = "Back"
	back.add_theme_font_size_override("font_size", 22)
	back.pressed.connect(_close_market)
	_market.add_child(back)
	_center_market.call_deferred()
	(first if first else back).grab_focus()


func _head_start_to(floor_level: int, cost: int) -> void:
	if Net.online:
		Net.head_start(floor_level, cost)   # takes everyone along
		return
	Test.last_score = maxi(Test.last_score - cost, 0)
	Test.save_progress()
	Test.level = floor_level
	load("res://Scripts/Level/level_generator.gd").rest_done_level = -1
	get_tree().change_scene_to_file("res://Scenes/Level/test3.tscn")


# The items Salvage can have, from its scene
# Ring Roulette, on the regular rest tree
func _add_roulette() -> void:
	_add_market()
	_market_button.name = "RingRoulette"
	_market_button.text = "Ring\nRoulette"
	_market_button.disabled = false
	_market_button.focus_mode = Control.FOCUS_ALL
	_market_button.pressed.disconnect(_open_market)
	_market_button.pressed.connect(_open_roulette)


func _open_roulette() -> void:
	if _market_open:
		return
	_market_open = true
	$CanvasLayer/Label.self_modulate.a = 0.0   # the page stays open behind it
	$CanvasLayer/Button.visible = false
	var r = preload("res://Scripts/Level/ring_roulette.gd").new()
	r.who = _shopper if is_instance_valid(_shopper) else null
	r.closed.connect(_close_market)
	_market = r
	$CanvasLayer.add_child(r)
	r.resized.connect(_center_market)
	_center_market.call_deferred()


func _market_items() -> Array:
	return preload("res://Scripts/Level/boss_perk.gd").salvage_items().duplicate()   # just the items, not all of Salvage


func _open_market() -> void:
	if _market_open:
		return
	_shop_as(true)   # co-op: the market's for whoever opened the page
	if Test.market_done_level == Test.level:
		_shop_as(false)
		return
	if use_alt:
		_open_trade()
		return
	var label: RichTextLabel = $CanvasLayer/Label
	_market_open = true
	label.self_modulate.a = 0.0   # the page stays open behind the stall's list
	$CanvasLayer/Button.visible = false
	_market = VBoxContainer.new()
	_market.add_theme_constant_override("separation", 12)
	$CanvasLayer.add_child(_market)
	_market.resized.connect(_center_market)   # in the middle whatever its size turns out to be
	# Two columns, so the whole list fits on the screen
	var grid := GridContainer.new()
	grid.columns = MARKET_COLUMNS
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 8)
	_market.add_child(grid)
	var first: Button = null
	for kind in _market_items():
		if kind.effect == SalvageItem.Effect.SKIP_FLOORS and (Net.online or not SalvageItem.can_skip(Test.level)):
			continue
		var item := Button.new()
		item.text = kind.says()
		item.add_theme_font_size_override("font_size", 22)
		item.custom_minimum_size.x = MARKET_WIDTH / MARKET_COLUMNS
		item.pressed.connect(_take_free.bind(kind))
		grid.add_child(item)
		if first == null:
			first = item
	var back := Button.new()
	back.text = "Back"
	back.add_theme_font_size_override("font_size", 22)
	back.pressed.connect(_close_market)
	_market.add_child(back)
	_center_market.call_deferred()
	if first:
		first.grab_focus()


func _center_market() -> void:
	if is_instance_valid(_market):
		var view := get_viewport().get_visible_rect().size
		_market.reset_size()
		_market.position = (view - _market.size) * 0.5


func _close_market() -> void:
	_market_open = false
	_shop_as(false)
	if Test.coop_enabled and is_instance_valid(_market_button) and _market_button.name != "RingRoulette":
		_market_button.disabled = _market_used_up()
		_market_button.focus_mode = Control.FOCUS_NONE if _market_button.disabled else Control.FOCUS_ALL
	if is_instance_valid(_market):
		_market.queue_free()
	var label: RichTextLabel = $CanvasLayer/Label
	label.self_modulate.a = 1.0
	$CanvasLayer/Button.visible = label.visible and Test.level != 0 and Test.level < 24 and (not Net.online or Net.is_host)
	_had_focus_page = false


func _take_free(kind: SalvageItem) -> void:
	Test.market_done_level = Test.level
	_market_button.disabled = true
	_market_button.focus_mode = Control.FOCUS_NONE
	$CanvasLayer/PageSfx.stream = load("res://Sounds/SFX/page-flip-01a.mp3")
	$CanvasLayer/PageSfx.play()
	_close_market()
	Test.salvage_items += 1
	_hand_over(kind)


# CO-OP: each player gets their own pick, and it's theirs
var _shopper: Node = null
var _shop_swapped := false

# Who pressed up to open the page
func _who_opened() -> Node:
	var inside := []
	for a in get_overlapping_areas():
		if _is_you(a):
			inside.append(a.get_parent())
	for p in inside:
		var pre = p.get("input_prefix")
		if pre is String and pre != "" and Input.is_action_just_pressed(pre + "ui_up"):
			return p
	return inside[0] if not inside.is_empty() else null

# Player 2's upgrades swapped in while they shop
func _shop_as(on: bool) -> void:
	if Test.is_p2(_shopper) and _shop_swapped != on:
		Test.swap_p2()
		_shop_swapped = on

# Both players (or you, on your own) have had their pick here
func _market_used_up() -> bool:
	var done: bool = Test.market_done_level == Test.level
	if Test.coop_enabled and not Net.online:
		done = done and int(Test.p2_up.market_done_level) == Test.level
	return done


# What an item does once it's yours
func _hand_over(kind: SalvageItem) -> void:
	var who = _shopper if is_instance_valid(_shopper) else null
	match kind.effect:
		SalvageItem.Effect.RINGS:
			if who:
				who.my_rings += kind.amount
			else:
				Test.rings += kind.amount
		SalvageItem.Effect.FULL_METER_EACH_FLOOR:
			Test.as_player(who, kind.give)
			if who:
				who.my_meter = Test.max_meter(who)
			else:
				Test.meter = Test.maxmeter
		SalvageItem.Effect.SKIP_FLOORS:
			if SalvageItem.can_skip(Test.level):
				# Straight on: this many floors further down
				Test.level = SalvageItem.skipped_to(Test.level, kind.amount)
				var lg = load("res://Scripts/Level/level_generator.gd")
				lg.rest_done_level = -1
				get_tree().change_scene_to_file("res://Scenes/Level/test3.tscn")
		_:
			Test.as_player(who, kind.give)


# Rewrite's market
var _trade_give: SalvageItem = null


func _open_trade() -> void:
	_market_open = true
	$CanvasLayer/Label.self_modulate.a = 0.0
	$CanvasLayer/Button.visible = false
	_trade_list(null)


# The list: first your items
func _trade_list(giving: SalvageItem) -> void:
	_trade_give = giving
	if is_instance_valid(_market):
		_market.queue_free()
	_market = VBoxContainer.new()
	_market.add_theme_constant_override("separation", 12)
	$CanvasLayer.add_child(_market)
	_market.resized.connect(_center_market)
	var head := Label.new()
	head.text = "Give" if giving == null else "Get"
	head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	head.add_theme_font_size_override("font_size", 26)
	_market.add_child(head)
	var grid := GridContainer.new()
	grid.columns = MARKET_COLUMNS
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 8)
	_market.add_child(grid)
	var first: Button = null
	var kinds: Array = []
	if giving == null:
		for path in Test.owned_items:
			var k := load(path) as SalvageItem
			if k and k.tradeable():
				kinds.append(k)
	else:
		for k in _market_items():
			if k.resource_path == giving.resource_path:
				continue
			if k.effect == SalvageItem.Effect.SKIP_FLOORS and (Net.online or not SalvageItem.can_skip(Test.level)):
				continue
			kinds.append(k)
	for k in kinds:
		var item := Button.new()
		item.text = k.says()
		item.add_theme_font_size_override("font_size", 22)
		item.custom_minimum_size.x = MARKET_WIDTH / MARKET_COLUMNS
		if giving == null:
			item.pressed.connect(_trade_list.bind(k))
		else:
			item.pressed.connect(_trade.bind(k))
		grid.add_child(item)
		if first == null:
			first = item
	var back := Button.new()
	back.text = "Back"
	back.add_theme_font_size_override("font_size", 22)
	back.pressed.connect(_close_market if giving == null else _trade_list.bind(null))
	_market.add_child(back)
	_center_market.call_deferred()
	(first if first else back).grab_focus()


func _trade(getting: SalvageItem) -> void:
	if _trade_give == null:
		return
	Test.market_done_level = Test.level
	_market_button.disabled = true
	_market_button.focus_mode = Control.FOCUS_NONE
	$CanvasLayer/PageSfx.stream = load("res://Sounds/SFX/rewrite-laughing-lol.mp3")
	$CanvasLayer/PageSfx.play()
	_trade_give.take_back()
	_trade_give = null
	_close_market()
	_hand_over(getting)
