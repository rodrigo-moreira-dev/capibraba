extends SceneTree

## hex_mechanics.gd - testes de regra do 「六 · Hexpunch」 (headless).
##
## Uso:
##   godot --headless --path . --script res://tools/test/hex_mechanics.gd
##
## Inclui o modo co-op 「五行 · Wǔxíng Hexpunch」 (bloco WǓXÍNG).
##
## Roda o HexSim puro (sem cena, sem rede), tick a tick, e checa cada número da
## spec (docs/hexpunch.md). Também checa a arte (contraste com `lift`, simetria
## D2 dos peões, silhuetas, tiling) e o determinismo (mesma entrada → mesmo hash).
## Saída: uma linha OK/XX por checagem e "=== HEX MECHANICS: OK ===".

const Grid := preload("res://scripts/hex/hex_grid.gd")
const Sim := preload("res://scripts/hex/hex_sim.gd")
const Ball := preload("res://scripts/hex/hex_ball.gd")
const Art := preload("res://scripts/hex/hex_art.gd")
const Player := preload("res://scripts/hex/hex_player.gd")
const Wx := preload("res://scripts/hex/hex_wuxing.gd")
const Wave := preload("res://scripts/hex/hex_wave.gd")

var fails := 0
var checks := 0


func _initialize() -> void:
	print("=== HEX MECHANICS ===")
	_grid_tests()
	_move_tests()
	_punch_tests()
	_ball_tests()
	_explosion_tests()
	_abyss_tests()
	_art_tests()
	_determinism_tests()
	_wuxing_tests()
	print("checagens: %d" % checks)
	if fails == 0:
		print("=== HEX MECHANICS: OK ===")
		quit(0)
	else:
		print("=== HEX MECHANICS: %d FALHA(S) ===" % fails)
		quit(1)


func _check(label: String, ok: bool, info: String = "") -> void:
	checks += 1
	if not ok:
		fails += 1
	print("%s  %s%s" % ["OK " if ok else "XX ", label, ("   [" + info + "]") if info != "" else ""])


# ── Cenários ──────────────────────────────────────────────────────────────────

## Sim com `n` peões nas posições dadas, sem invulnerabilidade inicial.
func _sim(spots: Array) -> Sim:
	var s := Sim.new()
	for i in spots.size():
		s.add_pawn(i + 1, false, i % 6, i % 6)
	s.start_round()
	for i in spots.size():
		var p: Sim.Pawn = s.pawns[i + 1]
		p.hex = spots[i][0]
		p.facing = spots[i][1]
		p.invuln_until = 0.0
	s.take_events()
	return s


func _run(s: Sim, seconds: float) -> Array:
	var all: Array = []
	var n := roundi(seconds / Sim.DT)
	for i in n:
		s.step()
		all.append_array(s.take_events())
	return all


func _has(evts: Array, t: String) -> bool:
	for e in evts:
		if e.t == t:
			return true
	return false


func _p(s: Sim, pid: int) -> Sim.Pawn:
	return s.pawns[pid]


# ═══════════════════════════════════════════════════════════════════════════════

func _grid_tests() -> void:
	var cells := Grid.flower(Sim.RADIUS)
	var bad := 0
	for c in cells:
		if Grid.from_pixel(Vector2(Grid.to_pixel(c))) != c:
			bad += 1
	_check("grade: round-trip pixel↔hex das %d células" % cells.size(), cells.size() == 91 and bad == 0, "%d divergências" % bad)

	var rot_bad := 0
	for c in cells:
		var r := c
		for i in 6:
			r = Grid.rot60(r)
		if r != c or Grid.dist(Grid.rot60(c), Vector2i.ZERO) != Grid.dist(c, Vector2i.ZERO):
			rot_bad += 1
	_check("grade: rot60 ×6 = identidade e preserva o anel", rot_bad == 0)
	_check("grade: dist((0,0),(3,-1)) = 3 e dist((2,-4),(-1,1)) = 5",
		Grid.dist(Vector2i.ZERO, Vector2i(3, -1)) == 3 and Grid.dist(Vector2i(2, -4), Vector2i(-1, 1)) == 5)

	var uniq := {}
	for c in cells:
		uniq[c] = true
	var ring_total := 0
	var ring_dupes := 0
	for n in Sim.RADIUS + 1:
		var rg := Grid.ring(n)
		var ru := {}
		for c in rg:
			ru[c] = true
		ring_dupes += rg.size() - ru.size()
		ring_total += rg.size()
	_check("grade: flower/ring sem duplicata (91 = 1+6+12+18+24+30)",
		uniq.size() == 91 and ring_dupes == 0 and ring_total == 91)

	var counts := {}
	for py in range(-60, 60):
		for px in range(-60, 60):
			var c := Grid.from_pixel(Vector2(px + 0.5, py + 0.5))
			if Grid.dist(c, Vector2i.ZERO) <= 3:
				counts[c] = int(counts.get(c, 0)) + 1
	var mn := 99999
	var mx := 0
	for c in counts:
		mn = mini(mn, counts[c])
		mx = maxi(mx, counts[c])
	_check("grade: tiling sem furo/sobreposição (224 amostras por célula)", mn == 224 and mx == 224, "%d..%d" % [mn, mx])


