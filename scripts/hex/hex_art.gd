extends RefCounted
class_name HexArt

## HexArt - toda a arte do 「六 · Hexpunch」, gerada por código (direção
## 「Diagrama Hexagonal」, decidida em docs/prompt_minigame_hexpunch.md Parte 0).
##
## Gramática (detalhes em docs/arte_hexpunch.md):
##   - A geometria vem do HexGrid: célula = pixels cujo vizinho mais próximo é o
##     centro (Voronoi). Arte e regra usam a MESMA matemática.
##   - Contorno escuro de 1px (#0A0706, não preto puro) em tudo.
##   - Tabuleiro escuro e quase monocromático; atores claros (hierarquia).
##   - Peão = SÍMBOLO + cor de jogador ERGUIDA em valor (`_lift`): o marrom cru
##     do jogador 2 tem 2,10:1 contra o fundo e reprova 3:1. Nunca só cor (C3).
##   - Cor só com o significado do repo (AGENTS.md §9); o reflexo usa ciano
##     (extensão registrada em docs/gamefeel/05_color_palette.md).
##
## Duas saídas da mesma gramática:
##   1. máscaras brancas por célula (Texture2D) que o HexLevel tinge com
##      `modulate` no `_draw` (o jogo);
##   2. `render_frame()` na CPU (Image) para a folha de contato e o GIF de bots.

## Aliases por preload (robusto em headless, sem cache global de class_name).
const Grid := preload("res://scripts/hex/hex_grid.gd")
const Sim := preload("res://scripts/hex/hex_sim.gd")
const Ball := preload("res://scripts/hex/hex_ball.gd")
const Wx := preload("res://scripts/hex/hex_wuxing.gd")

# ── Paleta (AGENTS.md §9 + tema Hellball) ───────────────────────────────────
const C_BG := Color8(0x14, 0x0A, 0x08)
const C_OUTLINE := Color8(0x0A, 0x07, 0x06)
const C_GRID := Color8(0x6B, 0x5A, 0x48)
const C_DANGER := Color8(0xE6, 0x3A, 0x2E)   ## dano / perigo / rachado / abismo
const C_INFO := Color8(0x4D, 0xC9, 0xFF)     ## teleporte / info / REFLEXO
const C_CHARGE := Color8(0xFF, 0x8C, 0x1A)   ## carga / poder (hellball)
const C_DEFENSE := Color8(0x3F, 0xA9, 0xF5)
const C_SUCCESS := Color8(0x4C, 0xD9, 0x64)
const C_WARN := Color8(0xFF, 0xD2, 0x3F)     ## aviso (vai explodir, tier final)
const C_NEUTRAL := Color8(0xB8, 0xB8, 0xB8)
const C_HOT := Color8(0xFF, 0xB0, 0x3A)      ## destaque quente
const C_EMBER := Color8(0xF5, 0x61, 0x00)    ## lava (beira do abismo)

## Rampa do tabuleiro, do centro (anel 0) para a borda (anel 5).
const BOARD_RAMP: Array[Color] = [
	Color8(0x2E, 0x27, 0x22), Color8(0x2A, 0x23, 0x1F), Color8(0x27, 0x20, 0x1D),
	Color8(0x24, 0x1E, 0x1B), Color8(0x21, 0x1B, 0x18), Color8(0x1F, 0x1A, 0x17),
]

## Cores de jogador (AGENTS.md §9) — nenhuma é cor de função pura.
const PLAYERS: Array[Color] = [
	Color(0.72, 0.56, 0.28),  # areia
	Color(0.40, 0.24, 0.12),  # marrom  ← cru reprova 3:1; o _lift resolve
	Color(0.75, 0.30, 0.15),  # terracota
	Color(0.60, 0.60, 0.60),  # cinza
	Color(0.90, 0.55, 0.08),  # laranja
	Color(0.50, 0.25, 0.78),  # roxo
]

## Os 6 símbolos (a silhueta é a identidade — C3). Massa de tinta parecida.
const SYMBOLS := ["Disco", "Anel", "Fenda-V", "Fenda-H", "Cruz", "Losango"]

const LIFT := 0.34

## Caixa da máscara de uma célula (16 px de largura, ~18,7 de altura).
const CELL_BOX := Rect2i(-9, -11, 18, 22)

