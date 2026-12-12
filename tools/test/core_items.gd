extends SceneTree

## core_items.gd - testes dos itens do Núcleo Universal (headless).
##
## Uso:
##   godot --headless --path . --script res://tools/test/core_items.gd
##
## Equipa os jogadores com os itens de cada arquétipo, congela os bots, injeta
## input pelo `test_input` e confere o que o host decidiu. Cada arquétipo tem a
## sua seção (docs/nucleo_universal.md §8). Saída: uma linha OK/XX por checagem
## e "=== CORE ITEMS: OK ===".

const RULES := preload("res://scripts/core/core_rules.gd")

const FLOOR_Y := 147.5

var mgr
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
	for p in mgr.players():
		p.bot_frozen = true
		if p.player_index == 1: p1 = p
		if p.player_index == 2: p2 = p
		if p.player_index == 3: p3 = p
	await _wait(1.3)

	await _test_ninja()
	await _test_demonio()
	await _test_tanque()
	await _test_rushdown()
	await _test_controle()
	await _test_mobilidade()
	await _test_armadilheiro()
	await _test_suporte()

	print("checagens: %d" % checks)
	print("=== CORE ITEMS: %s ===" % ("OK" if fails == 0 else "FALHOU (%d)" % fails))
	quit(0 if fails == 0 else 1)


# ── Helpers ───────────────────────────────────────────────────────────────────

func _ms() -> Node:
	return root.get_node("MatchSettings")


func _check(ok: bool, label: String, extra := "") -> void:
	checks += 1
	if not ok:
		fails += 1
	print("%s   %s%s" % ["OK" if ok else "XX", label, ("   [" + extra + "]") if extra != "" else ""])


func _wait(t: float) -> void:
	var n := int(ceil(t * Engine.physics_ticks_per_second))
	for i in n:
		await physics_frame


func _frames(n: int) -> void:
	for i in n:
		await physics_frame


## Troca os itens de um jogador (como se o loadout fosse este).
func _equip(p, item_ids: Array) -> void:
	for it in p.items:
		p.remove_child(it)
		it.free()
	p.items.clear()
	for item_id in item_ids:
		var it: Node = mgr.item_script(str(item_id)).new()
		it.name = "Item_" + str(item_id)
		it.setup(p)
		p.add_child(it)
		p.items.append(it)
	p._reset_stats()
	p.stamina = int(p.stats.stamina_max)
	for it in p.items:
		it.host_round_start()


func _place(p, x: float, facing: float) -> void:
	p.global_position = Vector2(x, FLOOR_Y)
	p.velocity = Vector2.ZERO
	p.facing = facing


## Estado de rodada limpo; p3 sai do caminho (plataforma da esquerda).
func _reset_all() -> void:
	for id in mgr._projs.keys():
		var pr = mgr.get_projectile(id)
		if pr:
			pr.queue_free()
	mgr._projs.clear()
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
		for it in p.items:
			it.host_round_start()
	_place(p3, 20.0, 1.0)
	await _frames(2)


## Aperta um botão por 1 frame.
func _tap(p, key: String, extra := {}) -> void:
	var inp := {key: true, key + "_held": true}
	inp.merge(extra, true)
	p.test_input = inp
	await _frames(1)
	p.test_input = {}


# ═══════════════════════════════════════════════════════════════════════════════
# 1 · NINJA
# ═══════════════════════════════════════════════════════════════════════════════

