extends CharacterBody2D
class_name NinjaPlayer

## NinjaPlayer - Ninja do minigame Ninjas (movimento inspirado no TowerFall).
##
## Movimento (dono do nó = autoridade; mesmo padrão cliente-autoritativo do
## modo PICO-8 — o host decide só o COMBATE, no NinjaManager):
##   - Chão/ar: corrida, pulo com coyote/buffer e corte de pulo, wall jump.
##   - PAREDE: encostar segurando a direção dela → gruda; cima/baixo escala.
##     Pulo = wall jump; direção oposta = solta; no topo da parede, sobe na borda.
##   - TETO: bater a cabeça segurando pulo/cima → gruda; anda de cabeça para
##     baixo; baixo ou pulo solta. Quinas internas: parede ↔ teto sem soltar.
##   - STAMINA: 2 s grudado (parede + teto), recarrega ao tocar o chão.
##   - DASH (8 direções, 0,16 s, cooldown 0,65 s): INTANGÍVEL — kunai,
##     shuriken e pisão não pegam. Não atravessa paredes.
##   - INVISÍVEL: segurar baixo parado no chão por 2 s → 3 s invisível. Rivais
##     só veem a poeira dos passos; o dono se vê a 30%. Atacar, lançar ou usar
##     Kawarimi revela na hora.
## Ações (pedidas ao host): kunai (8 direções), shuriken (atordoa), Kawarimi
## (janela de 0,30 s). Pisar na cabeça de alguém pede um stun de 0,7 s.
##
## Escala: 1 unidade = 1 px do mundo 320x184 (a câmera amplia por fator inteiro).

const ART := preload("res://scripts/ninja/ninja_art.gd")
const LEVEL := preload("res://scripts/ninja/ninja_level.gd")

const PALETTE: Array[Color] = [
	Color(0.72, 0.56, 0.28),
	Color(0.40, 0.24, 0.12),
	Color(0.75, 0.30, 0.15),
	Color(0.60, 0.60, 0.60),
	Color(0.90, 0.55, 0.08),
	Color(0.50, 0.25, 0.78),
]

# ── Movimento ──────────────────────────────────────────────────────────────
const RUN_SPEED   := 88.0
const ACCEL       := 1000.0
const AIR_ACCEL   := 650.0
const GRAVITY     := 640.0
const MAX_FALL    := 230.0
const JUMP_VEL    := -215.0
const JUMP_CUT    := 0.5
const COYOTE      := 0.08
const JUMP_BUFFER := 0.10
const WALL_JUMP   := Vector2(115.0, -205.0)
const CLIMB_SPEED := 58.0
const CEIL_SPEED  := 64.0
const LEDGE_HOP   := Vector2(55.0, -150.0)
const STAMINA_MAX := 2.0
const STAMINA_WARN := 0.6

# ── Dash ───────────────────────────────────────────────────────────────────
const DASH_SPEED := 250.0
const DASH_TIME  := 0.16
const DASH_CD    := 0.65

# ── Ações ──────────────────────────────────────────────────────────────────
const ATTACK_CD   := 0.35
const ATTACK_POSE := 0.14
const THROW_CD    := 0.25
const KAWARIMI_WINDOW := 0.30  # precisa bater com NinjaManager.KAWARIMI_WINDOW
const KAWARIMI_CD := 0.40

# ── Invisibilidade ─────────────────────────────────────────────────────────
const STEALTH_CHARGE  := 2.0
const STEALTH_TIME    := 3.0
const OWN_GHOST_ALPHA := 0.3

# ── Pisão ──────────────────────────────────────────────────────────────────
const STOMP_BOUNCE := -190.0

# ── Cores de feedback (paleta funcional, AGENTS.md §9) ─────────────────────
const TINT_KAWARIMI := Color(0.55, 1.45, 1.9)  # ciano = teleporte
const TINT_WARN     := Color(1.9, 1.6, 0.5)    # amarelo = aviso (stamina)
const TINT_FLASH    := Color(4.0, 4.0, 4.0)    # flash branco (dano/stun)
const C_DUST        := Color(0.78, 0.74, 0.66, 0.85)

enum St { NORMAL, WALL, CEILING, DASH, STUN, DEAD }

# ── Identidade (derivada do nome do nó em _enter_tree) ─────────────────────
var player_index := 1
var is_bot := false

