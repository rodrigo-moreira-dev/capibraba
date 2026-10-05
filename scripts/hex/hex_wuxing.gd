extends RefCounted
class_name HexWuxing

## HexWuxing - os cinco elementos (五行) do 「五行 · Wǔxíng Hexpunch」.
##
## Fonte ÚNICA usada pela regra (HexSim no modo "wuxing") e pela arte (HexArt).
## Definida do zero para este minigame (não reaproveita o MOBA Cinco Elementos).
##
##   生 (shēng, geração):  木 → 火 → 土 → 金 → 水 → 木      gen(i)  = i + 1
##   克 (kè, dominação):   木 → 土 → 水 → 火 → 金 → 木      dom(i)  = i + 2
## (índices 0 木 · 1 火 · 2 土 · 3 金 · 4 水, módulo 5)
##
## Cada elemento = HANZI + EMBLEMA (forma) + COR — nunca só cor (C3).

const Grid := preload("res://scripts/hex/hex_grid.gd")

const COUNT := 5
const HANZI := ["木", "火", "土", "金", "水"]
const NAMES := ["Madeira", "Fogo", "Terra", "Metal", "Água"]

## Cores dos elementos. Nenhuma é cor de função pura (C2): jade ≠ verde de
## sucesso, rosa ≠ vermelho de dano, ocre ≠ amarelo de aviso, prata ≠ cinza
## neutro (mais fria), índigo ≠ azul de defesa. Erguidas (`lift`), todas
## passam de 7:1 contra o fundo #140A08.
const COLORS: Array[Color] = [
	Color(0.30, 0.58, 0.40),   # 木 jade
	Color(0.82, 0.36, 0.50),   # 火 rosa-carmim
	Color(0.72, 0.56, 0.26),   # 土 ocre
	Color(0.74, 0.76, 0.84),   # 金 prata fria
	Color(0.32, 0.38, 0.78),   # 水 índigo
]

## VFX das relações (forma carrega o significado — C3):
## 生 = linha CHEIA verde-menta · 克 = linha TRACEJADA vermelho-escuro.
const C_SHENG := Color8(0x7B, 0xE3, 0x8B)
const C_KE := Color8(0xB2, 0x3A, 0x2E)


static func gen(e: int) -> int:
	return posmod(e + 1, COUNT)


static func gen_by(e: int) -> int:
	return posmod(e - 1, COUNT)


static func dom(e: int) -> int:
	return posmod(e + 2, COUNT)


static func dom_by(e: int) -> int:
	return posmod(e - 2, COUNT)


## `a` gera `b`? / `a` domina `b`?
static func generates(a: int, b: int) -> bool:
	return a >= 0 and b >= 0 and gen(a) == b


static func dominates(a: int, b: int) -> bool:
	return a >= 0 and b >= 0 and dom(a) == b


## Dica de elemento de uma célula: o anel de Voronoi (distância ao centro) mod 5.
## Tinge o contorno da célula; o preenchimento continua a rampa escura.
static func cell_hint(c: Vector2i) -> int:
	return posmod(Grid.dist(c, Vector2i.ZERO), COUNT)


## Emblemas = órbitas de células com simetria DECLARADA (ordens possíveis na
## grade hexagonal: 1, 2, 3, 6 — ordem 4 não existe na rede de 60°).
##   木 eixo (2) · 火 tridente (3) · 土 flor (6) · 金 anel (6) · 水 gancho (1)
static func emblem(e: int) -> Array:
	match e:
		0: return [Vector2i(0, -1), Vector2i.ZERO, Vector2i(0, 1)]
		1: return [Vector2i.ZERO, Vector2i(1, 0), Vector2i(-1, 1), Vector2i(0, -1)]
		2: return Grid.flower(1)
		3: return Grid.ring(1)
		_: return [Vector2i(-1, 0), Vector2i.ZERO, Vector2i(1, -1), Vector2i(1, 0)]


static func emblem_order(e: int) -> int:
	return [2, 3, 6, 6, 1][posmod(e, COUNT)]


## Anel de dominação ao redor do peão: 5 setores (um por elemento).
## Estado de cada setor: 0 apagado · 1 ACESO CHEIO (o elemento que eu domino) ·
## 2 ACESO TRACEJADO (o elemento que me domina). Sempre exatamente 2 acesos.
static func dom_ring(e: int) -> Array:
	var out := [0, 0, 0, 0, 0]
	out[dom(e)] = 1
	out[dom_by(e)] = 2
	return out
