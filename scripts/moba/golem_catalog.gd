extends RefCounted
class_name GolemCatalog

## ATENCAO (headless): `--headless --script` nao registra classes globais, entao
## referencias a outro `class_name` vem de `preload` (ver validate_scripts.gd).
const ELEMENTS := preload("res://scripts/moba/elements.gd")

## GolemCatalog - os 5 GOLEMS elementais (os "creeps" do modo MOBA).
##
## Um golem e uma unidade invocada, elemental e lenta. Cada elemento tem
## EXATAMENTE um tipo de golem, e cada golem tem:
##   - um papel claro na lane (tanque / dano / controle / cerco / perfuracao);
##   - um CONTRA-JOGO claro (quem o mata rapido e por que);
##   - uma IMUNIDADE elemental (regra: ninguem se fere com o proprio elemento).
##
## REGRA-ASSINATURA DO MODO - O GOLEM DE LAVA (elemento FOGO):
##    ele recebe ZERO dano de fogo - sem "dano minimo" - e, em vez disso, e
##    CURADO por fogo (+8 HP por instancia, cap de 24 HP/s) e ganha FERVURA
##    (+15% de dano e +10% de velocidade por carga, ate 3 cargas, 4 s).
##    O contra-jogo e AGUA (que o CONTROLA pelo ciclo ke) ou dano fisico.
##    Ver `heal_from` abaixo e `Elements.damage_multiplier`.
##
## Todos os numeros estao na escala do projeto (pixels 2D; a velocidade do
## jogador topdown e ~130 para referencia).

const DATA := {
	"wood": {
		"id": "wood",
		"element": "wood",
		"name": "Golem de Madeira",
		"short": "Bosque",
		"hanzi": "木",
		"cost": 40,
		"summon_time": 1.1,
		"hp": 90.0,
		"damage": 6.0,
		"attack_cooldown": 0.9,
		"speed": 52.0,
		"range": 26.0,
		# Ninguem se machuca com o proprio elemento.
		"immune_to": ["wood"],
		# Imunidade que, em vez de anular, VIRA CURA (o golem de lava e o caso
		# emblematico; a Madeira tambem se nutre de Madeira).
		"heal_from": "wood",
		"heal_per_hit": 8.0,
		"role": "cerco",
		"attack_effect": "slow",
		"slow": 0.30,
		"slow_time": 1.2,
		"visual_scale": 0.95,
		"desc": "Raizes que agarram. Segura a lane sem morrer - cada mordida deixa o alvo mais lento.",
		"counter": "Fogo (e o que a Madeira gera, entao vira cinza). Nunca tente mata-lo com outro golem de Madeira.",
	},
	"fire": {
		"id": "fire",
		"element": "fire",
		"name": "Golem de Lava",
		"short": "Lava",
		"hanzi": "火",
		"cost": 60,
		"summon_time": 1.3,
		"hp": 110.0,
		"damage": 12.0,
		"attack_cooldown": 1.2,
		"speed": 62.0,
		"range": 30.0,
		# REGRA-ASSINATURA DO MODO: o golem de lava e IMUNE a fogo.
		"immune_to": ["fire"],
		# E fogo nao so nao machuca: ele CURA o golem de lava.
		"heal_from": "fire",
		"heal_per_hit": 14.0,
		"role": "dano em area",
		"attack_effect": "splash",
		"splash_radius": 46.0,
		"splash_mult": 0.55,
		"visual_scale": 1.05,
		"desc": "Pedra derretida que anda. Onda de calor atinge em area e o corpo nao sente fogo.",
		"counter": "Agua (ke: a Agua controla o Fogo) ou dano fisico. FOGO E INUTIL - ele cura.",
	},
	"earth": {
		"id": "earth",
		"element": "earth",
		"name": "Golem de Pedra",
		"short": "Pedra",
		"hanzi": "土",
		"cost": 50,
		"summon_time": 1.6,
		"hp": 180.0,
		"damage": 8.0,
		"attack_cooldown": 1.6,
		"speed": 40.0,
		"range": 28.0,
		"immune_to": ["earth"],
		"heal_from": "earth",
		"heal_per_hit": 7.0,
		"role": "tanque",
		"attack_effect": "taunt",
		"visual_scale": 1.20,
		"desc": "Muralha que anda. Absorve o dano da lane e provoca os golems inimigos para si.",
		"counter": "Metal (ke: o Metal perfura a Terra) - ignora parte da armadura natural de pedra.",
	},
	"metal": {
		"id": "metal",
		"element": "metal",
		"name": "Golem de Aco",
		"short": "Aco",
		"hanzi": "金",
		"cost": 55,
		"summon_time": 1.2,
		"hp": 100.0,
		"damage": 14.0,
		"attack_cooldown": 1.0,
		"speed": 58.0,
		"range": 34.0,
		"immune_to": ["metal"],
		"heal_from": "metal",
		"heal_per_hit": 8.0,
		"role": "perfurante",
		"attack_effect": "armor_pierce",
		"armor_pierce": 0.60,
		"visual_scale": 1.0,
		"desc": "Laminas com pernas. Ignora 60% da armadura - e o que abre tanques.",
		"counter": "Fogo (ke: o Fogo funde o Metal). Fragil contra enxame.",
	},
	"water": {
		"id": "water",
		"element": "water",
		"name": "Golem de Mare",
		"short": "Mare",
		"hanzi": "水",
		"cost": 45,
		"summon_time": 1.0,
		"hp": 95.0,
		"damage": 7.0,
		"attack_cooldown": 0.8,
		"speed": 56.0,
		"range": 40.0,
		"immune_to": ["water"],
		"heal_from": "water",
		"heal_per_hit": 9.0,
		"role": "controle",
		"attack_effect": "pull",
		"pull_force": 90.0,
		"visual_scale": 1.0,
		"desc": "Corrente viva. Puxa o alvo para dentro do proprio rio - isola quem se afastou.",
		"counter": "Terra (ke: a Terra contem a Agua). Pouco dano: e uma unidade de utilidade.",
	},
}