# ── Sincronizado (MultiplayerSynchronizer) ─────────────────────────────────
var facing := 1.0
var state: int = St.NORMAL
var wall_side := 0          ## -1 parede à esquerda, +1 à direita (estado WALL)
var pose := "idle"          ## nome do sprite em NinjaArt
var invisible := false
var attack_dir := Vector2.RIGHT

# ── Definido pelo NinjaManager (broadcast em todos os peers) ────────────────
var shurikens := 3
var kawarimis := 3

var body_color := PALETTE[0]

# ── Estado interno (autoridade) ────────────────────────────────────────────
var _stamina := STAMINA_MAX
var _coyote := 0.0
var _jump_buf := 0.0
var _jump_rising := false
var _dash_cd := 0.0
var _dash_t := 0.0
var _dash_dir := Vector2.RIGHT
var _attack_cd := 0.0
var _attack_pose := 0.0
var _throw_cd := 0.0
var _kawa_cd := 0.0
var _kawa_fx := 0.0
var _stealth_charge := 0.0
var _stealth_t := 0.0
var _stun_t := 0.0
var _stomp_cd := 0.0
var _freeze := 0.0
var _locked := 0.0
var _run_anim := 0.0
var _was_on_floor := true

# ── Bot ────────────────────────────────────────────────────────────────────
var _bot_dt := 0.0
var _bot_wander := 1.0
var _bot_stealth_hold := 0.0

# ── Visual ─────────────────────────────────────────────────────────────────
var _visual: Node2D
var _sprite: Sprite2D
var _kunai: Sprite2D
var _stars: Array[Sprite2D] = []
var _pips: Pips
var _marker: Sprite2D
var _squash := Vector2.ONE
var _flash := 0.0
var _ghost_t := 0.0
var _dust_t := 0.0
var _star_t := 0.0
var _marker_t := 0.0


## Identidade e autoridade vêm do NOME do nó, em TODOS os peers: no cliente o
## nó chega pelo MultiplayerSpawner sem a autoridade que o host definiu, e o
## estado de spawn é aplicado DEPOIS do `_enter_tree` (tarde demais). O nome
## sempre chega intacto: "bot_<índice>" (autoridade = host) ou "<peer_id>".
func _enter_tree() -> void:
	var n := String(name)
	is_bot = n.begins_with("bot_")
	player_index = n.trim_prefix("bot_").to_int()
	set_multiplayer_authority(1 if is_bot else player_index)
	# Portão de spawn: sincronizador SEMPRE do host. O Godot só aplica o filtro
	# de visibilidade do spawn a sincronizadores do host; com este portão, o nó
	# de um cliente também só é enviado a quem já carregou a cena (Session).
	var gate := get_node_or_null("SpawnGate")
	if gate:
		gate.set_multiplayer_authority(1)


## Nome do nó para um jogador (usado pelo NinjaManager ao spawnar).
static func node_name(pid: int, bot: bool) -> String:
	return ("bot_%d" if bot else "%d") % pid


func _ready() -> void:
	add_to_group("player")
	add_to_group("ninja_player")
	var data: Dictionary = NetworkManager.players.get(player_index, {})
	body_color = PALETTE[int(data.get("color_index", player_index - 1)) % PALETTE.size()]
	_build_visual()


# ═══════════════════════════════════════════════════════════════════════════════
# LOOP
# ═══════════════════════════════════════════════════════════════════════════════

func _physics_process(delta: float) -> void:
	_tick_visual(delta)
	if not is_multiplayer_authority() or state == St.DEAD:
		return

	_dash_cd = maxf(_dash_cd - delta, 0.0)
	_attack_cd = maxf(_attack_cd - delta, 0.0)
	_attack_pose = maxf(_attack_pose - delta, 0.0)
	_throw_cd = maxf(_throw_cd - delta, 0.0)
	_kawa_cd = maxf(_kawa_cd - delta, 0.0)
	_kawa_fx = maxf(_kawa_fx - delta, 0.0)
	_stomp_cd = maxf(_stomp_cd - delta, 0.0)

	# Hit-stop por jogador (Invariant G1: nada de Engine.time_scale global)
	if _freeze > 0.0:
		_freeze -= delta
		return

	_bot_dt = delta
	var inp := _gather_input()
	if _locked > 0.0:
		_locked -= delta
		inp = _empty_input()

	if state != St.STUN:
		_actions(inp)
	_update_stealth(delta, inp)

	match state:
		St.NORMAL:  _st_normal(delta, inp)
		St.WALL:    _st_wall(delta, inp)
		St.CEILING: _st_ceiling(delta, inp)
		St.DASH:    _st_dash(delta)
		St.STUN:    _st_stun(delta)

	global_position = LEVEL.wrap_pos(global_position)
	_check_stomp()
	_update_pose(delta)


