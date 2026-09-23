# Arte — Protótipo PICO-8 do Cinco Elementos

> **Escopo:** arte protótipo do minigame `五 · Cinco Elementos`, no estilo e nas
> limitações do PICO-8 (128×128, paleta de 16 cores, tiles de 8px), rodando no
> Godot. Isto **não** é um cartucho PICO-8: é uma fatia visual do MOBA que já
> existe, para provar a direção de arte e a legibilidade.
>
> Documentos irmãos: `docs/cinco_elementos.md` (design do modo),
> `docs/design_invariants.md` (invariantes não-negociáveis).

---

## 1. Decisões travadas (e por quê)

| Decisão | Escolha | Motivo |
|---|---|---|
| O que é "PICO-8" | **Estética + limitações, rodando no Godot** | Permite ao agente **rodar e verificar** o resultado. Um cartucho real não teria como ser executado (PICO-8 não está instalado). |
| Relação com o MOBA | **Protótipo visual do mesmo modo** | As regras já validadas (10 magias, golems, rio) ganham arte de verdade. |
| Papel do Aseprite | **Geração via script → PNG** | CLI verificada na máquina (`Aseprite 1.3.18.5`); os `.aseprite` ficam editáveis à mão. |
| Hanzi | **Rasterizado da fonte do sistema** | O traço autoral de 20+ glifos à mão custaria caro; o rasterizado já lê bem a 16/24px. |
| Entrega | **Folha de contato PNG + GIFs animados** | O agente não "vê" imagens: quem julga é você. A folha dá o veredito em 5 segundos. |
| No jogo | Arena nova `moba_pico8_arena.tscn` | O MOBA atual continua intacto (ver §7 — ainda não construída). |

---

## 2. Pipeline (tudo verificado nesta máquina)

```
tools/art/gen_hanzi_png.gd   Godot   → assets/art/hanzi/*.png      (69 glifos)
tools/art/gen_art.lua        Aseprite → assets/art/{sprites,tiles,river}/*.png (45)
tools/art/gen_contact_sheet.gd Godot → assets/art/preview/folha_de_contato.png
tools/art/gen_gifs.gd        Godot   → assets/art/preview/anim_*.gif
tools/art/decode_gif.py      Python  → valida os GIFs (decodificador independente)
```

### Comandos

```bash
GODOT="C:/Program Files (x86)/Steam/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe"
ASE="C:/Program Files (x86)/Steam/steamapps/common/Aseprite/Aseprite.exe"

"$GODOT" --headless --path . --script res://tools/art/gen_hanzi_png.gd
"$ASE" -b --script tools/art/gen_art.lua
"$GODOT" --headless --path . --script res://tools/art/gen_contact_sheet.gd
"$GODOT" --headless --path . --script res://tools/art/gen_gifs.gd
python tools/art/decode_gif.py assets/art/preview/anim_golems.gif   # validação
python tools/art/gif_to_png.py assets/art/preview/anim_golems.gif out.png 0 6
```

> **Aseprite pela Steam:** a CLI só funciona com o Steam aberto (licença). Se
> falhar, gere o resto e edite a arte à mão nos `.aseprite`.

---

## 3. Inventário da arte

| Pasta | Conteúdo | Qtd |
|---|---|---|
| `assets/art/hanzi/` | Glifos em 8, 16 e 24px (23 glifos × 3 escalas) | 69 |
| `assets/art/sprites/` | 5 golems × 2 frames, avatar (4 direções + ações), 5 orbs | 24 |
| `assets/art/tiles/` | Tileset 8px: chão, mato, leito do rio, base A/B, muro | 6 |
| `assets/art/river/` | 5 rios × 2 frames de correnteza + 5 power-ups | 15 |
| `assets/art/preview/` | Folha de contato + 3 GIFs animados | 4 |

### Glifos disponíveis (os 23)

