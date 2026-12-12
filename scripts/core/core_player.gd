extends CharacterBody2D
class_name CorePlayer

## CorePlayer - Controlador comum do Núcleo Universal (docs/nucleo_universal.md §2).
##
## Autoridade: o MOVIMENTO é do dono do nó (cliente); o COMBATE é do host
## (CoreManager.resolve_hit). Mesmo padrão do Ninjas/PICO-8.
##
## Núcleo (todos):
##   - corrida, pulo simples (coyote + buffer + corte), wall jump universal;
##   - STAMINA em cargas inteiras (2), recupera 1 a cada 4 s, inclusive no ar;
##   - DASH: 8 direções, i-frames, gasta 1 carga; atravessa inimigos;
##   - SLIDE: baixo no fim do dash desliza de graça conservando o momento;
##   - PUNCH: segurar carrega (inclusive no ar e andando); leve empurra pouco,
##     cheio empurra mais e atordoa; nunca é Dano;
##   - GUARD: bloqueia Dano de frente; banco de guard esvazia cada vez mais
##     rápido; vazio = guard break de 1 s;
##   - MEDITAÇÃO: parado no chão, 3 s regeneram o escudo (o host decide);
##   - PISÃO: cair na cabeça de alguém pede um stun de 0,7 s.
## Itens (filhos CoreItem) mudam números (`stats`) e podem assumir o movimento.

const RULES := preload("res://scripts/core/core_rules.gd")
const ART := preload("res://scripts/core/core_art.gd")
const INPUT := preload("res://scripts/core/core_input.gd")

const PALETTE: Array[Color] = [
	Color(0.72, 0.56, 0.28),
	Color(0.40, 0.24, 0.12),
	Color(0.75, 0.30, 0.15),
	Color(0.60, 0.60, 0.60),
	Color(0.90, 0.55, 0.08),
	Color(0.50, 0.25, 0.78),
]

const TINT_FLASH := Color(4.0, 4.0, 4.0)
const TINT_WARN  := Color(1.9, 1.6, 0.5)

enum St { NORMAL, WALL, CEILING, DASH, SLIDE, STUN, DEAD }

# ── Identidade (derivada do nome do nó em _enter_tree) ─────────────────────
var player_index := 1
var is_bot := false
var archetype := "ninja"

# ── Sincronizado (MultiplayerSynchronizer, autoridade = dono) ───────────────
var facing := 1.0
var state: int = St.NORMAL
var wall_side := 0
var pose := "idle"
var aim := Vector2.RIGHT
var charge := 0.0           ## carga do Punch (0..1) — também é o aviso visual
var guarding := false
var guard_bank := 1.0
var guard_hold := 0.0
var meditating := false
var invisible := false
var item_state := 0         ## bits livres para itens (pose especial, etc.)

# ── Definido pelo host (broadcast em todos os peers) ─────────────────────────
var has_shield := true
var invuln_t := 0.0
var alive := true
var ctl := ""               ## Controle ativo ("stun", "freeze", "root")
var marked_t := 0.0         ## marcado (Olho/Eco): visível mesmo invisível

# ── Números ajustáveis por itens ─────────────────────────────────────────────
var stats := {}
var items: Array = []       ## CoreItem
var body_color := PALETTE[0]

## Teste: quando não for null, substitui o input (headless).
var test_input = null
## Bots congelados (testes).
var bot_frozen := false

# ── Estado interno (autoridade) ────────────────────────────────────────────
var stamina := 2
var _stamina_t := 0.0
var _coyote := 0.0
var _jump_buf := 0.0
var _jump_rising := false
var _air_jumps := 0
var _dash_t := 0.0
var _dash_gap := 0.0
var _dash_dir := Vector2.RIGHT
var _slide_window := 0.0
var _slide_t := 0.0
var _slide_dir := 1.0
var _climb_t := 0.0
var _punch_t := 0.0
var _punch_cd := 0.0
var _guard_regen_wait := 0.0
var _guard_broken := 0.0
var _ctl_t := 0.0
var _slow_t := 0.0
var _slow_mult := 1.0
var _freeze := 0.0
var _locked := 0.0
var _was_on_floor := true
var _run_anim := 0.0
var _last_inp := {}
var _attack_t := 0.0        ## pose de ataque forçada por item (kunai, combo...)

# ── Bot ────────────────────────────────────────────────────────────────────
var _bot_dt := 0.0
var _bot_wander := 1.0
var _bot_punch := 0.0
var _bot_guard := 0.0
var _bot_think := 0.0
var _bot_dir := 1.0

# ── Visual ─────────────────────────────────────────────────────────────────
var _visual: Node2D
var _sprite: Sprite2D
var _overlay: Overlay
var _squash := Vector2.ONE
var _flash := 0.0
var _ghost_t := 0.0
var _med_vis := 0.0
var _marker_t := 0.0


