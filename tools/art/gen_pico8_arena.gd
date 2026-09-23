extends SceneTree

## gen_pico8_arena.gd - gera `scenes/levels/moba_pico8_arena.tscn` por CÓDIGO.
##
## POR QUE GERAR EM VEZ DE ESCREVER O .tscn À MÃO: a arena PICO-8 precisa repetir
## tiles de 16px por centenas de posições (lane, mato, bases, muros). Escrever
## isso à mão seriam milhares de linhas frágeis; gerar por código garante que a
## geometria venha de UMA fonte e que o arquivo possa ser regerado quando a arte
## mudar.
##
## A geometria é a MESMA da `moba_arena.tscn` (as dimensões foram copiadas de
## lá), então jogabilidade e balanceamento não mudam: só a pele.
##
## Uso:
##   godot --headless --path . --script res://tools/art/gen_pico8_arena.gd

const OUT_PATH := "res://scenes/levels/moba_pico8_arena.tscn"
const TILE := 16

## ── GEOMETRIA (idêntica à moba_arena.tscn) ───────────────────────────────────
const LANE := {"center": Vector2(0, 10), "size": Vector2(560, 160)}
const BUSH_NORTH := {"center": Vector2(0, -116), "size": Vector2(500, 68)}
const BUSH_SOUTH := {"center": Vector2(0, 136), "size": Vector2(500, 68)}
const BASE_A := {"center": Vector2(-262, 10), "size": Vector2(68, 92)}
const BASE_B := {"center": Vector2(262, 10), "size": Vector2(68, 92)}
const WALLS: Array[Vector2] = [
	Vector2(-120, -108), Vector2(120, -108),
	Vector2(-120, 132), Vector2(120, 132),
]
const WALL_TILES := Vector2i(2, 2)

const BG_COLOR := Color(0.05, 0.06, 0.08, 1.0)
const BG_SIZE := Vector2(640, 420)

const SPAWNS: Array[Vector2] = [
	Vector2(-232, -20), Vector2(232, 60), Vector2(-200, 60), Vector2(200, -20),
]

## Scripts e cenas externas.
const EXT_SCRIPTS := {
	"cam": "res://scripts/arena/arena_camera_2d.gd",
	"mgr": "res://scripts/game/moba_match_manager.gd",
	"river": "res://scripts/moba/element_river.gd",
}
const EXT_SCENES := {
	"hud": "res://scenes/ui/hud.tscn",
	"pm": "res://scenes/ui/pause_menu.tscn",
	"player": "res://scenes/player/moba_pico8_player.tscn",
	"golem": "res://scenes/units/golem.tscn",
}

## Tiles usados (nome do arquivo, sem extensão).
const TILES := ["ground", "brush", "riverbed", "base_a", "base_b", "wall"]


func _initialize() -> void:
	print("=== GERANDO ARENA PICO-8 ===")
	var text := _build_scene_text()
	var abs := ProjectSettings.globalize_path(OUT_PATH)
	var f := FileAccess.open(abs, FileAccess.WRITE)
	if f == null:
		print("FAIL: não abriu %s" % abs)
		quit(1)
		return
	f.store_string(text)
	f.close()
	print("escrito: %s (%d linhas)" % [OUT_PATH, text.split("\n").size()])
	print("=== ARENA: OK ===")
	quit(0)


