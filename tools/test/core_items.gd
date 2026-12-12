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
