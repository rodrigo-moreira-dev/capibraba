extends "res://scripts/core/core_item.gd"

## Onda de Choque (Utilidade) — docs/nucleo_universal.md §8 #23.
## Cone (K): aviso de 0,2 s (o cone aparece desenhado) e empurrão forte num
## cone de 3 tiles na direção da mira. Recarga 4 s.
## Passiva IMPACTO: quem é empurrado contra uma parede leva stun de 0,5 s
## (o host vê se há parede logo atrás do alvo, na direção do empurrão).

const CD := 4.0
const TELL := 0.2
const RANGE := 24.0
const HALF_ANGLE := 0.75       ## ~43°
const PUSH := 260.0
const LIFT := -60.0
const IMPACT_STUN := 0.5
const BIT_CONE := 128

var _tell := 0.0
var _dir := Vector2.RIGHT


func _init() -> void:
	id = "onda_choque"
	item_name = "Onda de Choque"
	axis = "utility"


func on_input(inp: Dictionary, _delta: float) -> void:
	if inp.utility and cooldown <= 0.0 and _tell <= 0.0:
		cooldown = CD
		_tell = TELL
		_dir = player.aim_from(inp)
		player.aim = _dir
		player.item_state |= BIT_CONE
		SfxBus.play("charge", 0.8)


func tick_local(delta: float) -> void:
	super(delta)
	if _tell > 0.0:
		_tell -= delta
		if _tell <= 0.0 and is_owner():
			player.item_state &= ~BIT_CONE
			player.squash(Vector2(1.2, 0.85), 0.12)
			request("wave", [_dir])


func on_round_reset() -> void:
	super()
	_tell = 0.0
	if is_owner():
		player.item_state &= ~BIT_CONE


func bot_input(inp: Dictionary, target: Node, dist: float) -> void:
	if target == null or cooldown > 0.0:
		return
	var d: Vector2 = target.global_position - player.global_position
	if dist < 22.0 and randf() < 0.08:
		inp.utility = true
		inp.x = signf(d.x)
		inp.y = signf(d.y) if absf(d.y) > absf(d.x) else 0.0


func host_request(action: String, args: Array) -> void:
	if action != "wave" or not host_ready(0.4):
		return
	host_use(CD - 0.35)
	var m := mgr()
	var me := pid()
	var dir: Vector2 = args[0] if args.size() > 0 and args[0] is Vector2 else Vector2(player.facing, 0)
	dir = dir.normalized() if dir != Vector2.ZERO else Vector2(player.facing, 0)
	var o: Vector2 = player.global_position
	m.destroy_traps_near(o + dir * RANGE * 0.5, RANGE * 0.5, me)
	for vid: int in m.targets_in(o, RANGE, me):
		var v: Node = m.get_player_node(vid)
		var to: Vector2 = v.global_position - o
		if to.length() > 0.5 and absf(dir.angle_to(to)) > HALF_ANGLE:
			continue
		var push := dir * PUSH
		if dir.y >= -0.1:
			push.y += LIFT
		var hit := RULES.hit({
			"push": push, "origin": o, "attacker": me, "source": id,
		})
		# Impacto: parede logo atrás do alvo na direção do empurrão
		if _wall_behind(v.global_position, dir):
			hit.ctl = "stun"
			hit.ctl_t = IMPACT_STUN
		m.resolve_hit(vid, hit)
	fx("wave", [o, dir])


func _wall_behind(pos: Vector2, dir: Vector2) -> bool:
	var lvl: Node = mgr().level()
	var d := Vector2(signf(dir.x), 0) if absf(dir.x) >= absf(dir.y) else Vector2(0, signf(dir.y))
	for step: float in [6.0, 10.0, 14.0]:
		var q: Vector2 = lvl.wrap_pos(pos + d * step)
		if lvl.is_solid(int(floor(q.x / RULES.TILE)), int(floor(q.y / RULES.TILE))):
			return true
	return false


func on_fx(fx_name: String, args: Array) -> void:
	if fx_name != "wave":
		return
	SfxBus.play("wave")
	var o: Vector2 = args[0]
	var dir: Vector2 = args[1]
	for i in 7:
		var a := dir.angle() + lerpf(-HALF_ANGLE, HALF_ANGLE, i / 6.0)
		for r: float in [8.0, 16.0, 24.0]:
			CorePlayer.burst(player.fx_parent(), o + Vector2(cos(a), sin(a)) * r, RULES.C_SPARK, 1, 25.0, 0.18, Vector2.ZERO)
	var m := mgr()
	if m:
		m.shake(1.2, 0.12)


func draw_overlay(ci: CanvasItem) -> void:
	if player.item_state & BIT_CONE == 0:
		return
	# Cone desenhado durante o aviso de 0,2 s
	var a0: float = player.aim.angle()
	var c := RULES.C_WARN
	c.a = 0.7
	var o := Vector2(0, -0.5)
	ci.draw_line(o, o + Vector2(cos(a0 - HALF_ANGLE), sin(a0 - HALF_ANGLE)) * RANGE, c, 1.0)
	ci.draw_line(o, o + Vector2(cos(a0 + HALF_ANGLE), sin(a0 + HALF_ANGLE)) * RANGE, c, 1.0)
	ci.draw_arc(o, RANGE, a0 - HALF_ANGLE, a0 + HALF_ANGLE, 10, c, 1.0)
