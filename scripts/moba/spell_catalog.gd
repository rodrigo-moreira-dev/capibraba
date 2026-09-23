extends RefCounted
class_name SpellCatalog

## SpellCatalog - as 10 MAGIAS do modo MOBA, formadas por 2 ORBS elementais.
##
## ⚠️ `--headless --script` NÃO registra classes globais: toda referência a outro
## `class_name` precisa vir de `preload` (mesmo motivo documentado em
## tests/netcode/validate_scripts.gd). Por isso o preload abaixo.
const ELEMENTS := preload("res://scripts/moba/elements.gd")

## MODELO (Invoker-like, mas simples):
##   - O jogador tem 5 orbs, uma por elemento (五行).
##   - Uma magia é a combinação de EXATAMENTE 2 orbs.
##   - A ORDEM NÃO IMPORTA nesta primeira versão → C(5,2) = 10 magias.
##     A chave canônica é o par ordenado alfabeticamente (ver `key_for`).
##   - Evolução futura (documentada, NÃO implementada): a mesma dupla em ordem
##     invertida desbloquearia um segundo tier (20 magias). O campo `ordered_tier`
##     reserva o espaço para isso sem mudar a chave da UI.
##
## Cada magia tem o nome de um SENTIMENTO/EMOÇÃO HUMANA. A emoção não é
## decoração: ela explica mecanicamente por que aqueles dois elementos juntos
## produzem aquele efeito (`why`), e o glifo (`hanzi`) é a forma que o jogador
## aprende a reconhecer. Fonte de verdade dos nomes e números:
## `docs/cinco_elementos.md` §5.1/§5.2.
##
## REGRAS NUMÉRICAS TRANSVERSAIS (do doc, respeitadas aqui):
##   1. Nenhuma magia cura E dá dano ao mesmo tempo.
##   2. Toda magia tem wind-up de 0.25–0.45 s (telegrafado, Invariant G4).
##   3. Hit-stop 40 ms comum / 80 ms em Êxtase, Fúria e Inveja refletindo (G1).
##   4. Nenhum CC dura mais de 1.5 s em JOGADOR (golems podem levar mais).
##   5. Magias de utilidade (Apego, Esperança, Ternura) causam 0 em estrutura.

## Tipo de conjuração: define quais `values` a mágica usa e como o jogador a
## resolve. Mantém o número de caminhos de código pequeno e legível.
##   BURST      - dano instantâneo em área (no ponto mirado ou ao redor de si)
##   ZONE       - cria uma zona persistente no chão
##   SELF       - efeito imediato no conjurador (buff / mobilidade / escudo)
##   PROJECTILE - projétil que viaja e aplica no impacto
##   SUMMON     - aura que fortalece golems e aliados
enum CastType { BURST, ZONE, SELF, PROJECTILE, SUMMON }
## Tipo de efeito (para cor, som e veredito elemental no HUD).
enum Effect { DAMAGE, HEAL, BUFF, SLOW, KNOCKBACK, SUMMON, MOVEMENT, SHIELD, SILENCE }

const MAX_ORBS := 2

## Escala de referência do doc: o mago tem `power` = dano mágico de 40 no início.
## Os multiplicadores abaixo (`dmg_mult`) são relativos a essa potência.
const BASE_POWER := 40.0


# ═══════════════════════════════════════════════════════════════════════════════
# AS 10 MAGIAS (docs/cinco_elementos.md §5.1 e §5.2)
# ═══════════════════════════════════════════════════════════════════════════════
# `values` por cast_type:
#   BURST      : dmg_mult, radius, knockback, burn_dps, burn_time,
#                exec_threshold, armor_pierce, has_silence, silence_time,
#                extinguish_fire, strips_buffs, armor_break, armor_break_time,
#                greed_mark, greed_mark_time, self_haste, self_haste_time
#   ZONE       : dmg_mult, radius, duration, tick, slow, root_time,
#                blocks_dash, structure_bonus, ash_core
#   SELF       : duration, absorb_mult, reflect_ratio, reflects_projectiles,
#                bonus_damage, armor_bonus, regen_mult, has, haste
#   PROJECTILE : dmg_mult, speed, max_range, slow, slow_time, pierce,
#                pulls_to_caster, pull_distance, root_time