func _move_tests() -> void:
	# Passo: 1 hex a cada 0,16 s segurando a direção
	var s := _sim([[Vector2i(-4, 0), 0]])
	s.set_held(1, 0)
	var ev := _run(s, 0.80)
	var steps := ev.filter(func(e): return e.t == "step").size()
	_check("passo: 5 hexes em 0,80 s (1 a cada 0,16 s, antecipação 0,05)", steps == 5 and _p(s, 1).hex == Vector2i(1, 0), "%d passos" % steps)

	# Bloqueio por abismo
	s = _sim([[Vector2i(5, 0), 0]])
	s.set_held(1, 0)
	ev = _run(s, 0.10)
	_check("passo: célula vazia (abismo) bloqueia — cair é sempre empurrão", _p(s, 1).hex == Vector2i(5, 0) and _has(ev, "blocked"))

	# Bloqueio por peão
	s = _sim([[Vector2i(0, 0), 0], [Vector2i(1, 0), 3]])
	s.set_held(1, 0)
	ev = _run(s, 0.10)
	_check("passo: célula ocupada por peão bloqueia (clank)", _p(s, 1).hex == Vector2i.ZERO and _has(ev, "blocked"))

	# Dash: exatamente 1 hex, cooldown 0,45
	s = _sim([[Vector2i(-3, 0), 0]])
	s.press(1, "dash")
	var after1 := _p(s, 1).hex
	_run(s, 0.20)
	s.press(1, "dash")
	var after2 := _p(s, 1).hex
	_run(s, 0.30)
	s.press(1, "dash")
	_check("dash: 1 hex instantâneo; respeita cooldown de 0,45 s",
		after1 == Vector2i(-2, 0) and after2 == Vector2i(-2, 0) and _p(s, 1).hex == Vector2i(-1, 0))

	# Dash: imune a empurrão só durante a janela de 0,14 s
	s = _sim([[Vector2i(0, 0), 0], [Vector2i(2, 0), 3]])
	s.press(2, "dash")          # 2 vai para (1,0), de frente para 1
	_p(s, 2).dash_dir = 0        # dash "para longe" (não é counter)
	s.press(1, "punch")
	_run(s, 0.12)                # ativo começa em 0,10: alvo ainda no dash
	var immune_hex := _p(s, 2).hex
	s = _sim([[Vector2i(0, 0), 0], [Vector2i(1, 0), 3]])
	_p(s, 2).dash_until = 0.0
	s.press(1, "punch")
	_run(s, 0.12)
	_check("dash: imunidade a empurrão só dentro da janela (0,14 s)",
		immune_hex == Vector2i(1, 0) and _p(s, 2).hex == Vector2i(2, 0), "imune=%s depois=%s" % [immune_hex, _p(s, 2).hex])


func _punch_tests() -> void:
	# Acerto: 1 vida + empurrão de 1 hex
	var s := _sim([[Vector2i(0, 0), 0], [Vector2i(1, 0), 3]])
	s.press(1, "punch")
	_run(s, 0.30)
	_check("soco: alvo na cunha perde 1 vida e é empurrado 1 hex", _p(s, 2).lives == 2 and _p(s, 2).hex == Vector2i(2, 0))

	# Cunha: hex da frente + 2 frontais adjacentes
	var w := Sim.wedge(Vector2i.ZERO, 0)
	_check("soco: cunha = frente + 2 frontais adjacentes", w.has(Vector2i(1, 0)) and w.has(Vector2i(1, -1)) and w.has(Vector2i(0, 1)) and w.size() == 3)

	# Parry: reflete na direção de origem, ×1,6, dono = quem aparou
	s = _sim([[Vector2i(-3, 0), 0], [Vector2i(3, 0), 3]])
	s.press(2, "ball")
	_run(s, 0.10)
	s.release(2, "ball")               # T1 chutada para O (dir 3), 4,5 hex/s
	var ball: Ball = s.balls.values()[0]
	var parried := {}
	for i in 120:
		# aperta quando a bola entra na frente do peão 1
		if ball.hex == Vector2i(-2, 0) and parried.is_empty():
			s.press(1, "punch")
			parried["at"] = s.now
		s.step()
		for e in s.take_events():
			if e.t == "parry":
				parried = e
		if parried.has("ball"):
			break
	_check("parry: reflete na direção de origem com ×1,6 e dono = quem aparou",
		parried.has("ball") and ball.dir == 0 and is_equal_approx(ball.speed, 4.5 * 1.6) and ball.owner == 1,
		"dir=%d vel=%.2f dono=%d" % [ball.dir, ball.speed, ball.owner])

	# Fora da janela de parry (janela ativa): só desvia ±60°
	s = _sim([[Vector2i(-3, 0), 0], [Vector2i(3, 0), 3]])
	s.press(2, "ball")
	_run(s, 0.10)
	s.release(2, "ball")
	ball = s.balls.values()[0]
	var deflected := {}
	for i in 120:
		if ball.hex == Vector2i(-1, 0) and not deflected.has("pressed"):
			s.press(1, "punch")
			deflected["pressed"] = true
			_run(s, 0.10)            # pula a janela de parry (a bola ainda não chegou)
		s.step()
		for e in s.take_events():
			if e.t == "deflect" or e.t == "parry":
				deflected[e.t] = e
		if deflected.has("deflect") or deflected.has("parry"):
			break
	_check("soco ativo: bola é DESVIADA ±60° (não refletida), velocidade ×1,0",
		deflected.has("deflect") and not deflected.has("parry") and (ball.dir == 2 or ball.dir == 4) and is_equal_approx(ball.speed, 4.5) and not ball.reflected,
		"dir=%d vel=%.2f" % [ball.dir, ball.speed])

	# Clash: soco no parry de outro soco → ambos recuam 1 hex, sem dano
	s = _sim([[Vector2i(0, 0), 0], [Vector2i(1, 0), 3]])
	s.press(1, "punch")
	_run(s, 0.10)
	s.press(2, "punch")
	var ev := _run(s, 0.30)
	_check("clash: ambos recuam 1 hex, ninguém perde vida",
		_has(ev, "clash") and _p(s, 1).lives == 3 and _p(s, 2).lives == 3 and _p(s, 1).hex == Vector2i(-1, 0) and _p(s, 2).hex == Vector2i(2, 0))

	# Fórmula do momento
	_check("empurrão: tier 1/2/3 → 1/2/3 hexes; counter +1; teto 4",
		Sim.push_hexes(1, false) == 1 and Sim.push_hexes(2, false) == 2 and Sim.push_hexes(3, false) == 3
		and Sim.push_hexes(1, true) == 2 and Sim.push_hexes(3, true) == 4 and Sim.push_hexes(4, true) == 4)

	# Counter: alvo em dash CONTRA o golpe é empurrado +1 (e sem imunidade)
	s = _sim([[Vector2i(-2, 0), 0], [Vector2i(0, 0), 3]])
	s.press(1, "punch")
	_run(s, 0.05)
	s.set_held(2, 3)
	s.press(2, "dash")               # 2 dash para O, direto na cunha do soco
	s.set_held(2, -1)
	_run(s, 0.25)
	_check("counter: dash contra o golpe → empurra 2 (1 + counter), sem imunidade",
		_p(s, 2).hex == Vector2i(1, 0) and _p(s, 2).lives == 2, "alvo em %s" % _p(s, 2).hex)

	# Empurrão para na 1ª célula ocupada
	s = _sim([[Vector2i(-3, 0), 0], [Vector2i(-2, 0), 3], [Vector2i(1, 0), 3]])
	s._push(_p(s, 2), 0, 4, 1)
	_check("empurrão: para na 1ª célula ocupada", _p(s, 2).hex == Vector2i(0, 0))


