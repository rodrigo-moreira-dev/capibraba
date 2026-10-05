extends RefCounted
class_name HexSim

## HexSim - as REGRAS do 「六 · Hexpunch」, puras e determinísticas.
##
## Roda só no host (o HexManager chama `step(DT)` a 60 Hz); os clientes guardam
## uma cópia espelho preenchida pelos snapshots (`apply_snapshot`). Sem nós, sem
## cena, sem rede: os testes (tools/test/hex_mechanics.gd) e o GIF de bots
## (tools/art/gen_hex_sheet.gd) rodam este mesmo código.
##
## Determinismo: tick fixo, ordens de iteração fixas (por pid / id) e nenhum
## `randf()` — quando a regra precisa de "sorte" (desvio de ±60°), ela vem de
## `hash(tick, pid, hex)`.
##
## MODOS: "pvp" (Hexpunch) e "wuxing" (五行 Wǔxíng Hexpunch, co-op contra ondas
## de hellballs elementais). Toda regra do wǔxíng fica atrás de `mode == "wuxing"`;
## o PvP não muda (docs/wuxing_hexpunch.md).
##
## Eventos (para efeitos e som) se ACUMULAM em `events` — inclusive os das
## entradas entre um tick e outro — até alguém consumir com `take_events()`.

## Aliases por preload (o cache global de class_name falha em headless no
## executável Steam — ver tests/netcode/validate_scripts.gd).
const Grid := preload("res://scripts/hex/hex_grid.gd")
const Ball := preload("res://scripts/hex/hex_ball.gd")
const Wx := preload("res://scripts/hex/hex_wuxing.gd")
const Wave := preload("res://scripts/hex/hex_wave.gd")

const DT := 1.0 / 60.0
const RADIUS := 5                     ## ilha hexagonal: 91 hexágonos

# ── Movimento ───────────────────────────────────────────────────────────────
const STEP_INTERVAL := 0.16           ## 1 hex a cada 0,16 s segurando a direção
const STEP_INTERVAL_CHARGING := 0.32  ## carregando a bola: o passo dobra
const STEP_ANTICIPATION := 0.05       ## antecipação antes do deslocamento
const BLOCK_LOCK := 0.10              ## passo bloqueado: trava de 0,10 s
const DASH_CD := 0.45
const DASH_IMMUNE := 0.14             ## imune a empurrão durante o dash

# ── Hellpunch ───────────────────────────────────────────────────────────────
const PUNCH_PARRY := 0.10
const PUNCH_ACTIVE := 0.14
const PUNCH_RECOVERY := 0.16
const PUNCH_CD := 0.40                ## = parry + ativo + recuperação
const REFLECT_MULT := 1.6
const REFLECT_GRACE := 0.15           ## bola rebatida não fere quem rebateu
const PUSH_CAP := 4

# ── Vida / abismo ───────────────────────────────────────────────────────────
const LIVES := 3
const RESPAWN_DELAY := 1.0
const INVULN := 1.0

# ── Hit-stop LOCAL (Invariant G1: por peão, nunca Engine.time_scale) ────────
const HITSTOP_PUNCH := 0.04
const HITSTOP_PARRY := 0.06
const HITSTOP_PERFECT := 0.08
const HITSTOP_EXPLOSION := 0.06

# ── Wǔxíng (co-op) ──────────────────────────────────────────────────────────
const TEAM_LIVES := 5                 ## vidas compartilhadas do time por round
const PUSH_CAP_WX := 5                ## teto do empurrão no wǔxíng
const REFLECT_MULT_KE := 2.0          ## parry de bola que você domina (克)
const CHARGE_ACCEL := 0.7             ## aliado gerador adjacente: tiers ×0,7
const DOM_STUN := 0.20                ## acertado pelo elemento que te domina
const RESONANCE := 3.0                ## ressonância 生: +1 hex por 3 s

enum Cell { FLOOR, CRACKED, HOLE }


class Pawn:
	var pid := 0
	var is_bot := false
	var sym := 0                 ## símbolo do peão (0..5) — a identidade (C3)
	var color_index := 0
	var hex := Vector2i.ZERO
	var facing := 0
	var last_move_dir := 0
	var lives := 3
	var in_play := true          ## false = caindo (até respawnar) ou eliminado
	var eliminated := false
	var respawn_at := -1.0
	var invuln_until := 0.0
	var held_dir := -1
	var step_dir := -1           ## passo agendado (antecipação)
	var step_at := 0.0
	var next_step_at := 0.0
	var dash_cd_until := 0.0
	var dash_until := 0.0
	var dash_dir := -1
	var punch_start := -1.0
	var punch_cd_until := 0.0
	var punch_tier := 1          ## momento: tier da bola rebatida neste soco
	var punch_hits := {}         ## pid atingidos por este soco
	var punch_clashed := false
	var freeze_until := 0.0
	var ball_id := 0             ## bola sendo carregada (0 = nenhuma)
	var last_attacker := -1
	var element := -1            ## wǔxíng: 0 木 · 1 火 · 2 土 · 3 金 · 4 水 (-1 = PvP)
	var ball_bonus := 0          ## wǔxíng: tiers extras da próxima bola (生 / clash)

	func punch_phase(now: float) -> int:
		## 0 nenhum · 1 parry · 2 ativo · 3 recuperação
		if punch_start < 0.0:
			return 0
		var t := now - punch_start
		if t < PUNCH_PARRY:
			return 1
		if t < PUNCH_PARRY + PUNCH_ACTIVE:
			return 2
		if t < PUNCH_CD:
			return 3
		return 0

	func dashing(now: float) -> bool:
		return now < dash_until

	func to_array() -> Array:
		return [pid, 1 if is_bot else 0, sym, color_index, hex.x, hex.y, facing, lives,
			1 if in_play else 0, 1 if eliminated else 0, snappedf(invuln_until, 0.001),
			snappedf(punch_start, 0.001), snappedf(dash_until, 0.001),
			snappedf(dash_cd_until, 0.001), ball_id, snappedf(freeze_until, 0.001),
			last_move_dir, element, ball_bonus]

	static func from_array(a: Array) -> Pawn:
		var p := Pawn.new()
		p.pid = a[0]
		p.is_bot = a[1] == 1
		p.sym = a[2]
		p.color_index = a[3]
		p.hex = Vector2i(a[4], a[5])
		p.facing = a[6]
		p.lives = a[7]
		p.in_play = a[8] == 1
		p.eliminated = a[9] == 1
		p.invuln_until = a[10]
		p.punch_start = a[11]
		p.dash_until = a[12]
		p.dash_cd_until = a[13]
		p.ball_id = a[14]
		p.freeze_until = a[15]
		p.last_move_dir = a[16]
		if a.size() > 18:
			p.element = a[17]
			p.ball_bonus = a[18]
		return p


