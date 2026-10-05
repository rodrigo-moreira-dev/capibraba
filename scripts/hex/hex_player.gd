extends Node2D
class_name HexPlayer

## HexPlayer - o peão do 「六 · Hexpunch」 (visual + entrada + bot).
##
## O ESTADO do peão vive no HexSim do host (hexágono, vidas, fases do soco,
## dash, carga) e chega aos clientes pelo snapshot. Este nó:
##   - desenha o peão (HexArt), a marca de direção, as vidas, o cooldown do dash;
##   - toca o game feel dos eventos (squash & stretch por tween no VISUAL, poeira,
##     flash, hit-stop local, vibração) — chamado pelo HexManager;
##   - lê a entrada do DONO (humano) e a manda ao host pelo manager;
##   - traz o `BotBrain`, a IA dos bots (rodada no host e no GIF headless).
##
## Identidade pelo NOME do nó ("bot_<i>" ou "<peer_id>"), derivada no
## _enter_tree em todos os peers (armadilha documentada em docs/ninjas.md).

const Grid := preload("res://scripts/hex/hex_grid.gd")
const Sim := preload("res://scripts/hex/hex_sim.gd")
const Ball := preload("res://scripts/hex/hex_ball.gd")
const Art := preload("res://scripts/hex/hex_art.gd")
const Wx := preload("res://scripts/hex/hex_wuxing.gd")

## Reenvio do estado segurado (direção/mira) ao host, mesmo sem mudança.
const INPUT_RESEND := 0.10

var player_index := 1
var is_bot := false
var level                        ## HexLevel (hex → mundo) — sem tipo: membros do script
var manager                      ## HexManager

var _visual: Node2D
var _sprite: Sprite2D
var _squash := Vector2.ONE
var _flash := 0.0
var _hex := Vector2i(99, 99)
var _last_in_play := false

# Entrada (dono)
var _sent_held := -2
var _sent_aim := -2
var _resend := 0.0
var _last_move_dir := 0
var _mouse_seen := -10.0


func _enter_tree() -> void:
	var n := String(name)
	is_bot = n.begins_with("bot_")
	player_index = n.trim_prefix("bot_").to_int()
	set_multiplayer_authority(1 if is_bot else player_index)


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_visual = Node2D.new()
	add_child(_visual)
	_sprite = Sprite2D.new()
	_visual.add_child(_sprite)
	z_index = 2


func is_local_human() -> bool:
	return not is_bot and is_multiplayer_authority()


# ═══════════════════════════════════════════════════════════════════════════════
# VISUAL (a partir do estado do sim)
# ═══════════════════════════════════════════════════════════════════════════════

func sync_from(p: Sim.Pawn, now: float) -> void:
	# Wǔxíng: o peão é o ELEMENTO (pode trocar com Tab) — recria a textura se mudou
	var key := p.element if p.element >= 0 else -10 - p.sym
	if _sprite.texture == null or key != _tex_key:
		_tex_key = key
		if p.element >= 0:
			_sprite.texture = ImageTexture.create_from_image(Art.element_pawn_image(p.element))
		else:
			_sprite.texture = Art.pawn_texture(p.sym, p.color_index)
	visible = p.in_play
	if p.in_play and (p.hex != _hex or not _last_in_play):
		_hex = p.hex
		position = level.hex_to_world(p.hex)
	_last_in_play = p.in_play
	# Invulnerável: pisca (forma + tempo, não só cor)
	var blink := now < p.invuln_until and int(now * 12.0) % 2 == 0
	_visual.modulate.a = 0.45 if blink else 1.0
	_flash = maxf(_flash - get_process_delta_time(), 0.0)
	# Flash branco do acerto: nunca 100% opaco sobre a tela (é no sprite)
	_sprite.modulate = Color(2.2, 2.2, 2.2) if _flash > 0.0 else Color.WHITE
	# Dominado: dessaturado por 0,2 s (cinza, nunca some)
	_desat = maxf(_desat - get_process_delta_time(), 0.0)
	if _desat > 0.0 and _flash <= 0.0:
		_sprite.modulate = Color(0.55, 0.55, 0.6)
	_visual.scale = _squash
	_state = p
	_now = now
	queue_redraw()


var _state: Sim.Pawn
var _now := 0.0
var _tex_key := -999
var _desat := 0.0


