extends SceneTree

## gen_hex_spike.gd — SPIKE de direção de arte do minigame hexagonal.
##
## NÃO é o minigame: é uma prova de viabilidade (arte + matemática) para decidir
## entre "diagrama hexagonal em pixel art" e "3D + shader de pixel art".
##
## O que ele prova, sem GPU (headless):
##   1. Uma grade hexagonal com centros INTEIROS se rasteriza sem furos nem
##      sobreposição (Voronoi por vizinho mais próximo — amostras por célula).
##   2. O tile tem simetria D2 EXATA no pixel (espelho em X e em Y) e é D6 por
##      0,78% (|A|=16,00 vs |B|=16,12) — números impressos.
##   3. Emblemas construídos como ÓRBITAS de células têm a ordem de simetria
##      declarada (6, 3 ou 2) — verificada por igualdade de conjunto.
##   4. Os PEÕES (pixel art dentro do hexágono, 16x20 e 24x30) são espelhados
##      pela metade direita: D2 EXATA verificada pixel a pixel.
##   5. Contraste de cada cor de jogador contra o fundo (WCAG 3:1 para gráfico):
##      o marrom cru FALHA e precisa de preenchimento erguido em valor.
##   6. A arte é dados de `Image` (CPU) → testável em CI, ao contrário do
##      caminho 3D+shader (o mesmo run imprime RenderingDevice nulo).
##
## Uso:
##   "$GODOT" --headless --path . --script res://tools/art/gen_hex_spike.gd
##
## Saída: assets/art/preview/hex_spike_folha.png (320x1032) + checagens.

const OUT_DIR := "res://assets/art/preview"
const OUT_PNG := "hex_spike_folha.png"

## Rede hexagonal pointy-top com centros inteiros: pixel = A*q + B*r
##   A = (16, 0)  → |A| = 16,00
##   B = (8, 14)  → |B| = 16,12   (quase equilátero: excentricidade 0,78%)
##   det = 16*14 = 224 px² por hexágono
const A16 := Vector2i(16, 0)
const B16 := Vector2i(8, 14)
## Variante grande (HUD/zoom): |A| = 24,00 vs |B| = 24,19.
const A24 := Vector2i(24, 0)
const B24 := Vector2i(12, 21)

# ── Paleta (AGENTS.md §9) ────────────────────────────────────────────────────
const C_BG := Color8(0x14, 0x0A, 0x08)
const C_OUTLINE := Color8(0x0A, 0x07, 0x06)
const C_GRID := Color8(0x6B, 0x5A, 0x48)
const C_DANGER := Color8(0xE6, 0x3A, 0x2E)
const C_INFO := Color8(0x4D, 0xC9, 0xFF)
const C_CHARGE := Color8(0xFF, 0x8C, 0x1A)
const C_WARN := Color8(0xFF, 0xD2, 0x3F)
const C_HOT := Color8(0xFF, 0xB0, 0x3A)
const C_EMBER := Color8(0xF5, 0x61, 0x00)

## Cores de jogador (AGENTS.md §9) — nenhuma é cor de função pura.
const PLAYERS: Array[Color] = [
	Color(0.72, 0.56, 0.28),  # 0 areia
	Color(0.40, 0.24, 0.12),  # 1 marrom  ← o único que falha contraste 3:1
	Color(0.75, 0.30, 0.15),  # 2 terracota
	Color(0.60, 0.60, 0.60),  # 3 cinza
	Color(0.90, 0.55, 0.08),  # 4 laranja
	Color(0.50, 0.25, 0.78),  # 5 roxo
]

## Nomes dos 6 peões (a silhueta é a identidade: C3 — nunca só cor).
const PAWN_NAMES := ["Ponto", "Disco", "Anel", "Fenda-V", "Fenda-H", "Cruz"]

var _img: Image
var _failures := 0


