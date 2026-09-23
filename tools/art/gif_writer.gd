extends RefCounted
class_name GifWriter

## GifWriter - codificador GIF89a mínimo, com escrita LITERAL em LZW.
##
## Por que existe: o GDI+ (System.Drawing) falha ao anexar frames (`SaveAdd`
## devolve "generic error in GDI+") e o Godot não exporta GIF. Em vez de brigar
## com bibliotecas, escrevemos o GIF direto: são ~90 bytes de cabeçalho e um
## stream LZW válido.
##
## Estratégia de compressão: LZW LITERAL. Emitimos cada índice como um código de
## 9 bits e NUNCA aumentamos a largura do código (ficamos longe do código de
## clear 256). O resultado é maior que um GIF otimizado, mas é CORRETO e
## determinístico — e para preview de arte pixel (poucos KB) o tamanho é
## irrelevante. Não é um encoder para produção; é uma ferramenta de inspeção.
##
## Paleta: RGB332 fixa (256 cores). Quantizar é O(1) por pixel, o que evita
## qualquer busca em paleta e mantém a arte pixel legível.

const RGB332_LEVELS_R := 8
const RGB332_LEVELS_G := 8
const RGB332_LEVELS_B := 4


## Monta o GIF. `frames` é um Array de Image (mesmo tamanho). `delay_cs` é o
## atraso por frame em centésimos de segundo (10 = 100 ms).
static func encode(frames: Array, delay_cs: int = 15, loop: int = 0) -> PackedByteArray:
	var out := PackedByteArray()
	if frames.is_empty():
		return out
	var first: Image = frames[0]
	var w := first.get_width()
	var h := first.get_height()

	# ── Cabeçalho + Logical Screen Descriptor ────────────────────────────────
	out.append_array("GIF89a".to_ascii_buffer())
	_put_u16(out, w)
	_put_u16(out, h)
	out.append(0xF7)  # global color table, 8 bits, 256 cores
	out.append(0)     # background color index
	out.append(0)     # aspect ratio
	out.append_array(_global_palette())

	# ── NETSCAPE2.0 (loop infinito) ──────────────────────────────────────────
	out.append(0x21)
	out.append(0xFF)
	out.append(0x0B)
	out.append_array("NETSCAPE2.0".to_ascii_buffer())
	out.append(0x03)
	out.append(0x01)
	_put_u16(out, loop)
	out.append(0x00)

	# ── Frames ───────────────────────────────────────────────────────────────
	for img: Image in frames:
		# Graphic Control Extension (delay + sem transparência).
		out.append(0x21)
		out.append(0xF9)
		out.append(0x04)
		out.append(0x00)          # flags: sem disposal especial
		_put_u16(out, delay_cs)
		out.append(0x00)          # transparent color index (não usado)
		out.append(0x00)          # terminator

		# Image Descriptor.
		out.append(0x2C)
		_put_u16(out, 0)
		_put_u16(out, 0)
		_put_u16(out, w)
		_put_u16(out, h)
		out.append(0x00)          # sem local color table, sem interlace

		# Dados: LZW com largura de código mínima = 8.
		out.append(0x08)
		var indices := _quantize(img)
		out.append_array(_lzw_literal(indices))
		out.append(0x00)          # block terminator

	out.append(0x3B)              # trailer
	return out


## Empacota um u16 little-endian (formato exigido pelo GIF).
static func _put_u16(buf: PackedByteArray, value: int) -> void:
	buf.append(value & 0xFF)
	buf.append((value >> 8) & 0xFF)


# ═══════════════════════════════════════════════════════════════════════════════
# QUANTIZAÇÃO (RGB332)
# ═══════════════════════════════════════════════════════════════════════════════

## Mapeia a imagem para índices 0..255 usando RGB332 (3 bits R, 3 G, 2 B).
## O canal alfa é ignorado: a imagem já deve vir achatada sobre o fundo.
static func _quantize(img: Image) -> PackedByteArray:
	var w := img.get_width()
	var h := img.get_height()
	var idx := PackedByteArray()
	idx.resize(w * h)
	for y in h:
		for x in w:
			var c := img.get_pixel(x, y)
			var r := int(clampf(c.r, 0.0, 1.0) * 7.0 + 0.5)
			var g := int(clampf(c.g, 0.0, 1.0) * 7.0 + 0.5)
			var b := int(clampf(c.b, 0.0, 1.0) * 3.0 + 0.5)
			idx[y * w + x] = (r << 5) | (g << 2) | b
	return idx


## Tabela global de 256 cores seguindo a MESMA regra do `_quantize`.
static func _global_palette() -> PackedByteArray:
	var pal := PackedByteArray()
	for i in 256:
		var r3 := (i >> 5) & 0x07
		var g3 := (i >> 2) & 0x07
		var b2 := i & 0x03
		pal.append(int(r3 * 255.0 / 7.0 + 0.5))
		pal.append(int(g3 * 255.0 / 7.0 + 0.5))
		pal.append(int(b2 * 255.0 / 3.0 + 0.5))
	return pal


# ═══════════════════════════════════════════════════════════════════════════════
# LZW LITERAL
# ═══════════════════════════════════════════════════════════════════════════════

## Stream LZW de códigos LITERAIS de 9 bits, empacotados em blocos de até 255
## bytes. O código de 9 bits é escrito LSB-first, como o GIF exige.
##
## ⚠️ ARMADILHA (encontrada validando com tools/art/decode_gif.py): o decoder LZW
## do GIF CRESCE a largura do código conforme aprende entradas novas na tabela.
## Se emitirmos literais de 9 bits para sempre, o decoder passa a ler 10 bits e o
## stream dessincroniza ("código inválido 543"). A solução barata e correta é
## emitir um CLEAR (256) periodicamente: o decoder zera a tabela e volta para
## 9 bits, e nós continuamos sempre em 9.
##
## Por que 250 e não 500: o decoder cria UMA entrada a mais que nós por rodada (a
## primeira entrada depois de um CLEAR já incrementa a tabela antes do literal
## seguinte). Com 250 literais por rodada, `next_code` chega a ~507 — seguro
## abaixo de 511, que é onde a largura viraria 10 bits. A validação independente
## pegou exatamente esse off-by-one.
const LITERALS_PER_CLEAR := 250


static func _lzw_literal(indices: PackedByteArray) -> PackedByteArray:
	var sub := PackedByteArray()      # sub-bloco atual (máx 255 bytes)
	var blocks := PackedByteArray()   # sub-blocos já fechados, com seus tamanhos
	var bit_buf := 0
	var bit_count := 0
	const CODE_BITS := 9

	var codes := PackedInt32Array()
	codes.append(256)                 # CLEAR inicial
	var since_clear := 0
	for i in indices.size():
		codes.append(int(indices[i]))
		since_clear += 1
		if since_clear >= LITERALS_PER_CLEAR:
			codes.append(256)         # CLEAR periódico (ressincroniza o decoder)
			since_clear = 0
	codes.append(257)                 # EOI

	for code in codes:
		bit_buf |= (code & 0x1FF) << bit_count
		bit_count += CODE_BITS
		while bit_count >= 8:
			sub.append(bit_buf & 0xFF)
			bit_buf >>= 8
			bit_count -= 8
			if sub.size() == 255:
				blocks.append(255)
				blocks.append_array(sub)
				sub.clear()
	# Bits que sobraram (menos de 8) formam o último byte.
	if bit_count > 0:
		sub.append(bit_buf & 0xFF)
	if sub.size() > 0:
		blocks.append(sub.size())
		blocks.append_array(sub)
	return blocks
