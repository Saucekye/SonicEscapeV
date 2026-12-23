class_name DialogueManagerExampleBalloon extends CanvasLayer
## A basic dialogue balloon for use with Dialogue Manager.

## Hatsune Miku?!?
@onready var miku: TextureRect = $Balloon/Miku

## The dialogue resource
@export var dialogue_resource: DialogueResource

## Start from a given title when using balloon as a Node in a scene.
@export var start_from_title: String = ""

## If running as a Node in a scene then auto start the dialogue.
@export var auto_start: bool = false

## The action to use for advancing the dialogue
@export var next_action: StringName = &"ui_accept"

# The controller button and the key that press the scene's SKIP button
const SKIP_BUTTON := JOY_BUTTON_START
const SKIP_KEY := KEY_ESCAPE

## The action to use to skip typing the dialogue
@export var skip_action: StringName = &"ui_cancel"

## A sound player for voice lines (if they exist).
@onready var audio_stream_player: AudioStreamPlayer = %AudioStreamPlayer

## Sound effect played as each character appears.
@onready var text_sfx: AudioStreamPlayer = $TextSFX

## Text sound settings
@export var beep_interval: float = 0.07
@export var beep_volume_db: float = -12.0

var beep_cooldown: float = 0.0
var inside_asterisks: bool = false

## Temporary game states
var temporary_game_states: Array = []

## See if we are waiting for the player
var is_waiting_for_input: bool = false

## See if we are running a long mutation and should hide the balloon
var will_hide_balloon: bool = false

## A dictionary to store any ephemeral variables
var locals: Dictionary = {}

var _locale: String = TranslationServer.get_locale()

## Show HATSUNE MIKU?!?
@export var show_miku: bool = false

## Make dialogue skippable or not
@export var skippable_dialogue: bool = true


## The current line
var dialogue_line: DialogueLine:
	set(value):
		if value:
			dialogue_line = value
			apply_dialogue_line()
		else:
			# The dialogue has finished so close the balloon
			if owner == null:
				queue_free()
			else:
				hide()
	get:
		return dialogue_line


## A cooldown timer for delaying the balloon hide when encountering a mutation.
var mutation_cooldown: Timer = Timer.new()

## The base balloon anchor
@onready var balloon: Control = %Balloon

## The label showing the name of the currently speaking character
@onready var character_label: RichTextLabel = %CharacterLabel

## The label showing the currently spoken dialogue
@onready var dialogue_label: DialogueLabel = %DialogueLabel

## The menu of responses
@onready var responses_menu: DialogueResponsesMenu = %ResponsesMenu


func _ready() -> void:
	balloon.hide()
	# Online: skipping a cutscene skips it for everyone
	add_to_group("cutscene_balloon")
	var skip_button := get_node_or_null("Button") as Button
	if skip_button:
		skip_button.pressed.connect(func(): Net.cutscene_skipped())

	Engine.get_singleton("DialogueManager").mutated.connect(_on_mutated)

	# Connect the letter sound signal.
	if not dialogue_label.spoke.is_connected(_on_dialogue_spoke):
		dialogue_label.spoke.connect(_on_dialogue_spoke)

	# If the responses menu doesn't have a next action set, use this one.
	if responses_menu.next_action.is_empty():
		responses_menu.next_action = next_action

	mutation_cooldown.timeout.connect(_on_mutation_cooldown_timeout)
	add_child(mutation_cooldown)

	if auto_start:
		if not is_instance_valid(dialogue_resource):
			assert(false, DMConstants.get_error_message(
				DMConstants.ERR_MISSING_RESOURCE_FOR_AUTOSTART
			))
		start()


## Play typing sounds outside of asterisk actions.
func _on_dialogue_spoke(
	letter: String,
	_letter_index: int,
	_speed: float
) -> void:
	if text_sfx.stream == null:
		return

	# An asterisk starts or ends a silent action.
	if letter == "*":
		inside_asterisks = not inside_asterisks
		return

	# Don't play sounds inside *actions*.
	if inside_asterisks:
		return

	# Ignore spaces and line breaks.
	if letter.strip_edges().is_empty():
		return

	# Limit how frequently the sound plays.
	if beep_cooldown > 0.0:
		return

	text_sfx.volume_db = beep_volume_db
	text_sfx.play()
	beep_cooldown = beep_interval


## Reduce the beep cooldown over time.
func _process(delta: float) -> void:
	beep_cooldown = maxf(0.0, beep_cooldown - delta)


func _unhandled_input(_event: InputEvent) -> void:
	# Only the balloon is allowed to handle input while it's showing (hidden: let pause through)
	if not (balloon and balloon.is_visible_in_tree()):
		return
	get_viewport().set_input_as_handled()


# Start on a controller, or Escape, presses the cutscene's SKIP button (a Button
# child, when the scene gives the balloon one)
func _input(event: InputEvent) -> void:
	var pad: bool = event is InputEventJoypadButton and event.pressed and event.button_index == SKIP_BUTTON
	var key: bool = event is InputEventKey and event.pressed and not event.echo and event.keycode == SKIP_KEY
	if not (pad or key):
		return
	var skip_button := get_node_or_null("Button") as Button
	if skip_button and skip_button.is_visible_in_tree() and not skip_button.disabled:
		get_viewport().set_input_as_handled()
		skip_button.pressed.emit()


func _notification(what: int) -> void:
	# Detect a change of locale and update the dialogue line.
	if (
		what == NOTIFICATION_TRANSLATION_CHANGED
		and _locale != TranslationServer.get_locale()
		and is_instance_valid(dialogue_label)
	):
		_locale = TranslationServer.get_locale()

		var visible_ratio: float = dialogue_label.visible_ratio
		dialogue_line = await dialogue_resource.get_next_dialogue_line(
			dialogue_line.id
		)

		if visible_ratio < 1:
			dialogue_label.skip_typing()


