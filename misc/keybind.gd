extends Control

var waiting_for_rebind = false
var action_to_rebind = ""
var button_being_rebound = null

# Dictionary to store original default bindings: {action_name: [events]}
var default_bindings = {}

# CO-OP: Player 2 sets their own binds here too
var p2 := false
var _who_row: HBoxContainer

func _ready() -> void:
	_who_row = $ForJump.duplicate() as HBoxContainer
	_who_row.name = "Who"
	_who_row.get_node("Label").text = "Player"
	var who_button: Button = _who_row.get_node("Button")
	who_button.focus_mode = Control.FOCUS_ALL
	who_button.pressed.connect(_toggle_who)
	add_child(_who_row)
	move_child(_who_row, $ForJump.get_index())
	# Assign metadata and connect all buttons
	$ForJump/Button.set_meta("action_name", "ui_accept")
	$forDash/Button.set_meta("action_name", "airspin")
	$forDash2/Button.set_meta("action_name", "airup")
	$forTricks/Button.set_meta("action_name", "trick")
	$Left/Button.set_meta("action_name", "ui_left")
	$Right/Button.set_meta("action_name", "ui_right")
	$Up/Button.set_meta("action_name", "ui_up")
	$Down/Button.set_meta("action_name", "ui_down")
	
	for button in [
		$ForJump/Button,
		$forDash/Button,
		$forDash2/Button,  # FIXED: Added missing button
		$forTricks/Button,
		$Left/Button,
		$Right/Button,
		$Up/Button,
		$Down/Button
	]:
		button.focus_mode = Control.FOCUS_ALL
		button.connect("pressed", Callable(self, "_on_bind_button_pressed").bind(button))
	
	# Store initial bindings as defaults
	_backup_default_bindings()
	
	_update_button_texts()


func _toggle_who() -> void:
	p2 = not p2
	_update_button_texts()

func _backup_default_bindings() -> void:
	# FIXED: Added "airup" to the action list
	for action in ["ui_accept", "airspin", "airup", "trick", "ui_left", "ui_right", "ui_up", "ui_down"]:
		if InputMap.has_action(action):
			# Defaults come from the project settings, not the live InputMap
			var events = InputMap.action_get_events(action)
			var setting = ProjectSettings.get_setting("input/" + action)
			if setting is Dictionary and setting.has("events"):
				events = setting["events"]
			default_bindings[action] = []
			
			# Create DEEP COPIES of each event
			for event in events:
				var copied_event = _duplicate_event(event)
				if copied_event:
					default_bindings[action].append(copied_event)
		else:
			print("WARNING: Action '", action, "' does not exist in InputMap!")

func _duplicate_event(event: InputEvent) -> InputEvent:
	# Create a proper deep copy of an InputEvent
	if event is InputEventKey:
		var new_event = InputEventKey.new()
		new_event.keycode = event.keycode
		new_event.physical_keycode = event.physical_keycode
		new_event.unicode = event.unicode
		new_event.pressed = event.pressed
		return new_event
		
	elif event is InputEventJoypadButton:
		var new_event = InputEventJoypadButton.new()
		new_event.button_index = event.button_index
		new_event.pressed = event.pressed
		return new_event
		
	elif event is InputEventJoypadMotion:
		var new_event = InputEventJoypadMotion.new()
		new_event.axis = event.axis
		new_event.axis_value = event.axis_value
		return new_event
	
	return null

# Salvage: its own controls replace the level ones on this screen
const SALVAGE_ROWS := [["Forward", "forward"], ["Back", "back"], ["Left", "left"], ["Right", "right"],
	["Jump", "jump"], ["Sprint", "sprint"], ["Crouch", "crouch"], ["Interact", "interact"], ["Map", "map"], ["Trick", "trick"], ["Stun", "stun"],
	["Rhythm Left", "note_left"], ["Rhythm Down", "note_down"], ["Rhythm Up", "note_up"], ["Rhythm Right", "note_right"]]
var _salvage_rows: Array[HBoxContainer] = []
var salvage := false

func use_salvage_keys(on: bool) -> void:
	salvage = on
	if on and _salvage_rows.is_empty():
		for row in SALVAGE_ROWS:
			var r := $ForJump.duplicate() as HBoxContainer
			r.name = "Sv" + row[1]
			r.get_node("Label").text = row[0]
			var b: Button = r.get_node("Button")
			b.set_meta("action_name", "sv_" + row[1])
			b.pressed.connect(_on_bind_button_pressed.bind(b))
			add_child(r)
			move_child(r, $Button2.get_index())
			_salvage_rows.append(r)
	for n in [_who_row, $ForJump, $forDash, $forDash2, $forTricks, $Left, $Right, $Up, $Down]:
		n.visible = not on
	for r in _salvage_rows:
		r.visible = on
	_update_button_texts()


