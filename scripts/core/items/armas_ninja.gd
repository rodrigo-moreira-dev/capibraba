extends "res://scripts/core/core_item.gd"

## Armas do Ninja (Ataque) — docs/nucleo_universal.md §8 #1. Duas ativas:
##   KUNAI (J): golpe em 8 direções, Dano + empurrão. Wind-up de 80 ms.
##     Duas kunais de frente ao mesmo tempo = PARRY: os dois são empurrados e
##     ninguém perde escudo. Recarga 0,5 s.
##   SHURIKEN (K): reta, 8 direções, Dano. Crava na parede e pode ser recolhida.
##     2 por rodada, estoque máximo 3, recarga 1,0 s.

const KUNAI_CD := 0.5
const KUNAI_WINDUP := 0.08
const KUNAI_REACH := 8.0
const KUNAI_RADIUS := 7.0
const KUNAI_PUSH := 170.0
const KUNAI_LIFT := -60.0
const KUNAI_HOLD := 0.06         ## host segura o golpe para achar o parry
const PARRY_WINDOW := 0.12
const PARRY_PUSH := 170.0

const SHURIKEN_CD := 1.0
const SHURIKEN_PER_ROUND := 2
const SHURIKEN_MAX := 3
const SHURIKEN_SPEED := 230.0
const SHURIKEN_PUSH := 60.0
const C_SHURIKEN := Color(0.85, 0.87, 0.92)

var stock := SHURIKEN_PER_ROUND  ## espelho em todos os peers (o host manda)

# cliente
var _windup := 0.0
var _windup_aim := Vector2.RIGHT
var _cd_shu := 0.0

# host
var _kunai_t := -10.0
var _kunai_dir := Vector2.RIGHT
var _pending := []               ## [[t_resolve, dir]]
var _parried_t := -10.0
var _shu_cd := 0.0


func _init() -> void:
	id = "armas_ninja"
	item_name = "Armas do Ninja"
	axis = "attack"


# ── Cliente ──────────────────────────────────────────────────────────────────

func on_input(inp: Dictionary, _delta: float) -> void:
	if inp.attack and cooldown <= 0.0 and _windup <= 0.0:
		cooldown = KUNAI_CD
		_windup = KUNAI_WINDUP
		_windup_aim = player.aim_from(inp)
		player.show_attack(0.22)
		player.squash(Vector2(0.9, 1.1), 0.08)
	if inp.utility and _cd_shu <= 0.0 and stock > 0:
		_cd_shu = SHURIKEN_CD
		var a: Vector2 = player.aim_from(inp)
		player.show_attack(0.12)
		request("shuriken", [a])


func tick_local(delta: float) -> void:
	super(delta)
	_cd_shu = maxf(_cd_shu - delta, 0.0)
	if _windup > 0.0:
		_windup -= delta
		if _windup <= 0.0 and is_owner():
			if _windup_aim.x != 0.0:
				player.facing = signf(_windup_aim.x)
			player.squash(Vector2(1.2, 0.88), 0.12)
			request("kunai", [_windup_aim])


func on_round_reset() -> void:
	super()
	_windup = 0.0
	_cd_shu = 0.0


func bot_input(inp: Dictionary, target: Node, dist: float) -> void:
	if target == null:
		return
	var d: Vector2 = target.global_position - player.global_position
	if dist < 14.0 and cooldown <= 0.0 and randf() < 0.2:
		inp.attack = true
		inp.x = signf(d.x)
		inp.y = signf(d.y) if absf(d.y) > 6.0 else 0.0
	elif absf(d.y) < 6.0 and dist > 24.0 and dist < 140.0 and stock > 0 \
			and _cd_shu <= 0.0 and randf() < 0.03:
		inp.utility = true
		inp.x = signf(d.x)
		inp.y = 0.0


# ── Host ─────────────────────────────────────────────────────────────────────

func host_round_start() -> void:
	super()
	stock = SHURIKEN_PER_ROUND
	_pending.clear()
	_kunai_t = -10.0
	_parried_t = -10.0
	_shu_cd = 0.0
	fx("stock", [stock])


