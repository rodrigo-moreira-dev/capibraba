extends "res://scripts/core/core_item.gd"

## Botas de Investida (Utilidade) — docs/nucleo_universal.md §8 #5.
## INVESTIDA (Shift, substitui o dash): dash com i-frames que dá empurrão leve
## em quem atravessa. Não afeta quem está no Guard. Custo: 1 stamina.
## Passiva CORRIDA: 1 s correndo no chão leva à velocidade máxima (rastro
## laranja); nela, o próximo combo das Luvas começa no 2º golpe.

const PUSH := 150.0
const LIFT := -60.0
const RUN_TIME := 1.0
const BIT_SPEED := 64

var at_speed := false
var _run_t := 0.0
var _trail_t := 0.0

# host
var _charge_t := 0.0
var _charge_dir := Vector2.RIGHT
var _charged := []


func _init() -> void:
	id = "botas_investida"
	item_name = "Botas de Investida"
	axis = "utility"


# ── Cliente ──────────────────────────────────────────────────────────────────

func replaces_dash() -> bool:
	return true


func dash(inp: Dictionary) -> void:
	if not player.spend_stamina(1):
		SfxBus.play("empty")
		return
	var dir: Vector2 = player.aim_from(inp)
	player.start_dash(dir)
	SfxBus.play("rush")
	request("charge", [dir])


func consume_speed() -> void:
	at_speed = false
	_run_t = 0.0
	player.item_state &= ~BIT_SPEED


func tick_local(delta: float) -> void:
	super(delta)
	if is_owner():
		var running: bool = player.is_grounded() and absf(player.velocity.x) >= CoreRules.RUN_SPEED * 0.9
		if running:
			_run_t += delta
			if _run_t >= RUN_TIME and not at_speed:
				at_speed = true
				player.item_state |= BIT_SPEED
				SfxBus.play("charge", 1.5)
		elif not at_speed or absf(player.velocity.x) < 10.0:
			if at_speed:
				consume_speed()
			_run_t = 0.0
	# Rastro laranja na velocidade máxima (todos os peers)
	if player.item_state & BIT_SPEED:
		_trail_t -= delta
		if _trail_t <= 0.0:
			_trail_t = 0.05
			CorePlayer.burst(player.fx_parent(), player.global_position + Vector2(-player.facing * 3.0, 2), RULES.C_POWER, 1, 8.0, 0.25, Vector2.ZERO)


func on_round_reset() -> void:
	super()
	at_speed = false
	_run_t = 0.0
	if is_owner():
		player.item_state &= ~BIT_SPEED


func bot_input(inp: Dictionary, target: Node, dist: float) -> void:
	if target and dist > 20.0 and dist < 60.0 and player.stamina > 0 and randf() < 0.02:
		var d: Vector2 = target.global_position - player.global_position
		inp.dash = true
		inp.x = signf(d.x)
		inp.y = 0.0


# ── Host ─────────────────────────────────────────────────────────────────────

func host_request(action: String, args: Array) -> void:
	if action != "charge":
		return
	var dir: Vector2 = args[0] if args.size() > 0 and args[0] is Vector2 else Vector2(player.facing, 0)
	_charge_dir = dir.normalized() if dir != Vector2.ZERO else Vector2(player.facing, 0)
	_charge_t = CoreRules.DASH_TIME + 0.05
	_charged.clear()


func host_tick(delta: float) -> void:
	if _charge_t <= 0.0:
		return
	_charge_t -= delta
	var m := mgr()
	var me := pid()
	for vid: int in m.targets_in(player.global_position, 8.0, me):
		if _charged.has(vid):
			continue
		_charged.append(vid)
		var v: Node = m.get_player_node(vid)
		if v == null or v.guarding:
			continue  # quem está no Guard não é afetado
		var side: float = signf(_charge_dir.x) if _charge_dir.x != 0.0 else player.facing
		m.resolve_hit(vid, RULES.hit({
			"push": Vector2(side * PUSH, LIFT), "origin": player.global_position,
			"attacker": me, "source": id, "melee": true,
		}))
		fx("bump", [v.global_position])


func host_round_start() -> void:
	super()
	_charge_t = 0.0
	_charged.clear()


func on_fx(fx_name: String, args: Array) -> void:
	if fx_name == "bump":
		SfxBus.play("punch_hit", 1.2)
		CorePlayer.burst(player.fx_parent(), args[0], RULES.C_POWER, 5, 30.0, 0.15, Vector2.ZERO)