static var _masks := {}
static var _pawn_cache := {}


## Preenchimento erguido em valor: contraste >= 3:1 sem trocar a matiz.
static func lift(c: Color, amount: float = LIFT) -> Color:
	return c.lerp(Color.WHITE, amount)


static func player_color(index: int) -> Color:
	return PLAYERS[posmod(index, PLAYERS.size())]


# ═══════════════════════════════════════════════════════════════════════════════
# MÁSCARAS DE CÉLULA (pixel → categoria), a partir do HexGrid
# ═══════════════════════════════════════════════════════════════════════════════

## Categoria de cada pixel da caixa: 0 fora · 1 contorno · 2 anel interno ·
## 3 miolo · 4 núcleo (dist < 0,30). Calculado UMA vez.
static func cell_categories() -> PackedByteArray:
	if _masks.has("cat"):
		return _masks["cat"]
	var w := CELL_BOX.size.x
	var h := CELL_BOX.size.y
	var member := PackedByteArray()
	member.resize(w * h)
	for y in h:
		for x in w:
			var rel := Vector2(CELL_BOX.position.x + x + 0.5, CELL_BOX.position.y + y + 0.5)
			member[y * w + x] = 1 if Grid.from_pixel(rel) == Vector2i.ZERO else 0
	var edge := PackedByteArray()
	edge.resize(w * h)
	for y in h:
		for x in w:
			if member[y * w + x] == 0:
				continue
			for oy in range(-1, 2):
				for ox in range(-1, 2):
					var nx := x + ox
					var ny := y + oy
					if nx < 0 or ny < 0 or nx >= w or ny >= h or member[ny * w + nx] == 0:
						edge[y * w + x] = 1
	var cat := PackedByteArray()
	cat.resize(w * h)
	for y in h:
		for x in w:
			var i := y * w + x
			if member[i] == 0:
				continue
			if edge[i] == 1:
				cat[i] = 1
				continue
			var touches := false
			for oy in range(-1, 2):
				for ox in range(-1, 2):
					var nx := x + ox
					var ny := y + oy
					if nx >= 0 and ny >= 0 and nx < w and ny < h and edge[ny * w + nx] == 1:
						touches = true
			var rel := Vector2(CELL_BOX.position.x + x + 0.5, CELL_BOX.position.y + y + 0.5)
			var ax := Grid.to_axial(rel)
			var d := maxf(maxf(absf(ax.x), absf(ax.y)), absf(ax.x + ax.y))
			if touches:
				cat[i] = 2
			elif d < 0.30:
				cat[i] = 4
			else:
				cat[i] = 3
	_masks["cat"] = cat
	return cat


