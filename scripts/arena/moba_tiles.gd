extends RefCounted
class_name MobaTiles

## MobaTiles - Tiles 2D 16px para a arena MOBA, gerados proceduralmente.
## Homenagem fiel ao pixel art de 16 bits, mas com direção de arte PASTEL:
## cores dessaturadas/clareadas, contorno escuro de 1px e dithering 2-tons
## para dar volume sem sujar a leitura.
## Tudo é ImageTexture procedural (sem asset externo) e o helper `fill_rect`
## repete os tiles com Sprite2D + `region_enabled`, recortando a borda igual
## ao `scripts/arena/pico8_tiles.gd`.
## Este módulo é PURO: só produz texturas, nunca escreve cor em código de jogo.

const TILE := 16  # tamanho do tile em px

# ---------------------------------------------------------------------------
# Paleta pastel da arena (índices fixos, usados por `index_of`).
# ---------------------------------------------------------------------------
const PALETTE: Array[Color] = [
	Color(0.86, 0.72, 0.60),      # 0  areia clara (topo iluminado do chão)
	Color(0.72, 0.58, 0.46),      # 1  terra pastel (corpo do chão)
	Color(0.60, 0.47, 0.38),      # 2  terra sombreada
	Color(0.42, 0.32, 0.29),      # 3  contorno escuro (bordas/gaps)
	Color(0.58, 0.76, 0.52),      # 4  verde folha pastel
	Color(0.74, 0.87, 0.66),      # 5  verde claro (luz da copa)
	Color(0.40, 0.55, 0.36),      # 6  verde sombra
	Color(0.90, 0.84, 0.68),      # 7  areia pálida (leito seco)
	Color(0.78, 0.70, 0.55),      # 8  argila rachada
	Color(0.64, 0.57, 0.45),      # 9  rachadura/fenda
	Color(0.79, 0.80, 0.82),      # 10 pedra pastel (piso de base)
	Color(0.68, 0.69, 0.73),      # 11 pedra média
	Color(0.55, 0.56, 0.61),      # 12 pedra sombreada
	Color(0.92, 0.85, 0.62),      # 13 inlay dourado discreto
	Color(0.83, 0.84, 0.86),      # 14 alvenaria clara
	Color(0.70, 0.71, 0.75),      # 15 alvenaria média
	Color(0.57, 0.58, 0.63),      # 16 alvenaria sombreada
	Color(0.44, 0.45, 0.50),      # 17 junta/gap escuro da alvenaria
	Color(0.62, 0.84, 0.95),      # 18 água pastel (elemento "water")
	Color(0.86, 0.94, 0.99),      # 19 água clara (crista da onda)
	Color(0.72, 0.50, 0.34),      # 20 laranja queimado pastel ("fire")
	Color(1.00, 0.82, 0.55),      # 21 laranja claro ("fire")
	Color(0.60, 0.86, 0.72),      # 22 água-esverdeada pastel ("wood")
	Color(0.84, 0.96, 0.86),      # 23 espuma clara ("wood")
	Color(0.87, 0.78, 0.60),      # 24 argila lodosa pastel ("earth")
	Color(0.95, 0.91, 0.76),      # 25 argila clara ("earth")
	Color(0.80, 0.82, 0.88),      # 26 água metálica pastel ("metal")
	Color(0.93, 0.95, 0.99),      # 27 reflexo metálico ("metal")
]


## Mapa do TILE de chão de lane (16x16): terra/ pedra pastel, contorno escuro
## de 1px e a linha de cima mais clara (borda iluminada).
const GROUND: Array[String] = [
	"HHHHHHHHHHHHHHHH",
	"DDDDDDDDDDDDDDDD",
	"DWWWWWWWWWWWWWWD",
	"DWWWWWWWWWWWWWWD",
	"DDDDDDDDDDDDDDDD",
	"DDDDDDDDDDDDDDDD",
	"DDDDDDDDDDDDDDDD",
	"DDDDDDDDDDDDDDDD",
	"DDDDDDDDDDDDDDDD",
	"DDDDDDDDDDDDDDDD",
	"DDDDDDDDDDDDDDDD",
	"DDDDDDDDDDDDDDDD",
	"DDDDDDDDDDDDDDDD",
	"DDDDDDDDDDDDDDDD",
	"dddddddddddddddd",
	"dddddddddddddddd",
]