var now := 0.0
var tick := 0
var cells := {}                  ## Vector2i -> Cell (só células da ilha)
var pawns := {}                  ## pid -> Pawn
var balls := {}                  ## id -> Ball
var events: Array = []
var round_no := 0
var round_over := false
var round_winner := -1
var wins := {}                   ## pid -> rounds vencidos
var kills := {}                  ## pid -> eliminações creditadas
var deaths := {}                 ## pid -> vidas perdidas
var _next_ball := 1

# ── Wǔxíng (co-op) ──────────────────────────────────────────────────────────
var mode := "pvp"
## Fogo amigo: no co-op o soco/explosão de aliado EMPURRA mas não fere. Ligado,
## valem as regras de soco contra peão (dominante dano 2, etc.) — usado nos testes.
var friendly_fire := true
var team_lives := TEAM_LIVES
var wave_index := 0                   ## ondas já invocadas neste round
var round_started_at := 0.0
var resonance_until := 0.0
var _resonance_prev := false
var element_kills := {}               ## elemento -> quedas creditadas à ilha
var team_wins := 0
var island_wins := 0
var _wave_warned := -1


# ═══════════════════════════════════════════════════════════════════════════════
# CONFIGURAÇÃO
# ═══════════════════════════════════════════════════════════════════════════════

func add_pawn(pid: int, is_bot: bool, sym: int, color_index: int) -> Pawn:
	var p := Pawn.new()
	p.pid = pid
	p.is_bot = is_bot
	p.sym = sym
	p.color_index = color_index
	pawns[pid] = p
	wins[pid] = wins.get(pid, 0)
	kills[pid] = kills.get(pid, 0)
	deaths[pid] = deaths.get(pid, 0)
	return p


func remove_pawn(pid: int) -> void:
	if pawns.has(pid):
		var p: Pawn = pawns[pid]
		_drop_ball_of(p)
		pawns.erase(pid)
		_check_round()


## Pontos de partida: 6 posições do anel 3, nas 6 direções (simétricas).
static func spawn_hex(slot: int) -> Vector2i:
	return Grid.DIRS[[3, 0, 1, 4, 2, 5][slot % 6]] * 3


## Liga o modo co-op (五行). Chamar antes de `start_round()`.
func set_wuxing() -> void:
	mode = "wuxing"
	friendly_fire = false


func is_wuxing() -> bool:
	return mode == "wuxing"


## Novo round: tabuleiro inteiro, todos com 3 vidas nos pontos de partida.
func start_round() -> void:
	round_no += 1
	team_lives = TEAM_LIVES
	wave_index = 0
	round_started_at = now
	resonance_until = 0.0
	_resonance_prev = false
	_wave_warned = -1
	round_over = false
	round_winner = -1
	cells.clear()
	for c in Grid.flower(RADIUS):
		cells[c] = Cell.FLOOR
	balls.clear()
	var ids := _sorted_pids()
	for i in ids.size():
		var p: Pawn = pawns[ids[i]]
		p.hex = spawn_hex(i)
		p.facing = Grid.dir_to(p.hex, Vector2i.ZERO)
		p.last_move_dir = p.facing
		p.lives = LIVES
		p.in_play = true
		p.eliminated = false
		p.respawn_at = -1.0
		p.invuln_until = now + INVULN
		p.held_dir = -1
		p.step_dir = -1
		p.next_step_at = now
		p.dash_cd_until = now
		p.dash_until = 0.0
		p.punch_start = -1.0
		p.punch_cd_until = now
		p.freeze_until = 0.0
		p.ball_id = 0
		p.last_attacker = -1
	_event({"t": "round_start", "round": round_no})


# ═══════════════════════════════════════════════════════════════════════════════
# ENTRADAS (o manager chama a partir das RPCs validadas ou dos bots)
# ═══════════════════════════════════════════════════════════════════════════════

func set_held(pid: int, dir: int) -> void:
	var p: Pawn = pawns.get(pid)
	if p:
		p.held_dir = dir if dir >= 0 and dir < 6 else -1


func set_facing(pid: int, dir: int) -> void:
	var p: Pawn = pawns.get(pid)
	if p and dir >= 0 and dir < 6 and p.in_play:
		p.facing = dir


func press(pid: int, action: String) -> void:
	var p: Pawn = pawns.get(pid)
	if p == null or not p.in_play or round_over:
		return
	match action:
		"punch": _punch(p)
		"dash": _dash(p)
		"ball": _ball_press(p)