const SPELLS := {
	# ── 1. 木 + 火 · Madeira + Fogo ───────────────────────────────────────────
	"fire_wood": {
		"id": "fire_wood",
		"name": "Êxtase",
		"hanzi": "喜",
		"elements": ["wood", "fire"],
		"cast_type": CastType.BURST,
		"effect": Effect.DAMAGE,
		"role": "burst",
		"mana": 40.0,
		"cooldown": 9.0,
		"range": 150.0,
		"aimed": true,
		"windup": 0.45,
		"hitstop": 0.08,
		"values": {
			"dmg_mult": 2.4, "radius": 52.0, "knockback": 160.0,
			"burn_dps": 3.0, "burn_time": 3.0,
		},
		"desc": "Explosão única de madeira em chamas (2,4× o seu dano mágico) em cone curto. Aplica Ignisar: 3 de dano/s por 3 s.",
		"why": "生: a Madeira alimenta o Fogo. É o pico de prazer do ciclo — energia demais, de repente, sem controle.",
		"ordered_tier": "",
	},
	# ── 2. 火 + 土 · Fogo + Terra ─────────────────────────────────────────────
	"earth_fire": {
		"id": "earth_fire",
		"name": "Amargura",
		"hanzi": "苦",
		"elements": ["fire", "earth"],
		"cast_type": CastType.ZONE,
		"effect": Effect.DAMAGE,
		"role": "anti_creep",
		"mana": 35.0,
		"cooldown": 11.0,
		"range": 220.0,
		"aimed": true,
		"windup": 0.40,
		"hitstop": 0.04,
		"values": {
			"dmg_mult": 1.1, "radius": 90.0, "duration": 4.0, "tick": 0.4,
			"structure_bonus": 0.50, "ash_core": true,
		},
		"desc": "Arremessa uma zona que arde por 4 s (1,1× de dano mágico por segundo). +50% contra estruturas. Ao expirar, deixa um núcleo de Cinza que cura.",
		"why": "Fogo reduz a cinza, e cinza é Terra (生). Amargura é o gosto do que sobra depois que tudo queimou — um resíduo que continua doendo e desmancha o que foi construído.",
		"ordered_tier": "",
	},
	# ── 3. 火 + 金 · Fogo + Metal ────────────────────────────────────────────
	"fire_metal": {
		"id": "fire_metal",
		"name": "Fúria",
		"hanzi": "怒",
		"elements": ["fire", "metal"],
		"cast_type": CastType.BURST,
		"effect": Effect.DAMAGE,
		"role": "anti_armor",
		"mana": 45.0,
		"cooldown": 14.0,
		"range": 60.0,
		"aimed": true,
		"windup": 0.30,
		"hitstop": 0.08,
		"values": {
			"dmg_mult": 2.0, "radius": 40.0, "knockback": 120.0,
			"armor_pierce": 1.0, "exec_threshold": 0.15,
		},
		"desc": "Golpe melee curto (2,0× o seu dano mágico) que IGNORA 100% da armadura e EXECUTA golem abaixo de 15% de vida.",
		"why": "Fogo funde Metal (克). Fúria é a raiva que atravessa a guarda: pune quem confiou na própria couraça.",
		"ordered_tier": "",
	},
	# ── 4. 水 + 火 · Água + Fogo ─────────────────────────────────────────────
	"fire_water": {
		"id": "fire_water",
		"name": "Melancolia",
		"hanzi": "悲",
		"elements": ["fire", "water"],
		"cast_type": CastType.BURST,
		"effect": Effect.SILENCE,
		"role": "cc",
		"mana": 35.0,
		"cooldown": 12.0,
		"range": 120.0,
		"aimed": true,
		"windup": 0.35,
		"hitstop": 0.04,
		"values": {
			"dmg_mult": 1.0, "radius": 46.0, "knockback": 0.0,
			"has_silence": true, "silence_time": 1.5,
			"strips_buffs": true, "self_haste": 0.25, "self_haste_time": 1.5,
		},
		"desc": "Nuvem de vapor: 1,0× de dano, SILENCE por 1,5 s (proíbe magia), apaga zonas de Fogo e anula cura por 3 s. Você ganha +25% de velocidade.",
		"why": "Água apaga Fogo (克). Melancolia é o oposto exato de Êxtase: o fogo não acende, a cura não vem, e sobra só o vapor.",
		"ordered_tier": "",
	},
	# ── 5. 木 + 金 · Madeira + Metal ─────────────────────────────────────────
	"metal_wood": {
		"id": "metal_wood",
		"name": "Nostalgia",
		"hanzi": "恋",
		"elements": ["wood", "metal"],
		"cast_type": CastType.PROJECTILE,
		"effect": Effect.SLOW,
		"role": "catch",
		"mana": 30.0,
		"cooldown": 10.0,
		"range": 260.0,
		"aimed": true,
		"windup": 0.25,
		"hitstop": 0.04,
		"values": {
			"dmg_mult": 0.8, "speed": 420.0, "max_range": 260.0,
			"pulls_to_caster": true, "pull_distance": 140.0, "root_time": 0.5,
		},
		"desc": "Lança uma linha de 260 px: 0,8× de dano e PUXA o alvo 140 px na sua direção, com Enraizar 0,5 s ao fim.",
		"why": "Metal corta Madeira (克). Nostalgia é a lembrança que te arranca do lugar: puxa o alvo de volta ao ponto onde você quer que ele esteja.",
		"ordered_tier": "",
	},
	# ── 6. 水 + 金 · Água + Metal ────────────────────────────────────────────
	"metal_water": {
		"id": "metal_water",
		"name": "Frieza",
		"hanzi": "冷",
		"elements": ["metal", "water"],
		"cast_type": CastType.BURST,
		"effect": Effect.DAMAGE,
		"role": "anti_magic",
		"mana": 45.0,
		"cooldown": 16.0,
		"range": 90.0,
		"aimed": true,
		"windup": 0.25,
		"hitstop": 0.04,
		"values": {
			"dmg_mult": 1.6, "radius": 44.0, "knockback": 0.0,
			"strips_buffs": true, "armor_break": 6.0, "armor_break_time": 3.0,
			"greed_mark": true, "greed_mark_time": 4.0,
		},
		"desc": "Toque de 90 px: 1,6× de dano, REMOVE todos os buffs, −6 de armadura por 3 s e aplica Selo 金 (sem escudos por 4 s).",
		"why": "Metal gera Água (生) — o metal frio condensa. Frieza é a ausência total de calor: remove armadura e magia ao mesmo tempo, sem drama.",
		"ordered_tier": "",
	},
	# ── 7. 土 + 金 · Terra + Metal ───────────────────────────────────────────
	"earth_metal": {
		"id": "earth_metal",
		"name": "Inveja",
		"hanzi": "妒",
		"elements": ["earth", "metal"],
		"cast_type": CastType.SELF,
		"effect": Effect.SHIELD,
		"role": "reflect",
		"mana": 40.0,
		"cooldown": 15.0,
		"range": 100.0,
		"aimed": false,
		"windup": 0.30,
		"hitstop": 0.08,
		"values": {
			"duration": 3.0, "absorb_mult": 1.8, "reflect_ratio": 0.60,
		},
		"desc": "Escudo que absorve 1,8× o seu dano mágico por 3 s e REFLETE 60% de todo dano recebido (inclusive projéteis). Não reflete dano de zona no chão.",
		"why": "Metal nasce da Terra (生) — o minério é o que a terra esconde. Inveja é querer o que o outro tem: eu devolvo o que você me deu.",
		"ordered_tier": "",
	},
	# ── 8. 木 + 水 · Madeira + Água ──────────────────────────────────────────
	"water_wood": {
		"id": "water_wood",
		"name": "Esperança",
		"hanzi": "望",
		"elements": ["wood", "water"],
		"cast_type": CastType.SELF,
		"effect": Effect.HEAL,
		"role": "sustain",
		"mana": 30.0,
		"cooldown": 12.0,
		"range": 200.0,
		"aimed": false,
		"windup": 0.40,
		"hitstop": 0.0,
		"values": {
			"duration": 5.0, "regen_mult": 0.45, "haste": 0.20,
			"golem_heal_bonus": 0.50,
		},
		"desc": "Cura 18/s por 5 s (90 no total) e +20% de velocidade de ataque. Em golems aliados a cura é +50% e eles ficam imunes a knockback.",
		"why": "Água nutre Madeira (生). Esperança é a única emoção do conjunto que CONSTRÓI em vez de gastar: cresce devagar e não tem pico.",
		"ordered_tier": "",
	},
	# ── 9. 土 + 水 · Terra + Água ────────────────────────────────────────────
	"earth_water": {
		"id": "earth_water",
		"name": "Apego",
		"hanzi": "执",
		"elements": ["earth", "water"],
		"cast_type": CastType.ZONE,
		"effect": Effect.SLOW,
		"role": "zone_control",
		"mana": 35.0,
		"cooldown": 13.0,
		"range": 240.0,
		"aimed": true,
		"windup": 0.35,
		"hitstop": 0.0,
		"values": {
			"dmg_mult": 0.0, "radius": 110.0, "duration": 3.5, "tick": 0.25,
			"slow": 0.45, "root_time": 1.2, "blocks_dash": true,
		},
		"desc": "Zona de negação pura: −45% de velocidade e Enraizar 1,2 s em quem entrar (uma vez por alvo). Bloqueia dash pela borda. NÃO causa dano.",
		"why": "Terra barra Água (克). Apego é o que não deixa ir: prende o alvo no lugar e o impede de atravessar.",
		"ordered_tier": "",
	},
	# ── 10. 木 + 土 · Madeira + Terra ────────────────────────────────────────
	"earth_wood": {
		"id": "earth_wood",
		"name": "Ternura",
		"hanzi": "柔",
		"elements": ["wood", "earth"],
		"cast_type": CastType.SUMMON,
		"effect": Effect.SUMMON,
		"role": "summon_support",
		"mana": 25.0,
		"cooldown": 8.0,
		"range": 180.0,
		"aimed": false,
		"windup": 0.30,
		"hitstop": 0.0,
		"values": {
			"radius": 180.0, "duration": 6.0, "is_aura": true,
			"bonus_damage": 0.20, "armor_bonus": 0.25,
			"golem_regen": 0.03,
		},
		"desc": "Aura que segue você por 6 s: +20% de dano e +25% de armadura para golems e aliados. Golems dentro dela regeneram 3% do HP máximo por segundo e não sofrem knockback.",
		"why": "Madeira rompe a Terra (克) — mas quando as duas trabalham juntas, uma cobre e a outra segura. Ternura não machuca: só fortalece quem está do seu lado.",
		"ordered_tier": "",
	},
}