## Identidade e autoridade vêm do NOME do nó, em TODOS os peers (ver
## docs/composicao.md §6): "bot_<índice>" (autoridade = host) ou "<peer_id>".
func _enter_tree() -> void:
	var n := String(name)
	is_bot = n.begins_with("bot_")
	player_index = n.trim_prefix("bot_").to_int()
	set_multiplayer_authority(1 if is_bot else player_index)
	var gate := get_node_or_null("SpawnGate")
	if gate:
		gate.set_multiplayer_authority(1)


static func node_name(pid: int, bot: bool) -> String:
	return ("bot_%d" if bot else "%d") % pid


func _ready() -> void:
	add_to_group("player")
	add_to_group("core_player")
	INPUT.ensure()
	var data: Dictionary = NetworkManager.players.get(player_index, {})
	body_color = PALETTE[int(data.get("color_index", player_index - 1)) % PALETTE.size()]
	archetype = str(data.get("character", archetype))
	_build_items(data)
	_reset_stats()
	stamina = int(stats.stamina_max)
	_build_visual()


# ═══════════════════════════════════════════════════════════════════════════════
# ITENS E NÚMEROS
# ═══════════════════════════════════════════════════════════════════════════════

## Cria os itens do loadout (o CoreManager registra os scripts em ITEM_SCRIPTS).
func _build_items(data: Dictionary) -> void:
	var registry := get_tree().get_first_node_in_group("core_manager")
	var loadout: Array = data.get("loadout", [])
	if registry == null or not registry.has_method("item_script"):
		return
	for item_id in loadout:
		var scr: Script = registry.item_script(str(item_id))
		if scr == null:
			continue
		var it: Node = scr.new()
		it.name = "Item_" + str(item_id)
		it.setup(self)
		add_child(it)
		items.append(it)


func _reset_stats() -> void:
	stats = {
		"stamina_max": RULES.STAMINA_CHARGES,
		"stamina_regen": RULES.STAMINA_REGEN,
		"slide_mult": 1.0,
		"speed_mult": 1.0,
		"wall_jump_mult": 1.0,
		"air_jumps": 0,
		"can_climb": false,
		"push_mult": 1.0,
	}
	for it in items:
		it.apply_stats(stats)


func get_item(item_id: String) -> Node:
	for it in items:
		if it.id == item_id:
			return it
	return null


func has_item(item_id: String) -> bool:
	return get_item(item_id) != null


# ═══════════════════════════════════════════════════════════════════════════════
# LOOP
# ═══════════════════════════════════════════════════════════════════════════════

func _physics_process(delta: float) -> void:
	_tick_visual(delta)
	for it in items:
		it.tick_local(delta)
	if not is_multiplayer_authority() or state == St.DEAD:
		return

	_punch_cd = maxf(_punch_cd - delta, 0.0)
	_dash_gap = maxf(_dash_gap - delta, 0.0)
	_slide_window = maxf(_slide_window - delta, 0.0)
	_tick_stamina(delta)
	_tick_slow(delta)
	if ctl == "root":
		_ctl_t -= delta
		if _ctl_t <= 0.0:
			ctl = ""

	# Hit-stop por jogador (Invariant G1: nada de Engine.time_scale global)
	if _freeze > 0.0:
		_freeze -= delta
		return

	_bot_dt = delta
	var inp: Dictionary = _gather_input()
	if _locked > 0.0:
		_locked -= delta
		inp = INPUT.empty()
	_last_inp = inp

	if state != St.STUN:
		_tick_guard(delta, inp)
		_actions(delta, inp)
	else:
		guarding = false
		_release_punch(false)

	var handled := false
	if state != St.STUN and state != St.DASH:
		for it in items:
			if it.physics_override(delta, inp):
				handled = true
				break
	if not handled:
		match state:
			St.NORMAL:  _st_normal(delta, inp)
			St.WALL:    _st_wall(delta, inp)
			St.CEILING: _st_ceiling(delta, inp)
			St.DASH:    _st_dash(delta, inp)
			St.SLIDE:   _st_slide(delta, inp)
			St.STUN:    _st_stun(delta)

	var lvl := _level()
	if lvl:
		global_position = lvl.wrap_pos(global_position)
	_check_stomp()
	_update_meditating(inp)
	_update_pose(delta)


func _tick_stamina(delta: float) -> void:
	var mx := int(stats.stamina_max)
	if stamina >= mx:
		_stamina_t = 0.0
		return
	_stamina_t += delta
	if _stamina_t >= float(stats.stamina_regen):
		_stamina_t = 0.0
		stamina = mini(stamina + 1, mx)


func _tick_slow(delta: float) -> void:
	if _slow_t > 0.0:
		_slow_t -= delta
		if _slow_t <= 0.0:
			_slow_mult = 1.0


## Multiplicador de velocidade atual (itens, Guard, lentidão).
func speed_mult() -> float:
	var m: float = float(stats.speed_mult) * _slow_mult * _aura_slow()
	if guarding:
		m *= RULES.GUARD_MOVE_MULT
	return m


