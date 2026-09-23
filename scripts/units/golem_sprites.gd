extends RefCounted
class_name GolemSprites

## GolemSprites - Sprites pixel art 16x16 gerados proceduralmente (ASCII map ->
## ImageTexture) para os cinco creeps golem elementais e para o avatar capivara.
## Mesma técnica de `scripts/player/pico8_capybara.gd`; o parsing é reusado de
## `MobaTiles.make_texture_from_rows` para não duplicar lógica.
##
## LINGUAGEM DE FORMA (requisito de daltonismo): cor NUNCA é a única informação.
## Cada golem tem DUAS features de silhueta além do corpo, e cada feature tem
## char próprio (`_char_map`) em vez de reaproveitar os tons de pedra — assim a
## leitura do elemento sobrevive a filtro de cor / escala de cinza.
##   wood  -> galhada ramificada (A/a) na cabeça + peitoral em folha (E/e)
##   fire  -> crista de chama (F/f) na cabeça + fissuras rachadas (Q/q) no corpo
##   earth -> cabeça de meseta achatada + pauldron quadrado (P/p) no ombro
##   metal -> chifre/antena (T) na cabeça + faixa rebitada (V/v) no peito
##   water -> barbatana dorsal (F/f) na cabeça + gema gota (R/r) na barriga
##
## Tons por golem (4+): `#` contorno escuro, `B` pedra média, `c` pedra clara
## e `Y` os dois olhos brilhantes. O corpo é sempre o MESMO bloco de 10px de
## largura (x=3..12) e as MESMAS pernas, então as cinco variantes leem como a
## mesma criatura — só muda o "chapéu" e a feature de peito.

## Paleta de pedra + acentos (índices fixos, usados por `_char_map`).
const PALETTE: Array[Color] = [
	Color(0.16, 0.15, 0.20),      # 0  contorno/pedra escura
	Color(0.47, 0.45, 0.53),      # 1  pedra média
	Color(0.68, 0.66, 0.74),      # 2  pedra clara (luz)
	Color(1.00, 0.97, 0.62),      # 3  olho brilhante (amarelo quente)
	Color(0.62, 0.82, 0.44),      # 4  galhada (wood)
	Color(0.34, 0.56, 0.27),      # 5  galhada escura (wood)
	Color(0.88, 0.70, 0.52),      # 6  folha (wood)
	Color(0.92, 0.46, 0.20),      # 7  chama (fire)
	Color(1.00, 0.84, 0.38),      # 8  chama clara (fire)
	Color(0.60, 0.26, 0.16),      # 9  fissura (fire)
	Color(0.72, 0.59, 0.40),      # 10 meseta (earth)
	Color(0.52, 0.40, 0.27),      # 11 pauldron sombra (earth)
	Color(0.82, 0.84, 0.92),      # 12 metal claro (metal)
	Color(0.55, 0.58, 0.70),      # 13 metal escuro (metal)
	Color(0.56, 0.82, 0.95),      # 14 barbatana/gema (water)
	Color(0.88, 0.97, 1.00),      # 15 barbatana clara (water)
	Color(0.83, 0.68, 0.43),      # 16 pelo da capivara (avatar)
	Color(1.00, 0.85, 0.72),      # 17 barriga/focinho claro (avatar)
]


# ---------------------------------------------------------------------------
# GOLEM DE TERRA (earth) - cabeça de meseta achatada (N) + pauldron quadrado
# (P/p) no ombro esquerdo. É também o fallback de ids desconhecidos.
# ---------------------------------------------------------------------------
const GOLEM_EARTH: Array[String] = [
	"................",
	"................",
	".....#......#...",
	"....#NNNNNNNN#..",
	"....#NNNNNNNN#..",
	"....#NYYNNYYN#..",
	".....#NNNNNN#...",
	"...#BPPPPBBc###.",
	"..#BBBBBBBBBBc#.",
	"..#Bcbbbbbbbbc#.",
	"..#Bcbbbbbbbbc#.",
	"..#Bcbbbbbbbbc#.",
	"..#Bcbbbbbbbbc#.",
	"...##BB####BB##.",
	"...#BB#....#BB#.",
	"...####....####.",
]