func _initialize() -> void:
	_img = Image.create_empty(320, 1032, false, Image.FORMAT_RGBA8)
	_img.fill(C_BG)

	_panel_arena(Rect2i(0, 0, 320, 180), Vector2i(160, 90), 5)
	_panel_board(Rect2i(0, 188, 320, 170), Vector2i(160, 273), 4)
	_panel_emblems(Rect2i(0, 366, 320, 74))
	_panel_pawns(Rect2i(0, 448, 320, 92))
	_panel_balls(Rect2i(0, 548, 320, 128))
	_panel_mandala(Rect2i(0, 684, 320, 270), Vector2i(160, 819), 8)
	_panel_parry(Rect2i(0, 962, 320, 70))

	_run_checks()

	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	var path := ProjectSettings.globalize_path(OUT_DIR + "/" + OUT_PNG)
	var err := _img.save_png(path)
	if err != OK:
		print("[FALHA] save_png: erro %d" % err)
		_failures += 1
	else:
		print("[i] folha de contato: %s (%dx%d)" % [path, _img.get_width(), _img.get_height()])

	_save_zoom("hex_spike_arena3x.png", Rect2i(0, 0, 320, 180), 3)
	_save_zoom("hex_spike_peoes4x.png", Rect2i(0, 366, 320, 174), 4)

	if _failures == 0:
		print("=== SPIKE HEX: TUDO OK ===")
		quit(0)
	else:
		print("=== SPIKE HEX: %d FALHA(S) ===" % _failures)
		quit(1)


# ══════════════════════════════════════════════════════════════════════════════
# Matemática da rede hexagonal (axial, pointy-top)
# ══════════════════════════════════════════════════════════════════════════════

func _hex_to_px(c: Vector2i, a: Vector2i, b: Vector2i) -> Vector2:
	return Vector2(c.x * a.x + c.y * b.x, c.y * b.y)


func _px_to_hex(p: Vector2, a: Vector2i, b: Vector2i) -> Vector2i:
	var r := p.y / float(b.y)
	var q := (p.x - float(b.x) * r) / float(a.x)
	return _cube_round(q, r)


## Coordenadas axiais fracionárias de um ponto de pixel (0.5 = borda da célula).
func _px_to_axial(p: Vector2, b: Vector2i, a: Vector2i) -> Vector2:
	var r := p.y / float(b.y)
	var q := (p.x - float(b.x) * r) / float(a.x)
	return Vector2(q, r)


func _cube_round(q: float, r: float) -> Vector2i:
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


func _hdist(a: Vector2i, b: Vector2i) -> int:
	var dq := a.x - b.x
	var dr := a.y - b.y
	return int((absi(dq) + absi(dr) + absi(dq + dr)) / 2)


## Rotação de 60° na rede axial: (q, r) → (−r, q+r). Seis aplicações = identidade.
func _rot60(c: Vector2i) -> Vector2i:
	return Vector2i(-c.y, c.x + c.y)


