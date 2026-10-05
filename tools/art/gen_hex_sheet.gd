extends SceneTree

## gen_hex_sheet.gd - prévias e checagens de arte do 「六 · Hexpunch」 (headless).
##
## Uso:
##   godot --headless --path . --script res://tools/art/gen_hex_sheet.gd
##
## Saída (assets/art/preview/):
##   hex_folha.png       folha de contato (peões, células, hellballs, emblemas, mandala)
##   hex_arena3x.png     um quadro montado da arena, ampliado 3× (vizinho mais próximo)
##   hex_peoes4x.png     os 6 peões 16×20 e 24×30, ampliados 4×
##   hex_round_bots.gif  um round de 4 bots rodando o HexSim de verdade (10 fps)
## E as checagens de arte do spike (simetria, contraste, tiling, emblemas).
## A arte vem TODA de scripts/hex/hex_art.gd — a mesma do jogo.

const SHEET := preload("res://tools/art/contact_sheet.gd")
const GIF := preload("res://tools/art/gif_writer.gd")
const Grid := preload("res://scripts/hex/hex_grid.gd")
const Sim := preload("res://scripts/hex/hex_sim.gd")
const Ball := preload("res://scripts/hex/hex_ball.gd")
const Art := preload("res://scripts/hex/hex_art.gd")
const Player := preload("res://scripts/hex/hex_player.gd")

const OUT_DIR := "res://assets/art/preview"
const GIF_SECONDS := 7.0
const GIF_EVERY := 6            ## ticks por quadro (60 Hz / 6 = 10 fps)

var _fails := 0


func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	_checks()
	_sheet()
	_zooms()
	_gif()
	if _fails == 0:
		print("=== HEX SHEET: OK ===")
		quit(0)
	else:
		print("=== HEX SHEET: %d FALHA(S) ===" % _fails)
		quit(1)


func _check(ok: bool, label: String) -> void:
	print(("[OK]    " if ok else "[FALHA] ") + label)
	if not ok:
		_fails += 1


# ═══════════════════════════════════════════════════════════════════════════════
# CHECAGENS (as do spike, agora sobre a arte do jogo)
# ═══════════════════════════════════════════════════════════════════════════════

func _checks() -> void:
	var asym := 0
	for sym in 6:
		for big in [false, true]:
			var img := Art.pawn_image(sym, sym, big)
			var w := img.get_width()
			var h := img.get_height()
			for y in h:
				for x in w:
					if img.get_pixel(x, y) != img.get_pixel(w - 1 - x, y) or img.get_pixel(x, y) != img.get_pixel(x, h - 1 - y):
						asym += 1
	_check(asym == 0, "peões: D2 exata nos 12 sprites (6 símbolos × 16×20 e 24×30)")

	for i in 6:
		var raw := Art.contrast(Art.PLAYERS[i], Art.C_BG)
		var lifted := Art.contrast(Art.lift(Art.PLAYERS[i]), Art.C_BG)
		print("[i] contraste jogador %d: cru %.2f:1 → erguido %.2f:1" % [i, raw, lifted])
		_check(lifted >= 3.0, "contraste do jogador %d erguido ≥ 3:1" % i)

	var area := 0
	for v in Art.cell_categories():
		if v > 0:
			area += 1
	_check(area == 224, "tiling: célula = %d px (ideal 224 = det da rede)" % area)

	var em := Art.emblems()
	var orders := Art.emblem_orders()
	var bad := 0
	for i in em.size():
		var rot := {}
		for c in em[i]:
			var r: Vector2i = c
			for k in 6 / int(orders[i]):
				r = Grid.rot60(r)
			rot[r] = true
		for c in em[i]:
			if not rot.has(c):
				bad += 1
	_check(bad == 0, "emblemas: ordem de simetria declarada (6,6,2,2,3,2)")


# ═══════════════════════════════════════════════════════════════════════════════
# FOLHA DE CONTATO
# ═══════════════════════════════════════════════════════════════════════════════