## Máscara branca de uma categoria (para tingir com modulate no _draw).
## kind: "edge" | "fill" (anel+miolo+núcleo) | "inner" | "core" | "hatch"
static func cell_mask(kind: String) -> ImageTexture:
	var key := "tex_" + kind
	if _masks.has(key):
		return _masks[key]
	var cat := cell_categories()
	var w := CELL_BOX.size.x
	var h := CELL_BOX.size.y
	var img := Image.create_empty(w, h, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	for y in h:
		for x in w:
			var c := cat[y * w + x]
			var on := false
			match kind:
				"edge": on = c == 1
				"fill": on = c >= 2
				"inner": on = c == 2
				"core": on = c == 4
				"hatch": on = c >= 2 and (x + y) % 4 == 0
			if on:
				img.set_pixel(x, y, Color.WHITE)
	var tex := ImageTexture.create_from_image(img)
	_masks[key] = tex
	return tex


# ═══════════════════════════════════════════════════════════════════════════════
# ESTILO DE CÉLULA (uma regra só, usada pelo jogo e pela CPU)
# ═══════════════════════════════════════════════════════════════════════════════

## Cores de uma célula do tabuleiro. Chaves: fill, edge, inner, hatch, core
## (Color com a=0 = não desenhar aquela camada).
## `hint` (wǔxíng): elemento da célula — tinge SÓ o contorno (o preenchimento
## continua a rampa escura: o diagrama não compete com os atores).
static func board_cell_style(c: Vector2i, state: int, threatened: bool, hint: int = -1) -> Dictionary:
	var none := Color(0, 0, 0, 0)
	var ring := Grid.dist(c, Vector2i.ZERO)
	var base: Color = BOARD_RAMP[clampi(ring, 0, BOARD_RAMP.size() - 1)]
	var st := {"fill": base, "edge": C_OUTLINE, "inner": none, "hatch": none, "core": none}
	if hint >= 0:
		st.edge = Wx.COLORS[hint].darkened(0.55)
	if ring == Sim.RADIUS:
		st.inner = C_EMBER.lerp(C_GRID, 0.45)   # borda = beira do abismo
	match state:
		Sim.Cell.CRACKED:
			st.fill = base.lerp(C_DANGER, 0.40)
			st.inner = C_DANGER
		Sim.Cell.HOLE:
			# Buraco: célula ausente com contorno vermelho + hachura (nunca só cor)
			st.fill = none
			st.edge = C_DANGER.darkened(0.25)
			st.hatch = C_DANGER.darkened(0.45)
			st.inner = none
	if threatened and state != Sim.Cell.HOLE:
		st.inner = C_WARN
	return st


## Cores de uma célula coberta pela hellball (anel `ring` da bola de tier `t`).
## `element` (wǔxíng): a carga herda a cor do elemento do conjurador / da onda;
## núcleo branco-quente e hexágonos aninhados não mudam. `dominated`: rebatida
## por 克 → contorno vermelho-escuro (a TRILHA de dominação, além do ciano).
static func ball_cell_style(ring: int, t: int, reflected: bool, warn_on: bool,
		element: int = -1, dominated: bool = false) -> Dictionary:
	var none := Color(0, 0, 0, 0)
	var base := C_CHARGE if element < 0 else Wx.COLORS[element]
	if t >= 4:
		base = C_CHARGE.lerp(C_WARN, 0.35)    # supercarga
	var st := {"fill": base.darkened(0.50 - 0.12 * mini(ring, 3)), "edge": C_OUTLINE,
		"inner": none, "hatch": none, "core": none}
	if ring == 0:
		st.fill = base.darkened(0.05)
		st.core = C_HOT.lerp(Color.WHITE, 0.45)   # núcleo branco-quente
	elif ring >= 2:
		st.core = C_HOT.darkened(0.15)            # hexágonos aninhados
	if t >= 3 or warn_on:
		st.inner = C_WARN
	if reflected:
		st.inner = C_INFO
	if dominated:
		st.edge = Wx.C_KE
	return st


# ═══════════════════════════════════════════════════════════════════════════════
# PEÃO (16x20 / 24x30), D2 EXATA por construção
# ═══════════════════════════════════════════════════════════════════════════════

## Imagem do peão: símbolo `sym` (0..5) na cor de jogador `color_index`.
static func pawn_image(sym: int, color_index: int, big: bool = false) -> Image:
	var key := "%d|%d|%s" % [sym, color_index, big]
	if _pawn_cache.has(key):
		return _pawn_cache[key]
	var a := Grid.A24 if big else Grid.A
	var b := Grid.B24 if big else Grid.B
	var w := 24 if big else 16
	var h := 30 if big else 20
	var img := Image.create_empty(w, h, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var fill := lift(player_color(color_index))
	var rim := fill.darkened(0.28)
	var dark := fill.darkened(0.55)
	var core := Color.WHITE.lerp(fill, 0.30)
	# Autorado em coordenadas simétricas: rel e −rel são tratados igualmente,
	# então o sprite é D2 (espelho X e Y) exato.
	for y in h:
		for x in w:
			var rel := Vector2(x + 0.5 - w / 2.0, y + 0.5 - h / 2.0)
			if Grid.from_pixel(rel, a, b) != Vector2i.ZERO:
				continue
			var ax := Grid.to_axial(rel, a, b)
			var dist := maxf(maxf(absf(ax.x), absf(ax.y)), absf(ax.x + ax.y))
			# Eixos de corte invariantes sob os dois espelhos: vertical |2q+r|, horizontal |r|
			var slit_v := absf(2.0 * ax.x + ax.y) < 0.11
			var slit_h := absf(ax.y) < 0.055
			var col := rim if dist > 0.40 else fill   # bisel radial
			match sym:
				0:  # Disco
					col = core if dist < 0.14 else col
				1:  # Anel
					if dist < 0.13:
						col = core
					elif dist < 0.26:
						col = dark
				2:  # Fenda-V
					if slit_v:
						col = dark
					elif dist < 0.14:
						col = core
				3:  # Fenda-H
					if slit_h:
						col = dark
					elif dist < 0.14:
						col = core
				4:  # Cruz
					if slit_v or slit_h:
						col = dark
					elif dist < 0.14:
						col = core
				_:  # Losango (losango vazado em pixels, simétrico nos dois eixos)
					var s := absf(rel.x) / (w * 0.30) + absf(rel.y) / (h * 0.30)
					if s < 1.0 and s >= 0.62:
						col = dark
					elif s < 0.30:
						col = core
			img.set_pixel(x, y, col)
	var out := outlined(img)
	_pawn_cache[key] = out
	return out


## Peão do wǔxíng: corpo hexagonal na cor ERGUIDA do elemento + EMBLEMA do
## elemento (órbita de células numa mini-rede) em tom escuro. Identidade =
## elemento + forma do emblema + cor (C3).
static func element_pawn_image(e: int, big: bool = false) -> Image:
	var key := "wx|%d|%s" % [e, big]
	if _pawn_cache.has(key):
		return _pawn_cache[key]
	var a := Grid.A24 if big else Grid.A
	var b := Grid.B24 if big else Grid.B
	var w := 24 if big else 16
	var h := 30 if big else 20
	var img := Image.create_empty(w, h, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var fill := lift(Wx.COLORS[e])
	var rim := fill.darkened(0.28)
	var dark := fill.darkened(0.62)
	for y in h:
		for x in w:
			var rel := Vector2(x + 0.5 - w / 2.0, y + 0.5 - h / 2.0)
			if Grid.from_pixel(rel, a, b) != Vector2i.ZERO:
				continue
			var ax := Grid.to_axial(rel, a, b)
			var dist := maxf(maxf(absf(ax.x), absf(ax.y)), absf(ax.x + ax.y))
			img.set_pixel(x, y, rim if dist > 0.40 else fill)
	# Emblema: cada célula vira um ponto numa mini-rede (A=(4,0), B=(2,3))
	var ma := Vector2i(6, 0) if big else Vector2i(4, 0)
	var mb := Vector2i(3, 5) if big else Vector2i(2, 3)
	var dot := 2 if big else 1
	var center := Vector2(w / 2.0, h / 2.0)
	for c in Wx.emblem(e):
		var pc := center + Vector2(Grid.to_pixel(c, ma, mb))
		for oy in range(-dot, dot):
			for ox in range(-dot, dot):
				var px := int(floor(pc.x)) + ox
				var py := int(floor(pc.y)) + oy
				if px >= 0 and py >= 0 and px < w and py < h and img.get_pixel(px, py).a > 0.0:
					img.set_pixel(px, py, dark)
	var out := outlined(img)
	_pawn_cache[key] = out
	return out


## Pips do ANEL DE DOMINAÇÃO: 5 setores em pentágono ao redor do peão (fora do
## hexágono dele). Cada item: {pos: Vector2i, state: 0/1/2, color: Color}.
## state 1 = elemento que eu domino (preenchido, cor do MEU elemento, contorno
## cheio); 2 = elemento que me domina (só contorno TRACEJADO); 0 = apagado.
static func dom_ring_pips(e: int) -> Array:
	var states := Wx.dom_ring(e)
	var out: Array = []
	for k in Wx.COUNT:
		var ang := -PI / 2.0 + TAU * k / Wx.COUNT
		var pos := Vector2i(roundi(cos(ang) * 12.0), roundi(sin(ang) * 12.0))
		out.append({"pos": pos, "state": states[k], "color": Wx.COLORS[e]})
	return out


## Pinta os pips do anel de dominação numa Image (CPU), centrado em `center`.
static func paint_dom_ring(img: Image, center: Vector2i, e: int) -> void:
	for pip in dom_ring_pips(e):
		var c: Vector2i = center + pip.pos
		for y in range(-2, 3):
			for x in range(-2, 3):
				var q := c + Vector2i(x, y)
				if q.x < 0 or q.y < 0 or q.x >= img.get_width() or q.y >= img.get_height():
					continue
				var edge := absi(x) == 2 or absi(y) == 2
				var col := Color(0, 0, 0, 0)
				match pip.state:
					0:
						if edge and (x + y) % 2 == 0:
							col = C_GRID.darkened(0.3)
					1:
						col = C_OUTLINE if edge else pip.color
					2:
						if edge and (x + y) % 2 == 0:    # tracejado
							col = Wx.C_KE
				if col.a > 0.0:
					img.set_pixel(q.x, q.y, col)


## Contorno escuro de 1px (8-vizinhança) em volta dos pixels opacos.
static func outlined(img: Image) -> Image:
	var w := img.get_width()
	var h := img.get_height()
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


static func pawn_texture(sym: int, color_index: int, big: bool = false) -> ImageTexture:
	var key := "tex|%d|%d|%s" % [sym, color_index, big]
	if not _pawn_cache.has(key):
		_pawn_cache[key] = ImageTexture.create_from_image(pawn_image(sym, color_index, big))
	return _pawn_cache[key]


# ═══════════════════════════════════════════════════════════════════════════════
# EMBLEMAS E MANDALA (onde o fractal vive)
# ═══════════════════════════════════════════════════════════════════════════════

## Emblemas = órbitas de células (rot60) com simetria declarada.
static func emblems() -> Array:
	return [
		Grid.flower(1),                                                    # Disco    (6)
		Grid.ring(1),                                                      # Anel     (6)
		[Vector2i.ZERO, Vector2i(0, 1), Vector2i(0, -1)],                      # Eixo SE  (2)
		[Vector2i.ZERO, Vector2i(1, 0), Vector2i(-1, 0)],                      # Eixo L   (2)
		[Vector2i.ZERO, Vector2i(1, 0), Vector2i(-1, 1), Vector2i(0, -1)],     # Tridente (3)
		[Vector2i.ZERO, Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)],  # (2)
	]


static func emblem_orders() -> Array:
	return [6, 6, 2, 2, 3, 2]


## Mandala fractal: raio `n`, some com anel ≡ 1 (mod 3) (Sierpinski hexagonal),
## 6 raios acesos. Devolve célula → estilo.
static func mandala(n: int, dim: float) -> Dictionary:
	var out := {}
	for c in Grid.flower(n):
		var ring := Grid.dist(c, Vector2i.ZERO)
		if ring % 3 == 1:
			continue
		var t := float(ring) / float(n)
		var fill := Color8(0x24, 0x1E, 0x1A).lerp(Color8(0x8A, 0x74, 0x5C), t).lerp(C_BG, dim)
		var st := {"fill": fill, "edge": C_OUTLINE, "inner": Color(0, 0, 0, 0),
			"hatch": Color(0, 0, 0, 0), "core": Color(0, 0, 0, 0)}
		if c.x == 0 or c.y == 0 or c.x + c.y == 0:
			st.inner = C_HOT.lerp(C_BG, dim)
		if ring >= n - 2:
			st.core = C_HOT.darkened(0.15).lerp(C_BG, dim)
		out[c] = st
	return out


# ═══════════════════════════════════════════════════════════════════════════════
# RENDERIZADOR NA CPU (folha de contato e GIF — sem GPU)
# ═══════════════════════════════════════════════════════════════════════════════

const VIEW := Vector2i(320, 180)
const ORIGIN := Vector2i(160, 90)

## Pinta uma célula (estilo) numa Image, com centro em `px` (pixels inteiros).
static func paint_cell(img: Image, px: Vector2i, st: Dictionary) -> void:
	var cat := cell_categories()
	var w := CELL_BOX.size.x
	var h := CELL_BOX.size.y
	for y in h:
		for x in w:
			var c := cat[y * w + x]
			if c == 0:
				continue
			var col: Color = Color(0, 0, 0, 0)
			if c == 1:
				col = st.edge
			else:
				col = st.fill
				if c == 2 and st.inner.a > 0.0:
					col = st.inner
				if c == 4 and st.core.a > 0.0:
					col = st.core
				if st.hatch.a > 0.0 and (x + y) % 4 == 0:
					col = st.hatch
			if col.a <= 0.0:
				continue
			var gx := px.x + CELL_BOX.position.x + x
			var gy := px.y + CELL_BOX.position.y + y
			if gx >= 0 and gy >= 0 and gx < img.get_width() and gy < img.get_height():
				if col.a < 1.0:
					img.set_pixel(gx, gy, img.get_pixel(gx, gy).lerp(Color(col, 1.0), col.a))
				else:
					img.set_pixel(gx, gy, col)


## Quadro inteiro do jogo (320x180), a partir do estado do Sim.
static func render_frame(sim: Sim, background: Image = null) -> Image:
	var img: Image
	if background:
		img = background.duplicate() as Image
	else:
		img = Image.create_empty(VIEW.x, VIEW.y, false, Image.FORMAT_RGBA8)
		img.fill(C_BG)
	var threat := sim.threatened_cells()
	var wx: bool = sim.is_wuxing()
	for c in Grid.flower(Sim.RADIUS):
		var st := board_cell_style(c, sim.cells.get(c, Sim.Cell.HOLE), threat.has(c),
			Wx.cell_hint(c) if wx else -1)
		paint_cell(img, ORIGIN + Grid.to_pixel(c), st)
	for bid in sim._sorted_ball_ids():
		var b: Ball = sim.balls[bid]
		if not b.is_alive():
			continue
		var warn := b.time_to_explode(sim.now) <= Ball.WARN_BEFORE and int(sim.now * 10.0) % 2 == 0
		var r := Ball.radius_of(b.tier)
		for c in Grid.flower(r, b.hex):
			var st := ball_cell_style(Grid.dist(c, b.hex), b.tier, b.reflected, warn, b.element, b.dominated)
			if c != b.hex:
				st.fill = Color(st.fill, 0.55)   # anéis externos: tell, não parede
			paint_cell(img, ORIGIN + Grid.to_pixel(c), st)
	for pid in sim._sorted_pids():
		var p: Sim.Pawn = sim.pawns[pid]
		if not p.in_play:
			continue
		var pawn := element_pawn_image(p.element) if wx and p.element >= 0 else pawn_image(p.sym, p.color_index)
		var at := ORIGIN + Grid.to_pixel(p.hex) - Vector2i(pawn.get_width() / 2, pawn.get_height() / 2)
		img.blend_rect(pawn, Rect2i(Vector2i.ZERO, pawn.get_size()), at)
		if wx and p.element >= 0:
			paint_dom_ring(img, ORIGIN + Grid.to_pixel(p.hex), p.element)
		# Marca de direção (2px claros na borda da frente)
		var f := Vector2(Grid.to_pixel(Grid.DIRS[p.facing])).normalized() * 7.0
		var fp := ORIGIN + Grid.to_pixel(p.hex) + Vector2i(roundi(f.x), roundi(f.y))
		for o in [Vector2i.ZERO, Vector2i(1, 0)]:
			var q: Vector2i = fp + o
			if q.x >= 0 and q.y >= 0 and q.x < img.get_width() and q.y < img.get_height():
				img.set_pixel(q.x, q.y, Color.WHITE)
	return img


## Fundo com a mandala fractal BEM apagada (assinatura visual do modo).
## Só os anéis além de RADIUS + 2 aparecem: um fosso de abismo vazio separa a
## ilha da mandala, senão a mandala parece tabuleiro jogável (hierarquia).
static func background_image() -> Image:
	var img := Image.create_empty(VIEW.x, VIEW.y, false, Image.FORMAT_RGBA8)
	img.fill(C_BG)
	var m := mandala(10, 0.88)
	for c in m:
		if Grid.dist(c, Vector2i.ZERO) <= Sim.RADIUS + 2:
			continue
		var st: Dictionary = m[c]
		st.core = Color(0, 0, 0, 0)
		paint_cell(img, ORIGIN + Grid.to_pixel(c), st)
	return img


# ═══════════════════════════════════════════════════════════════════════════════
# CONTRASTE (WCAG) — usado pelos testes
# ═══════════════════════════════════════════════════════════════════════════════

static func contrast(a: Color, b: Color) -> float:
	var la := _luminance(a)
	var lb := _luminance(b)
	return (maxf(la, lb) + 0.05) / (minf(la, lb) + 0.05)


static func _luminance(c: Color) -> float:
	return 0.2126 * _lin(c.r) + 0.7152 * _lin(c.g) + 0.0722 * _lin(c.b)


static func _lin(v: float) -> float:
	return v / 12.92 if v <= 0.04045 else pow((v + 0.055) / 1.055, 2.4)