func release(pid: int, action: String) -> void:
	var p: Pawn = pawns.get(pid)
	if p == null or action != "ball":
		return
	_ball_release(p)


# ═══════════════════════════════════════════════════════════════════════════════
# TICK
# ═══════════════════════════════════════════════════════════════════════════════

func step(dt: float = DT) -> void:
	now += dt
	tick += 1
	for pid in _sorted_pids():
		var p: Pawn = pawns[pid]
		_update_respawn(p)
		_update_steps(p)
	for pid in _sorted_pids():
		_update_punch(pawns[pid])
	if is_wuxing():
		_update_waves()
		_update_resonance()
	for bid in _sorted_ball_ids():
		_update_ball(balls[bid], dt)
	for bid in _sorted_ball_ids():
		if not (balls[bid] as Ball).is_alive():
			balls.erase(bid)
	_check_round()


# ── Passo ─────────────────────────────────────────────────────────────────────

func _update_steps(p: Pawn) -> void:
	if not p.in_play or now < p.freeze_until:
		return
	# Passo agendado: executa depois da antecipação
	if p.step_dir >= 0:
		if now >= p.step_at:
			var d := p.step_dir
			p.step_dir = -1
			var to := Grid.neighbor(p.hex, d)
			if can_enter(to, p.pid):
				var from := p.hex
				p.hex = to
				p.last_move_dir = d
				_event({"t": "step", "pid": p.pid, "from": from, "to": to})
			else:
				p.next_step_at = now + BLOCK_LOCK
				_event({"t": "blocked", "pid": p.pid, "dir": d})
		return
	if p.held_dir < 0 or now < p.next_step_at or p.punch_phase(now) == 1 or p.punch_phase(now) == 2:
		return
	# Andar vira o peão (a mira por mouse/analógico, quando houver, chega
	# depois por set_facing e prevalece).
	p.facing = p.held_dir
	p.step_dir = p.held_dir
	p.step_at = now + STEP_ANTICIPATION
	var interval := STEP_INTERVAL_CHARGING if p.ball_id != 0 else STEP_INTERVAL
	p.next_step_at = now + interval
	_event({"t": "step_wind", "pid": p.pid, "dir": p.held_dir})


## Célula de chão, livre de peão e de bola sólida/viajante.
func can_enter(c: Vector2i, mover_pid: int = 0) -> bool:
	if not is_floor(c):
		return false
	if pawn_at(c, mover_pid) != null:
		return false
	for bid in balls:
		var b: Ball = balls[bid]
		if b.is_alive() and b.hex == c:
			# A própria bola no próprio hexágono não prende o dono (ele sai dela)
			if not (b.owner == mover_pid and b.state == Ball.State.CHARGING and pawns.has(mover_pid) and (pawns[mover_pid] as Pawn).hex == c):
				return false
	return true


func is_floor(c: Vector2i) -> bool:
	return cells.has(c) and cells[c] != Cell.HOLE


func pawn_at(c: Vector2i, except_pid: int = 0) -> Pawn:
	for pid in _sorted_pids():
		var p: Pawn = pawns[pid]
		if p.pid != except_pid and p.in_play and p.hex == c:
			return p
	return null


func ball_at(c: Vector2i, except_id: int = 0) -> Ball:
	for bid in _sorted_ball_ids():
		var b: Ball = balls[bid]
		if b.id != except_id and b.is_alive() and b.hex == c:
			return b
	return null


# ── Dash ──────────────────────────────────────────────────────────────────────

func _dash(p: Pawn) -> void:
	if now < p.dash_cd_until or now < p.freeze_until:
		return
	var d := p.held_dir if p.held_dir >= 0 else p.facing
	var to := Grid.neighbor(p.hex, d)
	if not can_enter(to, p.pid):
		_event({"t": "blocked", "pid": p.pid, "dir": d})
		return
	var from := p.hex
	p.hex = to
	p.last_move_dir = d
	p.dash_dir = d
	p.dash_until = now + DASH_IMMUNE
	p.dash_cd_until = now + DASH_CD
	p.step_dir = -1
	# Cancela o wind-up (janela de parry) do soco; NÃO cancela a carga da bola.
	if p.punch_phase(now) == 1:
		p.punch_start = -1.0
	_event({"t": "dash", "pid": p.pid, "from": from, "to": to, "dir": d})


# ── Hellpunch ─────────────────────────────────────────────────────────────────

## Cunha de 3 hexágonos à frente: o da frente + os 2 frontais adjacentes.
static func wedge(hex: Vector2i, facing: int) -> Array[Vector2i]:
	return [Grid.neighbor(hex, facing), Grid.neighbor(hex, facing - 1),
		Grid.neighbor(hex, facing + 1)]


func _punch(p: Pawn) -> void:
	if now < p.punch_cd_until or now < p.freeze_until:
		return
	p.punch_start = now
	p.punch_cd_until = now + PUNCH_CD
	p.punch_tier = 1
	p.punch_hits = {}
	p.punch_clashed = false
	p.step_dir = -1
	_event({"t": "punch", "pid": p.pid, "facing": p.facing})