- **Elementos:** 木 火 土 金 水
- **Identidade do jogo:** 五 道 器 式 令 河 生 克
- **Magias (as 10 emoções):** 喜 苦 怒 悲 恋 冷 妒 望 执 柔

---

## 4. Direção de arte — as três regras

1. **Contorno escuro de 1px em tudo.** É o que faz o sprite ler sobre qualquer
   fundo (lane, mato, rio) — e é a assinatura de pixel art de verdade.
2. **O elemento tem FORMA, não só cor.** Cada golem carrega uma feature própria
   (galhada, crista de chama, cabeça-meseta, chifre, barbatana). Isso satisfaz a
   invariante de acessibilidade **C3**: o elemento é identificável em silhueta e
   em daltonismo. O glifo por cima do golem reforça.
3. **Paleta PICO-8 (16 cores), zero antialiasing.** 1 pixel = 1 pixel; ampliação
   só por fator inteiro com `INTERPOLATE_NEAREST`.

### Limitações conhecidas (honestas)

- **Hanzi a 8px é apertado.** Chinês tem muitos traços para 8×8; 木 火 土 水 leem,
  金 fica denso. **Trate 16px como o piso prático** para glifos e use 8px só em
  ícone com contexto (cor + forma ao lado).
- **As direções do avatar são quase idênticas** (a capivara é um bloco); sem
  sombreamento direcional elas não distinguem bem. Precisa de 1 passe a mais.
- **Os golems compartilham o corpo.** A diferença é a feature + a cor. Funciona,
  mas o design ambicioso (`docs/cinco_elementos.md` §2) pede silhuetas distintas.
- **Os GIFs usam LZW literal** (não comprimem): ~90 KB por 20 frames. É ferramenta
  de inspeção, não asset de produção.

---

## 5. Duas armadilhas que custaram caro (documentadas para não repetir)

### 5.1 `Image.blit_rect` NÃO compõe — ele abre buraco

`blit_rect` **copia** os pixels, inclusive os transparentes. Desenhar um sprite com
áreas transparentes com ele deixa **alfa 0** no destino. Visualizadores de imagem
desenham transparência sobre **branco**, então a folha parecia cheia de retângulos
brancos quando estava **vazada**.

**Correção:** usar `blend_rect` (compõe com alfa) e **achatar** o resultado no fim
(`ContactSheet.flatten`). Ver `tools/art/contact_sheet.gd`.

### 5.2 O LZW do GIF cresce a largura do código

Emitir literais de 9 bits para sempre **dessincroniza** o decoder: por volta do
510º código ele já está lendo 10 bits. O erro que aparece é
`código inválido 543`. **Correção:** emitir um CLEAR (256) a cada **250** literais
— o decoder zera a tabela e volta para 9 bits. O número é 250 (e não 500) porque o
decoder cria **uma entrada a mais** que o encoder por rodada (off-by-one).

Ver `tools/art/gif_writer.gd`. **Validado** por decodificador independente
(`tools/art/decode_gif.py`), que confere cada frame pixel a pixel.

---

## 6. Como julgar a arte

1. Abra `assets/art/preview/folha_de_contato.png` — tudo junto, ampliado.
2. Abra os GIFs (`anim_golems.gif`, `anim_rio.gif`, `anim_avatar.gif`) — movimento.
3. Se algo estiver errado, aponte o item ("o golem de metal não lê") e eu corrijo
   no `gen_art.lua` + regenero. **A arte é gerada por código**: mudar é barato.

---

## 7. Próximos passos

| Passo | Estado |
|---|---|
| Glifos rasterizados em 3 escalas | ✅ feito |
| Golems, avatar, tiles, rio, orbs, ícones | ✅ feito |
| Folha de contato + GIFs validados | ✅ feito |
| **Arena jogável `moba_pico8_arena.tscn`** | ✅ **feito** (ver §8) |
| Silhuetas distintas por golem | ⬜ pendente (o design pede) |
| Passe de sombreamento direcional no avatar | ⬜ pendente |
| Fonte `.ttf` pixel-art embutida | ⬜ substituiria a rasterização do sistema (remove a dependência de fonte do SO) |
| Viewport 128×128 com `stretch` inteiro | ⬜ pendente (ver §8.3) |

