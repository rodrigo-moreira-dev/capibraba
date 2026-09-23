extends SceneTree

## gen_gifs.gd - gera os GIFs animados de preview a partir dos PNGs de arte.
##
## Uso:
##   godot --headless --path . --script res://tools/art/gen_gifs.gd
##
## Saída em assets/art/preview/:
##   anim_golems.gif  - caminhada dos golems (o bob de pedra)
##   anim_rio.gif     - correnteza dos 5 rios elementais
##   anim_avatar.gif  - as direções e ações do avatar
##
## Por que GIF: a folha de contato é estática. O GIF prova que existe ANIMAÇÃO —
## que é justamente o que uma folha de sprites não consegue mostrar.

const GIF := preload("res://tools/art/gif_writer.gd")
const ELEMENTS := preload("res://scripts/moba/elements.gd")

const SPRITES := "res://assets/art/sprites"
const RIVER := "res://assets/art/river"
const OUT := "res://assets/art/preview"

## Ampliação inteira (pixel art não pode ser interpolada) e fundo da arena.
## 4x deixa 16px -> 64px por frame: legível e mantém o GIF em dezenas de KB
## (o LZW literal é honesto, mas não comprime — ver gif_writer.gd).
const ZOOM := 4
const BG := Color(0.07, 0.07, 0.09, 1.0)
## 15 centésimos = 150 ms por frame.
const DELAY_CS := 15
## Pausa maior no último frame, para o olho "ver" o loop.
const DELAY_HOLD_CS := 40


func _initialize() -> void:
	print("=== GIFs DE PREVIEW ===")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	var ok := true
	ok = _write_gif("anim_golems.gif", _golem_frames()) and ok
	ok = _write_gif("anim_rio.gif", _river_frames()) and ok
	ok = _write_gif("anim_avatar.gif", _avatar_frames()) and ok
	if ok:
		print("=== GIFs: OK ===")
		quit(0)
		return
	print("=== GIFs: FAIL ===")
	quit(1)


## Golems: 2 frames de caminhada por elemento, ida e volta (loop suave).
func _golem_frames() -> Array:
	var paths: Array[String] = []
	for e: String in ELEMENTS.ORDER:
		paths.append("%s/golem_%s_1.png" % [SPRITES, e])
		paths.append("%s/golem_%s_2.png" % [SPRITES, e])
	# Volta na ordem inversa para o ciclo não "pular" ao reiniciar.
	var rev: Array[String] = []
	for i in range(paths.size() - 1, -1, -1):
		rev.append(paths[i])
	return _build(paths + rev, ZOOM)


## Rios: 2 frames de correnteza por elemento.
func _river_frames() -> Array:
	var paths: Array[String] = []
	for e: String in ELEMENTS.ORDER:
		paths.append("%s/river_%s_1.png" % [RIVER, e])
		paths.append("%s/river_%s_2.png" % [RIVER, e])
	var rev: Array[String] = []
	for i in range(paths.size() - 1, -1, -1):
		rev.append(paths[i])
	return _build(paths + rev, ZOOM * 2)


## Avatar: as 4 direções e as ações, em sequência.
func _avatar_frames() -> Array:
	var names: Array[String] = [
		"avatar_down1", "avatar_down2",
		"avatar_side1", "avatar_side2",
		"avatar_up1", "avatar_up2",
		"avatar_punch", "avatar_guard", "avatar_hurt",
	]
	var paths: Array[String] = []
	for n: String in names:
		paths.append("%s/%s.png" % [SPRITES, n])
	var rev: Array[String] = []
	for i in range(paths.size() - 1, -1, -1):
		rev.append(paths[i])
	return _build(paths + rev, ZOOM)


## Carrega, achata sobre o fundo da arena e amplia os frames.
func _build(paths: Array[String], zoom: int) -> Array:
	var frames: Array = []
	for p: String in paths:
		var src := _load(p)
		if src == null:
			continue
		frames.append(_flatten_zoom(src, zoom, BG))
	return frames


## Achata sobre `bg` (GIF não tem transparência aqui) e amplia por fator inteiro.
func _flatten_zoom(src: Image, zoom: int, bg: Color) -> Image:
	var w := src.get_width()
	var h := src.get_height()
	if src.get_format() != Image.FORMAT_RGBA8:
		src = src.duplicate()
		src.convert(Image.FORMAT_RGBA8)
	var flat := Image.create(w, h, false, Image.FORMAT_RGBA8)
	flat.fill(bg)
	flat.blend_rect(src, Rect2i(0, 0, w, h), Vector2i.ZERO)
	# Alfa 1.0 em tudo: o GIF não guarda transparência parcial.
	for y in h:
		for x in w:
			var c := flat.get_pixel(x, y)
			flat.set_pixel(x, y, Color(c.r, c.g, c.b, 1.0))
	var big := flat.duplicate()
	big.resize(w * zoom, h * zoom, Image.INTERPOLATE_NEAREST)
	return big


func _write_gif(name: String, frames: Array) -> bool:
	if frames.is_empty():
		print("FAIL: nenhum frame para %s" % name)
		return false
	var data: PackedByteArray = GIF.encode(frames, DELAY_CS, 0)
	if data.is_empty():
		print("FAIL: encode vazio para %s" % name)
		return false
	var path := "%s/%s" % [OUT, name]
	var f := FileAccess.open(ProjectSettings.globalize_path(path), FileAccess.WRITE)
	if f == null:
		print("FAIL: não abriu %s" % path)
		return false
	f.store_buffer(data)
	f.close()
	var first: Image = frames[0]
	print("%s: %d frames %dx%d, %d bytes" % [name, frames.size(),
		first.get_width(), first.get_height(), data.size()])
	return true


func _load(path: String) -> Image:
	var abs := ProjectSettings.globalize_path(path)
	if not FileAccess.file_exists(abs):
		return null
	var img := Image.new()
	if img.load(abs) != OK:
		return null
	return img
