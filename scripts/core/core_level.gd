extends Node2D
class_name CoreLevel

## CoreLevel - Arena do Núcleo Universal a partir de um mapa de texto (tiles 8px).
## docs/nucleo_universal.md §4:
##   - Mapa HORIZONTAL: bordas esquerda/direita são PORTAIS (wrap); cima/baixo
##     são PERIGO.
##   - Mapa VERTICAL: cima/baixo são portais; esquerda/direita são perigo.
## O perigo é Dano (quebra o escudo; sem escudo, mata) e devolve o jogador para
## dentro. Na morte súbita a faixa de perigo cresce (`set_hazard_extra`, vindo
## do host).
##
## Mundo = 320x184 (40x23 tiles), câmera de 320x180 com zoom inteiro.

const NINJA_ART := preload("res://scripts/ninja/ninja_art.gd")
const RULES := preload("res://scripts/core/core_rules.gd")

const TILE := 8
const WORLD_SIZE := Vector2(320, 184)
const VIEW_SIZE := Vector2(320, 180)

## '#' pedra · '.' vazio · '1'..'8' spawn (vazio, com chão logo abaixo).
const MAPS := {
	"pontes": {
		"name": "Pontes de Pedra", "type": "h",
		"rows": [
			"........................................",
			"........................................",
			"........................................",
			"......5..........................6......",
			"....######....................######....",
			"........................................",
			"....................7...................",
			"...............##########...............",
			"........................................",
			"#......................................#",
			"#.3..................................4.#",
			"#####..............................#####",
			"........................................",
			"........................................",
			"...........######........######.........",
			"........................................",
			"........................................",
			"........................................",
			"..1.................8.................2.",
			"######..........########..........######",
			"######..........########..........######",
			"######..........########..........######",
			"........................................",
		],
	},
	"poco": {
		"name": "Poço dos Portais", "type": "v",
		"rows": [
			"........##########......##########......",
			"........................................",
			".....1............................2.....",
			"...#######......................#######.",
			"........................................",
			"........................................",
			"...................5....................",
			"..............############..............",
			"........................................",
			"........................................",
			"...3................................4...",
			"..######........................######..",
			"........................................",
			"........................................",
			"........6..................7............",
			".......######.............######........",
			"........................................",
			"........................................",
			"................8.......................",
			"............##########..................",
			"........................................",
			"........................................",
			"........##########......##########......",
		],
	},
}

@export var map_id := "pontes"

var map_type := "h"           ## "h" ou "v"
var spawn_points: Array[Vector2] = []
var hazard_extra := 0.0       ## crescimento da faixa de perigo (morte súbita)

var _rows: Array = []
var _tex_top: Texture2D
var _tex_tile: Texture2D
var _tex_bg: Texture2D
var _t := 0.0
var _fx_layer: Node2D


## Os spawns são lidos ao ENTRAR na árvore: o CoreManager (filho) roda o
## `_ready` antes do pai e já precisa deles.
func _enter_tree() -> void:
	add_to_group("core_level")
	if _rows.is_empty():
		_load_map()


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_tex_top = NINJA_ART.texture("tile_top")
	_tex_tile = NINJA_ART.texture("tile")
	_tex_bg = NINJA_ART.texture("tile_bg")
	_build_collision()
	# Portais e perigo são animados: ficam numa camada própria, redesenhada a
	# cada frame; os tiles só são desenhados uma vez.
	_fx_layer = FxLayer.new()
	_fx_layer.level = self
	_fx_layer.z_index = 5
	add_child(_fx_layer)
	get_viewport().size_changed.connect(_fit_camera)
	_fit_camera()
	queue_redraw()


func _process(delta: float) -> void:
	_t += delta
	if _fx_layer:
		_fx_layer.queue_redraw()


