extends SceneTree

## gen_ninja_sheet.gd - prévia da arte do minigame Ninjas (homenagem ao TowerFall).
##
## Uso:
##   godot --headless --path . --script res://tools/art/gen_ninja_sheet.gd
##
## Saída:
##   assets/art/preview/ninja_folha.png  (todos os sprites, ampliados)
##   assets/art/preview/ninja_arena.png  (mock de arena 320x180 a 4x, em contexto)

const SHEET := preload("res://tools/art/contact_sheet.gd")
const ART := preload("res://scripts/ninja/ninja_art.gd")

const OUT_DIR := "res://assets/art/preview"

## Cores dos jogadores (AGENTS.md §9): areia, terracota, laranja, roxo.
const PLAYER_COLORS: Array[Color] = [
	Color(0.72, 0.56, 0.28),
	Color(0.75, 0.30, 0.15),
	Color(0.90, 0.55, 0.08),
	Color(0.50, 0.25, 0.78),
]

const ARENA_W := 320
const ARENA_H := 180
const ARENA_ZOOM := 4


func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	_write_sheet()
	_write_arena()
	quit()


# ═══════════════════════════════════════════════════════════════════════════════
# FOLHA DE CONTATO
# ═══════════════════════════════════════════════════════════════════════════════

func _write_sheet() -> void:
	var strips: Array = []
	var poses := ["idle", "run_a", "run_b", "air", "crouch", "attack", "stun"]
	for i in PLAYER_COLORS.size():
		var items: Array = []
		for pose: String in poses:
			items.append({"img": ART.image(pose, PLAYER_COLORS[i]), "label": pose})
		strips.append(SHEET.Strip.new("NINJA %d - POSES" % (i + 1), items, 8))

	# Parede e teto: o MESMO sprite de corrida, girado/espelhado.
	var run := ART.image("run_a", PLAYER_COLORS[0])
	var wall := _on_left_wall(run)
	var ceiling := run.duplicate() as Image
	ceiling.flip_y()
	var ghost := _alpha(ART.image("idle", PLAYER_COLORS[0]), 0.30)
	strips.append(SHEET.Strip.new("PAREDE / TETO / INVISIVEL (SEM DESENHO NOVO)", [
		{"img": wall, "label": "parede"},
		{"img": ceiling, "label": "teto"},
		{"img": ghost, "label": "invis"},
	], 8))

	strips.append(SHEET.Strip.new("ARMAS, KAWARIMI E HUD", [
		{"img": ART.image("kunai"), "label": "kunai"},
		{"img": ART.image("shuriken_a"), "label": "shur1"},
		{"img": ART.image("shuriken_b"), "label": "shur2"},
		{"img": ART.image("log"), "label": "tronco"},
		{"img": ART.image("smoke"), "label": "poof"},
		{"img": ART.image("pip_shuriken"), "label": "pipS"},
		{"img": ART.image("pip_kawarimi"), "label": "pipK"},
		{"img": ART.image("stun_star"), "label": "stun"},
	], 8))

	strips.append(SHEET.Strip.new("TILES 8PX", [
		{"img": ART.image("tile_top"), "label": "topo"},
		{"img": ART.image("tile"), "label": "pedra"},
		{"img": ART.image("tile_bg"), "label": "fundo"},
	], 8))

	var img: Image = SHEET.compose(strips, 1100, "NINJAS - HOMENAGEM AO TOWERFALL")
	_save(img, "ninja_folha.png")


# ═══════════════════════════════════════════════════════════════════════════════
# MOCK DE ARENA (320x180) — a arte em contexto
# ═══════════════════════════════════════════════════════════════════════════════

