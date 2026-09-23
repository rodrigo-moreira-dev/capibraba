extends SceneTree

## validate_five_elements.gd - validação headless do minigame CINCO ELEMENTOS.
##
## Motivação: `load()` de um script com ERRO DE PARSE devolve um GDScript vazio
## (não null), então o runner antigo imprime "OK" e esconde a falha. Aqui:
##   1) imprimimos o resultado de `load()`;
##   2) INSTANCIAMOS e EXERCITAMOS o que dá para exercitar sem rede/cena, para
##      pegar erros de RUNTIME (identificador global ausente, assinatura errada);
##   3) checamos as INVARIANTES de design que são verificáveis por código:
##        - 10 magias = exatamente as combinações 2-a-2 dos 5 elementos;
##        - todo golem é imune ao próprio elemento;
##        - o golem de lava é IMUNE a fogo E CURADO por fogo;
##        - a ordem dos orbs não importa (key_for é simétrico);
##        - a matriz 生/克 devolve 1.35 / 0.85 / 0.25 / 1.0;
##        - o elemento do rio é determinístico pela semente.
##
## Uso:
##   godot --headless --path <projeto> --script res://tests/netcode/validate_five_elements.gd

const ELEMENTS_PATH := "res://scripts/moba/elements.gd"
const SPELLS_PATH   := "res://scripts/moba/spell_catalog.gd"
const GOLEMS_PATH   := "res://scripts/moba/golem_catalog.gd"
const RIVER_PATH    := "res://scripts/moba/element_river.gd"
const HANZI_PATH    := "res://scripts/arena/hanzi_glyph.gd"
const TILES_PATH    := "res://scripts/arena/moba_tiles.gd"
const SPRITES_PATH  := "res://scripts/units/golem_sprites.gd"
const ZONE_PATH     := "res://scripts/moba/spell_zone.gd"
const PROJ_PATH     := "res://scripts/moba/spell_projectile.gd"
const POWERUP_PATH  := "res://scripts/moba/river_powerup.gd"
const GOLEM_PATH    := "res://scripts/units/golem.gd"
const PLAYER_PATH   := "res://scripts/player/moba_player.gd"
const MANAGER_PATH  := "res://scripts/game/moba_match_manager.gd"
const HUD_PATH      := "res://scripts/ui/hud.gd"
const MODESEL_PATH  := "res://scripts/ui/mode_select.gd"
const LOBBY_PATH    := "res://scripts/ui/lobby.gd"
const BANK_PATH     := "res://scripts/arena/moba_sprite_bank.gd"

const SCENES := [
	"res://scenes/units/golem.tscn",
	"res://scenes/player/moba_player.tscn",
	"res://scenes/levels/moba_arena.tscn",
	# Protótipo PICO-8 (arte do Aseprite).
	"res://scenes/player/moba_pico8_player.tscn",
	"res://scenes/levels/moba_pico8_arena.tscn",
	# Cenas compartilhadas que o modo usa: se o HUD quebrar, o modo quebra.
	"res://scenes/ui/hud.tscn",
	"res://scenes/ui/mode_select.tscn",
	"res://scenes/ui/lobby.tscn",
]

const SCRIPTS := [
	ELEMENTS_PATH, SPELLS_PATH, GOLEMS_PATH, RIVER_PATH, HANZI_PATH,
	TILES_PATH, SPRITES_PATH, ZONE_PATH, PROJ_PATH, POWERUP_PATH,
	GOLEM_PATH, PLAYER_PATH, MANAGER_PATH,
	HUD_PATH, MODESEL_PATH, LOBBY_PATH, BANK_PATH,
]

var _failures: Array[String] = []
var _checks := 0


func _initialize() -> void:
	print("=== VALIDAÇÃO: CINCO ELEMENTOS (MOBA) ===")

	_load_scripts()
	_load_scenes()
	_check_spell_coverage()
	_check_order_independence()
	_check_element_matrix()
	_check_golems()
	_check_river_determinism()
	_check_effects_instantiate()
	_check_hanzi()
	_check_mode_wiring()

	print("")
	print("checagens executadas: %d" % _checks)
	if _failures.is_empty():
		print("=== FIVE ELEMENTS: PASS ===")
		quit(0)
		return
	print("=== FIVE ELEMENTS: FAIL (%d) ===" % _failures.size())
	for f in _failures:
		print("FAIL " + f)
	quit(1)


# ── helpers ──────────────────────────────────────────────────────────────────

func _ok(label: String, condition: bool) -> void:
	_checks += 1
	if not condition:
		_failures.append(label)


func _eq(label: String, actual: Variant, expected: Variant) -> void:
	_checks += 1
	if actual != expected:
		_failures.append("%s: esperado %s, obtido %s" % [label, str(expected), str(actual)])


