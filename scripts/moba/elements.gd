extends RefCounted
class_name Elements

## Elements - os CINCO ELEMENTOS CHINESES (五行 Wu Xing) como sistema de jogo.
##
## Esta é a fonte única de verdade dos elementos no minigame MOBA. Nada aqui
## depende de nós: é dados + regras puras, para poder ser consultado tanto pelo
## jogador quanto pelo gerente (autoridade) quanto pelo HUD.
##
## FILOSOFIA (homenagem respeitosa, não pretensão de fidelidade à tradição):
##   - 生 (shēng) = ciclo de GERAÇÃO: cada elemento alimenta o seguinte.
##       Madeira → Fogo → Terra → Metal → Água → Madeira
##   - 克 (kè)   = ciclo de CONTROLE: cada elemento domina outro.
##       Madeira → Terra → Água → Fogo → Metal → Madeira
## Esses dois ciclos são o "pedra-papel-tesoura-plus" do modo: TODA interação
## elemental de dano é resolvida por eles (ver `damage_multiplier`).
##
## IDENTIDADE VISUAL: cada elemento tem um HANZI (forma), uma SILHUETA
## geométrica própria e uma cor pastel. O jogador NUNCA depende de cor para
## distinguir elementos (requisito de daltonismo) — hanzi + silhueta + cor vão
## sempre juntos. Ver docs/cinco_elementos.md.

## Ordem canônica do ciclo 生 (geração). O último gera o primeiro.
const ORDER: Array[String] = ["wood", "fire", "earth", "metal", "water"]

## ── DADOS DOS ELEMENTOS ───────────────────────────────────────────────────────
## multiplier_*: dano por contexto (ver damage_multiplier).
const DATA := {
	"wood": {
		"id": "wood",
		"hanzi": "木",
		"pinyin": "mù",
		"name": "Madeira",
		"direction": "Leste",
		"season": "Primavera",
		"emotion_tcm": "Raiva contida",
		"organ": "Fígado",
		"movement": "crescer, expandir, flexibilizar",
		# Cor pastel: verde-menta, deliberadamente MAIS CLARO e menos saturado
		# que o verde funcional de sucesso/cura (#4CD964).
		"color": Color(0.659, 0.874, 0.690),
		"color_deep": Color(0.318, 0.510, 0.396),
		# Silhueta: vertical, ramificada, pontuda para cima.
		"shape": "vertical_ramificado",
		"playstyle": "Crescimento e cerco. Enfraquecer o rival aos poucos e converter tempo em território — vence quem aguenta a partida longa.",
		"creep_role": "Lentidão e cura; segura a lane sem morrer.",
		"counterplay": "Queimado por Fogo antes de crescer; a Madeira não tem burst para punir quem se posiciona bem.",
	},
	"fire": {
		"id": "fire",
		"hanzi": "火",
		"pinyin": "huǒ",
		"name": "Fogo",
		"direction": "Sul",
		"season": "Verão",
		"emotion_tcm": "Alegria excessiva",
		"organ": "Coração",
		"movement": "ascender, transformar, consumir",
		# Cor pastel: coral/rosado. Não é o vermelho de dano (#E63A2E) nem o
		# laranja de carga (#FF8C1A).
		"color": Color(0.941, 0.702, 0.627),
		"color_deep": Color(0.639, 0.369, 0.318),
		"shape": "triangular_ascendente",
		"playstyle": "Pressão e burst. Ritmo alto, janelas curtas — força erro antes que o rival escale.",
		"creep_role": "Dano em área; empurra a lane, mas é frágil.",
		"counterplay": "Apagado por Água; sem alcance confiável contra metal.",
	},
	"earth": {
		"id": "earth",
		"hanzi": "土",
		"pinyin": "tǔ",
		"name": "Terra",
		"direction": "Centro",
		"season": "Transição (fim do verão)",
		"emotion_tcm": "Preocupação, ruminação",
		"organ": "Baço/Estômago",
		"movement": "estabilizar, assentar, nutrir",
		# Cor pastel: areia/dourado claro. Distinta do amarelo de aviso (#FFD23F)
		# por ser bem mais dessaturada e clara.
		"color": Color(0.847, 0.753, 0.541),
		"color_deep": Color(0.573, 0.510, 0.404),
		"shape": "bloco_quadrado",
		"playstyle": "Ancoragem e utilidade. Ocupa espaço, converte recursos em vantagem e nega o mapa.",
		"creep_role": "Tanque; absorve dano e segura a linha de frente.",
		"counterplay": "Perfuração de Madeira; mobilidade baixa o deixa exposto a cerco.",
	},
	"metal": {
		"id": "metal",
		"hanzi": "金",
		"pinyin": "jīn",
		"name": "Metal",
		"direction": "Oeste",
		"season": "Outono",
		"emotion_tcm": "Tristeza, luto",
		"organ": "Pulmão",
		"movement": "cortar, condensar, refinar",
		# Cor pastel: cinza-azulado frio. Não é o ciano de teleporte (#4DC9FF).
		"color": Color(0.812, 0.839, 0.894),
		"color_deep": Color(0.416, 0.447, 0.545),
		"shape": "losango_afiado",
		"playstyle": "Cirurgia. Alcance, corte preciso e escudo — pune erro de posicionamento com uma linha fina.",
		"creep_role": "Perfurante de armadura; abre tanques.",
		"counterplay": "Fundido por Fogo; dano concentrado em alvo único sofre contra enxame.",
	},
	"water": {
		"id": "water",
		"hanzi": "水",
		"pinyin": "shuǐ",
		"name": "Água",
		"direction": "Norte",
		"season": "Inverno",
		"emotion_tcm": "Medo, prudência",
		"organ": "Rim",
		"movement": "ceder, fluir, adaptar",
		# Cor pastel: azul-lavanda. Não é o azul de defesa (#3FA9F5) nem o ciano.
		"color": Color(0.663, 0.722, 0.910),
		"color_deep": Color(0.310, 0.400, 0.608),
		"shape": "onda_curva",
		"playstyle": "Controle e paciência. Lento, adaptativo, ganha a lane negando-a — vence por atrito.",
		"creep_role": "Controle de área; desacelera e isola.",
		"counterplay": "Contido por Terra; lento para converter domínio em abate.",
	},
}

