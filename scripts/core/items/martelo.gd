extends "res://scripts/core/core_item.gd"

## Martelo Pesado (Ataque) — docs/nucleo_universal.md §8 #10.
## Golpe lento (J): aviso de 0,5 s (martelo erguido); área de 2 tiles à frente;
## Dano + empurrão forte. No ar vira QUEDA PESADA: desce rápido e acerta a área
## no pouso (em volta). Recarga 1,5 s.
## Passiva TREMOR: o golpe no chão dá stun de 0,5 s em quem está no chão a até
## 3 tiles; quem está no ar escapa.

const CD := 1.5
const TELL := 0.5
const REACH := 10.0
const RADIUS := 12.0
const SLAM_RADIUS := 16.0
const PUSH := 230.0
const LIFT := -90.0
const TREMOR_R := 24.0
const TREMOR_STUN := 0.5
const SLAM_FALL := 330.0
const BIT_RAISED := 16

var _tell := 0.0
var _slamming := false


func _init() -> void:
	id = "martelo"
	item_name = "Martelo Pesado"
	axis = "attack"


# ── Cliente ──────────────────────────────────────────────────────────────────

func on_input(inp: Dictionary, _delta: float) -> void:
	if not inp.attack or cooldown > 0.0 or _tell > 0.0 or _slamming:
		return
	cooldown = CD
	if player.is_grounded():
		_tell = TELL
		player.item_state |= BIT_RAISED
		SfxBus.play("hammer_raise")
	else:
		_slamming = true
		player.velocity = Vector2(player.velocity.x * 0.3, SLAM_FALL)
		player.squash(Vector2(0.8, 1.25), 0.1)


func physics_override(_delta: float, _inp: Dictionary) -> bool:
	if not _slamming:
		return false
	player.velocity.y = SLAM_FALL
	player.move_and_slide()
	if player.is_on_floor():
		_slamming = false
		player.squash(Vector2(1.35, 0.7), 0.18)
		request("smash", [player.facing, true])
	return true


func tick_local(delta: float) -> void:
	super(delta)
	if _tell > 0.0:
		_tell -= delta
		if is_owner():
			player.show_attack(0.05)
			if _tell <= 0.0:
				player.item_state &= ~BIT_RAISED
				player.squash(Vector2(1.25, 0.8), 0.14)
				request("smash", [player.facing, false])


func on_round_reset() -> void:
	super()
	_tell = 0.0
	_slamming = false
	if is_owner():
		player.item_state &= ~BIT_RAISED


func bot_input(inp: Dictionary, target: Node, dist: float) -> void:
	if target == null or cooldown > 0.0:
		return
	var d: Vector2 = target.global_position - player.global_position
	if dist < 20.0 and absf(d.y) < 10.0 and randf() < 0.12:
		inp.attack = true
		inp.x = signf(d.x)
	elif not player.is_grounded() and absf(d.x) < 10.0 and d.y > 10.0 and randf() < 0.2:
		inp.attack = true


# ── Host ─────────────────────────────────────────────────────────────────────

func host_request(action: String, args: Array) -> void:
	if action != "smash" or args.size() < 2:
		return
	# A recarga é contada no começo do golpe pelo cliente; o host só impede spam.
	if not host_ready(0.6):
		return
	host_use(CD - 0.55)
	var m := mgr()
	var me := pid()
	var dir := signf(float(args[0]))
	if dir == 0.0:
		dir = player.facing
	var slam := bool(args[1])
	var center: Vector2 = player.global_position + (Vector2.ZERO if slam else Vector2(dir * REACH, 0))
	var r := SLAM_RADIUS if slam else RADIUS
	m.destroy_traps_near(center, r, me)
	var hit_ids: Array = m.targets_in(center, r, me)
	for vid: int in hit_ids:
		var v: Node = m.get_player_node(vid)
		var side := signf(v.global_position.x - player.global_position.x)
		if side == 0.0:
			side = dir
		m.resolve_hit(vid, RULES.hit({
			"dano": true, "push": Vector2(side * PUSH, LIFT), "origin": player.global_position,
			"attacker": me, "source": id, "melee": true,
		}))
	# Tremor (golpe no chão e pouso da Queda): stun em quem está no chão perto;
	# quem está no ar escapa
	for vid: int in m.targets_in(player.global_position, TREMOR_R, me):
		if hit_ids.has(vid):
			continue
		var v: Node = m.get_player_node(vid)
		if v and v.pose != "air" and absf(v.velocity.y) < 5.0 and v.state != CorePlayer.St.DASH:
			m.resolve_hit(vid, RULES.hit({
				"ctl": "stun", "ctl_t": TREMOR_STUN, "origin": player.global_position,
				"attacker": me, "source": "tremor",
			}))
	fx("smash", [center, slam])
	if not hit_ids.is_empty():
		m.broadcast("_b_hitstop", [me, hit_ids[0], 0.07])


# ── Todos os peers ───────────────────────────────────────────────────────────

func on_fx(fx_name: String, args: Array) -> void:
	if fx_name != "smash":
		return
	var c: Vector2 = args[0]
	SfxBus.play("hammer")
	CorePlayer.burst(player.fx_parent(), c + Vector2(0, 3), RULES.C_DUST, 14, 60.0, 0.35, Vector2(0, 90))
	CorePlayer.burst(player.fx_parent(), c, RULES.C_POWER, 6, 40.0, 0.15, Vector2.ZERO)
	# Onda do Tremor no chão (amarelo = aviso)
	for i in 8:
		var x := -TREMOR_R + i * (TREMOR_R * 2.0 / 7.0)
		CorePlayer.burst(player.fx_parent(), player.global_position + Vector2(x, 4), RULES.C_WARN, 1, 15.0, 0.25, Vector2(0, -20))
	var m := mgr()
	if m:
		m.shake(2.5 if bool(args[1]) else 2.0, 0.2)


func draw_overlay(ci: CanvasItem) -> void:
	if player.item_state & BIT_RAISED == 0:
		return
	# Martelo erguido sobre a cabeça (aviso de 0,5 s)
	var x: float = player.facing * 2.0
	ci.draw_line(Vector2(x, -4), Vector2(x, -12), Color(0.55, 0.42, 0.3), 1.0)
	ci.draw_rect(Rect2(x - 3, -15, 6, 3), Color(0.7, 0.7, 0.75))
	if int(Time.get_ticks_msec() / 80) % 2 == 0:
		ci.draw_rect(Rect2(x - 3, -15, 6, 3), RULES.C_WARN, false, 1.0)
