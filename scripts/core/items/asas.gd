extends "res://scripts/core/core_item.gd"

## Asas Planadoras (Ataque) — docs/nucleo_universal.md §8 #19.
## MERGULHO (J, só no ar): as asas se fecham (aviso de 0,1 s) e o jogador
## investe na diagonal para baixo: Dano + empurrão em quem tocar. Errar deixa
## 0,4 s exposto no pouso. Recarga 1,5 s.
## Passiva PLANEIO: segurar pulo no ar plana (queda lenta) por até 1,5 s por salto.

const CD := 1.5
const WINDUP := 0.1
const DIVE := Vector2(150.0, 210.0)
const DIVE_MAX := 0.7
const HIT_R := 8.0
const PUSH := 180.0
const WHIFF := 0.4
const GLIDE_FALL := 35.0
const GLIDE_TIME := 1.5
const BIT_GLIDE := 256
const BIT_FOLD := 512

var _windup := 0.0
var _diving := 0.0
var _dive_dir := Vector2.ZERO
var _glide := GLIDE_TIME

# host
var _h_dive := 0.0
var _h_dir := Vector2.ZERO
var _h_hit := false


func _init() -> void:
	id = "asas"
	item_name = "Asas Planadoras"
	axis = "attack"


# ── Cliente ──────────────────────────────────────────────────────────────────

func on_input(inp: Dictionary, delta: float) -> void:
	var grounded: bool = player.is_grounded()
	if grounded:
		_glide = GLIDE_TIME
	# Planeio
	var gliding := false
	if not grounded and inp.jump_held and player.velocity.y > GLIDE_FALL and _glide > 0.0 \
			and _diving <= 0.0 and _windup <= 0.0:
		player.velocity.y = GLIDE_FALL
		_glide -= delta
		gliding = true
	_set_bit(BIT_GLIDE, gliding)
	# Mergulho
	if inp.attack and cooldown <= 0.0 and not grounded and _diving <= 0.0 and _windup <= 0.0:
		cooldown = CD
		_windup = WINDUP
		var sx: float = inp.x if inp.x != 0.0 else player.facing
		_dive_dir = Vector2(signf(sx) * DIVE.x, DIVE.y)
		player.facing = signf(sx)
		_set_bit(BIT_FOLD, true)


func physics_override(delta: float, _inp: Dictionary) -> bool:
	if _windup > 0.0:
		_windup -= delta
		player.velocity = Vector2.ZERO  # asas se fecham: para no ar por um instante
		if _windup <= 0.0:
			_diving = DIVE_MAX
			request("dive", [_dive_dir.normalized()])
			SfxBus.play("dive")
		return true
	if _diving <= 0.0:
		return false
	_diving -= delta
	player.velocity = _dive_dir
	player.move_and_slide()
	player.show_attack(0.05)
	if player.is_on_floor() or player.is_on_wall() or _diving <= 0.0:
		_diving = 0.0
		_set_bit(BIT_FOLD, false)
		player.squash(Vector2(1.3, 0.75), 0.16)
		request("land")
	return true


func _set_bit(bit: int, on: bool) -> void:
	if not is_owner():
		return
	if on:
		player.item_state |= bit
	else:
		player.item_state &= ~bit


func on_round_reset() -> void:
	super()
	_windup = 0.0
	_diving = 0.0
	_glide = GLIDE_TIME
	_set_bit(BIT_GLIDE | BIT_FOLD, false)


func bot_input(inp: Dictionary, target: Node, _dist: float) -> void:
	if target == null:
		return
	var d: Vector2 = target.global_position - player.global_position
	if not player.is_grounded() and cooldown <= 0.0 and d.y > 8.0 and d.y < 50.0 \
			and absf(d.x) < d.y * 0.9 and randf() < 0.25:
		inp.attack = true
		inp.x = signf(d.x)
	elif not player.is_grounded() and d.y < -6.0 and randf() < 0.5:
		inp.jump_held = true


# ── Host ─────────────────────────────────────────────────────────────────────

func host_request(action: String, args: Array) -> void:
	match action:
		"dive":
			if not host_ready():
				return
			host_use(CD)
			_h_dir = args[0] if args.size() > 0 and args[0] is Vector2 else Vector2(player.facing, 1).normalized()
			_h_dive = DIVE_MAX + 0.1
			_h_hit = false
		"land":
			if _h_dive > 0.0 and not _h_hit:
				fx("whiff", [])
			_h_dive = 0.0


func host_tick(delta: float) -> void:
	if _h_dive <= 0.0 or _h_hit:
		return
	_h_dive -= delta
	var m := mgr()
	var me := pid()
	var vid: int = m.find_target(me, player.global_position + _h_dir * 3.0, HIT_R)
	if vid == -1:
		return
	_h_hit = true
	m.resolve_hit(vid, RULES.hit({
		"dano": true, "push": _h_dir * PUSH, "origin": player.global_position,
		"attacker": me, "source": id, "melee": true,
	}))
	m.broadcast("_b_hitstop", [me, vid, 0.06])


func host_round_start() -> void:
	super()
	_h_dive = 0.0


# ── Todos os peers ───────────────────────────────────────────────────────────

func on_fx(fx_name: String, _args: Array) -> void:
	if fx_name == "whiff":
		CorePlayer.burst(player.fx_parent(), player.global_position + Vector2(0, 4), RULES.C_DUST, 8, 30.0, 0.3, Vector2(0, 30))
		if is_owner():
			player.recover(WHIFF)


func draw_overlay(ci: CanvasItem) -> void:
	var col := Color(0.95, 0.95, 0.98, 0.9)
	if player.item_state & BIT_GLIDE:
		# Asas abertas
		ci.draw_line(Vector2(-2, -2), Vector2(-9, -5), col, 1.0)
		ci.draw_line(Vector2(2, -2), Vector2(9, -5), col, 1.0)
		ci.draw_line(Vector2(-9, -5), Vector2(-6, -1), col, 1.0)
		ci.draw_line(Vector2(9, -5), Vector2(6, -1), col, 1.0)
	elif player.item_state & BIT_FOLD:
		# Asas fechadas (aviso do mergulho)
		ci.draw_line(Vector2(-2, -3), Vector2(-3, -9), col, 1.0)
		ci.draw_line(Vector2(2, -3), Vector2(3, -9), col, 1.0)