## Cores pastel de destaque (elemento + clarão). Usadas pelo rio, golems e HUD.
const ALERT_COLOR := Color(1.0, 0.85, 0.45)   # faixa de aviso do rio (não é cor de elemento)


# ═══════════════════════════════════════════════════════════════════════════════
# CONSULTAS BÁSICAS
# ═══════════════════════════════════════════════════════════════════════════════

static func all_ids() -> Array[String]:
	return ORDER.duplicate()


static func is_valid(id: String) -> bool:
	return DATA.has(id)


## Config completa de um elemento (cópia, para o consumidor não mutar o estado).
static func get_element(id: String) -> Dictionary:
	return DATA.get(id, {}).duplicate(true)


static func hanzi(id: String) -> String:
	return DATA.get(id, {}).get("hanzi", "?")


static func display_name(id: String) -> String:
	return DATA.get(id, {}).get("name", "?")


static func color(id: String) -> Color:
	return DATA.get(id, {}).get("color", Color.WHITE)


static func color_deep(id: String) -> Color:
	return DATA.get(id, {}).get("color_deep", Color.BLACK)


static func shape(id: String) -> String:
	return DATA.get(id, {}).get("shape", "?")


static func index_of(id: String) -> int:
	return ORDER.find(id)


# ═══════════════════════════════════════════════════════════════════════════════
# OS DOIS CICLOS (生 shēng / 克 kè) — o coração mecânico do modo
# ═══════════════════════════════════════════════════════════════════════════════

## 生 (shēng) — quem este elemento GERA/alimenta.
static func generates(id: String) -> String:
	var i := ORDER.find(id)
	if i < 0:
		return ""
	return ORDER[(i + 1) % ORDER.size()]


## Quem GERA este elemento (o predecessor no ciclo 生).
static func generated_by(id: String) -> String:
	var i := ORDER.find(id)
	if i < 0:
		return ""
	return ORDER[(i - 1 + ORDER.size()) % ORDER.size()]


## 克 (kè) — quem este elemento CONTROLA/domina.
## O ciclo de controle tem o MESMO passo do ciclo de geração: cada elemento
## controla aquele que está dois passos à frente na roda.
static func controls(id: String) -> String:
	var i := ORDER.find(id)
	if i < 0:
		return ""
	return ORDER[(i + 2) % ORDER.size()]


## Quem CONTROLA este elemento (o antagonista no ciclo 克).
static func controlled_by(id: String) -> String:
	var i := ORDER.find(id)
	if i < 0:
		return ""
	return ORDER[(i - 2 + ORDER.size()) % ORDER.size()]


# ═══════════════════════════════════════════════════════════════════════════════
# MATRIZ DE DANO E IMUNIDADE
# ═══════════════════════════════════════════════════════════════════════════════
# Regras, em ordem de prioridade:
#   1) IMUNIDADE: o alvo é imune ao próprio elemento  → 0.0 de dano
#      (o golem de lava de Fogo é o exemplo canônico do modo).
#   2) 克 (controle): atacante controla o alvo           → 1.35
#   3) 生 (geração):  atacante gera o alvo               → 0.85 (o alvo é nutrido)
#   4) mesmo elemento (não-imune, ex.: jogador)          → 0.25
#   5) o resto                                           → 1.0
#
# Números alinhados com docs/cinco_elementos.md §3.3 (matriz 5×5 única).
#
# `defender_immune` é passado SEPARADO de `defender` porque um golem de fogo
# tem `immune_to = "fire"`, e a imunidade precisa vencer qualquer multiplicador.

const MULT_CONTROLS  := 1.35
const MULT_GENERATES := 0.85
const MULT_SAME      := 0.25
const MULT_NEUTRAL   := 1.0
const MULT_IMMUNE    := 0.0


## Dano de `attacker` sobre `defender`, com imunidade explícita do defensor.
static func damage_multiplier(attacker: String, defender: String, defender_immune: String = "") -> float:
	if defender_immune != "" and attacker == defender_immune:
		return MULT_IMMUNE
	if attacker == defender:
		return MULT_SAME
	if controls(attacker) == defender:
		return MULT_CONTROLS
	if generates(attacker) == defender:
		return MULT_GENERATES
	return MULT_NEUTRAL


## Conveniência: a imunidade do defensor está contida na lista `immune_to`.
static func damage_multiplier_vs_list(attacker: String, defender: String, immune_to: Array) -> float:
	if immune_to.has(attacker):
		return MULT_IMMUNE
	return damage_multiplier(attacker, defender, "")


## O elemento atacante é ANULADO por este alvo? (feedback: "imune!" no impacto)
static func is_immune(attacker: String, immune_to: Array) -> bool:
	return immune_to.has(attacker)


## Texto curto do veredito elemental, para o HUD/telemetria ensinar o jogador.
static func verdict_text(mult: float) -> String:
	if mult <= 0.0:
		return "IMUNE"
	if mult > 1.0:
		return "CRAVA (克)"
	if mult < 0.5:
		return "NUTRIDO (生)"
	if mult < 1.0:
		return "RESISTE"
	return "NEUTRO"
