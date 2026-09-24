extends RefCounted
class_name ContactSheet

## ATENCAO (headless): referencias a outro `class_name` vem de `preload`.
const HanziGlyph := preload("res://scripts/arena/hanzi_glyph.gd")

## ContactSheet - compõe PNGs num único "contact sheet" ampliado, com rótulos.
##
## Por que existe: o agente não consegue "ver" imagens, então quem julga a direção
## de arte é a pessoa. Um PNG único, com vizinho-mais-próximo e ampliação inteira,
## é o formato em que se bate o olho e se decide em 5 segundos — em vez de abrir
## 80 arquivos.
##
## Tudo é composto por código (Image.blit_rect): nenhuma dependência de biblioteca
## de imagem, nenhum serviço externo. Os rótulos são rasterizados com o MESMO
## motor de fonte do jogo (HanziGlyph), então o que você vê aqui é exatamente o
## glifo que aparece na tela.

## Cores da folha. ATENÇÃO: os glifos são BRANCOS (alfa 1-bit) e ganham cor por
## `self_modulate` no jogo — então o painel precisa ser ESCURO, senão o glifo
## desaparece. Estes valores são 0..1 (0.13 = cinza bem escuro); escrever 13,13,16
## deixaria o painel quase branco e o glifo invisível.
const BG := Color(0.07, 0.07, 0.09, 1.0)       # fundo da folha
const PANEL := Color(0.16, 0.16, 0.20, 1.0)    # painel da célula
const GRID := Color(0.30, 0.30, 0.36, 1.0)     # moldura da célula
const LABEL := Color(0.92, 0.92, 0.96, 1.0)    # rótulo principal
const LABEL_DIM := Color(0.62, 0.62, 0.70, 1.0) # rótulo secundário

## Ampliação inteira: pixel art só pode ser ampliada por fator inteiro com
## amostragem NEAREST, senão vira borrão.
const ZOOM := 8
const CELL_PAD := 10
const LABEL_H := 22
const MARGIN := 24
const TITLE_H := 46
const ROW_GAP := 18


## Uma "faixa" horizontal rotulada: título + N imagens, com zoom próprio.
## O zoom é POR FAIXA porque 8px (tile) e 24px (glifo) pedem ampliações
## diferentes para caber bem no mesmo olhar.
class Strip:
	var title: String
	var items: Array            ## Array de {"img": Image, "label": String}
	var zoom: int

	func _init(t: String = "", i: Array = [], z: int = ZOOM) -> void:
		title = t
		items = i
		zoom = z


## Compõe uma folha a partir de faixas. `sheet_w` é a largura alvo; faixas mais
## largas são QUEBRADAS em várias linhas, para a folha não virar um banner
## horizontal impossível de olhar.
static func compose(strips: Array, sheet_w: int = 1500,
		title: String = "五 CINCO ELEMENTOS - FOLHA DE CONTATO DA ARTE") -> Image:
	# ── Passo 1: medir, quebrando faixas largas demais em sub-faixas ───────────
	var rows: Array = []      # cada item: {"title": String, "items": Array, "zoom": int}
	for s: Strip in strips:
		var avail := sheet_w - MARGIN * 2
		var chunk: Array = []
		var chunk_w := 0
		for it: Dictionary in s.items:
			var im: Image = it.get("img")
			var cw := (im.get_width() if im != null else 8) * s.zoom + CELL_PAD * 2
			if not chunk.is_empty() and chunk_w + cw > avail:
				rows.append({"title": s.title, "items": chunk, "zoom": s.zoom})
				chunk = []
				chunk_w = 0
			chunk.append(it)
			chunk_w += cw
		if not chunk.is_empty():
			rows.append({"title": s.title, "items": chunk, "zoom": s.zoom})

	var row_heights: Array[int] = []
	for r: Dictionary in rows:
		var z: int = r["zoom"]
		var cell_src_h := 0
		for it: Dictionary in r["items"]:
			var im: Image = it.get("img")
			if im != null:
				cell_src_h = maxi(cell_src_h, im.get_height())
		row_heights.append(cell_src_h * z + CELL_PAD * 2 + 6)

	var height := MARGIN + TITLE_H
	for rh: int in row_heights:
		height += LABEL_H + rh + ROW_GAP
	height += MARGIN

	var sheet := Image.create(sheet_w, height, false, Image.FORMAT_RGBA8)
	sheet.fill(BG)

	# ── Passo 2: desenhar ─────────────────────────────────────────────────────
	var y := MARGIN
	_draw_text(sheet, title, MARGIN, y, 3, LABEL)
	y += TITLE_H
	for i in rows.size():
		y = _draw_row(sheet, rows[i], y, row_heights[i])
		y += ROW_GAP
	# Achata o alfa: sem isto o PNG fica com buracos e visualizadores mostram
	# BRANCO onde deveria ser painel escuro (ver a nota sobre blit_rect abaixo).
	return flatten(sheet, BG)