func host_request(action: String, args: Array) -> void:
	var dir: Vector2 = args[0] if args.size() > 0 and args[0] is Vector2 else Vector2(player.facing, 0)
	dir = dir.normalized() if dir != Vector2.ZERO else Vector2(player.facing, 0)
	match action:
		"kunai":
			if not host_ready():
				return
			host_use(KUNAI_CD)
			_kunai_t = now()
			_kunai_dir = dir
			_pending.append([now() + KUNAI_HOLD, dir])
			fx("kunai", [dir])
		"shuriken":
			if _shu_cd > now() + 0.1 or stock <= 0:
				return
			_shu_cd = now() + SHURIKEN_CD
			stock -= 1
			fx("stock", [stock])
			shoot(player.global_position + dir * 5.0, dir * SHURIKEN_SPEED, {
				"art": "shuriken", "spin": true, "color": C_SHURIKEN, "radius": 2.0,
				"stick": true, "collect": true, "reflectable": true, "life": 3.0,
				"stuck_life": 10.0,
				"hit": {"dano": true, "push": dir * SHURIKEN_PUSH},
			})


func host_tick(_delta: float) -> void:
	while not _pending.is_empty() and float(_pending[0][0]) <= now():
		var entry: Array = _pending.pop_front()
		_resolve_kunai(entry[1])


func _resolve_kunai(dir: Vector2) -> void:
	var m := mgr()
	if m == null or _parried_t >= _kunai_t:
		return
	var me := pid()
	var victim: int = m.find_target(me, player.global_position + dir * KUNAI_REACH, KUNAI_RADIUS)
	if victim == -1:
		return
	var v: Node = m.get_player_node(victim)
	var other = v.get_item(id) if v else null
	# Parry: o rival também deu kunai agora, na direção oposta
	if other and absf(other._kunai_t - _kunai_t) <= PARRY_WINDOW and other._kunai_dir.dot(dir) < 0.0:
		_parried_t = now()
		other._parried_t = now()
		m.broadcast("_b_push", [me, -dir * PARRY_PUSH + Vector2(0, -40)])
		m.broadcast("_b_push", [victim, dir * PARRY_PUSH + Vector2(0, -40)])
		fx("parry", [(player.global_position + v.global_position) * 0.5])
		m.broadcast("_b_hitstop", [me, victim, 0.06])
		return
	var push := dir * KUNAI_PUSH
	if dir.y >= -0.1:
		push.y += KUNAI_LIFT
	var res: String = m.resolve_hit(victim, RULES.hit({
		"dano": true, "push": push, "origin": player.global_position,
		"attacker": me, "source": "kunai", "melee": true,
	}))
	if res == "broke" or res == "blocked" or res == "hit":
		m.broadcast("_b_hitstop", [me, victim, 0.05])


func host_collect(_p: Node) -> bool:
	if stock >= SHURIKEN_MAX:
		return false
	stock += 1
	fx("stock", [stock])
	return true


# ── Todos os peers ───────────────────────────────────────────────────────────

func on_fx(fx_name: String, args: Array) -> void:
	match fx_name:
		"stock":
			stock = int(args[0])
		"kunai":
			SfxBus.play("kunai")
			var dir: Vector2 = args[0]
			var c: Vector2 = player.global_position + dir * KUNAI_REACH
			for i in 4:
				var a := dir.angle() + deg_to_rad(-40.0 + i * 26.0)
				CorePlayer.burst(player.fx_parent(), c + Vector2(cos(a), sin(a)) * 3.0, RULES.C_SPARK, 1, 20.0, 0.1, Vector2.ZERO)
		"parry":
			SfxBus.play("parry")
			CorePlayer.burst(player.fx_parent(), args[0], RULES.C_WARN, 10, 70.0, 0.2, Vector2.ZERO)
			var mm := mgr()
			if mm:
				mm.shake(1.5, 0.15)


func on_projectile(p: Node, what: String) -> void:
	if what == "spawn":
		SfxBus.play("shuriken")
		CorePlayer.burst(player.fx_parent(), p.position, Color(1, 1, 1), 4, 25.0, 0.1, Vector2.ZERO)


func overhead() -> Array:
	return [[stock, SHURIKEN_MAX, C_SHURIKEN]] if stock > 0 else []