func _test_ninja() -> void:
	print("— Ninja —")
	_equip(p1, ["armas_ninja", "botas_ninja", "jutsus_ninja"])
	_equip(p2, ["armas_ninja", "botas_ninja", "jutsus_ninja"])

	# Botas: 3 cargas, escalada, slide +50%
	_check(int(p1.stats.stamina_max) == 3 and p1.stamina == 3, "Botas: 3 cargas de stamina", str(p1.stamina))
	_check(p1.stats.can_climb and is_equal_approx(float(p1.stats.slide_mult), 1.5), "Botas: escalada e slide +50%")

	# Kunai: Dano + empurrão (wind-up 80 ms + 60 ms no host)
	await _reset_all()
	_place(p1, 150.0, 1.0)
	_place(p2, 158.0, -1.0)
	await _frames(3)
	await _tap(p1, "attack")
	_check(mgr.has_shield(2), "Kunai: wind-up antes do golpe (ainda não acertou)")
	await _wait(0.25)
	_check(not mgr.has_shield(2), "Kunai: quebra o escudo")
	_check(p2.velocity.x > 20.0 or p2.global_position.x > 159.0, "Kunai: empurra", "vx=%.0f" % p2.velocity.x)

	# Parry: duas kunais de frente ao mesmo tempo
	await _reset_all()
	_place(p1, 150.0, 1.0)
	_place(p2, 158.0, -1.0)
	await _frames(3)
	p1.test_input = {"attack": true, "attack_held": true}
	p2.test_input = {"attack": true, "attack_held": true}
	await _frames(1)
	p1.test_input = {}
	p2.test_input = {}
	await _wait(0.3)
	_check(mgr.has_shield(1) and mgr.has_shield(2), "Parry: duas kunais de frente, ninguém perde escudo")
	_check(p1.global_position.x < 149.0 and p2.global_position.x > 159.0, "Parry: os dois são empurrados",
		"%.0f / %.0f" % [p1.global_position.x, p2.global_position.x])

	# Shuriken: Dano à distância, estoque
	await _reset_all()
	_place(p1, 134.0, 1.0)
	_place(p2, 180.0, -1.0)
	await _frames(3)
	var armas = p1.get_item("armas_ninja")
	_check(armas.stock == 2, "Shuriken: 2 por rodada", str(armas.stock))
	await _tap(p1, "utility", {"x": 1.0})
	await _wait(0.4)
	_check(not mgr.has_shield(2), "Shuriken: é Dano (quebra o escudo)")
	_check(armas.stock == 1, "Shuriken: gasta 1 do estoque", str(armas.stock))

	# Shuriken cravada é recolhida (máx. 3)
	await _reset_all()
	_place(p1, 150.0, 1.0)
	_place(p2, 184.0, -1.0)
	armas.stock = 1
	var id: int = mgr.spawn_projectile(1, "armas_ninja", Vector2(160, 140), Vector2.ZERO, {"stick": true, "collect": true, "life": 9.0})
	var pr = mgr.get_projectile(id)
	pr.set_state(1, Vector2(156, 146), Vector2.ZERO)
	await _wait(0.1)
	_check(mgr.get_projectile(id) == null and armas.stock == 2, "Shuriken cravada: tocar recolhe (+1)", str(armas.stock))

	# Kawarimi: janela anula o golpe e reaparece atrás do atacante
	await _reset_all()
	_place(p1, 150.0, 1.0)
	_place(p2, 158.0, -1.0)
	await _frames(3)
	var jutsus = p2.get_item("jutsus_ninja")
	await _tap(p2, "defense")
	var r: String = mgr.resolve_hit(2, RULES.hit({"dano": true, "origin": p1.global_position, "attacker": 1, "melee": true}))
	await _frames(3)
	_check(r == "windowed" and mgr.has_shield(2), "Kawarimi: golpe na janela é anulado", r)
	_check(p2.global_position.x < p1.global_position.x, "Kawarimi: reaparece atrás do atacante",
		"p1=%.0f p2=%.0f" % [p1.global_position.x, p2.global_position.x])
	_check(jutsus.charges == 2, "Kawarimi: gasta 1 de 3 cargas", str(jutsus.charges))
	await _tap(p2, "defense")
	await _wait(0.4)
	var r2: String = mgr.resolve_hit(2, RULES.hit({"dano": true, "origin": p1.global_position, "attacker": 1, "melee": true}))
	_check(jutsus.charges == 1 and r2 == "broke", "Kawarimi: errar a janela gasta a carga", "%d %s" % [jutsus.charges, r2])

	# Invisibilidade: baixo parado 2 s → invisível; atacar revela
	await _reset_all()
	_place(p2, 158.0, -1.0)
	await _frames(3)
	p2.test_input = {"y": 1.0}
	await _wait(1.0)
	_check(not p2.invisible, "Invisibilidade: ainda visível com 1 s de gesto")
	await _wait(1.15)
	_check(p2.invisible, "Invisibilidade: 2 s abaixado parado = invisível")
	p2.test_input = {}
	await _tap(p2, "attack")
	_check(not p2.invisible, "Invisibilidade: atacar revela")
	p2.test_input = {"y": 1.0}
	await _wait(2.15)
	p2.test_input = {}
	await _wait(3.1)
	_check(not p2.invisible, "Invisibilidade: dura 3 s")


# ═══════════════════════════════════════════════════════════════════════════════
# 3 · DEMÔNIO (Zoner)
# ═══════════════════════════════════════════════════════════════════════════════

