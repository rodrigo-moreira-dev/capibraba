extends "res://scripts/core/core_item.gd"

## Santuário (Defesa) — docs/nucleo_universal.md §8 #15.
## SANTUÁRIO (L): janela de 0,30 s. O golpe recebido é anulado e abre uma zona
## de 3 tiles por 3 s. Recarga 10 s, gasta ao errar.
## Passiva REFÚGIO: dentro da zona a meditação leva 1,5 s (Suporte e aliados;
## inimigos não). O CoreManager pergunta `meditate_time_for`.

const WINDOW := 0.30
const CD := 10.0
const ZONE_R := 24.0
const ZONE_T := 3.0
const REFUGE := 1.5

var zone_pos := Vector2.ZERO     ## todos os peers (via fx)
var zone_t := 0.0
var _armed_t := 0.0
var _ring_t := 0.0


func _init() -> void:
	id = "santuario"
	item_name = "Santuário"
	axis = "defense"


func meditate_time_for(p: Node) -> float:
	if p != player or zone_t <= 0.0:
		return RULES.MEDITATE_TIME
	return REFUGE if p.global_position.distance_to(zone_pos) <= ZONE_R else RULES.MEDITATE_TIME


func on_input(inp: Dictionary, _delta: float) -> void:
	if inp.defense and cooldown <= 0.0:
		cooldown = CD
		request("sanct")


func tick_local(delta: float) -> void:
	super(delta)
	_armed_t = maxf(_armed_t - delta, 0.0)
	if zone_t > 0.0:
		zone_t -= delta
		_ring_t -= delta
		if _ring_t <= 0.0:
			_ring_t = 0.2
			for i in 16:
				var a := TAU * i / 16.0
				CorePlayer.burst(player.fx_parent(), zone_pos + Vector2(cos(a), sin(a)) * ZONE_R, RULES.C_SUCCESS, 1, 3.0, 0.22, Vector2.ZERO)


func on_round_reset() -> void:
	super()
	zone_t = 0.0
	_armed_t = 0.0


func bot_input(inp: Dictionary, target: Node, dist: float) -> void:
	if cooldown > 0.0 or target == null:
		return
	if dist < 16.0 and (target.pose == "attack" or target.charge > 0.6) and randf() < 0.3:
		inp.defense = true


func host_request(action: String, _args: Array) -> void:
	if action != "sanct" or not host_ready():
		return
	host_use(CD)
	open_window(WINDOW)
	fx("arm", [])


func host_window_hit(_hit: Dictionary) -> bool:
	fx("zone", [player.global_position])
	return true


func on_fx(fx_name: String, args: Array) -> void:
	match fx_name:
		"arm":
			_armed_t = WINDOW
			SfxBus.play("window", 1.3)
		"zone":
			zone_pos = args[0]
			zone_t = ZONE_T
			_ring_t = 0.0
			SfxBus.play("shield_up", 0.8)
			CorePlayer.burst(player.fx_parent(), zone_pos, RULES.C_SUCCESS, 16, 50.0, 0.4, Vector2.ZERO)


func draw_overlay(ci: CanvasItem) -> void:
	if _armed_t > 0.0:
		var c := RULES.C_SUCCESS
		c.a = 0.8
		ci.draw_arc(Vector2(0, -0.5), 9.0, 0.0, TAU, 16, c, 1.0)