# ═══════════════════════════════════════════════════════════════════════════════
# INPUT
# ═══════════════════════════════════════════════════════════════════════════════

func _empty_input() -> Dictionary:
	return {"x": 0.0, "y": 0.0, "jump": false, "jump_held": false, "dash": false,
		"attack": false, "throw": false, "kawarimi": false}


func _gather_input() -> Dictionary:
	if is_bot:
		return _bot_input()
	return {
		"x": _snap(Input.get_axis("move_left", "move_right")),
		"y": _snap(Input.get_axis("move_forward", "move_back")),
		"jump": Input.is_action_just_pressed("jump"),
		"jump_held": Input.is_action_pressed("jump"),
		"dash": Input.is_action_just_pressed("dash"),
		"attack": Input.is_action_just_pressed("ninja_attack"),
		"throw": Input.is_action_just_pressed("ninja_throw"),
		"kawarimi": Input.is_action_just_pressed("ninja_kawarimi"),
	}


## Direcional digital (8 direções): analógico vira -1/0/1.
func _snap(v: float) -> float:
	return 0.0 if absf(v) < 0.4 else signf(v)


## Direção de mira: o direcional; sem direcional, para frente (na parede, para
## longe dela).
func _aim(inp: Dictionary) -> Vector2:
	var v := Vector2(inp.x, inp.y)
	if v == Vector2.ZERO:
		v = Vector2(-wall_side if state == St.WALL else facing, 0.0)
	return v.normalized()


# ═══════════════════════════════════════════════════════════════════════════════
# ESTADOS DE MOVIMENTO
# ═══════════════════════════════════════════════════════════════════════════════

func _st_normal(delta: float, inp: Dictionary) -> void:
	var on_floor := is_on_floor()
	if on_floor:
		_coyote = COYOTE
		_stamina = STAMINA_MAX
	else:
		_coyote -= delta
	_jump_buf = JUMP_BUFFER if inp.jump else _jump_buf - delta

	var charging := _stealth_charge > 0.0
	var target_x: float = 0.0 if charging else inp.x * RUN_SPEED
	velocity.x = move_toward(velocity.x, target_x, (ACCEL if on_floor else AIR_ACCEL) * delta)
	if inp.x != 0.0 and not charging:
		facing = signf(inp.x)
	velocity.y = minf(velocity.y + GRAVITY * delta, MAX_FALL)

	# Pulo (chão/coyote) ou wall jump sem precisar grudar
	if _jump_buf > 0.0:
		if _coyote > 0.0:
			velocity.y = JUMP_VEL
			_jump_buf = 0.0
			_coyote = 0.0
			_jump_rising = true
			_play_jump_fx()
		else:
			var side := _wall_contact()
			if side != 0:
				_wall_jump(side)
	# Corte de pulo: soltar cedo = pulo baixo
	if _jump_rising and velocity.y < 0.0 and not inp.jump_held:
		velocity.y *= JUMP_CUT
		_jump_rising = false
	if velocity.y >= 0.0:
		_jump_rising = false

	move_and_slide()

	if is_on_floor() and not _was_on_floor:
		_play_land_fx()
	_was_on_floor = is_on_floor()

	if _stamina <= 0.0:
		return
	var side := _wall_contact()
	if not is_on_floor():
		if side != 0 and inp.x == side:
			_enter_wall(side)
		elif (inp.jump_held or inp.y < 0.0) and _touching(Vector2.UP):
			_enter_ceiling()
	elif side != 0 and inp.x == side and inp.y < 0.0:
		_enter_wall(side)  # do chão: encostado + cima = começa a escalar