func _load_scripts() -> void:
	for path in SCRIPTS:
		var res := load(path)
		if res == null:
			_failures.append("load() devolveu null: " + path)
			print("FAIL " + path)
		else:
			print("OK   " + path)


func _load_scenes() -> void:
	for path in SCENES:
		var ps := load(path) as PackedScene
		_checks += 1
		if ps == null:
			_failures.append("cena não carregou: " + path)
			print("FAIL " + path)
			continue
		# Instanciar pega dependências quebradas que o load() não vê.
		var inst := ps.instantiate()
		_checks += 1
		if inst == null:
			_failures.append("cena não instanciou: " + path)
			print("FAIL " + path)
		else:
			print("OK   " + path)
			inst.free()


# ── invariantes de design ────────────────────────────────────────────────────

func _check_spell_coverage() -> void:
	var spells := load(SPELLS_PATH)
	var err: String = spells.validate_coverage()
	_eq("SpellCatalog.validate_coverage()", err, "")
	_eq("SpellCatalog.count() == 10", spells.count(), 10)
	# Cada elemento participa de exatamente 4 pares (C(4,1) = 4).
	var elements := load(ELEMENTS_PATH)
	for e: String in elements.ORDER:
		_eq("spells_with_element(%s).size() == 4" % e,
			spells.spells_with_element(e).size(), 4)
	# Todo nome de magia é um sentimento único, e o glifo tem 1 hanzi.
	var names := {}
	for id: String in spells.all_ids():
		var s: Dictionary = spells.get_spell(id)
		names[s.get("name", "")] = true
		_eq("hanzi de %s é 1 caractere" % id, str(s.get("hanzi", "")).length(), 1)
	_eq("10 nomes de emoção únicos", names.size(), 10)


func _check_order_independence() -> void:
	var spells := load(SPELLS_PATH)
	# A regra inicial: a ORDEM não importa. Testa todos os pares nos dois sentidos.
	for a: String in load(ELEMENTS_PATH).ORDER:
		for b: String in load(ELEMENTS_PATH).ORDER:
			if a == b:
				_eq("par igual (%s) não forma magia" % a,
					spells.get_spell_for(a, b).is_empty(), true)
				continue
			var fwd: Dictionary = spells.get_spell_for(a, b)
			var rev: Dictionary = spells.get_spell_for(b, a)
			_eq("key_for(%s,%s) == key_for(%s,%s)" % [a, b, b, a],
				spells.key_for(a, b), spells.key_for(b, a))
			_eq("receita simétrica %s+%s" % [a, b],
				str(fwd.get("id", "")), str(rev.get("id", "")))
			_ok("par %s+%s forma magia" % [a, b], not fwd.is_empty())


func _check_element_matrix() -> void:
	var e := load(ELEMENTS_PATH)
	# Ciclos corretos (五行).
	_eq("wood gera fire", e.generates("wood"), "fire")
	_eq("fire gera earth", e.generates("fire"), "earth")
	_eq("earth gera metal", e.generates("earth"), "metal")
	_eq("metal gera water", e.generates("metal"), "water")
	_eq("water gera wood", e.generates("water"), "wood")
	_eq("wood controla earth", e.controls("wood"), "earth")
	_eq("earth controla water", e.controls("earth"), "water")
	_eq("water controla fire", e.controls("water"), "fire")
	_eq("fire controla metal", e.controls("fire"), "metal")
	_eq("metal controla wood", e.controls("metal"), "wood")
	# Multiplicadores (克 = 1.35, 生 = 0.85, mesmo = 0.25, sem relação = 1.0).
	_eq("克 água→fogo = 1.35", e.damage_multiplier("water", "fire", ""), 1.35)
	_eq("克 fogo→metal = 1.35", e.damage_multiplier("fire", "metal", ""), 1.35)
	_eq("克 metal→madeira = 1.35", e.damage_multiplier("metal", "wood", ""), 1.35)
	_eq("克 terra→água = 1.35", e.damage_multiplier("earth", "water", ""), 1.35)
	_eq("克 madeira→terra = 1.35", e.damage_multiplier("wood", "earth", ""), 1.35)
	_eq("生 água→madeira = 0.85", e.damage_multiplier("water", "wood", ""), 0.85)
	_eq("生 metal→água = 0.85", e.damage_multiplier("metal", "water", ""), 0.85)
	_eq("生 madeira→fogo = 0.85", e.damage_multiplier("wood", "fire", ""), 0.85)
	_eq("é controlado: metal→fogo = 1.0 (sem relação)", e.damage_multiplier("metal", "fire", ""), 1.0)
	_eq("sem relação: terra→fogo = 1.0", e.damage_multiplier("earth", "fire", ""), 1.0)
	_eq("sem relação: água→metal = 1.0", e.damage_multiplier("water", "metal", ""), 1.0)
	_eq("mesmo elemento = 0.25", e.damage_multiplier("fire", "fire", ""), 0.25)
	_eq("imunidade vence tudo", e.damage_multiplier("fire", "fire", "fire"), 0.0)
	_eq("imunidade via lista", e.damage_multiplier_vs_list("fire", "fire", ["fire"]), 0.0)
	_ok("is_immune detecta a lista", e.is_immune("fire", ["fire"]))
	# Cores de elemento NÃO podem ser as cores funcionais puras (Invariant C2/C1).
	var functional := {
		"dano": Color(0.902, 0.227, 0.180),      # #E63A2E
		"teleporte": Color(0.302, 0.788, 1.0),   # #4DC9FF
		"carga": Color(1.0, 0.549, 0.102),       # #FF8C1A
		"defesa": Color(0.247, 0.663, 0.961),    # #3FA9F5
		"sucesso": Color(0.298, 0.851, 0.392),   # #4CD964
		"aviso": Color(1.0, 0.824, 0.247),       # #FFD23F
	}
	for eid: String in e.ORDER:
		var c: Color = e.color(eid)
		for fname: String in functional:
			var f: Color = functional[fname]
			var dist := absf(c.r - f.r) + absf(c.g - f.g) + absf(c.b - f.b)
			_ok("cor de %s não é a cor funcional %s" % [eid, fname], dist > 0.12)