## Lentidão por aura de inimigos próximos (calculada localmente por cada dono).
func _aura_slow() -> float:
	var m := 1.0
	for p in get_tree().get_nodes_in_group("core_player"):
		if p == self or not p.alive:
			continue
		for it in p.items:
			if it.has_method("aura_slow_for"):
				m = minf(m, it.aura_slow_for(self))
	return m


# ═══════════════════════════════════════════════════════════════════════════════
# INPUT
# ═══════════════════════════════════════════════════════════════════════════════

func _gather_input() -> Dictionary:
	if test_input != null:
		var t: Dictionary = INPUT.empty()
		t.merge(test_input, true)
		return t
	if is_bot:
		return _bot_input()
	return INPUT.gather()


## Direção de mira: o direcional; sem direcional, para frente.
func aim_from(inp: Dictionary) -> Vector2:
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
		_coyote = RULES.COYOTE
		_air_jumps = int(stats.air_jumps)
	else:
		_coyote -= delta
	_jump_buf = RULES.JUMP_BUFFER if inp.jump else _jump_buf - delta

	var rooted := ctl == "root"
	var target_x: float = 0.0 if (meditating or rooted) else inp.x * RULES.RUN_SPEED * speed_mult()
	velocity.x = move_toward(velocity.x, target_x, (RULES.ACCEL if on_floor else RULES.AIR_ACCEL) * delta)
	if inp.x != 0.0 and not rooted:
		facing = signf(inp.x)
	velocity.y = minf(velocity.y + RULES.GRAVITY * delta, RULES.MAX_FALL)

	if _jump_buf > 0.0 and not rooted:
		if _coyote > 0.0:
			_jump(RULES.JUMP_VEL)
		else:
			var side := _wall_contact()
			if side != 0:
				_wall_jump(side)
			elif _air_jumps > 0:
				_air_jumps -= 1
				_jump(RULES.JUMP_VEL * 0.92)
				_air_jump_fx()
	if _jump_rising and velocity.y < 0.0 and not inp.jump_held:
		velocity.y *= RULES.JUMP_CUT
		_jump_rising = false
	if velocity.y >= 0.0:
		_jump_rising = false

	move_and_slide()

	if is_on_floor() and not _was_on_floor:
		_play_land_fx()
	_was_on_floor = is_on_floor()

	# Slide: baixo logo depois do dash, no chão
	if _slide_window > 0.0 and inp.y > 0.0 and is_on_floor():
		_start_slide()
		return

	# Escalada (só com item: Botas do Ninja)
	if not stats.can_climb or stamina <= 0:
		return
	var side2 := _wall_contact()
	if not is_on_floor():
		if side2 != 0 and inp.x == side2:
			_enter_wall(side2)
		elif (inp.jump_held or inp.y < 0.0) and _touching(Vector2.UP):
			_enter_ceiling()
	elif side2 != 0 and inp.x == side2 and inp.y < 0.0:
		_enter_wall(side2)


func _jump(vel: float) -> void:
	velocity.y = vel
	_jump_buf = 0.0
	_coyote = 0.0
	_jump_rising = true
	_play_jump_fx()


func _st_wall(delta: float, inp: Dictionary) -> void:
	_climb_t -= delta
	if _climb_t <= 0.0:
		_fall_off()
		return
	if inp.jump:
		_wall_jump(wall_side)
		return
	if inp.x == -wall_side:
		state = St.NORMAL
		velocity = Vector2(-wall_side * 40.0, 0.0)
		return
	velocity = Vector2(wall_side * 20.0, inp.y * 58.0)
	move_and_slide()
	if inp.y < 0.0 and _touching(Vector2.UP):
		facing = -wall_side
		_enter_ceiling(false)
		return
	if not _touching(Vector2(wall_side, 0)):
		state = St.NORMAL
		if inp.y < 0.0:
			velocity = Vector2(wall_side * 55.0, -150.0)
		return
	if inp.y > 0.0 and is_on_floor():
		state = St.NORMAL


func _st_ceiling(delta: float, inp: Dictionary) -> void:
	_climb_t -= delta
	if _climb_t <= 0.0:
		_fall_off()
		return
	if inp.y > 0.0 or inp.jump:
		state = St.NORMAL
		velocity = Vector2(velocity.x * 0.5, 20.0)
		return
	if inp.x != 0.0:
		facing = signf(inp.x)
	velocity = Vector2(inp.x * 64.0, -20.0)
	move_and_slide()
	var side := int(inp.x)
	if side != 0 and inp.y == 0.0 and _touching(Vector2(side, 0)):
		_enter_wall(side, false)
		return
	if not _touching(Vector2.UP):
		state = St.NORMAL