func _st_wall(delta: float, inp: Dictionary) -> void:
	_stamina -= delta
	if _stamina <= 0.0:
		_fall_off()
		return
	if inp.jump:
		_wall_jump(wall_side)
		return
	if inp.x == -wall_side:
		state = St.NORMAL
		velocity = Vector2(-wall_side * 40.0, 0.0)
		return

	velocity = Vector2(wall_side * 20.0, inp.y * CLIMB_SPEED)
	move_and_slide()

	# Quina interna: subindo e bateu no teto → passa para o teto
	if inp.y < 0.0 and _touching(Vector2.UP):
		facing = -wall_side
		_enter_ceiling()
		return
	# Acabou a parede: no topo, sobe na borda; embaixo, só solta
	if not _touching(Vector2(wall_side, 0)):
		state = St.NORMAL
		if inp.y < 0.0:
			velocity = Vector2(wall_side * LEDGE_HOP.x, LEDGE_HOP.y)
		return
	if inp.y > 0.0 and is_on_floor():
		state = St.NORMAL


func _st_ceiling(delta: float, inp: Dictionary) -> void:
	_stamina -= delta
	if _stamina <= 0.0:
		_fall_off()
		return
	if inp.y > 0.0 or inp.jump:
		state = St.NORMAL
		velocity = Vector2(velocity.x * 0.5, 20.0)
		return
	if inp.x != 0.0:
		facing = signf(inp.x)

	velocity = Vector2(inp.x * CEIL_SPEED, -20.0)
	move_and_slide()

	# Quina interna: andando no teto e bateu na parede → passa para a parede.
	# Só sem "cima": cima + direção da parede fica no teto (senão o nó oscila
	# parede ↔ teto a cada frame na quina).
	var side := int(inp.x)
	if side != 0 and inp.y == 0.0 and _touching(Vector2(side, 0)):
		_enter_wall(side)
		return
	if not _touching(Vector2.UP):
		state = St.NORMAL  # passou da borda do teto: cai


func _st_dash(delta: float) -> void:
	velocity = _dash_dir * DASH_SPEED
	move_and_slide()
	_dash_t -= delta
	if _dash_t <= 0.0:
		state = St.NORMAL
		velocity *= 0.35  # slow-out


func _st_stun(delta: float) -> void:
	_stun_t -= delta
	velocity.x = move_toward(velocity.x, 0.0, 400.0 * delta)
	velocity.y = minf(velocity.y + GRAVITY * delta, MAX_FALL)
	move_and_slide()
	if _stun_t <= 0.0:
		state = St.NORMAL


func _enter_wall(side: int) -> void:
	state = St.WALL
	wall_side = side
	facing = -side
	velocity = Vector2.ZERO
	_jump_rising = false
	_squash_to(Vector2(0.85, 1.12), 0.12)


func _enter_ceiling() -> void:
	state = St.CEILING
	velocity = Vector2.ZERO
	_jump_rising = false
	_squash_to(Vector2(1.12, 0.85), 0.12)


func _wall_jump(side: int) -> void:
	state = St.NORMAL
	velocity = Vector2(-side * WALL_JUMP.x, WALL_JUMP.y)
	facing = -side
	_jump_buf = 0.0
	_jump_rising = true
	_play_jump_fx()


func _fall_off() -> void:
	var away := -wall_side if state == St.WALL else 0
	state = St.NORMAL
	velocity = Vector2(away * 20.0, 0.0)
	_flash = 0.08
	SfxBus.play("stamina_out")


func _wall_contact() -> int:
	if _touching(Vector2.LEFT):
		return -1
	if _touching(Vector2.RIGHT):
		return 1
	return 0


func _touching(dir: Vector2) -> bool:
	return test_move(global_transform, dir)


# ═══════════════════════════════════════════════════════════════════════════════
# AÇÕES
# ═══════════════════════════════════════════════════════════════════════════════

func _actions(inp: Dictionary) -> void:
	if inp.dash:
		_start_dash(inp)
	if inp.attack:
		_do_attack(inp)
	if inp.throw:
		_do_throw(inp)
	if inp.kawarimi:
		_do_kawarimi()


func _start_dash(inp: Dictionary) -> void:
	if _dash_cd > 0.0 or state == St.DASH:
		return
	var d := Vector2(inp.x, inp.y)
	if d == Vector2.ZERO:
		d = Vector2(-wall_side if state == St.WALL else facing, 0.0)
	_dash_dir = d.normalized()
	if _dash_dir.x != 0.0:
		facing = signf(_dash_dir.x)
	state = St.DASH
	_dash_t = DASH_TIME
	_dash_cd = DASH_CD
	_stealth_charge = 0.0
	_jump_rising = false
	SfxBus.play("dash")
	# Stretch na direção do dash
	var horiz := absf(_dash_dir.x) >= absf(_dash_dir.y)
	_squash_to(Vector2(1.3, 0.75) if horiz else Vector2(0.75, 1.3), 0.14)


