extends SceneTree

## gen_wuxing_sheet.gd - prévias e checagens de arte do 「五行 · Wǔxíng Hexpunch」.
##
## Uso:
##   godot --headless --path . --script res://tools/art/gen_wuxing_sheet.gd
##
## Saída (assets/art/preview/):
##   wuxing_folha.png        peões de elemento, emblemas, anéis de dominação,
##                           contornos tingidos, hellballs elementais, arena co-op
##   wuxing_arena3x.png      quadro montado do co-op, ampliado 3×
##   wuxing_peoes4x.png      os 5 peões (16×20 e 24×30) com o anel, 4×
##   wuxing_round_coop.gif   um round co-op de 4 bots contra as ondas (HexSim real)
## E as checagens: simetria declarada dos emblemas, anel com 2 setores acesos,
## contraste ≥ 3:1 das 5 cores erguidas, tiling 224.

const SHEET := preload("res://tools/art/contact_sheet.gd")
const GIF := preload("res://tools/art/gif_writer.gd")
const Grid := preload("res://scripts/hex/hex_grid.gd")
const Sim := preload("res://scripts/hex/hex_sim.gd")
const Ball := preload("res://scripts/hex/hex_ball.gd")
const Art := preload("res://scripts/hex/hex_art.gd")
const Wx := preload("res://scripts/hex/hex_wuxing.gd")
const Wave := preload("res://scripts/hex/hex_wave.gd")
const Player := preload("res://scripts/hex/hex_player.gd")

const OUT_DIR := "res://assets/art/preview"
const GIF_SECONDS := 26.0        ## cobre a 1ª e a 2ª onda
const GIF_EVERY := 18            ## ~3 fps (o GifWriter é LZW literal: cada quadro pesa ~65 KB)

var _fails := 0


func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	_checks()
	_sheet()
	_zooms()
	_gif()
	print("=== WUXING SHEET: %s ===" % ("OK" if _fails == 0 else "%d FALHA(S)" % _fails))
	quit(0 if _fails == 0 else 1)


func _check(ok: bool, label: String) -> void:
	print(("[OK]    " if ok else "[FALHA] ") + label)
	if not ok:
		_fails += 1


func _checks() -> void:
	var bad := 0
	for e in Wx.COUNT:
		var rot := {}
		for c in Wx.emblem(e):
			var r: Vector2i = c
			for k in 6 / Wx.emblem_order(e):
				r = Grid.rot60(r)
			rot[r] = true
		for c in Wx.emblem(e):
			if not rot.has(c):
				bad += 1
	_check(bad == 0, "emblemas: simetria declarada %s" % str(range(5).map(func(e): return "%s%d" % [Wx.HANZI[e], Wx.emblem_order(e)])))
	var ring_ok := true
	for e in Wx.COUNT:
		var st := Wx.dom_ring(e)
		ring_ok = ring_ok and st.count(1) == 1 and st.count(2) == 1
	_check(ring_ok, "anel de dominação: exatamente 2 setores acesos por elemento")
	for e in Wx.COUNT:
		var raw := Art.contrast(Wx.COLORS[e], Art.C_BG)
		var lifted := Art.contrast(Art.lift(Wx.COLORS[e]), Art.C_BG)
		print("[i] %s %s: cru %.2f:1 → erguido %.2f:1" % [Wx.HANZI[e], Wx.NAMES[e], raw, lifted])
		_check(lifted >= 3.0, "contraste de %s erguido ≥ 3:1" % Wx.NAMES[e])
	var area := 0
	for v in Art.cell_categories():
		if v > 0:
			area += 1
	_check(area == 224, "tiling: célula = %d px (224)" % area)


func _sheet() -> void:
	var strips: Array = []
	var small: Array = []
	var big: Array = []
	for e in Wx.COUNT:
		small.append({"img": _pawn_with_ring(e, false), "label": Wx.NAMES[e]})
		big.append({"img": Art.element_pawn_image(e, true), "label": Wx.NAMES[e]})
	strips.append(SHEET.Strip.new("PEOES DE ELEMENTO 16x20 + ANEL DE DOMINACAO", small, 5))
	strips.append(SHEET.Strip.new("PEOES 24x30 (HUD / LOBBY)", big, 5))

	var emb: Array = []
	for e in Wx.COUNT:
		var img := _canvas(Vector2i(56, 52))
		for c in Wx.emblem(e):
			var st := Art.board_cell_style(Vector2i.ZERO, Sim.Cell.FLOOR, false)
			st.fill = Art.lift(Wx.COLORS[e], 0.20)
			Art.paint_cell(img, Vector2i(28, 26) + Grid.to_pixel(c), st)
		emb.append({"img": img, "label": "ord %d" % Wx.emblem_order(e)})
	strips.append(SHEET.Strip.new("EMBLEMAS (ORBITAS DE CELULAS)", emb, 3))

	var tints: Array = []
	for e in Wx.COUNT:
		var img := _canvas(Vector2i(22, 24))
		Art.paint_cell(img, Vector2i(11, 12), Art.board_cell_style(Vector2i(1, 0), Sim.Cell.FLOOR, false, e))
		tints.append({"img": img, "label": Wx.NAMES[e]})
	strips.append(SHEET.Strip.new("CONTORNO TINGIDO PELO ELEMENTO DA CELULA", tints, 6))

	var balls: Array = []
	for e in Wx.COUNT:
		var size := Vector2i(16 * 3 + 8, 14 * 3 + 10)
		var img := _canvas(size)
		for c in Grid.flower(1):
			Art.paint_cell(img, size / 2 + Grid.to_pixel(c),
				Art.ball_cell_style(Grid.dist(c, Vector2i.ZERO), 2, false, false, e))
		balls.append({"img": img, "label": Wx.NAMES[e]})
	var ke := _canvas(Vector2i(56, 52))
	for c in Grid.flower(1):
		Art.paint_cell(ke, Vector2i(28, 26) + Grid.to_pixel(c),
			Art.ball_cell_style(Grid.dist(c, Vector2i.ZERO), 2, true, false, 2, true))
	balls.append({"img": ke, "label": "克"})
	strips.append(SHEET.Strip.new("HELLBALL ELEMENTAL T2 E REFLETIDA POR KE", balls, 3))
	strips.append(SHEET.Strip.new("ARENA CO-OP (QUADRO MONTADO)", [{"img": _staged(), "label": ""}], 2))
	_save(SHEET.compose(strips, 1300, "WUXING HEXPUNCH - CINCO ELEMENTOS"), "wuxing_folha.png")


