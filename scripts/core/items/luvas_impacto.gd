extends "res://scripts/core/core_item.gd"

## Luvas de Impacto (Ataque) — docs/nucleo_universal.md §8 #4.
## Combo (J): 3 golpes rápidos (alcance 1 tile). 1º e 2º = empurrão leve; 3º =
## empurrão forte e DANO só se o 1º e o 2º conectaram. Recarga 0,6 s depois do
## 3º; errar um golpe = 0,4 s de recuperação. Aviso: punho brilha laranja no 3º.
## Passiva ÍMPETO: +1 stamina por combo completo (3 golpes conectados).
## Com a Corrida (Botas de Investida) na velocidade máxima, o combo começa no 2º.

const GAP := 0.14              ## intervalo mínimo entre golpes
const CHAIN := 0.5             ## tempo para emendar o próximo golpe
const CD := 0.6
const WHIFF := 0.4
const REACH := 8.0
const RADIUS := 7.0
const LIGHT := 90.0
const STRONG := 240.0
const LIFT := -60.0
const BIT_THIRD := 32

var _gap := 0.0
var _chain := 0.0
var _next := 1                 ## próximo golpe (cliente)

# host
var _h_next := 1
var _h_chain := 0.0
var _h_hits := 0               ## golpes conectados no combo atual


func _init() -> void:
	id = "luvas_impacto"
	item_name = "Luvas de Impacto"
	axis = "attack"


# ── Cliente ──────────────────────────────────────────────────────────────────

func on_input(inp: Dictionary, _delta: float) -> void:
	if not inp.attack or cooldown > 0.0 or _gap > 0.0:
		return
	if _chain <= 0.0:
		_next = 1
		var boots = player.get_item("botas_investida")
		if boots and boots.at_speed:
			_next = 2
			boots.consume_speed()
	var n := _next
	var a: Vector2 = player.aim_from(inp)
	if a.x != 0.0:
		player.facing = signf(a.x)
	player.show_attack(0.12)
	player.squash(Vector2(1.25, 0.85) if n == 3 else Vector2(1.12, 0.92), 0.1)
	_gap = GAP
	_chain = CHAIN
	if n >= 3:
		cooldown = CD
		_chain = 0.0
		_next = 1
	else:
		_next = n + 1
	_set_third(_next == 3)
	request("hit", [a, n])


func _set_third(on: bool) -> void:
	if on:
		player.item_state |= BIT_THIRD
	else:
		player.item_state &= ~BIT_THIRD


func tick_local(delta: float) -> void:
	super(delta)
	_gap = maxf(_gap - delta, 0.0)
	if _chain > 0.0:
		_chain -= delta
		if _chain <= 0.0 and is_owner():
			_next = 1
			_set_third(false)


func on_round_reset() -> void:
	super()
	_gap = 0.0
	_chain = 0.0
	_next = 1
	if is_owner():
		_set_third(false)


func bot_input(inp: Dictionary, target: Node, dist: float) -> void:
	if target == null:
		return
	var d: Vector2 = target.global_position - player.global_position
	if dist < 13.0 and cooldown <= 0.0 and _gap <= 0.0 and (_chain > 0.0 or randf() < 0.25):
		inp.attack = true
		inp.x = signf(d.x)
		inp.y = 0.0


# ── Host ─────────────────────────────────────────────────────────────────────

func host_round_start() -> void:
	super()
	_h_next = 1
	_h_chain = 0.0
	_h_hits = 0


func host_tick(delta: float) -> void:
	if _h_chain > 0.0:
		_h_chain -= delta
		if _h_chain <= 0.0:
			_h_next = 1
			_h_hits = 0


func host_request(action: String, args: Array) -> void:
	if action != "hit" or args.size() < 2 or not host_ready():
		return
	var m := mgr()
	var me := pid()
	var dir: Vector2 = args[0] if args[0] is Vector2 else Vector2(player.facing, 0)
	dir = dir.normalized() if dir != Vector2.ZERO else Vector2(player.facing, 0)
	var n := clampi(int(args[1]), 1, 3)
	# Começar no 2º só vale com a Corrida (o golpe 1 conta como conectado)
	if n == 2 and _h_next == 1:
		_h_hits = 1
	elif n != _h_next:
		n = _h_next
	var center: Vector2 = player.global_position + dir * REACH
	m.destroy_traps_near(center, RADIUS, me)
	var victim: int = m.find_target(me, center, RADIUS)
	var connected := false
	if victim != -1:
		var third := n == 3
		var push := dir * (STRONG if third else LIGHT)
		if dir.y >= -0.1:
			push.y += LIFT * (1.0 if third else 0.4)
		var res: String = m.resolve_hit(victim, RULES.hit({
			"dano": third and _h_hits >= 2, "push": push, "origin": player.global_position,
			"attacker": me, "source": id, "melee": true,
		}))
		connected = res == "hit" or res == "broke" or res == "killed" or res == "blocked"
		if connected:
			m.broadcast("_b_hitstop", [me, victim, 0.06 if third else 0.03])
	fx("hit", [dir, n, connected])
	if connected:
		_h_hits += 1
	if not connected:
		# Errou: recuperação de 0,4 s e o combo recomeça
		fx("whiff", [])
		_h_next = 1
		_h_hits = 0
		_h_chain = 0.0
		host_use(WHIFF)
		return
	if n >= 3:
		if _h_hits >= 3:
			fx("impeto", [])
		_h_next = 1
		_h_hits = 0
		_h_chain = 0.0
		host_use(CD - 0.1)
	else:
		_h_next = n + 1
		_h_chain = CHAIN + 0.15
		host_use(GAP - 0.06)


# ── Todos os peers ───────────────────────────────────────────────────────────

func on_fx(fx_name: String, args: Array) -> void:
	match fx_name:
		"hit":
			var dir: Vector2 = args[0]
			var third := int(args[1]) == 3
			SfxBus.play("combo3" if third else "combo1", 1.0 + 0.1 * int(args[1]))
			var c: Vector2 = player.global_position + dir * REACH
			CorePlayer.burst(player.fx_parent(), c, RULES.C_POWER if third else RULES.C_SPARK, 6 if third else 3, 35.0, 0.12, Vector2.ZERO)
		"whiff":
			if is_owner():
				player.recover(WHIFF)
				_chain = 0.0
				_next = 1
				_set_third(false)
				cooldown = maxf(cooldown, WHIFF)
		"impeto":
			if is_owner():
				player.gain_stamina(1)
			SfxBus.play("pickup", 1.3)
			CorePlayer.burst(player.fx_parent(), player.global_position + Vector2(0, -6), RULES.C_SUCCESS, 5, 20.0, 0.3, Vector2(0, -20))


func draw_overlay(ci: CanvasItem) -> void:
	if player.item_state & BIT_THIRD == 0:
		return
	# Punho brilha laranja: o próximo golpe é o 3º
	var c := RULES.C_POWER
	c.a = 0.6 + 0.4 * absf(sin(Time.get_ticks_msec() / 60.0))
	ci.draw_circle(Vector2(player.facing * 5.0, 0.5), 1.8, c)