func _st_dash(delta: float, inp: Dictionary) -> void:
	velocity = _dash_dir * RULES.DASH_SPEED
	move_and_slide()
	_dash_t -= delta
	if inp.y > 0.0:
		_slide_window = RULES.SLIDE_WINDOW
	if _dash_t <= 0.0:
		state = St.NORMAL
		_slide_window = maxf(_slide_window, RULES.SLIDE_WINDOW)
		# No dash a velocidade é só horizontal: o chão é testado por contato.
		if _slide_window > 0.0 and inp.y > 0.0 and _touching(Vector2.DOWN):
			_start_slide()
			return
		velocity *= 0.35  # slow-out


func _start_slide() -> void:
	state = St.SLIDE
	_slide_window = 0.0
	_slide_t = RULES.SLIDE_TIME * float(stats.slide_mult)
	_slide_dir = signf(_dash_dir.x) if _dash_dir.x != 0.0 else facing
	velocity.x = _slide_dir * RULES.SLIDE_SPEED * sqrt(float(stats.slide_mult))
	_squash_to(Vector2(1.3, 0.7), 0.2)
	SfxBus.play("slide")


func _st_slide(delta: float, inp: Dictionary) -> void:
	_slide_t -= delta
	var total := RULES.SLIDE_TIME * float(stats.slide_mult)
	var spd := RULES.SLIDE_SPEED * sqrt(float(stats.slide_mult))
	var k := clampf(_slide_t / maxf(total, 0.01), 0.0, 1.0)
	velocity.x = _slide_dir * lerpf(RULES.RUN_SPEED, spd, k)
	velocity.y = minf(velocity.y + RULES.GRAVITY * delta, RULES.MAX_FALL)
	move_and_slide()
	if inp.jump and is_on_floor():
		state = St.NORMAL
		_jump(RULES.JUMP_VEL)  # pulo do slide conserva o momento
		return
	if _slide_t <= 0.0 or not is_on_floor() or is_on_wall():
		state = St.NORMAL


func _st_stun(delta: float) -> void:
	_ctl_t -= delta
	if ctl == "freeze":
		velocity = Vector2.ZERO
	else:
		velocity.x = move_toward(velocity.x, 0.0, 400.0 * delta)
		velocity.y = minf(velocity.y + RULES.GRAVITY * delta, RULES.MAX_FALL)
		move_and_slide()
	if _ctl_t <= 0.0:
		state = St.NORMAL
		ctl = ""


func _enter_wall(side: int, cost := true) -> void:
	if cost:
		stamina -= 1
		_climb_t = 1.0
	state = St.WALL
	wall_side = side
	facing = -side
	velocity = Vector2.ZERO
	_jump_rising = false
	_squash_to(Vector2(0.85, 1.12), 0.12)


func _enter_ceiling(cost := true) -> void:
	if cost:
		stamina -= 1
		_climb_t = 1.0
	state = St.CEILING
	velocity = Vector2.ZERO
	_jump_rising = false
	_squash_to(Vector2(1.12, 0.85), 0.12)


func _wall_jump(side: int) -> void:
	state = St.NORMAL
	var wj: Vector2 = RULES.WALL_JUMP
	velocity = Vector2(-side * wj.x, wj.y * float(stats.wall_jump_mult))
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

func _actions(delta: float, inp: Dictionary) -> void:
	# Atacar, lançar ou usar a defesa revela quem está invisível
	if invisible and (inp.attack or inp.utility or inp.defense or inp.punch_held):
		invisible = false
	if inp.dash:
		_try_dash(inp)
	# Punch carregável (segurar carrega; soltar golpeia)
	if not guarding:
		if inp.punch_held and _punch_cd <= 0.0:
			_punch_t += delta
			charge = clampf(_punch_t / RULES.PUNCH_CHARGE_FULL, 0.0, 1.0)
			aim = aim_from(inp)
		elif _punch_t > 0.0:
			_release_punch(true)
	elif _punch_t > 0.0:
		_release_punch(false)
	# Itens (o Guard trava ataques e itens)
	if not guarding and ctl != "root":
		for it in items:
			it.on_input(inp, delta)


func _try_dash(inp: Dictionary) -> void:
	if _dash_gap > 0.0 or state == St.DASH or ctl == "root" or guarding:
		return
	for it in items:
		if it.replaces_dash():
			it.dash(inp)
			return
	if not spend_stamina(1):
		SfxBus.play("empty")
		return
	start_dash(aim_from(inp))


## Dash do núcleo (também usado por itens que substituem o dash).
func start_dash(dir: Vector2) -> void:
	_dash_dir = dir.normalized() if dir != Vector2.ZERO else Vector2(facing, 0)
	if _dash_dir.x != 0.0:
		facing = signf(_dash_dir.x)
	state = St.DASH
	_dash_t = RULES.DASH_TIME
	_dash_gap = RULES.DASH_TIME + RULES.DASH_GAP
	_jump_rising = false
	meditating = false
	SfxBus.play("dash")
	var horiz := absf(_dash_dir.x) >= absf(_dash_dir.y)
	_squash_to(Vector2(1.3, 0.75) if horiz else Vector2(0.75, 1.3), 0.14)