---

## 8. O protótipo jogável

### 8.1 Como jogar

No editor: **Play** → menu → **五 · Protótipo PICO-8** → *Iniciar Jogo*.
Controles idênticos ao modo original: `1..5` orbs · `Q` conjurar · `F` invocar ·
`E` soco · `Ctrl` guarda · `Shift` dash.

### 8.2 Como a arte entra no jogo (e por que assim)

| Peça | Onde | Como |
|---|---|---|
| Porta única da arte | `scripts/arena/moba_sprite_bank.gd` | Carrega e cacheia os PNGs; devolve `null` se ausentes |
| Arena | `scenes/levels/moba_pico8_arena.tscn` | **GERADA** por `tools/art/gen_pico8_arena.gd` |
| Avatar | `moba_player.gd` → `_apply_avatar_art()` | Troca o sprite procedural; 4 direções + ações |
| Golem | `golem.gd` → `_apply_art_sprite()` | Troca o sprite; 2 frames de caminhada por tempo |
| Rio | `element_river.gd` → `_animate_water()` | Tiles do Aseprite, 2 frames de correnteza |
| Power-up | `river_powerup.gd` → `_build_visual()` | Usa o PNG; cai no losango procedural se faltar |

**Decisão de arquitetura: `art_mode` é OPT-IN.** As arenas antigas
(`moba_arena.tscn`) continuam exatamente como estavam, com a arte procedural. A
arte do Aseprite é ligada por `art_mode = true` no gerente e no rio, e pela cena
do jogador. Isso significou **risco zero de regressão** no que já estava validado —
e é o motivo de as 3 suítes continuarem verdes.

### 8.3 O que NÃO é pixel-perfect (dívida consciente)

A arena roda no **mesmo espaço de mundo** do modo original (lane de 560×160),
com a arte ampliada por `art_scale = 1.6`. Consequências:

- O sprite de 16px vira ~26px de tela, mas o **colisor continua 16×16**. Nada
  quebra (o colisor é o chão da verdade), mas o sprite é ligeiramente maior que a
  hitbox — visível em combate muito próximo.
- O **espaço de design PICO-8 (128×128)** ainda não é o espaço de mundo. Fazer
  isso de verdade exige: viewport 128×128 + `stretch/mode = viewport` +
  `aspect = keep` + reescalar toda a geometria da arena ÷4 e as velocidades.
  **Não foi feito nesta fatia** porque mudaria o balanceamento já calibrado.

### 8.4 Verificação (o que os testes provam)

```bash
GODOT="C:/Program Files (x86)/Steam/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe"

# 1) A arte existe, a arena carrega, tem 350 tiles e art_mode ligado
"$GODOT" --headless --path . --script res://tests/netcode/validate_pico8_arena.gd

# 2) A MESMA suíte de runtime contra a arena PICO-8 (49 checagens)
DSH_MOBA_ARENA=res://scenes/levels/moba_pico8_arena.tscn \
  "$GODOT" --headless --path . --scene res://tests/netcode/moba_smoke_test.tscn
```

O smoke test confere explicitamente que o avatar/golem/rio estão usando texturas
do Aseprite **e com filtro NEAREST** — sem isso, a arena "PICO-8" poderia estar
rodando com a arte procedural e ninguém notaria.

> ⚠️ **Pré-requisito:** os PNGs precisam estar IMPORTADOS pelo Godot
> (`--import`) antes de rodar. Arquivos PNG gerados por ferramenta externa não são
> reconhecidos como `Texture2D` até o importador rodar — o sintoma é
> `No loader found for resource: ...tile_ground.png`.
