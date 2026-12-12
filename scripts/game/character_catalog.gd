extends RefCounted
class_name CharacterCatalog

## CharacterCatalog - os 8 arquétipos e os 24 itens do Núcleo Universal
## (docs/nucleo_universal.md §7–§8).
##
## Arquétipo = visual + 3 itens fixos, um de cada eixo: Ataque (J), Utilidade
## (K) e Defesa (L). O modo Default (beta) usa só os arquétipos. O Custom (fase
## N6) monta 3 dos 24 itens: Eixo (1 por eixo) ou Livre (sem repetir item).
## O host SEMPRE valida com `sanitize`.

const MAX_ITEMS := 3

const AXES := ["attack", "utility", "defense"]
const AXIS_NAMES := {"attack": "Ataque", "utility": "Utilidade", "defense": "Defesa"}

## Ordem de exibição (lobby): a mesma do documento.
const ORDER := ["ninja", "rushdown", "demonio", "tanque", "suporte", "armadilheiro", "mobilidade", "controle"]

const CHARACTERS := {
	"ninja": {
		"name": "Ninja", "role": "Assassino", "verb": "emboscar",
		"items": ["armas_ninja", "botas_ninja", "jutsus_ninja"],
	},
	"rushdown": {
		"name": "Rushdown", "role": "Rushdown", "verb": "avançar",
		"items": ["luvas_impacto", "botas_investida", "colar_furia"],
	},
	"demonio": {
		"name": "Demônio", "role": "Zoner", "verb": "posicionar",
		"items": ["bola_de_fogo", "selo", "espelho"],
	},
	"tanque": {
		"name": "Tanque", "role": "Tanque", "verb": "resistir",
		"items": ["martelo", "brado", "couraca"],
	},
	"suporte": {
		"name": "Suporte", "role": "Suporte", "verb": "sustentar",
		"items": ["cajado_luz", "vinculo", "santuario"],
	},
	"armadilheiro": {
		"name": "Armadilheiro", "role": "Armadilheiro", "verb": "preparar",
		"items": ["detonador", "rede", "isca"],
	},
	"mobilidade": {
		"name": "Mobilidade", "role": "Mobilidade", "verb": "reposicionar",
		"items": ["asas", "salto_duplo", "gancho"],
	},
	"controle": {
		"name": "Controle", "role": "Controle", "verb": "interromper",
		"items": ["cetro_gelo", "onda_choque", "aura_lenta"],
	},
}

## `button`: onde a ativa fica (J/K/L, "dash" = substitui o dash, "pulo", "gesto").
const ITEMS := {
	# 1 · Ninja
	"armas_ninja":  {"name": "Armas do Ninja", "axis": "attack", "button": "J/K",
		"desc": "Kunai (J): Dano, parry de frente · Shuriken (K): Dano, crava e é recolhida"},
	"botas_ninja":  {"name": "Botas do Ninja", "axis": "utility", "button": "contato",
		"desc": "Escalada em parede e teto · 3 cargas de stamina · slide +50%"},
	"jutsus_ninja": {"name": "Jutsus Ninja", "axis": "defense", "button": "L",
		"desc": "Kawarimi: janela 0,30 s, reaparece atrás · invisível (baixo parado 2 s)"},
	# 2 · Rushdown
	"luvas_impacto": {"name": "Luvas de Impacto", "axis": "attack", "button": "J",
		"desc": "Combo de 3: o 3º é Dano se os 2 primeiros conectaram · Ímpeto: +1 stamina"},
	"botas_investida": {"name": "Botas de Investida", "axis": "utility", "button": "dash",
		"desc": "Investida: dash que empurra quem atravessa · Corrida: combo começa no 2º"},
	"colar_furia":  {"name": "Colar da Fúria", "axis": "defense", "button": "L",
		"desc": "Contra-ataque: janela 0,25 s · Sangue Quente sem escudo"},
	# 3 · Demônio
	"bola_de_fogo": {"name": "Bola de Fogo", "axis": "attack", "button": "J",
		"desc": "Segurar carrega; cheia = Dano (1 stamina) · Recuo de 1 tile"},
	"selo":         {"name": "Selo", "axis": "utility", "button": "K",
		"desc": "Lança; 2ª pressão teleporta · Troca de lugar com quem tocar"},
	"espelho":      {"name": "Espelho", "axis": "defense", "button": "L",
		"desc": "Reflexo: janela 0,30 s reflete projéteis · Olho: marca 2 s"},
	# 4 · Tanque
	"martelo":      {"name": "Martelo Pesado", "axis": "attack", "button": "J",
		"desc": "Golpe lento em área: Dano · no ar, Queda pesada · Tremor"},
	"brado":        {"name": "Brado", "axis": "utility", "button": "K",
		"desc": "Empurrão em área · Firmeza: só Dano interrompe a meditação"},
	"couraca":      {"name": "Couraça", "axis": "defense", "button": "L",
		"desc": "Bloqueio 360° (0,30 s), atordoa o atacante · Peso: −40% de empurrão"},
	# 5 · Suporte
	"cajado_luz":   {"name": "Cajado de Luz", "axis": "attack", "button": "J",
		"desc": "Raio: Dano no inimigo, escudo no aliado · Empatia"},
	"vinculo":      {"name": "Vínculo", "axis": "utility", "button": "K",
		"desc": "Elo: teleporta para perto do jogador mirado · Sintonia: +1 stamina"},
	"santuario":    {"name": "Santuário", "axis": "defense", "button": "L",
		"desc": "Janela 0,30 s abre zona de 3 s · Refúgio: meditação em 1,5 s"},
	# 6 · Armadilheiro
	"detonador":    {"name": "Detonador", "axis": "attack", "button": "J",
		"desc": "Explode redes e clone (Dano) · Economia: −30% de recarga"},
	"rede":         {"name": "Rede", "axis": "utility", "button": "K",
		"desc": "Armadilha que imobiliza 1 s · Camuflagem depois de 3 s"},
	"isca":         {"name": "Isca", "axis": "defense", "button": "L",
		"desc": "Clone + desliza 2 tiles; golpe no clone atordoa · Eco: revela"},
	# 7 · Mobilidade
	"asas":         {"name": "Asas Planadoras", "axis": "attack", "button": "J",
		"desc": "Mergulho no ar: Dano · Planeio segurando pulo"},
	"salto_duplo":  {"name": "Salto Duplo", "axis": "utility", "button": "pulo",
		"desc": "1 pulo aéreo · Impulso: wall jump +30%"},
	"gancho":       {"name": "Gancho", "axis": "defense", "button": "L",
		"desc": "Puxão até parede/teto; 0,25 s de janela · Balanço: slide grátis"},
	# 8 · Controle
	"cetro_gelo":   {"name": "Cetro de Gelo", "axis": "attack", "button": "J",
		"desc": "Projétil que congela 0,7 s · Estilhaço: congelado + empurrão = Dano"},
	"onda_choque":  {"name": "Onda de Choque", "axis": "utility", "button": "K",
		"desc": "Cone de empurrão forte · Impacto: parede = stun 0,5 s"},
	"aura_lenta":   {"name": "Aura Lenta", "axis": "defense", "button": "L",
		"desc": "Estase: janela 0,30 s para projéteis · Lentidão de 20% perto"},
}