## Mapa do TILE de mata/mato (16x16): copa verde pastel com dithering 2-tons
## (C/L) e sombra por baixo, para o tile ler como folhagem densa.
const BRUSH: Array[String] = [
	"LLLLLLLLLLLLLLLL",
	"LLLLLCLLLLLLCLLL",
	"LLCLCLLLCLLLCLCL",
	"LCCCCLCCCCLCCCCC",
	"CGGCCCGCCCCGCCCG",
	"CGGGGGGGGGGGGGGG",
	"GGGGGGGGGGGGGGGG",
	"GGGGGGGGGGGGGGGG",
	"GGGGGGGGGGGGGGGG",
	"GGGGGGGGGGGGGGGG",
	"GGGGGGGGGGGGGGGG",
	"GGGGGGGGGGGGGGGG",
	"gggggggggggggggg",
	"gggggggggggggggg",
	"gggggggggggggggg",
	"gggggggggggggggg",
]

## Mapa do TILE de leito seco do rio (16x16): areia pálida/argila rachada.
## É o que o rio elemental deixa para trás quando NÃO está fluindo.
const RIVER_BED: Array[String] = [
	"ssscssssssssssss",
	"sssssssssscsssss",
	"sscsssssssssssss",
	"sssssssscssssscs",
	"cccssscccssssscc",
	"cccccccccssscccc",
	"sscsssscsscsscss",
	"ssssssssssssssss",
	"cssssssscssscsss",
	"cccccccsssccccss",
	"ssssssssssssssss",
	"ssssscsssssscsss",
	"csssssssssssssss",
	"ssssssssscssssss",
	"kssssssssssssssk",
	"kkkkkkkkkkkkkkkk",
]

## Mapa do TILE de piso da base (16x16): pedra entalhada com inlay discreto
## (losango douado no centro) para marcar território sem gritar.
const BASE: Array[String] = [
	"KKKKKKKKKKKKKKKK",
	"KmmmmmmmmmmmmmmK",
	"KmSSSSSSSSSSSSmK",
	"KmSSSSSiiSSSSSmK",
	"KmSSSSiiiiSSSSmK",
	"KmSSSiiiiiiSSSmK",
	"KmSSiiiiiiiiSSmK",
	"KmSSSiiiiiiSSSmK",
	"KmSSSSiiiiSSSSmK",
	"KmSSSSSiiSSSSSmK",
	"KmSSSSSSSSSSSSmK",
	"KmSSSSSSSSSSSSmK",
	"KmmmmmmmmmmmmmmK",
	"KmmmmmmmmmmmmmmK",
	"KrrrrrrrrrrrrrrK",
	"KKKKKKKKKKKKKKKK",
]

## Mapa do TILE de parede/obstáculo (16x16): alvenaria cinza pastel com
## juntas (gaps) escuras de 1px em fiadas alternadas (amarração de tijolo).
const STONE_WALL: Array[String] = [
	"JJJJJJJJJJJJJJJJ",
	"JXXXXXXXJXXXXXXJ",
	"JXXXXXXXJXXXXXXJ",
	"JXXXXXXXJXXXXXXJ",
	"JJJJJJJJJJJJJJJJ",
	"JXXXJXXXXXXXXXXJ",
	"JXXXJXXXXXXXXXXJ",
	"JXXXJXXXXXXXXXXJ",
	"JJJJJJJJJJJJJJJJ",
	"JXXXXXXXJXXXXXXJ",
	"JXXXXXXXJXXXXXXJ",
	"JXXXXXXXJXXXXXXJ",
	"JJJJJJJJJJJJJJJJ",
	"JYYYYYYYYYYYYYYJ",
	"JyyyyyyyyyyyyyyJ",
	"JJJJJJJJJJJJJJJJ",
]