func _sheet() -> void:
	var strips: Array = []
	var small: Array = []
	var big: Array = []
	for i in 6:
		small.append({"img": Art.pawn_image(i, i), "label": Art.SYMBOLS[i]})
		big.append({"img": Art.pawn_image(i, i, true), "label": Art.SYMBOLS[i]})
	strips.append(SHEET.Strip.new("PEOES 16x20 (SIMBOLO + COR ERGUIDA)", small, 6))
	strips.append(SHEET.Strip.new("PEOES 24x30 (HUD / LOBBY)", big, 5))

	var states := [
		["piso", Vector2i.ZERO, Sim.Cell.FLOOR, false],
		["borda", Vector2i(5, 0), Sim.Cell.FLOOR, false],
		["rachado", Vector2i(2, 0), Sim.Cell.CRACKED, false],
		["ameaca", Vector2i(1, 0), Sim.Cell.FLOOR, true],
		["buraco", Vector2i(3, 0), Sim.Cell.HOLE, false],
	]
	var cell_items: Array = []
	for s in states:
		var img := _canvas(Vector2i(22, 24))
		Art.paint_cell(img, Vector2i(11, 12), Art.board_cell_style(s[1], s[2], s[3]))
		cell_items.append({"img": img, "label": s[0]})
	strips.append(SHEET.Strip.new("CELULAS (FORMA + COR: NUNCA SO COR)", cell_items, 6))

	var balls: Array = []
	for spec in [[1, false, "T1"], [2, false, "T2"], [3, false, "T3"], [4, false, "SUPER"], [2, true, "REFLEX"]]:
		var r := Ball.radius_of(spec[0])
		var size := Vector2i(16 * (2 * r + 1) + 8, 14 * (2 * r + 1) + 10)
		var img := _canvas(size)
		for c in Grid.flower(r):
			Art.paint_cell(img, size / 2 + Grid.to_pixel(c),
				Art.ball_cell_style(Grid.dist(c, Vector2i.ZERO), spec[0], spec[1], false))
		balls.append({"img": img, "label": spec[2]})
	strips.append(SHEET.Strip.new("HELLBALL POR TIER (RAIO 0/1/2) E REFLETIDA", balls, 3))

	var emb: Array = []
	for i in Art.emblems().size():
		var img := _canvas(Vector2i(56, 52))
		for c in Art.emblems()[i]:
			var st := Art.board_cell_style(Vector2i.ZERO, Sim.Cell.FLOOR, false)
			st.fill = Art.lift(Art.PLAYERS[i], 0.20)
			Art.paint_cell(img, Vector2i(28, 26) + Grid.to_pixel(c), st)
		emb.append({"img": img, "label": "ord %d" % Art.emblem_orders()[i]})
	strips.append(SHEET.Strip.new("EMBLEMAS (ORBITAS DE CELULAS)", emb, 3))

	var mand := _canvas(Vector2i(300, 250))
	var m := Art.mandala(8, 0.0)
	for c in m:
		Art.paint_cell(mand, Vector2i(150, 125) + Grid.to_pixel(c), m[c])
	strips.append(SHEET.Strip.new("MANDALA FRACTAL (SIERPINSKI HEXAGONAL, RAIO 8)", [{"img": mand, "label": ""}], 2))

	strips.append(SHEET.Strip.new("ARENA (QUADRO MONTADO, 320x180)", [{"img": _staged_frame(), "label": ""}], 2))
	var img: Image = SHEET.compose(strips, 1400, "HEXPUNCH - DIAGRAMA HEXAGONAL")
	_save(img, "hex_folha.png")


func _zooms() -> void:
	var arena := _staged_frame()
	arena.resize(arena.get_width() * 3, arena.get_height() * 3, Image.INTERPOLATE_NEAREST)
	_save(arena, "hex_arena3x.png")
	var row := _canvas(Vector2i(6 * 28 + 4, 30 + 36))
	for i in 6:
		row.blend_rect(Art.pawn_image(i, i), Rect2i(0, 0, 16, 20), Vector2i(8 + i * 28, 4))
		row.blend_rect(Art.pawn_image(i, i, true), Rect2i(0, 0, 24, 30), Vector2i(4 + i * 28, 30))
	row.resize(row.get_width() * 4, row.get_height() * 4, Image.INTERPOLATE_NEAREST)
	_save(row, "hex_peoes4x.png")