# ---------------------------------------------------------------------------
# GOLEM DE MADEIRA (wood) - galhada ramificada no topo (A/a) + peitoral em
# forma de folha no tronco (E/e).
# ---------------------------------------------------------------------------
const GOLEM_WOOD: Array[String] = [
	"................",
	"....A.......A...",
	"...AaA.....AaA..",
	"....A..A.A..A...",
	".....#AAAAA#....",
	"....#BBBBBBB#...",
	"...#BBYBBBYYc#..",
	"...#BBBBBBBBc#..",
	"..#BBBBBBBBBc#..",
	"..#BBeEeEeEec#..",
	"..#BeEEEEEEEe#..",
	"..#BeEeEEEeEe#..",
	"..#BBeEeEeEec#..",
	"..##BB####BB##..",
	"..#BB#....#BB#..",
	"..####....####..",
]

# ---------------------------------------------------------------------------
# GOLEM DE FOGO (fire) - crista de chama (F/f) na cabeça + fissuras rachadas
# (Q/q) espalhadas pelo corpo.
# ---------------------------------------------------------------------------
const GOLEM_FIRE: Array[String] = [
	"................",
	".......F........",
	"......FfF.......",
	".....#fFfF#.....",
	"....#BBBBBBB#...",
	"...#BBYBBBYYc#..",
	"...#BBBBBBBBc#..",
	"..#BBBqQBBBBc#..",
	"..#BBQqQBBBBc#..",
	"..#BBBQqQBBBc#..",
	"..#BQqQBBqQBc#..",
	"..#BQqBBBBQqc#..",
	"..#BBBQqQBBBc#..",
	"..##BB####BB##..",
	"..#BB#....#BB#..",
	"..####....####..",
]

# ---------------------------------------------------------------------------
# GOLEM DE METAL (metal) - chifre/antena (T) na cabeça + faixa rebitada
# (V/v) atravessando o peito.
# ---------------------------------------------------------------------------
const GOLEM_METAL: Array[String] = [
	"................",
	"........T.......",
	"........T.......",
	".....#..T..#....",
	"....#BBTTTBB#...",
	"...#BBYBBBYYc#..",
	"...#BBBBBBBBc#..",
	"..#BBBBBBBBBc#..",
	"..#BVVVVVVVVv#..",
	"..#BvvVvVvVvv#..",
	"..#BVVVVVVVVv#..",
	"..#Bvbbbbbbbv#..",
	"..#Bcbbbbbbbc#..",
	"..##BB####BB##..",
	"..#BB#....#BB#..",
	"..####....####..",
]

# ---------------------------------------------------------------------------
# GOLEM DE ÁGUA (water) - barbatana dorsal (F/f) no topo da cabeça + gema em
# forma de gota (R/r) na barriga.
# ---------------------------------------------------------------------------
const GOLEM_WATER: Array[String] = [
	"................",
	".......F........",
	"......FfF.......",
	".....#FfFf#.....",
	"....#BBBBBBB#...",
	"...#BBYBBBYYc#..",
	"...#BBBBBBBBc#..",
	"..#BBBBBBBBBc#..",
	"..#Bbbbbbbbbc#..",
	"..#BbbbRRRbbc#..",
	"..#BbbRRRRRbc#..",
	"..#BbbrRRRrbc#..",
	"..#BbbbrRrbbc#..",
	"..##BB####BB##..",
	"..#BB#....#BB#..",
	"..####....####..",
]

## Ordem canônica dos ids elementais (despacho de `golem_texture`).
const ELEMENT_IDS: Array[String] = ["wood", "fire", "earth", "metal", "water"]