func _update_punch(p: Pawn) -> void:
	if not p.in_play:
		return
	var phase := p.punch_phase(now)
	if phase == 0:
		if p.punch_start >= 0.0 and now - p.punch_start >= PUNCH_CD:
			p.punch_start = -1.0
		return
	var w := wedge(p.hex, p.facing)
	# Bolas na cunha
	for bid in _sorted_ball_ids():
		var b: Ball = balls[bid]
		if not b.is_alive() or not w.has(b.hex) or b.touched_by.has(p.pid):
			continue
		if phase == 1:
			_reflect(p, b)
		elif phase == 2:
			_deflect(p, b)
	# 克 quebra rachado: soco ativo numa célula rachada (vazia) cujo elemento
	# você domina vira buraco — armadilha para a bola de onda.
	if phase == 2 and is_wuxing():
		for c in w:
			if cells.get(c, -1) == Cell.CRACKED and pawn_at(c) == null and ball_at(c) == null \
					and Wx.dominates(p.element, Wx.cell_hint(c)):
				cells[c] = Cell.HOLE
				_event({"t": "ke_break", "pid": p.pid, "hex": c})
	# Peões na cunha (só na janela ativa)
	if phase != 2 or p.punch_clashed:
		return
	for c in w:
		var t := pawn_at(c, p.pid)
		if t == null or p.punch_hits.has(t.pid):
			continue
		p.punch_hits[t.pid] = true
		# CLASH: o alvo está na janela de parry e me tem na cunha dele
		if t.punch_phase(now) == 1 and wedge(t.hex, t.facing).has(p.hex):
			if is_wuxing() and (Wx.generates(p.element, t.element) or Wx.generates(t.element, p.element)):
				_ally_clash(p, t)
			else:
				_clash(p, t)
			return
		if now < t.invuln_until:
			continue
		var push_dir := Grid.dir_to(p.hex, t.hex)
		var counter := t.dashing(now) and t.dash_dir == Grid.opposite(push_dir)
		var dominant := is_wuxing() and Wx.dominates(p.element, t.element)
		var hexes := push_hexes(p.punch_tier, counter)
		if is_wuxing():
			hexes = push_hexes_wx(p.punch_tier, counter, dominant, resonance_active())
		_event({"t": "punch_hit", "pid": p.pid, "target": t.pid, "dir": push_dir,
			"hexes": hexes, "counter": counter, "hex": t.hex, "dominant": dominant})
		p.freeze_until = now + HITSTOP_PUNCH
		t.freeze_until = now + HITSTOP_PUNCH
		if friendly_fire:
			_damage(t, p.pid, 2 if dominant else 1)
			if dominant:
				_dominated_hit(t)
				if cells.get(t.hex, -1) == Cell.FLOOR:
					cells[t.hex] = Cell.CRACKED
		if t.in_play and (counter or not t.dashing(now)):
			_push(t, push_dir, hexes, p.pid)


## Momento: 1 + (tier da bola rebatida − 1) + 1 se counter; teto 4.
static func push_hexes(tier: int, counter: bool) -> int:
	return mini(1 + (maxi(tier, 1) - 1) + (1 if counter else 0), PUSH_CAP)


## Momento no wǔxíng: + 1 se dominante (克) + 1 se ressonância (生); teto 5.
static func push_hexes_wx(tier: int, counter: bool, dominant: bool, resonance: bool) -> int:
	return mini(1 + (maxi(tier, 1) - 1) + (1 if counter else 0) + (1 if dominant else 0)
		+ (1 if resonance else 0), PUSH_CAP_WX)


func resonance_active() -> bool:
	return is_wuxing() and now < resonance_until


## PARRY: devolve a bola na direção de origem, ×1,6, dono = quem aparou.
func _reflect(p: Pawn, b: Ball) -> void:
	b.touched_by[p.pid] = true
	var from_owner := b.owner
	var mult := REFLECT_MULT
	var ke := is_wuxing() and Wx.dominates(p.element, b.element)
	if ke:
		mult = REFLECT_MULT_KE
		b.dominated = true
	if is_wuxing() and Wx.generates(b.element, p.element):
		# 生: aparar a bola do elemento que te gera cura o time e eleva a próxima bola
		var healed := team_lives < TEAM_LIVES
		team_lives = mini(team_lives + 1, TEAM_LIVES)
		p.ball_bonus = maxi(p.ball_bonus, 1)
		_event({"t": "sheng_heal", "pid": p.pid, "healed": healed, "team_lives": team_lives})
	if b.state == Ball.State.TRAVEL:
		b.dir = Grid.opposite(b.dir)
		b.speed *= mult
	else:
		# Bola ancorada/carregando aparada: é rebatida para onde o punho aponta
		var holder: Pawn = pawns.get(b.owner)
		if holder and holder.ball_id == b.id:
			holder.ball_id = 0
		b.dir = p.facing
		b.speed = Ball.SPEED[b.tier] * mult
		b.state = Ball.State.TRAVEL
	b.progress = 0.0
	b.owner = p.pid
	b.reflected = true
	b.fuse_end = now + Ball.REFLECT_FUSE
	b.grace_pid = p.pid
	b.grace_until = now + REFLECT_GRACE
	p.punch_tier = maxi(p.punch_tier, b.tier)
	p.freeze_until = now + HITSTOP_PARRY
	_event({"t": "parry", "pid": p.pid, "ball": b.id, "dir": b.dir, "speed": snappedf(b.speed, 0.01),
		"from_owner": from_owner, "hex": b.hex, "tier": b.tier, "ke": ke})


## Fora da janela de parry: a bola é só DESVIADA ±60° (determinístico), ×1,0.
func _deflect(p: Pawn, b: Ball) -> void:
	b.touched_by[p.pid] = true
	if b.state != Ball.State.TRAVEL:
		# Ancorada no ativo: sai na direção do punho, sem bônus de velocidade
		var holder: Pawn = pawns.get(b.owner)
		if holder and holder.ball_id == b.id:
			holder.ball_id = 0
		b.state = Ball.State.TRAVEL
		b.dir = p.facing
		b.speed = Ball.SPEED[b.tier]
		b.fuse_end = now + Ball.FUSE
	else:
		var sign := 1 if _det_hash(tick, p.pid, b.hex) % 2 == 0 else -1
		b.dir = posmod(b.dir + sign, 6)
	b.progress = 0.0
	b.grace_pid = p.pid
	b.grace_until = now + REFLECT_GRACE
	_event({"t": "deflect", "pid": p.pid, "ball": b.id, "dir": b.dir, "hex": b.hex})


