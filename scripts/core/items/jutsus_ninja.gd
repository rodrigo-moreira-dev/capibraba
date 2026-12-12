extends "res://scripts/core/core_item.gd"

## Jutsus Ninja (Defesa) — docs/nucleo_universal.md §8 #3.
##   KAWARIMI (L): janela de 0,30 s. Contra golpe corpo a corpo deixa um tronco
##     e reaparece atrás do atacante; contra projétil some em poeira e reaparece
##     atrás de quem lançou. 3 cargas por rodada, gasta ao errar.
##   INVISIBILIDADE (gesto): baixo, parado no chão, por 2 s → 3 s invisível.
##     Rivais só veem a poeira dos passos. Atacar, lançar, Kawarimi ou Controle
##     revelam (CorePlayer cuida de ataque e Controle).

const WINDOW := 0.30
const CHARGES := 3
const BEHIND := 10.0
const INVIS_HOLD := 2.0
const INVIS_TIME := 3.0
const C_LOG := Color(0.55, 0.38, 0.22)

var charges := CHARGES           ## espelho em todos os peers

# cliente
var _crouch_t := 0.0
var _invis_t := 0.0
var _step_t := 0.0
var _armed_t := 0.0              ## aviso visual da janela (todos os peers)


func _init() -> void:
	id = "jutsus_ninja"
	item_name = "Jutsus Ninja"
	axis = "defense"


# ── Cliente ──────────────────────────────────────────────────────────────────

func on_input(inp: Dictionary, delta: float) -> void:
	if inp.defense and charges > 0:
		player.invisible = false
		request("kawarimi")
	# Gesto de invisibilidade: baixo segurado, parado, no chão
	var crouching: bool = inp.y > 0.0 and inp.x == 0.0 and not inp.jump_held \
		and player.is_grounded() and absf(player.velocity.x) < 4.0
	if crouching and not player.invisible:
		_crouch_t += delta
		if _crouch_t >= INVIS_HOLD:
			_crouch_t = 0.0
			player.invisible = true
			_invis_t = INVIS_TIME
			SfxBus.play("stealth")
	else:
		_crouch_t = 0.0


func tick_local(delta: float) -> void:
	super(delta)
	_armed_t = maxf(_armed_t - delta, 0.0)
	if is_owner() and player.invisible:
		_invis_t -= delta
		if _invis_t <= 0.0:
			player.invisible = false
	# Rivais veem a poeira dos passos de quem está invisível
	if player.invisible and absf(player.velocity.x) > 10.0 and absf(player.velocity.y) < 5.0:
		_step_t -= delta
		if _step_t <= 0.0:
			_step_t = 0.18
			CorePlayer.burst(player.fx_parent(), player.global_position + Vector2(0, 4), RULES.C_DUST, 2, 10.0, 0.3, Vector2(0, 20))


func on_round_reset() -> void:
	super()
	_crouch_t = 0.0
	_invis_t = 0.0
	_armed_t = 0.0


func bot_input(inp: Dictionary, target: Node, dist: float) -> void:
	if target == null or charges <= 0:
		return
	var threat: bool = dist < 16.0 and (target.pose == "attack" or target.charge > 0.5)
	var m := mgr()
	if m and multiplayer.is_server():
		threat = threat or not m.projectiles_near(player.global_position, 24.0, pid()).is_empty()
	if threat and randf() < 0.3:
		inp.defense = true


# ── Host ─────────────────────────────────────────────────────────────────────

func host_round_start() -> void:
	super()
	charges = CHARGES
	fx("charges", [charges])


func host_request(action: String, _args: Array) -> void:
	if action != "kawarimi" or charges <= 0:
		return
	charges -= 1
	open_window(WINDOW)
	fx("charges", [charges])
	fx("arm", [])


func host_window_hit(hit: Dictionary) -> bool:
	var m := mgr()
	var origin: Vector2 = player.global_position
	var dest := origin
	var a: Node = m.get_player_node(int(hit.attacker)) if int(hit.attacker) != -1 else null
	if a:
		var side := signf(origin.x - a.global_position.x)
		if side == 0.0:
			side = -a.facing
		dest = m.free_spot(a.global_position - Vector2(side * BEHIND, 0), origin)
	fx("swap", [origin, bool(hit.get("projectile", false))])
	m.teleport(pid(), dest)
	return true


# ── Todos os peers ───────────────────────────────────────────────────────────

func on_fx(fx_name: String, args: Array) -> void:
	match fx_name:
		"charges":
			charges = int(args[0])
		"arm":
			_armed_t = WINDOW
			SfxBus.play("kawarimi_arm")
		"swap":
			SfxBus.play("kawarimi")
			var pos: Vector2 = args[0]
			if bool(args[1]):
				CorePlayer.burst(player.fx_parent(), pos, RULES.C_DUST, 14, 40.0, 0.5, Vector2(0, -10))
			else:
				_spawn_log(pos)


func _spawn_log(pos: Vector2) -> void:
	var s := Sprite2D.new()
	s.texture = ART.sprite("log", [".##.", "####", "#.##", "####", "##.#", "####", ".##."], C_LOG)
	s.global_position = pos
	s.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	player.fx_parent().add_child(s)
	var tw := s.create_tween()
	tw.tween_property(s, "position:y", pos.y + 6.0, 0.4).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.parallel().tween_property(s, "modulate:a", 0.0, 0.6).set_delay(0.3)
	tw.tween_callback(s.queue_free)
	CorePlayer.burst(player.fx_parent(), pos, RULES.C_DUST, 8, 30.0, 0.3, Vector2.ZERO)


func draw_overlay(ci: CanvasItem) -> void:
	if _armed_t > 0.0:
		var c := RULES.C_DEFENSE
		c.a = 0.8
		ci.draw_arc(Vector2(0, -0.5), 9.0, 0.0, TAU, 16, c, 1.0)


func overhead() -> Array:
	return [[charges, CHARGES, RULES.C_DEFENSE]] if charges > 0 else []
