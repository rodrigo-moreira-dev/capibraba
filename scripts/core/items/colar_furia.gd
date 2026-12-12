extends "res://scripts/core/core_item.gd"

## Colar da Fúria (Defesa) — docs/nucleo_universal.md §8 #6.
## CONTRA-ATAQUE (L): janela de 0,25 s. O golpe recebido é anulado e o atacante
## leva empurrão forte. Recarga 8 s, gasta ao errar.
## Passiva SANGUE QUENTE: com o escudo quebrado, +20% de velocidade e stamina a
## cada 3 s (em vez de 4 s). Aviso: aura vermelha.

const WINDOW := 0.25
const CD := 8.0
const PUSH := 270.0
const LIFT := -90.0
const HOT_SPEED := 1.2
const HOT_REGEN := 3.0

var _armed_t := 0.0
var _base_speed := 1.0
var _base_regen := 4.0
var _hot := false
var _aura_t := 0.0


func _init() -> void:
	id = "colar_furia"
	item_name = "Colar da Fúria"
	axis = "defense"


func apply_stats(stats: Dictionary) -> void:
	_base_speed = float(stats.speed_mult)
	_base_regen = float(stats.stamina_regen)
	_hot = false


func on_input(inp: Dictionary, _delta: float) -> void:
	if inp.defense and cooldown <= 0.0:
		cooldown = CD
		request("counter")


func tick_local(delta: float) -> void:
	super(delta)
	_armed_t = maxf(_armed_t - delta, 0.0)
	# Sangue Quente (o dono aplica nos próprios números)
	var hot: bool = not player.has_shield and player.alive
	if is_owner() and hot != _hot:
		_hot = hot
		player.stats.speed_mult = _base_speed * (HOT_SPEED if hot else 1.0)
		player.stats.stamina_regen = HOT_REGEN if hot else _base_regen
	if hot and player.visible:
		_aura_t -= delta
		if _aura_t <= 0.0:
			_aura_t = 0.12
			CorePlayer.burst(player.fx_parent(), player.global_position + Vector2(randf_range(-3, 3), 2), RULES.C_DANGER, 1, 10.0, 0.35, Vector2(0, -25))


func bot_input(inp: Dictionary, target: Node, dist: float) -> void:
	if cooldown > 0.0 or target == null:
		return
	if dist < 16.0 and (target.pose == "attack" or target.charge > 0.6) and randf() < 0.35:
		inp.defense = true


func host_request(action: String, _args: Array) -> void:
	if action != "counter" or not host_ready():
		return
	host_use(CD)
	open_window(WINDOW)
	fx("arm", [])


func host_window_hit(hit: Dictionary) -> bool:
	var m := mgr()
	var a := int(hit.attacker)
	var an: Node = m.get_player_node(a) if a != -1 and a != pid() else null
	if an:
		var side := signf(an.global_position.x - player.global_position.x)
		if side == 0.0:
			side = player.facing
		m.resolve_hit(a, RULES.hit({
			"push": Vector2(side * PUSH, LIFT), "origin": player.global_position,
			"attacker": pid(), "source": id, "melee": true,
		}))
	fx("counter", [])
	return true


func on_fx(fx_name: String, _args: Array) -> void:
	match fx_name:
		"arm":
			_armed_t = WINDOW
			SfxBus.play("window", 0.8)
		"counter":
			SfxBus.play("counter")
			CorePlayer.burst(player.fx_parent(), player.global_position, RULES.C_POWER, 12, 60.0, 0.2, Vector2.ZERO)
			var m := mgr()
			if m:
				m.shake(1.5, 0.12)


func draw_overlay(ci: CanvasItem) -> void:
	if _armed_t > 0.0:
		var c := RULES.C_POWER
		c.a = 0.9
		ci.draw_arc(Vector2(0, -0.5), 8.0, 0.0, TAU, 16, c, 1.0)
