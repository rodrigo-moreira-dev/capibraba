extends RefCounted
class_name NinjaArt

## NinjaArt - Arte procedural do minigame Ninjas (homenagem ao TowerFall).
## Tudo é desenhado a partir de mapas de caracteres 8px, sem nenhum asset:
##   - Ninja: capuz na cor do jogador, rosto na sombra e DOIS olhos brancos (a
##     assinatura dos arqueiros do TowerFall) + faixa (cachecol) esvoaçando atrás.
##   - Contorno escuro de 1px gerado automaticamente (não precisa desenhar).
##   - Parede/teto: NÃO há sprite próprio. Reusa-se o sprite de corrida:
##     parede à esquerda = flip_h + 90° horário (pés na parede, cabeça para
##     cima); parede à direita = 90° anti-horário; teto = flip_v.
##   - Tiles de pedra com musgo no topo (a arena do TowerFall em 2 tiles).
##
## Uso: `NinjaArt.texture("idle", cor_do_jogador)`. Os sprites olham para a
## DIREITA; espelhar com `flip_h` / `scale.x = -1` no visual.

## Contorno e sombra do rosto (quase preto, mesmo tom do fundo Hellball).
const C_OUTLINE := Color(0.06, 0.04, 0.05)
const C_FACE    := Color(0.10, 0.07, 0.08)
const C_EYE     := Color(0.98, 0.97, 0.92)
## Aço da kunai/shuriken: cinza neutro da paleta funcional (#B8B8B8).
const C_STEEL    := Color(0.72, 0.72, 0.72)
const C_STEEL_HI := Color(0.93, 0.93, 0.95)
const C_HANDLE   := Color(0.36, 0.22, 0.16)
## Tronco do Kawarimi (madeira).
const C_WOOD_TOP := Color(0.85, 0.66, 0.42)
const C_WOOD_RING := Color(0.62, 0.44, 0.26)
const C_BARK     := Color(0.45, 0.28, 0.16)
const C_BARK_DK  := Color(0.30, 0.18, 0.10)
## Fumaça do "poof" (branca translúcida).
const C_SMOKE    := Color(0.95, 0.95, 0.95, 0.85)
## Pedra e musgo (musgo escuro, longe do verde funcional #4CD964).
const C_STONE    := Color(0.34, 0.33, 0.41)
const C_STONE_HI := Color(0.44, 0.43, 0.52)
const C_MORTAR   := Color(0.18, 0.17, 0.23)
const C_MOSS     := Color(0.29, 0.42, 0.22)
const C_MOSS_HI  := Color(0.40, 0.55, 0.28)
const C_BG_STONE := Color(0.13, 0.12, 0.17)
const C_BG_MORTAR := Color(0.09, 0.08, 0.12)

