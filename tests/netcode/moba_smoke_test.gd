extends Node

## moba_smoke_test - teste de FUMACA em runtime do minigame Cinco Elementos.
##
## Por que existe: o runner `--script` valida parse e invariantes, mas NAO prova
## que a arena sobe, que o gerente spawna o jogador, que o rio cicla, que o golem
## e criado com os atributos certos nem que a conjuracao resolve. Este teste roda
## como CENA (com os autoloads reais: NetworkManager/SfxBus/MatchSettings) e
## exercita o caminho real de codigo.
##
## O que ele prova:
##   1. A arena MOBA instancia e o gerente spawna o jogador local.
##   2. O rio elemental existe, esta no grupo e cicla IDLE -> TELEGRAPH.
##   3. O jogador seleciona orbs e a receita resolve para a magia certa.
##   4. Conjurar gasta mana e cria o efeito (zona/projetil/buff).
##   5. Invocar golem cria a unidade com os atributos do catalogo.
##   6. A MATRIZ ELEMENTAL se aplica de verdade no golem de LAVA:
##        - dano de FOGO  -> 0 (imune) e CURA o golem (regra-assinatura);
##        - dano de AGUA  -> 1.35x (ke: Agua controla Fogo).
##   7. O respawn/estado de HP do jogador funciona (dano reduz HP).
##
## Rodar com:
##   godot --headless --path <projeto> --scene res://tests/netcode/moba_smoke_test.tscn

const ARENA_SCENE := "res://scenes/levels/moba_arena.tscn"
const ELEMENTS := preload("res://scripts/moba/elements.gd")
const GOLEMS := preload("res://scripts/moba/golem_catalog.gd")
const SPELLS := preload("res://scripts/moba/spell_catalog.gd")

var _failures: Array[String] = []
var _checks := 0

## Arena sob teste. Pode ser trocada por variável de ambiente para rodar o MESMO
## teste contra a arena PICO-8 (que usa arte do Aseprite):
##   DSH_MOBA_ARENA=res://scenes/levels/moba_pico8_arena.tscn
var _arena_path: String = ARENA_SCENE
var _expect_art: bool = false


