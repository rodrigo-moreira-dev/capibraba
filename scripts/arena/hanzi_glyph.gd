extends RefCounted
class_name HanziGlyph

## ATENCAO (headless): `--headless --script` nao registra classes globais, entao
## referencias a outro `class_name` vem de `preload` (ver validate_scripts.gd).
const ELEMENTS := preload("res://scripts/moba/elements.gd")
const SPELLS := preload("res://scripts/moba/spell_catalog.gd")

## HanziGlyph - os HANZI (caracteres chineses) como SISTEMA DE ARTE do modo MOBA.
##
## Tese: no 五 (Five Elements) o caractere chines nao e enfeite - ele e a
## LINGUAGEM DE FORMA do jogo. Cada elemento, cada orbe e cada magia e
## identificavel pelo seu glifo, o que satisfaz a invariante de acessibilidade
## C3 ("significado nunca depende so de cor"): o jogador le 木/火/土/金/水 e nao
## apenas um tom de verde/vermelho.
##
## COMO FUNCIONA: rasterizamos o glifo a partir de uma fonte CJK do sistema,
## direto do ATLAS da fonte (render_glyph + get_texture_image) e recortamos a
## celula do glifo. O resultado e uma ImageTexture em pixel art:
##   - antialiasing DESLIGADO   -> arestas duras, sem meio-tom
##   - subpixel DESLIGADO       -> nada de posicionamento fracionario
##   - hinting DESLIGADO        -> forma fiel a grade de pixels
## Em escalas pequenas (16/24 px) isso le exatamente como pixel art e casa com os
## tiles e sprites procedurais do projeto (MobaTiles/GolemSprites).
##
## CACHE: cada glifo e cacheado por (caractere, tamanho). Rasterizar de novo a
## cada frame seria caro; o cache torna `glyph_texture()` barato para HUD.
##
## FALLBACK: se o SO nao tiver fonte CJK, `is_available()` devolve false e
## `try_glyph_texture()` devolve null - quem chama deve cair para a SILHUETA
## geometrica do elemento (Elements.shape) + cor + texto. O jogo NUNCA depende do
## glifo para ser jogavel.

## Fontes CJK procuradas, em ordem de preferencia (Windows, depois Linux/Android
## e macOS). A primeira que existir e usada.
const FONT_CANDIDATES: Array[String] = [
	"C:/Windows/Fonts/msyh.ttc",     # Microsoft YaHei (chines simplificado)
	"C:/Windows/Fonts/msyhbd.ttc",
	"C:/Windows/Fonts/simhei.ttf",   # SimHei
	"C:/Windows/Fonts/simsun.ttc",   # SimSun
	"C:/Windows/Fonts/msjh.ttc",     # Microsoft JhengHei (tradicional)
	"C:/Windows/Fonts/YuGothM.ttc",  # Yu Gothic (JP - kanji cobre os hanzi)
	"/usr/share/fonts/opentype/noto/NotoSansCJK-Bold.ttc",
	"/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc",
	"/usr/share/fonts/truetype/noto/NotoSansCJK-Regular.ttc",
	"/system/fonts/NotoSansCJK-Regular.ttc",
	"/System/Library/Fonts/PingFang.ttc",
]

## Tamanhos em px usados pelo jogo (grade de pixel art: multiplos de 8/16).
const SIZE_ORB := 16    # orbe no HUD
const SIZE_GOLEM := 16  # glifo sobre o golem (reforca a silhueta)
const SIZE_BIG := 32    # anuncios / tela de selecao

static var _font: FontFile = null
static var _system_font: Font = null
static var _font_ready := false
## Cache: "char@size" -> Image recortada (branca, alfa binarizado).
static var _glyph_cache: Dictionary = {}


# ═══════════════════════════════════════════════════════════════════════════════
# FONTE
# ═══════════════════════════════════════════════════════════════════════════════

## Garante a fonte carregada. Devolve null se nao houver fonte CJK no sistema.
static func _ensure_font() -> FontFile:
	if _font_ready:
		return _font
	_font_ready = true
	for path in FONT_CANDIDATES:
		if not FileAccess.file_exists(path):
			continue
		var f := FontFile.new()
		if f.load_dynamic_font(path) != OK:
			continue
		# Pixel art: sem suavizacao, sem subpixel, sem hinting.
		f.set_antialiasing(TextServer.FONT_ANTIALIASING_NONE)
		f.set_subpixel_positioning(TextServer.SUBPIXEL_POSITIONING_DISABLED)
		f.set_hinting(TextServer.HINTING_NONE)
		f.set_allow_system_fallback(true)
		_font = f
		return _font
	# Ultimo recurso: deixa o SO escolher uma fonte CJK pelo nome.
	var sysf := SystemFont.new()
	sysf.font_names = PackedStringArray([
		"Microsoft YaHei", "SimHei", "Noto Sans CJK SC", "Yu Gothic",
		"PingFang SC", "Sans-Serif",
	])
	sysf.antialiasing = TextServer.FONT_ANTIALIASING_NONE
	sysf.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_DISABLED
	sysf.hinting = TextServer.HINTING_NONE
	# Verifica se a fonte resolve um hanzi de verdade antes de aceita-la.
	if sysf.has_char("木".unicode_at(0)):
		_system_font = sysf
	return _font