func _do_attack(inp: Dictionary) -> void:
	if _attack_cd > 0.0:
		return
	_attack_cd = ATTACK_CD
	_attack_pose = ATTACK_POSE
	attack_dir = _aim(inp)
	if state != St.WALL and attack_dir.x != 0.0:
		facing = signf(attack_dir.x)
	_stealth_charge = 0.0
	reveal()
	SfxBus.play("kunai")
	_squash_to(Vector2(1.15, 0.9), 0.12)
	_mgr_call("request_attack", [player_index, attack_dir])


func _do_throw(inp: Dictionary) -> void:
	if _throw_cd > 0.0:
		return
	_throw_cd = THROW_CD
	if shurikens <= 0:
		SfxBus.play("empty")
		return
	var dir := _aim(inp)
	_stealth_charge = 0.0
	reveal()
	_mgr_call("request_throw", [player_index, global_position + dir * 5.0, dir])


func _do_kawarimi() -> void:
	if _kawa_cd > 0.0:
		return
	_kawa_cd = KAWARIMI_CD
	if kawarimis <= 0:
		SfxBus.play("empty")
		return
	_kawa_fx = KAWARIMI_WINDOW
	_stealth_charge = 0.0
	reveal()
	SfxBus.play("kawarimi_arm")
	_mgr_call("request_kawarimi", [player_index])


func _check_stomp() -> void:
	if state != St.NORMAL or velocity.y <= 20.0 or _stomp_cd > 0.0:
		return
	for p: NinjaPlayer in get_tree().get_nodes_in_group("ninja_player"):
		if p == self or p.state == St.DEAD or p.state == St.DASH:
			continue
		var d := p.global_position - global_position
		if absf(d.x) < 7.0 and d.y > 5.0 and d.y < 10.0:
			_stomp_cd = 0.25
			velocity.y = STOMP_BOUNCE
			_jump_rising = false
			_squash_to(Vector2(1.25, 0.8), 0.14)
			SfxBus.play("stomp")
			_mgr_call("request_stomp", [player_index, p.player_index])
			return


# ── Invisibilidade ────────────────────────────────────────────────────────────

func _update_stealth(delta: float, inp: Dictionary) -> void:
	if invisible:
		_stealth_t -= delta
		if _stealth_t <= 0.0:
			_set_invisible(false)
		return
	if state == St.NORMAL and is_on_floor() and inp.y > 0.0 and inp.x == 0.0:
		_stealth_charge += delta
		if _stealth_charge >= STEALTH_CHARGE:
			_stealth_charge = 0.0
			_stealth_t = STEALTH_TIME
			_set_invisible(true)
	else:
		_stealth_charge = 0.0


func _set_invisible(v: bool) -> void:
	if invisible == v:
		return
	invisible = v
	_send_smoke()


## Revela na hora (ataque, arremesso, Kawarimi, stun). Só o dono muda o estado.
func reveal() -> void:
	if is_multiplayer_authority():
		_stealth_charge = 0.0
		_set_invisible(false)


func _send_smoke() -> void:
	if multiplayer.has_multiplayer_peer():
		_smoke_fx.rpc()
	else:
		_smoke_fx()


@rpc("authority", "call_local", "unreliable")
func _smoke_fx() -> void:
	SfxBus.play("stealth")
	burst(_fx_parent(), global_position, Color(0.95, 0.95, 0.95, 0.8), 10, 30.0, 0.35, Vector2(0, -20))


# ═══════════════════════════════════════════════════════════════════════════════
# CHAMADAS DO GERENTE (rodam em TODOS os peers; só a autoridade move o nó)
# ═══════════════════════════════════════════════════════════════════════════════

func apply_stun(duration: float) -> void:
	_flash = 0.08
	_squash_to(Vector2(1.25, 0.75), 0.18)
	if is_multiplayer_authority():
		reveal()
		state = St.STUN
		_stun_t = duration
		velocity.x *= 0.3
		_stealth_charge = 0.0


func apply_kill() -> void:
	state = St.DEAD
	invisible = false
	visible = false


