extends FloweryLyrics
# Phase 2 words and timings. All the display code comes from FloweryLyrics.

func _init() -> void:
	second_half_offset = 0.0 # 0 = the note list is not repeated
	CHORUS_RANGES = [] # e.g. [[20.0, 35.0]]
	# [start_time, text]. "-" splits syllables.
	LINES = [
		[0.0, ""],
		[2.0, "Place-hold-er line"],
		[6.0, ""],
	]
	# One time per syllable, in order (the line above has 4)
	_note_time_a = [2.0, 2.5, 3.0, 3.5]