func _write_arena() -> void:
	var img := Image.create(ARENA_W, ARENA_H, false, Image.FORMAT_RGBA8)
	var bg := ART.image("tile_bg")
	for ty in ARENA_H / 8 + 1:
		for tx in ARENA_W / 8:
			_put(img, bg, Vector2i(tx * 8, ty * 8))

	# Mapa em tiles de 8px (40x23). '#' = pedra. Laterais abertas = warp.
	var tmap: Array[String] = [
		"########################################",
		"########################################",
		"##............########............######",
		"#......................................#",
		"#......................................#",
		"#.....######..................######...#",
		"#......................................#",
		"#......................................#",
		"...............########.................",
		"...............#......#.................",
		"...............#......#.................",
		"#.........................#............#",
		"#..######.................#.....#####..#",
		"#.........................#............#",
		"#......................................#",
		"#.................######...............#",
		"#......................................#",
		"...........................#............",
		"...........................#............",
		"#####.......########.......#......######",
		"#####.......########..............######",
		"########################################",
		"########################################",
	]
	for ty in tmap.size():
		var row: String = tmap[ty]
		for tx in row.length():
			if row[tx] != "#":
				continue
			var above_open := ty == 0 or tmap[ty - 1][tx] != "#"
			_put(img, ART.image("tile_top" if above_open else "tile"), Vector2i(tx * 8, ty * 8))

	# P1 (areia): correndo no chão, com as 3 shurikens e 3 kawarimis na cabeça.
	var p1 := Vector2i(52, 158)
	_put(img, ART.image("run_a", PLAYER_COLORS[0]), p1)
	_pips(img, p1, 3, 3)

	# P2 (terracota): andando no TETO da plataforma de cima (flip vertical).
	var p2_img := ART.image("run_b", PLAYER_COLORS[1])
	p2_img.flip_y()
	_put(img, p2_img, Vector2i(66, 48))

	# P3 (laranja): subindo a PAREDE (rotação), lançando shuriken.
	var p3_img := _on_left_wall(ART.image("run_a", PLAYER_COLORS[2]))
	_put(img, p3_img, Vector2i(216, 92))
	_put(img, ART.image("shuriken_b"), Vector2i(196, 98))
	_put(img, ART.image("shuriken_a"), Vector2i(172, 98))

	# P4 (roxo): atacando com kunai em cima da plataforma da direita...
	var p4 := Vector2i(262, 86)
	_put(img, ART.image("attack", PLAYER_COLORS[3]), p4)
	_put(img, ART.image("kunai"), p4 + Vector2i(9, 4))
	# ...enquanto o alvo usou KAWARIMI: tronco + fumaça no lugar dele.
	_put(img, ART.image("log"), Vector2i(282, 85))
	_put(img, ART.image("smoke"), Vector2i(278, 80))
	_put(img, ART.image("smoke"), Vector2i(286, 86))
	# ...e reapareceu ATRÁS do atacante (poof + ninja areia-escuro).
	_put(img, ART.image("smoke"), Vector2i(250, 84))
	_put(img, ART.image("idle", Color(0.40, 0.24, 0.12)), Vector2i(252, 86))

	# Um ninja INVISÍVEL (só o dono enxerga, 30%) agachado à esquerda.
	_put(img, _alpha(ART.image("crouch", Color(0.60, 0.60, 0.60)), 0.30), Vector2i(16, 142))

	# Um ninja ATORDOADO (pisão na cabeça) com estrelas.
	var st := Vector2i(100, 142)
	_put(img, ART.image("stun", Color(0.60, 0.60, 0.60)), st)
	_put(img, ART.image("stun_star"), st + Vector2i(-2, -6))
	_put(img, ART.image("stun_star"), st + Vector2i(6, -8))

	_save(SHEET._zoom_nearest(SHEET.flatten(img, Color(0, 0, 0)), ARENA_ZOOM), "ninja_arena.png")


## Pips sobre a cabeça: shurikens (linha de cima) e kawarimis (linha de baixo).
func _pips(img: Image, at: Vector2i, shurikens: int, kawarimis: int) -> void:
	for i in shurikens:
		_put(img, ART.image("pip_shuriken"), at + Vector2i(-1 + i * 4, -12))
	for i in kawarimis:
		_put(img, ART.image("pip_kawarimi"), at + Vector2i(0 + i * 4, -6))


# ── Helpers ───────────────────────────────────────────────────────────────────

## Ninja agarrado a uma parede à sua ESQUERDA: pés na parede, cabeça para cima.
func _on_left_wall(src: Image) -> Image:
	var out := src.duplicate() as Image
	out.flip_x()
	out.rotate_90(CLOCKWISE)
	return out


func _put(dst: Image, src: Image, at: Vector2i) -> void:
	SHEET._blend(dst, src, at)


func _alpha(src: Image, a: float) -> Image:
	var out := src.duplicate() as Image
	for y in out.get_height():
		for x in out.get_width():
			var c := out.get_pixel(x, y)
			if c.a > 0.0:
				c.a *= a
				out.set_pixel(x, y, c)
	return out


func _save(img: Image, file: String) -> void:
	var path := "%s/%s" % [OUT_DIR, file]
	var err := img.save_png(ProjectSettings.globalize_path(path))
	print("%s -> %s (%dx%d)" % [file, "OK" if err == OK else "ERRO %d" % err, img.get_width(), img.get_height()])
