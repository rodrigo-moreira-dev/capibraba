-- gen_art.lua - Gera a arte protótipo do modo Cinco Elementos no Aseprite.
--
-- Uso:
--   aseprite -b --script tools/art/gen_art.lua
--
-- Saída (tudo em assets/art/):
--   sprites/golem_<elemento>_<frame>.png     (16x16, 2 frames de caminhada)
--   sprites/avatar_<acao>_<frame>.png        (16x16, 4 direções + ações)
--   sprites/orb_<elemento>.png               (8x8, orbe do HUD)
--   sprites/icon_<magia>.png                 (16x16, ícone de magia)
--   tiles/tile_<nome>.png                    (8x8, tileset da arena)
--   river/river_<elemento>_<frame>.png       (8x8, correnteza elemental)
--   river/powerup_<elemento>.png             (16x16, pickup do rio)
--
-- DIRETRIZES DE ARTE (homenagem a pixel art, sem depender só de cor):
--   1. Todo sprite tem CONTORNO escuro de 1px (leitura sobre qualquer fundo).
--   2. Cada elemento tem uma FEATURE DE FORMA própria (chifre/crista/galhada...),
--      então o elemento é identificável em silhueta e em daltonismo.
--   3. A paleta é PICO-8 (16 cores) — o protótipo é fiel ao console.
--   4. Nada de antialiasing: 1 pixel = 1 pixel.

-------------------------------------------------------------------------------
-- PALETA PICO-8 (as 16 cores oficiais)
-------------------------------------------------------------------------------
local C = {
  black      = {  0,   0,   0},
  dark_blue  = { 29,  43,  83},
  dark_purple= {126,  37,  83},
  dark_green = {  0, 135,  81},
  brown      = {171,  82,  54},
  dark_grey  = { 95,  87,  79},
  light_grey = {194, 195, 199},
  white      = {255, 241, 232},
  red        = {255,   0,  77},
  orange     = {255, 163,   0},
  yellow     = {255, 236,  39},
  green      = {  0, 228,  54},
  blue       = { 41, 173, 255},
  lavender   = {131, 118, 156},
  pink       = {255, 119, 168},
  peach      = {255, 204, 170},
}

local function col(t)
  return Color{ r = t[1], g = t[2], b = t[3], a = 255 }
end

local function rgba(hex)
  local r = math.floor(hex / 65536) % 256
  local g = math.floor(hex / 256) % 256
  local b = hex % 256
  return Color{ r = r, g = g, b = b, a = 255 }
end

-------------------------------------------------------------------------------
-- PALETA DOS ELEMENTOS (pastel, alinhada ao jogo; ver scripts/moba/elements.gd)
-------------------------------------------------------------------------------
-- Cada elemento: `mid` (cor do corpo da pedra), `light` (realce), `glow` (olhos/
-- energia). As cores pastel do jogo (A8DFB0 etc.) foram aproximadas para as 16
-- cores do PICO-8 — no protótipo o que vale é a LEITURA, não o hex exato.
local ELEM = {
  wood  = { mid = col(C.dark_green), light = col(C.green),      glow = col(C.yellow) },
  fire  = { mid = col(C.brown),      light = col(C.orange),     glow = col(C.yellow) },
  earth = { mid = col(C.dark_grey),  light = col(C.light_grey), glow = col(C.yellow) },
  metal = { mid = col(C.lavender),   light = col(C.light_grey), glow = col(C.white)  },
  water = { mid = col(C.dark_blue),  light = col(C.blue),       glow = col(C.white)  },
}

local ORDER = { "wood", "fire", "earth", "metal", "water" }