func spend_stamina(n: int) -> bool:
	if stamina < n:
		return false
	stamina -= n
	return true


func gain_stamina(n: int) -> void:
	stamina = mini(stamina + n, int(stats.stamina_max))


func _release_punch(fire: bool) -> void:
	var c := charge
	_punch_t = 0.0
	charge = 0.0
	if not fire:
		return
	_punch_cd = RULES.PUNCH_CD
	if aim.x != 0.0:
		facing = signf(aim.x)
	SfxBus.play("punch" if c < 1.0 else "punch_strong")
	_squash_to(Vector2(1.2, 0.88), 0.12)
	mgr_call("request_punch", [player_index, aim, c])


# ── Guard ─────────────────────────────────────────────────────────────────────

func _tick_guard(delta: float, inp: Dictionary) -> void:
	if _guard_broken > 0.0:
		_guard_broken -= delta
		guarding = false
		guard_hold = 0.0
		if _guard_broken <= 0.0:
			guard_bank = 0.35  # volta com um pouco, para não quebrar de novo na hora
		return
	var want: bool = inp.guard_held and state != St.DASH and state != St.SLIDE
	if want:
		if not guarding:
			SfxBus.play("guard")
		guarding = true
		guard_hold += delta
		if inp.x != 0.0:
			facing = signf(inp.x)
		guard_bank -= RULES.GUARD_DRAIN * (1.0 + guard_hold) * delta
		_guard_regen_wait = RULES.GUARD_REGEN_DELAY
		if guard_bank <= 0.0:
			_break_guard()
	else:
		guarding = false
		guard_hold = 0.0
		if _guard_regen_wait > 0.0:
			_guard_regen_wait -= delta
		else:
			guard_bank = minf(guard_bank + RULES.GUARD_REGEN * delta, 1.0)


func _break_guard() -> void:
	guard_bank = 0.0
	guarding = false
	guard_hold = 0.0
	_guard_broken = RULES.GUARD_BREAK
	_flash = 0.1
	_squash_to(Vector2(1.2, 0.8), 0.2)
	SfxBus.play("guard_break")


## Redução de empurrão do Guard agora (o host lê `guard_hold` sincronizado).
func guard_reduce() -> float:
	var k := clampf(guard_hold / RULES.GUARD_DECAY_T, 0.0, 1.0)
	return lerpf(RULES.GUARD_REDUCE_MAX, RULES.GUARD_REDUCE_MIN, k)


## O golpe vem da frente? (`origin` = posição do atacante ou do projétil)
func is_front(origin: Vector2) -> bool:
	var dx := origin.x - global_position.x
	if absf(dx) < 0.5:
		return true
	return signf(dx) == signf(facing)


# ── Pisão ─────────────────────────────────────────────────────────────────────

func _check_stomp() -> void:
	if state != St.NORMAL or velocity.y <= 20.0:
		return
	for p in get_tree().get_nodes_in_group("core_player"):
		if p == self or not p.alive or p.state == St.DASH or p.invisible:
			continue
		var d: Vector2 = p.global_position - global_position
		if absf(d.x) < 7.0 and d.y > 5.0 and d.y < 10.0:
			velocity.y = RULES.STOMP_BOUNCE
			_jump_rising = false
			_squash_to(Vector2(1.25, 0.8), 0.14)
			SfxBus.play("stomp")
			mgr_call("request_stomp", [player_index, p.player_index])
			return


# ── Meditação (o dono diz "estou parado"; o host conta o tempo) ──────────────

func _update_meditating(inp: Dictionary) -> void:
	var still: bool = inp.x == 0.0 and inp.y == 0.0 and not inp.jump_held \
		and not inp.punch_held and not inp.guard_held \
		and not inp.attack_held and not inp.utility_held and not inp.defense_held
	meditating = state == St.NORMAL and is_on_floor() and still and not guarding \
		and velocity.length() < RULES.MEDITATE_SPEED and _locked <= 0.0


# ═══════════════════════════════════════════════════════════════════════════════
# CHAMADAS DO GERENTE (rodam em TODOS os peers; só a autoridade move o nó)
# ═══════════════════════════════════════════════════════════════════════════════

func apply_push(push: Vector2) -> void:
	_flash = maxf(_flash, 0.05)
	if is_multiplayer_authority():
		if state == St.WALL or state == St.CEILING or state == St.SLIDE:
			state = St.NORMAL
		if state != St.DASH:
			velocity = push
			_jump_rising = false


func apply_control(kind: String, duration: float) -> void:
	_flash = 0.08
	_squash_to(Vector2(1.25, 0.75), 0.18)
	ctl = kind
	if kind == "slow":
		_slow_mult = 0.8
		_slow_t = duration
		ctl = ""
		return
	if is_multiplayer_authority():
		meditating = false
		guarding = false
		invisible = false
		_release_punch(false)
		if kind == "root":
			_ctl_t = duration
			velocity.x = 0.0
			return
		state = St.STUN
		_ctl_t = duration
		velocity.x *= 0.3