## Desenha uma linha (título + células) e devolve o Y seguinte.
static func _draw_row(sheet: Image, row: Dictionary, top: int, row_h: int) -> int:
	var zoom: int = row["zoom"]
	_draw_text(sheet, str(row["title"]), MARGIN, top, 2, LABEL)
	var row_top := top + LABEL_H
	var x := MARGIN
	for it: Dictionary in row["items"]:
		var im: Image = it.get("img")
		if im == null:
			continue
		var label := str(it.get("label", ""))
		var pw := im.get_width() * zoom
		var ph := im.get_height() * zoom
		var cell_w := pw + CELL_PAD * 2
		var cell_h := ph + CELL_PAD * 2
		_fill_rect(sheet, Rect2i(x, row_top, cell_w, cell_h), PANEL)
		_frame_rect(sheet, Rect2i(x, row_top, cell_w, cell_h), GRID)
		# COMPÕE o sprite (não `blit_rect`, que abriria buraco de alfa no painel).
		_blend(sheet, _zoom_nearest(im, zoom), Vector2i(x + CELL_PAD, row_top + CELL_PAD))
		# Rótulo CENTRALIZADO abaixo da célula. Sem centralizar, os rótulos das
		# células estreitas (8px) se sobrepõem e viram sopa de letras.
		if not label.is_empty():
			var short := label.substr(0, 5)
			var lw := _text_width(short, 2)
			# Se o texto for mais largo que a célula, encurta para o essencial.
			if lw > cell_w - 4 and label.length() > 1:
				short = label.substr(0, 1)
				lw = _text_width(short, 2)
			var lx := x + maxi(2, (cell_w - lw) / 2)
			_draw_text(sheet, short, lx, row_top + cell_h + 2, 2, LABEL_DIM)
		x += cell_w
	return row_top + row_h


## Largura aproximada de um texto no nosso renderizador de glifos.
static func _text_width(text: String, scale: int) -> int:
	var w := 0
	for i in text.length():
		w += (4 if text.substr(i, 1) == " " else 12) * scale
	return w


## Ampliação por fator inteiro com amostragem NEAREST (pixel art sem borrão).
## Usa `Image.resize(..., INTERPOLATE_NEAREST)`, que é nativo: a versão anterior
## fazia um laço por pixel e travava em folhas com centenas de glifos.
static func _zoom_nearest(src: Image, zoom: int) -> Image:
	var img := src
	if img.get_format() != Image.FORMAT_RGBA8:
		img = img.duplicate()
		img.convert(Image.FORMAT_RGBA8)
	if zoom <= 1:
		return img
	var out := img.duplicate()
	out.resize(img.get_width() * zoom, img.get_height() * zoom, Image.INTERPOLATE_NEAREST)
	return out