func _test_demonio() -> void:
	print("— Demônio —")
	_equip(p1, ["bola_de_fogo", "selo", "espelho"])
	_equip(p2, [])

	# Bola de fogo cheia: Dano, 1 stamina, recuo
	await _reset_all()
	_place(p1, 134.0, 1.0)
	_place(p2, 184.0, -1.0)
	await _frames(3)
	p1.test_input = {"attack_held": true}
	await _wait(1.05)
	_check(p1.item_state & 15 == 15, "Bola de fogo: orbe cresce até a carga cheia (aviso)", str(p1.item_state & 15))
	p1.test_input = {"attack_rel": true}
	await _frames(1)
	p1.test_input = {}
	_check(p1.stamina == 1, "Bola de fogo: tiro cheio custa 1 stamina", str(p1.stamina))
	_check(p1.velocity.x < -50.0, "Bola de fogo: Recuo (desliza para trás)", "vx=%.0f" % p1.velocity.x)
	await _wait(0.5)
	_check(not mgr.has_shield(2), "Bola de fogo: carga cheia é Dano")

	# Bola de fogo parcial: só empurra
	await _reset_all()
	_place(p1, 134.0, 1.0)
	_place(p2, 184.0, -1.0)
	await _frames(3)
	p1.test_input = {"attack_held": true}
	await _wait(0.45)
	p1.test_input = {"attack_rel": true}
	await _frames(1)
	p1.test_input = {}
	var x0: float = p2.global_position.x
	await _wait(0.45)
	_check(mgr.has_shield(2), "Bola de fogo: carga parcial não é Dano")
	_check(p2.global_position.x > x0 + 1.0, "Bola de fogo: carga parcial empurra", "%.1f → %.1f" % [x0, p2.global_position.x])

	# Bola de fogo: soltar antes de 0,2 s não dispara
	await _reset_all()
	_place(p1, 134.0, 1.0)
	await _frames(3)
	p1.test_input = {"attack_held": true}
	await _wait(0.1)
	p1.test_input = {"attack_rel": true}
	await _frames(2)
	p1.test_input = {}
	_check(mgr.projectiles_of(1).is_empty(), "Bola de fogo: menos de 0,2 s não dispara")

	# Selo: troca de lugar com quem tocar
	await _reset_all()
	_place(p1, 134.0, 1.0)
	_place(p2, 184.0, -1.0)
	await _frames(3)
	var a0: Vector2 = p1.global_position
	var b0: Vector2 = p2.global_position
	await _tap(p1, "utility", {"x": 1.0})
	await _wait(0.6)
	_check(p1.global_position.distance_to(b0) < 6.0 and p2.global_position.distance_to(a0) < 6.0,
		"Selo: Troca de lugar com o rival tocado",
		"p1=%s p2=%s" % [p1.global_position, p2.global_position])

	# Selo: 2ª pressão teleporta até ele
	await _reset_all()
	_place(p1, 150.0, -1.0)
	_place(p2, 184.0, -1.0)
	await _frames(3)
	await _tap(p1, "utility", {"x": -1.0})
	await _wait(0.3)
	var seals: Array = mgr.projectiles_of(1, "selo")
	_check(seals.size() == 1, "Selo: lançado")
	var spos: Vector2 = seals[0].position if seals.size() == 1 else Vector2.ZERO
	await _tap(p1, "utility")
	await _frames(2)
	_check(seals.size() == 1 and p1.global_position.distance_to(spos) < 14.0 and mgr.projectiles_of(1, "selo").is_empty(),
		"Selo: 2ª pressão teleporta até o selo", "p1=%s selo=%s" % [p1.global_position, spos])

	# Espelho: reflete o projétil e marca quem lançou (Olho)
	await _reset_all()
	_equip(p2, ["armas_ninja"])
	_place(p1, 184.0, -1.0)
	_place(p2, 134.0, 1.0)
	await _frames(3)
	await _tap(p2, "utility", {"x": 1.0})
	await _wait(0.08)
	await _tap(p1, "defense")
	await _wait(0.5)
	_check(mgr.has_shield(1), "Espelho: o projétil não acerta o Demônio")
	_check(not mgr.has_shield(2), "Espelho: o projétil refletido acerta quem lançou")
	_check(p2.marked_t > 0.0, "Espelho: Olho marca quem lançou", "%.2f" % p2.marked_t)

	# Espelho: anula um golpe corpo a corpo; errar gasta a recarga
	await _reset_all()
	_place(p1, 150.0, 1.0)
	_place(p2, 158.0, -1.0)
	await _frames(3)
	await _tap(p1, "defense")
	var r: String = mgr.resolve_hit(1, RULES.hit({"dano": true, "origin": p2.global_position, "attacker": 2, "melee": true}))
	_check(r == "windowed", "Espelho: anula golpe corpo a corpo na janela", r)
	await _wait(0.4)
	await _tap(p1, "defense")
	var r2: String = mgr.resolve_hit(1, RULES.hit({"dano": true, "origin": p2.global_position, "attacker": 2, "melee": true}))
	_check(r2 == "broke", "Espelho: recarga de 8 s (não abre de novo)", r2)