## Os 10 pares canônicos (ordem alfabética de id de elemento) — usado pelos
## testes e pela UI para provar que a cobertura é completa.
const CANONICAL_PAIRS: Array[String] = [
	"fire_wood",   # 木 + 火
	"earth_fire",  # 火 + 土
	"fire_metal",  # 火 + 金
	"fire_water",  # 水 + 火
	"metal_wood",  # 木 + 金
	"metal_water", # 水 + 金
	"earth_metal", # 土 + 金
	"water_wood",  # 木 + 水
	"earth_water", # 土 + 水
	"earth_wood",  # 木 + 土
]


# ═══════════════════════════════════════════════════════════════════════════════
# CONSULTAS
# ═══════════════════════════════════════════════════════════════════════════════

## Chave canônica de uma dupla de orbs. A ORDEM NÃO IMPORTA:
## key_for("fire", "wood") == key_for("wood", "fire") == "fire_wood".
static func key_for(a: String, b: String) -> String:
	var pair := [a, b]
	pair.sort()
	return "%s_%s" % [pair[0], pair[1]]


## Config da magia de uma dupla de orbs. {} se a dupla não forma magia (ex.:
## dois orbs iguais, ou id inválido).
static func get_spell_for(a: String, b: String) -> Dictionary:
	if a == b or not ELEMENTS.is_valid(a) or not ELEMENTS.is_valid(b):
		return {}
	return SPELLS.get(key_for(a, b), {}).duplicate(true)


