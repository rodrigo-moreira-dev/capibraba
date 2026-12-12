extends SceneTree

## core_mechanics.gd - testes determinísticos do Núcleo Universal (headless).
##
## Uso:
##   godot --headless --path . --script res://tools/test/core_mechanics.gd
##
## Congela os bots, injeta input pelo `test_input` dos jogadores e chama o
## CoreManager direto. Cobre cada linha do §2 e do §3 de
## docs/nucleo_universal.md: escudo-bolha, invulnerabilidade, dash (i-frames e
## stamina), slide, Guard (frente, banco, guard break), Punch (leve/cheio),
## Controle (imunidade), estilhaço, pisão, meditação, perigo (Dano + rebote),
## portal, morte súbita e fim de rodada.
## Saída: uma linha OK/XX por checagem e "=== CORE MECHANICS: OK ===".

const RULES := preload("res://scripts/core/core_rules.gd")

var mgr
var lvl
var p1
var p2
var p3
var fails := 0
var checks := 0


func _initialize() -> void:
	_ms().core_sudden_death_time = 999.0
	change_scene_to_file("res://scenes/levels/core_arena_pontes.tscn")
	for i in 30:
		await process_frame
	mgr = current_scene.get_node("CoreManager")
	lvl = current_scene
	for p in mgr.players():
		p.bot_frozen = true
		# Este teste cobre só o núcleo: tira os itens do arquétipo
		for it in p.items:
			it.queue_free()
		p.items.clear()
		p._reset_stats()
		p.stamina = int(p.stats.stamina_max)
		if p.player_index == 1: p1 = p
		if p.player_index == 2: p2 = p
		if p.player_index == 3: p3 = p
	await _wait(1.3)  # trava do início da rodada

	await _test_shield()
	await _test_dash()
	await _test_guard()
	await _test_guard_bank()
	await _test_punch()
	await _test_control()
	await _test_stomp()
	await _test_meditation()
	await _test_hazard()
	await _test_portal()
	await _test_slide()
	await _test_sudden_death()
	await _test_round_end()

	print("checagens: %d" % checks)
	print("=== CORE MECHANICS: %s ===" % ("OK" if fails == 0 else "FALHOU (%d)" % fails))
	quit(0 if fails == 0 else 1)


# ── Helpers ───────────────────────────────────────────────────────────────────

## Autoloads não são identificadores no script do --script: busca pela árvore.
func _ms() -> Node:
	return root.get_node("MatchSettings")


func _check(ok: bool, label: String, extra := "") -> void:
	checks += 1
	if not ok:
		fails += 1
	print("%s   %s%s" % ["OK" if ok else "XX", label, ("   [" + extra + "]") if extra != "" else ""])


## Espera em tempo de FÍSICA (no headless a física pode atrasar do relógio).
func _wait(t: float) -> void:
	var n := int(ceil(t * Engine.physics_ticks_per_second))
	for i in n:
		await physics_frame


func _frames(n: int) -> void:
	for i in n:
		await physics_frame


## Põe dois jogadores lado a lado no chão de baixo (centro do mapa).
func _place_pair(a, b, gap := 8.0) -> void:
	a.global_position = Vector2(150, 147.5)
	b.global_position = Vector2(150 + gap, 147.5)
	a.velocity = Vector2.ZERO
	b.velocity = Vector2.ZERO
	a.facing = 1.0
	b.facing = -1.0
	await _frames(4)


## Volta tudo ao estado de rodada (escudos cheios, sem Controle, vivos).
func _reset_all() -> void:
	mgr._invuln_until.clear()
	mgr._immune_until.clear()
	mgr._ctl_until.clear()
	mgr._ctl_kind.clear()
	mgr._windows.clear()
	mgr._hazard_cd.clear()
	for p in mgr.players():
		p.test_input = null
		mgr._alive[p.player_index] = true
		mgr._shield[p.player_index] = true
		p.round_reset(p.global_position, 0.0)
		p._marker_t = 0.0
	await _frames(2)


func _dano(origin: Vector2, attacker := 1) -> Dictionary:
	return RULES.hit({"dano": true, "origin": origin, "attacker": attacker, "source": "teste"})


# ── Testes ────────────────────────────────────────────────────────────────────

func _test_shield() -> void:
	await _reset_all()
	await _place_pair(p1, p2)
	var r1: String = mgr.resolve_hit(2, _dano(p1.global_position))
	_check(r1 == "broke" and not mgr.has_shield(2) and not p2.has_shield, "Dano com escudo: quebra o escudo", r1)
	var r2: String = mgr.resolve_hit(2, _dano(p1.global_position))
	_check(r2 == "invuln", "0,3 s de invulnerabilidade depois da quebra", r2)
	await _wait(RULES.BREAK_INVULN + 0.05)
	var r3: String = mgr.resolve_hit(2, _dano(p1.global_position))
	_check(r3 == "killed" and not p2.is_alive(), "Sem escudo, o próximo Dano mata", r3)