# ═══════════════════════════════════════════════════════════════════════════════
# 4 · TANQUE
# ═══════════════════════════════════════════════════════════════════════════════

func _test_tanque() -> void:
	print("— Tanque —")
	_equip(p1, ["martelo", "brado", "couraca"])
	_equip(p2, [])
	_check(is_equal_approx(float(p1.stats.push_mult), 0.6), "Couraça: Peso (−40% de empurrão)")

	# Martelo: aviso de 0,5 s, Dano em área à frente, Tremor em quem está no chão
	await _reset_all()
	_place(p1, 150.0, 1.0)
	_place(p2, 159.0, -1.0)
	_place(p3, 136.0, 1.0)
	await _frames(3)
	await _tap(p1, "attack")
	await _wait(0.3)
	_check(mgr.has_shield(2) and p1.item_state & 16 != 0, "Martelo: aviso de 0,5 s (martelo erguido)")
	await _wait(0.35)
	_check(not mgr.has_shield(2), "Martelo: golpe em área é Dano")
	_check(mgr.is_controlled(3, "stun") or mgr._immune_until.get(3, 0.0) > 0.0, "Martelo: Tremor atordoa quem está no chão perto")

	# Queda pesada: no ar desce rápido e acerta no pouso
	await _reset_all()
	_place(p2, 156.0, -1.0)
	p1.global_position = Vector2(152, 118)
	p1.velocity = Vector2.ZERO
	await _frames(2)
	await _tap(p1, "attack")
	await _wait(0.4)
	_check(not mgr.has_shield(2), "Martelo: Queda pesada acerta no pouso")

	# Brado: empurrão em área, sem Dano
	await _reset_all()
	_place(p1, 150.0, 1.0)
	_place(p2, 158.0, -1.0)
	await _frames(3)
	await _tap(p1, "utility")
	await _wait(0.1)
	_check(mgr.has_shield(2) and p2.global_position.x > 159.0, "Brado: empurra em área (sem Dano)", "x=%.1f" % p2.global_position.x)

	# Firmeza: empurrão não zera a meditação do Tanque
	await _reset_all()
	_place(p1, 150.0, 1.0)
	await _frames(3)
	mgr._shield[1] = false
	p1.set_shield(false, false)
	await _wait(1.6)
	mgr.resolve_hit(1, RULES.hit({"push": Vector2(120, 0), "origin": Vector2(140, 147.5), "attacker": 3}))
	var prog: float = mgr.meditate_progress(1)
	_check(prog > 0.4, "Firmeza: empurrão só pausa a meditação", "%.2f" % prog)
	await _wait(2.0)
	_check(mgr.has_shield(1), "Firmeza: a meditação termina sem recomeçar")

	# Couraça: janela 360° anula Dano e atordoa o atacante corpo a corpo
	await _reset_all()
	_place(p1, 150.0, 1.0)
	_place(p2, 142.0, 1.0)  # atacando pelas costas
	await _frames(3)
	await _tap(p1, "defense")
	var r: String = mgr.resolve_hit(1, RULES.hit({"dano": true, "origin": p2.global_position, "attacker": 2, "melee": true}))
	_check(r == "windowed" and mgr.has_shield(1), "Couraça: bloqueio em 360° anula o Dano", r)
	_check(mgr.is_controlled(2, "stun"), "Couraça: o atacante corpo a corpo fica atordoado")


# ═══════════════════════════════════════════════════════════════════════════════
# 2 · RUSHDOWN
# ═══════════════════════════════════════════════════════════════════════════════

