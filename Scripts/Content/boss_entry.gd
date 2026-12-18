@tool
class_name BossEntry
extends Resource
# A boss fight, as listed in game_content.tres

@export var display_name := "New Boss"
## The arena scene (loaded only when its fight comes up)
@export_file("*.tscn") var arena_file := ""
## Only comes up on boss floors after this level (0 = any boss floor)
@export var after_level := 0
## Always this boss floor and no other (0 = shuffled in with the rest). Neo Metal Sonic: 16, right before the final boss
@export var only_floor := 0
## Turn off to keep the boss out of the run while it's being made
@export var enabled := true

# The arena itself, loaded when it's asked for
var arena: PackedScene:
	get: return load(arena_file) as PackedScene if arena_file != "" else null
	set(v): arena_file = v.resource_path if v else ""