# ── primitivas de desenho ────────────────────────────────────────────────────
# ⚠️ ARMADILHA APRENDIDA AQUI: `Image.blit_rect` COPIA os pixels, inclusive os
# transparentes — ele NÃO compõe sobre o destino. Usar blit_rect para desenhar um
# sprite com áreas transparentes ABRE BURACOS de alfa 0 no destino. Visualizadores
# de imagem desenham transparência sobre BRANCO, então a folha parecia cheia de
# retângulos brancos quando na verdade estava vazada. A correção é compor:
# `blend_rect` (alfa sobre o destino) e nunca deixar buraco no fundo.

static func _fill_rect(img: Image, r: Rect2i, c: Color) -> void:
	var x1 := mini(r.position.x + r.size.x, img.get_width())
	var y1 := mini(r.position.y + r.size.y, img.get_height())
	for y in range(maxi(0, r.position.y), maxi(0, y1)):
		for x in range(maxi(0, r.position.x), maxi(0, x1)):
			img.set_pixel(x, y, c)


## Compõe `src` sobre `dst` com alfa (não abre buraco).
static func _blend(img: Image, src: Image, at: Vector2i) -> void:
	img.blend_rect(src, Rect2i(0, 0, src.get_width(), src.get_height()), at)


## Deixa a imagem 100% opaca: onde o alfa é 0, pinta o fundo. Garante que nenhum
## visualizador (nem o Godot) mostre "branco" onde deveria haver painel escuro.
static func flatten(img: Image, background: Color = BG) -> Image:
	var out := Image.create(img.get_width(), img.get_height(), false, Image.FORMAT_RGBA8)
	out.fill(background)
	out.blend_rect(img, Rect2i(0, 0, img.get_width(), img.get_height()), Vector2i.ZERO)
	# blend_rect pode deixar alfa parcial; força opaco.
	for y in out.get_height():
		for x in out.get_width():
			var c := out.get_pixel(x, y)
			out.set_pixel(x, y, Color(c.r, c.g, c.b, 1.0))
	return out


static func _frame_rect(img: Image, r: Rect2i, c: Color) -> void:
	_fill_rect(img, Rect2i(r.position.x, r.position.y, r.size.x, 1), c)
	_fill_rect(img, Rect2i(r.position.x, r.position.y + r.size.y - 1, r.size.x, 1), c)
	_fill_rect(img, Rect2i(r.position.x, r.position.y, 1, r.size.y), c)
	_fill_rect(img, Rect2i(r.position.x + r.size.x - 1, r.position.y, 1, r.size.y), c)


static func _draw_title(img: Image, text: String, x: int, y: int) -> int:
	_draw_text(img, text, x, y, 3, LABEL)
	return y


## Desenha texto usando os glifos do HanziGlyph (mesmo motor do jogo). `scale`
## amplia por fator inteiro para o rótulo não borrar. O rótulo fica legível mesmo
## em 8px porque é rasterizado no corpo 12 (compatível) pelo mesmo caminho.
static func _draw_text(img: Image, text: String, x: int, y: int, scale: int, color: Color) -> void:
	var cursor := x
	for i in text.length():
		var ch := text.substr(i, 1)
		if ch == " ":
			cursor += 4 * scale
			continue
		var g: Image = _glyph(ch, 12)
		if g == null:
			cursor += 5 * scale
			continue
		var big := _zoom_nearest(_tint(g, color), scale)
		if cursor + big.get_width() > img.get_width():
			break
		_blend(img, big, Vector2i(cursor, y))
		cursor += big.get_width()


## Glifo branco do `HanziGlyph` (1-bit), reencaixado em `size`x`size`.
static func _glyph(ch: String, size: int) -> Image:
	var src: Image = HanziGlyph._render_glyph(ch, size)
	if src == null:
		return null
	return src


## Aplica uma cor num glifo branco preservando o alfa (a cor do rótulo).
static func _tint(src: Image, color: Color) -> Image:
	var out := Image.create(src.get_width(), src.get_height(), false, Image.FORMAT_RGBA8)
	for y in src.get_height():
		for x in src.get_width():
			var a := src.get_pixel(x, y).a
			out.set_pixel(x, y,
				Color(color.r, color.g, color.b, a) if a >= 0.5 else Color(0, 0, 0, 0))
	return out