func end_control() -> void:
	if ctl != "" and is_multiplayer_authority() and state == St.STUN:
		state = St.NORMAL
	ctl = ""
	_ctl_t = 0.0


func set_shield(v: bool, broke: bool) -> void:
	has_shield = v
	if broke:
		invuln_t = RULES.BREAK_INVULN
		_flash = 0.1
		_squash_to(Vector2(1.3, 0.75), 0.18)


func on_guard_block() -> void:
	if is_multiplayer_authority():
		guard_bank -= RULES.GUARD_BLOCK_COST
		if guard_bank <= 0.0:
			_break_guard()


func apply_kill() -> void:
	state = St.DEAD
	alive = false
	invisible = false
	guarding = false
	meditating = false
	visible = false


func apply_teleport(pos: Vector2) -> void:
	_flash = 0.12
	_squash_to(Vector2(0.7, 1.3), 0.16)
	if is_multiplayer_authority():
		global_position = pos
		velocity = Vector2.ZERO
		if state != St.STUN:
			state = St.NORMAL


func freeze(duration: float) -> void:
	_freeze = maxf(_freeze, duration)


## Recuperação: `t` s sem controle (golpe errado do combo, mergulho, gancho).
## Só tem efeito no dono do nó.
func recover(t: float) -> void:
	if is_multiplayer_authority():
		_locked = maxf(_locked, t)
		_flash = maxf(_flash, 0.06)


## Pose de ataque por `t` s (itens: kunai, martelo, combo...). Só no dono.
func show_attack(t: float) -> void:
	_attack_t = maxf(_attack_t, t)


func is_grounded() -> bool:
	return state == St.NORMAL and is_on_floor()


## Início de rodada: volta ao spawn, controles travados por `lock` segundos.
func round_reset(pos: Vector2, lock: float) -> void:
	visible = true
	alive = true
	has_shield = true
	invuln_t = 0.0
	ctl = ""
	marked_t = 0.0
	_locked = lock
	_marker_t = lock + 1.0
	for it in items:
		it.on_round_reset()
	if is_multiplayer_authority():
		global_position = pos
		velocity = Vector2.ZERO
		state = St.NORMAL
		wall_side = 0
		invisible = false
		guarding = false
		guard_bank = 1.0
		guard_hold = 0.0
		_guard_broken = 0.0
		stamina = int(stats.stamina_max)
		_stamina_t = 0.0
		_punch_t = 0.0
		_punch_cd = 0.0
		charge = 0.0
		_freeze = 0.0
		_slow_t = 0.0
		_slow_mult = 1.0


func is_dashing() -> bool:
	return state == St.DASH


func is_alive() -> bool:
	return alive and state != St.DEAD


func mgr_call(method: String, args: Array) -> void:
	var mgr := get_tree().get_first_node_in_group("core_manager")
	if mgr:
		mgr.to_host(method, args)


func _level() -> Node:
	return get_tree().get_first_node_in_group("core_level")


# ═══════════════════════════════════════════════════════════════════════════════
# BOT (IA genérica; os itens acrescentam o uso deles em `bot_input`)
# ═══════════════════════════════════════════════════════════════════════════════

func _bot_input() -> Dictionary:
	var inp: Dictionary = INPUT.empty()
	if bot_frozen:
		return inp
	var target := bot_target()
	var lvl := _level()

	# Sem escudo e ninguém perto: medita (fica parado)
	var mgr := get_tree().get_first_node_in_group("core_manager")
	var can_meditate: bool = mgr != null and not mgr.sudden_death
	var near: float = INF if target == null else global_position.distance_to(target.global_position)
	if not has_shield and can_meditate and near > 70.0 and is_on_floor():
		return inp

	# Foge da faixa de perigo
	if lvl and lvl.in_hazard(global_position + lvl.hazard_normal(global_position) * -18.0):
		var n: Vector2 = lvl.hazard_normal(global_position)
		inp.x = signf(n.x)
		if n.y < 0.0 or lvl.map_type == "h":
			inp.jump = is_on_floor() or _wall_contact() != 0
			inp.jump_held = true

	if target == null:
		_bot_wander -= _bot_dt
		if _bot_wander <= 0.0:
			_bot_wander = randf_range(0.6, 1.6)
			_bot_dir = -_bot_dir
		inp.x = _bot_dir
		if is_on_floor() and _touching(Vector2(_bot_dir, 0)):
			inp.jump = true
			inp.jump_held = true
		return inp

	var d: Vector2 = target.global_position - global_position
	if inp.x == 0.0:
		inp.x = signf(d.x) if absf(d.x) > 6.0 else 0.0
	if is_on_floor() and inp.x != 0.0 and _touching(Vector2(inp.x, 0)):
		inp.jump = true
		inp.jump_held = true
	elif d.y < -14.0 and (is_on_floor() or _wall_contact() != 0) and randf() < 0.08:
		inp.jump = true
		inp.jump_held = true

	# Punch: segura um pouco e solta perto do alvo
	if _bot_punch > 0.0:
		_bot_punch -= _bot_dt
		inp.punch_held = _bot_punch > 0.0
		inp.x = signf(d.x)
	elif near < 14.0 and _punch_cd <= 0.0 and randf() < 0.15:
		_bot_punch = randf_range(0.05, 0.65)
		inp.punch_held = true

	# Guard: rival perto carregando um golpe
	if _bot_guard > 0.0:
		_bot_guard -= _bot_dt
		inp.guard_held = true
		inp.x = signf(d.x)
	elif near < 18.0 and (target.charge > 0.3 or target.pose == "attack") and randf() < 0.25 \
			and guard_bank > 0.4:
		_bot_guard = randf_range(0.2, 0.5)

	if randf() < 0.008 and stamina > 0:
		inp.dash = true
		inp.x = signf(d.x)

	for it in items:
		it.bot_input(inp, target, near)
	return inp