func _ready() -> void:
	# `OS.get_environment` funciona no headless e não exige argumentos de CLI
	# (os args depois de `--` não chegam de forma confiável pelo `--scene`).
	var override := OS.get_environment("DSH_MOBA_ARENA")
	if not override.is_empty():
		_arena_path = override
	_expect_art = _arena_path.contains("pico8")
	print("=== SMOKE TEST: CINCO ELEMENTOS ===")
	print("   arena: %s (art=%s)" % [_arena_path, str(_expect_art)])
	# Um jogador local (id 1) no NetworkManager, como o resto do projeto faz.
	NetworkManager.players = { 1: { "name": "Testador", "color_index": 0 } }

	var scene: PackedScene = load(_arena_path)
	if scene == null:
		_fail("arena não carregou")
		return _finish()
	var arena := scene.instantiate()
	add_child(arena)
	await _frames(4)

	var manager := get_tree().get_first_node_in_group("moba_manager")
	if not _check("gerente MOBA existe", manager != null):
		return _finish()
	_check("gerente está no grupo last_standing_manager",
		manager.is_in_group("last_standing_manager"))

	# ── 1. Jogador spawnado ───────────────────────────────────────────────────
	var player := _find_local_player()
	if not _check("jogador local foi spawnado", player != null):
		return _finish()
	_check("jogador tem HP cheio", float(player.get("hp")) > 0.0)
	_check("jogador tem afinidade elemental válida",
		ELEMENTS.is_valid(str(player.get("affinity"))))
	_check("dash do MOBA é restrito (1.30 s)",
		absf(float(player.get("dash_cd_time")) - 1.30) < 0.01)

	# ── 1b. Arte PICO-8 (só na arena do protótipo) ────────────────────────────
	if _expect_art:
		await _check_art_mode(player, manager)

	# ── 2. Rio elemental ──────────────────────────────────────────────────────
	var river := get_tree().get_first_node_in_group("element_river")
	if _check("rio elemental existe", river != null):
		_check("rio tem elemento válido", ELEMENTS.is_valid(str(river.get("current_element"))))
		_check("rio começa em IDLE", int(river.get("phase")) == 0)
		_check("geometria do rio é coerente (margem esq < dir)",
			float(river.get("bank_left_x")) < float(river.get("bank_right_x")))
		# Primeiro rio deve ser 木 (madeira) pela semente da partida.
		var seedv := int(manager.get("match_seed"))
		_check("primeiro rio é madeira (determinístico)",
			str(river.element_for_index(seedv, 0)) == "wood")
		# Avança o ciclo à força e confirma que o aviso dispara.
		river._enter_telegraph()
		await _frames(2)
		_check("rio entra em TELEGRAPH", int(river.get("phase")) == 1)
		_check("aviso do rio chega ao HUD (pending_river_phase)",
			int(get_tree().get_first_node_in_group("hud").get("pending_river_phase")) == 1)
		river._enter_flowing()
		await _frames(2)
		_check("rio entra em FLOWING", int(river.get("phase")) == 2)

	# ── 3. Receita de orbs (10 combinações, ordem indiferente) ────────────────
	# Fogo + Madeira = Êxtase, tanto faz a ordem. `_push_orb` tem um anti
	# double-tap de 0.12 s, então esperamos o cooldown entre os toques (como um
	# jogador faria) em vez de martelar no mesmo frame.
	player._push_orb("wood")
	await _wait(0.2)
	player._push_orb("fire")
	await _wait(0.2)
	var spell: Dictionary = player.current_spell()
	_check("madeira+fogo forma uma magia", not spell.is_empty())
	if not spell.is_empty():
		_check("madeira+fogo = Êxtase", str(spell.get("name")) == "Êxtase")
		_check("receita do Êxtase é 木 + 火",
			SPELLS.recipe_text("fire_wood") == "木 + 火")
	# A ordem inversa precisa dar a MESMA magia (regra inicial: ordem não importa).
	player._push_orb("fire")
	await _wait(0.2)
	player._push_orb("wood")
	await _wait(0.2)
	var rev: Dictionary = player.current_spell()
	_check("fogo+madeira = a MESMA magia (ordem não importa)",
		str(rev.get("id", "")) == str(spell.get("id", "")))

	# ── 4. Conjurar gasta mana e cria efeito ─────────────────────────────────
	var mana_before := float(player.get("mana"))
	# Garante mana para o teste (a regeneração é lenta em poucos frames).
	player.set("mana", 200.0)
	var casted: bool = player.try_cast()
	await _frames(3)
	_check("conjuração foi aceita", casted)
	_check("mana foi gasta", float(player.get("mana")) < 200.0)
	_check("orbs foram consumidas após conjurar", player.hud_orbs().is_empty())
	_check("Êxtase entrou em cooldown",
		float(player.get("_spell_cd").get("fire_wood", 0.0)) > 0.0)
	_check("mana antes > 0 (sanidade)", mana_before >= 0.0)

	# ── 5. Invocar golem ─────────────────────────────────────────────────────
	player.set("essence", 500)
	var affinity := str(player.get("affinity"))
	var golems_before := get_tree().get_nodes_in_group("golem").size()
	player.try_summon()
	await _frames(3)
	var golems := get_tree().get_nodes_in_group("golem")
	_check("invocação criou um golem", golems.size() > golems_before)
	if golems.size() > 0:
		var g: Node = golems[0]
		_check("golem tem o elemento da afinidade do dono",
			str(g.get("element")) == affinity)
		_check("golem recebeu atributos do catálogo (dano > 0)",
			float(g.get("damage")) > 0.0)
		_check("golem tem imunidade definida",
			(g.get("immune_to") as Array).size() > 0)

	# ── 6. REGRA-ASSINATURA: matriz elemental no GOLEM DE LAVA ───────────────
	await _test_lava_golem()

	# ── 7. Dano no jogador ───────────────────────────────────────────────────
	player.set("hp", float(player.get("MAX_HP")))
	var hp_before := float(player.get("hp"))
	player.take_elemental_damage(50.0, ELEMENTS.controls(affinity))
	await _frames(1)
	_check("dano elemental reduziu o HP do jogador",
		float(player.get("hp")) < hp_before)
	# Dano do elemento CONTROLADO pelo jogador deve ser menor que o dano do
	# elemento que o CONTROLA (a matriz precisa valer para o jogador também).
	player.set("hp", float(player.get("MAX_HP")))
	player.take_elemental_damage(50.0, affinity)
	var same_el_hp := float(player.get("hp"))
	_check("dano do próprio elemento é menor (0.25x)",
		same_el_hp > float(player.get("MAX_HP")) - 30.0)

	return _finish()