func _ball_tests() -> void:
	_check("tiers por tempo: 0/0,45/1,00/1,60 s",
		Ball.tier_for_hold(0.0) == 1 and Ball.tier_for_hold(0.44) == 1 and Ball.tier_for_hold(0.46) == 2
		and Ball.tier_for_hold(0.99) == 2 and Ball.tier_for_hold(1.01) == 3 and Ball.tier_for_hold(1.61) == 4)

	# Supercarga explode na mão em 2,40 s (não antes)
	var s := _sim([[Vector2i(-3, 0), 0]])
	s.press(1, "ball")
	var ev := _run(s, 2.30)
	var early := _has(ev, "explosion")
	ev = _run(s, 0.15)
	_check("supercarga: explode na mão em 2,40 s (não em 2,30)", not early and _has(ev, "overcharge") and _has(ev, "explosion"))

	# Conjurar: nasce à frente; bola ancorada não segue o dono e bloqueia a célula
	s = _sim([[Vector2i(-3, 0), 0], [Vector2i(-1, 0), 3]])
	s.press(1, "ball")
	var b: Ball = s.balls.values()[0]
	s.set_held(1, 1)
	_run(s, 0.10)
	s.set_held(1, -1)
	s.set_held(2, 3)
	ev = _run(s, 0.10)
	_check("bola: nasce à frente, ANCORADA (não segue o dono) e sólida",
		b.hex == Vector2i(-2, 0) and _p(s, 1).hex == Vector2i(-3, 1) and _p(s, 2).hex == Vector2i(-1, 0) and _has(ev, "blocked"))

	# Chute só com o jogador adjacente: longe = chute falho (ancorada)
	s = _sim([[Vector2i(-3, 0), 0]])
	s.press(1, "ball")
	b = s.balls.values()[0]
	s.set_held(1, 3)
	_run(s, 0.30)                     # anda 2 hexes para longe
	s.set_held(1, -1)
	s.release(1, "ball")
	var far_state := b.state
	s = _sim([[Vector2i(-3, 0), 0]])
	s.press(1, "ball")
	b = s.balls.values()[0]
	_run(s, 0.20)
	s.release(1, "ball")
	_check("chute: só funciona adjacente (longe = fica ancorada)",
		far_state == Ball.State.ANCHORED and b.state == Ball.State.TRAVEL)

	# Chute perfeito: ±0,06 s de um limiar
	s = _sim([[Vector2i(-3, 0), 0]])
	s.press(1, "ball")
	_run(s, 0.43)
	s.release(1, "ball")
	var ev_p := s.take_events()
	s = _sim([[Vector2i(-3, 0), 0]])
	s.press(1, "ball")
	_run(s, 0.30)
	s.release(1, "ball")
	var ev_n := s.take_events()
	_check("chute perfeito: detona na hora dentro da tolerância (0,43 s) e não fora (0,30 s)",
		_has(ev_p, "perfect") and _has(ev_p, "explosion") and not _has(ev_n, "perfect") and _has(ev_n, "kick"))

	# Pavio de 2,5 s (T3, 2,5 hex/s, cruzando a ilha)
	s = _sim([[Vector2i(-5, 2), 0]])
	s.press(1, "ball")
	_run(s, 1.10)
	s.release(1, "ball")
	var t_kick := s.now
	var t_boom := -1.0
	s.take_events()
	for i in 240:
		s.step()
		var evs := s.take_events()
		if _has(evs, "explosion") or _has(evs, "ball_fall"):
			t_boom = s.now if _has(evs, "explosion") else -2.0
			break
	_check("pavio: bola chutada explode em 2,5 s", t_boom > 0 and absf(t_boom - t_kick - Ball.FUSE) < 0.05,
		"%.2f s" % (t_boom - t_kick))

	# Chute falho: perde 1 tier a cada 1,5 s e explode ao zerar
	s = _sim([[Vector2i(-3, 0), 0]])
	s.press(1, "ball")
	b = s.balls.values()[0]
	_run(s, 0.50)                    # T2
	s.set_held(1, 3)                 # anda para longe (O): dist 2 da bola
	_run(s, 0.30)
	s.set_held(1, -1)
	s.release(1, "ball")             # longe → ancorada
	var t0_tier := b.tier
	_run(s, 1.55)
	var t1_tier := b.tier
	ev = _run(s, 1.55)
	_check("chute falho: −1 tier a cada 1,5 s e explode ao chegar a 0",
		t0_tier == 2 and t1_tier == 1 and _has(ev, "explosion"), "%d → %d" % [t0_tier, t1_tier])


