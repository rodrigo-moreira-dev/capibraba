extends RefCounted
class_name CoreArt

## CoreArt - Arte procedural dos 8 arquétipos (8x8, contorno automático).
## Cada arquétipo se distingue pela SILHUETA da cabeça (capuz, faixa, chifres,
## elmo, auréola, chapéu de aba, asas, chapéu pontudo); o corpo é comum e a cor
## é a do jogador (paleta de jogadores, AGENTS.md §9 — nunca cor de função).
##
## Uso: `CoreArt.texture("tanque", "idle", cor)`. Os sprites olham para a
## DIREITA; espelhar com `flip_h`.

const C_OUTLINE := Color(0.06, 0.04, 0.05)
const C_FACE    := Color(0.10, 0.07, 0.08)
const C_EYE     := Color(0.98, 0.97, 0.92)
const C_BONE    := Color(0.93, 0.88, 0.75)
const C_STEEL   := Color(0.62, 0.64, 0.70)
const C_FEATHER := Color(0.95, 0.95, 0.92)
const C_HAT     := Color(0.42, 0.28, 0.18)

## Legenda: C corpo · D corpo escuro · S corpo claro · K sombra · E olho
##          H osso (chifre) · A aço · W pena/auréola · T chapéu
const HEADS := {
	"ninja":        ["...CCC..", "..CCCCC.", "..CKEKE."],
	"rushdown":     ["...CCC..", "SSSSSSS.", "..CKEKE."],
	"demonio":      [".H....H.", "..CCCCC.", "..CKEKE."],
	"tanque":       ["..AAAAA.", ".AAAAAAA", "..AKEKE."],
	"suporte":      ["..WWWW..", "..CCCCC.", "..CKEKE."],
	"armadilheiro": ["...TTT..", ".TTTTTTT", "..CKEKE."],
	"mobilidade":   ["W..CCC..", "WWCCCCC.", "..CKEKE."],
	"controle":     ["....D...", "..DDDDD.", "..CKEKE."],
}

## Corpo por pose (linhas 3..7). A cabeça entra por cima.
const BODIES := {
	"idle":   ["..CCCCC.", "..DCCCD.", "..CCCCC.", "..C...C.", "..K...K."],
	"run_a":  ["..CCCCC.", "..DCCCD.", "..CCCCC.", ".C....C.", ".K.....K"],
	"run_b":  ["..CCCCC.", "..DCCCD.", "..CCCCC.", "...CC...", "...KK..."],
	"air":    ["..CCCCC.", "..DCCCD.", "..CCCCC.", "..K...K.", "........"],
	"attack": ["..CCCCCC", "..DCCC..", "..CCCCC.", ".C....C.", ".K.....K"],
	"stun":   ["..CCCCC.", "..DCCCD.", "..CCCCC.", "..C...C.", "..K...K."],
	"guard":  ["..CCCCS.", "..DCCCS.", "..CCCCC.", "..C...C.", "..K...K."],
}

static var _cache := {}


static func archetypes() -> Array:
	return HEADS.keys()


## Textura pronta (cache por arquétipo+pose+cor).
static func texture(arch: String, pose: String, body := Color(0.72, 0.56, 0.28)) -> ImageTexture:
	var key := "%s|%s|%s" % [arch, pose, body.to_html()]
	if not _cache.has(key):
		_cache[key] = ImageTexture.create_from_image(image(arch, pose, body))
	return _cache[key]


static func rows_for(arch: String, pose: String) -> Array:
	var head: Array = HEADS.get(arch, HEADS["ninja"]).duplicate()
	if pose == "stun":
		head[2] = str(head[2]).replace("E", "K")
	var body_pose := pose
	if pose == "crouch" or pose == "meditate" or pose == "slide":
		# Agachado: cabeça desce 2 linhas, corpo encurta.
		var b: Array = BODIES["idle"]
		var rows: Array = ["........", "........"] + head + [b[0], b[1], b[4]]
		if arch == "ninja":
			rows[5] = "SS" + str(rows[5]).substr(2)
		return rows
	if not BODIES.has(body_pose):
		body_pose = "idle"
	var rows2: Array = head + BODIES[body_pose].duplicate()
	if arch == "ninja":
		# O cachecol do ninja (assinatura do minigame de origem)
		rows2[3] = "SS" + str(rows2[3]).substr(2)
	return rows2


static func image(arch: String, pose: String, body := Color(0.72, 0.56, 0.28)) -> Image:
	return from_rows(rows_for(arch, pose), body)


## Imagem a partir de linhas de caracteres, com contorno automático.
static func from_rows(rows: Array, body := Color.WHITE, outline := true) -> Image:
	var w: int = str(rows[0]).length()
	var h: int = rows.size()
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	for y in h:
		var row: String = rows[y]
		for x in mini(w, row.length()):
			var c := _color_of(row[x], body)
			if c.a > 0.0:
				img.set_pixel(x, y, c)
	return _outlined(img) if outline else img


static func _color_of(ch: String, body: Color) -> Color:
	match ch:
		"C": return body
		"D": return body.darkened(0.35)
		"S": return body.lightened(0.30)
		"K": return C_FACE
		"E": return C_EYE
		"H": return C_BONE
		"A": return C_STEEL
		"W": return C_FEATHER
		"T": return C_HAT
		"#": return body
	return Color(0, 0, 0, 0)


## 1px de borda: pinta de C_OUTLINE todo pixel vazio vizinho (4-conexo) de um
## pixel opaco. A imagem cresce 2px em cada eixo.
static func _outlined(src: Image) -> Image:
	var w := src.get_width() + 2
	var h := src.get_height() + 2
	var out := Image.create(w, h, false, Image.FORMAT_RGBA8)
	out.fill(Color(0, 0, 0, 0))
	out.blit_rect(src, Rect2i(Vector2i.ZERO, src.get_size()), Vector2i.ONE)
	var result := out.duplicate() as Image
	for y in h:
		for x in w:
			if out.get_pixel(x, y).a > 0.0:
				continue
			for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var nx := x + d.x
				var ny := y + d.y
				if nx >= 0 and ny >= 0 and nx < w and ny < h and out.get_pixel(nx, ny).a > 0.0:
					result.set_pixel(x, y, C_OUTLINE)
					break
	return result


## Ícone de arquétipo para menus (a cabeça ampliada sobre fundo transparente).
static func icon(arch: String, body := Color(0.72, 0.56, 0.28)) -> ImageTexture:
	var key := "icon|%s|%s" % [arch, body.to_html()]
	if not _cache.has(key):
		var img := image(arch, "idle", body)
		img.resize(img.get_width() * 4, img.get_height() * 4, Image.INTERPOLATE_NEAREST)
		_cache[key] = ImageTexture.create_from_image(img)
	return _cache[key]


## Textura de um sprite simples (efeitos/itens) a partir de linhas e uma cor.
static func sprite(key: String, rows: Array, color: Color, outline := true) -> ImageTexture:
	var k := "spr|%s|%s" % [key, color.to_html()]
	if not _cache.has(k):
		_cache[k] = ImageTexture.create_from_image(from_rows(rows, color, outline))
	return _cache[k]