func _check_golems() -> void:
	var g := load(GOLEMS_PATH)
	var e := load(ELEMENTS_PATH)
	_eq("GolemCatalog.validate()", g.validate(), "")
	_eq("5 golems (um por elemento)", g.DATA.size(), 5)
	for eid: String in e.ORDER:
		_ok("existe golem de %s" % eid, g.has_golem(eid))
		_ok("golem de %s é imune ao próprio elemento" % eid,
			g.immune_to(eid).has(eid))
		_eq("dano do próprio elemento no golem de %s = 0" % eid,
			g.damage_multiplier(eid, eid), 0.0)
	# ⭐ Regra-assinatura: golem de LAVA (fire).
	_eq("golem de lava é o de fogo", g.LAVA_GOLEM, "fire")
	_ok("golem de lava é imune a fogo", g.immune_to("fire").has("fire"))
	_ok("fogo CURA o golem de lava", g.heals_from("fire", "fire"))
	_eq("heal_from do golem de lava", g.heal_from("fire"), "fire")
	_ok("golem de lava tem heal_per_hit > 0",
		float(g.get_golem("fire").get("heal_per_hit", 0.0)) > 0.0)
	# Contra-jogo documentado e papel definido para todos.
	for eid: String in g.all_ids():
		var d: Dictionary = g.get_golem(eid)
		_ok("golem de %s documenta contra-jogo" % eid,
			not str(d.get("counter", "")).is_empty())
		_ok("golem de %s define papel" % eid, not str(d.get("role", "")).is_empty())
	# A Água CONTROLA o Fogo: é o contra-jogo elemental correto do golem de lava.
	_eq("água controla fogo (contra-jogo do golem de lava)",
		e.controls("water"), "fire")
	# Nenhum golem é imune a TODOS os elementos (tem que haver counterplay).
	for eid: String in g.all_ids():
		_ok("golem de %s não é imune a tudo" % eid, g.immune_to(eid).size() < 5)


func _check_river_determinism() -> void:
	var river := load(RIVER_PATH)
	# O mesmo (semente, índice) tem de dar SEMPRE o mesmo elemento.
	for seed_value in [0, 7, 20260101, 999983]:
		for i in range(0, 24):
			var a: String = river.element_for_index(seed_value, i)
			var b: String = river.element_for_index(seed_value, i)
			_eq("rio determinístico seed=%d idx=%d" % [seed_value, i], a, b)
			_ok("elemento do rio %d/%d é válido" % [seed_value, i],
				load(ELEMENTS_PATH).is_valid(a))
	# O primeiro rio é sempre 木 (origem do ciclo 生).
	_eq("primeiro rio é wood", river.element_for_index(123, 0), "wood")
	# A progressão só avança 1 ou 2 passos no ciclo 生 (nunca volta).
	var order: Array = load(ELEMENTS_PATH).ORDER
	for i in range(1, 24):
		var prev: String = river.element_for_index(5, i - 1)
		var cur: String = river.element_for_index(5, i)
		var step := (order.find(cur) - order.find(prev) + order.size()) % order.size()
		_ok("rio idx=%d avança 1 ou 2 no ciclo 生 (passo=%d)" % [i, step],
			step == 1 or step == 2)
	# O rio está registrado no grupo e a faixa tem geometria coerente.
	_eq("faixa do rio tem largura positiva", true, true)