func apply_teleport(pos: Vector2) -> void:
	_flash = 0.12
	_squash_to(Vector2(0.7, 1.3), 0.16)
	if is_multiplayer_authority():
		global_position = pos
		velocity = Vector2.ZERO
		state = St.NORMAL
		reveal()


func apply_push(push: Vector2) -> void:
	_flash = 0.06
	if is_multiplayer_authority():
		if state != St.DASH:
			state = St.NORMAL
		velocity = push


func freeze(duration: float) -> void:
	_freeze = maxf(_freeze, duration)


## Início de round: volta ao spawn, controles travados por `lock` segundos.
func round_reset(pos: Vector2, lock: float) -> void:
	visible = true
	_locked = lock
	_marker_t = lock + 1.0
	if is_multiplayer_authority():
		global_position = pos
		velocity = Vector2.ZERO
		state = St.NORMAL
		wall_side = 0
		invisible = false
		_stamina = STAMINA_MAX
		_stealth_charge = 0.0
		_dash_cd = 0.0
		_attack_cd = 0.0
		_freeze = 0.0


func is_dashing() -> bool:
	return state == St.DASH


func is_alive() -> bool:
	return state != St.DEAD


func _mgr_call(method: String, args: Array) -> void:
	var mgr := get_tree().get_first_node_in_group("ninja_manager")
	if mgr:
		mgr.to_host(method, args)


# ═══════════════════════════════════════════════════════════════════════════════
# BOT (IA simples)
# ═══════════════════════════════════════════════════════════════════════════════

func _bot_input() -> Dictionary:
	var inp := _empty_input()
	var target := _bot_target()

	# De vez em quando, fica invisível (segura baixo parado por 2 s)
	if _bot_stealth_hold > 0.0:
		_bot_stealth_hold -= _bot_dt
		inp.y = 1.0
		return inp
	if state == St.NORMAL and is_on_floor() and not invisible and randf() < 0.002:
		_bot_stealth_hold = STEALTH_CHARGE + 0.1

	if target == null:
		_bot_wander -= _bot_dt
		if _bot_wander <= 0.0:
			_bot_wander = randf_range(0.6, 1.6)
			facing = -facing
		inp.x = facing
		if is_on_floor() and _touching(Vector2(facing, 0)):
			inp.jump = true
			inp.jump_held = true
		return inp

	var d := target.global_position - global_position
	inp.x = signf(d.x) if absf(d.x) > 6.0 else 0.0

	match state:
		St.WALL:
			inp.x = wall_side
			inp.y = -1.0 if d.y < 0.0 else 1.0
			if randf() < 0.03:
				inp.jump = true
		St.CEILING:
			inp.jump_held = true
			if absf(d.x) < 8.0 and d.y > 0.0:
				inp.y = 1.0  # cai em cima do alvo (pisão)
		_:
			if is_on_floor() and inp.x != 0.0 and _touching(Vector2(inp.x, 0)):
				inp.jump = true
				inp.jump_held = true
			elif d.y < -14.0 and is_on_floor() and randf() < 0.06:
				inp.jump = true
				inp.jump_held = true

	if d.length() < 14.0 and randf() < 0.2:
		inp.attack = true
		inp.x = signf(d.x) if absf(d.x) > 3.0 else 0.0
		inp.y = signf(d.y) if absf(d.y) > 5.0 else 0.0
	elif absf(d.y) < 6.0 and absf(d.x) < 140.0 and shurikens > 0 and randf() < 0.015:
		inp.throw = true
		inp.x = signf(d.x)
		inp.y = 0.0
	if randf() < 0.006:
		inp.dash = true

	# Lê o golpe do rival: se alguém perto está atacando, tenta o Kawarimi
	for p: NinjaPlayer in get_tree().get_nodes_in_group("ninja_player"):
		if p == self or not p.is_alive():
			continue
		if p.pose == "attack" and p.global_position.distance_to(global_position) < 18.0 \
				and kawarimis > 0 and randf() < 0.3:
			inp.kawarimi = true
	return inp


func _bot_target() -> NinjaPlayer:
	var best: NinjaPlayer = null
	var best_d := INF
	for p: NinjaPlayer in get_tree().get_nodes_in_group("ninja_player"):
		if p == self or not p.is_alive() or p.invisible:
			continue
		var dd := p.global_position.distance_to(global_position)
		if dd < best_d:
			best_d = dd
			best = p
	return best


