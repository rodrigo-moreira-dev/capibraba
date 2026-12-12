extends "res://scripts/core/core_item.gd"

## Aura Lenta (Defesa) — docs/nucleo_universal.md §8 #24.
## ESTASE (L): janela de 0,30 s. Projéteis num raio de 2 tiles param e caem; um
## golpe corpo a corpo recebido é anulado. Recarga 8 s, gasta ao errar.
## Passiva LENTIDÃO: inimigos a até 2 tiles ficam 20% mais lentos (anel visível;
## o CorePlayer de cada um pergunta `aura_slow_for`).

const WINDOW := 0.30
const CD := 8.0
const RADIUS := 16.0
const SLOW := 0.8
const C_AURA := Color(0.62, 0.55, 0.95)

var _armed_t := 0.0
var _h_window := 0.0


func _init() -> void:
	id = "aura_lenta"
	item_name = "Aura Lenta"
	axis = "defense"


func aura_slow_for(p: Node) -> float:
	if p == player or not player.alive or not player.visible:
		return 1.0
	return SLOW if p.global_position.distance_to(player.global_position) <= RADIUS else 1.0


func on_input(inp: Dictionary, _delta: float) -> void:
	if inp.defense and cooldown <= 0.0:
		cooldown = CD
		request("stasis")


func tick_local(delta: float) -> void:
	super(delta)
	_armed_t = maxf(_armed_t - delta, 0.0)


func bot_input(inp: Dictionary, target: Node, dist: float) -> void:
	if cooldown > 0.0:
		return
	var m := mgr()
	var threat := false
	if m and multiplayer.is_server():
		threat = not m.projectiles_near(player.global_position, 30.0, pid()).is_empty()
	if target and dist < 14.0 and (target.pose == "attack" or target.charge > 0.6):
		threat = threat or randf() < 0.3
	if threat and randf() < 0.5:
		inp.defense = true


func host_request(action: String, _args: Array) -> void:
	if action != "stasis" or not host_ready():
		return
	host_use(CD)
	open_window(WINDOW)
	_h_window = WINDOW
	_stop_near()
	fx("arm", [])


func host_tick(delta: float) -> void:
	if _h_window > 0.0:
		_h_window -= delta
		_stop_near()


func host_round_start() -> void:
	super()
	_h_window = 0.0


## Projéteis inimigos no raio param e caem.
func _stop_near() -> void:
	var m := mgr()
	for p in m.projectiles_near(player.global_position, RADIUS, pid()):
		m.end_projectile(p.id, "stop")


func host_window_hit(hit: Dictionary) -> bool:
	var proj := int(hit.get("proj", -1))
	if proj != -1:
		mgr().end_projectile(proj, "stop")
		return true
	if hit.get("melee", false):
		fx("block", [])
		return true
	return false


func on_fx(fx_name: String, _args: Array) -> void:
	match fx_name:
		"arm":
			_armed_t = WINDOW
			SfxBus.play("stasis")
		"block":
			SfxBus.play("guard_block", 0.8)
			CorePlayer.burst(player.fx_parent(), player.global_position, C_AURA, 8, 35.0, 0.25, Vector2.ZERO)


func draw_overlay(ci: CanvasItem) -> void:
	# Anel da aura (sempre visível: é o aviso da Lentidão)
	var c := C_AURA
	c.a = 0.22
	ci.draw_arc(Vector2(0, -0.5), RADIUS, 0.0, TAU, 28, c, 1.0)
	if _armed_t > 0.0:
		var k := _armed_t / WINDOW
		var c2 := C_AURA
		c2.a = 0.5 + 0.5 * k
		ci.draw_arc(Vector2(0, -0.5), RADIUS * (1.0 - k * 0.4), 0.0, TAU, 28, c2, 2.0)