## Wǔxíng: acertado pelo elemento que te domina — dessatura 0,2 s.
func desaturate(seconds: float = 0.2) -> void:
	_desat = seconds


func _draw() -> void:
	if _state == null or not _state.in_play:
		return
	# Anel de dominação (wǔxíng): 5 pips em pentágono, 2 acesos
	if _state.element >= 0:
		for pip in Art.dom_ring_pips(_state.element):
			var at := Vector2(pip.pos)
			var r := Rect2(at - Vector2(2, 2), Vector2(5, 5))
			match pip.state:
				1:
					draw_rect(r, Art.C_OUTLINE)
					draw_rect(r.grow(-1), pip.color)
				2:
					draw_dashed_line(at + Vector2(-2, -2), at + Vector2(2, -2), Wx.C_KE, 1.0, 1.0)
					draw_dashed_line(at + Vector2(2, -2), at + Vector2(2, 2), Wx.C_KE, 1.0, 1.0)
					draw_dashed_line(at + Vector2(2, 2), at + Vector2(-2, 2), Wx.C_KE, 1.0, 1.0)
					draw_dashed_line(at + Vector2(-2, 2), at + Vector2(-2, -2), Wx.C_KE, 1.0, 1.0)
				_:
					draw_rect(Rect2(at - Vector2(0.5, 0.5), Vector2(1, 1)), Art.C_GRID.darkened(0.3))
	# Marca de direção: 2px claros na borda da frente (o soco sai por aqui)
	var f := Vector2(Grid.to_pixel(Grid.DIRS[_state.facing])).normalized() * 7.0
	var fp := Vector2(roundi(f.x), roundi(f.y))
	draw_rect(Rect2(fp - Vector2(1, 1), Vector2(2, 2)), Art.C_OUTLINE)
	draw_rect(Rect2(fp - Vector2(0.5, 0.5), Vector2(1, 1)), Color.WHITE)
	# Vidas: 3 pips acima do peão (cheio = vida, vazio = perdida)
	for i in Sim.LIVES:
		var at := Vector2(-5 + i * 4, -15)
		draw_rect(Rect2(at - Vector2(1, 1), Vector2(4, 4)), Art.C_OUTLINE)
		var col := Color.WHITE if i < _state.lives else Art.C_DANGER.darkened(0.55)
		draw_rect(Rect2(at, Vector2(2, 2)), col)
	# Tier da carga (jogador local): 1–4 quadradinhos laranja à direita
	if is_local_human() and _state.ball_id != 0 and manager and manager.sim.balls.has(_state.ball_id):
		var tier: int = manager.sim.balls[_state.ball_id].tier
		for i in tier:
			var at := Vector2(9, 4 - i * 4)
			draw_rect(Rect2(at - Vector2(1, 1), Vector2(4, 4)), Art.C_OUTLINE)
			draw_rect(Rect2(at, Vector2(2, 2)), Art.C_WARN if tier >= 4 else Art.C_CHARGE)
	# Cooldown do dash (só para o jogador local): barra sob o peão;
	# amarela quando está quase pronto (aviso)
	if is_local_human():
		var cd := clampf((_state.dash_cd_until - _now) / Sim.DASH_CD, 0.0, 1.0)
		if cd > 0.0:
			var w := roundi(10.0 * (1.0 - cd))
			draw_rect(Rect2(Vector2(-6, 11), Vector2(12, 3)), Art.C_OUTLINE)
			draw_rect(Rect2(Vector2(-5, 12), Vector2(w, 1)), Art.C_WARN if cd < 0.3 else Art.C_NEUTRAL)


# ── Game feel (chamado pelo manager a partir dos eventos) ─────────────────────

func squash(s: Vector2, recover: float = 0.14) -> void:
	_squash = s
	var tw := create_tween()
	tw.tween_property(self, "_squash", Vector2.ONE, recover) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func flash(seconds: float = 0.08) -> void:
	_flash = seconds


func rumble(weak: float, strong: float, seconds: float) -> void:
	if is_local_human() and Input.get_connected_joypads().size() > 0:
		Input.start_joy_vibration(0, weak, strong, seconds)


# ═══════════════════════════════════════════════════════════════════════════════
# ENTRADA DO DONO → host
# ═══════════════════════════════════════════════════════════════════════════════

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		_mouse_seen = Time.get_ticks_msec() / 1000.0