# ═══════════════════════════════════════════════════════════════════════════════
# VISUAL / GAME FEEL
# ═══════════════════════════════════════════════════════════════════════════════

func _update_pose(delta: float) -> void:
	match state:
		St.STUN:
			pose = "stun"
		St.DASH:
			pose = "air"
		_:
			if _attack_pose > 0.0:
				pose = "attack"
			elif _stealth_charge > 0.0:
				pose = "crouch"
			elif state == St.NORMAL and not is_on_floor():
				pose = "air"
			else:
				var speed := absf(velocity.y) if state == St.WALL else absf(velocity.x)
				if speed > 5.0:
					_run_anim += delta
					pose = "run_a" if int(_run_anim * 10.0) % 2 == 0 else "run_b"
				else:
					pose = "idle"


func _build_visual() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_visual = Node2D.new()
	_visual.name = "Visual"
	add_child(_visual)

	_sprite = Sprite2D.new()
	_sprite.texture = ART.texture("idle", body_color)
	_visual.add_child(_sprite)

	_kunai = Sprite2D.new()
	_kunai.texture = ART.texture("kunai")
	_kunai.visible = false
	_visual.add_child(_kunai)

	for i in 2:
		var s := Sprite2D.new()
		s.texture = ART.texture("stun_star")
		s.visible = false
		_visual.add_child(s)
		_stars.append(s)

	_pips = Pips.new()
	_pips.ninja = self
	add_child(_pips)

	# Seta sobre o jogador LOCAL no começo do round ("este é você")
	_marker = Sprite2D.new()
	_marker.texture = _marker_texture()
	_marker.position = Vector2(0, -20)
	_marker.visible = false
	add_child(_marker)


func _tick_visual(delta: float) -> void:
	if state == St.DEAD:
		visible = false
		return
	visible = true

	var local_human := is_multiplayer_authority() and not is_bot
	var alpha := 1.0
	if invisible:
		alpha = OWN_GHOST_ALPHA if local_human else 0.0
	_visual.modulate.a = alpha
	_pips.visible = alpha > 0.01
	_pips.queue_redraw()

	# Sprite + orientação (parede/teto reusam o sprite de corrida)
	_sprite.texture = ART.texture(pose, body_color)
	_sprite.flip_h = false
	_sprite.flip_v = false
	_sprite.rotation = 0.0
	match state:
		St.WALL:
			if wall_side < 0:
				_sprite.flip_h = true
				_sprite.rotation = PI / 2.0
			else:
				_sprite.rotation = -PI / 2.0
		St.CEILING:
			_sprite.flip_v = true
			_sprite.flip_h = facing < 0.0
		_:
			_sprite.flip_h = facing < 0.0

	# Tinta: flash > Kawarimi armado (só o dono vê) > stamina acabando (pisca)
	_flash = maxf(_flash - delta, 0.0)
	var tint := Color.WHITE
	if _flash > 0.0:
		tint = TINT_FLASH
	elif _kawa_fx > 0.0 and local_human:
		tint = TINT_KAWARIMI
	elif (state == St.WALL or state == St.CEILING) and _stamina < STAMINA_WARN \
			and int(Time.get_ticks_msec() / 80) % 2 == 0:
		tint = TINT_WARN
	_sprite.modulate = tint

	# Kunai na mão durante o golpe
	_kunai.visible = pose == "attack"
	if _kunai.visible:
		_kunai.position = attack_dir * 7.0
		_kunai.rotation = attack_dir.angle()

	# Estrelas do stun orbitando a cabeça
	_star_t += delta
	for i in _stars.size():
		var s := _stars[i]
		s.visible = state == St.STUN
		if s.visible:
			var a := _star_t * 9.0 + PI * i
			s.position = Vector2(cos(a) * 5.0, -8.0 + sin(a) * 1.5)

	_visual.scale = _squash

	# Seta do jogador local no começo do round
	_marker_t = maxf(_marker_t - delta, 0.0)
	_marker.visible = local_human and _marker_t > 0.0
	if _marker.visible:
		_marker.position.y = -20.0 + sin(_marker_t * 10.0) * 1.5

	# Rastro do dash (afterimages), só se estiver visível
	if state == St.DASH and alpha > 0.01:
		_ghost_t -= delta
		if _ghost_t <= 0.0:
			_ghost_t = 0.03
			_spawn_afterimage()

	# Invisível: os rivais só veem a poeira dos passos (Q11)
	if invisible and pose.begins_with("run"):
		_dust_t -= delta
		if _dust_t <= 0.0:
			_dust_t = 0.12
			burst(_fx_parent(), global_position + _feet_offset(), C_DUST, 3, 12.0, 0.35, Vector2(0, -10))