func _build_scene_text() -> String:
	# Passo 1: o CABEÇALHO (ext_resources e sub_resources) precisa vir ANTES dos
	# nós, então montamos as listas primeiro e só então emitimos o corpo.
	var head: PackedStringArray = PackedStringArray()
	for k: String in EXT_SCRIPTS:
		head.append("[ext_resource type=\"Script\" path=\"%s\" id=\"%s\"]" % [EXT_SCRIPTS[k], k])
	for k: String in EXT_SCENES:
		head.append("[ext_resource type=\"PackedScene\" path=\"%s\" id=\"%s\"]" % [EXT_SCENES[k], k])
	for t: String in TILES:
		head.append("[ext_resource type=\"Texture2D\" path=\"res://assets/art/tiles/tile_%s.png\" id=\"t_%s\"]" % [t, t])

	var head_steps := 1 + head.size()
	var L: PackedStringArray = PackedStringArray()
	L.append("[gd_scene load_steps=%d format=3]" % head_steps)
	L.append("")
	L.append_array(head)
	L.append("")
	L.append("[sub_resource type=\"RectangleShape2D\" id=\"Shape_wall\"]")
	L.append("size = Vector2(26, 26)")
	L.append("")

	# Passo 2: nós.
	L.append("[node name=\"MobaPico8Arena\" type=\"Node2D\"]")
	L.append("")
	L.append("[node name=\"Camera2D\" type=\"Camera2D\" parent=\".\"]")
	L.append("zoom = Vector2(2.6, 2.6)")
	L.append("script = ExtResource(\"cam\")")
	L.append("")
	L.append("[node name=\"Background\" type=\"Polygon2D\" parent=\".\"]")
	L.append("color = Color%s" % _color(BG_COLOR))
	L.append("polygon = PackedVector2Array%s" % _rect_poly(BG_SIZE))
	L.append("")
	L.append("[node name=\"ElementRiver\" type=\"Node2D\" parent=\".\"]")
	L.append("script = ExtResource(\"river\")")
	L.append("art_mode = true")
	L.append("band_y = 20.0")
	L.append("band_half_height = 36.0")
	L.append("bank_left_x = -250.0")
	L.append("bank_right_x = 250.0")
	L.append("")

	_emit_tile_rect(L, "Lane", LANE.center, LANE.size, "ground")
	_emit_tile_rect(L, "BushNorth", BUSH_NORTH.center, BUSH_NORTH.size, "brush")
	_emit_tile_rect(L, "BushSouth", BUSH_SOUTH.center, BUSH_SOUTH.size, "brush")
	_emit_tile_rect(L, "BaseA", BASE_A.center, BASE_A.size, "base_a")
	_emit_tile_rect(L, "BaseB", BASE_B.center, BASE_B.size, "base_b")
	for i in WALLS.size():
		_emit_wall(L, i + 1, WALLS[i])

	L.append("[node name=\"SpawnPoints\" type=\"Node2D\" parent=\".\"]")
	L.append("")
	for i in SPAWNS.size():
		L.append("[node name=\"Spawn%d\" type=\"Marker2D\" parent=\"SpawnPoints\"]" % (i + 1))
		L.append("position = Vector2%s" % _vec(SPAWNS[i]))
		L.append("")
	L.append("[node name=\"Players\" type=\"Node2D\" parent=\".\"]")
	L.append("")
	L.append("[node name=\"Golems\" type=\"Node2D\" parent=\".\"]")
	L.append("")
	L.append("[node name=\"MultiplayerSpawner\" type=\"MultiplayerSpawner\" parent=\".\"]")
	L.append("spawn_path = NodePath(\"../Players\")")
	L.append("")
	L.append("[node name=\"Manager\" type=\"Node\" parent=\".\"]")
	L.append("script = ExtResource(\"mgr\")")
	L.append("player_scene = ExtResource(\"player\")")
	L.append("mode = 0")
	L.append("match_seed = 20260101")
	L.append("art_mode = true")
	L.append("art_scale = 1.6")
	L.append("mode_hint = \"1..5: orbs  |  Q: conjurar  |  F: invocar golem  |  E: soco  |  Ctrl: guarda  |  Shift: dash\"")
	L.append("intro_text = \"五 · PROTOTIPO PICO-8 - arte do Aseprite, regras do Cinco Elementos.\"")
	L.append("")
	L.append("[node name=\"HUD\" parent=\".\" instance=ExtResource(\"hud\")]")
	L.append("")
	L.append("[node name=\"PauseMenu\" parent=\".\" instance=ExtResource(\"pm\")]")
	L.append("")
	return "\n".join(L)


