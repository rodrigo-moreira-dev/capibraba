extends "res://scripts/core/core_item.gd"

## Couraça (Defesa) — docs/nucleo_universal.md §8 #12.
## Bloqueio (L): janela de 0,30 s em 360°. Anula Dano; o atacante corpo a corpo
## leva stun de 0,5 s. Não anula Controle. Recarga 10 s, gasta ao errar.
## Passiva PESO: −40% de empurrão recebido.

const WINDOW := 0.30
const CD := 10.0
const STUN := 0.5
const PUSH_MULT := 0.6

var _armed_t := 0.0


func _init() -> void:
	id = "couraca"
	item_name = "Couraça"
	axis = "defense"


func apply_stats(stats: Dictionary) -> void:
	stats.push_mult = float(stats.push_mult) * PUSH_MULT


func on_input(inp: Dictionary, _delta: float) -> void:
	if inp.defense and cooldown <= 0.0:
		cooldown = CD
		request("block")


func tick_local(delta: float) -> void:
	super(delta)
	_armed_t = maxf(_armed_t - delta, 0.0)


func bot_input(inp: Dictionary, target: Node, dist: float) -> void:
	if cooldown > 0.0 or target == null:
		return
	if dist < 18.0 and (target.pose == "attack" or target.charge > 0.6) and randf() < 0.3:
		inp.defense = true


func host_request(action: String, _args: Array) -> void:
	if action != "block" or not host_ready():
		return
	host_use(CD)
	open_window(WINDOW)
	fx("arm", [])


func host_window_hit(hit: Dictionary) -> bool:
	if not hit.dano:
		return false  # Controle e empurrão passam
	var m := mgr()
	var a := int(hit.attacker)
	if hit.get("melee", false) and a != -1 and a != pid():
		m.resolve_hit(a, RULES.hit({
			"ctl": "stun", "ctl_t": STUN, "origin": player.global_position,
			"attacker": pid(), "source": id,
		}))
	fx("block", [])
	return true


func on_fx(fx_name: String, _args: Array) -> void:
	match fx_name:
		"arm":
			_armed_t = WINDOW
			SfxBus.play("plate")
		"block":
			SfxBus.play("guard_block")
			CorePlayer.burst(player.fx_parent(), player.global_position, RULES.C_DEFENSE, 12, 45.0, 0.25, Vector2.ZERO)


func draw_overlay(ci: CanvasItem) -> void:
	if _armed_t <= 0.0:
		return
	# Placas acendem em volta (360°)
	for i in 6:
		var a := TAU * i / 6.0 + 0.3
		var p := Vector2(cos(a), sin(a)) * 8.0 + Vector2(0, -0.5)
		ci.draw_rect(Rect2(p.x - 1.5, p.y - 1.5, 3, 3), RULES.C_DEFENSE)