func _test_rushdown() -> void:
	print("— Rushdown —")
	_equip(p1, ["luvas_impacto", "botas_investida", "colar_furia"])
	_equip(p2, [])

	# Combo de 3: o 3º é Dano se os dois primeiros conectaram; Ímpeto
	await _reset_all()
	_place(p1, 150.0, 1.0)
	await _frames(3)
	p1.stamina = 0
	for n in 3:
		_place(p2, 157.0, -1.0)
		await _frames(1)
		await _tap(p1, "attack")
		await _wait(0.18)
		if n < 2:
			_check(mgr.has_shield(2), "Combo: o %dº golpe só empurra" % (n + 1))
	_check(not mgr.has_shield(2), "Combo: o 3º golpe é Dano (1º e 2º conectaram)")
	_check(p1.stamina >= 1, "Ímpeto: +1 stamina no combo completo", str(p1.stamina))

	# Errar: recuperação de 0,4 s e o combo recomeça (o próximo não é Dano)
	await _reset_all()
	_place(p1, 150.0, 1.0)
	await _frames(3)
	_place(p2, 157.0, -1.0)
	await _tap(p1, "attack")
	await _wait(0.18)
	_place(p2, 184.0, -1.0)
	await _tap(p1, "attack")
	await _wait(0.1)
	_check(p1._locked > 0.0, "Combo: errar dá 0,4 s de recuperação")
	await _wait(0.5)
	_place(p2, 157.0, -1.0)
	await _tap(p1, "attack")
	await _wait(0.2)
	_check(mgr.has_shield(2), "Combo: depois do erro recomeça no 1º (sem Dano)")

	# Investida: o dash empurra quem atravessa; quem está no Guard não
	await _reset_all()
	_place(p1, 140.0, 1.0)
	_place(p2, 160.0, -1.0)
	await _frames(3)
	await _tap(p1, "dash", {"x": 1.0})
	await _wait(0.25)
	_check(p2.global_position.x > 161.0 and mgr.has_shield(2), "Investida: empurra quem atravessa", "x=%.1f" % p2.global_position.x)
	await _reset_all()
	_place(p1, 140.0, 1.0)
	_place(p2, 160.0, -1.0)
	p2.test_input = {"guard_held": true}
	await _frames(3)
	await _tap(p1, "dash", {"x": 1.0})
	await _wait(0.25)
	_check(absf(p2.global_position.x - 160.0) < 1.0, "Investida: não afeta quem está no Guard", "x=%.1f" % p2.global_position.x)
	p2.test_input = {}

	# Corrida: 1 s correndo no chão → velocidade máxima → combo começa no 2º
	await _reset_all()
	_place(p1, 130.0, 1.0)
	_place(p2, 20.0, 1.0)
	await _frames(3)
	var boots = p1.get_item("botas_investida")
	p1.test_input = {"x": 1.0}
	await _wait(0.55)
	_check(not boots.at_speed, "Corrida: ainda não está na velocidade máxima com 0,5 s")
	# Volta para o começo da plataforma sem parar (a velocidade se mantém)
	p1.global_position.x = 130.0
	await _wait(0.6)
	_check(boots.at_speed and p1.item_state & 64 != 0, "Corrida: 1 s correndo = velocidade máxima (rastro)")
	# Golpeia ainda correndo (parar perde a Corrida)
	p2.global_position = p1.global_position + Vector2(7, 0)
	p2.velocity = Vector2.ZERO
	await _tap(p1, "attack", {"x": 1.0})
	p1.test_input = {}
	await _wait(0.12)
	var luvas = p1.get_item("luvas_impacto")
	_check(luvas._next == 3, "Corrida: o combo começa no 2º golpe", str(luvas._next))

	# Contra-ataque: janela anula e empurra o atacante; Sangue Quente
	await _reset_all()
	_place(p1, 150.0, 1.0)
	_place(p2, 158.0, -1.0)
	await _frames(3)
	await _tap(p1, "defense")
	var r: String = mgr.resolve_hit(1, RULES.hit({"dano": true, "origin": p2.global_position, "attacker": 2, "melee": true}))
	await _frames(2)
	_check(r == "windowed" and p2.velocity.x > 100.0, "Contra-ataque: anula e empurra o atacante", "%s vx=%.0f" % [r, p2.velocity.x])
	await _wait(0.4)
	mgr.resolve_hit(1, RULES.hit({"dano": true, "origin": p2.global_position, "attacker": 2}))
	await _frames(2)
	_check(is_equal_approx(float(p1.stats.speed_mult), 1.2) and is_equal_approx(float(p1.stats.stamina_regen), 3.0),
		"Sangue Quente: sem escudo, +20% de velocidade e stamina a cada 3 s")


# ═══════════════════════════════════════════════════════════════════════════════
# 8 · CONTROLE
# ═══════════════════════════════════════════════════════════════════════════════