func _physics_process(delta: float) -> void:
	if not is_local_human() or manager == null or _state == null:
		return
	var held := _move_dir()
	if held >= 0:
		_last_move_dir = held
	var aim := _aim_dir(held)
	_resend -= delta
	if held != _sent_held or aim != _sent_aim or _resend <= 0.0:
		_sent_held = held
		_sent_aim = aim
		_resend = INPUT_RESEND
		manager.send_input(player_index, held, aim)
	# Clique em cima da interface (toggle dos bots) não vira soco/bola
	var over_ui: bool = manager.pointer_over_ui()
	if Input.is_action_just_pressed("hex_punch") and not over_ui:
		manager.send_press(player_index, "punch", true)
	if Input.is_action_just_pressed("hex_dash"):
		manager.send_press(player_index, "dash", true)
	if Input.is_action_just_pressed("hex_ball") and not over_ui:
		manager.send_press(player_index, "ball", true)
	if Input.is_action_just_released("hex_ball"):
		manager.send_press(player_index, "ball", false)
	if Input.is_action_just_pressed("hex_element_cycle"):
		manager.send_press(player_index, "element", true)


## 6 direções digitais (a mais próxima do input). Cima/baixo puros escolhem a
## diagonal do lado para onde o peão olha (a grade pointy-top não tem N/S).
func _move_dir() -> int:
	var v := Input.get_vector("move_left", "move_right", "move_forward", "move_back", 0.4)
	if v == Vector2.ZERO:
		return -1
	if absf(v.x) < 0.2:
		var east := _state.facing in [0, 1, 5]
		if v.y < 0.0:
			return 5 if east else 4
		return 1 if east else 2
	return Grid.dir_from_vector(v)


## Mira: analógico direito > mouse (se mexeu nos últimos 2 s) > última direção.
func _aim_dir(held: int) -> int:
	var stick := Vector2(Input.get_axis("look_left", "look_right"), Input.get_axis("look_up", "look_down"))
	if stick.length() > 0.5:
		return Grid.dir_from_vector(stick)
	if Time.get_ticks_msec() / 1000.0 - _mouse_seen < 2.0:
		var d := Grid.dir_from_vector(get_global_mouse_position() - global_position)
		if d >= 0:
			return d
	return held if held >= 0 else _last_move_dir


# ═══════════════════════════════════════════════════════════════════════════════
# BOT (IA simples e DETERMINÍSTICA: RNG semeado pelo pid)
# ═══════════════════════════════════════════════════════════════════════════════