## Ha como rasterizar hanzi neste sistema?
static func is_available() -> bool:
	_ensure_font()
	return _font != null or _system_font != null


# ═══════════════════════════════════════════════════════════════════════════════
# RASTERIZACAO
# ═══════════════════════════════════════════════════════════════════════════════

## Recorta o atlas do tamanho pedido e devolve a celula do glifo como Image.
## O resultado tem EXATAMENTE `size`x`size` px (pronto para tile 8px).
## Devolve null se o glifo nao existir na fonte (glifo vazio / espaco).
static func _render_glyph(character: String, size: int) -> Image:
	if character.is_empty():
		return null
	var font := _ensure_font()
	# SystemFont: rasteriza pelo atlas da propria fonte (mesma API de Font).
	var any_font: Font = font if font != null else _system_font
	if any_font == null:
		return null
	if not any_font.has_char(character.unicode_at(0)):
		return null

	var cache_key := "%s@%d" % [character, size]
	if _glyph_cache.has(cache_key):
		return _glyph_cache[cache_key]

	# A fonte CJK desenha um pouco FORA da caixa do "em" (木@16 sai 18x17), o que
	# estoura tiles de 8px. Em vez de ESCALAR a imagem (borraria o pixel art),
	# reduzimos o corpo da FONTE ate o glifo caber e entao o reencaixamos num
	# canvas exato - as arestas de 1 bit continuam duras.
	var out: Image = null
	var fs := size
	while fs >= 4:
		var img := _rasterize_one(any_font, character, fs)
		if img == null:
			break
		var box := _opaque_bounds(img)
		if box.size.x <= size and box.size.y <= size and box.size.x > 0 and box.size.y > 0:
			out = _center_on(img, box, size)
			break
		fs -= 1

	if out == null:
		_glyph_cache[cache_key] = null
		return null
	_glyph_cache[cache_key] = out
	return out


## Rasteriza UMA vez no corpo de fonte `fs` e devolve a celula recortada do atlas
## (branca, alfa ja binarizado).
static func _rasterize_one(any_font: Font, character: String, fs: int) -> Image:
	var size_v := Vector2i(fs, 0)
	# render_glyph(cache_index, size, glyph_index): forca a criacao da textura que
	# contem o glifo. `get_texture_count` ja devolve >= 1 depois disso.
	var gi: int = any_font.get_glyph_index(fs, character.unicode_at(0), 0)
	if gi == 0:
		return null
	any_font.render_glyph(0, size_v, gi)

	var tex_count: int = any_font.get_texture_count(0, size_v)
	if tex_count <= 0:
		return null

	var r: Rect2 = any_font.get_glyph_uv_rect(0, size_v, gi)
	if r.size.x <= 0.0 or r.size.y <= 0.0:
		return null

	# Percorre as paginas de atlas ate achar uma que contenha a celula.
	var out: Image = null
	for ti in tex_count:
		var atlas_obj = any_font.get_texture_image(0, size_v, ti)
		if atlas_obj == null or not (atlas_obj is Image):
			continue
		var atlas: Image = atlas_obj
		if r.end.x > float(atlas.get_width()) + 0.5 or r.end.y > float(atlas.get_height()) + 0.5:
			continue
		var x0 := maxi(0, int(floor(r.position.x)))
		var y0 := maxi(0, int(floor(r.position.y)))
		var x1 := mini(atlas.get_width(), int(ceil(r.end.x)))
		var y1 := mini(atlas.get_height(), int(ceil(r.end.y)))
		var w := x1 - x0
		var h := y1 - y0
		if w <= 0 or h <= 0:
			continue
		# O atlas da fonte pode vir em L8/FORMAT_RGBA8 dependendo do driver.
		# `blit_rect` exige formatos iguais, entao normalizamos os dois lados
		# para RGBA8 antes de copiar.
		var src := atlas
		if atlas.get_format() != Image.FORMAT_RGBA8:
			src = atlas.duplicate()
			src.convert(Image.FORMAT_RGBA8)
		out = Image.create(w, h, false, Image.FORMAT_RGBA8)
		out.fill(Color(0, 0, 0, 0))
		out.blit_rect(src, Rect2i(x0, y0, w, h), Vector2i.ZERO)
		break

	if out == null:
		return null

	# Normalizacao para PIXEL ART:
	# 1) binariza o alfa (a fonte sai levemente suave mesmo sem antialiasing);
	# 2) pinta tudo de branco opaco e deixa a COR para o `self_modulate` de quem
	#    desenha - assim o mesmo glifo serve para os 5 elementos.
	var out_w := out.get_width()
	var out_h := out.get_height()
	for y in out_h:
		for x in out_w:
			var px := out.get_pixel(x, y)
			out.set_pixel(x, y, Color(1, 1, 1, 1) if px.a >= 0.5 else Color(0, 0, 0, 0))
	return out