func _test_controle() -> void:
	print("— Controle —")
	_equip(p1, ["cetro_gelo", "onda_choque", "aura_lenta"])
	_equip(p2, [])

	# Cetro: projétil lento que congela (sem Dano); Estilhaço
	await _reset_all()
	_place(p1, 134.0, 1.0)
	_place(p2, 184.0, -1.0)
	await _frames(3)
	await _tap(p1, "attack", {"x": 1.0})
	await _wait(0.3)
	_check(not mgr.is_controlled(2, "freeze"), "Cetro: projétil lento (ainda não chegou)")
	await _wait(0.4)
	_check(mgr.is_controlled(2, "freeze") and mgr.has_shield(2), "Cetro: congela sem Dano")
	var r: String = mgr.resolve_hit(2, RULES.hit({"push": Vector2(-100, 0), "origin": p1.global_position, "attacker": 1}))
	_check(r == "broke", "Estilhaço: congelado + empurrão = perde o escudo", r)

	# Onda de Choque: aviso de 0,2 s, empurrão forte em cone
	await _reset_all()
	_place(p1, 150.0, 1.0)
	_place(p2, 164.0, -1.0)
	await _frames(3)
	await _tap(p1, "utility", {"x": 1.0})
	await _wait(0.1)
	_check(p1.item_state & 128 != 0 and absf(p2.velocity.x) < 1.0, "Onda: aviso de 0,2 s (cone desenhado)")
	await _wait(0.2)
	_check(p2.global_position.x > 166.0 and mgr.has_shield(2), "Onda: empurrão forte (sem Dano)", "x=%.1f" % p2.global_position.x)

	# Impacto: empurrado contra a parede = stun de 0,5 s
	await _reset_all()
	p1.global_position = Vector2(30, 83.5)
	p1.facing = -1.0
	p2.global_position = Vector2(14, 83.5)
	p2.facing = 1.0
	p1.velocity = Vector2.ZERO
	p2.velocity = Vector2.ZERO
	await _frames(3)
	await _tap(p1, "utility", {"x": -1.0})
	await _wait(0.3)
	_check(mgr.is_controlled(2, "stun") or mgr._immune_until.get(2, 0.0) > 0.0, "Onda: Impacto (contra a parede) atordoa")

	# Aura Lenta: inimigo perto fica 20% mais lento
	await _reset_all()
	_place(p1, 150.0, 1.0)
	_place(p2, 160.0, -1.0)
	await _frames(2)
	_check(is_equal_approx(p2.speed_mult(), 0.8), "Aura Lenta: inimigo a 2 tiles fica 20% mais lento", "%.2f" % p2.speed_mult())
	_place(p2, 184.0, -1.0)
	await _frames(2)
	_check(is_equal_approx(p2.speed_mult(), 1.0), "Aura Lenta: longe, velocidade normal")

	# Estase: projéteis no raio param e caem
	await _reset_all()
	_equip(p2, ["armas_ninja"])
	_place(p1, 184.0, -1.0)
	_place(p2, 134.0, 1.0)
	await _frames(3)
	await _tap(p2, "utility", {"x": 1.0})
	await _wait(0.08)
	await _tap(p1, "defense")
	await _wait(0.4)
	_check(mgr.has_shield(1) and mgr.projectiles_of(2).is_empty(), "Estase: o projétil para e cai")
	_equip(p2, [])


## Zera as recargas de um jogador (cliente e host) para encadear testes.
func _ready_items(p) -> void:
	for it in p.items:
		it.cooldown = 0.0
		it.host_cd = 0.0


# ═══════════════════════════════════════════════════════════════════════════════
# 7 · MOBILIDADE
# ═══════════════════════════════════════════════════════════════════════════════

