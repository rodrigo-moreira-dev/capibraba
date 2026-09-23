extends SceneTree

## gen_hanzi_png.gd - exporta os HANZI em PNG (1-bit, branco) via HanziGlyph.
##
## Por que existe: os hanzi são o coração da direção de arte do modo. Em vez de
## desenhar 20+ glifos à mão, rasterizamos da fonte CJK do sistema com
## antialiasing DESLIGADO (o mesmo caminho que o jogo usa em runtime, então o PNG
## que você aprova é EXATAMENTE o que aparece na tela).
##
## Saída: assets/art/hanzi/<glifo>_<px>.png — branco puro com alfa 1-bit. A cor
## vem do `self_modulate` no jogo, então um glifo serve os 5 elementos.
##
## Uso:
##   godot --headless --path . --script res://tools/art/gen_hanzi_png.gd

const HANZI := preload("res://scripts/arena/hanzi_glyph.gd")
const ELEMENTS := preload("res://scripts/moba/elements.gd")
const SPELLS := preload("res://scripts/moba/spell_catalog.gd")

const OUT_DIR := "res://assets/art/hanzi"
## Tamanhos PICO-8-friendly: 8 (tile), 16 (sprite), 24 (HUD/anúncio).
const SIZES: Array[int] = [8, 16, 24]

## Glifos de identidade do modo/jogo (道/器/式/令/河 + o 五 âncora).
const EXTRA_GLYPHS: Array[String] = ["五", "木", "火", "土", "金", "水", "道", "器", "式", "令", "河", "生", "克"]


func _initialize() -> void:
	var dir_ok := DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	print("=== GERANDO HANZI ===")
	print(HANZI.describe())
	if not HANZI.is_available():
		print("FAIL: nenhuma fonte CJK disponível")
		quit(1)
		return

	# 1) Os 5 glifos dos elementos (a base de tudo).
	# 2) Os 10 glifos das magias (as emoções).
	# 3) Os glifos de identidade do jogo.
	var glyphs: Array[String] = []
	for e: String in ELEMENTS.ORDER:
		glyphs.append(ELEMENTS.hanzi(e))
	for sid: String in SPELLS.all_ids():
		var h := str(SPELLS.get_spell(sid).get("hanzi", ""))
		if not h.is_empty():
			glyphs.append(h)
	for g: String in EXTRA_GLYPHS:
		glyphs.append(g)

	var written := 0
	var failed: Array[String] = []
	for px: int in SIZES:
		for g: String in glyphs:
			var img: Image = HANZI._render_glyph(g, px)
			if img == null:
				failed.append("%s@%d" % [g, px])
				continue
			var path := "%s/%s_%d.png" % [OUT_DIR, g, px]
			var err := img.save_png(ProjectSettings.globalize_path(path))
			if err != OK:
				failed.append("%s (save err %d)" % [path, err])
				continue
			written += 1

	print("PNGs escritos: %d" % written)
	if not failed.is_empty():
		print("FALHAS (%d): %s" % [failed.size(), ", ".join(failed)])
		quit(1)
		return
	# Amostra de dimensões para provar que o tamanho pedido foi respeitado.
	for px: int in SIZES:
		var img: Image = HANZI._render_glyph("木", px)
		if img != null:
			print("  木@%d -> %dx%d" % [px, img.get_width(), img.get_height()])
	print("=== HANZI: OK ===")
	quit(0)
