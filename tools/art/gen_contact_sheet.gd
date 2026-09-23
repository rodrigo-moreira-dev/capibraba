extends SceneTree

## gen_contact_sheet.gd - monta a FOLHA DE CONTATO a partir dos PNGs de arte.
##
## Uso:
##   godot --headless --path . --script res://tools/art/gen_contact_sheet.gd
##   godot --headless --path . --script res://tools/art/gen_contact_sheet.gd -- --sprites-only
##
## Saída: assets/art/preview/folha_de_contato.png  (e folha_sprites.png)
##
## A folha é o artefato que permite JULGAR a direção de arte sem abrir o Godot:
## arte ampliada em fator INTEIRO com vizinho-mais-próximo, com o glifo ao lado
## do sprite para comparar forma e cor.

const SHEET := preload("res://tools/art/contact_sheet.gd")
const ELEMENTS := preload("res://scripts/moba/elements.gd")
const SPELLS := preload("res://scripts/moba/spell_catalog.gd")

const HANZI_DIR := "res://assets/art/hanzi"
const SPRITE_DIR := "res://assets/art/sprites"
const TILE_DIR := "res://assets/art/tiles"
const RIVER_DIR := "res://assets/art/river"
const OUT_DIR := "res://assets/art/preview"

## Ampliação por família: sprites 16px a 5x = 80px (bom para julgar forma),
## tiles 8px a 6x = 48px, glifos 24px a 4x = 96px.
const ZOOM_SPRITE := 5
const ZOOM_TILE := 6
const ZOOM_HANZI := 4


func _initialize() -> void:
	print("=== FOLHA DE CONTATO ===")
	# Só os argumentos DEPOIS de `--` interessam (os anteriores são do engine).
	var args := OS.get_cmdline_args()
	var user_args: Array = []
	var seen_sep := false
	for a in args:
		if String(a) == "--":
			seen_sep = true
			continue
		if seen_sep:
			user_args.append(String(a))
	var sprites_only := user_args.has("--sprites-only")
	print("   args do usuario: %s" % str(user_args))
	var strips: Array = []
	if sprites_only:
		_add_sprite_strips(strips)
		return _write(strips, "folha_sprites.png")

	_add_hanzi_strips(strips)
	_add_sprite_strips(strips)
	return _write(strips, "folha_de_contato.png")


# ═══════════════════════════════════════════════════════════════════════════════
# HANZI
# ═══════════════════════════════════════════════════════════════════════════════

func _add_hanzi_strips(strips: Array) -> void:
	for px: int in [8, 16, 24]:
		var items: Array = []
		for e: String in ELEMENTS.ORDER:
			var h := ELEMENTS.hanzi(e)
			var img := _load("%s/%s_%d.png" % [HANZI_DIR, h, px])
			if img != null:
				items.append({"img": img, "label": "%s %s" % [h, e]})
		strips.append(_strip("ELEMENTOS %dpx  (木火土金水)" % px, items, ZOOM_HANZI))

	var id_items: Array = []
	for h: String in ["五", "道", "器", "式", "令", "河", "生", "克"]:
		var img := _load("%s/%s_24.png" % [HANZI_DIR, h])
		if img != null:
			id_items.append({"img": img, "label": h})
	strips.append(_strip("GLIFOS DE IDENTIDADE 24px  (五道器式令河生克)", id_items, ZOOM_HANZI))

	var spell_items: Array = []
	for sid: String in SPELLS.all_ids():
		var sp: Dictionary = SPELLS.get_spell(sid)
		var h := str(sp.get("hanzi", ""))
		var img := _load("%s/%s_24.png" % [HANZI_DIR, h])
		if img != null:
			spell_items.append({"img": img, "label": h})
	strips.append(_strip("MAGIAS: OS 10 GLIFOS DAS EMOÇÕES 24px", spell_items, ZOOM_HANZI))


# ═══════════════════════════════════════════════════════════════════════════════
# SPRITES DO ASEPRITE
# ═══════════════════════════════════════════════════════════════════════════════