## Ordem dos itens na tela do Custom (por arquétipo).
const ITEM_ORDER := [
	"armas_ninja", "botas_ninja", "jutsus_ninja",
	"luvas_impacto", "botas_investida", "colar_furia",
	"bola_de_fogo", "selo", "espelho",
	"martelo", "brado", "couraca",
	"cajado_luz", "vinculo", "santuario",
	"detonador", "rede", "isca",
	"asas", "salto_duplo", "gancho",
	"cetro_gelo", "onda_choque", "aura_lenta",
]


static func has_character(id: String) -> bool:
	return CHARACTERS.has(id)


static func character_name(id: String) -> String:
	return CHARACTERS.get(id, {}).get("name", "?")


static func character_role(id: String) -> String:
	return CHARACTERS.get(id, {}).get("role", "")


static func item_name(id: String) -> String:
	return ITEMS.get(id, {}).get("name", id)


static func item_axis(id: String) -> String:
	return ITEMS.get(id, {}).get("axis", "")


## Itens padrão de um arquétipo (vazio se o arquétipo não estiver no catálogo).
static func default_items_for(character: String) -> Array:
	return CHARACTERS.get(character, {}).get("items", []).duplicate()


static func default_items(character: String) -> Array:
	return CHARACTERS.get(character, CHARACTERS["ninja"]).items.duplicate()


## Normaliza um perfil vindo da rede (o host SEMPRE passa por aqui):
##   - arquétipo desconhecido → ninja;
##   - modo "character" (Default) → os 3 itens do arquétipo, fixos;
##   - modo "loadout" (Custom Livre) → só ids conhecidos, sem repetir item,
##     no máximo 3 (N-14);
##   - modo "axis" (Custom Eixo) → como o Livre, mas no máximo 1 por eixo.
static func sanitize(character: String, loadout: Variant, mode: String) -> Dictionary:
	if not CHARACTERS.has(character):
		character = "ninja"
	if mode != "loadout" and mode != "axis":
		return {"character": character, "loadout": default_items(character)}
	var clean: Array = []
	var used_axes: Array = []
	if loadout is Array or loadout is PackedStringArray:
		for it in loadout:
			var id := str(it)
			if not ITEMS.has(id) or clean.has(id) or clean.size() >= MAX_ITEMS:
				continue
			var ax := item_axis(id)
			if mode == "axis" and used_axes.has(ax):
				continue
			used_axes.append(ax)
			clean.append(id)
	return {"character": character, "loadout": clean}