func bot_target() -> Node:
	var best: Node = null
	var best_d := INF
	for p in get_tree().get_nodes_in_group("core_player"):
		if p == self or not p.is_alive() or p.invisible:
			continue
		var dd: float = p.global_position.distance_to(global_position)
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
		St.SLIDE:
			pose = "slide"
		_:
			if _attack_t > 0.0:
				_attack_t -= delta
				pose = "attack"
			elif guarding:
				pose = "guard"
			elif charge > 0.0:
				pose = "attack" if charge >= 1.0 else "idle"
			elif meditating:
				pose = "meditate"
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
	_sprite.texture = ART.texture(archetype, "idle", body_color)
	_visual.add_child(_sprite)
	_overlay = Overlay.new()
	_overlay.p = self
	add_child(_overlay)


func _tick_visual(delta: float) -> void:
	if state == St.DEAD or not alive:
		visible = false
		return
	visible = true
	invuln_t = maxf(invuln_t - delta, 0.0)
	_marker_t = maxf(_marker_t - delta, 0.0)

	var local_human := is_multiplayer_authority() and not is_bot
	marked_t = maxf(marked_t - delta, 0.0)
	var alpha := 1.0
	if invisible:
		alpha = 0.3 if local_human else (0.6 if marked_t > 0.0 else 0.0)
	_visual.modulate.a = alpha
	_overlay.visible = alpha > 0.01
	_overlay.queue_redraw()

	_sprite.texture = ART.texture(archetype, pose, body_color)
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

	# Tinta: flash > invulnerável (pisca) > guard quase quebrando (amarelo)
	_flash = maxf(_flash - delta, 0.0)
	var tint := Color.WHITE
	if _flash > 0.0:
		tint = TINT_FLASH
	elif invuln_t > 0.0 and int(Time.get_ticks_msec() / 50) % 2 == 0:
		tint = Color(1, 1, 1, 0.4)
	elif guarding and guard_bank < RULES.GUARD_WARN and int(Time.get_ticks_msec() / 80) % 2 == 0:
		tint = TINT_WARN
	elif ctl == "freeze":
		tint = Color(0.7, 0.9, 1.3)
	_sprite.modulate = tint
	_visual.scale = _squash

	# Meditação: anel verde que enche em 3 s (estimativa local; o host decide)
	_med_vis = _med_vis + delta if meditating and not has_shield else 0.0

	if state == St.DASH and alpha > 0.01:
		_ghost_t -= delta
		if _ghost_t <= 0.0:
			_ghost_t = 0.03
			_spawn_afterimage()


func meditate_progress() -> float:
	var mgr := get_tree().get_first_node_in_group("core_manager")
	var total: float = mgr.meditate_time_for(self) if mgr else RULES.MEDITATE_TIME
	return clampf(_med_vis / total, 0.0, 1.0)


func fx_parent() -> Node:
	var fx := get_tree().get_first_node_in_group("core_fx")
	return fx if fx else get_parent()


func _spawn_afterimage() -> void:
	var g := Sprite2D.new()
	g.texture = _sprite.texture
	g.flip_h = _sprite.flip_h
	g.global_position = global_position
	g.modulate = Color(1.0, 1.0, 1.0, 0.5)
	g.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	fx_parent().add_child(g)
	var tw := g.create_tween()
	tw.tween_property(g, "modulate:a", 0.0, 0.15)
	tw.tween_callback(g.queue_free)


func _play_jump_fx() -> void:
	_squash_to(Vector2(0.9, 1.12), 0.14)
	SfxBus.play("jump")


func _air_jump_fx() -> void:
	burst(fx_parent(), global_position + Vector2(0, 4), Color(0.95, 0.95, 0.95, 0.8), 6, 30.0, 0.25, Vector2.ZERO)


func _play_land_fx() -> void:
	_squash_to(Vector2(1.18, 0.82), 0.12)
	if not invisible:
		burst(fx_parent(), global_position + Vector2(0, 4), RULES.C_DUST, 6, 25.0, 0.3, Vector2(0, 40))