## Emite um nó com um Sprite2D por tile (region_enabled, recortado nas bordas).
func _emit_tile_rect(L: PackedStringArray, parent_name: String,
		center: Vector2, size: Vector2, tile_name: String) -> void:
	L.append("[node name=\"%s\" type=\"Node2D\" parent=\".\"]" % parent_name)
	L.append("")
	var cols := int(ceil(size.x / float(TILE)))
	var rows := int(ceil(size.y / float(TILE)))
	var start := center - size / 2.0
	for ry in rows:
		for cx in cols:
			var px := start.x + cx * TILE
			var py := start.y + ry * TILE
			var w := TILE
			var h := TILE
			if px + TILE > center.x + size.x / 2.0:
				w = int(center.x + size.x / 2.0 - px)
			if py + TILE > center.y + size.y / 2.0:
				h = int(center.y + size.y / 2.0 - py)
			if w <= 0 or h <= 0:
				continue
			L.append("[node name=\"T%d_%d\" type=\"Sprite2D\" parent=\"%s\"]" % [cx, ry, parent_name])
			L.append("texture_filter = 1")
			L.append("centered = false")
			L.append("region_enabled = true")
			L.append("region_rect = Rect2(0, 0, %d, %d)" % [w, h])
			L.append("position = Vector2%s" % _vec(Vector2(px, py)))
			L.append("texture = ExtResource(\"t_%s\")" % tile_name)
			L.append("")


func _emit_wall(L: PackedStringArray, n: int, pos: Vector2) -> void:
	L.append("[node name=\"Wall%d\" type=\"StaticBody2D\" parent=\".\"]" % n)
	L.append("position = Vector2%s" % _vec(pos))
	L.append("collision_layer = 2")
	L.append("")
	L.append("[node name=\"Collision\" type=\"CollisionShape2D\" parent=\"Wall%d\"]" % n)
	L.append("shape = SubResource(\"Shape_wall\")")
	L.append("")
	L.append("[node name=\"Visual\" type=\"Node2D\" parent=\"Wall%d\"]" % n)
	L.append("")
	var cols := WALL_TILES.x
	var rows := WALL_TILES.y
	var start := Vector2(-(cols * TILE) / 2.0, -(rows * TILE) / 2.0)
	for ry in rows:
		for cx in cols:
			L.append("[node name=\"W%d_%d\" type=\"Sprite2D\" parent=\"Wall%d/Visual\"]" % [cx, ry, n])
			L.append("texture_filter = 1")
			L.append("centered = false")
			L.append("position = Vector2%s" % _vec(start + Vector2(cx * TILE, ry * TILE)))
			L.append("texture = ExtResource(\"t_wall\")")
			L.append("")


# ── helpers de formatação (o .tscn exige floats com ponto) ───────────────────

func _vec(v: Vector2) -> String:
	return "(%s, %s)" % [_f(v.x), _f(v.y)]


func _f(x: float) -> String:
	if is_equal_approx(x, roundf(x)):
		return "%d" % int(roundf(x))
	return String.num(x, 4)


func _color(c: Color) -> String:
	return "(%s, %s, %s, %s)" % [_f(c.r), _f(c.g), _f(c.b), _f(c.a)]


## ATENÇÃO ao formato: no .tscn, `PackedVector2Array` é uma lista PLANA de floats
## (`PackedVector2Array(-320, -210, 320, -210, ...)`), NÃO uma lista de tuplas.
## Já as propriedades como `position` usam `Vector2(x, y)`. Errar isso gera o
## críptico "Parse error" na linha do polygon.
func _rect_poly(size: Vector2) -> String:
	var h := size / 2.0
	var xs := [-h.x, h.x, h.x, -h.x]
	var ys := [-h.y, -h.y, h.y, h.y]
	var parts: PackedStringArray = PackedStringArray()
	for i in 4:
		parts.append(_f(xs[i]))
		parts.append(_f(ys[i]))
	return "(%s)" % ", ".join(parts)
