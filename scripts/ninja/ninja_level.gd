extends Node2D
class_name NinjaLevel

## NinjaLevel - Arena do minigame Ninjas (homenagem ao TowerFall).
## A arena inteira nasce de um mapa de caracteres (tiles de 8px):
##   - desenha o fundo e as pedras com a arte de `NinjaArt` (um único `_draw`);
##   - gera as colisões fundindo tiles em retângulos (menos emendas = menos
##     "tropeço" do CharacterBody2D ao deslizar em parede/teto);
##   - expõe os pontos de spawn ('1'..'4' no mapa);
##   - ajusta o zoom da câmera para um fator INTEIRO (pixel perfeito).
##
## Mundo = 320x184 (40x23 tiles). A câmera mostra 320x180. As aberturas nas
## bordas se alinham nos dois lados: o jogador atravessa (wrap) na horizontal e
## na vertical — o `WORLD_SIZE` é o módulo usado por jogadores e shurikens.

const ART := preload("res://scripts/ninja/ninja_art.gd")

const TILE := 8
const WORLD_SIZE := Vector2(320, 184)
const VIEW_SIZE := Vector2(320, 180)

## '#' pedra · '.' vazio · '1'..'4' spawn (vazio). Simétrico; aberturas nas
## linhas 8-10 e 16-18 (laterais) e nas colunas 16-23 (topo/fundo).
const MAP: Array[String] = [
	"################........################",
	"#......................................#",
	"#......................................#",
	"#.....3..........................4.....#",
	"#....######..................######....#",
	"#......................................#",
	"#......................................#",
	"#.............############.............#",
	"..............#..........#..............",
	"..............#..........#..............",
	"........................................",
	"#......................................#",
	"#..#####........................#####..#",
	"#......#........................#......#",
	"#......#........................#......#",
	"#......................................#",
	"...........#####........#####...........",
	"........................................",
	"..1..................................2..",
	"#####..............................#####",
	"#####.......#..............#.......#####",
	"#####.......####........####.......#####",
	"################........################",
]

var spawn_points: Array[Vector2] = []

var _tex_top: Texture2D
var _tex_tile: Texture2D
var _tex_bg: Texture2D


## Os spawns são lidos ao ENTRAR na árvore: o NinjaManager (filho) roda o
## `_ready` antes do pai e já precisa deles.
func _enter_tree() -> void:
	if spawn_points.is_empty():
		_read_spawns()


func _ready() -> void:
	add_to_group("ninja_level")
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_tex_top = ART.texture("tile_top")
	_tex_tile = ART.texture("tile")
	_tex_bg = ART.texture("tile_bg")
	_build_collision()
	get_viewport().size_changed.connect(_fit_camera)
	_fit_camera()
	queue_redraw()


## Solidez de um tile, com wrap (fora do mapa = lado oposto).
func is_solid(tx: int, ty: int) -> bool:
	var rows := MAP.size()
	var cols := MAP[0].length()
	var row: String = MAP[posmod(ty, rows)]
	return row[posmod(tx, cols)] == "#"


## Aplica o wrap do mundo a uma posição.
static func wrap_pos(p: Vector2) -> Vector2:
	return Vector2(fposmod(p.x, WORLD_SIZE.x), fposmod(p.y, WORLD_SIZE.y))


func _read_spawns() -> void:
	var found := {}
	for ty in MAP.size():
		var row: String = MAP[ty]
		for tx in row.length():
			var c := row[tx]
			if c >= "1" and c <= "4":
				# Pés na base do tile: o jogador (8px de altura) nasce centrado.
				found[int(c)] = Vector2(tx * TILE + TILE * 0.5, (ty + 1) * TILE - 4.5)
	for i in range(1, 5):
		spawn_points.append(found.get(i, WORLD_SIZE * 0.5))


## Funde os tiles sólidos em retângulos: primeiro corridas horizontais por
## linha, depois empilha corridas idênticas de linhas consecutivas.
func _build_collision() -> void:
	var body := StaticBody2D.new()
	body.name = "Collision"
	body.collision_layer = 2
	body.collision_mask = 0
	add_child(body)

	var open_runs := {}  # "x0:x1" -> Rect2i em construção
	var done: Array[Rect2i] = []
	for ty in MAP.size():
		var row: String = MAP[ty]
		var runs := {}
		var tx := 0
		while tx < row.length():
			if row[tx] != "#":
				tx += 1
				continue
			var start := tx
			while tx < row.length() and row[tx] == "#":
				tx += 1
			runs["%d:%d" % [start, tx]] = true
		# Fecha as corridas que não continuam nesta linha
		for key: String in open_runs.keys():
			if not runs.has(key):
				done.append(open_runs[key])
				open_runs.erase(key)
		for key: String in runs:
			if open_runs.has(key):
				var r: Rect2i = open_runs[key]
				r.size.y += 1
				open_runs[key] = r
			else:
				var parts := key.split(":")
				var x0 := int(parts[0])
				var x1 := int(parts[1])
				open_runs[key] = Rect2i(x0, ty, x1 - x0, 1)
	for key: String in open_runs:
		done.append(open_runs[key])

	for r: Rect2i in done:
		var shape := RectangleShape2D.new()
		shape.size = Vector2(r.size) * TILE
		var cs := CollisionShape2D.new()
		cs.shape = shape
		cs.position = (Vector2(r.position) + Vector2(r.size) * 0.5) * TILE
		body.add_child(cs)


func _draw() -> void:
	var rows := MAP.size()
	var cols := MAP[0].length()
	for ty in rows:
		for tx in cols:
			var pos := Vector2(tx * TILE, ty * TILE)
			if not is_solid(tx, ty):
				draw_texture(_tex_bg, pos)
			elif not is_solid(tx, ty - 1) and ty > 0:
				draw_texture(_tex_top, pos)
			else:
				draw_texture(_tex_tile, pos)


## Zoom inteiro que cabe na janela (pixel perfeito; sobra vira borda preta).
func _fit_camera() -> void:
	var cam := get_node_or_null("Camera2D") as Camera2D
	if cam == null:
		return
	var vp := get_viewport_rect().size
	var z := maxf(1.0, floorf(minf(vp.x / VIEW_SIZE.x, vp.y / VIEW_SIZE.y)))
	cam.zoom = Vector2(z, z)
	cam.position = WORLD_SIZE * 0.5