## Soco contra parry de outro soco: os dois recuam 1 hex, sem dano.
## O recuo do clash não derruba ninguém no abismo (para na borda).
func _clash(a: Pawn, b: Pawn) -> void:
	a.punch_clashed = true
	b.punch_clashed = true
	b.punch_hits[a.pid] = true
	var dir_ab := Grid.dir_to(a.hex, b.hex)
	_push(a, Grid.opposite(dir_ab), 1, b.pid, false)
	_push(b, dir_ab, 1, a.pid, false)
	a.freeze_until = now + HITSTOP_PARRY
	b.freeze_until = now + HITSTOP_PARRY
	_event({"t": "clash", "a": a.pid, "b": b.pid, "hex": a.hex})


## Clash aliado em 生 (wǔxíng): ninguém recua; os dois ganham +1 tier na
## próxima bola (máx. +1 por clash).
func _ally_clash(a: Pawn, b: Pawn) -> void:
	a.punch_clashed = true
	b.punch_clashed = true
	b.punch_hits[a.pid] = true
	a.ball_bonus = maxi(a.ball_bonus, 1)
	b.ball_bonus = maxi(b.ball_bonus, 1)
	_event({"t": "ally_clash", "a": a.pid, "b": b.pid, "hex": a.hex})


# ── Hellball ──────────────────────────────────────────────────────────────────

func _ball_press(p: Pawn) -> void:
	if p.ball_id != 0:
		return
	var front := Grid.neighbor(p.hex, p.facing)
	var at := front
	if not is_floor(front) or pawn_at(front) != null or ball_at(front) != null:
		at = p.hex
		if ball_at(at) != null:
			return
	var b := Ball.new()
	b.id = _next_ball
	_next_ball += 1
	b.owner = p.pid
	b.hex = at
	b.tier = 1
	b.state = Ball.State.CHARGING
	b.hold_start = now
	b.element = p.element
	# Wǔxíng: bônus de tier (生 / clash aliado) — a bola nasce tiers acima
	if p.ball_bonus > 0:
		var bonus := mini(p.ball_bonus, 2)
		b.hold_start = now - Ball.TIER_TIMES[bonus]
		b.tier = bonus + 1
		p.ball_bonus = 0
	balls[b.id] = b
	p.ball_id = b.id
	_event({"t": "conjure", "pid": p.pid, "ball": b.id, "hex": at})


func _ball_release(p: Pawn) -> void:
	if p.ball_id == 0 or not balls.has(p.ball_id):
		p.ball_id = 0
		return
	var b: Ball = balls[p.ball_id]
	p.ball_id = 0
	if b.state != Ball.State.CHARGING:
		return
	var hold := now - b.hold_start
	b.tier = Ball.tier_for_hold(hold)
	if not p.in_play or Grid.dist(p.hex, b.hex) > 1:
		# Chute falho: fica ancorada e decai
		b.state = Ball.State.ANCHORED
		b.decay_next = now + Ball.DECAY_EVERY
		_event({"t": "kick_fail", "pid": p.pid, "ball": b.id, "hex": b.hex})
		return
	var front := Grid.neighbor(p.hex, p.facing)
	if Ball.is_perfect(hold):
		# Chute perfeito: detona NA HORA no hexágono à frente, com o raio do tier
		b.hex = front
		p.freeze_until = now + HITSTOP_PERFECT
		_event({"t": "perfect", "pid": p.pid, "ball": b.id, "hex": front, "tier": b.tier})
		_explode(b, front, p.facing)
		return
	b.state = Ball.State.TRAVEL
	b.dir = p.facing
	b.speed = Ball.SPEED[b.tier]
	b.progress = 0.0
	b.fuse_end = now + Ball.FUSE
	b.grace_pid = p.pid
	b.grace_until = now + REFLECT_GRACE
	_event({"t": "kick", "pid": p.pid, "ball": b.id, "hex": b.hex, "dir": b.dir, "tier": b.tier})
	# É lançada no hex à frente do chutador
	if b.hex != front:
		_enter(b, front)


func _update_ball(b: Ball, dt: float) -> void:
	match b.state:
		Ball.State.CHARGING:
			# 生: aliado adjacente que GERA o seu elemento acelera a carga (×0,7)
			if is_wuxing() and _generator_adjacent(b.owner):
				b.hold_start -= dt * (1.0 / CHARGE_ACCEL - 1.0)
			var hold := now - b.hold_start
			var t := Ball.tier_for_hold(hold)
			if t != b.tier:
				b.tier = t
				_event({"t": "tier", "ball": b.id, "tier": t, "pid": b.owner})
			if hold >= Ball.OVERCHARGE:
				var holder: Pawn = pawns.get(b.owner)
				if holder and holder.ball_id == b.id:
					holder.ball_id = 0
				_event({"t": "overcharge", "ball": b.id, "pid": b.owner})
				_explode(b, b.hex, -1)
		Ball.State.ANCHORED:
			if now >= b.decay_next:
				b.tier -= 1
				b.decay_next += Ball.DECAY_EVERY
				if b.tier <= 0:
					b.tier = 1
					_explode(b, b.hex, -1)
				else:
					_event({"t": "tier", "ball": b.id, "tier": b.tier, "pid": b.owner})
		Ball.State.TRAVEL:
			if now >= b.fuse_end:
				_explode(b, b.hex, b.dir)
				return
			# Bater num peão parado no próprio hexágono da bola (ex.: chute no pé)
			b.progress += b.speed * dt
			while b.progress >= 1.0 and b.state == Ball.State.TRAVEL:
				b.progress -= 1.0
				_enter(b, Grid.neighbor(b.hex, b.dir))
				# A bola de onda corrige a rota (≤ 60° por célula) rumo ao peão mais próximo
				if b.wave and not b.reflected and b.state == Ball.State.TRAVEL:
					var tgt := _nearest_pawn(b.hex)
					if tgt:
						b.dir = Wave.steer(b.dir, b.hex, tgt.hex)