func _test_dash() -> void:
	await _reset_all()
	await _place_pair(p1, p2, 30.0)
	var s0: int = p1.stamina
	_check(s0 == RULES.STAMINA_CHARGES, "Stamina começa com 2 cargas", str(s0))
	p1.test_input = {"dash": true, "x": 1.0}
	await _frames(2)
	p1.test_input = {}
	_check(p1.is_dashing() and p1.stamina == s0 - 1, "Dash gasta 1 carga", "st=%d" % p1.stamina)
	var r: String = mgr.resolve_hit(1, _dano(p2.global_position, 2))
	_check(r == "dodged", "Dash tem i-frames (golpe não pega)", r)
	await _wait(0.35)
	p1.test_input = {"dash": true, "x": -1.0}
	await _frames(2)
	p1.test_input = {}
	await _wait(0.35)
	_check(p1.stamina == 0, "Segundo dash zera a stamina", str(p1.stamina))
	p1.test_input = {"dash": true}
	await _frames(2)
	p1.test_input = {}
	_check(not p1.is_dashing(), "Sem stamina, sem dash")
	p1.global_position = Vector2(150, 147.5)
	p1.velocity = Vector2.ZERO
	await _wait(RULES.STAMINA_REGEN + 0.15)
	_check(p1.stamina >= 1, "Recupera 1 carga a cada 4 s", str(p1.stamina))


func _test_guard() -> void:
	await _reset_all()
	await _place_pair(p1, p2)
	p2.test_input = {"guard_held": true}  # p2 já olha para p1
	await _frames(3)
	_check(p2.guarding, "Segurar I = Guard")
	var r: String = mgr.resolve_hit(2, _dano(p1.global_position))
	_check(r == "blocked" and mgr.has_shield(2), "Guard bloqueia Dano de frente", r)
	await _wait(0.4)
	var behind: Vector2 = p2.global_position + Vector2(10, 0)
	var r2: String = mgr.resolve_hit(2, _dano(behind, 3))
	_check(r2 == "broke", "Guard não cobre as costas", r2)
	p2.test_input = {}


func _test_guard_bank() -> void:
	await _reset_all()
	await _place_pair(p1, p2)
	p2.test_input = {"guard_held": true}
	await _frames(3)
	var red0: float = p2.guard_reduce()
	await _wait(1.6)
	var red1: float = p2.guard_reduce()
	_check(red1 < red0, "Guard perde eficácia segurando", "%.2f → %.2f" % [red0, red1])
	var waited := 0.0
	while p2.guarding and waited < 3.0:
		await _frames(1)
		waited += 1.0 / Engine.physics_ticks_per_second
	_check(not p2.guarding and p2.guard_bank <= 0.01, "Banco vazio = guard break (drena cada vez mais rápido)", "%.2f s, bank=%.2f" % [1.6 + waited, p2.guard_bank])
	await _wait(0.8)
	_check(not p2.guarding, "Guard break: 1 s sem Guard mesmo segurando")
	await _wait(0.3)
	_check(p2.guarding, "Depois de 1 s o Guard volta")
	p2.test_input = {}


func _test_punch() -> void:
	await _reset_all()
	await _place_pair(p1, p2)
	p1.test_input = {"punch_held": true, "x": 1.0}
	await _frames(4)
	_check(p1.charge > 0.0 and p1.charge < 1.0, "Segurar U carrega o Punch", "%.2f" % p1.charge)
	p1.test_input = {"punch_held": false}
	await _frames(3)
	if p2.velocity.x <= 20.0:
		print("   dbg: live=%s alive=%s st1=%d cd=%.2f pt=%.2f p1=%s p2=%s" % [mgr._round_live, mgr._alive, p1.state, p1._punch_cd, p1._punch_t, p1.global_position, p2.global_position])
	_check(mgr.has_shield(2) and p2.ctl == "", "Punch leve: só empurra (nunca é Dano)")
	_check(p2.velocity.x > 20.0, "Punch leve empurra", "vx=%.0f" % p2.velocity.x)
	await _reset_all()
	await _place_pair(p1, p2)
	p1.test_input = {"punch_held": true}  # parado, mirando para frente
	await _wait(RULES.PUNCH_CHARGE_FULL + 0.1)
	_check(p1.charge >= 1.0, "Carga cheia em 0,6 s")
	p1.test_input = {"punch_held": false}
	await _frames(3)
	_check(mgr.has_shield(2) and mgr.is_controlled(2, "stun"), "Punch cheio: empurra e atordoa, sem Dano")


func _test_control() -> void:
	await _reset_all()
	await _place_pair(p1, p2)
	var stun := RULES.hit({"ctl": "stun", "ctl_t": 0.5, "origin": p1.global_position, "attacker": 1})
	mgr.resolve_hit(2, stun)
	await _frames(2)
	_check(mgr.is_controlled(2, "stun") and p2.state == p2.St.STUN, "Controle: stun aplica")
	await _wait(0.6)
	_check(not mgr.is_controlled(2), "Stun acaba no tempo")
	mgr.resolve_hit(2, stun.duplicate())
	_check(not mgr.is_controlled(2), "Imunidade a Controle de 1 s depois do Controle")
	await _wait(1.0)
	mgr.resolve_hit(2, RULES.hit({"ctl": "freeze", "ctl_t": 0.7, "origin": p1.global_position, "attacker": 1}))
	await _frames(2)
	_check(mgr.is_controlled(2, "freeze"), "Congelar aplica")
	var r: String = mgr.resolve_hit(2, RULES.hit({"push": Vector2(120, -40), "origin": p1.global_position, "attacker": 1}))
	_check(r == "broke", "Estilhaço: congelado + empurrão = Dano", r)