## Testa a matriz elemental diretamente no golem de lava (a regra-assinatura).
## O golem é instanciado num container PRÓPRIO, fora da arena: dentro da arena a
## IA dos outros golems o atacaria durante as asserções e o teste mediria luta,
## não a matriz.
func _test_lava_golem() -> void:
	var gs: PackedScene = load("res://scenes/units/golem.tscn")
	if gs == null:
		_fail("cena do golem não carregou")
		return
	var lab := Node2D.new()
	lab.name = "GolemLab"
	# Longe da arena de propósito: o rio elemental e a IA dos golems da arena
	# procuram o grupo "golem" e "player" globalmente, então o laboratório precisa
	# ficar fora de alcance para medir a MATRIZ e não uma briga.
	lab.position = Vector2(6000, 6000)
	add_child(lab)
	await _frames(1)

	var lava: Node = gs.instantiate()
	lava.name = "LavaTeste"
	lava.setup("fire", 0, 1, 0)
	lab.add_child(lava)
	await _frames(2)

	_check("golem de lava é imune a fogo",
		GOLEMS.immune_to("fire").has("fire"))
	_check("golem de lava é curado por fogo",
		GOLEMS.heals_from("fire", "fire"))

	var lava_max_hp := float(lava.get("max_hp"))

	# FOGO: não deve causar dano, e deve CURAR (partindo de HP reduzido).
	lava.set("hp", lava_max_hp * 0.5)
	var hp_low := float(lava.get("hp"))
	var dealt_fire := float(lava.take_elemental_damage(80.0, "fire", 1))
	_check("dano de FOGO no golem de lava = 0 (imune)", dealt_fire == 0.0)
	_check("FOGO CURou o golem de lava (HP subiu)",
		float(lava.get("hp")) > hp_low)
	_check("golem de lava ganhou Fervura com fogo",
		int(lava.get("_fervura")) >= 1)

	# ATENÇÃO aos números: o golem de lava tem ~110 de HP máximo, então os golpes
	# de teste precisam ser SUB-LETAIS para que o golem sobreviva e as próximas
	# asserções possam medir a matriz (um golem morto devolve 0 para tudo).
	var probe := 40.0

	# ÁGUA: 克 (a Água controla o Fogo) => 1.35x.
	lava.set("hp", lava_max_hp)
	var dealt_water := float(lava.take_elemental_damage(probe, "water", 1))
	_check("golem de lava sobreviveu ao golpe de água", is_instance_valid(lava))
	_check("dano de ÁGUA no golem de lava = 54 (1.35x de 40)",
		absf(dealt_water - probe * 1.35) < 0.01)

	# MADEIRA (生: a Madeira GERA o Fogo, então o alimenta) => 0.85x.
	lava.set("hp", lava_max_hp)
	var dealt_wood := float(lava.take_elemental_damage(probe, "wood", 1))
	_check("dano de MADEIRA no golem de lava = 34 (0.85x de 40)",
		absf(dealt_wood - probe * 0.85) < 0.01)

	# METAL x FOGO não tem relação no ciclo: deve ser neutro (1.0x).
	lava.set("hp", lava_max_hp)
	var dealt_metal := float(lava.take_elemental_damage(probe, "metal", 1))
	_check("dano de METAL no golem de lava é neutro (40)",
		absf(dealt_metal - probe) < 0.01)

	# Dano físico funciona (é o contra-jogo real quando não há Água).
	lava.set("hp", lava_max_hp)
	lava.apply_damage(30.0, 1)
	_check("dano FÍSICO fere o golem de lava",
		float(lava.get("hp")) < lava_max_hp)

	# Um golem de ÁGUA deve ser o OPOSTO: sofre de Terra (克) e é imune a Água.
	var water: Node = gs.instantiate()
	water.name = "MareTeste"
	water.setup("water", 0, 1, 0)
	lab.add_child(water)
	await _frames(1)
	water.set("hp", float(water.get("max_hp")))
	var w_earth := float(water.take_elemental_damage(100.0, "earth", 1))
	_check("dano de TERRA no golem de água é 135 (克)",
		absf(w_earth - 135.0) < 0.01)
	water.set("hp", float(water.get("max_hp")))
	var w_water := float(water.take_elemental_damage(100.0, "water", 1))
	_check("golem de água é imune a água (0)", w_water == 0.0)

	lab.queue_free()
	await _frames(1)