func _zooms() -> void:
	var arena := _staged()
	arena.resize(arena.get_width() * 3, arena.get_height() * 3, Image.INTERPOLATE_NEAREST)
	_save(arena, "wuxing_arena3x.png")
	var row := _canvas(Vector2i(5 * 34 + 6, 34 + 34))
	for e in Wx.COUNT:
		row.blend_rect(_pawn_with_ring(e, false), Rect2i(0, 0, 32, 34), Vector2i(4 + e * 34, 0))
		var bp := Art.element_pawn_image(e, true)
		row.blend_rect(bp, Rect2i(0, 0, bp.get_width(), bp.get_height()), Vector2i(8 + e * 34, 34))
	row.resize(row.get_width() * 4, row.get_height() * 4, Image.INTERPOLATE_NEAREST)
	_save(row, "wuxing_peoes4x.png")


## Peão 16×20 com o anel de dominação em volta (caixa 32×34).
func _pawn_with_ring(e: int, big: bool) -> Image:
	var img := _canvas(Vector2i(32, 34))
	var p := Art.element_pawn_image(e, big)
	img.blend_rect(p, Rect2i(0, 0, p.get_width(), p.get_height()), Vector2i(16 - p.get_width() / 2, 17 - p.get_height() / 2))
	Art.paint_dom_ring(img, Vector2i(16, 17), e)
	return img


func _staged() -> Image:
	var s := Sim.new()
	s.set_wuxing()
	for i in 4:
		var p := s.add_pawn(i + 1, true, i, i)
		p.element = i
	s.start_round()
	var spots := [Vector2i(0, 0), Vector2i(-1, 0), Vector2i(2, 1), Vector2i(-1, 3)]
	for i in 4:
		s.pawns[i + 1].hex = spots[i]
		s.pawns[i + 1].invuln_until = -1.0
	s.cells[Vector2i(3, -3)] = Sim.Cell.CRACKED
	s.cells[Vector2i(-4, 4)] = Sim.Cell.HOLE
	var b := Ball.new()
	b.id = 1
	b.hex = Vector2i(4, -2)
	b.tier = 2
	b.element = 1
	b.wave = true
	b.state = Ball.State.TRAVEL
	b.fuse_end = 99.0
	s.balls[1] = b
	var b2 := Ball.new()
	b2.id = 2
	b2.hex = Vector2i(-3, -1)
	b2.tier = 1
	b2.element = 2
	b2.reflected = true
	b2.dominated = true
	b2.state = Ball.State.TRAVEL
	b2.fuse_end = 99.0
	s.balls[2] = b2
	return Art.render_frame(s, Art.background_image())


func _gif() -> void:
	var s := Sim.new()
	s.set_wuxing()
	for i in 4:
		var p := s.add_pawn(i + 1, true, i, i)
		p.element = i
	s.start_round()
	var brains := {}
	for pid in s.pawns:
		brains[pid] = Player.BotBrain.new(pid)
	var bg := Art.background_image()
	var frames: Array = []
	var counts := {}
	for i in roundi(GIF_SECONDS / Sim.DT):
		for pid in brains:
			brains[pid].think(s)
		s.step()
		for e in s.take_events():
			counts[e.t] = counts.get(e.t, 0) + 1
		if i % GIF_EVERY == 0:
			frames.append(Art.render_frame(s, bg))
		if s.round_over:
			break
	print("[i] round co-op: %d quadros, eventos %s, vidas do time %d" % [frames.size(), counts, s.team_lives])
	_check(counts.get("wave", 0) >= 2, "o GIF mostra ondas de verdade (%d)" % counts.get("wave", 0))
	var data := GIF.encode(frames, 30, 0)
	var path := ProjectSettings.globalize_path(OUT_DIR + "/wuxing_round_coop.gif")
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_buffer(data)
	f.close()
	_check(data.size() > 1000, "GIF: %s (%d bytes, %d quadros)" % [path, data.size(), frames.size()])


func _canvas(size: Vector2i) -> Image:
	var img := Image.create_empty(size.x, size.y, false, Image.FORMAT_RGBA8)
	img.fill(Art.C_BG)
	return img


func _save(img: Image, file: String) -> void:
	var err := img.save_png(ProjectSettings.globalize_path(OUT_DIR + "/" + file))
	_check(err == OK, "%s (%dx%d)" % [file, img.get_width(), img.get_height()])