func _explosion_tests() -> void:
	_check("explosão: raios 0/1/2 = 1/7/19 hexágonos",
		Grid.flower(Ball.radius_of(1)).size() == 1 and Grid.flower(Ball.radius_of(2)).size() == 7
		and Grid.flower(Ball.radius_of(3)).size() == 19)

	# T2 atinge dist 1 e não dist 2; dano 1 vida; empurrão tier + 1 = 3
	var s := _sim([[Vector2i(-4, 0), 0], [Vector2i(1, 0), 3], [Vector2i(0, 2), 4]])
	var b := Ball.new()
	b.id = 99
	b.owner = 1
	b.tier = 2
	b.hex = Vector2i(0, 0)
	b.state = Ball.State.ANCHORED
	s.balls[99] = b
	s._explode(b, Vector2i(0, 0), -1)
	_check("explosão T2: atinge dist 1 (−1 vida, empurrão 3 hexes) e não dist 2",
		_p(s, 2).lives == 2 and _p(s, 2).hex == Vector2i(4, 0) and _p(s, 3).lives == 3,
		"alvo em %s" % _p(s, 2).hex)

	# Rachado no 1º acerto, buraco no 2º
	s = _sim([[Vector2i(-4, 0), 0]])
	var b1 := Ball.new()
	b1.tier = 1
	b1.state = Ball.State.ANCHORED
	s._explode(b1, Vector2i(2, 0), -1)
	var after1: int = s.cells[Vector2i(2, 0)]
	var b2 := Ball.new()
	b2.tier = 1
	b2.state = Ball.State.ANCHORED
	s._explode(b2, Vector2i(2, 0), -1)
	_check("célula: rachada no 1º acerto, buraco no 2º",
		after1 == Sim.Cell.CRACKED and s.cells[Vector2i(2, 0)] == Sim.Cell.HOLE)


func _abyss_tests() -> void:
	# Empurrado para o abismo: perde 1 vida, respawn no centro após 1,0 s,
	# invulnerável por 1,0 s; crédito para quem empurrou
	var s := _sim([[Vector2i(3, 0), 0], [Vector2i(4, 0), 3]])
	s._push(_p(s, 2), 0, 3, 1)
	var fell := not _p(s, 2).in_play and _p(s, 2).lives == 2 and _p(s, 2).last_attacker == 1
	_run(s, 0.95)
	var still_out := not _p(s, 2).in_play
	_run(s, 0.10)
	var back := _p(s, 2).in_play and _p(s, 2).hex == Vector2i.ZERO
	_check("abismo: −1 vida, crédito ao last_attacker, respawn no centro após 1,0 s",
		fell and still_out and back)
	# Invulnerável por 1,0 s: soco não fere
	_p(s, 1).hex = Vector2i(-1, 0)
	_p(s, 1).facing = 0
	s.press(1, "punch")
	_run(s, 0.30)
	_check("abismo: invulnerável por 1,0 s depois do respawn", _p(s, 2).lives == 2)

	# Eliminação em 0 vidas credita o abate; round para o último de pé
	s = _sim([[Vector2i(3, 0), 0], [Vector2i(4, 0), 3]])
	_p(s, 2).lives = 1
	s._push(_p(s, 2), 0, 2, 1)
	s.step()
	_check("eliminação em 0 vidas credita o abate e encerra o round",
		_p(s, 2).eliminated and s.kills[1] == 1 and s.round_over and s.round_winner == 1)