-------------------------------------------------------------------------------
-- helper: constrói um Sprite a partir de um mapa ASCII
-------------------------------------------------------------------------------
-- `rows` é uma lista de strings (cada char = 1 pixel). `keys` mapeia char->cor.
-- '.' é transparente. O mapa PODE ter menos linhas que `h` (o resto fica vazio).
local function from_ascii(rows, keys, w, h)
  local spr = Sprite(w, h, ColorMode.RGB)
  local img = spr.cels[1].image
  for y = 1, math.min(#rows, h) do
    local row = rows[y]
    for x = 1, math.min(#row, w) do
      local ch = row:sub(x, x)
      local c = keys[ch]
      if c then img:putPixel(x - 1, y - 1, c) end
    end
  end
  return spr
end

local function save(spr, path)
  spr:saveAs(path)
  spr:close()
end

-------------------------------------------------------------------------------
-- GOLEMS (16x16, 2 frames de caminhada)
-------------------------------------------------------------------------------
-- Corpo comum (mesma linguagem de forma nos 5: pedra chunky, dois olhos, pernas)
-- e uma FEATURE por elemento no topo/corpo. Legenda dos chars:
--   .  transparente      K  contorno/escuro      M  pedra mid
--   L  pedra light        G  glow (olho/energia)  F  feature (forma do elemento)
local GOLEM_BODY = {
  --         0123456789012345
  [1]  = "................",
  [2]  = "...KKKKKKKK.....",
  [3]  = "..KMMMMMMMMK....",
  [4]  = "..KMGMMMMGMK....",
  [5]  = "..KMMMMMMMMK....",
  [6]  = "..KMMLLLLMMK....",
  [7]  = ".KKMMMMMMMMKK...",
  [8]  = ".KMMMMMMMMMMK...",
  [9]  = ".KMMLLLLLLMMK...",
  [10] = ".KMMMMMMMMMMK...",
  [11] = ".KMMMMMMMMMMK...",
  [12] = "..KMMMMMMMMK....",
  [13] = "..KKMMMMMMKK....",
  [14] = "..KMMKKKKMMK....",
  [15] = "..KMMK..KMMK....",
  [16] = "..KKKK..KKKK....",
}

-- Features de forma: desenhadas POR CIMA do corpo, no topo (linhas 1-3) e no
-- peito. Cada uma é exclusiva do elemento -> identifica sem cor.
local FEATURE = {
  wood = {
    [1] = "....F.....F.....",
    [2] = "...F.F...F.F....",
    [3] = "....F.FFF.F.....",
    [9] = "................",
  },
  fire = {
    [1] = ".......F........",
    [2] = "......FFF.......",
    [3] = ".....F.F.F......",
    [9] = "................",
  },
  earth = {
    [1] = "....FFFFFF......",
    [2] = "................",
    [3] = "................",
    [9] = "................",
  },
  metal = {
    [1] = "........F.......",
    [2] = ".......F........",
    [3] = "......FF........",
    [9] = "................",
  },
  water = {
    [1] = ".......F........",
    [2] = "......FFF.......",
    [3] = ".......F........",
    [9] = ".....FFFFF......",
  },
}

-- Overlay da FEATURE num sprite já construído (usa a cor `glow` do elemento).
local function apply_feature(img, rows, feature_color)
  for y, row in pairs(rows) do
    for x = 1, math.min(#row, 16) do
      if row:sub(x, x) == "F" then
        img:putPixel(x - 1, y - 1, feature_color)
      end
    end
  end
end

local function make_golem(element, frame)
  local e = ELEM[element]
  local keys = {
    K = col(C.black), M = e.mid, L = e.light, G = e.glow, F = e.glow,
  }
  -- Frame 2: a "caminhada" é um bob de 1px nas pernas (lê como peso de pedra).
  local body = {}
  for i = 1, 16 do body[i] = GOLEM_BODY[i] end
  if frame == 2 then
    body[15] = "..KMMK..KMMK...."
    body[16] = "...KKK..KKK....."
  end
  local spr = from_ascii(body, keys, 16, 16)
  local img = spr.cels[1].image
  apply_feature(img, FEATURE[element], e.glow)
  -- Os dois olhos brilham sempre (leitura de "isto está vivo").
  img:putPixel(4, 3, e.glow)
  img:putPixel(9, 3, e.glow)
  save(spr, "C:/workspace/capibraba/assets/art/sprites/golem_"
    .. element .. "_" .. frame .. ".png")
end

-------------------------------------------------------------------------------
-- AVATAR (16x16 capivara): 4 direções x 2 frames + 4 ações
-------------------------------------------------------------------------------
-- Chars: K contorno · M corpo · S sombra · B barriga/pêssego · W olho · E orelha
local AVATAR = {
  down1 = {
    "................",
    "....KKKKKK......",
    "...KMMMMMMK.....",
    "..KMMMMMMMMK....",
    "..KMWMMMMWMK....",
    "..KMMMMMMMMK....",
    "..KMMBBBBMMK....",
    "..KMMBBBBMMK....",
    "...KMMMMMMK.....",
    "...KMMMMMMK.....",
    "..KKMMMMMMKK....",
    "..KMMMMMMMMK....",
    "..KMMMMMMMMK....",
    "...KKMMMMKK.....",
    "....KKKKKK......",
    "................",
  },
  up1 = {
    "................",
    "....KKKKKK......",
    "...KMMMMMMK.....",
    "..KMMMMMMMMK....",
    "..KMMMMMMMMK....",
    "..KMMMMMMMMK....",
    "..KMMSSSSMMK....",
    "..KMMSSSSMMK....",
    "...KMMMMMMK.....",
    "...KMMMMMMK.....",
    "..KKMMMMMMKK....",
    "..KMMMMMMMMK....",
    "..KMMMMMMMMK....",
    "...KKMMMMKK.....",
    "....KKKKKK......",
    "................",
  },
  side1 = {
    "................",
    "...KKKKKK.......",
    "..KMMMMMMK......",
    ".KMMMMMMMMK.....",
    ".KMWMMMMMMK.....",
    ".KMMMMMMMMK.....",
    ".KMMBBBBMMK.....",
    ".KMMBBBBMMK.....",
    "..KMMMMMMK......",
    "..KMMMMMMK......",
    ".KKMMMMMMKK.....",
    ".KMMMMMMMMK.....",
    ".KMMMMMMMMK.....",
    "..KKMMMMKK......",
    "...KKKKKK.......",
    "................",
  },
  punch = {
    "................",
    "....KKKKKK......",
    "...KMMMMMMK.....",
    "..KMMMMMMMMK....",
    "..KMWMMMMWMK....",
    "..KMMMMMMMMKKK..",
    "..KMMBBBBMMKMMK.",
    "..KMMBBBBMMKKKK.",
    "...KMMMMMMK.....",
    "...KMMMMMMK.....",
    "..KKMMMMMMKK....",
    "..KMMMMMMMMK....",
    "..KMMMMMMMMK....",
    "...KKMMMMKK.....",
    "....KKKKKK......",
    "................",
  },
  guard = {
    "................",
    "....KKKKKK......",
    "...KMMMMMMK.....",
    "..KMMMMMMMMK....",
    "..KMWMMMMWMK....",
    "..KMMMMMMMMK....",
    "..KMMBBBBMMK....",
    "..KMMBBBBMMK....",
    "...KMMMMMMK.....",
    "...KMMMMMMK.....",
    "..KKMMMMMMKK....",
    "..KMMMMMMMMK....",
    "..KMMMMMMMMK....",
    "...KKMMMMKK.....",
    "....KKKKKK......",
    "................",
  },
  hurt = {
    "................",
    "....KKKKKK......",
    "...KMMMMMMK.....",
    "..KMMMMMMMMK....",
    "..KMKMMMMKMK....",
    "..KMMMMMMMMK....",
    "..KMMBBBBMMK....",
    "..KMMMMMMMMK....",
    "...KMMMMMMK.....",
    "...KMMMMMMK.....",
    "..KKMMMMMMKK....",
    "..KMMMMMMMMK....",
    "..KMMMMMMMMK....",
    "...KKMMMMKK.....",
    "....KKKKKK......",
    "................",
  },
}

local function make_avatar(name, rows, body_tint)
  local keys = {
    K = col(C.black),
    M = body_tint or col(C.brown),
    S = col(C.dark_grey),
    B = col(C.peach),
    W = col(C.white),
  }
  local spr = from_ascii(rows, keys, 16, 16)
  save(spr, "C:/workspace/capibraba/assets/art/sprites/avatar_" .. name .. ".png")
end

-------------------------------------------------------------------------------
-- ORBS (8x8) e ÍCONES DE MAGIA (16x16)
-------------------------------------------------------------------------------
local function make_orb(element)
  local e = ELEM[element]
  local rows = {
    "..KKKK..",
    ".KLLLLK.",
    "KLGGGGLK",
    "KLGGGGLK",
    "KLGGGGLK",
    "KLGGGGLK",
    ".KLLLLK.",
    "..KKKK..",
  }
  local spr = from_ascii(rows, { K = col(C.black), L = e.mid, G = e.light }, 8, 8)
  save(spr, "C:/workspace/capibraba/assets/art/sprites/orb_" .. element .. ".png")
end

-- Ícone de magia: moldura octogonal (selo) + núcleo na cor do elemento primário.
-- A FORMA é sempre a mesma (é um selo); a distinção vem do glifo desenhado por
-- cima no jogo (HanziGlyph) — por isso o ícone é deliberadamente simples.
local function make_icon(spell_id, element)
  local e = ELEM[element]
  local rows = {
    "....KKKKKKKK....",
    "..KKLLLLLLLLKK..",
    ".KLLMMMMMMMMLLK.",
    ".KLMMGGGGGGMMLK.",
    "KLMGGGGGGGGGMLK.",
    "KLMGGGGGGGGGMLK.",
    "KLMGGGGGGGGGMLK.",
    "KLMGGGGGGGGGMLK.",
    "KLMGGGGGGGGGMLK.",
    "KLMGGGGGGGGGMLK.",
    ".KLMMGGGGGGMMLK.",
    ".KLLMMMMMMMMLLK.",
    "..KKLLLLLLLLKK..",
    "....KKKKKKKK....",
    "................",
    "................",
  }
  local spr = from_ascii(rows, { K = col(C.black), L = e.mid, M = e.light, G = col(C.dark_blue) }, 16, 16)
  local img = spr.cels[1].image
  -- Núcleo com a cor de energia do elemento (a leitura forte do ícone).
  for y = 4, 10 do
    for x = 5, 11 do
      img:putPixel(x - 1, y - 1, e.glow)
    end
  end
  save(spr, "C:/workspace/capibraba/assets/art/sprites/icon_" .. spell_id .. ".png")
end

-------------------------------------------------------------------------------
-- TILES (8x8) - tileset da arena
-------------------------------------------------------------------------------
local TILES = {
  -- chão da lane: terra batida com grão
  ground = {
    rows = {
      "KKKKKKKK",
      "KmMmmMMm",
      "MMmMMmmM",
      "mmMMmMMm",
      "MmMMmmMM",
      "mmmMMMmM",
      "MMmmMMmm",
      "KKKKKKKK",
    },
    keys = { K = col(C.black), m = col(C.brown), M = col(C.dark_grey) },
  },
  -- mato: copa pastosa com dithering de 2 tons
  brush = {
    rows = {
      "KKKKKKKK",
      "KgGgGgGg",
      "GGgGGgGG",
      "gGgGgGgG",
      "GGgGGgGG",
      "gGgGgGgG",
      "GGgGGgGG",
      "KKKKKKKK",
    },
    keys = { K = col(C.black), g = col(C.dark_green), G = col(C.green) },
  },
  -- leito seco do rio (por onde a água passa)
  riverbed = {
    rows = {
      "KKKKKKKK",
      "KsSssSSs",
      "SSsSSssS",
      "ssSSsSSs",
      "SsSSssSS",
      "sssSSSsS",
      "SSssSSss",
      "KKKKKKKK",
    },
    keys = { K = col(C.black), s = col(C.dark_grey), S = col(C.light_grey) },
  },
  -- base do time A (pedra clara)
  base_a = {
    rows = {
      "KKKKKKKK",
      "KSSSSSSK",
      "KSLSSLSK",
      "KSSSSSSK",
      "KSLSSLSK",
      "KSSSSSSK",
      "KSLSSLSK",
      "KKKKKKKK",
    },
    keys = { K = col(C.black), S = col(C.dark_grey), L = col(C.light_grey) },
  },
  -- base do time B (pedra arroxeada)
  base_b = {
    rows = {
      "KKKKKKKK",
      "KVVVVVVK",
      "KVL VVLK",
      "KVVVVVVK",
      "KVL VVLK",
      "KVVVVVVK",
      "KVL VVLK",
      "KKKKKKKK",
    },
    keys = { K = col(C.black), V = col(C.lavender), L = col(C.light_grey) },
  },
  -- muro/obstáculo: alvenaria
  wall = {
    rows = {
      "KKKKKKKK",
      "KLLLLLLK",
      "KLLKLLLK",
      "KLLLLLLK",
      "KKKKKKKK",
      "KLLLKLLK",
      "KLLLLLLK",
      "KKKKKKKK",
    },
    keys = { K = col(C.black), L = col(C.light_grey) },
  },
}

-------------------------------------------------------------------------------
-- RIO ELEMENTAL (8x8, 2 frames de correnteza) e POWER-UP
-------------------------------------------------------------------------------
local function make_river(element, frame)
  local e = ELEM[element]
  local base = {
    "KmmmmmmK",
    "mMMmmmmM",
    "mmMMmmmm",
    "MmmmMMmm",
    "mmMmmmMM",
    "mmmMmmmm",
    "MmmmmmMm",
    "KmmmmmmK",
  }
  -- Frame 2: desloca a onda 1px para a esquerda (lê como correnteza).
  if frame == 2 then
    base = {
      "KmmmmmmK",
      "MmmmmmMm",
      "mmmmMMmm",
      "mmmMmmmM",
      "mmMmmmMM",
      "mmmMmmmm",
      "Mmmmmmmm",
      "KmmmmmmK",
    }
  end
  local spr = from_ascii(base, { K = col(C.black), m = e.mid, M = e.light }, 8, 8)
  save(spr, "C:/workspace/capibraba/assets/art/river/river_" .. element .. "_" .. frame .. ".png")
end

local function make_powerup(element)
  local e = ELEM[element]
  local rows = {
    "................",
    "......KKK.......",
    ".....KLLLK......",
    "....KLLLLLK.....",
    "...KLLGGGLLK....",
    "..KLLGGGGGLLK...",
    "..KLGGGGGGGLK...",
    "..KLGGGGGGGLK...",
    "..KLGGGGGGGLK...",
    "..KLGGGGGGGLK...",
    "..KLLGGGGGLLK...",
    "...KLLGGGLLK....",
    "....KLLLLLK.....",
    ".....KLLLK......",
    "......KKK.......",
    "................",
  }
  local spr = from_ascii(rows, { K = col(C.black), L = e.mid, G = e.light }, 16, 16)
  save(spr, "C:/workspace/capibraba/assets/art/river/powerup_" .. element .. ".png")
end

-------------------------------------------------------------------------------
-- GERAÇÃO
-------------------------------------------------------------------------------
local dirs = {
  "C:/workspace/capibraba/assets/art",
  "C:/workspace/capibraba/assets/art/sprites",
  "C:/workspace/capibraba/assets/art/tiles",
  "C:/workspace/capibraba/assets/art/river",
}
for _, d in ipairs(dirs) do
  if app.fs then app.fs.makeAllDirectories(d) end
end

local count = 0
local function bump() count = count + 1 end

-- Golems: 5 elementos x 2 frames
for _, element in ipairs(ORDER) do
  for frame = 1, 2 do
    make_golem(element, frame); bump()
  end
end

-- Avatar: 4 direções x 2 frames + 4 ações
for _, name in ipairs({ "down", "up", "side" }) do
  make_avatar(name .. "1", AVATAR[name .. "1"]); bump()
  make_avatar(name .. "2", AVATAR[name .. "1"]); bump()  -- frame 2 = bob no jogo
end
make_avatar("punch", AVATAR.punch); bump()
make_avatar("guard", AVATAR.guard); bump()
make_avatar("hurt", AVATAR.hurt); bump()

-- Orbs + ícones de magia
for _, element in ipairs(ORDER) do
  make_orb(element); bump()
end

-- Rios + power-ups
for _, element in ipairs(ORDER) do
  make_river(element, 1); bump()
  make_river(element, 2); bump()
  make_powerup(element); bump()
end

-- Tiles
for name, def in pairs(TILES) do
  local spr = from_ascii(def.rows, def.keys, 8, 8)
  save(spr, "C:/workspace/capibraba/assets/art/tiles/tile_" .. name .. ".png")
  bump()
end

print("=== ASEPRITE: " .. count .. " PNGs gerados ===")
