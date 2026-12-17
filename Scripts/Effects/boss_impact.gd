extends Node
# The same freeze and white streaks as enemies, when you land a hit on a boss

const BOSS_SCRIPTS := ["/Boss/", "Kolossos.gd", "fleetway.gd", "SuperSilverFight.gd", "flowerey"]
const EVERY := 0.35        # at most one per this many seconds per boss
var _hooked := {}
var _last := {}


var _scan := 0.0

func _process(delta: float) -> void:
	_scan -= delta
	if _scan > 0.0:
		return
	_scan = 0.5
	# Every hitbox in a boss arena listens for player attacks
	for arena in get_tree().get_nodes_in_group("boss_arena"):
		for a in arena.find_children("*", "Area2D", true, false):
			if not _hooked.has(a) and _boss_of(a) != null:
				_hooked[a] = true
				a.area_entered.connect(_landed.bind(a))


func _landed(attack: Area2D, hurtbox: Area2D) -> void:
	if not attack.is_in_group("Playerattack") or not is_instance_valid(hurtbox):
		return
	var boss := _boss_of(hurtbox)
	var now := Time.get_ticks_msec() / 1000.0
	if now - float(_last.get(boss, -9.0)) < EVERY:
		return
	_last[boss] = now
	preload("res://Scripts/Effects/impact.gd").hit(hurtbox, attack.global_position.x)


# The boss this hitbox belongs to, if it's a boss's
func _boss_of(n: Node) -> Node:
	var p := n
	for i in 6:
		if p == null:
			return null
		var s = p.get_script()
		if s:
			for k in BOSS_SCRIPTS:
				if k in s.resource_path:
					return p
		p = p.get_parent()
	return null