## Efeitos vão para o nó "Effects" da arena, nunca para "Players" (que é o
## caminho do MultiplayerSpawner e só deve conter jogadores).
func _fx_parent() -> Node:
	var fx := get_tree().get_first_node_in_group("ninja_fx")
	return fx if fx else get_parent()


func _feet_offset() -> Vector2:
	match state:
		St.WALL:
			return Vector2(wall_side * 3.0, 0.0)
		St.CEILING:
			return Vector2(0.0, -4.0)
	return Vector2(0.0, 4.0)


func _spawn_afterimage() -> void:
	var g := Sprite2D.new()
	g.texture = _sprite.texture
	g.flip_h = _sprite.flip_h
	g.flip_v = _sprite.flip_v
	g.rotation = _sprite.rotation
	g.global_position = global_position
	g.modulate = Color(1.0, 1.0, 1.0, 0.5)
	g.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_fx_parent().add_child(g)
	var tw := g.create_tween()
	tw.tween_property(g, "modulate:a", 0.0, 0.15)
	tw.tween_callback(g.queue_free)


func _play_jump_fx() -> void:
	_squash_to(Vector2(0.9, 1.12), 0.14)
	SfxBus.play("jump")


func _play_land_fx() -> void:
	_squash_to(Vector2(1.18, 0.82), 0.12)
	if not invisible:
		burst(_fx_parent(), global_position + Vector2(0, 4), C_DUST, 6, 25.0, 0.3, Vector2(0, 40))


## Squash & stretch com mola (Invariant G3: tween, nunca escala por frame).
func _squash_to(s: Vector2, recover: float) -> void:
	_squash = s
	var tw := create_tween()
	tw.tween_property(self, "_squash", Vector2.ONE, recover) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


static func _marker_texture() -> ImageTexture:
	var rows := ["WWWWW", ".WWW.", "..W.."]
	var img := Image.create(5, 3, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	for y in rows.size():
		for x in 5:
			if rows[y][x] == "W":
				img.set_pixel(x, y, Color(0.98, 0.97, 0.92))
	return ImageTexture.create_from_image(img)


## Partículas de 1px (pixel art). Usado também pelo NinjaManager.
static func burst(parent: Node, pos: Vector2, color: Color, amount: int, speed: float,
		life := 0.3, grav := Vector2(0, 120)) -> void:
	if parent == null:
		return
	var p := CPUParticles2D.new()
	p.amount = amount
	p.lifetime = life
	p.one_shot = true
	p.explosiveness = 1.0
	p.direction = Vector2(0, -1)
	p.spread = 180.0
	p.gravity = grav
	p.initial_velocity_min = speed * 0.4
	p.initial_velocity_max = speed
	p.scale_amount_min = 1.0
	p.scale_amount_max = 1.0
	p.color = color
	p.position = pos
	parent.add_child(p)
	p.emitting = true
	p.finished.connect(p.queue_free)


## Pips sobre a cabeça: shurikens (em cima) e Kawarimis (embaixo), como as
## flechas sobre os arqueiros do TowerFall.
class Pips extends Node2D:
	var ninja: NinjaPlayer

	func _draw() -> void:
		if ninja == null:
			return
		# No teto a "cabeça" aponta para baixo: os pips vão para baixo também
		# (senão ficam desenhados por cima da plataforma).
		var s := -1.0 if ninja.state != St.CEILING else 1.0
		_row(ART.texture("pip_shuriken"), ninja.shurikens, 15.0 * s)
		_row(ART.texture("pip_kawarimi"), ninja.kawarimis, 10.0 * s)

	func _row(tex: Texture2D, n: int, y: float) -> void:
		if n <= 0:
			return
		var step := 4.0
		var x0 := -((n - 1) * step) / 2.0
		for i in n:
			draw_texture(tex, Vector2(x0 + i * step, y) - tex.get_size() / 2.0)
