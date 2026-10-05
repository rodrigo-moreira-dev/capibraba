extends RefCounted
class_name HexGrid

## HexGrid - SÓ a matemática da grade hexagonal do 「六 · Hexpunch」.
##
## Fonte única de verdade usada pela ARTE (HexArt) e pela REGRA (HexSim): o que
## se vê é exatamente o que conta. Rede pointy-top com centros INTEIROS (provada
## em tools/art/gen_hex_spike.gd):
##   pixel = q·A + r·B,  A = (16, 0), B = (8, 14)  →  224 px² por hexágono,
##   tiling exato por vizinho mais próximo (Voronoi), |A|=16,00 · |B|=16,12.
##
## Direções (índice 0..5, sentido horário com y para baixo, como `rot60`):
##   0 L (1,0) · 1 SE (0,1) · 2 SO (-1,1) · 3 O (-1,0) · 4 NO (0,-1) · 5 NE (1,-1)

const A := Vector2i(16, 0)
const B := Vector2i(8, 14)
## Variante grande (HUD/lobby): mesma forma, 1,5×.
const A24 := Vector2i(24, 0)
const B24 := Vector2i(12, 21)

const DIRS: Array[Vector2i] = [
	Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 1),
	Vector2i(-1, 0), Vector2i(0, -1), Vector2i(1, -1),
]
const DIR_NAMES := ["L", "SE", "SO", "O", "NO", "NE"]


## axial → pixel (inteiro, relativo ao centro da grade).
static func to_pixel(c: Vector2i, a: Vector2i = A, b: Vector2i = B) -> Vector2i:
	return c.x * a + c.y * b


## pixel → axial fracionário.
static func to_axial(p: Vector2, a: Vector2i = A, b: Vector2i = B) -> Vector2:
	var r := p.y / float(b.y)
	var q := (p.x - float(b.x) * r) / float(a.x)
	return Vector2(q, r)


## pixel → hexágono (vizinho mais próximo, arredondamento de cubo).
static func from_pixel(p: Vector2, a: Vector2i = A, b: Vector2i = B) -> Vector2i:
	var ax := to_axial(p, a, b)
	return cube_round(ax.x, ax.y)


static func cube_round(q: float, r: float) -> Vector2i:
	var s := -q - r
	var rq := roundi(q)
	var rr := roundi(r)
	var rs := roundi(s)
	var dq := absf(rq - q)
	var dr := absf(rr - r)
	var ds := absf(rs - s)
	if dq > dr and dq > ds:
		rq = -rr - rs
	elif dr > ds:
		rr = -rq - rs
	return Vector2i(rq, rr)


static func dist(a: Vector2i, b: Vector2i) -> int:
	var dq := a.x - b.x
	var dr := a.y - b.y
	return int((absi(dq) + absi(dr) + absi(dq + dr)) / 2)


## Rotação de 60° (sentido horário na tela): (q, r) → (−r, q + r).
static func rot60(c: Vector2i) -> Vector2i:
	return Vector2i(-c.y, c.x + c.y)


static func neighbor(c: Vector2i, dir: int) -> Vector2i:
	return c + DIRS[posmod(dir, 6)]


static func neighbors(c: Vector2i) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for d in DIRS:
		out.append(c + d)
	return out


## Todas as células com dist(c, centro) <= n (ordem determinística).
static func flower(n: int, center: Vector2i = Vector2i.ZERO) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for q in range(-n, n + 1):
		for r in range(maxi(-n, -q - n), mini(n, -q + n) + 1):
			out.append(center + Vector2i(q, r))
	return out


## Todas as células com dist(c, centro) == n (ordem determinística).
static func ring(n: int, center: Vector2i = Vector2i.ZERO) -> Array[Vector2i]:
	if n == 0:
		return [center]
	var out: Array[Vector2i] = []
	for c in flower(n, center):
		if dist(c, center) == n:
			out.append(c)
	return out


## Direção (0..5) de `from` para `to`, quando estão na mesma reta da grade;
## senão a direção mais próxima pelo ângulo em pixels. -1 se iguais.
static func dir_to(from: Vector2i, to: Vector2i) -> int:
	if from == to:
		return -1
	var delta := to - from
	var n := dist(from, to)
	for i in 6:
		if DIRS[i] * n == delta:
			return i
	return dir_from_vector(Vector2(to_pixel(delta)))


## Vetor (pixels/tela) → direção mais próxima (0..5). -1 para vetor nulo.
static func dir_from_vector(v: Vector2) -> int:
	if v.length_squared() < 0.0001:
		return -1
	var ang := fposmod(v.angle(), TAU)
	return posmod(roundi(ang / (TAU / 6.0)), 6)


## Direção oposta.
static func opposite(dir: int) -> int:
	return posmod(dir + 3, 6)