## Módulo de tiles da arena, usado só pelo helper de parsing.
## Carregado por `preload` (e não pelo nome global `MobaTiles`) porque o
## registro de classes globais não existe em execuções `--headless --script`,
## exatamente como já acontece em `tests/netcode/validate_scripts.gd`.
const Tiles := preload("res://scripts/arena/moba_tiles.gd")


# ---------------------------------------------------------------------------
# AVATAR CAPIVARA - 6 variantes. O chamador tinge pela cor do jogador, então as
# variantes NÃO podem depender de cor: cada índice troca um detalhe de forma
# (orelha, placa de cauda, crista, máscara ocular).
# F=pelo, W=focinho/barriga, Y=olho, N=nariz, E/e=detalhe da variante.
# ---------------------------------------------------------------------------
const AVATAR_0: Array[String] = [
	"................",
	"................",
	"....#FFFFF#.....",
	"...#EFFFFFE#....",
	"..#EEYYYYYYE#...",
	"..#eFFFFNNFFF#..",
	"...#FFFFFFFF#...",
	"...#FFFFFFFF#...",
	"..#FFFFFFFFFF#..",
	"..#FWWWWWWWWF#..",
	"..#FWWWWWWWWF#..",
	"..#FWWWWWWWWF#..",
	"...#FWWWWWWF#...",
	"...#FFFFFFFF#...",
	"....########....",
	"................",
]

## index 1: orelhas longas de capivara (E/e subindo 2px).
const AVATAR_1: Array[String] = [
	"................",
	"...#E#....#E#...",
	"...#E#FFFF#E#...",
	"...#eFFFFFFe#...",
	"..#FFYFFFFYF#...",
	"..#FFFFNNFFF#...",
	"...#FFFFFFFF#...",
	"...#FFFFFFFF#...",
	"..#FFFFFFFFFF#..",
	"..#FWWWWWWWWF#..",
	"..#FWWWWWWWWF#..",
	"..#FWWWWWWWWF#..",
	"...#FWWWWWWF#...",
	"...#FFFFFFFF#...",
	"....########....",
	"................",
]

## index 2: placa de cauda/armadura na garupa (E/e à direita).
const AVATAR_2: Array[String] = [
	"................",
	"................",
	"....#FFFFF#.....",
	"...#FFFFFFFF#...",
	"..#FFYFFFFYF#...",
	"..#FFFFNNFFF#...",
	"...#FFFFFFFF#...",
	"...#FFFFFFFF#...",
	"..#FFFFFFFFFF#..",
	"..#FWWWWWWWWE#..",
	"..#FWWWWWWWEE#..",
	"..#FWWWWWWWW#...",
	"...#FWWWWWWF#...",
	"...#FFFFFFFF#...",
	"....########....",
	"................",
]

## index 3: crista no alto da cabeça (E/e no topo).
const AVATAR_3: Array[String] = [
	"................",
	".......EE.......",
	"....#FFEEFF#....",
	"...#FFFFFFFF#...",
	"..#FFYFFFFYF#...",
	"..#FFFFNNFFF#...",
	"...#FFFFFFFF#...",
	"...#FFFFFFFF#...",
	"..#FFFFFFFFFF#..",
	"..#FWWWWWWWWF#..",
	"..#FWWWWWWWWF#..",
	"..#FWWWWWWWWF#..",
	"...#FWWWWWWF#...",
	"...#FFFFFFFF#...",
	"....########....",
	"................",
]

## index 4: máscara ocular escura (E/e cobrindo a faixa dos olhos).
const AVATAR_4: Array[String] = [
	"................",
	"................",
	"....#FFFFF#.....",
	"...#FFFFFFFF#...",
	"..#EFFYFFYFFE#..",
	"..#EEENNEEEE#...",
	"...#FFFFFFFF#...",
	"...#FFFFFFFF#...",
	"..#FFFFFFFFFF#..",
	"..#FWWWWWWWWF#..",
	"..#FWWWWWWWWF#..",
	"..#FWWWWWWWWF#..",
	"...#FWWWWWWF#...",
	"...#FFFFFFFF#...",
	"....########....",
	"................",
]