func first_button() -> Button:
	return _salvage_rows[0].get_node("Button") if salvage else _who_row.get_node("Button") as Button


func _on_bind_button_pressed(button: Button) -> void:
	action_to_rebind = button.get_meta("action_name")
	button_being_rebound = button
	waiting_for_rebind = true
	button.text = "Press a key or button..."
	button.grab_focus()
	print("Waiting for input for ", action_to_rebind)
	
	await get_tree().process_frame

func _input(event: InputEvent) -> void:
	if waiting_for_rebind:
		var should_rebind = false
		var new_event = null
		
		# Accept keyboard keys (but ignore Escape)
		if event is InputEventKey and event.pressed and event.keycode != KEY_ESCAPE:
			should_rebind = true
			new_event = event
		
		# Accept controller buttons
		elif event is InputEventJoypadButton and event.pressed:
			should_rebind = true
			new_event = event
		
		# Accept controller axes (analog sticks, triggers)
		elif event is InputEventJoypadMotion and abs(event.axis_value) > 0.5:
			should_rebind = true
			new_event = event
		
		if action_to_rebind.begins_with("sv_"):
			# Salvage: keyboard keys and mouse buttons
			should_rebind = (event is InputEventKey and event.pressed and event.keycode != KEY_ESCAPE) \
				or (event is InputEventMouseButton and event.pressed)
			new_event = event if should_rebind else null
			if should_rebind:
				_rebind_salvage(action_to_rebind, new_event)
				waiting_for_rebind = false
				button_being_rebound = null
				_update_button_texts()
				get_viewport().set_input_as_handled()
			return
		if should_rebind and new_event and p2:
			_rebind_p2(action_to_rebind, new_event)
			Test.save_p2_binds()
			waiting_for_rebind = false
			button_being_rebound = null
			_update_button_texts()
			get_viewport().set_input_as_handled()
			return
		if should_rebind and new_event:
			rebind_action(action_to_rebind, new_event)
			Test.save_keybinds()   # keep the change between runs
			waiting_for_rebind = false
			button_being_rebound = null
			_update_button_texts()
			print("Bound ", action_to_rebind, " to ", new_event.as_text())
			get_viewport().set_input_as_handled()

func rebind_action(action_name: String, new_event: InputEvent) -> void:
	if not InputMap.has_action(action_name):
		print("ERROR: Action '", action_name, "' does not exist in InputMap!")
		return
	
	# Check if this input is already bound to another action
	var conflicting_action = _find_action_with_event(new_event, action_name)
	
	if conflicting_action != "":
		var current_events = InputMap.action_get_events(action_name)
		
		print("Swapping bindings between '", action_name, "' and '", conflicting_action, "'")
		
		# Remove the conflicting event from the other action
		InputMap.action_erase_events(conflicting_action)
		
		# Give the conflicting action our old binding (if we had one)
		if current_events.size() > 0:
			var copied_event = _duplicate_event(current_events[0])
			if copied_event:
				InputMap.action_add_event(conflicting_action, copied_event)
	
	# Set the new binding for this action
	InputMap.action_erase_events(action_name)
	var copied_new_event = _duplicate_event(new_event)
	if copied_new_event:
		InputMap.action_add_event(action_name, copied_new_event)
	
	print("Bound '", action_name, "' to ", new_event.as_text())

func _find_action_with_event(event: InputEvent, exclude_action: String) -> String:
	# FIXED: Added "airup" to the action list
	for action in ["ui_accept", "airspin", "airup", "trick", "ui_left", "ui_right", "ui_up", "ui_down"]:
		if not InputMap.has_action(action):
			continue
		if action == exclude_action:
			continue
		
		for bound_event in InputMap.action_get_events(action):
			if _events_match(event, bound_event):
				return action
	
	return ""

# The key a physical key types on this keyboard
func _from_physical(code: Key) -> Key:
	if OS.has_feature("web"):
		return code
	return DisplayServer.keyboard_get_keycode_from_physical(code)