func _test_mobilidade() -> void:
	print("— Mobilidade —")
	_equip(p1, ["asas", "salto_duplo", "gancho"])
	_equip(p2, [])
	_check(int(p1.stats.air_jumps) == 1 and is_equal_approx(float(p1.stats.wall_jump_mult), 1.3),
		"Salto Duplo: 1 pulo aéreo e wall jump +30%")

	# Planeio: segurar pulo no ar = queda lenta
	await _reset_all()
	p1.global_position = Vector2(150, 90)
	p1.velocity = Vector2.ZERO
	p1.test_input = {"jump_held": true}
	await _wait(0.4)
	_check(p1.velocity.y < 60.0 and p1.item_state & 256 != 0, "Asas: Planeio (queda lenta)", "vy=%.0f" % p1.velocity.y)
	p1.test_input = {}

	# Mergulho: só no ar, Dano em quem tocar
	await _reset_all()
	_place(p2, 168.0, -1.0)
	p1.global_position = Vector2(150, 122)
	p1.velocity = Vector2.ZERO
	await _frames(1)
	await _tap(p1, "attack", {"x": 1.0})
	await _wait(0.5)
	_check(not mgr.has_shield(2), "Asas: Mergulho é Dano")

	# Mergulho errado: 0,4 s exposto no pouso
	await _reset_all()
	_place(p2, 20.0, 1.0)
	p1.global_position = Vector2(150, 122)
	p1.velocity = Vector2.ZERO
	_ready_items(p1)
	await _frames(1)
	await _tap(p1, "attack", {"x": 1.0})
	var locked := false
	for i in 40:
		await _frames(1)
		locked = locked or p1._locked > 0.0
	_check(locked, "Asas: errar o mergulho deixa exposto no pouso")

	# Gancho: puxa até a plataforma; os primeiros 0,25 s são janela de defesa
	await _reset_all()
	_place(p1, 150.0, -1.0)
	_ready_items(p1)
	await _frames(3)
	await _tap(p1, "defense", {"x": -1.0, "y": -1.0})
	var r: String = mgr.resolve_hit(1, RULES.hit({"dano": true, "origin": Vector2(170, 147.5), "attacker": 2, "melee": true}))
	_check(r == "windowed", "Gancho: os primeiros 0,25 s anulam o golpe", r)
	await _wait(0.3)
	_check(p1.global_position.y < 138.0, "Gancho: puxa até a parede/teto", "y=%.1f" % p1.global_position.y)

	# Gancho errado: gasta a carga e deixa 0,4 s exposto
	await _reset_all()
	_place(p1, 150.0, 1.0)
	_ready_items(p1)
	await _frames(3)
	await _tap(p1, "defense", {"x": 1.0})
	_check(p1._locked > 0.0 and p1.get_item("gancho").cooldown > 0.0, "Gancho: errar a mira gasta a carga e expõe")


# ═══════════════════════════════════════════════════════════════════════════════
# 6 · ARMADILHEIRO
# ═══════════════════════════════════════════════════════════════════════════════

func _test_armadilheiro() -> void:
	print("— Armadilheiro —")
	_equip(p1, ["detonador", "rede", "isca"])
	_equip(p2, [])
	var rede = p1.get_item("rede")
	_check(is_equal_approx(rede._cd(), 2.1), "Detonador: Economia (−30% na recarga da Rede)", "%.2f" % rede._cd())

	# Rede: quem pisa fica imobilizado
	await _reset_all()
	_place(p1, 150.0, 1.0)
	_place(p2, 184.0, -1.0)
	await _frames(3)
	await _tap(p1, "utility")
	await _frames(2)
	var nets: Array = mgr.projectiles_of(1, "rede")
	_check(nets.size() == 1, "Rede: colocada no chão")
	_place(p1, 176.0, 1.0)
	_place(p2, 150.0, 1.0)
	await _frames(3)
	_check(mgr.is_controlled(2, "root") and mgr.projectiles_of(1, "rede").is_empty(), "Rede: imobiliza quem pisa (e some)")

	# Máximo de 2 ativas
	await _reset_all()
	_place(p1, 140.0, 1.0)
	_place(p2, 20.0, 1.0)
	for x: float in [140.0, 155.0, 170.0]:
		_ready_items(p1)
		_place(p1, x, 1.0)
		await _frames(2)
		await _tap(p1, "utility")
		await _frames(2)
	_check(mgr.projectiles_of(1, "rede").size() == 2, "Rede: no máximo 2 ativas", str(mgr.projectiles_of(1, "rede").size()))

	# Golpe destrói a rede
	_equip(p2, [])
	_place(p2, 148.0, 1.0)  # a rede mais antiga (x=140) já saiu; sobram 155 e 170
	await _frames(2)
	mgr.request_punch(2, Vector2.RIGHT, 0.2)
	await _frames(2)
	_check(mgr.projectiles_of(1, "rede").size() == 1, "Rede: destrutível por golpes")

	# Isca: clone + deslize; na janela o golpe acerta o clone (stun + Eco)
	await _reset_all()
	_place(p1, 150.0, 1.0)
	_place(p2, 142.0, 1.0)
	await _frames(3)
	await _tap(p1, "defense")
	var r: String = mgr.resolve_hit(1, RULES.hit({"dano": true, "origin": p2.global_position, "attacker": 2, "melee": true}))
	await _frames(2)
	_check(r == "windowed" and mgr.has_shield(1), "Isca: na janela o golpe acerta o clone", r)
	_check(mgr.is_controlled(2, "stun") and p2.marked_t > 0.0, "Isca: o clone explode (stun) e o Eco revela o atacante")
	await _wait(0.3)
	_check(p1.global_position.x > 160.0, "Isca: o Armadilheiro desliza para a frente", "x=%.1f" % p1.global_position.x)

	# Clone fora de combate: explode ao toque de inimigo
	await _reset_all()
	_ready_items(p1)
	_place(p1, 150.0, 1.0)
	_place(p2, 184.0, -1.0)
	await _frames(3)
	await _tap(p1, "defense")
	await _wait(0.5)
	_check(mgr.projectiles_of(1, "isca").size() == 1, "Isca: o clone fica no lugar")
	mgr._immune_until.clear()
	_place(p2, 151.0, -1.0)
	await _frames(3)
	_check(mgr.is_controlled(2, "stun") and mgr.projectiles_of(1, "isca").is_empty(), "Isca: o clone explode ao toque de inimigo")

	# Detonador: aviso de 0,4 s, explode as armadilhas (Dano)
	await _reset_all()
	_ready_items(p1)
	_place(p1, 150.0, 1.0)
	_place(p2, 184.0, -1.0)
	await _frames(3)
	await _tap(p1, "utility")
	await _frames(2)
	_place(p1, 182.0, -1.0)
	_place(p2, 160.0, 1.0)
	await _frames(2)
	await _tap(p1, "attack")
	await _wait(0.2)
	_check(mgr.has_shield(2) and mgr.projectiles_of(1, "rede").size() == 1, "Detonador: aviso de 0,4 s (as armadilhas piscam)")
	await _wait(0.35)
	_check(not mgr.has_shield(2) and mgr.projectiles_of(1, "rede").is_empty(), "Detonador: explode e consome as armadilhas (Dano)")