func _flower(radius: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for q in range(-radius, radius + 1):
		for r in range(maxi(-radius, -q - radius), mini(radius, -q + radius) + 1):
			out.append(Vector2i(q, r))
	return out


func _ring(radius: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	if radius == 0:
		return [Vector2i.ZERO]
	for c in _flower(radius):
		if _hdist(c, Vector2i.ZERO) == radius:
			out.append(c)
	return out


# ══════════════════════════════════════════════════════════════════════════════
# Rasterização: cada pixel pertence à célula mais próxima (Voronoi) → sem furos
# ══════════════════════════════════════════════════════════════════════════════

## mode: "flat" (contorno escuro em tudo) | "board" (borda clara, buraco vermelho)
func _paint_cells(rect: Rect2i, a: Vector2i, b: Vector2i, origin: Vector2i, cells: Dictionary,
		mode: String, board_radius: int, inner: Dictionary, detail: Dictionary) -> void:
	var w := rect.size.x
	var h := rect.size.y
	var index := {}
	var list: Array[Vector2i] = []
	for c in cells.keys():
		index[c] = list.size()
		list.append(c)

	var ids := PackedInt32Array()
	ids.resize(w * h)
	ids.fill(-1)
	for py in h:
		for px in w:
			var rel := Vector2(rect.position.x + px + 0.5 - origin.x, rect.position.y + py + 0.5 - origin.y)
			var cell := _px_to_hex(rel, a, b)
			if index.has(cell):
				ids[py * w + px] = index[cell]

	var edges := PackedByteArray()
	var holes := PackedByteArray()
	var outer := PackedByteArray()
	edges.resize(w * h)
	holes.resize(w * h)
	outer.resize(w * h)
	for py in h:
		for px in w:
			var i := py * w + px
			if ids[i] < 0:
				continue
			for oy in range(-1, 2):
				for ox in range(-1, 2):
					if ox == 0 and oy == 0:
						continue
					var nx := px + ox
					var ny := py + oy
					if nx < 0 or ny < 0 or nx >= w or ny >= h:
						edges[i] = 1
						outer[i] = 1
						continue
					if ids[ny * w + nx] != ids[i]:
						edges[i] = 1
						if ids[ny * w + nx] < 0 and board_radius >= 0:
							var nrel := Vector2(rect.position.x + nx + 0.5 - origin.x,
									rect.position.y + ny + 0.5 - origin.y)
							if _hdist(_px_to_hex(nrel, a, b), Vector2i.ZERO) <= board_radius:
								holes[i] = 1
							else:
								outer[i] = 1

	for py in h:
		for px in w:
			var i := py * w + px
			var id := ids[i]
			if id < 0:
				continue
			var gx := rect.position.x + px
			var gy := rect.position.y + py
			if edges[i] == 1:
				var ecol := C_OUTLINE
				if mode == "board":
					if holes[i] == 1:
						ecol = C_DANGER
					elif outer[i] == 1:
						ecol = C_GRID
				_img.set_pixel(gx, gy, ecol)
				continue
			var cell := list[id]
			var col := Color(0, 0, 0, 0)
			var rel := Vector2(gx + 0.5 - origin.x, gy + 0.5 - origin.y)
			if detail.has(cell):
				var ax := _px_to_axial(rel, b, a)
				var lq := ax.x - cell.x
				var lr := ax.y - cell.y
				if maxf(maxf(absf(lq), absf(lr)), absf(lq + lr)) < 0.30:
					col = detail[cell]
			if col.a == 0.0 and inner.has(cell):
				var touch := false
				for oy in range(-1, 2):
					for ox in range(-1, 2):
						var nx := px + ox
						var ny := py + oy
						if nx < 0 or ny < 0 or nx >= w or ny >= h:
							continue
						if edges[ny * w + nx] == 1 and ids[ny * w + nx] == id:
							touch = true
				if touch:
					col = inner[cell]
			if col.a == 0.0:
				col = cells[cell]
			_img.set_pixel(gx, gy, col)


# ══════════════════════════════════════════════════════════════════════════════
# Peão: pixel art DENTRO do hexágono (16x20 ou 24x30), D2 exata por construção
# ══════════════════════════════════════════════════════════════════════════════

## Preenchimento erguido em valor: garante contraste >= 3:1 sobre o fundo escuro
## sem trocar a matiz (a cor continua sendo a cor do jogador).
func _lift(c: Color, amount: float = 0.34) -> Color:
	return c.lerp(Color.WHITE, amount)


func _pawn_image(sym: int, big: bool) -> Image:
	var a := A24 if big else A16
	var b := B24 if big else B16
	var w := 24 if big else 16
	var h := 30 if big else 20
	var img := Image.create_empty(w, h, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var cx := w / 2
	var cy := h / 2
	var fill := _lift(PLAYERS[sym])
	var rim := fill.darkened(0.28)
	var dark := fill.darkened(0.55)
	var core := Color.WHITE.lerp(fill, 0.30)
	for y in h:
		for x in w:
			var rel := Vector2(x + 0.5 - cx, y + 0.5 - cy)
			if _px_to_hex(rel, a, b) != Vector2i.ZERO:
				continue
			var ax := _px_to_axial(rel, b, a)
			var dist := maxf(maxf(absf(ax.x), absf(ax.y)), absf(ax.x + ax.y))
			# Os dois eixos de corte são invariantes sob os dois espelhos da rede:
			#   vertical   |2q + r|  ·  horizontal  |r|
			var slit_v := absf(2.0 * ax.x + ax.y) < 0.11
			var slit_h := absf(ax.y) < 0.055
			# Bisel radial (escurece a borda): profundidade SEM quebrar a simetria.
			var col := rim if dist > 0.40 else fill
			match sym:
				0:  # Ponto
					col = core if dist < 0.20 else (rim if dist > 0.40 else dark)
				1:  # Disco
					col = core if dist < 0.14 else col
				2:  # Anel
					if dist < 0.13:
						col = core
					elif dist < 0.26:
						col = dark
				3:  # Fenda-V
					if slit_v:
						col = dark
					elif dist < 0.14:
						col = core
				4:  # Fenda-H
					if slit_h:
						col = dark
					elif dist < 0.14:
						col = core
				_:  # Cruz
					if slit_v or slit_h:
						col = dark
					elif dist < 0.14:
						col = core
			img.set_pixel(x, y, col)

	# Contorno escuro de 1px (só onde há vizinho opaco)
	var out := img.duplicate() as Image
	for y in h:
		for x in w:
			if img.get_pixel(x, y).a > 0.0:
				continue
			var touch := false
			for oy in range(-1, 2):
				for ox in range(-1, 2):
					var nx := x + ox
					var ny := y + oy
					if nx >= 0 and ny >= 0 and nx < w and ny < h and img.get_pixel(nx, ny).a > 0.0:
						touch = true
			if touch:
				out.set_pixel(x, y, C_OUTLINE)
	return out


# ══════════════════════════════════════════════════════════════════════════════
# Painéis da folha de contato
# ══════════════════════════════════════════════════════════════════════════════

## Painel 1 — ARENA REAL (visão de jogo 320x180): tabuleiro raio 5, 4 peões,
## 2 hellballs, 1 hexe rachado, 1 ameaçado, 2 buracos. É o que decide a arte.
func _panel_arena(rect: Rect2i, origin: Vector2i, radius: int) -> void:
	var palette := [
		Color8(0x2E, 0x27, 0x22), Color8(0x2A, 0x23, 0x1F), Color8(0x27, 0x20, 0x1D),
		Color8(0x24, 0x1E, 0x1B), Color8(0x21, 0x1B, 0x18), Color8(0x1F, 0x1A, 0x17),
	]
	var cells := {}
	var inner := {}
	for c in _flower(radius):
		var ring := _hdist(c, Vector2i.ZERO)
		cells[c] = palette[ring]
		if ring == radius:
			inner[c] = C_EMBER.lerp(C_GRID, 0.45)  # borda = beira do abismo
	cells.erase(Vector2i(5, 0))
	cells.erase(Vector2i(-2, 5))
	var cracked: Vector2i = _ring(4)[3]
	cells[cracked] = (palette[3] as Color).lerp(C_DANGER, 0.40)
	inner[cracked] = C_DANGER
	var warned: Vector2i = _ring(3)[1]
	inner[warned] = C_WARN
	_paint_cells(rect, A16, B16, origin, cells, "board", radius, inner, {})

	# 2 hellballs: T2 (raio 1) e T3 (raio 2)
	for pair in [[Vector2i(2, -3), 1, 2], [Vector2i(-4, 3), 2, 3]]:
		var ball: Vector2i = pair[0]
		var r: int = pair[1]
		var t: int = pair[2]
		var bc := {}
		var bi := {}
		var bd := {}
		for o in _flower(r):
			var ring := _hdist(o, Vector2i.ZERO)
			bc[ball + o] = C_CHARGE.darkened(0.50 - 0.12 * mini(ring, 3))
			if t == 3:
				bi[ball + o] = C_WARN
			if ring == r:
				bd[ball + o] = C_HOT.darkened(0.15)
		_paint_cells(rect, A16, B16, origin, bc, "flat", -1, bi, bd)

	# 4 peões, cada um num hexágono
	var spots := [
		[Vector2i(0, 0), 0], [Vector2i(-3, 1), 1], [Vector2i(3, -1), 4], [Vector2i(1, 4), 5],
	]
	for pair in spots:
		var cell: Vector2i = pair[0]
		var sym: int = pair[1]
		var p := origin + Vector2i(_hex_to_px(cell, A16, B16))
		var pawn := _pawn_image(sym, false)
		_img.blend_rect(pawn, Rect2i(0, 0, pawn.get_width(), pawn.get_height()),
				Vector2i(p.x - pawn.get_width() / 2, p.y - pawn.get_height() / 2))


## Painel 2 — Diagrama do tabuleiro (raio 4): anéis, 3 rachados, 1 ameaçado, 3 buracos.
func _panel_board(rect: Rect2i, origin: Vector2i, radius: int) -> void:
	var palette := [
		Color8(0x3A, 0x31, 0x2A), Color8(0x33, 0x2B, 0x25), Color8(0x2C, 0x25, 0x20),
		Color8(0x26, 0x20, 0x1C), Color8(0x21, 0x1B, 0x18),
	]
	var cells := {}
	var inner := {}
	var detail := {}
	for c in _flower(radius):
		cells[c] = palette[_hdist(c, Vector2i.ZERO)]
	detail[Vector2i.ZERO] = C_HOT
	var r3 := _ring(3)
	for i in [0, 2, 4]:
		var c: Vector2i = r3[i]
		cells[c] = (palette[3] as Color).lerp(C_DANGER, 0.45)
		inner[c] = C_DANGER
		detail[c] = C_DANGER
	var warned: Vector2i = _ring(2)[1]
	cells[warned] = (palette[2] as Color).lerp(C_WARN, 0.30)
	inner[warned] = C_WARN
	for c in [Vector2i(4, 0), Vector2i(3, 1), Vector2i(-4, 4)]:
		cells.erase(c)
	_paint_cells(rect, A16, B16, origin, cells, "board", radius, inner, detail)


## Painel 3 — 6 EMBLEMAS (escala de lobby/HUD): órbitas de células.
func _panel_emblems(rect: Rect2i) -> void:
	var glyphs := _emblems()
	for i in glyphs.size():
		var center := Vector2i(44 + i * 48, rect.position.y + 36)
		var sub := Rect2i(center.x - 28, center.y - 30, 56, 60)
		var ghost := {}
		for c in _flower(1):
			ghost[c] = Color8(0x26, 0x20, 0x1C)
		_paint_cells(sub, A16, B16, center, ghost, "flat", -1, {}, {})
		var cells := {}
		var detail := {}
		for c in glyphs[i]:
			cells[c] = _lift(PLAYERS[i], 0.20)
		detail[Vector2i.ZERO] = Color.WHITE.lerp(PLAYERS[i], 0.30)
		_paint_cells(sub, A16, B16, center, cells, "flat", -1, {}, detail)


## Painel 4 — 6 PEÕES em 16x20 (linha de cima) e 24x30 (linha de baixo).
func _panel_pawns(rect: Rect2i) -> void:
	for i in 6:
		var small := _pawn_image(i, false)
		var p := Vector2i(30 + i * 52, rect.position.y + 20)
		_img.blend_rect(small, Rect2i(0, 0, small.get_width(), small.get_height()),
				Vector2i(p.x - 8, p.y - 10))
	for i in 3:
		var big := _pawn_image(i, true)
		var p := Vector2i(90 + i * 70, rect.position.y + 64)
		var ghost := {}
		for c in _flower(2):
			ghost[c] = Color8(0x26, 0x20, 0x1C)
		_paint_cells(Rect2i(p.x - 40, p.y - 36, 80, 72), A24, B24, p, ghost, "flat", -1, {}, {})
		_img.blend_rect(big, Rect2i(0, 0, big.get_width(), big.get_height()),
				Vector2i(p.x - 12, p.y - 15))


## Painel 5 — Hellball por tier: T1 (1 hex), T2 (flor 1), T3 (flor 2),
## T4 supercarga (flor 3 com buracos no anel 1 — fractal de instabilidade).
func _panel_balls(rect: Rect2i) -> void:
	var cy := rect.position.y + 62
	var tiers := [_flower(0), _flower(1), _flower(2), _flower(3)]
	for t in 4:
		var center := Vector2i(44 + t * 78, cy)
		var sub := Rect2i(center.x - 38, center.y - 62, 76, 124)
		var cells := {}
		var inner := {}
		var detail := {}
		for c in tiers[t]:
			if t == 3 and _hdist(c, Vector2i.ZERO) == 1:
				continue
			var ring := _hdist(c, Vector2i.ZERO)
			var base := C_CHARGE
			if t == 3:
				base = C_CHARGE.lerp(C_WARN, 0.35)
			cells[c] = base.darkened(0.55 - 0.11 * mini(ring, 4))
			if t == 3:
				inner[c] = C_WARN
			if ring >= 2:
				detail[c] = C_HOT.darkened(0.25)
		detail[Vector2i.ZERO] = C_HOT.lerp(Color.WHITE, 0.45)
		_paint_cells(sub, A16, B16, center, cells, "flat", -1, inner, detail)


## Painel 6 — Mandala fractal (raio 8): Sierpinski hexagonal (tira anéis 1,4,7)
## + 6 raios acesos. É a prova de "simbologia fractal simétrica".
func _panel_mandala(rect: Rect2i, origin: Vector2i, radius: int) -> void:
	var cells := {}
	var inner := {}
	var detail := {}
	for c in _flower(radius):
		var ring := _hdist(c, Vector2i.ZERO)
		if ring % 3 == 1:
			continue
		var t := float(ring) / float(radius)
		cells[c] = Color8(0x24, 0x1E, 0x1A).lerp(Color8(0x8A, 0x74, 0x5C), t)
		if ring >= 6:
			detail[c] = C_HOT.darkened(0.15)
	for c in cells.keys():
		if c.x == 0 or c.y == 0 or c.x + c.y == 0:
			inner[c] = C_HOT
	detail[Vector2i.ZERO] = C_HOT.lerp(Color.WHITE, 0.5)
	_paint_cells(rect, A16, B16, origin, cells, "flat", -1, inner, detail)


## Painel 7 — Parry/reflexo (16px) + o mesmo motivo em tile 24px.
func _panel_parry(rect: Rect2i) -> void:
	var y := rect.position.y + 36
	var o := Vector2i(70, y)
	var cells := {}
	var inner := {}
	var detail := {}
	cells[Vector2i.ZERO] = _lift(PLAYERS[0], 0.20)
	inner[Vector2i.ZERO] = C_INFO
	detail[Vector2i.ZERO] = Color.WHITE.lerp(PLAYERS[0], 0.30)
	cells[Vector2i(1, 0)] = C_CHARGE.darkened(0.15)
	inner[Vector2i(1, 0)] = C_WARN
	detail[Vector2i(1, 0)] = C_HOT.lerp(Color.WHITE, 0.4)
	cells[Vector2i(2, 0)] = C_INFO.darkened(0.35)
	cells[Vector2i(3, 0)] = C_INFO.darkened(0.65)
	_paint_cells(Rect2i(o.x - 60, o.y - 34, 120, 68), A16, B16, o, cells, "flat", -1, inner, detail)
	var pawn := _pawn_image(5, false)
	_img.blend_rect(pawn, Rect2i(0, 0, 16, 20), Vector2i(o.x - 8, o.y - 10))

	var o2 := Vector2i(244, y)
	var cells2 := {}
	var inner2 := {}
	var detail2 := {}
	var palette := {0: Color8(0x5A, 0x4A, 0x3C), 1: Color8(0x42, 0x37, 0x2E), 2: Color8(0x2E, 0x27, 0x22)}
	for c in _flower(2):
		cells2[c] = palette[_hdist(c, Vector2i.ZERO)]
	cells2[Vector2i(1, 0)] = C_DANGER.darkened(0.35)
	inner2[Vector2i(1, 0)] = C_DANGER
	_paint_cells(Rect2i(o2.x - 60, o2.y - 34, 120, 68), A24, B24, o2, cells2, "flat", -1, inner2, detail2)
	var big := _pawn_image(5, true)
	_img.blend_rect(big, Rect2i(0, 0, 24, 30), Vector2i(o2.x - 12, o2.y - 15))


# ══════════════════════════════════════════════════════════════════════════════
# Emblemas (órbitas de células → simetria declarada)
# ══════════════════════════════════════════════════════════════════════════════

func _emblems() -> Array:
	return [
		[Vector2i.ZERO],                                                     # Ponto    (ordem 6)
		_flower(1),                                                          # Disco    (ordem 6)
		_ring(1),                                                            # Anel     (ordem 6)
		[Vector2i.ZERO, Vector2i(1, 0), Vector2i(-1, 1), Vector2i(0, -1)],    # Tridente (ordem 3)
		[Vector2i.ZERO, Vector2i(1, 0), Vector2i(-1, 0)],                     # Eixo     (ordem 2)
		[Vector2i.ZERO, Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)],
	]


func _emblem_orders() -> Array:
	return [6, 6, 6, 3, 2, 2]


# ══════════════════════════════════════════════════════════════════════════════
# Checagens
# ══════════════════════════════════════════════════════════════════════════════

func _run_checks() -> void:
	print("=== SPIKE HEX — CHECAGENS ===")

	var cells6 := _flower(6)
	var rt_bad := 0
	for c in cells6:
		if _px_to_hex(_hex_to_px(c, A16, B16), A16, B16) != c:
			rt_bad += 1
	_check(rt_bad == 0, "round-trip pixel<->hex (raio 6, %d células): %d divergências" % [cells6.size(), rt_bad])

	var diffs := _tile_d2_diff(A16, B16)
	_check(diffs.x == 0 and diffs.y == 0,
		"simetria D2 do tile: espelho X %d, espelho Y %d divergências (área %d px²)" % [diffs.x, diffs.y, 16 * 14])

	var ex := absf(16.0 - sqrt(64.0 + 196.0)) / 16.0
	_check(ex < 0.01, "excentricidade da rede: %.4f%% (|A|=16,00 · |B|=16,12)" % (ex * 100.0))

	# Emblemas: ordem de simetria declarada
	var glyphs := _emblems()
	var orders := _emblem_orders()
	var bad := 0
	var detail := ""
	for i in glyphs.size():
		var steps := 6 / int(orders[i])
		var rotated: Array[Vector2i] = []
		for c in glyphs[i]:
			var cur: Vector2i = c
			for s in steps:
				cur = _rot60(cur)
			rotated.append(cur)
		var ok := _same_set(glyphs[i], rotated)
		if not ok:
			bad += 1
			detail += " %d" % i
	_check(bad == 0, "emblemas: %d/%d com a ordem declarada (6,6,6,3,2,2)%s" % [glyphs.size() - bad, glyphs.size(), detail])

	# Peões: D2 exata pixel a pixel (16x20 e 24x30)
	var mirror_bad := 0
	var min_pair := 9999
	for i in 6:
		for big in [false, true]:
			var p := _pawn_image(i, big)
			if _mirror_diff(p) != Vector2i.ZERO:
				mirror_bad += 1
	for i in 6:
		for j in range(i + 1, 6):
			min_pair = mini(min_pair, _image_diff(_pawn_image(i, false), _pawn_image(j, false)))
	_check(mirror_bad == 0, "peões: D2 exata em %d/12 sprites (6 símbolos x 16x20 e 24x30)" % (12 - mirror_bad))
	_check(min_pair >= 12, "silhuetas distintas (C3): menor diferença entre dois peões = %d px" % min_pair)

	# Tiling: amostras por célula
	var counts := {}
	for py in range(-60, 60):
		for px in range(-60, 60):
			var c := _px_to_hex(Vector2(px + 0.5, py + 0.5), A16, B16)
			if _hdist(c, Vector2i.ZERO) <= 3:
				counts[c] = int(counts.get(c, 0)) + 1
	var mn := 99999
	var mx := -1
	for c in counts.keys():
		mn = mini(mn, counts[c])
		mx = maxi(mx, counts[c])
	_check(mn == 224 and mx == 224,
		"tiling: %d células, %d amostras cada (ideal 224 = det) — sem furos nem sobreposição" % [counts.size(), mn])

	# Contraste das cores de jogador (WCAG 3:1 para elementos gráficos)
	var raw_fail := 0
	for i in 6:
		var raw := _contrast(PLAYERS[i], C_BG)
		var lifted := _contrast(_lift(PLAYERS[i]), C_BG)
		var tag := "ok"
		if raw < 3.0:
			raw_fail += 1
			tag = "PRECISA erguer valor"
		print("[i] contraste jogador %d: cru %.2f:1 → erguido %.2f:1 (%s)" % [i, raw, lifted, tag])
		if lifted < 3.0:
			_failures += 1
	_check(raw_fail == 1, "contraste: %d/6 cores cruas abaixo de 3:1 (o marrom) — preenchimento erguido resolve" % raw_fail)

	var rd := RenderingServer.get_rendering_device()
	print("[i] headless: display=%s, adapter='%s', RenderingDevice=%s" % [
		DisplayServer.get_name(), RenderingServer.get_video_adapter_name(),
		"nulo (sem GPU)" if rd == null else "presente"])


func _check(ok: bool, label: String) -> void:
	if ok:
		print("[OK]    " + label)
	else:
		print("[FALHA] " + label)
		_failures += 1


## Recorte ampliado por fator INTEIRO (nearest) para inspeção humana.
func _save_zoom(name: String, region: Rect2i, factor: int) -> void:
	var crop := _img.get_region(region)
	crop.resize(region.size.x * factor, region.size.y * factor, Image.INTERPOLATE_NEAREST)
	var path := ProjectSettings.globalize_path(OUT_DIR + "/" + name)
	crop.save_png(path)
	print("[i] zoom %dx: %s" % [factor, path])


func _tile_d2_diff(a: Vector2i, b: Vector2i) -> Vector2i:
	var diff_x := 0
	var diff_y := 0
	for j in range(-14, 14):
		for i in range(-12, 12):
			var here := _px_to_hex(Vector2(i + 0.5, j + 0.5), a, b) == Vector2i.ZERO
			var mir_x := _px_to_hex(Vector2(-i - 0.5, j + 0.5), a, b) == Vector2i.ZERO
			var mir_y := _px_to_hex(Vector2(i + 0.5, -j - 0.5), a, b) == Vector2i.ZERO
			if here != mir_x:
				diff_x += 1
			if here != mir_y:
				diff_y += 1
	return Vector2i(diff_x, diff_y)


func _same_set(a: Array, b: Array) -> bool:
	if a.size() != b.size():
		return false
	for c in a:
		if not b.has(c):
			return false
	return true


func _mirror_diff(img: Image) -> Vector2i:
	var w := img.get_width()
	var h := img.get_height()
	var dx := 0
	var dy := 0
	for y in h:
		for x in w:
			if img.get_pixel(x, y) != img.get_pixel(w - 1 - x, y):
				dx += 1
			if img.get_pixel(x, y) != img.get_pixel(x, h - 1 - y):
				dy += 1
	return Vector2i(dx, dy)


func _image_diff(a: Image, b: Image) -> int:
	var d := 0
	for y in a.get_height():
		for x in a.get_width():
			if a.get_pixel(x, y) != b.get_pixel(x, y):
				d += 1
	return d


func _linear(c: float) -> float:
	if c <= 0.04045:
		return c / 12.92
	return pow((c + 0.055) / 1.055, 2.4)


func _luminance(c: Color) -> float:
	return 0.2126 * _linear(c.r) + 0.7152 * _linear(c.g) + 0.0722 * _linear(c.b)


func _contrast(a: Color, b: Color) -> float:
	var la := _luminance(a)
	var lb := _luminance(b)
	var hi := maxf(la, lb)
	var lo := minf(la, lb)
	return (hi + 0.05) / (lo + 0.05)