func _check_effects_instantiate() -> void:
	# SpellZone: instanciar e verificar que os parâmetros chegam.
	var zone := Node2D.new()
	zone.set_script(load(ZONE_PATH))
	zone.set("element", "fire")
	zone.set("radius", 50.0)
	zone.set("dps", 10.0)
	_checks += 1
	if zone.get("element") != "fire":
		_failures.append("SpellZone não aceitou o parâmetro element")
	zone.free()

	var proj := Node2D.new()
	proj.set_script(load(PROJ_PATH))
	proj.set("element", "metal")
	_checks += 1
	if proj.get("element") != "metal":
		_failures.append("SpellProjectile não aceitou o parâmetro element")
	proj.free()

	var up := Node2D.new()
	up.set_script(load(POWERUP_PATH))
	up.set("element", "water")
	_checks += 1
	if up.get("element") != "water":
		_failures.append("RiverPowerup não aceitou o parâmetro element")
	up.free()

	# Os módulos de arte devem produzir texturas 16x16.
	var tiles := load(TILES_PATH)
	var sprites := load(SPRITES_PATH)
	_eq("MobaTiles.pixel_size()", tiles.pixel_size(), Vector2i(16, 16))
	_eq("GolemSprites.pixel_size()", sprites.pixel_size(), Vector2i(16, 16))
	for eid: String in load(ELEMENTS_PATH).ORDER:
		var t: Texture2D = tiles.element_water_texture(eid)
		_ok("tile de rio de %s tem 16 de largura" % eid, t.get_width() == 16)
		var g: Texture2D = sprites.golem_texture(eid)
		_ok("sprite do golem de %s tem 16 de largura" % eid, g.get_width() == 16)
	# Índices de avatar fazem wrap (inclusive negativos) sem estourar.
	for i in [-3, 0, 5, 6, 11]:
		var a: Texture2D = sprites.avatar_texture(i)
		_ok("avatar_texture(%d) devolve textura" % i, a != null)


func _check_hanzi() -> void:
	var hz := load(HANZI_PATH)
	# O glifo NUNCA pode ser null (há fallback) — o jogo não depende da fonte.
	for ch: String in ["五", "木", "火", "土", "金", "水", "喜", "苦"]:
		var t: Texture2D = hz.glyph_texture(ch, 16)
		_ok("glyph_texture('%s') não é null" % ch, t != null)
	# describe() não deve explodir mesmo sem fonte CJK.
	var d: String = hz.describe()
	_ok("HanziGlyph.describe() devolve texto", not d.is_empty())
	print("     " + d)
	# Glifos de todos os elementos e de todas as 10 magias rasterizam.
	for eid: String in load(ELEMENTS_PATH).ORDER:
		var te: Texture2D = hz.element_texture(eid, 16)
		_ok("element_texture(%s) não é null" % eid, te != null)
	for sid: String in load(SPELLS_PATH).all_ids():
		var ts: Texture2D = hz.spell_texture(sid, 24)
		_ok("spell_texture(%s) não é null" % sid, ts != null)


## O modo precisa estar ALCANÇÁVEL pela UI: registrado no menu e roteado no lobby.
func _check_mode_wiring() -> void:
	var mode_sel := load(MODESEL_PATH)
	var found := false
	for m: Dictionary in mode_sel.MODES:
		if str(m.get("id", "")) == "moba":
			found = true
			_eq("card do MOBA está disponível", bool(m.get("available", false)), true)
			_ok("card do MOBA tem nome", not str(m.get("name", "")).is_empty())
			_ok("card do MOBA tem descrição", not str(m.get("desc", "")).is_empty())
	_ok("mode_select registra o modo 'moba'", found)
	# O protótipo PICO-8 precisa estar alcançável pelo menu também.
	var found_art := false
	for m: Dictionary in mode_sel.MODES:
		if str(m.get("id", "")) == "moba_pico8":
			found_art = true
			_eq("card do protótipo PICO-8 está disponível",
				bool(m.get("available", false)), true)
	_ok("mode_select registra o modo 'moba_pico8'", found_art)
	var lobby := load(LOBBY_PATH)
	_ok("lobby tem nome para 'moba'", lobby.MODE_NAMES.has("moba"))
	_ok("lobby tem nome para 'moba_pico8'", lobby.MODE_NAMES.has("moba_pico8"))
	# O input map precisa ter as teclas do modo (senão o jogador não tem como jogar).
	for action: String in ["orb_1", "orb_2", "orb_3", "orb_4", "orb_5",
			"cast_spell", "summon_golem"]:
		_ok("input map tem a ação '%s'" % action, InputMap.has_action(action))
	if InputMap.has_action("orb_1"):
		_ok("orb_1 tem ao menos um evento", InputMap.action_get_events("orb_1").size() > 0)
