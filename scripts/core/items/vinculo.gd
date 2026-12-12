extends "res://scripts/core/core_item.gd"

## Vínculo (Utilidade) — docs/nucleo_universal.md §8 #14.
## ELO (K): teleporta para perto do jogador mais próximo da mira (aliado ou
## inimigo), alcance 12 tiles. Aviso: círculo no destino por 0,3 s. Recarga 6 s.
## Passiva SINTONIA: ao chegar, +1 stamina para o Suporte (e para o aliado, em
## times).

const CD := 6.0
const RANGE := 96.0
const TELL := 0.3
const NEAR := 10.0
const MIN_DOT := 0.3

var _dest := Vector2.ZERO
var _tell_t := 0.0               ## todos os peers: círculo no destino

# host
var _h_at := -1.0
var _h_dest := Vector2.ZERO


func _init() -> void:
	id = "vinculo"
	item_name = "Vínculo"
	axis = "utility"


func on_input(inp: Dictionary, _delta: float) -> void:
	if inp.utility and cooldown <= 0.0:
		cooldown = CD
		request("elo", [player.aim_from(inp)])


func tick_local(delta: float) -> void:
	super(delta)
	if _tell_t > 0.0:
		_tell_t -= delta
		var k := int(_tell_t * 30.0)
		if k % 3 == 0:
			for i in 8:
				var a := TAU * i / 8.0 + _tell_t * 6.0
				CorePlayer.burst(player.fx_parent(), _dest + Vector2(cos(a), sin(a)) * 6.0, RULES.C_INFO, 1, 2.0, 0.1, Vector2.ZERO)


func bot_input(inp: Dictionary, target: Node, dist: float) -> void:
	if target == null or cooldown > 0.0:
		return
	if dist > 40.0 and dist < RANGE and randf() < 0.01:
		var d: Vector2 = target.global_position - player.global_position
		inp.utility = true
		inp.x = signf(d.x) if absf(d.x) > 6.0 else 0.0
		inp.y = signf(d.y) if absf(d.y) > 10.0 else 0.0


# ── Host ─────────────────────────────────────────────────────────────────────

func host_request(action: String, args: Array) -> void:
	if action != "elo" or not host_ready():
		return
	host_use(CD)
	var m := mgr()
	var aim: Vector2 = args[0] if args.size() > 0 and args[0] is Vector2 else Vector2(player.facing, 0)
	aim = aim.normalized() if aim != Vector2.ZERO else Vector2(player.facing, 0)
	var best: Node = null
	var best_score := -INF
	for q in m.players():
		if q == player or not m.is_alive(q.player_index):
			continue
		var to: Vector2 = q.global_position - player.global_position
		var dist := to.length()
		if dist > RANGE or dist < 1.0:
			continue
		var dot := aim.dot(to / dist)
		if dot < MIN_DOT:
			continue
		var score := dot * 2.0 - dist / RANGE
		if score > best_score:
			best_score = score
			best = q
	if best == null:
		fx("miss", [])
		return
	var side := signf(player.global_position.x - best.global_position.x)
	if side == 0.0:
		side = -best.facing
	_h_dest = m.free_spot(best.global_position + Vector2(side * NEAR, 0), best.global_position)
	_h_at = now() + TELL
	fx("tell", [_h_dest])


func host_tick(_delta: float) -> void:
	if _h_at < 0.0 or now() < _h_at:
		return
	_h_at = -1.0
	mgr().teleport(pid(), _h_dest)
	fx("arrive", [])


func host_round_start() -> void:
	super()
	_h_at = -1.0


# ── Todos os peers ───────────────────────────────────────────────────────────

func on_fx(fx_name: String, args: Array) -> void:
	match fx_name:
		"tell":
			_dest = args[0]
			_tell_t = TELL
			SfxBus.play("seal")
		"miss":
			SfxBus.play("empty")
		"arrive":
			_tell_t = 0.0
			if is_owner():
				player.gain_stamina(1)  # Sintonia
			CorePlayer.burst(player.fx_parent(), player.global_position + Vector2(0, -6), RULES.C_SUCCESS, 4, 15.0, 0.3, Vector2(0, -20))