## Recorta a bbox opaca e centraliza num canvas `size`x`size` transparente.
static func _center_on(src: Image, box: Rect2i, size: int) -> Image:
	var canvas := Image.create(size, size, false, Image.FORMAT_RGBA8)
	canvas.fill(Color(0, 0, 0, 0))
	var off := Vector2i((size - box.size.x) / 2, (size - box.size.y) / 2)
	canvas.blit_rect(src, box, off)
	return canvas


## Retângulo da área opaca (bounding box) de uma imagem.
static func _opaque_bounds(src: Image) -> Rect2i:
	var min_x := src.get_width()
	var min_y := src.get_height()
	var max_x := -1
	var max_y := -1
	for y in src.get_height():
		for x in src.get_width():
			if src.get_pixel(x, y).a < 0.5:
				continue
			min_x = mini(min_x, x)
			min_y = mini(min_y, y)
			max_x = maxi(max_x, x)
			max_y = maxi(max_y, y)
	if max_x < 0:
		return Rect2i(0, 0, 0, 0)
	return Rect2i(min_x, min_y, max_x - min_x + 1, max_y - min_y + 1)


# ═══════════════════════════════════════════════════════════════════════════════
# API PUBLICA
# ═══════════════════════════════════════════════════════════════════════════════

## Textura do hanzi, ou null se indisponivel. `size` em px (grade de pixel art).
static func try_glyph_texture(character: String, size: int = SIZE_ORB) -> ImageTexture:
	var img := _render_glyph(character, size)
	if img == null:
		return null
	return ImageTexture.create_from_image(img)


## Textura com fallback: se o glifo nao rasterizar, devolve uma textura vazia 1x1
## transparente (nunca null) para simplificar quem desenha.
static func glyph_texture(character: String, size: int = SIZE_ORB) -> ImageTexture:
	var t := try_glyph_texture(character, size)
	if t != null:
		return t
	var empty := Image.create(1, 1, false, Image.FORMAT_RGBA8)
	empty.fill(Color(0, 0, 0, 0))
	return ImageTexture.create_from_image(empty)


## Glifo de um ELEMENTO (木 火 土 金 水).
static func element_texture(element_id: String, size: int = SIZE_ORB) -> ImageTexture:
	return glyph_texture(ELEMENTS.hanzi(element_id), size)


## Glifo de uma MAGIA (o sentimento: 喜 苦 怒 ...).
static func spell_texture(spell_id: String, size: int = SIZE_BIG) -> ImageTexture:
	var s: Dictionary = SPELLS.get_spell(spell_id)
	if s.is_empty():
		return glyph_texture("?", size)
	return glyph_texture(str(s.get("hanzi", "?")), size)


## Font do sistema pronta para uso em Label/RichTextLabel da UI (o glifo fica
## nitido e escalavel). Devolve null se nao houver fonte CJK.
static func ui_font() -> Font:
	_ensure_font()
	if _font != null:
		return _font
	return _system_font


## Aplica a fonte CJK num Label/RichTextLabel, se disponivel. Devolve true se
## aplicou (para o chamador decidir se mantem ou remove o texto de fallback).
static func apply_to_label(node: Control, size: int = 18) -> bool:
	var f := ui_font()
	if f == null:
		return false
	node.add_theme_font_override("font", f)
	node.add_theme_font_size_override("font_size", size)
	return true


## Limpa o cache. So necessario em testes/headless.
static func clear_cache() -> void:
	_font = null
	_font_ready = false
	_system_font = null
	_glyph_cache.clear()


## Diagnostico: descreve o estado da rasterizacao (usado pela validacao).
static func describe() -> String:
	_ensure_font()
	if _font == null and _system_font == null:
		return "HanziGlyph: SEM FONTE CJK (usando fallback geometrico)"
	var src := "FontFile" if _font != null else "SystemFont"
	var ok := try_glyph_texture("五", SIZE_ORB) != null
	if ok:
		return "HanziGlyph: fonte=%s raster=OK" % src
	return "HanziGlyph: fonte=%s raster=FALHOU" % src