## A bola viajante entra na célula `c`.
func _enter(b: Ball, c: Vector2i) -> void:
	if not is_floor(c):
		# Fora da ilha / buraco: cai e explode SEM efeito (nega área, não mata)
		b.hex = c
		b.state = Ball.State.DEAD
		_event({"t": "ball_fall", "ball": b.id, "hex": c})
		return
	var other := ball_at(c, b.id)
	if other:
		# Bola × bola: as duas explodem
		_event({"t": "ball_clash", "ball": b.id, "other": other.id, "hex": c})
		var holder: Pawn = pawns.get(other.owner)
		if holder and holder.ball_id == other.id:
			holder.ball_id = 0
		_explode(other, other.hex, -1)
		_explode(b, b.hex, b.dir)
		return
	var target := pawn_at(c)
	if target and not (target.pid == b.grace_pid and now < b.grace_until):
		b.hex = c
		_explode(b, c, b.dir)
		return
	b.hex = c


## Explosão: 1 vida de dano + empurrão (tier + 1) radial; células racham.
func _explode(b: Ball, center: Vector2i, travel_dir: int) -> void:
	if b.state == Ball.State.DEAD:
		return
	b.state = Ball.State.DEAD
	b.hex = center
	var r := Ball.radius_of(b.tier)
	var area := Grid.flower(r, center)
	_event({"t": "explosion", "ball": b.id, "hex": center, "tier": b.tier, "owner": b.owner,
		"radius": r})
	var hexes := Ball.explosion_push(b.tier)
	if resonance_active():
		hexes += 1
	if is_wuxing():
		hexes = mini(hexes, PUSH_CAP_WX)
	for pid in _sorted_pids():
		var p: Pawn = pawns[pid]
		if not p.in_play or Grid.dist(p.hex, center) > r or now < p.invuln_until:
			continue
		var dir := Grid.dir_to(center, p.hex)
		if dir < 0:
			dir = travel_dir if travel_dir >= 0 else Grid.opposite(p.last_move_dir)
		p.freeze_until = now + HITSTOP_EXPLOSION
		var dominant := is_wuxing() and Wx.dominates(b.element, p.element)
		_event({"t": "blast_hit", "target": p.pid, "dir": dir, "hexes": hexes, "owner": b.owner,
			"dominant": dominant})
		# Co-op: a bola de um ALIADO empurra mas não fere (sem fogo amigo)
		var hurts := friendly_fire or b.wave or not pawns.has(b.owner) or b.owner == p.pid
		if hurts:
			_damage(p, b.owner, 2 if dominant else 1)
		if dominant:
			_dominated_hit(p)
		if p.in_play and not p.dashing(now):
			_push(p, dir, hexes, b.owner)
	# Rachaduras: 1º acerto racha, 2º vira buraco
	for c in area:
		if not cells.has(c):
			continue
		# Wǔxíng: a ilha se cura sob a onda do elemento que ela gera; a cultivação
		# protege o terreno do próprio elemento do jogador.
		if is_wuxing() and b.element >= 0:
			var hint := Wx.cell_hint(c)
			if (b.wave and hint == Wx.gen_by(b.element)) or (not b.wave and hint == b.element):
				continue
		if cells[c] == Cell.FLOOR:
			cells[c] = Cell.CRACKED
		elif cells[c] == Cell.CRACKED:
			cells[c] = Cell.HOLE
			_event({"t": "hole", "hex": c})
	# Quem ficou em cima de um buraco novo cai
	for pid in _sorted_pids():
		var p: Pawn = pawns[pid]
		if p.in_play and cells.get(p.hex, Cell.HOLE) == Cell.HOLE:
			_fall(p)


# ── Empurrão / dano / queda ───────────────────────────────────────────────────

## Empurrão hex a hex; para na 1ª célula ocupada; abismo = queda.
## `can_fall = false` (clash) faz o peão parar na borda.
func _push(p: Pawn, dir: int, hexes: int, attacker: int, can_fall: bool = true) -> void:
	if attacker != p.pid and (attacker > 0 or Wave.is_island(attacker)):
		p.last_attacker = attacker
	var path: Array = [p.hex]
	for i in hexes:
		var nxt := Grid.neighbor(p.hex, dir)
		if not is_floor(nxt):
			if not can_fall:
				break
			_event({"t": "push", "pid": p.pid, "path": path, "dir": dir})
			_fall(p)
			return
		if pawn_at(nxt, p.pid) != null or ball_at(nxt) != null:
			break
		p.hex = nxt
		path.append(nxt)
	p.step_dir = -1
	_event({"t": "push", "pid": p.pid, "path": path, "dir": dir})