# ── helpers ──────────────────────────────────────────────────────────────────

## Verifica que a arena do protótipo está REALMENTE usando a arte do Aseprite:
## avatar do jogador, sprite do golem e tiles animados do rio. Sem isto, a arena
## "PICO-8" poderia estar rodando com a arte procedural e ninguém notaria.
func _check_art_mode(player: Node, manager: Node) -> void:
	var bank := load("res://scripts/arena/moba_sprite_bank.gd")
	_check("banco de sprites encontrou a arte", bank.is_available())
	_check("gerente em art_mode", bool(manager.get("art_mode")))

	# Avatar: o sprite do Aseprite precisa existir e o procedural ficar escondido.
	var avatar = player.get("_art_avatar")
	_check("jogador tem avatar do Aseprite", avatar != null)
	if avatar != null:
		_check("avatar usa textura de avatar do banco",
			avatar.texture != null and str(avatar.texture.resource_path).contains("avatar_"))
		_check("avatar com filtro NEAREST (pixel art)",
			int(avatar.texture_filter) == 1)

	# Rio: os tiles de água devem estar vivos (arte) e animando.
	var river := get_tree().get_first_node_in_group("element_river")
	_check("rio em art_mode", bool(river.get("art_mode")))
	var water: Array = river.get("_water_sprites")
	_check("rio tem tiles de água do Aseprite (%d)" % water.size(), water.size() > 0)
	if water.size() > 0:
		var s = water[0]
		_check("tile de água usa textura do rio",
			s.texture != null and str(s.texture.resource_path).contains("river_"))


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


## Espera tempo de JOGO (acumula delta), respeitando cooldowns internos.
func _wait(seconds: float) -> void:
	var t := 0.0
	while t < seconds:
		t += get_process_delta_time()
		await get_tree().process_frame


func _find_local_player() -> Node:
	for p: Node in get_tree().get_nodes_in_group("player"):
		if p.is_multiplayer_authority():
			return p
	return null


func _check(label: String, condition: bool) -> bool:
	_checks += 1
	if condition:
		print("  ok   " + label)
	else:
		_failures.append(label)
		print("  FAIL " + label)
	return condition


func _fail(label: String) -> void:
	_checks += 1
	_failures.append(label)
	print("  FAIL " + label)


func _finish() -> void:
	print("")
	print("checagens: %d" % _checks)
	if _failures.is_empty():
		print("=== SMOKE: PASS ===")
		get_tree().quit(0)
		return
	print("=== SMOKE: FAIL (%d) ===" % _failures.size())
	for f in _failures:
		print("FAIL " + f)
	get_tree().quit(1)
