extends "res://scripts/core/core_item.gd"

## Cajado de Luz (Ataque) — docs/nucleo_universal.md §8 #13.
## RAIO (J): o cajado brilha 0,2 s (aviso) e dispara um projétil de velocidade
## média, alcance 12 tiles. Em inimigo = Dano; em aliado = restaura o escudo
## (o modo times entra na N6; no FFA todos são inimigos). Recarga 2,0 s.
## Passiva EMPATIA: quando um escudo seu (ou de aliado) se restaura, sai um
## empurrão de 1 tile ao redor do dono.

const CD := 2.0
const TELL := 0.2
const SPEED := 140.0
const RANGE := 96.0
const EMPATHY_R := 12.0
const EMPATHY_PUSH := 150.0
const C_LIGHT := Color(1.0, 0.95, 0.62)
const BIT_GLOW := 2048

var _tell := 0.0
var _aim := Vector2.RIGHT


func _init() -> void:
	id = "cajado_luz"
	item_name = "Cajado de Luz"
	axis = "attack"


func on_input(inp: Dictionary, _delta: float) -> void:
	if inp.attack and cooldown <= 0.0 and _tell <= 0.0:
		cooldown = CD
		_tell = TELL
		_aim = player.aim_from(inp)
		player.aim = _aim
		player.item_state |= BIT_GLOW
		SfxBus.play("charge", 1.8)


func tick_local(delta: float) -> void:
	super(delta)
	if _tell > 0.0:
		_tell -= delta
		if _tell <= 0.0 and is_owner():
			player.item_state &= ~BIT_GLOW
			player.show_attack(0.12)
			request("ray", [_aim])


func on_round_reset() -> void:
	super()
	_tell = 0.0
	if is_owner():
		player.item_state &= ~BIT_GLOW


func bot_input(inp: Dictionary, target: Node, dist: float) -> void:
	if target == null or cooldown > 0.0:
		return
	var d: Vector2 = target.global_position - player.global_position
	if absf(d.y) < 8.0 and dist > 16.0 and dist < RANGE and randf() < 0.04:
		inp.attack = true
		inp.x = signf(d.x)
		inp.y = 0.0


func host_request(action: String, args: Array) -> void:
	if action != "ray" or not host_ready(0.3):
		return
	host_use(CD - 0.25)
	var dir: Vector2 = args[0] if args.size() > 0 and args[0] is Vector2 else Vector2(player.facing, 0)
	dir = dir.normalized() if dir != Vector2.ZERO else Vector2(player.facing, 0)
	shoot(player.global_position + dir * 6.0, dir * SPEED, {
		"art": "bolt_l", "color": C_LIGHT, "radius": 2.5, "reflectable": true,
		"max_dist": RANGE, "life": RANGE / SPEED + 0.05, "trail": Color(1.0, 0.95, 0.7, 0.7),
		"hit": {"dano": true, "push": dir * 60.0},
	})


## Empatia: o escudo do dono voltou → empurrão em volta.
func host_shield_restored(who: int, _source: String) -> void:
	if who != pid():
		return
	var m := mgr()
	for vid: int in m.targets_in(player.global_position, EMPATHY_R, pid()):
		var v: Node = m.get_player_node(vid)
		var dir: Vector2 = (v.global_position - player.global_position).normalized()
		if dir == Vector2.ZERO:
			dir = Vector2(player.facing, 0)
		m.resolve_hit(vid, RULES.hit({
			"push": dir * EMPATHY_PUSH + Vector2(0, -40), "origin": player.global_position,
			"attacker": pid(), "source": "empatia",
		}))
	fx("empathy", [])


func on_projectile(p: Node, what: String) -> void:
	if what == "spawn":
		SfxBus.play("ray")
		CorePlayer.burst(player.fx_parent(), p.position, C_LIGHT, 5, 25.0, 0.15, Vector2.ZERO)


func on_fx(fx_name: String, _args: Array) -> void:
	if fx_name == "empathy":
		for i in 12:
			var a := TAU * i / 12.0
			CorePlayer.burst(player.fx_parent(), player.global_position + Vector2(cos(a), sin(a)) * 8.0, RULES.C_SUCCESS, 1, 30.0, 0.25, Vector2.ZERO)


func draw_overlay(ci: CanvasItem) -> void:
	if player.item_state & BIT_GLOW == 0:
		return
	var c := C_LIGHT
	c.a = 0.6 + 0.4 * absf(sin(Time.get_ticks_msec() / 40.0))
	ci.draw_circle(Vector2(player.aim.x * 6.0, player.aim.y * 6.0 - 1.0), 2.0, c)
