extends "res://scripts/core/core_item.gd"

## Bola de Fogo (Ataque) — docs/nucleo_universal.md §8 #7.
## Disparo carregável (J, segurar): 0,2–1,0 s. Carga cheia = Dano + empurrão;
## parcial = empurrão proporcional. Tiro cheio custa 1 stamina. Recarga 1,0 s.
## Passiva RECUO: o tiro cheio desliza o Demônio 1 tile para trás.
## Aviso: o orbe cresce e brilha laranja na mão (item_state bits 0–3).

const CD := 1.0
const MIN_HOLD := 0.2
const FULL_HOLD := 1.0
const SPEED := 150.0
const PUSH_MIN := 70.0
const PUSH_MAX := 200.0
const RECOIL := 110.0
const BITS := 15

var _hold := 0.0
var _bot_hold := 0.0


func _init() -> void:
	id = "bola_de_fogo"
	item_name = "Bola de Fogo"
	axis = "attack"


func _level_k() -> float:
	return float(player.item_state & BITS) / float(BITS)


# ── Cliente ──────────────────────────────────────────────────────────────────

func on_input(inp: Dictionary, delta: float) -> void:
	if inp.attack_held and cooldown <= 0.0:
		if _hold == 0.0:
			SfxBus.play("charge")
		_hold += delta
		player.aim = player.aim_from(inp)
		_set_bits(int(round(clampf(_hold / FULL_HOLD, 0.0, 1.0) * BITS)))
	elif _hold > 0.0:
		_release()


func _release() -> void:
	var held := _hold
	_hold = 0.0
	_set_bits(0)
	if held < MIN_HOLD or cooldown > 0.0:
		return
	var k := clampf(held / FULL_HOLD, 0.0, 1.0)
	if k >= 1.0 and not player.spend_stamina(1):
		k = 0.9  # sem stamina o tiro não fica cheio
	cooldown = CD
	var a: Vector2 = player.aim
	if a.x != 0.0:
		player.facing = signf(a.x)
	player.show_attack(0.15)
	player.squash(Vector2(1.2, 0.85), 0.12)
	if k >= 1.0:
		# Recuo: desliza 1 tile para trás
		player.velocity.x = -signf(a.x if a.x != 0.0 else player.facing) * RECOIL
	request("fire", [a, k])


func _set_bits(n: int) -> void:
	player.item_state = (player.item_state & ~BITS) | clampi(n, 0, BITS)


func on_round_reset() -> void:
	super()
	_hold = 0.0
	_bot_hold = 0.0
	if is_owner():
		_set_bits(0)


func bot_input(inp: Dictionary, target: Node, dist: float) -> void:
	if target == null:
		return
	var d: Vector2 = target.global_position - player.global_position
	if _bot_hold > 0.0:
		_bot_hold -= player._bot_dt
		inp.x = signf(d.x)
		inp.y = 0.0
		if _bot_hold > 0.0:
			inp.attack_held = true
		else:
			inp.attack_rel = true
	elif cooldown <= 0.0 and absf(d.y) < 10.0 and dist > 20.0 and dist < 170.0 and randf() < 0.03:
		_bot_hold = randf_range(0.3, 1.15)
		inp.attack_held = true


# ── Host ─────────────────────────────────────────────────────────────────────

func host_request(action: String, args: Array) -> void:
	if action != "fire" or not host_ready() or args.size() < 2:
		return
	host_use(CD)
	var dir: Vector2 = args[0] if args[0] is Vector2 else Vector2(player.facing, 0)
	dir = dir.normalized() if dir != Vector2.ZERO else Vector2(player.facing, 0)
	var k := clampf(float(args[1]), 0.0, 1.0)
	var full := k >= 1.0
	shoot(player.global_position + dir * 6.0, dir * SPEED, {
		"art": "orb_b" if full else "orb_s", "color": RULES.C_POWER, "radius": 3.0 if full else 2.0,
		"reflectable": true, "life": 2.2, "trail": Color(1.0, 0.75, 0.3, 0.8),
		"hit": {"dano": full, "push": dir * lerpf(PUSH_MIN, PUSH_MAX, k)},
	})


# ── Todos os peers ───────────────────────────────────────────────────────────

func on_projectile(p: Node, what: String) -> void:
	if what == "spawn":
		SfxBus.play("bigfire" if p.opts.get("hit", {}).get("dano", false) else "fire")
		CorePlayer.burst(player.fx_parent(), p.position, RULES.C_POWER, 5, 30.0, 0.15, Vector2.ZERO)
	elif what == "hit":
		SfxBus.play("explosion", 1.4)


func draw_overlay(ci: CanvasItem) -> void:
	var k := _level_k()
	if k <= 0.0:
		return
	var c := RULES.C_POWER
	c.a = 0.5 + 0.5 * k
	var at := Vector2(player.aim.x * 6.0, player.aim.y * 6.0 - 0.5)
	ci.draw_circle(at, 1.0 + k * 2.0, c)
	if k >= 1.0:
		ci.draw_arc(at, 4.0, 0.0, TAU, 10, RULES.C_WARN, 1.0)