## Um quadro "posado": 4 peões, T2 e T3, células rachadas, buraco e ameaça.
func _staged_frame() -> Image:
	var s := Sim.new()
	for i in 4:
		s.add_pawn(i + 1, true, i, i)
	s.start_round()
	var spots := [Vector2i(0, 0), Vector2i(-3, 1), Vector2i(3, -1), Vector2i(1, 3)]
	for i in 4:
		s.pawns[i + 1].hex = spots[i]
		s.pawns[i + 1].invuln_until = -1.0
	s.pawns[1].facing = 0
	s.cells[Vector2i(-2, 4)] = Sim.Cell.CRACKED
	s.cells[Vector2i(4, -4)] = Sim.Cell.HOLE
	s.cells[Vector2i(5, -2)] = Sim.Cell.HOLE
	for spec in [[Vector2i(2, -3), 2, false], [Vector2i(-3, -1), 3, false], [Vector2i(3, 1), 1, true]]:
		var b := Ball.new()
		b.id = s.balls.size() + 1
		b.hex = spec[0]
		b.tier = spec[1]
		b.reflected = spec[2]
		b.state = Ball.State.ANCHORED if not spec[2] else Ball.State.TRAVEL
		b.decay_next = s.now + (0.3 if spec[1] == 3 else 9.0)
		b.fuse_end = s.now + 9.0
		s.balls[b.id] = b
	return Art.render_frame(s, Art.background_image())


# ═══════════════════════════════════════════════════════════════════════════════
# GIF: um round de bots no HexSim de verdade
# ═══════════════════════════════════════════════════════════════════════════════

func _gif() -> void:
	var s := Sim.new()
	for i in 4:
		s.add_pawn(i + 1, true, i, i)
	s.start_round()
	var brains := {}
	for pid in s.pawns:
		brains[pid] = Player.BotBrain.new(pid)
	var bg := Art.background_image()
	var frames: Array = []
	var counts := {}
	var ticks := roundi(GIF_SECONDS / Sim.DT)
	for i in ticks:
		for pid in brains:
			brains[pid].think(s)
		s.step()
		for e in s.take_events():
			counts[e.t] = counts.get(e.t, 0) + 1
		if s.round_over:
			# mostra o fim do round e recomeça (o GIF cobre mais de um round)
			if i % GIF_EVERY == 0:
				frames.append(Art.render_frame(s, bg))
			if counts.get("round_end", 0) >= 2:
				break
			s.start_round()
			continue
		if i % GIF_EVERY == 0:
			frames.append(Art.render_frame(s, bg))
	print("[i] round de bots: %d quadros, eventos %s" % [frames.size(), counts])
	_check(counts.get("step", 0) > 0 and counts.get("explosion", 0) > 0 and counts.get("punch", 0) > 0,
		"o GIF mostra passo, soco e explosão de verdade")
	var data := GIF.encode(frames, 10, 0)
	var path := ProjectSettings.globalize_path(OUT_DIR + "/hex_round_bots.gif")
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_buffer(data)
	f.close()
	_check(data.size() > 1000, "GIF: %s (%d bytes, %d quadros)" % [path, data.size(), frames.size()])


# ── Helpers ───────────────────────────────────────────────────────────────────

func _canvas(size: Vector2i) -> Image:
	var img := Image.create_empty(size.x, size.y, false, Image.FORMAT_RGBA8)
	img.fill(Art.C_BG)
	return img


func _save(img: Image, file: String) -> void:
	var path := ProjectSettings.globalize_path(OUT_DIR + "/" + file)
	var err := img.save_png(path)
	_check(err == OK, "%s (%dx%d)" % [file, img.get_width(), img.get_height()])