class BotBrain:
	var pid := 0
	var rng := RandomNumberGenerator.new()
	var release_at := 0.0
	var next_think := 0.0

	func _init(id: int) -> void:
		pid = id
		rng.seed = 7919 * id + 13

	func think(sim) -> void:
		var p = sim.pawns.get(pid)
		if p == null or not p.in_play or sim.round_over:
			if p:
				sim.set_held(pid, -1)
			return
		if sim.is_wuxing():
			_think_coop(sim, p)
			return
		var enemy = _nearest_enemy(sim, p)
		# Segurando a bola: solta no tempo escolhido, mirando o inimigo
		if p.ball_id != 0 and sim.balls.has(p.ball_id):
			var b = sim.balls[p.ball_id]
			if enemy:
				var d := Grid.dir_to(p.hex, enemy.hex)
				if d >= 0:
					sim.set_facing(pid, d)
			if sim.now - b.hold_start >= release_at:
				sim.release(pid, "ball")
			sim.set_held(pid, -1)
			return
		if sim.now < next_think:
			return
		next_think = sim.now + rng.randf_range(0.05, 0.18)
		# Bola vindo na minha direção: tenta aparar (ou foge de dash)
		for bid in sim._sorted_ball_ids():
			var b = sim.balls[bid]
			if b.state != Ball.State.TRAVEL or b.owner == pid:
				continue
			var dd := Grid.dist(b.hex, p.hex)
			if dd <= 2 and Grid.dir_to(b.hex, p.hex) == b.dir:
				sim.set_facing(pid, Grid.opposite(b.dir))
				if dd == 1 and rng.randf() < 0.55:
					sim.press(pid, "punch")
				elif rng.randf() < 0.25:
					sim.set_held(pid, posmod(b.dir + 2, 6))
					sim.press(pid, "dash")
				return
		# Em área ameaçada: sai dela
		var threat: Dictionary = sim.threatened_cells()
		if threat.has(p.hex):
			for d in 6:
				var c: Vector2i = Grid.neighbor(p.hex, d)
				if sim.can_enter(c, pid) and not threat.has(c):
					sim.set_held(pid, d)
					return
		if enemy == null:
			sim.set_held(pid, -1)
			return
		var to_enemy := Grid.dir_to(p.hex, enemy.hex)
		var dist := Grid.dist(p.hex, enemy.hex)
		if dist == 1:
			sim.set_held(pid, -1)
			sim.set_facing(pid, to_enemy)
			if rng.randf() < 0.30:
				sim.press(pid, "punch")
			return
		# Conjura de vez em quando, alinhado com o inimigo
		if dist <= 4 and Grid.DIRS[to_enemy] * dist == enemy.hex - p.hex and rng.randf() < 0.20:
			sim.set_facing(pid, to_enemy)
			sim.press(pid, "ball")
			# 1 em 3 tenta o chute perfeito (T2), senão um tempo qualquer
			release_at = 0.45 if rng.randf() < 0.33 else rng.randf_range(0.15, 1.2)
			sim.set_held(pid, -1)
			return
		# Anda na direção do inimigo, evitando a borda quando possível
		var best := -1
		var best_score := 99999
		for d in 6:
			var c: Vector2i = Grid.neighbor(p.hex, d)
			if not sim.can_enter(c, pid):
				continue
			var score := Grid.dist(c, enemy.hex) * 10
			if Grid.dist(c, Vector2i.ZERO) >= Sim.RADIUS:
				score += 15
			if score < best_score:
				best_score = score
				best = d
		sim.set_held(pid, best)

	## Co-op (五行): defender a ilha. Apara/esquiva a bola de onda, volta para o
	## centro e às vezes intercepta a onda com a própria bola (bola × bola).
	func _think_coop(sim, p) -> void:
		if p.ball_id != 0 and sim.balls.has(p.ball_id):
			if sim.now - sim.balls[p.ball_id].hold_start >= release_at:
				sim.release(pid, "ball")
			sim.set_held(pid, -1)
			return
		if sim.now < next_think:
			return
		next_think = sim.now + rng.randf_range(0.05, 0.15)
		for bid in sim._sorted_ball_ids():
			var b = sim.balls[bid]
			if b.state != Ball.State.TRAVEL or not b.wave or b.reflected:
				continue
			var dd := Grid.dist(b.hex, p.hex)
			var line := Grid.dir_to(b.hex, p.hex)
			if dd <= 2 and line >= 0:
				sim.set_facing(pid, Grid.opposite(line))
				if dd == 1 and rng.randf() < 0.6:
					sim.press(pid, "punch")
				elif rng.randf() < 0.3:
					sim.set_held(pid, posmod(line + 2, 6))
					sim.press(pid, "dash")
				return
			# Alinhado com a onda a até 4 hexes: intercepta com a própria bola
			if dd <= 4 and Grid.DIRS[Grid.dir_to(p.hex, b.hex)] * dd == b.hex - p.hex and rng.randf() < 0.15:
				sim.set_facing(pid, Grid.dir_to(p.hex, b.hex))
				sim.press(pid, "ball")
				release_at = 0.15
				sim.set_held(pid, -1)
				return
		var threat: Dictionary = sim.threatened_cells()
		var best := -1
		var best_score := 99999
		var here := Grid.dist(p.hex, Vector2i.ZERO) * 10 + (50 if threat.has(p.hex) else 0)
		for d in 6:
			var c: Vector2i = Grid.neighbor(p.hex, d)
			if not sim.can_enter(c, pid):
				continue
			var score := Grid.dist(c, Vector2i.ZERO) * 10 + (50 if threat.has(c) else 0)
			if score < best_score:
				best_score = score
				best = d
		sim.set_held(pid, best if best_score < here and Grid.dist(p.hex, Vector2i.ZERO) > 1 else -1)

	func _nearest_enemy(sim, p):
		var best = null
		var best_d := 999
		for pid2 in sim._sorted_pids():
			var q = sim.pawns[pid2]
			if pid2 == pid or not q.in_play:
				continue
			var d := Grid.dist(p.hex, q.hex)
			if d < best_d:
				best_d = d
				best = q
		return best