func _events_match(event1: InputEvent, event2: InputEvent) -> bool:
	if event1.get_class() != event2.get_class():
		return false
	
	if event1 is InputEventKey:
		# Project defaults only set the physical key
		var k1: int = event1.keycode if event1.keycode != 0 else _from_physical(event1.physical_keycode)
		var k2: int = event2.keycode if event2.keycode != 0 else _from_physical(event2.physical_keycode)
		return k1 == k2
	elif event1 is InputEventJoypadButton:
		return event1.button_index == event2.button_index
	elif event1 is InputEventJoypadMotion:
		return event1.axis == event2.axis and sign(event1.axis_value) == sign(event2.axis_value)
	
	return false

# Player 2's: same swapping as Player 1's, but only between their own
func _rebind_p2(action: String, e: InputEvent) -> void:
	var fresh := _duplicate_event(e)
	if fresh == null:
		return
	var old: Array = Test.p2_events(action)
	for other in Test.KEYBIND_ACTIONS:
		if other == action:
			continue
		for b in Test.p2_events(other):
			if _events_match(fresh, b):
				Test.p2_binds[other] = [_duplicate_event(old[0])] if not old.is_empty() else []
				break
	Test.p2_binds[action] = [fresh]


func _rebind_salvage(action: String, e: InputEvent) -> void:
	var saved := _duplicate_event(e) if e is InputEventKey else e.duplicate()
	if saved is InputEventMouseButton:
		saved.pressed = false
		saved.double_click = false
	Test.save_salvage_key(action.trim_prefix("sv_"), saved)
	for ev in InputMap.action_get_events(action):
		if ev.get_class() == saved.get_class():
			InputMap.action_erase_event(action, ev)
	InputMap.action_add_event(action, saved)


func restore_all_bindings() -> void:
	if salvage:
		var here := get_tree().current_scene
		if here and here.has_method("reset_keys"):
			here.reset_keys()
		else:
			Test.clear_salvage_keys()
		_update_button_texts()
		return
	if p2:
		Test.clear_p2_binds()
		_update_button_texts()
		return
	print("=== RESTORING TO DEFAULTS ===")
	
	# Restore all actions to their default state using DEEP COPIES
	for action_name in default_bindings.keys():
		if InputMap.has_action(action_name):
			InputMap.action_erase_events(action_name)
			
			for event in default_bindings[action_name]:
				var copied_event = _duplicate_event(event)
				if copied_event:
					InputMap.action_add_event(action_name, copied_event)
					print("Restored ", action_name, " to: ", copied_event.as_text())
	
	Test.clear_saved_keybinds()   # defaults again next run too
	print("All bindings restored to defaults")
	_update_button_texts()

func _update_button_texts() -> void:
	for r in _salvage_rows:
		var b: Button = r.get_node("Button")
		var action: String = b.get_meta("action_name")
		b.text = "Unbound"
		if InputMap.has_action(action):
			for e in InputMap.action_get_events(action):
				if e is InputEventKey:
					b.text = OS.get_keycode_string(e.keycode if e.keycode != 0 else _from_physical(e.physical_keycode))
					break
				if e is InputEventMouseButton:
					b.text = ["", "Left Click", "Right Click", "Middle Click"][e.button_index] if e.button_index <= 3 else tr("Mouse %d") % e.button_index
					break
	if _who_row:
		(_who_row.get_node("Button") as Button).text = "Player 2" if p2 else "Player 1"
	# FIXED: Added missing button
	for button in [
		$ForJump/Button,
		$forDash/Button,
		$forDash2/Button,
		$forTricks/Button,
		$Left/Button,
		$Right/Button,
		$Up/Button,
		$Down/Button
	]:
		var action = button.get_meta("action_name")
		
		if not InputMap.has_action(action):
			button.text = "ACTION NOT FOUND"
			continue
			
		var events = Test.p2_events(action) if p2 else InputMap.action_get_events(action)
		
		if events.size() > 0:
			var e0 = events[0]
			if e0 is InputEventKey and e0.keycode == 0 and e0.physical_keycode != 0:
				button.text = OS.get_keycode_string(_from_physical(e0.physical_keycode))
			else:
				button.text = _short(e0.as_text())
		else:
			button.text = "Unbound"


# "Joypad Button 2 (Left Action, Sony Square, Xbox X, Nintendo Y)" -> "Xbox X"
func _short(t: String) -> String:
	var open := t.find("(")
	if open < 0:
		return t
	var parts := t.substr(open + 1).trim_suffix(")").split(", ")
	for part in parts:
		if part.begins_with("Xbox"):
			return part
	return parts[0]

func _on_button_2_pressed() -> void:
	restore_all_bindings()