func _load_map() -> void:
	var m: Dictionary = MAPS.get(map_id, MAPS["pontes"])
	map_type = m.type
	_rows = m.rows
	var found := {}
	for ty in _rows.size():
		var row: String = _rows[ty]
		for tx in row.length():
			var c := row[tx]
			if c >= "1" and c <= "8":
				# Pés na base do tile: o jogador (8px de altura) nasce centrado.
				found[int(c)] = Vector2(tx * TILE + TILE * 0.5, (ty + 1) * TILE - 4.5)
	spawn_points.clear()
	for i in range(1, 9):
		spawn_points.append(found.get(i, WORLD_SIZE * 0.5))


static func map_name(id: String) -> String:
	return MAPS.get(id, {}).get("name", id)


# ═══════════════════════════════════════════════════════════════════════════════
# PORTAIS E PERIGO
# ═══════════════════════════════════════════════════════════════════════════════

## Portal no eixo do tipo do mapa; no eixo de perigo, mantém dentro do mundo.
func wrap_pos(p: Vector2) -> Vector2:
	if map_type == "h":
		return Vector2(fposmod(p.x, WORLD_SIZE.x), clampf(p.y, -2.0, WORLD_SIZE.y + 2.0))
	return Vector2(clampf(p.x, -2.0, WORLD_SIZE.x + 2.0), fposmod(p.y, WORLD_SIZE.y))


## Espessura atual da faixa de perigo, por lado.
func hazard_thickness() -> float:
	return RULES.HAZARD_BAND + hazard_extra


## Limite de crescimento da faixa (por lado).
func hazard_max_extra() -> float:
	var axis := WORLD_SIZE.y if map_type == "h" else WORLD_SIZE.x
	return axis * RULES.HAZARD_MAX_FRACTION


func set_hazard_extra(v: float) -> void:
	hazard_extra = clampf(v, 0.0, hazard_max_extra())


func in_hazard(p: Vector2) -> bool:
	var t := hazard_thickness()
	if map_type == "h":
		return p.y < t or p.y > WORLD_SIZE.y - t
	return p.x < t or p.x > WORLD_SIZE.x - t


## Direção para dentro da arena a partir da faixa de perigo mais próxima.
func hazard_normal(p: Vector2) -> Vector2:
	if map_type == "h":
		return Vector2.DOWN if p.y < WORLD_SIZE.y * 0.5 else Vector2.UP
	return Vector2.RIGHT if p.x < WORLD_SIZE.x * 0.5 else Vector2.LEFT


## Solidez de um tile; fora do mapa vale o portal (wrap) ou vazio (perigo).
func is_solid(tx: int, ty: int) -> bool:
	var rows := _rows.size()
	var cols: int = str(_rows[0]).length()
	if map_type == "h":
		if ty < 0 or ty >= rows:
			return false
		tx = posmod(tx, cols)
	else:
		if tx < 0 or tx >= cols:
			return false
		ty = posmod(ty, rows)
	return str(_rows[ty])[tx] == "#"


# ═══════════════════════════════════════════════════════════════════════════════
# COLISÃO, DESENHO E CÂMERA
# ═══════════════════════════════════════════════════════════════════════════════

## Funde os tiles sólidos em retângulos (menos emendas = menos tropeço).
func _build_collision() -> void:
	var body := StaticBody2D.new()
	body.name = "Collision"
	body.collision_layer = 2
	body.collision_mask = 0
	add_child(body)

	var open_runs := {}
	var done: Array[Rect2i] = []
	for ty in _rows.size():
		var row: String = _rows[ty]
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
				open_runs[key] = Rect2i(int(parts[0]), ty, int(parts[1]) - int(parts[0]), 1)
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
	var rows := _rows.size()
	var cols: int = str(_rows[0]).length()
	for ty in rows:
		for tx in cols:
			var pos := Vector2(tx * TILE, ty * TILE)
			if not is_solid(tx, ty):
				draw_texture(_tex_bg, pos)
			elif not is_solid(tx, ty - 1):
				draw_texture(_tex_top, pos)
			else:
				draw_texture(_tex_tile, pos)