static func get_spell(id: String) -> Dictionary:
	return SPELLS.get(id, {}).duplicate(true)


static func has_spell(id: String) -> bool:
	return SPELLS.has(id)


static func all_ids() -> Array[String]:
	var ids: Array[String] = []
	for k: String in SPELLS:
		ids.append(k)
	return ids


static func count() -> int:
	return SPELLS.size()


## Todas as duplas de orbs que NÃO formam magia (mesmo orb duas vezes) — para o
## HUD explicar por que a dupla selecionada não conjura.
static func is_legal_pair(a: String, b: String) -> bool:
	return a != b and ELEMENTS.is_valid(a) and ELEMENTS.is_valid(b)


## As magias que usam este elemento (cada elemento participa de 4 pares).
static func spells_with_element(element_id: String) -> Array[String]:
	var out: Array[String] = []
	for id: String in SPELLS:
		var els: Array = SPELLS[id].get("elements", [])
		if els.has(element_id):
			out.append(id)
	return out


## Verifica a cobertura: exatamente as 10 combinações 2-a-2, sem falta nem
## duplicata. Retorna "" se OK, ou a descrição do problema.
static func validate_coverage() -> String:
	if SPELLS.size() != 10:
		return "esperava 10 magias, obteve %d" % SPELLS.size()
	var expected: Array[String] = []
	for i in ELEMENTS.ORDER.size():
		for j in range(i + 1, ELEMENTS.ORDER.size()):
			expected.append(key_for(ELEMENTS.ORDER[i], ELEMENTS.ORDER[j]))
	expected.sort()
	var actual := all_ids()
	actual.sort()
	if actual != expected:
		return "pares divergentes: esperado %s, obtido %s" % [str(expected), str(actual)]
	# Invariante: todo nome de magia é uma emoção ÚNICA e todo glifo tem 1 hanzi.
	var names := {}
	for id: String in SPELLS:
		var s: Dictionary = SPELLS[id]
		var nm: String = s.get("name", "")
		if names.has(nm):
			return "nome de emoção duplicado: %s" % nm
		names[nm] = true
		if str(s.get("hanzi", "")).length() != 1:
			return "%s não tem exatamente 1 hanzi" % id
		if str(s.get("role", "")).is_empty():
			return "%s não define papel mecânico" % id
	return ""