func _art_tests() -> void:
	# Contraste do CORPO do peão (pixel real do sprite) contra o fundo: ≥ 3:1.
	# Falha se alguém remover o `lift` (o marrom cru tem 2,10:1).
	var worst := 99.0
	for i in 6:
		var img := Art.pawn_image(0, i)
		var body := img.get_pixel(img.get_width() / 2 + 3, img.get_height() / 2)
		worst = minf(worst, Art.contrast(body, Art.C_BG))
	var raw_brown := Art.contrast(Art.PLAYERS[1], Art.C_BG)
	_check("arte: corpo dos 6 peões ≥ 3:1 contra o fundo (lift aplicado)", worst >= 3.0,
		"pior %.2f:1; marrom cru %.2f:1" % [worst, raw_brown])

	var asym := 0
	for sym in 6:
		for big in [false, true]:
			var img := Art.pawn_image(sym, sym, big)
			var w := img.get_width()
			var h := img.get_height()
			for y in h:
				for x in w:
					if img.get_pixel(x, y) != img.get_pixel(w - 1 - x, y) or img.get_pixel(x, y) != img.get_pixel(x, h - 1 - y):
						asym += 1
	_check("arte: D2 exata nos 6 peões em 16×20 e 24×30", asym == 0, "%d px fora" % asym)

	var min_diff := 99999
	for i in 6:
		for j in range(i + 1, 6):
			var a := Art.pawn_image(i, 0)
			var b := Art.pawn_image(j, 0)
			var d := 0
			for y in a.get_height():
				for x in a.get_width():
					if a.get_pixel(x, y) != b.get_pixel(x, y):
						d += 1
			min_diff = mini(min_diff, d)
	_check("arte: silhuetas distintas entre os 6 símbolos (mesma cor)", min_diff >= 12, "menor diferença %d px" % min_diff)

	var cat := Art.cell_categories()
	var area := 0
	for v in cat:
		if v > 0:
			area += 1
	_check("arte: máscara da célula = 224 px (det da rede)", area == 224, "%d px" % area)

	var orders := Art.emblem_orders()
	var bad := 0
	var em := Art.emblems()
	for i in em.size():
		var steps: int = 6 / int(orders[i])
		var rotated := {}
		for c in em[i]:
			var r: Vector2i = c
			for k in steps:
				r = Grid.rot60(r)
			rotated[r] = true
		for c in em[i]:
			if not rotated.has(c):
				bad += 1
	_check("arte: emblemas com a ordem de simetria declarada", bad == 0)


func _determinism_tests() -> void:
	var h1 := _scripted_run()
	var h2 := _scripted_run()
	_check("determinismo: mesma sequência de entradas → mesmo hash (2 execuções)", h1 == h2, "%d / %d" % [h1, h2])
	var b1 := _bot_run()
	var b2 := _bot_run()
	_check("determinismo: round de 4 bots (20 s) repetido dá o mesmo hash", b1 == b2 and b1 != 0, "%d / %d" % [b1, b2])


func _scripted_run() -> int:
	var s := _sim([[Vector2i(-3, 0), 0], [Vector2i(3, 0), 3], [Vector2i(0, -3), 1], [Vector2i(0, 3), 4]])
	for i in 900:
		var t := i % 90
		if t == 0:
			s.set_held(1, (i / 90) % 6)
		if t == 10:
			s.press(2, "ball")
		if t == 50:
			s.release(2, "ball")
		if t == 30:
			s.press(1, "punch")
		if t == 60:
			s.press(3, "dash")
		if t == 70:
			s.set_held(4, (i / 70) % 6)
		s.step()
	return s.state_hash()


func _bot_run() -> int:
	if Player == null:
		return 0
	var s := Sim.new()
	for i in 4:
		s.add_pawn(i + 1, true, i, i)
	s.start_round()
	var brains := {}
	for pid in s.pawns:
		brains[pid] = Player.BotBrain.new(pid)
	for i in 1200:
		for pid in s.pawns:
			(brains[pid] as Player.BotBrain).think(s)
		s.step()
	return s.state_hash()


# ═══════════════════════════════════════════════════════════════════════════════
# WǓXÍNG (co-op)
# ═══════════════════════════════════════════════════════════════════════════════

## Sim co-op com peões [hex, facing, elemento]; ondas adiadas (não atrapalham).
func _wx(spots: Array) -> Sim:
	var s := Sim.new()
	s.set_wuxing()
	for i in spots.size():
		var p := s.add_pawn(i + 1, false, i % 6, i % 6)
		p.element = spots[i][2]
	s.start_round()
	s.round_started_at = s.now + 10000.0
	for i in spots.size():
		var p: Sim.Pawn = s.pawns[i + 1]
		p.hex = spots[i][0]
		p.facing = spots[i][1]
		p.invuln_until = 0.0
	s.take_events()
	return s


## Bola viajante de `element` em `hex` indo na direção `dir`.
func _ball(s: Sim, hex: Vector2i, dir: int, element: int, tier: int = 1, wave: bool = true) -> Ball:
	var b := Ball.new()
	b.id = 500 + s.balls.size()
	b.hex = hex
	b.dir = dir
	b.tier = tier
	b.element = element
	b.wave = wave
	b.owner = Wave.owner_of(element) if wave else 1
	b.state = Ball.State.TRAVEL
	b.speed = Ball.SPEED[tier]
	b.fuse_end = s.now + 9.0
	s.balls[b.id] = b
	return b


## Avança até a bola entrar em `at` e então soca (parry); devolve o evento.
func _parry_at(s: Sim, pid: int, b: Ball, at: Vector2i, wait_after: float = 0.0) -> Dictionary:
	var pressed := false
	var got := {}
	for i in 180:
		if b.hex == at and not pressed:
			if wait_after > 0.0:
				_run(s, wait_after)
			s.press(pid, "punch")
			pressed = true
		s.step()
		for e in s.take_events():
			if e.t == "parry" or e.t == "deflect":
				got = e
		if not got.is_empty():
			break
	return got