func _damage(p: Pawn, attacker: int, amount: int = 1) -> void:
	if attacker != p.pid and (attacker > 0 or Wave.is_island(attacker)):
		p.last_attacker = attacker
	p.lives -= amount
	if is_wuxing():
		team_lives = maxi(team_lives - amount, 0)   # toda vida perdida sai das duas
	_event({"t": "damage", "pid": p.pid, "lives": p.lives, "amount": amount, "team_lives": team_lives})
	if p.lives <= 0:
		_eliminate(p)


## Acertado pelo elemento que te domina: perde 1 tier de carga e stun 0,20 s.
func _dominated_hit(p: Pawn) -> void:
	p.freeze_until = maxf(p.freeze_until, now + DOM_STUN)
	if p.ball_id != 0 and balls.has(p.ball_id):
		var b: Ball = balls[p.ball_id]
		if b.state == Ball.State.CHARGING and b.tier > 1:
			b.hold_start = now - Ball.TIER_TIMES[b.tier - 2]
			b.tier -= 1
	_event({"t": "dominated", "pid": p.pid})


func _fall(p: Pawn) -> void:
	_drop_ball_of(p)
	p.lives -= 1
	deaths[p.pid] = deaths.get(p.pid, 0) + 1
	if is_wuxing():
		team_lives = maxi(team_lives - 1, 0)
		# Crédito da queda vai para o ELEMENTO da onda, nunca para um peer
		if Wave.is_island(p.last_attacker):
			var e := Wave.element_of_owner(p.last_attacker)
			element_kills[e] = element_kills.get(e, 0) + 1
	_event({"t": "fall", "pid": p.pid, "hex": p.hex, "lives": p.lives, "by": p.last_attacker,
		"team_lives": team_lives})
	if p.lives <= 0:
		_eliminate(p)
		return
	p.in_play = false
	p.respawn_at = now + RESPAWN_DELAY


func _eliminate(p: Pawn) -> void:
	_drop_ball_of(p)
	p.lives = 0
	p.in_play = false
	p.eliminated = true
	if p.last_attacker > 0 and p.last_attacker != p.pid and kills.has(p.last_attacker):
		kills[p.last_attacker] += 1
	_event({"t": "eliminated", "pid": p.pid, "by": p.last_attacker})


func _update_respawn(p: Pawn) -> void:
	if p.eliminated or p.in_play or p.respawn_at < 0.0 or now < p.respawn_at:
		return
	p.respawn_at = -1.0
	p.hex = _free_near_center(p.pid)
	p.in_play = true
	p.invuln_until = now + INVULN
	p.last_attacker = -1
	p.step_dir = -1
	_event({"t": "respawn", "pid": p.pid, "hex": p.hex})


## Hexágono central; ocupado → o mais próximo livre (ordem determinística).
func _free_near_center(pid: int) -> Vector2i:
	for n in RADIUS + 1:
		for c in Grid.ring(n):
			if can_enter(c, pid):
				return c
	return Vector2i.ZERO


func _drop_ball_of(p: Pawn) -> void:
	if p.ball_id != 0 and balls.has(p.ball_id):
		var b: Ball = balls[p.ball_id]
		if b.state == Ball.State.CHARGING:
			b.state = Ball.State.ANCHORED
			b.decay_next = now + Ball.DECAY_EVERY
	p.ball_id = 0


# ── Round ─────────────────────────────────────────────────────────────────────

func _check_round() -> void:
	if round_over:
		return
	if is_wuxing():
		_check_round_wx()
		return
	if pawns.size() < 2:
		return
	var standing: Array = []
	for pid in _sorted_pids():
		if not (pawns[pid] as Pawn).eliminated:
			standing.append(pid)
	if standing.size() > 1:
		return
	round_over = true
	round_winner = standing[0] if standing.size() == 1 else -1
	if round_winner != -1:
		wins[round_winner] = wins.get(round_winner, 0) + 1
	_event({"t": "round_end", "winner": round_winner, "round": round_no})


## Co-op: o time perde com 0 vidas compartilhadas (ou todos eliminados) e vence
## sobrevivendo às 5 ondas (a última bola resolvida).
func _check_round_wx() -> void:
	var standing := 0
	for pid in pawns:
		if not (pawns[pid] as Pawn).eliminated:
			standing += 1
	var lost := team_lives <= 0 or (pawns.size() > 0 and standing == 0)
	var wave_alive := false
	for bid in balls:
		if (balls[bid] as Ball).wave and (balls[bid] as Ball).is_alive():
			wave_alive = true
	var won := not lost and wave_index >= Wave.WAVES and not wave_alive
	if not lost and not won:
		return
	round_over = true
	round_winner = 1 if won else 0
	if won:
		team_wins += 1
	else:
		island_wins += 1
	_event({"t": "round_end", "winner": round_winner, "round": round_no, "coop": true})


# ── Ondas e ressonância (wǔxíng) ──────────────────────────────────────────────

func _update_waves() -> void:
	if round_over or wave_index >= Wave.WAVES:
		return
	var at := Wave.spawn_time(round_started_at, wave_index)
	if now < at - Wave.WARN:
		return
	var spawn := Wave.spawn_hex(wave_index, round_no, RADIUS, func(c): return can_enter(c))
	if _wave_warned < wave_index:
		_wave_warned = wave_index
		_event({"t": "wave_warn", "index": wave_index, "hex": spawn,
			"element": Wave.element_of(wave_index), "tier": Wave.tier_of(wave_index)})
	if now < at:
		return
	var b := Ball.new()
	b.id = _next_ball
	_next_ball += 1
	b.element = Wave.element_of(wave_index)
	b.owner = Wave.owner_of(b.element)
	b.tier = Wave.tier_of(wave_index)
	b.hex = spawn
	b.wave = true
	b.state = Ball.State.TRAVEL
	var tgt := _nearest_pawn(spawn)
	b.dir = Grid.dir_to(spawn, tgt.hex) if tgt else Grid.dir_to(spawn, Vector2i.ZERO)
	b.speed = Ball.SPEED[b.tier]
	b.fuse_end = now + Wave.FUSE
	balls[b.id] = b
	_event({"t": "wave", "index": wave_index, "ball": b.id, "element": b.element, "tier": b.tier,
		"hex": spawn})
	wave_index += 1


