extends Node2D
class_name HexLevel

## HexLevel - a arena do 「六 · Hexpunch」: desenho do tabuleiro, das bolas e dos
## efeitos de célula, e a conversão hex ↔ mundo.
##
## Não há colisão por pixel: a regra é por HEXÁGONO (HexSim). Este nó só
## desenha o estado que o HexManager mantém (no host, o sim; no cliente, o
## espelho do snapshot), com as máscaras de célula do HexArt tingidas por
## `modulate` — a mesma gramática da folha de contato e do GIF.
##
## Mundo 320×184, câmera mostrando 320×180 com zoom INTEIRO (padrão do Ninjas),
## centro do tabuleiro em (160, 92).

const Grid := preload("res://scripts/hex/hex_grid.gd")
const Sim := preload("res://scripts/hex/hex_sim.gd")
const Ball := preload("res://scripts/hex/hex_ball.gd")
const Art := preload("res://scripts/hex/hex_art.gd")
const Wx := preload("res://scripts/hex/hex_wuxing.gd")

const WORLD_SIZE := Vector2(320, 184)
const VIEW_SIZE := Vector2(320, 180)
const CENTER := Vector2i(160, 92)

var sim: Sim                     ## estado a desenhar (setado pelo manager)

var _bg: ImageTexture
var _m_edge: Texture2D
var _m_fill: Texture2D
var _m_inner: Texture2D
var _m_core: Texture2D
var _m_hatch: Texture2D
var _cell_fx: Array = []         ## [{cell, color, until}] anéis transitórios
var _line_fx: Array = []         ## [{a, b, color, dashed, until}] linhas 生/克


func _ready() -> void:
	add_to_group("hex_level")
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_bg = ImageTexture.create_from_image(Art.background_image())
	_m_edge = Art.cell_mask("edge")
	_m_fill = Art.cell_mask("fill")
	_m_inner = Art.cell_mask("inner")
	_m_core = Art.cell_mask("core")
	_m_hatch = Art.cell_mask("hatch")
	get_viewport().size_changed.connect(_fit_camera)
	_fit_camera()


func hex_to_world(c: Vector2i) -> Vector2:
	return Vector2(CENTER + Grid.to_pixel(c))


func world_to_hex(p: Vector2) -> Vector2i:
	return Grid.from_pixel(p - Vector2(CENTER))


## Anel transitório numa célula (parry ciano, anel de choque, slash...).
func cell_flash(c: Vector2i, color: Color, seconds: float) -> void:
	_cell_fx.append({"cell": c, "color": color, "until": Time.get_ticks_msec() / 1000.0 + seconds})


## Linha transitória entre duas células: 生 = cheia (verde-menta), 克 = tracejada
## (vermelho-escuro). A forma carrega o significado, não só a cor (C3).
func line_flash(a: Vector2i, b: Vector2i, color: Color, dashed: bool, seconds: float) -> void:
	_line_fx.append({"a": a, "b": b, "color": color, "dashed": dashed,
		"until": Time.get_ticks_msec() / 1000.0 + seconds})


func _process(_delta: float) -> void:
	queue_redraw()


func _draw() -> void:
	draw_texture(_bg, Vector2(0, CENTER.y - Art.ORIGIN.y))
	if sim == null:
		return
	var threat := sim.threatened_cells()
	var wx := sim.is_wuxing()
	for c in Grid.flower(Sim.RADIUS):
		var st := Art.board_cell_style(c, sim.cells.get(c, Sim.Cell.HOLE), threat.has(c),
			Wx.cell_hint(c) if wx else -1)
		_paint(c, st)
	# Bolas: o raio do tier é o "tell" principal (anéis externos translúcidos)
	for bid in sim._sorted_ball_ids():
		var b: Ball = sim.balls[bid]
		if not b.is_alive():
			continue
		var warn := b.time_to_explode(sim.now) <= Ball.WARN_BEFORE and int(sim.now * 10.0) % 2 == 0
		for c in Grid.flower(Ball.radius_of(b.tier), b.hex):
			var st := Art.ball_cell_style(Grid.dist(c, b.hex), b.tier, b.reflected, warn, b.element, b.dominated)
			if c != b.hex:
				st.fill = Color(st.fill, 0.55)
			_paint(c, st)
	# Socos: janela ativa = cunha com anel branco (slash)
	for pid in sim._sorted_pids():
		var p: Sim.Pawn = sim.pawns[pid]
		if p.in_play and p.punch_phase(sim.now) == 2:
			for c in Sim.wedge(p.hex, p.facing):
				if sim.cells.has(c):
					draw_texture(_m_inner, _cell_origin(c), Color(1, 1, 1, 0.85))
	# Ressonância 生 ativa: linha cheia verde-menta entre os pares geradores
	if wx and sim.resonance_active():
		var ids: Array = sim._sorted_pids()
		for i in ids.size():
			for j in range(i + 1, ids.size()):
				var pa: Sim.Pawn = sim.pawns[ids[i]]
				var pb: Sim.Pawn = sim.pawns[ids[j]]
				if pa.in_play and pb.in_play and Grid.dist(pa.hex, pb.hex) == 1 \
						and (Wx.generates(pa.element, pb.element) or Wx.generates(pb.element, pa.element)):
					draw_line(hex_to_world(pa.hex), hex_to_world(pb.hex), Wx.C_SHENG, 1.0)
	# Anéis transitórios
	var t := Time.get_ticks_msec() / 1000.0
	var lines: Array = []
	for lf in _line_fx:
		if t < lf.until:
			if lf.dashed:
				draw_dashed_line(hex_to_world(lf.a), hex_to_world(lf.b), lf.color, 1.0, 3.0)
			else:
				draw_line(hex_to_world(lf.a), hex_to_world(lf.b), lf.color, 1.0)
			lines.append(lf)
	_line_fx = lines
	var alive: Array = []
	for fx in _cell_fx:
		if t < fx.until:
			draw_texture(_m_inner, _cell_origin(fx.cell), fx.color)
			draw_texture(_m_edge, _cell_origin(fx.cell), fx.color)
			alive.append(fx)
	_cell_fx = alive


func _paint(c: Vector2i, st: Dictionary) -> void:
	var at := _cell_origin(c)
	if st.fill.a > 0.0:
		draw_texture(_m_fill, at, st.fill)
	if st.inner.a > 0.0:
		draw_texture(_m_inner, at, st.inner)
	if st.core.a > 0.0:
		draw_texture(_m_core, at, st.core)
	if st.hatch.a > 0.0:
		draw_texture(_m_hatch, at, st.hatch)
	draw_texture(_m_edge, at, st.edge)


func _cell_origin(c: Vector2i) -> Vector2:
	return hex_to_world(c) + Vector2(Art.CELL_BOX.position)


## Zoom inteiro que cabe na janela (pixel perfeito; sobra vira borda preta).
func _fit_camera() -> void:
	var cam := get_node_or_null("Camera2D") as Camera2D
	if cam == null:
		return
	var vp := get_viewport_rect().size
	var z := maxf(1.0, floorf(minf(vp.x / VIEW_SIZE.x, vp.y / VIEW_SIZE.y)))
	cam.zoom = Vector2(z, z)
	cam.position = WORLD_SIZE * 0.5