func _wuxing_tests() -> void:
	print("--- WǓXÍNG ---")
	# Tabelas
	var gen_ok := true
	var dom_ok := true
	var gseq := [0]
	var dseq := [0]
	for i in 5:
		gseq.append(Wx.gen(gseq[-1]))
		dseq.append(Wx.dom(dseq[-1]))
	var gu := {}
	var du := {}
	for i in 5:
		gu[Wx.gen(i)] = true
		du[Wx.dom(i)] = true
		if Wx.gen(i) == i or Wx.dom(i) == i or Wx.gen(i) == Wx.dom(i):
			gen_ok = false
		if Wx.gen_by(Wx.gen(i)) != i or Wx.dom_by(Wx.dom(i)) != i:
			dom_ok = false
	_check("五行: 生 = 木→火→土→金→水→木 e 克 = 木→土→水→火→金→木 (cíclicos)",
		gseq == [0, 1, 2, 3, 4, 0] and dseq == [0, 2, 4, 1, 3, 0])
	_check("五行: 生(i) e 克(i) únicos, ninguém gera/domina a si mesmo, inversas corretas",
		gu.size() == 5 and du.size() == 5 and gen_ok and dom_ok)

	# Parry de 生: 木 gera 火 → peão 火 apara bola 木: +1 vida do time, próxima bola +1 tier
	var s := _wx([[Vector2i(-3, 0), 0, 1]])
	s.team_lives = 3
	var b := _ball(s, Vector2i(2, 0), 3, 0)
	_parry_at(s, 1, b, Vector2i(-2, 0))
	var lives_after := s.team_lives
	var bonus := _p(s, 1).ball_bonus
	s.press(1, "ball")
	var nb: Ball = s.balls[_p(s, 1).ball_id]
	_check("parry de 生: +1 vida do time e a próxima bola nasce 1 tier acima",
		lives_after == 4 and bonus == 1 and nb.tier == 2, "vidas %d, bônus %d, tier %d" % [lives_after, bonus, nb.tier])
	s = _wx([[Vector2i(-3, 0), 0, 1]])
	b = _ball(s, Vector2i(2, 0), 3, 0)
	_parry_at(s, 1, b, Vector2i(-2, 0))
	_check("parry de 生: não passa do teto de 5 vidas", s.team_lives == Sim.TEAM_LIVES)

	# Parry de 克: 木 domina 土 → reflexo ×2,0; bola neutra → ×1,6
	s = _wx([[Vector2i(-3, 0), 0, 0]])
	b = _ball(s, Vector2i(2, 0), 3, 2)
	var ev := _parry_at(s, 1, b, Vector2i(-2, 0))
	var ke_speed := b.speed
	s = _wx([[Vector2i(-3, 0), 0, 0]])
	var b2 := _ball(s, Vector2i(2, 0), 3, 3)
	_parry_at(s, 1, b2, Vector2i(-2, 0))
	_check("parry de 克: reflexo ×2,0 (bola neutra continua ×1,6)",
		ev.get("ke", false) and is_equal_approx(ke_speed, 4.5 * 2.0) and b.dominated and is_equal_approx(b2.speed, 4.5 * 1.6),
		"%.2f / %.2f" % [ke_speed, b2.speed])
	s = _wx([[Vector2i(-3, 0), 0, 0]])
	b = _ball(s, Vector2i(2, 0), 3, 2)
	ev = _parry_at(s, 1, b, Vector2i(-1, 0), 0.0)
	var late := {}
	s = _wx([[Vector2i(-3, 0), 0, 0]])
	b = _ball(s, Vector2i(3, 0), 3, 2)
	for i in 180:
		if b.hex == Vector2i(-1, 0) and late.is_empty():
			s.press(1, "punch")
			_run(s, 0.10)
			late["pressed"] = true
		s.step()
		for e in s.take_events():
			if e.t == "deflect" or e.t == "parry":
				late[e.t] = e
		if late.has("deflect") or late.has("parry"):
			break
	_check("克 fora da janela de parry: só desvio (mantido do Hexpunch)", late.has("deflect") and not late.has("parry"))

	# Soco dominante (fogo amigo ligado): dano 2, empurrão +1, racha a célula
	s = _wx([[Vector2i(0, 0), 0, 0], [Vector2i(1, 0), 3, 2]])
	s.friendly_fire = true
	s.press(1, "punch")
	_run(s, 0.30)
	_check("soco dominante (木 em 土): dano 2, empurrão +1 (2 hexes), célula racha",
		_p(s, 2).lives == 1 and _p(s, 2).hex == Vector2i(3, 0) and s.cells[Vector2i(1, 0)] == Sim.Cell.CRACKED,
		"vidas %d em %s" % [_p(s, 2).lives, _p(s, 2).hex])

	# Dominado: bola do elemento que te domina → −1 tier de carga + stun 0,20 s
	s = _wx([[Vector2i(-3, 0), 0, 2]])
	_p(s, 1).invuln_until = 0.0
	s.press(1, "ball")
	_run(s, 0.50)
	var own: Ball = s.balls[_p(s, 1).ball_id]
	var tier_before := own.tier
	var wb := _ball(s, Vector2i(-3, -1), 1, 0)   # 木 domina 土 (T1: raio 0 → explode NO peão)
	s._explode(wb, Vector2i(-3, 0), 1)
	_check("dominado: −1 tier de carga e stun de 0,20 s",
		tier_before == 2 and own.tier == 1 and absf(_p(s, 1).freeze_until - s.now - Sim.DOM_STUN) < 0.001)

	# Aceleração de carga: aliado que GERA o seu elemento adjacente → tiers ×0,7
	s = _wx([[Vector2i(-3, 0), 0, 1], [Vector2i(-3, 1), 0, 0]])   # 木 gera 火
	s.press(1, "ball")
	_run(s, 0.35)
	var fast: int = (s.balls[_p(s, 1).ball_id] as Ball).tier
	s = _wx([[Vector2i(-3, 0), 0, 1], [Vector2i(3, 1), 0, 3]])
	s.press(1, "ball")
	_run(s, 0.35)
	var slow: int = (s.balls[_p(s, 1).ball_id] as Ball).tier
	_check("生 acelera a carga ×0,7 (T2 em ~0,32 s em vez de 0,45)", fast == 2 and slow == 1)

	# Ressonância: par gerador adjacente → 3 s, +1 hex nas explosões, borda de subida
	s = _wx([[Vector2i(-2, 0), 0, 0], [Vector2i(3, -3), 0, 1], [Vector2i(0, 3), 0, 3]])
	_run(s, 0.05)
	var before := s.resonance_active()
	_p(s, 2).hex = Vector2i(-1, 0)
	var rev := _run(s, 0.05)
	var on := s.resonance_active() and _has(rev, "resonance")
	var bx := Ball.new()
	bx.tier = 1
	bx.element = 4
	bx.wave = true
	bx.owner = Wave.owner_of(4)
	bx.state = Ball.State.ANCHORED
	_p(s, 3).invuln_until = 0.0
	# 水 não domina 金. T1 empurra 2 → pararia em (0,5); com ressonância empurra 3 → abismo
	s._explode(bx, Vector2i(0, 3), 1)
	var pushed: Vector2i = _p(s, 3).hex
	var fell3 := not _p(s, 3).in_play
	rev = _run(s, 3.1)
	var expired := not s.resonance_active() and not _has(rev, "resonance")
	_p(s, 2).hex = Vector2i(2, 2)
	_run(s, 0.1)
	_p(s, 2).hex = Vector2i(-1, 0)
	rev = _run(s, 0.05)
	_check("ressonância 生: ativa no par gerador, +1 hex na explosão, expira em 3 s, só reativa com novo encontro",
		not before and on and expired and _has(rev, "resonance") and fell3,
		"de (0,3) → %s (3 hexes = abismo)" % pushed)

	# Clash aliado em 生: não recua; +1 tier na próxima bola dos dois
	s = _wx([[Vector2i(0, 0), 0, 0], [Vector2i(1, 0), 3, 1]])
	s.press(1, "punch")
	_run(s, 0.10)
	s.press(2, "punch")
	ev = {}
	for e in _run(s, 0.30):
		if e.t == "ally_clash":
			ev = e
	_check("clash aliado em 生: ninguém recua e os dois ganham +1 tier",
		not ev.is_empty() and _p(s, 1).hex == Vector2i(0, 0) and _p(s, 2).hex == Vector2i(1, 0)
		and _p(s, 1).ball_bonus == 1 and _p(s, 2).ball_bonus == 1)

	# 克 quebra rachado: soco ativo numa rachada cujo elemento você domina → buraco
	s = _wx([[Vector2i(0, 0), 0, 0]])
	var target := Vector2i(1, 0)            # anel 1 → elemento 1 (火); 木 não domina 火
	var dom_cell := Vector2i(2, 0)          # anel 2 → 土, que 木 domina
	s.cells[target] = Sim.Cell.CRACKED
	_p(s, 1).hex = Vector2i(1, 0) + Vector2i(0, 0)
	_p(s, 1).hex = Vector2i(1, -1)
	_p(s, 1).facing = 1                     # cunha: (1,0), (2,-1), (0,0)
	s.cells[Vector2i(2, -1)] = Sim.Cell.CRACKED
	s.press(1, "punch")
	_run(s, 0.30)
	_check("克 quebra rachado: soco transforma rachada do elemento dominado em buraco (e só ela)",
		s.cells[Vector2i(2, -1)] == Sim.Cell.HOLE and s.cells[target] == Sim.Cell.CRACKED and Wx.cell_hint(dom_cell) == 2)

	# Ondas: a cada 20 s, elemento cicla, tier escala até T3 e reinicia
	s = Sim.new()
	s.set_wuxing()
	var pw := s.add_pawn(1, false, 0, 0)
	pw.element = 0
	s.start_round()
	pw.invuln_until = 9999.0
	pw.hex = Vector2i.ZERO
	var waves: Array = []
	for i in roundi(100.0 / Sim.DT):
		s.step()
		# Isola o CRONOGRAMA: o terreno se refaz e o peão não perde vida (senão os
		# buracos abertos pelas ondas o derrubam antes da 5ª)
		for c in s.cells:
			s.cells[c] = Sim.Cell.FLOOR
		s.team_lives = Sim.TEAM_LIVES
		pw.lives = Sim.LIVES
		for e in s.take_events():
			if e.t == "wave":
				waves.append([snappedf(s.now, 0.01), e.element, e.tier])
	var gaps_ok := waves.size() == 5
	for i in range(1, waves.size()):
		if absf(waves[i][0] - waves[i - 1][0] - Wave.INTERVAL) > 0.05:
			gaps_ok = false
	var els := waves.map(func(w): return w[1])
	var tiers := waves.map(func(w): return w[2])
	_check("onda: a cada 20 s, 木→火→土→金→水, tier T1→T2→T3→T1→T2",
		gaps_ok and els == [0, 1, 2, 3, 4] and tiers == [1, 2, 3, 1, 2], str(waves))
	_check("vitória: o time que sobrevive às 5 ondas vence o round", s.round_over and s.round_winner == 1 and s.team_wins == 1)

	# Bola de onda não pode ser chutada pelo time
	# (adjacente a ela, o jogador conjura e chuta a PRÓPRIA bola para o outro lado)
	s = _wx([[Vector2i(0, 0), 3, 0]])
	var wv := _ball(s, Vector2i(1, 0), 0, 3)
	wv.state = Ball.State.ANCHORED
	wv.decay_next = s.now + 99.0
	var dir0 := wv.dir
	s.release(1, "ball")
	s.press(1, "ball")
	_run(s, 0.2)
	s.release(1, "ball")
	var mine_kicked := false
	for bb in s.balls.values():
		if not bb.wave and bb.state == Ball.State.TRAVEL:
			mine_kicked = true
	_check("bola de onda não é chutável: só a bola do jogador sai; a da onda fica",
		mine_kicked and wv.state == Ball.State.ANCHORED and wv.dir == dir0 and wv.owner == Wave.owner_of(3))

	# A ilha se cura: onda do elemento X não racha célula do elemento que gera X;
	# explosão do jogador não racha célula do próprio elemento
	s = _wx([[Vector2i(-5, 5), 0, 3]])
	var w1 := _ball(s, Vector2i.ZERO, 0, 1)        # onda 火; quem gera 火 é 木 (anel 0/5)
	s._explode(w1, Vector2i.ZERO, -1)
	var center_floor: bool = s.cells[Vector2i.ZERO] == Sim.Cell.FLOOR
	var w2 := _ball(s, Vector2i(2, 0), 0, 1)       # anel 2 = 土 → racha
	s._explode(w2, Vector2i(2, 0), -1)
	var mine := _ball(s, Vector2i(3, 0), 0, 3, 1, false)   # jogador 金, anel 3 = 金
	s._explode(mine, Vector2i(3, 0), -1)
	_check("terreno: onda não racha a célula do seu gerador; jogador não racha a do próprio elemento",
		center_floor and s.cells[Vector2i(2, 0)] == Sim.Cell.CRACKED and s.cells[Vector2i(3, 0)] == Sim.Cell.FLOOR)

	# Crédito da queda: vai para o ELEMENTO da onda, não para um peer; vidas das duas
	s = _wx([[Vector2i(4, 0), 0, 1]])
	var lives_t := s.team_lives
	var w3 := _ball(s, Vector2i(3, 0), 0, 3)       # 金 (não domina 火); explode NO peão
	s._explode(w3, Vector2i(4, 0), 0)
	_check("crédito: queda por onda credita o elemento (金), nenhum peer; vida sai do time e do jogador",
		s.element_kills.get(3, 0) == 1 and s.kills.get(1, 0) == 0 and _p(s, 1).lives == 1 and s.team_lives == lives_t - 2,
		"time %d → %d, jogador %d" % [lives_t, s.team_lives, _p(s, 1).lives])

	# Derrota: vidas compartilhadas zeram
	s = _wx([[Vector2i(4, 0), 0, 1]])
	s.team_lives = 1
	_p(s, 1).lives = 3
	s._push(_p(s, 1), 0, 2, Wave.owner_of(2))
	s.step()
	_check("derrota: 0 vidas compartilhadas → a ilha vence o round", s.round_over and s.round_winner == 0 and s.island_wins == 1)

	# Arte do wǔxíng
	var orders_ok := true
	for e in 5:
		var steps: int = 6 / Wx.emblem_order(e)
		var rot := {}
		for c in Wx.emblem(e):
			var r: Vector2i = c
			for k in steps:
				r = Grid.rot60(r)
			rot[r] = true
		for c in Wx.emblem(e):
			if not rot.has(c):
				orders_ok = false
		# ordem declarada é a MAIOR: girar por menos não fecha (exceto ordem 6)
		if Wx.emblem_order(e) < 6:
			var rot1 := {}
			for c in Wx.emblem(e):
				rot1[Grid.rot60(c)] = true
			var closes := true
			for c in Wx.emblem(e):
				if not rot1.has(c):
					closes = false
			if closes:
				orders_ok = false
	_check("arte: emblemas com a simetria declarada (木2 火3 土6 金6 水1)", orders_ok)
	var ring_ok := true
	for e in 5:
		var st := Wx.dom_ring(e)
		if st.count(1) != 1 or st.count(2) != 1 or st[Wx.dom(e)] != 1 or st[Wx.dom_by(e)] != 2:
			ring_ok = false
	_check("arte: anel de dominação com exatamente 2 setores acesos (o que domino + quem me domina)", ring_ok)
	var worst := 99.0
	for e in 5:
		var img := Art.element_pawn_image(e)
		var body := img.get_pixel(img.get_width() / 2 + 4, img.get_height() / 2 + 3)
		worst = minf(worst, Art.contrast(body, Art.C_BG))
	_check("arte: corpo dos 5 peões de elemento ≥ 3:1 (lift aplicado)", worst >= 3.0, "pior %.2f:1" % worst)

	# Determinismo do co-op (bots + ondas)
	var h1 := _coop_run()
	var h2 := _coop_run()
	_check("determinismo co-op: 4 bots + ondas (45 s) repetidos dão o mesmo hash", h1 == h2 and h1 != 0, "%d / %d" % [h1, h2])


func _coop_run() -> int:
	var s := Sim.new()
	s.set_wuxing()
	for i in 4:
		var p := s.add_pawn(i + 1, true, i, i)
		p.element = i
	s.start_round()
	var brains := {}
	for pid in s.pawns:
		brains[pid] = Player.BotBrain.new(pid)
	for i in roundi(45.0 / Sim.DT):
		for pid in brains:
			brains[pid].think(s)
		s.step()
		s.take_events()
	return s.state_hash()
