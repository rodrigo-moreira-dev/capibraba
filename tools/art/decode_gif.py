"""decode_gif.py - Decodificador GIF89a independente, só para VALIDAR a saída do
GifWriter.gd. Não faz parte do jogo: é ferramenta de verificação.

Uso:
  python tools/art/decode_gif.py <arquivo.gif>
"""
import struct
import sys


def read_subblocks(data, i):
    out = bytearray()
    while True:
        n = data[i]
        i += 1
        if n == 0:
            return bytes(out), i
        out += data[i:i + n]
        i += n


def lzw_decode(payload, min_code_size, expected):
    clear = 1 << min_code_size
    eoi = clear + 1
    code_size = min_code_size + 1
    table = {i: bytes([i]) for i in range(clear)}
    next_code = eoi + 1
    out = bytearray()
    prev = None
    bitpos = 0
    total_bits = len(payload) * 8
    while bitpos + code_size <= total_bits:
        byte_i = bitpos // 8
        chunk = int.from_bytes(payload[byte_i:byte_i + 3], "little")
        code = (chunk >> (bitpos % 8)) & ((1 << code_size) - 1)
        bitpos += code_size
        if code == clear:
            table = {i: bytes([i]) for i in range(clear)}
            next_code = eoi + 1
            code_size = min_code_size + 1
            prev = None
            continue
        if code == eoi:
            break
        if code in table:
            entry = table[code]
        elif prev is not None and code == next_code:
            entry = prev + prev[:1]
        else:
            raise ValueError("codigo invalido %d (next=%d)" % (code, next_code))
        out += entry
        if prev is not None and next_code < 4096:
            table[next_code] = prev + entry[:1]
            next_code += 1
            # Cresce a largura do codigo como o decoder padrao faz.
            if next_code == (1 << code_size) and code_size < 12:
                code_size += 1
        prev = entry
    return bytes(out), len(out) == expected


def main(path):
    data = open(path, "rb").read()
    if data[:6] not in (b"GIF89a", b"GIF87a"):
        print("FAIL: assinatura invalida: %r" % data[:6])
        return 1
    w, h, packed, bg, aspect = struct.unpack("<HHBBB", data[6:13])
    gct_size = 2 ** ((packed & 0x07) + 1) if packed & 0x80 else 0
    i = 13 + gct_size * 3
    print("GIF %dx%d, gct=%d cores, bg=%d" % (w, h, gct_size, bg))
    frames = 0
    while i < len(data):
        block = data[i]
        if block == 0x3B:
            print("trailer ok")
            break
        if block == 0x21:  # extension
            label = data[i + 1]
            i += 2
            payload, i = read_subblocks(data, i)
            if label == 0xF9:
                flags = payload[0]
                delay = struct.unpack("<H", payload[1:3])[0]
                print("  GCE: delay=%d cs (%.0f ms), disposal=%d" % (
                    delay, delay * 10, (flags >> 2) & 0x07))
            continue
        if block == 0x2C:  # image descriptor
            left, top, iw, ih = struct.unpack("<HHHH", data[i + 1:i + 9])
            lpacked = data[i + 9]
            i += 10
            if lpacked & 0x80:
                i += 3 * (2 ** ((lpacked & 0x07) + 1))
            min_code_size = data[i]
            i += 1
            payload, i = read_subblocks(data, i)
            pixels, ok = lzw_decode(payload, min_code_size, iw * ih)
            frames += 1
            print("  frame %d: %dx%d @ (%d,%d) min_code=%d -> %d pixels %s" % (
                frames, iw, ih, left, top, min_code_size, len(pixels),
                "OK" if ok else "TAMANHO ERRADO"))
            if not ok:
                return 1
            continue
        print("FAIL: bloco desconhecido 0x%02X em %d" % (block, i))
        return 1
    print("frames=%d -> VALIDO" % frames)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1]))