## Elemento que o golem de lava representa (usado pelos testes/UI para provar a
## regra-assinatura sem espalhar hardcode).
const LAVA_GOLEM := "fire"


# ═══════════════════════════════════════════════════════════════════════════════
# CONSULTAS
# ═══════════════════════════════════════════════════════════════════════════════

static func all_ids() -> Array[String]:
	return ELEMENTS.ORDER.duplicate()


static func has_golem(id: String) -> bool:
	return DATA.has(id)


## Config completa de um golem (copia profunda).
static func get_golem(id: String) -> Dictionary:
	return DATA.get(id, {}).duplicate(true)


static func display_name(id: String) -> String:
	return DATA.get(id, {}).get("name", "?")


static func hanzi(id: String) -> String:
	return DATA.get(id, {}).get("hanzi", "?")


static func cost(id: String) -> int:
	return int(DATA.get(id, {}).get("cost", 0))


static func immune_to(id: String) -> Array:
	return DATA.get(id, {}).get("immune_to", []).duplicate()


static func heal_from(id: String) -> String:
	return DATA.get(id, {}).get("heal_from", "")


## O golem e CURADO por este elemento em vez de ferido?
static func heals_from(id: String, element: String) -> bool:
	return heal_from(id) == element


## Multiplicador de dano de `element` sobre o golem `id`, ja com a imunidade do
## proprio golem. 0.0 = imune.
static func damage_multiplier(id: String, element: String) -> float:
	if immune_to(id).has(element):
		return ELEMENTS.MULT_IMMUNE
	var own: String = DATA.get(id, {}).get("element", "")
	return ELEMENTS.damage_multiplier(element, own, "")


## Golems cujo elemento e CONTROLADO por `element` - ou seja, os que este
## elemento mata rapido (multiplicador 1.35). Usado pelo HUD de composicao.
static func prey_of(element: String) -> Array[String]:
	var out: Array[String] = []
	for id: String in DATA:
		if DATA[id].get("element", "") == ELEMENTS.controls(element):
			out.append(id)
	return out


static func role(id: String) -> String:
	return DATA.get(id, {}).get("role", "?")


## Verifica as invariantes do catalogo. Retorna "" se OK, ou a descricao do erro.
## Regras checadas:
##   1) um golem por elemento, cobrindo os 5 elementos;
##   2) todo golem e imune ao proprio elemento;
##   3) o golem de lava e imune a fogo E curado por fogo (regra-assinatura);
##   4) todo golem tem contra-jogo documentado e papel definido;
##   5) nenhum golem e imune a TODOS os elementos (tem de haver counterplay).
static func validate() -> String:
	for e: String in ELEMENTS.ORDER:
		if not DATA.has(e):
			return "falta golem do elemento %s" % e
	if DATA.size() != 5:
		return "esperava 5 golems, obteve %d" % DATA.size()
	for id: String in DATA:
		var g: Dictionary = DATA[id]
		var el: String = g.get("element", "")
		if not ELEMENTS.is_valid(el):
			return "%s tem elemento invalido '%s'" % [id, el]
		if not immune_to(id).has(el):
			return "%s nao e imune ao proprio elemento (%s)" % [id, el]
		if immune_to(id).size() >= 5:
			return "%s e imune a todos os elementos (sem counterplay)" % id
		if str(g.get("counter", "")).is_empty():
			return "%s nao documenta contra-jogo" % id
		if str(g.get("role", "")).is_empty():
			return "%s nao define papel na lane" % id
	if not immune_to(LAVA_GOLEM).has("fire"):
		return "o golem de lava nao e imune a fogo"
	if heal_from(LAVA_GOLEM) != "fire":
		return "o golem de lava nao e curado por fogo"
	return ""
