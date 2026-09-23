extends RefCounted
class_name MobaSpriteBank

## MobaSpriteBank - carrega e cacheia a arte PICO-8 gerada no Aseprite.
##
## POR QUE EXISTE: a arte é gerada por FERRAMENTA (`tools/art/gen_art.lua`), não
## importada à mão. Este banco é a única porta de entrada dela no jogo: todo mundo
## (golem, jogador, rio, power-up) pede textura AQUI, e o cache garante que os
## mesmos PNGs não sejam carregados 50 vezes.
##
## FALLBACK: se os PNGs não existirem (ex.: alguém clonou o repo sem rodar as
## ferramentas), `try_texture()` devolve null e quem chamou desenha a versão
## procedural antiga. O jogo NUNCA quebra por falta de arte — só fica menos bonito.
##
## GRADE PICO-8: tiles de 8px, sprites de 16px, tudo com contorno escuro de 1px.
## Ampliação para a tela sempre por fator INTEIRO com `INTERPOLATE_NEAREST`
## (pixel art não se interpola).

const SPRITES_DIR := "res://assets/art/sprites"
const TILES_DIR := "res://assets/art/tiles"
const RIVER_DIR := "res://assets/art/river"

## Elementos na ordem canônica do ciclo 生 (a mesma de Elements.ORDER).
const ORDER: Array[String] = ["wood", "fire", "earth", "metal", "water"]

## Cache: caminho -> Texture2D (ou null se ausente, para não tentar de novo).
static var _cache: Dictionary = {}
## Cache: direção/frame -> nome do arquivo, montado uma vez.
static var _avatar_index: Dictionary = {}


# ═══════════════════════════════════════════════════════════════════════════════
# CARREGAMENTO
# ═══════════════════════════════════════════════════════════════════════════════

## Textura do caminho, ou null. Nunca lança: ausência é um estado válido.
static func _load(path: String) -> Texture2D:
	if _cache.has(path):
		return _cache[path]
	var tex: Texture2D = null
	if ResourceLoader.exists(path):
		var res := load(path)
		if res is Texture2D:
			tex = res
	_cache[path] = tex
	return tex


## Textura pública (null se a arte não foi gerada).
static func try_texture(path: String) -> Texture2D:
	return _load(path)


## Há arte PICO-8 disponível? (usado para decidir a arena)
static func is_available() -> bool:
	return _load("%s/golem_fire_1.png" % SPRITES_DIR) != null


# ═══════════════════════════════════════════════════════════════════════════════
# GOLEMS (16x16, 2 frames de caminhada)
# ═══════════════════════════════════════════════════════════════════════════════

static func golem(element: String, frame: int = 1) -> Texture2D:
	var f := 1 if frame != 2 else 2
	return _load("%s/golem_%s_%d.png" % [SPRITES_DIR, element, f])


## Escolhe o frame de caminhada pelo tempo decorrido (a IA do golem não anima
## sozinha; o visual é dirigido pelo tempo, que é determinístico o bastante).
static func golem_walk_frame(elapsed: float, moving: bool) -> int:
	if not moving:
		return 1
	return 1 if int(elapsed * 6.0) % 2 == 0 else 2


# ═══════════════════════════════════════════════════════════════════════════════
# AVATAR (16x16)
# ═══════════════════════════════════════════════════════════════════════════════

## Textura do avatar por direção e frame. `dir` em {"down","up","side"}.
## "side" é desenhado olhando para a DIREITA; para a esquerda, espelhe com
## `flip_h` (o chamador decide, porque `flip_h` é propriedade do nó).
static func avatar(dir: String, frame: int = 1) -> Texture2D:
	var d := dir
	if d != "down" and d != "up" and d != "side":
		d = "down"
	var f := 2 if frame == 2 else 1
	return _load("%s/avatar_%s%d.png" % [SPRITES_DIR, d, f])


## Ação pontual do avatar: "punch", "guard", "hurt".
static func avatar_action(action: String) -> Texture2D:
	if action != "punch" and action != "guard" and action != "hurt":
		return null
	return _load("%s/avatar_%s.png" % [SPRITES_DIR, action])


## Direção a partir de um vetor de mira/movimento, em 4 poses.
## Predominância do eixo maior; o sinal de X define o espelhamento.
static func dir_from_vector(v: Vector2) -> String:
	if v.length_squared() < 0.01:
		return "down"
	if absf(v.x) >= absf(v.y):
		return "side"
	return "down" if v.y > 0.0 else "up"


## Precisa de `flip_h`? (só a pose "side" olha para a direita por padrão)
static func needs_flip(dir: String, v: Vector2) -> bool:
	return dir == "side" and v.x < 0.0


# ═══════════════════════════════════════════════════════════════════════════════
# ORBS, ÍCONES E RIO
# ═══════════════════════════════════════════════════════════════════════════════

static func orb(element: String) -> Texture2D:
	return _load("%s/orb_%s.png" % [SPRITES_DIR, element])


static func icon(spell_id: String) -> Texture2D:
	return _load("%s/icon_%s.png" % [SPRITES_DIR, spell_id])


static func river(element: String, frame: int = 1) -> Texture2D:
	var f := 2 if frame == 2 else 1
	return _load("%s/river_%s_%d.png" % [RIVER_DIR, element, f])


static func river_frame(elapsed: float) -> int:
	return 1 if int(elapsed * 5.0) % 2 == 0 else 2


static func powerup(element: String) -> Texture2D:
	return _load("%s/powerup_%s.png" % [RIVER_DIR, element])


# ═══════════════════════════════════════════════════════════════════════════════
# TILES (8x8)
# ═══════════════════════════════════════════════════════════════════════════════

static func tile(name: String) -> Texture2D:
	return _load("%s/tile_%s.png" % [TILES_DIR, name])


## Preenche um retângulo com um tile repetido (Sprite2D com `region_enabled`,
## recortando a borda) — mesmo espírito de `Pico8Tiles.fill_rect`, mas usando a
## textura do Aseprite.
static func fill_rect(parent: Node2D, center: Vector2, size: Vector2,
		texture: Texture2D, tile_px: int = 8) -> Array:
	var created: Array = []
	if texture == null or size.x <= 0.0 or size.y <= 0.0:
		return created
	var cols := int(ceil(size.x / float(tile_px)))
	var rows := int(ceil(size.y / float(tile_px)))
	var start := center - size / 2.0
	for ry in rows:
		for cx in cols:
			var s := Sprite2D.new()
			s.texture = texture
			s.region_enabled = true
			var region := Rect2(0, 0, tile_px, tile_px)
			var px := start.x + cx * tile_px
			var py := start.y + ry * tile_px
			if px + tile_px > center.x + size.x / 2.0:
				region.size.x = (center.x + size.x / 2.0) - px
			if py + tile_px > center.y + size.y / 2.0:
				region.size.y = (center.y + size.y / 2.0) - py
			s.region_rect = region
			s.centered = false
			s.position = Vector2(px, py)
			# Pixel art: amostragem dura, sem filtro.
			s.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
			parent.add_child(s)
			created.append(s)
	return created