## Texto da receita para o HUD, ex.: "木 + 火" (ordem canônica do ciclo 生).
static func recipe_text(spell_id: String) -> String:
	var s: Dictionary = SPELLS.get(spell_id, {})
	if s.is_empty():
		return ""
	var els: Array = s.get("elements", [])
	var ordered: Array[String] = []
	for e: String in ELEMENTS.ORDER:
		if els.has(e):
			ordered.append(ELEMENTS.hanzi(e))
	return " + ".join(ordered)


## Dano final de uma magia com a potência `power` do conjurador, já com a matriz
## elemental contra `defender_element` / `defender_immune`.
static func spell_damage(spell_id: String, power: float, attacker_element: String,
		defender_element: String, defender_immune: Array = []) -> float:
	var s: Dictionary = SPELLS.get(spell_id, {})
	if s.is_empty():
		return 0.0
	var mult: float = float(s.get("values", {}).get("dmg_mult", 0.0))
	if mult <= 0.0:
		return 0.0
	var raw := power * mult
	return raw * ELEMENTS.damage_multiplier_vs_list(attacker_element, defender_element, defender_immune)


## O elemento "principal" da magia (seu "veículo": o mais avançado no ciclo 生).
static func primary_element(spell_id: String) -> String:
	var s: Dictionary = SPELLS.get(spell_id, {})
	if s.is_empty():
		return ""
	var els: Array = s.get("elements", [])
	if els.is_empty():
		return ""
	var best := ""
	var best_i := -1
	for e: String in els:
		var i := ELEMENTS.index_of(e)
		if i > best_i:
			best_i = i
			best = e
	return best
