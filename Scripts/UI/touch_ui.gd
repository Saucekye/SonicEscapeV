class_name TouchUI
extends RefCounted
# Bigger buttons and text, and swipe to scroll lists, on phones

const BUTTON_HEIGHT := 70.0
const FONT := 26
const MENU_FONT := 32        # the lists that drop down from a picker
const SMALL_TEXT := 22       # notes and tips no smaller than this


static func apply(root: Node) -> void:
	if not Test.mobile:
		return
	for n in root.find_children("*", "Control", true, false):
		if n is ItemList:
			_list(n)
		elif n is OptionButton:
			_size(n)
			n.get_popup().add_theme_font_size_override("font_size", MENU_FONT)
		elif n is BaseButton or n is LineEdit:
			_size(n)
		elif n is Label and n.get_theme_font_size("font_size") < SMALL_TEXT:
			n.add_theme_font_size_override("font_size", SMALL_TEXT)


static func _size(c: Control) -> void:
	c.custom_minimum_size.y = maxf(c.custom_minimum_size.y, BUTTON_HEIGHT)
	if c.get_theme_font_size("font_size") < FONT:
		c.add_theme_font_size_override("font_size", FONT)


# Rows big enough for a thumb, and dragging scrolls instead of picking
static func _list(l: ItemList) -> void:
	l.add_theme_font_size_override("font_size", FONT)
	l.add_theme_constant_override("v_separation", 22)
	var moved := [0.0]
	l.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventMouseButton and e.pressed:
			moved[0] = 0.0
		elif e is InputEventMouseMotion and e.button_mask & MOUSE_BUTTON_MASK_LEFT:   # a finger dragging
			moved[0] += absf(e.relative.y)
			l.get_v_scroll_bar().value -= e.relative.y
			if moved[0] > 12.0:
				l.accept_event())