## Marcas ciano (Info) nas bordas de portal: "atravessa".
func _draw_portals(ci: CanvasItem) -> void:
	var c := RULES.C_INFO
	c.a = 0.35 + 0.15 * sin(_t * 3.0)
	if map_type == "h":
		for ty in _rows.size():
			if not is_solid(0, ty):
				ci.draw_rect(Rect2(0, ty * TILE + 3, 1, 2), c)
			if not is_solid(_rows[0].length() - 1, ty):
				ci.draw_rect(Rect2(WORLD_SIZE.x - 1, ty * TILE + 3, 1, 2), c)
	else:
		var cols: int = str(_rows[0]).length()
		for tx in cols:
			if not is_solid(tx, 0):
				ci.draw_rect(Rect2(tx * TILE + 3, 0, 2, 1), c)
			if not is_solid(tx, _rows.size() - 1):
				ci.draw_rect(Rect2(tx * TILE + 3, WORLD_SIZE.y - 1, 2, 1), c)


## Faixa de perigo (vermelho = Dano) com dentes animados apontando para dentro.
func _draw_hazard(ci: CanvasItem) -> void:
	var t := hazard_thickness()
	var base := RULES.C_DANGER
	var dark := base.darkened(0.45)
	var glow := base
	glow.a = 0.25 + 0.1 * sin(_t * 6.0)
	var shift := fmod(_t * 6.0, 4.0)
	if map_type == "h":
		ci.draw_rect(Rect2(0, 0, WORLD_SIZE.x, t), dark)
		ci.draw_rect(Rect2(0, WORLD_SIZE.y - t, WORLD_SIZE.x, t), dark)
		ci.draw_rect(Rect2(0, t, WORLD_SIZE.x, 2), glow)
		ci.draw_rect(Rect2(0, WORLD_SIZE.y - t - 2, WORLD_SIZE.x, 2), glow)
		var x := -4.0 + shift
		while x < WORLD_SIZE.x:
			ci.draw_colored_polygon(PackedVector2Array([Vector2(x, t), Vector2(x + 4, t), Vector2(x + 2, t + 2)]), base)
			ci.draw_colored_polygon(PackedVector2Array([Vector2(x, WORLD_SIZE.y - t), Vector2(x + 4, WORLD_SIZE.y - t), Vector2(x + 2, WORLD_SIZE.y - t - 2)]), base)
			x += 4.0
	else:
		ci.draw_rect(Rect2(0, 0, t, WORLD_SIZE.y), dark)
		ci.draw_rect(Rect2(WORLD_SIZE.x - t, 0, t, WORLD_SIZE.y), dark)
		ci.draw_rect(Rect2(t, 0, 2, WORLD_SIZE.y), glow)
		ci.draw_rect(Rect2(WORLD_SIZE.x - t - 2, 0, 2, WORLD_SIZE.y), glow)
		var y := -4.0 + shift
		while y < WORLD_SIZE.y:
			ci.draw_colored_polygon(PackedVector2Array([Vector2(t, y), Vector2(t, y + 4), Vector2(t + 2, y + 2)]), base)
			ci.draw_colored_polygon(PackedVector2Array([Vector2(WORLD_SIZE.x - t, y), Vector2(WORLD_SIZE.x - t, y + 4), Vector2(WORLD_SIZE.x - t - 2, y + 2)]), base)
			y += 4.0


## Zoom inteiro que cabe na janela (pixel perfeito; sobra vira borda preta).
func _fit_camera() -> void:
	var cam := get_node_or_null("Camera2D") as Camera2D
	if cam == null:
		return
	var vp := get_viewport_rect().size
	var z := maxf(1.0, floorf(minf(vp.x / VIEW_SIZE.x, vp.y / VIEW_SIZE.y)))
	cam.zoom = Vector2(z, z)
	cam.position = WORLD_SIZE * 0.5


class FxLayer extends Node2D:
	var level: CoreLevel

	func _draw() -> void:
		level._draw_portals(self)
		level._draw_hazard(self)
