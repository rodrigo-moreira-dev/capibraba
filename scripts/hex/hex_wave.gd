extends RefCounted
class_name HexWave

## HexWave - as ondas do 「五行 · Wǔxíng Hexpunch」 (modo co-op).
##
## A ILHA invoca uma hellball elemental a cada 20 s. Decidida só no host (dentro
## do HexSim), determinística (sem randf):
##   - elemento cicla 木→火→土→金→水 (índice da onda mod 5);
##   - tier escala T1→T2→T3 e reinicia em T1;
##   - nasce numa célula livre da borda (anel 5), a partir de (onda, round);
##   - viaja na direção do peão mais próximo e, a cada célula, corrige a rota em
##     no máximo 60° (pressão constante, mas aparável e esquivável);
##   - não pode ser chutada pelo time: só aparada (parry), desviada ou
##     interceptada por outra bola.
## O time vence o round sobrevivendo às 5 ondas.

const Grid := preload("res://scripts/hex/hex_grid.gd")

const WAVES := 5
const INTERVAL := 20.0          ## uma onda a cada 20 s
const FIRST_DELAY := 3.0        ## a 1ª onda vem 3 s depois do início do round
const WARN := 0.5               ## aviso amarelo no hex de spawn
const FUSE := 8.0               ## pavio da bola de onda (atravessa a ilha)
const ISLAND_ID := -100         ## "dono" das bolas de onda: −100 − elemento


static func element_of(index: int) -> int:
	return posmod(index, 5)


static func tier_of(index: int) -> int:
	return posmod(index, 3) + 1


## Momento (tempo do sim) em que a onda `index` nasce, contado do início do round.
static func spawn_time(round_start: float, index: int) -> float:
	return round_start + FIRST_DELAY + INTERVAL * index


## Dono sentinela de uma bola de onda (o crédito de abate vai para o elemento).
static func owner_of(element: int) -> int:
	return ISLAND_ID - element


static func is_island(owner: int) -> bool:
	return owner <= ISLAND_ID


static func element_of_owner(owner: int) -> int:
	return ISLAND_ID - owner


## Célula de spawn: a 1ª livre do anel 5 a partir de um índice derivado de
## (onda, round). `free` = Callable(c) -> bool.
static func spawn_hex(index: int, round_no: int, radius: int, free: Callable) -> Vector2i:
	var ring := Grid.ring(radius)
	var start := posmod(index * 7 + round_no * 3, ring.size())
	for k in ring.size():
		var c: Vector2i = ring[(start + k) % ring.size()]
		if free.call(c):
			return c
	return ring[start]


## Nova direção da bola de onda: gira no máximo 1 passo (60°) rumo ao alvo.
static func steer(current: int, from: Vector2i, target: Vector2i) -> int:
	var want := Grid.dir_to(from, target)
	if want < 0 or want == current:
		return current
	var diff := posmod(want - current, 6)
	if diff == 0:
		return current
	return posmod(current + (1 if diff <= 3 else -1), 6)