func _test_stomp() -> void:
	await _reset_all()
	mgr._immune_until.clear()
	p2.global_position = Vector2(150, 147.5)
	p2.velocity = Vector2.ZERO
	await _frames(3)
	p1.global_position = Vector2(150, 132)
	p1.velocity = Vector2(0, 120)
	await _wait(0.25)
	_check(mgr.is_controlled(2, "stun") and mgr.has_shield(2), "Pisão: stun de 0,7 s, sem Dano")


func _test_meditation() -> void:
	await _reset_all()
	await _place_pair(p1, p2, 30.0)
	mgr.resolve_hit(2, _dano(p1.global_position))
	await _wait(0.4)
	_check(not mgr.has_shield(2), "Sem escudo antes de meditar")
	await _wait(RULES.MEDITATE_TIME + 0.4)
	_check(mgr.has_shield(2) and p2.has_shield, "Parado 3 s no chão: escudo regenera")
	mgr.resolve_hit(2, _dano(p1.global_position))
	await _wait(1.5)
	mgr.resolve_hit(2, RULES.hit({"ctl": "stun", "ctl_t": 0.5, "origin": p1.global_position, "attacker": 1}))
	await _wait(1.8)
	_check(not mgr.has_shield(2), "Controle interrompe a meditação")
	await _wait(2.0)
	_check(mgr.has_shield(2), "Recomeça e completa depois da interrupção")


func _test_hazard() -> void:
	await _reset_all()
	p2.global_position = Vector2(80, 182)  # dentro da faixa de baixo (fosso)
	p2.velocity = Vector2.ZERO
	await _frames(3)
	_check(not mgr.has_shield(2), "Perigo do mapa é Dano (quebra o escudo)")
	_check(p2.velocity.y < -100.0 or p2.global_position.y < 178.0, "Perigo devolve para dentro (rebote)", "vy=%.0f" % p2.velocity.y)
	await _wait(RULES.HAZARD_CD + 0.1)
	p2.global_position = Vector2(80, 182)
	p2.velocity = Vector2.ZERO
	await _frames(3)
	_check(not p2.is_alive(), "Perigo sem escudo mata")


func _test_portal() -> void:
	await _reset_all()
	p1.global_position = Vector2(318, 100)
	p1.velocity = Vector2.ZERO
	p1.test_input = {"x": 1.0}
	await _wait(0.2)
	p1.test_input = {}
	_check(p1.global_position.x < 40.0, "Mapa horizontal: borda lateral é portal", "x=%.1f" % p1.global_position.x)
	_check(lvl.in_hazard(Vector2(100, 2)) and not lvl.in_hazard(Vector2(2, 100)), "Mapa horizontal: perigo só em cima/embaixo")


func _test_slide() -> void:
	await _reset_all()
	await _place_pair(p1, p2, 30.0)
	p1.global_position = Vector2(130, 147.5)
	await _frames(3)
	p1.test_input = {"dash": true, "x": 1.0}
	await _frames(2)
	p1.test_input = {"x": 1.0, "y": 1.0}
	await _wait(0.2)
	_check(p1.state == p1.St.SLIDE, "Baixo no fim do dash = slide", "st=%d" % p1.state)
	p1.test_input = {}


func _test_sudden_death() -> void:
	await _reset_all()
	_ms().core_sudden_death_time = 30.0
	mgr._round_time = 29.8
	await _wait(0.4)
	_check(mgr.sudden_death, "Morte súbita aos 30 s")
	await _wait(RULES.HAZARD_GROW_EVERY + 0.2)
	_check(mgr.hazard_extra >= RULES.TILE and lvl.hazard_thickness() > RULES.HAZARD_BAND, "Na morte súbita a faixa de perigo cresce", "extra=%.0f" % mgr.hazard_extra)
	await _place_pair(p1, p2, 30.0)
	mgr.resolve_hit(2, _dano(p1.global_position))
	await _wait(RULES.MEDITATE_TIME + 0.5)
	_check(not mgr.has_shield(2), "Na morte súbita a meditação desliga")
	_ms().core_sudden_death_time = 999.0


func _test_round_end() -> void:
	var w0: int = mgr._wins.get(1, 0)
	for p in mgr.players():
		if p.player_index != 1 and mgr.is_alive(p.player_index):
			mgr._kill(p.player_index, 1, Vector2.RIGHT)
	await _wait(RULES.ROUND_END_DELAY + 0.3)
	_check(mgr._wins.get(1, 0) == w0 + 1, "Último de pé vence a rodada")
	_check(mgr._target_wins == 2, "Melhor-de-3 por padrão")