## Legenda dos mapas:
##   .  transparente          C  capuz (cor do jogador)   D  capuz escuro
##   S  cachecol (cor clara)   K  rosto/pés na sombra      E  olho
##   M  aço    W  brilho do aço    H  cabo da kunai
##   L  topo do tronco   R  anel   B  casca   b  casca escura   F  fumaça
##   G  musgo  g  musgo claro  P  pedra  p  pedra clara  m  argamassa
##   Q  pedra de fundo  q  argamassa de fundo
const SPRITES := {
	# ── Ninja (8x8, olhando para a direita) ──────────────────────────────────
	"idle": [
		"...CCC..",
		"..CCCCC.",
		"..CKEKE.",
		"SSCCCCC.",
		"..DCCCD.",
		"..CCCCC.",
		"..C...C.",
		"..K...K.",
	],
	"run_a": [
		"...CCC..",
		"..CCCCC.",
		"S.CKEKE.",
		".SCCCCC.",
		"..DCCCD.",
		"..CCCCC.",
		".C....C.",
		".K.....K",
	],
	"run_b": [
		"...CCC..",
		"..CCCCC.",
		"..CKEKE.",
		"SSCCCCC.",
		"..DCCCD.",
		"..CCCCC.",
		"...CC...",
		"...KK...",
	],
	"air": [
		"S..CCC..",
		".S.CCCC.",
		"..CKEKE.",
		"..CCCCC.",
		"..DCCCD.",
		"..CCCCC.",
		"..K...K.",
		"........",
	],
	"crouch": [
		"........",
		"........",
		"...CCC..",
		"..CCCCC.",
		"..CKEKE.",
		"SSCCCCC.",
		"..DCCCD.",
		"..K...K.",
	],
	"attack": [
		"...CCC..",
		"..CCCCC.",
		"..CKEKE.",
		"SSCCCCCC",
		"..DCCC..",
		"..CCCCC.",
		".C....C.",
		".K.....K",
	],
	"stun": [
		"...CCC..",
		"..CCCCC.",
		"..CKKKK.",
		"SSCCCCC.",
		"..DCCCD.",
		"..CCCCC.",
		"..C...C.",
		"..K...K.",
	],
	# ── Armas ───────────────────────────────────────────────────────────────
	"kunai": [
		"....M.",
		"KHHWMM",
		"....M.",
	],
	"shuriken_a": [
		"..M..",
		"..M..",
		"MMKMM",
		"..M..",
		"..M..",
	],
	"shuriken_b": [
		"M...M",
		".M.M.",
		"..K..",
		".M.M.",
		"M...M",
	],
	# ── Kawarimi: o tronco que fica no lugar + fumaça ───────────────────────
	"log": [
		".LLLL.",
		"LLRRLL",
		"BLLLLB",
		"BBBbBB",
		"BbBBBB",
		"BBBBbB",
		"BBbBBB",
		"BbBBBB",
		"BBBBBB",
	],
	"smoke": [
		".FFF.",
		"FFFFF",
		"FFFFF",
		"FFFFF",
		".FFF.",
	],
	# ── Ícones de HUD sobre a cabeça (como as flechas do TowerFall) ─────────
	"pip_shuriken": [
		".M.",
		"MKM",
		".M.",
	],
	"pip_kawarimi": [
		"LLL",
		"BbB",
		"BBB",
	],
	"stun_star": [
		".E.",
		"EEE",
		".E.",
	],
	# ── Tiles 8x8 (sem contorno automático) ─────────────────────────────────
	"tile_top": [
		"GGgGGGgG",
		"GGGGGGGG",
		"PGpPPGPm",
		"PPPPPPPm",
		"mmmmmmmm",
		"PPPmpPPP",
		"PPPmPPPP",
		"mmmmmmmm",
	],
	"tile": [
		"pPPPPPPm",
		"PPPPPPPm",
		"PPPPPPPm",
		"mmmmmmmm",
		"PPPmpPPP",
		"PPPmPPPP",
		"PPPmPPPP",
		"mmmmmmmm",
	],
	"tile_bg": [
		"QQQQQQQq",
		"QQQQQQQq",
		"QQQQQQQq",
		"qqqqqqqq",
		"QQQqQQQQ",
		"QQQqQQQQ",
		"QQQqQQQQ",
		"qqqqqqqq",
	],
}

## Sprites que NÃO ganham contorno (tiles se encaixam sem borda).
const NO_OUTLINE := ["tile_top", "tile", "tile_bg", "smoke"]

static var _cache := {}


## Textura pronta (com cache por nome+cor).
static func texture(sprite_name: String, body_color := Color(0.72, 0.56, 0.28)) -> ImageTexture:
	var key := "%s|%s" % [sprite_name, body_color.to_html()]
	if not _cache.has(key):
		_cache[key] = ImageTexture.create_from_image(image(sprite_name, body_color))
	return _cache[key]


## Imagem crua (usada pela folha de contato e pelo mock da arena).
static func image(sprite_name: String, body_color := Color(0.72, 0.56, 0.28)) -> Image:
	var rows: Array = SPRITES.get(sprite_name, [])
	if rows.is_empty():
		push_warning("NinjaArt: sprite desconhecido '%s'" % sprite_name)
		return Image.create(1, 1, false, Image.FORMAT_RGBA8)
	var w: int = str(rows[0]).length()
	var h: int = rows.size()
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	for y in h:
		var row: String = rows[y]
		for x in mini(w, row.length()):
			var c := _color_of(row[x], body_color)
			if c.a > 0.0:
				img.set_pixel(x, y, c)
	if sprite_name in NO_OUTLINE:
		return img
	return _outlined(img)


static func _color_of(ch: String, body: Color) -> Color:
	match ch:
		"C": return body
		"D": return body.darkened(0.35)
		"S": return body.lightened(0.30)
		"K": return C_FACE
		"E": return C_EYE
		"M": return C_STEEL
		"W": return C_STEEL_HI
		"H": return C_HANDLE
		"L": return C_WOOD_TOP
		"R": return C_WOOD_RING
		"B": return C_BARK
		"b": return C_BARK_DK
		"F": return C_SMOKE
		"G": return C_MOSS
		"g": return C_MOSS_HI
		"P": return C_STONE
		"p": return C_STONE_HI
		"m": return C_MORTAR
		"Q": return C_BG_STONE
		"q": return C_BG_MORTAR
	return Color(0, 0, 0, 0)


## Adiciona 1px de borda transparente e pinta de C_OUTLINE todo pixel vazio
## vizinho (4-conexo) de um pixel opaco. A imagem cresce 2px em cada eixo.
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
