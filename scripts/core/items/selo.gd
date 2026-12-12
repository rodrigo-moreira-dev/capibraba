extends "res://scripts/core/core_item.gd"

## Selo (Utilidade) — docs/nucleo_universal.md §8 #8.
## Lançar (K): o selo voa até 10 tiles e dura 3 s; a 2ª pressão teleporta o
## Demônio até ele. Recarga 4 s.
## Passiva TROCA: se o selo toca um rival, os dois trocam de lugar (Empurrão:
## pode largar o rival no perigo). Aviso: rastro ciano; anel ciano + laranja.

const CD := 4.0
const SPEED := 130.0
const RANGE := 80.0
const LIFE := 3.0

var seal_out := false            ## espelho em todos os peers


func _init() -> void:
	id = "selo"
	item_name = "Selo"
	axis = "utility"


# ── Cliente ──────────────────────────────────────────────────────────────────

func on_input(inp: Dictionary, _delta: float) -> void:
	if not inp.utility:
		return
	if seal_out:
		request("press", [player.aim_from(inp)])
	elif cooldown <= 0.0:
		cooldown = CD
		player.show_attack(0.12)
		request("press", [player.aim_from(inp)])


func on_round_reset() -> void:
	super()
	seal_out = false


func bot_input(inp: Dictionary, target: Node, dist: float) -> void:
	if target == null:
		return
	var d: Vector2 = target.global_position - player.global_position
	if seal_out:
		if randf() < 0.02:
			inp.utility = true
	elif cooldown <= 0.0 and dist > 30.0 and dist < 90.0 and randf() < 0.006:
		inp.utility = true
		inp.x = signf(d.x)
		inp.y = signf(d.y) if absf(d.y) > 10.0 else 0.0


# ── Host ─────────────────────────────────────────────────────────────────────

func host_request(action: String, args: Array) -> void:
	if action != "press":
		return
	var m := mgr()
	var mine: Array = m.projectiles_of(pid(), id)
	if not mine.is_empty():
		var s: Node = mine[0]
		var dest: Vector2 = m.free_spot(s.position, player.global_position)
		m.end_projectile(s.id, "warp")
		m.teleport(pid(), dest)
		return
	if not host_ready():
		return
	host_use(CD)
	var dir: Vector2 = args[0] if args.size() > 0 and args[0] is Vector2 else Vector2(player.facing, 0)
	dir = dir.normalized() if dir != Vector2.ZERO else Vector2(player.facing, 0)
	shoot(player.global_position + dir * 5.0, dir * SPEED, {
		"art": "seal", "color": RULES.C_INFO, "radius": 3.0, "rest": true,
		"max_dist": RANGE, "life": LIFE, "reflectable": true, "trail": RULES.C_INFO,
		"hit": {},
	})


func host_projectile_hit(p: Node, victim: int, hit: Dictionary) -> String:
	var m := mgr()
	var res: String = m.resolve_hit(victim, hit)
	if res != "hit" and res != "blocked":
		return res
	var v: Node = m.get_player_node(victim)
	if v == null:
		return res
	var a_pos: Vector2 = player.global_position
	var v_pos: Vector2 = v.global_position
	m.end_projectile(p.id, "swap")
	m.teleport(pid(), v_pos)
	m.teleport(victim, a_pos)
	fx("swap", [a_pos, v_pos])
	return "swapped"


# ── Todos os peers ───────────────────────────────────────────────────────────

func on_projectile(p: Node, what: String) -> void:
	if what == "spawn":
		seal_out = true
		SfxBus.play("seal")
	else:
		seal_out = false
		if what == "expire":
			SfxBus.play("warp")


func on_fx(fx_name: String, args: Array) -> void:
	if fx_name == "swap":
		SfxBus.play("swap")
		for pos: Vector2 in [args[0], args[1]]:
			_ring(pos, RULES.C_INFO, 10.0)
			_ring(pos, RULES.C_POWER, 6.0)


func _ring(pos: Vector2, col: Color, r: float) -> void:
	for i in 10:
		var a := TAU * i / 10.0
		CorePlayer.burst(player.fx_parent(), pos + Vector2(cos(a), sin(a)) * r, col, 1, 8.0, 0.3, Vector2.ZERO)


func overhead() -> Array:
	return [[1, 1, RULES.C_INFO]] if seal_out else []