## Índice na PALETTE para cada char dos mapas acima.
## '.' (e espaço) = transparente, tratado antes desta função.
static func index_of(c: String) -> int:
	match c:
		# chão
		"H": return 0
		"D": return 1
		"d": return 2
		"#": return 3
		# mata/mato
		"L": return 5
		"C": return 4
		"G": return 6
		"g": return 6
		# leito seco do rio
		"s": return 7
		"c": return 8
		"k": return 9
		# piso da base
		"K": return 3
		"m": return 11
		"S": return 10
		"r": return 12
		"i": return 13
		# parede
		"J": return 17
		"X": return 15
		"Y": return 14
		"y": return 16
		# ondas elementais
		"~": return 18
		"-": return 19
		"o": return 20
		"O": return 21
		"v": return 22
		"V": return 23
		"n": return 24
		"N": return 25
		"z": return 26
		"Z": return 27
		_: return -1


## Largura/altura do tile em pixels (para dimensionar).
static func pixel_size() -> Vector2i:
	return Vector2i(TILE, TILE)


## Tile de chão caminhável da lane (16x16).
static func ground_tile_texture() -> ImageTexture:
	return _texture_from_map(GROUND)


## Tile de mata/mato (16x16), copa pastel com dithering 2-tons.
static func brush_tile_texture() -> ImageTexture:
	return _texture_from_map(BRUSH)


## Tile de leito seco do rio (16x16): areia pálida/argila rachada.
static func river_bed_texture() -> ImageTexture:
	return _texture_from_map(RIVER_BED)


## Tile de piso da base do time (16x16), pedra entalhada com inlay.
static func base_tile_texture() -> ImageTexture:
	return _texture_from_map(BASE)


## Tile de parede/obstáculo (16x16), alvenaria pastel com gaps escuros.
static func stone_wall_texture() -> ImageTexture:
	return _texture_from_map(STONE_WALL)