func _add_sprite_strips(strips: Array) -> void:
	# Golems: agrupados por elemento (frame 1 e 2 lado a lado = caminhada).
	for e: String in ELEMENTS.ORDER:
		var items: Array = []
		for frame in [1, 2]:
			var img := _load("%s/golem_%s_%d.png" % [SPRITE_DIR, e, frame])
			if img != null:
				items.append({"img": img, "label": "%s f%d" % [ELEMENTS.hanzi(e), frame]})
		if not items.is_empty():
			strips.append(_strip("GOLEM %s (%s)" % [ELEMENTS.display_name(e).to_upper(), e],
				items, ZOOM_SPRITE))

	# Todos os golems juntos: a prova de que a SILHUETA distingue o elemento.
	var all_golems: Array = []
	for e: String in ELEMENTS.ORDER:
		var img := _load("%s/golem_%s_1.png" % [SPRITE_DIR, e])
		if img != null:
			all_golems.append({"img": img, "label": ELEMENTS.hanzi(e)})
	strips.append(_strip("OS 5 GOLEMS: a forma identifica o elemento SEM cor", all_golems, ZOOM_SPRITE))

	_add_prefix_strip(strips, SPRITE_DIR, "AVATAR (capivara) - 4 direções + ações",
		["avatar_"], ZOOM_SPRITE)
	_add_prefix_strip(strips, SPRITE_DIR, "ORBS (8px) E ÍCONES DE MAGIA",
		["orb_", "icon_"], ZOOM_SPRITE)
	_add_prefix_strip(strips, TILE_DIR, "TILESET DA ARENA 8px", ["tile_"], ZOOM_TILE)
	_add_prefix_strip(strips, RIVER_DIR, "RIO ELEMENTAL (2 frames) + POWER-UP",
		["river_", "powerup_"], ZOOM_SPRITE)


## Junta arquivos de um diretório cujo nome começa com qualquer dos prefixos.
func _add_prefix_strip(strips: Array, dir: String, title: String,
		prefixes: Array, zoom: int) -> void:
	var items: Array = []
	for prefix: String in prefixes:
		for name: String in _png_names(dir):
			if not name.begins_with(prefix):
				continue
			var img := _load("%s/%s" % [dir, name])
			if img != null:
				items.append({"img": img, "label": name.get_basename().substr(prefix.length())})
	if not items.is_empty():
		strips.append(_strip("%s  (%d)" % [title, items.size()], items, zoom))


## Constrói um Strip com zoom por faixa (cada família tem seu tamanho ideal).
func _strip(title: String, items: Array, zoom: int) -> SHEET.Strip:
	var s := SHEET.Strip.new(title, items)
	s.zoom = zoom
	return s


func _png_names(dir: String) -> Array:
	var abs_dir := ProjectSettings.globalize_path(dir)
	if not DirAccess.dir_exists_absolute(abs_dir):
		return []
	var out: Array = []
	for n in DirAccess.get_files_at(abs_dir):
		if String(n).ends_with(".png"):
			out.append(String(n))
	out.sort()
	return out


func _write(strips: Array, file_name: String) -> void:
	if strips.is_empty():
		print("FAIL: nenhuma imagem encontrada")
		quit(1)
		return
	var sheet: Image = SHEET.compose(strips, 1500)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	var path := "%s/%s" % [OUT_DIR, file_name]
	var err := sheet.save_png(ProjectSettings.globalize_path(path))
	if err != OK:
		print("FAIL: save_png err %d" % err)
		quit(1)
		return
	print("folha: %dx%d px -> %s" % [sheet.get_width(), sheet.get_height(), path])
	print("=== FOLHA: OK ===")
	quit(0)


func _load(path: String) -> Image:
	var abs := ProjectSettings.globalize_path(path)
	if not FileAccess.file_exists(abs):
		return null
	var img := Image.new()
	if img.load(abs) != OK:
		return null
	return img
