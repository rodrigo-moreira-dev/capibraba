"""gif_to_png.py - Extrai um frame de um GIF e salva como PNG ampliado.

Ferramenta de VERIFICAÇÃO (não faz parte do jogo): o decodificador independente
prova que o GIF é válido, e este script deixa eu OLHAR um frame específico.

Uso:
  python tools/art/gif_to_png.py <in.gif> <out.png> [frame] [zoom]
"""
import struct
import sys

sys.path.insert(0, __file__.rsplit("\\", 1)[0])
from decode_gif import read_subblocks, lzw_decode  # noqa: E402


def parse(path):
    data = open(path, "rb").read()
    w, h, packed, bg, _ = struct.unpack("<HHBBB", data[6:13])
    gct_size = 2 ** ((packed & 0x07) + 1) if packed & 0x80 else 0
    i = 13
    gct = data[i:i + gct_size * 3]
    i += gct_size * 3
    frames = []
    while i < len(data):
        block = data[i]
        if block == 0x3B:
            break
        if block == 0x21:
            label = data[i + 1]
            i += 2
            payload, i = read_subblocks(data, i)
            continue
        if block == 0x2C:
            left, top, iw, ih = struct.unpack("<HHHH", data[i + 1:i + 9])
            lpacked = data[i + 9]
            i += 10
            if lpacked & 0x80:
                i += 3 * (2 ** ((lpacked & 0x07) + 1))
            min_code_size = data[i]
            i += 1
            payload, i = read_subblocks(data, i)
            pixels, ok = lzw_decode(payload, min_code_size, iw * ih)
            if not ok:
                raise ValueError("frame incompleto")
            frames.append((left, top, iw, ih, pixels))
            continue
        raise ValueError("bloco desconhecido 0x%02X" % block)
    return w, h, gct, frames


def write_png(path, w, h, rgb_rows):
    import zlib
    raw = b"".join(b"\x00" + bytes(r) for r in rgb_rows)
    def chunk(tag, payload):
        return (struct.pack(">I", len(payload)) + tag + payload
                + struct.pack(">I", zlib.crc32(tag + payload) & 0xFFFFFFFF))
    png = b"\x89PNG\r\n\x1a\n"
    png += chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0))
    png += chunk(b"IDAT", zlib.compress(raw, 9))
    png += chunk(b"IEND", b"")
    open(path, "wb").write(png)


def main():
    src, dst = sys.argv[1], sys.argv[2]
    frame_i = int(sys.argv[3]) if len(sys.argv) > 3 else 0
    zoom = int(sys.argv[4]) if len(sys.argv) > 4 else 1
    w, h, gct, frames = parse(src)
    left, top, iw, ih, pixels = frames[frame_i]
    # Monta o canvas a partir do indice global (sem transparencia).
    canvas = [[(0, 0, 0)] * w for _ in range(h)]
    for y in range(ih):
        for x in range(iw):
            idx = pixels[y * iw + x]
            o = idx * 3
            canvas[top + y][left + x] = (gct[o], gct[o + 1], gct[o + 2])
    # Amplia por fator inteiro.
    rows = []
    for y in range(h):
        row = []
        for x in range(w):
            row.extend(list(canvas[y][x]) * zoom)
        for _ in range(zoom):
            rows.append(row)
    write_png(dst, w * zoom, h * zoom, rows)
    print("%s frame %d -> %s (%dx%d)" % (src, frame_i, dst, w * zoom, h * zoom))


if __name__ == "__main__":
    main()