## Superfície do rio elemental fluindo (16x16), tingida pelo elemento.
## Cada id tem uma FASE de onda diferente (e uma cor diferente), então o
## padrão animado de dithering 2-tons muda de elemento para elemento —
## a forma da onda lê o elemento mesmo sem cor (requisito de daltonismo).
## Id desconhecido -> devolve a textura de "water".
static func element_water_texture(element_id: String) -> ImageTexture:
	# base/fase/amplitude: fase desloca a senoide, amplitude controla o dither.
	var base := 18      # "~" água pastel
	var crista := 19    # "-" crista clara
	var fase := 0
	var amp := 2
	match element_id:
		"wood":
			base = 22
			crista = 23
			fase = 5
			amp = 1
		"fire":
			base = 20
			crista = 21
			fase = 1
			amp = 2
		"earth":
			base = 24
			crista = 25
			fase = 3
			amp = 1
		"metal":
			base = 26
			crista = 27
			fase = 0
			amp = 2
		_:
			# "water" e qualquer id desconhecido (fallback explícito).
			base = 18
			crista = 19
			fase = 2
			amp = 2

	var img := Image.create(TILE, TILE, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	for y in TILE:
		# y=0 fica na superfície (senoide mais larga); descendo, a onda
		# "afina" e escurece — truque barato de perspectiva.
		var altura := float(y) / float(TILE - 1)
		var faixa := maxf(1.0, float(amp + 1) - altura * float(amp))
		for x in TILE:
			var onda := sin(float(x + fase * 2 + y * 2) * 0.9) * faixa
			var v := onda + altura * 4.0
			if v > 2.4:
				img.set_pixel(x, y, PALETTE[crista])
			elif v > 0.6:
				img.set_pixel(x, y, PALETTE[base])
			else:
				img.set_pixel(x, y, PALETTE[base].darkened(0.18))
	# Contorno escuro de 1px: lê como "canal" recortado no chão.
	for x in TILE:
		img.set_pixel(x, 0, PALETTE[3])
		img.set_pixel(x, TILE - 1, PALETTE[3])
	for y in TILE:
		img.set_pixel(0, y, PALETTE[3])
		img.set_pixel(TILE - 1, y, PALETTE[3])
	return ImageTexture.create_from_image(img)


## Preenche um retângulo (centrado em `center`, com `size` px) com tiles
## repetidos de `texture`, adicionando sprites ao pai `parent`.
## Mesma abordagem do `Pico8Tiles.fill_rect`: `region_enabled` + `centered=false`
## e recorte do `region_rect` nas bordas, para nenhum tile vazar do retângulo.
## Retorna os sprites criados.
static func fill_rect(parent: Node2D, center: Vector2, size: Vector2, texture: Texture2D) -> Array:
	var created: Array = []
	if size.x <= 0.0 or size.y <= 0.0:
		return created
	var cols := int(ceil(size.x / TILE))
	var rows := int(ceil(size.y / TILE))
	var start := center - size / 2.0
	for ry in rows:
		for cx in cols:
			var s := Sprite2D.new()
			s.texture = texture
			# Mostra só a parte visível do tile nas bordas (region).
			s.region_enabled = true
			var region := Rect2(0, 0, TILE, TILE)
			var px := start.x + cx * TILE
			var py := start.y + ry * TILE
			if px + TILE > center.x + size.x / 2.0:
				region.size.x = (center.x + size.x / 2.0) - px
			if py + TILE > center.y + size.y / 2.0:
				region.size.y = (center.y + size.y / 2.0) - py
			s.region_rect = region
			s.centered = false
			s.position = Vector2(px, py)
			parent.add_child(s)
			created.append(s)
	return created


## Helper compartilhado: monta uma ImageTexture a partir de um mapa de chars.
## `rows` = linhas do mapa ('.' = transparente), `palette` = cores e
## `char_to_index` = char -> índice da paleta. Usado pelos tiles daqui e pelos
## sprites de `GolemSprites`, para não duplicar a lógica de parsing.
static func make_texture_from_rows(rows: Array[String], palette: Array[Color], char_to_index: Dictionary) -> ImageTexture:
	if rows.is_empty():
		return ImageTexture.create_from_image(Image.create(1, 1, false, Image.FORMAT_RGBA8))
	var w := rows[0].length()
	var h := rows.size()
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	for y in h:
		var row: String = rows[y]
		for x in w:
			var c: String = row.substr(x, 1)
			if c == "." or c == " ":
				continue
			if not char_to_index.has(c):
				continue
			var idx: int = char_to_index[c]
			if idx < 0 or idx >= palette.size():
				continue
			img.set_pixel(x, y, palette[idx])
	return ImageTexture.create_from_image(img)


## Atalho interno: gera a textura de um dos mapas desta classe.
static func _texture_from_map(rows: Array[String]) -> ImageTexture:
	return make_texture_from_rows(rows, PALETTE, _char_map())


## Dicionário char -> índice da paleta (mesma tabela de `index_of`).
static func _char_map() -> Dictionary:
	return {
		"H": 0, "D": 1, "d": 2, "#": 3,
		"L": 5, "C": 4, "G": 6, "g": 6,
		"s": 7, "c": 8, "k": 9,
		"K": 3, "m": 11, "S": 10, "r": 12, "i": 13,
		"J": 17, "X": 15, "Y": 14, "y": 16,
		"~": 18, "-": 19, "o": 20, "O": 21,
		"v": 22, "V": 23, "n": 24, "N": 25, "z": 26, "Z": 27,
	}