# ═══════════════════════════════════════════════════════════════════════════════
# 5 · SUPORTE
# ═══════════════════════════════════════════════════════════════════════════════

func _test_suporte() -> void:
	print("— Suporte —")
	_equip(p1, ["cajado_luz", "vinculo", "santuario"])
	_equip(p2, [])

	# Raio: aviso de 0,2 s; Dano no inimigo
	await _reset_all()
	_place(p1, 134.0, 1.0)
	_place(p2, 184.0, -1.0)
	await _frames(3)
	await _tap(p1, "attack", {"x": 1.0})
	await _wait(0.1)
	_check(mgr.projectiles_of(1).is_empty() and p1.item_state & 2048 != 0, "Cajado: brilha 0,2 s antes do raio")
	await _wait(0.6)
	_check(not mgr.has_shield(2), "Cajado: o raio é Dano no inimigo")

	# Empatia: o escudo do Suporte volta → empurrão em volta
	await _reset_all()
	_place(p1, 150.0, 1.0)
	_place(p2, 158.0, -1.0)
	await _frames(3)
	mgr._shield[1] = false
	p1.set_shield(false, false)
	mgr.restore_shield(1, "teste")
	await _wait(0.1)
	_check(p2.global_position.x > 159.0, "Cajado: Empatia empurra ao restaurar o escudo", "x=%.1f" % p2.global_position.x)

	# Elo: teleporta para perto do jogador mirado; Sintonia +1 stamina
	await _reset_all()
	_place(p1, 134.0, 1.0)
	_place(p2, 184.0, -1.0)
	await _frames(3)
	p1.stamina = 0
	await _tap(p1, "utility", {"x": 1.0})
	await _wait(0.15)
	_check(p1.global_position.x < 140.0, "Vínculo: aviso de 0,3 s antes do teleporte")
	await _wait(0.3)
	_check(p1.global_position.distance_to(p2.global_position) < 14.0 and p1.global_position.x < p2.global_position.x,
		"Vínculo: Elo leva para perto do jogador mirado", "p1=%s p2=%s" % [p1.global_position, p2.global_position])
	_check(p1.stamina == 1, "Vínculo: Sintonia dá +1 stamina", str(p1.stamina))

	# Santuário: janela anula e abre a zona; Refúgio: meditação em 1,5 s
	await _reset_all()
	_place(p1, 150.0, 1.0)
	_place(p2, 184.0, -1.0)
	await _frames(3)
	await _tap(p1, "defense")
	var r: String = mgr.resolve_hit(1, RULES.hit({"dano": true, "origin": p2.global_position, "attacker": 2}))
	await _frames(2)
	var sanct = p1.get_item("santuario")
	_check(r == "windowed" and sanct.zone_t > 0.0, "Santuário: anula o golpe e abre a zona", r)
	mgr._shield[1] = false
	p1.set_shield(false, false)
	await _wait(1.7)
	_check(mgr.has_shield(1), "Santuário: Refúgio (meditação em 1,5 s na zona)")