## Start some dialogue.
func start(
	with_dialogue_resource: DialogueResource = null,
	title: String = "",
	extra_game_states: Array = []
) -> void:
	temporary_game_states = [self] + extra_game_states
	is_waiting_for_input = false

	if is_instance_valid(with_dialogue_resource):
		dialogue_resource = with_dialogue_resource

	if not title.is_empty():
		start_from_title = title

	dialogue_line = await dialogue_resource.get_next_dialogue_line(
		start_from_title,
		temporary_game_states
	)
	show()


## Apply any changes to the balloon given a new DialogueLine.
func apply_dialogue_line() -> void:
	mutation_cooldown.stop()

	# Reset sound state for each new line.
	beep_cooldown = 0.0
	inside_asterisks = false

	is_waiting_for_input = false
	balloon.focus_mode = Control.FOCUS_ALL
	balloon.grab_focus()

	character_label.visible = not dialogue_line.character.is_empty()
	character_label.text = tr(dialogue_line.character, "dialogue")

	dialogue_label.hide()
	dialogue_label.dialogue_line = dialogue_line

	responses_menu.hide()
	responses_menu.responses = dialogue_line.responses

	# Show our balloon.
	balloon.show()
	will_hide_balloon = false

	dialogue_label.show()

	# Online: someone already moved this line on (they got here first): follow them
	var key := _line_key()
	var gone_on = Net.dialogue_heard(key)
	if gone_on != null:
		get_tree().create_timer(0.4).timeout.connect(func(): net_advance(key, gone_on))

	if not dialogue_line.text.is_empty():
		dialogue_label.type_out()
		await dialogue_label.finished_typing

	# Wait for next line.
	if dialogue_line.has_tag("voice"):
		audio_stream_player.stream = load(
			dialogue_line.get_tag_value("voice")
		)
		audio_stream_player.play()
		await audio_stream_player.finished
		next(dialogue_line.next_id)

	elif dialogue_line.responses.size() > 0:
		balloon.focus_mode = Control.FOCUS_NONE
		responses_menu.show()

	elif dialogue_line.time != "":
		var time: float = (
			dialogue_line.text.length() * 0.02
			if dialogue_line.time == "auto"
			else dialogue_line.time.to_float()
		)
		await get_tree().create_timer(time).timeout
		next(dialogue_line.next_id)

	else:
		is_waiting_for_input = true
		balloon.focus_mode = Control.FOCUS_ALL
		balloon.grab_focus()


## Go to the next line.
func next(next_id: String) -> void:
	dialogue_line = await dialogue_resource.get_next_dialogue_line(
		next_id,
		temporary_game_states
	)


#region Signals

func _on_mutation_cooldown_timeout() -> void:
	if will_hide_balloon:
		will_hide_balloon = false
		balloon.hide()


func _on_mutated(_mutation: Dictionary) -> void:
	if not _mutation.is_inline:
		is_waiting_for_input = false
		will_hide_balloon = true
		mutation_cooldown.start(0.1)


func _on_balloon_gui_input(event: InputEvent) -> void:
	if not skippable_dialogue:
		return

	# Skip typing when the player clicks or presses the skip action.
	if dialogue_label.is_typing:
		var mouse_was_clicked: bool = (
			event is InputEventMouseButton
			and event.button_index == MOUSE_BUTTON_LEFT
			and event.is_pressed()
		)
		var skip_button_was_pressed: bool = event.is_action_pressed(
			skip_action
		)

		if mouse_was_clicked or skip_button_was_pressed:
			get_viewport().set_input_as_handled()
			dialogue_label.skip_typing()
			return

	if not is_waiting_for_input:
		return

	if dialogue_line.responses.size() > 0:
		return

	# The balloon itself is clickable when there are no responses.
	get_viewport().set_input_as_handled()

	if (
		event is InputEventMouseButton
		and event.is_pressed()
		and event.button_index == MOUSE_BUTTON_LEFT
	):
		_player_next(dialogue_line.next_id)

	elif (
		event.is_action_pressed(next_action)
		and get_viewport().gui_get_focus_owner() == balloon
	):
		_player_next(dialogue_line.next_id)


func _on_responses_menu_response_selected(
	response: DialogueResponse
) -> void:
	_player_next(response.next_id)


# Online: everyone reads the dialogue together. When anyone moves it on (or picks an
# answer), it moves on for everyone
func _line_key() -> String:
	if dialogue_line == null or dialogue_resource == null:
		return ""
	return "%s|%s" % [dialogue_resource.resource_path, dialogue_line.id]


func _player_next(next_id: String) -> void:
	Net.dialogue_advanced(_line_key(), next_id)
	next(next_id)


# Someone else moved this line on
func net_advance(key: String, next_id: String) -> void:
	if key == "" or key != _line_key():
		return
	if dialogue_label.is_typing:
		dialogue_label.skip_typing()
		await get_tree().process_frame
		if key != _line_key():
			return
	next(next_id)

#endregion


func _on_node_2d_dialogue() -> void:
	balloon.visible = true

	var button = get_node_or_null("Button")
	if button:
		button.visible = true

	start()


func _on_node_2d_next() -> void:
	next(dialogue_line.next_id)


func _on_animated_sprite_2d_next() -> void:
	next(dialogue_line.next_id)


func _on_node_2d_skip() -> void:
	balloon.visible = false


func _on_button_pressed() -> void:
	balloon.visible = false
	$Button.visible = false