## Squash & stretch com mola (tween, nunca escala por frame).
func _squash_to(s: Vector2, recover: float) -> void:
	_squash = s
	var tw := create_tween()
	tw.tween_property(self, "_squash", Vector2.ONE, recover) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func squash(s: Vector2, recover := 0.14) -> void:
	_squash_to(s, recover)


func flash(t := 0.08) -> void:
	_flash = maxf(_flash, t)


## Partículas de 1px (pixel art).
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


## Sobre o jogador: bolha do escudo, arco do Guard, cargas de stamina, banco de
## guard, anel da meditação, carga do Punch e pips dos itens.
class Overlay extends Node2D:
	var p: CorePlayer

	func _draw() -> void:
		if p == null:
			return
		var t := Time.get_ticks_msec() / 1000.0
		# Escudo-bolha (azul = defesa). Sem escudo: contorno vermelho pulsando.
		if p.has_shield:
			var c := RULES.C_DEFENSE
			c.a = 0.55
			draw_arc(Vector2(0, -0.5), 7.0, 0.0, TAU, 20, c, 1.0)
		else:
			var r := RULES.C_DANGER
			r.a = 0.35 + 0.35 * absf(sin(t * 5.0))
			draw_arc(Vector2(0, -0.5), 7.0, 0.0, TAU, 20, r, 1.0)
		# Guard: arco cheio na frente
		if p.guarding:
			var g := RULES.C_DEFENSE if p.guard_bank >= RULES.GUARD_WARN else RULES.C_WARN
			var a0 := -PI / 2.6 if p.facing > 0.0 else PI - PI / 2.6
			draw_arc(Vector2(0, -0.5), 8.0, a0, a0 + PI / 1.3, 8, g, 2.0)
		# Carga do Punch (laranja = poder)
		if p.charge > 0.0:
			var pc := RULES.C_POWER
			pc.a = 0.4 + 0.6 * p.charge
			draw_circle(Vector2(p.aim.x * 6.0, p.aim.y * 6.0 - 0.5), 1.0 + p.charge * 1.5, pc)
		# Meditação (verde = cura): anel que enche
		if p.meditating and not p.has_shield:
			var k := p.meditate_progress()
			draw_arc(Vector2(0, -0.5), 9.0, -PI / 2.0, -PI / 2.0 + TAU * k, 24, RULES.C_SUCCESS, 1.0)
		# Cargas de stamina (cinza) e banco de guard (barra) embaixo dos pés
		# (a stamina não é sincronizada: só o próprio jogador vê as suas cargas)
		if p.is_multiplayer_authority() and not p.is_bot:
			var n := int(p.stats.get("stamina_max", 2))
			var x0 := -((n - 1) * 3.0) / 2.0
			for i in n:
				var col := Color(0.9, 0.9, 0.9) if i < p.stamina else Color(0.3, 0.3, 0.3)
				draw_rect(Rect2(x0 + i * 3.0 - 1.0, 7.0, 2, 1), col)
		if p.guard_bank < 1.0:
			var gc := RULES.C_DEFENSE if p.guard_bank >= RULES.GUARD_WARN else RULES.C_WARN
			draw_rect(Rect2(-4, 9, 8, 1), Color(0.15, 0.15, 0.2))
			draw_rect(Rect2(-4, 9, 8.0 * clampf(p.guard_bank, 0.0, 1.0), 1), gc)
		# Desenho dos itens (carga, aviso, janela)
		for it in p.items:
			it.draw_overlay(self)
		# Marcado (Olho/Eco): mira ciano piscando
		if p.marked_t > 0.0 and int(t * 8.0) % 2 == 0:
			var m := RULES.C_INFO
			for sx: float in [-1.0, 1.0]:
				for sy: float in [-1.0, 1.0]:
					var c0 := Vector2(sx * 9.0, sy * 9.0 - 0.5)
					draw_line(c0, c0 - Vector2(sx * 3.0, 0), m, 1.0)
					draw_line(c0, c0 - Vector2(0, sy * 3.0), m, 1.0)
		# Pips dos itens (cargas por rodada etc.) em cima da cabeça
		var y := -11.0
		for it in p.items:
			for row: Array in it.overhead():
				var cnt: int = row[0]
				var col2: Color = row[2]
				var xx := -((cnt - 1) * 3.0) / 2.0
				for i in cnt:
					draw_rect(Rect2(xx + i * 3.0 - 1.0, y, 2, 2), col2)
				y -= 3.0
		# Seta do jogador local no começo da rodada
		if p._marker_t > 0.0 and p.is_multiplayer_authority() and not p.is_bot:
			var yy := -18.0 + sin(p._marker_t * 10.0) * 1.5
			draw_colored_polygon(PackedVector2Array([Vector2(-2.5, yy), Vector2(2.5, yy), Vector2(0, yy + 3)]), Color(0.98, 0.97, 0.92))