## index 5: orelhas + placa de cauda combinadas (variante "chefe").
const AVATAR_5: Array[String] = [
	"................",
	"...#E#....#E#...",
	"...#E#FFFF#E#...",
	"...#eFFFFFFe#...",
	"..#FFYFFFFYF#...",
	"..#FFFFNNFFF#...",
	"...#FFFFFFFF#...",
	"...#FFFFFFFF#...",
	"..#FFFFFFFFFF#..",
	"..#FWWWWWWWWE#..",
	"..#FWWWWWWWEE#..",
	"..#FWWWWWWWW#...",
	"...#FWWWWWWF#...",
	"...#FFFFFFFF#...",
	"....########....",
	"................",
]

## Variantes do avatar, na ordem dos índices (0..5).
const AVATARS: Array = [
	AVATAR_0, AVATAR_1, AVATAR_2, AVATAR_3, AVATAR_4, AVATAR_5,
]


## Índice na PALETTE para cada char dos mapas desta classe.
## '.' (e espaço) = transparente, tratado antes desta função.
static func index_of(c: String) -> int:
	match c:
		# pedra base do golem
		"#": return 0
		"B": return 1
		"b": return 1
		"c": return 2
		"Y": return 3
		# madeira
		"A": return 4
		"a": return 5
		"E": return 6
		"e": return 6
		# fogo
		"F": return 7
		"f": return 7
		"Q": return 9
		"q": return 9
		# terra
		"N": return 10
		"P": return 10
		"p": return 11
		# metal
		"T": return 12
		"V": return 12
		"v": return 13
		# água
		"R": return 14
		"r": return 15
		# avatar capivara (pelo/focinho/olho/nariz)
		"W": return 17
		_: return -1


## Tamanho do sprite em pixels (todos os sprites daqui são 16x16).
static func pixel_size() -> Vector2i:
	return Vector2i(16, 16)


## Sprite do golem do elemento pedido. Id desconhecido -> golem de "earth".
static func golem_texture(element_id: String) -> ImageTexture:
	return make_sprite(_golem_rows(element_id))


## Sprite do avatar capivara na variante `index` (faz wrap com % 6).
## O detalhe de forma muda por variante: orelhas, placa de cauda, crista, máscara.
static func avatar_texture(index: int) -> ImageTexture:
	var i := index % AVATARS.size()
	if i < 0:
		i += AVATARS.size()
	var rows: Array[String] = []
	rows.assign(AVATARS[i])
	return make_sprite(rows)


## Gera uma textura a partir de um mapa de chars desta classe.
## Delega o parsing para `MobaTiles.make_texture_from_rows` (helper compartilhado).
static func make_sprite(rows: Array[String]) -> ImageTexture:
	return Tiles.make_texture_from_rows(rows, PALETTE, _char_map())


## Mapa de chars do elemento (fallback: earth).
static func _golem_rows(element_id: String) -> Array[String]:
	var rows: Array[String] = []
	match element_id:
		"wood":
			rows.assign(GOLEM_WOOD)
		"fire":
			rows.assign(GOLEM_FIRE)
		"earth":
			rows.assign(GOLEM_EARTH)
		"metal":
			rows.assign(GOLEM_METAL)
		"water":
			rows.assign(GOLEM_WATER)
		_:
			# Qualquer id desconhecido cai no golem de terra.
			rows.assign(GOLEM_EARTH)
	return rows


## Dicionário char -> índice da paleta (mesma tabela de `index_of`).
static func _char_map() -> Dictionary:
	return {
		"#": 0, "B": 1, "b": 1, "c": 2, "Y": 3,
		"A": 4, "a": 5, "E": 6, "e": 6,
		"F": 7, "f": 7, "Q": 9, "q": 9,
		"N": 10, "P": 10, "p": 11,
		"T": 12, "V": 12, "v": 13,
		"R": 14, "r": 15,
		"W": 17,
	}