## Ressonância 生: dois aliados ADJACENTES em que um gera o outro. Ativa por 3 s
## na BORDA de subida (só reativa depois de o par se desfazer e refazer).
func _update_resonance() -> void:
	var now_pair := false
	var ids := _sorted_pids()
	for i in ids.size():
		var a: Pawn = pawns[ids[i]]
		if not a.in_play:
			continue
		for j in range(i + 1, ids.size()):
			var c: Pawn = pawns[ids[j]]
			if c.in_play and Grid.dist(a.hex, c.hex) == 1 \
					and (Wx.generates(a.element, c.element) or Wx.generates(c.element, a.element)):
				now_pair = true
	if now_pair and not _resonance_prev:
		resonance_until = now + RESONANCE
		_event({"t": "resonance", "until": resonance_until})
	_resonance_prev = now_pair


## Algum aliado adjacente ao dono da bola GERA o elemento dele?
func _generator_adjacent(owner_pid: int) -> bool:
	var me: Pawn = pawns.get(owner_pid)
	if me == null or not me.in_play:
		return false
	for pid in _sorted_pids():
		var q: Pawn = pawns[pid]
		if q.pid != me.pid and q.in_play and Grid.dist(q.hex, me.hex) == 1 and Wx.generates(q.element, me.element):
			return true
	return false


func _nearest_pawn(from: Vector2i) -> Pawn:
	var best: Pawn = null
	var best_d := 999
	for pid in _sorted_pids():
		var q: Pawn = pawns[pid]
		if not q.in_play:
			continue
		var d := Grid.dist(from, q.hex)
		if d < best_d:
			best_d = d
			best = q
	return best


# ═══════════════════════════════════════════════════════════════════════════════
# CONSULTAS / SNAPSHOT / HASH
# ═══════════════════════════════════════════════════════════════════════════════

## Células que vão explodir em menos de 0,5 s (aviso amarelo).
func threatened_cells() -> Dictionary:
	var out := {}
	# Wǔxíng: aviso amarelo de 0,5 s no hex de spawn da próxima onda
	if is_wuxing() and not round_over and wave_index < Wave.WAVES:
		var at := Wave.spawn_time(round_started_at, wave_index)
		if now >= at - Wave.WARN:
			out[Wave.spawn_hex(wave_index, round_no, RADIUS, func(c): return can_enter(c))] = true
	for bid in _sorted_ball_ids():
		var b: Ball = balls[bid]
		if b.time_to_explode(now) <= Ball.WARN_BEFORE:
			for c in Grid.flower(Ball.radius_of(b.tier), b.hex):
				out[c] = true
	return out


func to_snapshot() -> Dictionary:
	var ps: Array = []
	for pid in _sorted_pids():
		ps.append((pawns[pid] as Pawn).to_array())
	var bs: Array = []
	for bid in _sorted_ball_ids():
		bs.append((balls[bid] as Ball).to_array())
	var cs := PackedByteArray()
	for c in Grid.flower(RADIUS):
		cs.append(cells.get(c, Cell.HOLE))
	return {"now": snappedf(now, 0.001), "tick": tick, "p": ps, "b": bs, "c": cs,
		"round": round_no, "over": round_over, "wins": wins, "kills": kills, "deaths": deaths,
		"mode": mode, "team_lives": team_lives, "wave": wave_index,
		"round_t0": snappedf(round_started_at, 0.001), "res": snappedf(resonance_until, 0.001),
		"ek": element_kills, "tw": team_wins, "iw": island_wins}


func apply_snapshot(s: Dictionary) -> void:
	now = s.now
	tick = s.tick
	pawns.clear()
	for a in s.p:
		var p := Pawn.from_array(a)
		pawns[p.pid] = p
	balls.clear()
	for a in s.b:
		var b := Ball.from_array(a)
		balls[b.id] = b
	cells.clear()
	var flower := Grid.flower(RADIUS)
	var cs: PackedByteArray = s.c
	for i in flower.size():
		cells[flower[i]] = cs[i]
	round_no = s.round
	round_over = s.over
	wins = s.wins
	kills = s.kills
	deaths = s.deaths
	if s.has("mode"):
		mode = s.mode
		team_lives = s.team_lives
		wave_index = s.wave
		round_started_at = s.round_t0
		resonance_until = s.res
		element_kills = s.ek
		team_wins = s.tw
		island_wins = s.iw


## Hash do estado (determinismo e verificação host = cliente).
func state_hash() -> int:
	var snap := to_snapshot()
	snap.erase("now")
	snap.erase("tick")
	return str(snap).hash()


func _sorted_pids() -> Array:
	var ids := pawns.keys()
	ids.sort()
	return ids


func _sorted_ball_ids() -> Array:
	var ids := balls.keys()
	ids.sort()
	return ids


func _event(e: Dictionary) -> void:
	events.append(e)


## Devolve e limpa os eventos acumulados (entradas + ticks) desde a última vez.
func take_events() -> Array:
	var out := events
	events = []
	return out


## "Sorte" determinística: mesma (tick, pid, hex) → mesmo resultado em qualquer peer.
static func _det_hash(t: int, pid: int, c: Vector2i) -> int:
	return absi(hash([t, pid, c.x, c.y]))
