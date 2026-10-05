# Prompt — Minigame 「六 · Hexpunch」

> **O que é este arquivo.** Duas partes:
> - **Parte 0** — o veredito de direção de arte, com as evidências levantadas
>   nesta máquina e o spike que o comprova (`tools/art/gen_hex_spike.gd`).
> - **Parte 1** — o prompt pronto para colar em outra LLM (com acesso a este
>   repositório) criar o minigame. Começa em `▼▼▼ COPIE DAQUI ▼▼▼`.

---

# Parte 0 — Veredito de direção de arte

## 0.1 A pergunta

> "Diagrama hexagonal em pixel art" **ou** "modelos 3D + shaders para efeito de
> pixel art"? Qual direção conseguimos produzir **melhor e com mais qualidade**,
> aqui, agora?

## 0.2 Evidência levantada (nesta máquina, neste repositório)

| Fato verificado | Comando / arquivo | Resultado |
|---|---|---|
| Godot disponível | `C:\Program Files (x86)\Steam\...\godot.windows.opt.tools.64.exe` | ✅ **4.7.2.stable.steam** |
| Aseprite disponível | `C:\Program Files (x86)\Steam\...\Aseprite.exe` | ✅ 1.3.18.5 (já documentado em `docs/arte_prototipo_pico8.md`) |
| Modelador 3D disponível | `Test-Path "C:\Program Files\Blender Foundation"`, `Get-Command blender` | ❌ **ausente** |
| Shaders no projeto | `glob **/*.gdshader` | ❌ **zero** |
| Malhas/modelos 3D no projeto | `glob **/*.{glb,gltf,obj,fbx,blend}` | ❌ **zero** (todo o 3D é primitiva procedural) |
| Pipeline de arte pixel existente | `assets/art/` + `tools/art/` | ✅ **100+ PNGs** gerados por código (`gen_hanzi_png.gd`, `NinjaArt`, `HanziGlyph`) e por Aseprite (`gen_art.lua`), com **folha de contato + GIF + decodificador independente de GIF** |
| Verificação de arte sem GPU | `gen_hex_spike.gd` no mesmo run | ✅ pixel art = dados de `Image` na CPU → **testável em headless**; 3D exige GPU e neste run **`RenderingDevice == null`** (o renderizador é dummy) |

## 0.3 O spike que comprova o caminho 2D

`tools/art/gen_hex_spike.gd` (headless, sem GPU) gerou a folha de contato
`assets/art/preview/hex_spike_folha.png` e as ampliações
`hex_spike_arena3x.png` / `hex_spike_peoes4x.png`, com estas checagens:

```
[OK] round-trip pixel<->hex (raio 6, 127 células): 0 divergências
[OK] simetria D2 do tile: espelho X 0, espelho Y 0 divergências (área 224 px²)
[OK] excentricidade da rede: 0.7782% (|A|=16,00 · |B|=16,12)
[OK] emblemas: 6/6 com a ordem declarada (6,6,6,3,2,2)
[OK] peões: D2 exata em 12/12 sprites (6 símbolos x 16x20 e 24x30)
[OK] silhuetas distintas (C3): menor diferença entre dois peões = 224 px
[OK] tiling: 37 células, 224 amostras cada (ideal 224 = det) — sem furos nem sobreposição
[i] contraste jogador 1: cru 2.10:1 → erguido 5.23:1 (PRECISA erguer valor)
[OK] contraste: 1/6 cores cruas abaixo de 3:1 (o marrom) — preenchimento erguido resolve
[i] headless: display=headless, adapter='', RenderingDevice=nulo (sem GPU)
```

Achados que **entram como requisito** no prompt:

1. **A rede hexagonal com centros inteiros é exata.** Lattice `A=(16,0)`,
   `B=(8,14)`: 224 px² por hexágono, tiling sem furo nem sobreposição
   (atribuição de Voronoi por vizinho mais próximo), `pixel→hex` por
   arredondamento de cubo sem erro em 127 células.
2. **Simetria verificável**: o tile tem D2 **exata** (espelho X e Y) e D6 a
   0,78% de excentricidade; emblemas construídos como **órbitas de células** têm
   a ordem de simetria declarada (6, 3 ou 2) — provado por igualdade de conjunto.
3. **Peões (pixel art dentro do hexágono) com D2 exata**: o símbolo é autorado na
   metade direita e espelhado; bisel radial + núcleo claro dão leitura sem
   quebrar a simetria. Legível a 16×20 e 24×30.
4. **O "fractal" tem escala**: no peão de 16px cabe **um** símbolo geométrico; a
   simbologia fractal de verdade vive no **emblema/mandala** (células + regra de
   Sierpinski hexagonal, raio 8), que a folha mostra com qualidade.
5. **Hierarquia de contraste é obrigatória**: com células de tabuleiro claras, o
   peão e a bola se perdem no mosaico; com o tabuleiro quase monocromático
   escuro (`#1F1A17`..`#2E2722`, só o contorno de 1px desenhando o diagrama) e a
   borda com anel interno ember, tudo lê de relance.
6. **Acessibilidade medida**: o marrom de jogador `(0.40,0.24,0.12)` tem
   contraste **2,10:1** contra o fundo (`#140A08`) — reprova o 3:1 da WCAG para
   elementos gráficos. Erguer o preenchimento em valor (`lerp(branco, 0.34)`)
   leva a 5,23:1 **sem trocar a matiz**. As outras cinco cores já passam
   (3,22..7,55).

## 0.4 Comparação e decisão

| Critério | **A) Diagrama hexagonal em pixel art 2D** (procedural + Aseprite opcional) | **B) Modelos 3D + shader de pixel art** |
|---|---|---|
| Ferramenta presente | ✅ Godot 4.7 + Aseprite | ❌ sem modelador, sem shader |
| Base reaproveitável | ✅ `NinjaArt`, `HanziGlyph`, `moba_sprite_bank`, folha de contato, GIF | ❌ nada (0 malhas, 0 shaders) |
| Verificável em headless/CI | ✅ a arte é `Image` na CPU; simetria/contraste/tiling testados pixel a pixel | ❌ depende de GPU; neste run `RenderingDevice == null` |
| Custo de iterar | ✅ segundos (regerar PNG) | ❌ modelar/UV/rig + calibrar shader, às cegas |
| Alinhamento com a mecânica | ✅ grade, arte e regra compartilham **a mesma matemática** (erro zero) | ⚠️ snapping de vértice/UV afim: jitter que quebra a leitura a 16px |
| Simetria fractal | ✅ órbitas de células = 6-fold exata, provada | ⚠️ rotação 3D + posterize: aproximada, difícil de provar |
| Qualidade alcançável **hoje** | ✅ alta e coerente (ver `hex_spike_arena3x.png`) | ⚠️ potencial alto, **mas não nesta máquina** |
| Risco | ✅ baixo | ❌ alto |

**Decisão: A.** O protótipo é **pixel art 2D gerada por código**, com a
geometria da grade como sistema único (arte e regra no mesmo `HexGrid`).

**Caminho B não é proibido para sempre — é proibido agora.** Se o jogo pedir
profundidade depois, o caminho barato é *trocar o renderizador, não a arte*:
a mesma pixel art vira textura de quad em cena 3D com câmera ortográfica. Isso
só faz sentido **depois** do protótipo validar as mecânicas — e continua exigindo
GPU para verificar, então continua sendo um passo humano, não de agente.

---

# Parte 1 — O PROMPT

▼▼▼ COPIE DAQUI ▼▼▼

## Papel

Você é um desenvolvedor sênior de jogos em **Godot 4.7 / GDScript** trabalhando
no repositório **Capibraba** (arena multiplayer 3D/2D, **servidor autoritativo**,
comentários e UI em **português do Brasil**).

Sua tarefa: **entregar um protótipo jogável completo** do novo minigame
**「六 · Hexpunch」** (`id = "hexpunch"`), seguindo os padrões já existentes no
repositório. Não é um documento de design: é código rodando, com testes rodados e
saída colada.

Pitch em uma frase: *dois a quatro peões hexagonais se movem aos saltos por uma
ilha de hexágonos, conjuram hellballs que crescem enquanto o botão está preso e
as rebatem com o punho no tempo exato do parry — quem não apara, cai no abismo.*

## 1. Leia antes de escrever qualquer linha (nesta ordem)

| # | O que ler | Por quê |
|---|---|---|
| 1 | `AGENTS.md` | convenções, paleta funcional, game feel, ações básicas, arquivos-chave |
| 2 | `docs/design_invariants.md` | invariantes **C1–C5, G1–G6, I1–I3, N1–N4** — é o checklist de aceite |
| 3 | `docs/ninjas.md` + `scripts/ninja/*.gd` + `scenes/levels/ninja_arena.tscn` | **o molde exato**: minigame 2D autocontido, pixel art procedural, host autoritativo, bots, arena gerada por código, testes próprios |
| 4 | `scripts/ninja/ninja_art.gd`, `scripts/ninja/ninja_level.gd` | arte por mapas de caracteres + contorno automático; arena com câmera de zoom inteiro |
| 5 | `tools/art/gen_hex_spike.gd` + `assets/art/preview/hex_spike_*.png` | **a arte hexagonal já provada nesta máquina**: reaproveite a matemática |
| 6 | `docs/gamefeel/01_animation_principles.md`, `04_feedback_specs.md`, `05_color_palette.md`, `07_hellball_application.md`, `docs/design_refs/pixel-art-topdown.md` | game feel, feedback por ação, cor como linguagem, escala de pixel art |
| 7 | `tools/art/contact_sheet.gd`, `gif_writer.gd`, `gen_gifs.gd` | como gerar as prévias que **o humano** vai julgar |
| 8 | `tools/test/ninja_mechanics.gd`, `tools/test/ninja_net.gd`, `tests/netcode/validate_scripts.gd` | formato dos testes e do runner de parse |
| 9 | `scripts/network/session.gd`, `scripts/ui/lobby.gd`, `scripts/ui/mode_select.gd`, `scripts/ui/hud.gd` | integração de um modo novo (opt-in) e HUD compartilhado (grupo `"hud"`) |

Regra de ouro: **antes de inventar um padrão, procure um igual no repo.** Se
existir, siga-o; se não existir, documente a decisão.

## 2. Direção de arte — DECIDIDA, não reabra

**「Diagrama Hexagonal」**: pixel art 2D **gerada por código**, minimalista,
geometricamente simétrica, com simbologia fractal. Nada de 3D, nada de shader,
nada de asset de terceiros. (Aseprite continua disponível como 2ª passada
opcional, mas **o protótipo tem de ficar bom só com arte procedural**.)

### 2.1 Regras de ouro da arte

1. **1px de contorno escuro** (`#0A0706`, não preto puro) em tudo: peão, bola,
   célula. É o que faz o sprite ler sobre qualquer fundo.
2. **Paleta funcional do repo** (AGENTS.md §9), sem inventar significado de cor.
   Nunca deixar o significado depender **só** de cor: pareie com **forma** (C3).
3. Zero antialiasing; ampliação só por **fator inteiro**;
   `TEXTURE_FILTER_NEAREST`; `snap_2d_transforms_to_pixel`.
4. **Hierarquia de contraste**: tabuleiro escuro e quase monocromático, atores
   claros. Se o tabuleiro competir com o peão, o jogo não lê.
5. **Preenchimento erguido em valor**: `_lift(cor) = cor.lerp(Color.WHITE, 0.34)`
   é **obrigatório** para o corpo do peão — o marrom do jogador 1 tem contraste
   2,10:1 contra o fundo e reprova 3:1 (WCAG para gráfico). Teste isso.

### 2.2 A grade (uma única fonte de verdade)

```gdscript
# Lattice pointy-top com CENTROS INTEIROS — provado no spike (224 px²/hex, tiling exato)
const A := Vector2i(16, 0)   # |A| = 16,00
const B := Vector2i(8, 14)   # |B| = 16,12  (excentricidade 0,78%)

pixel(c)     = c.x * A + c.y * B                  # axial → pixel (inteiro)
axial(p)     = ((p.x - B.x * r) / A.x, p.y / B.y) # pixel → axial fracionário (r = p.y / B.y)
hex(p)       = cube_round(axial(p))               # vizinho mais próximo (Voronoi)
dist(a, b)   = (|dq| + |dr| + |dq + dr|) / 2
rot60(q, r)  = (-r, q + r)                        # 6 aplicações = identidade
flower(n)    = todas as células com dist(c, 0) <= n
ring(n)      = todas as células com dist(c, 0) == n
```

- **Tabuleiro**: ilha hexagonal **raio 5 = 91 hexágonos**. Mundo `320×184`,
  câmera fixa mostrando `320×180` (mesmo padrão de `ninja_level.gd`), zoom
  inteiro, centro do tabuleiro em `(160, 92)`.
- Todo movimento, alcance, explosão e empurrão é contado **em hexágonos**.
- **Nenhum `randf()` em regra de combate**: derivação determinística de
  `(tick, peer_id, hex)` (mesma exigência da "direção determinística" do repo).

### 2.3 Peão (identidade)

- Sprite **16×20** dentro do hexágono (variante **24×30** para HUD/lobby).
- **D2 exata por construção**: autorize o símbolo só na metade direita e espelhe.
  Eixos de corte invariantes sob os dois espelhos da rede:
  vertical `|2q + r|`, horizontal `|r|`.
- Bisel radial (borda escurecida, `dist > 0.40`) + núcleo claro (`dist < 0.14`):
  dá volume **sem** quebrar a simetria.
- **6 símbolos com massa de tinta parecida** (a silhueta é a identidade — C3):
  `Disco` (cheio), `Anel` (vazado), `Fenda-V`, `Fenda-H`, `Cruz`, `Losango`.
  Evite o "ponto puro" (tinta fraca demais, lê como hexágono vazio).
- Cada jogador = **símbolo + cor de jogador** (as 6 do AGENTS.md, erguidas em
  valor). Nunca só cor.

### 2.4 Tabuleiro (o diagrama)

- Rampa de 5–6 valores quase monocromáticos: `#1F1A17` … `#2E2722`.
- Só o **contorno de 1px** desenha a malha (é um diagrama, não um mosaico).
- **Borda = beira do abismo**: anel interno ember (`#F56100` misturado com
  `#6B5A48`) nas células do anel externo.
- **Rachado** (levou explosão): preenchimento levemente avermelhado + anel
  interno vermelho `#E63A2E`; o 2º rachado vira **buraco**.
- **Buraco/abismo**: célula ausente com contorno vermelho **+ hachura**
  (significado nunca só por cor).
- **Ameaçado** (vai receber explosão): anel interno amarelo `#FFD23F`.
- Opcional e barato: uma **mandala fractal** de fundo (células com regra de
  Sierpinski hexagonal: some com `anel % 3 == 1`) bem apagada, atrás do
  tabuleiro — é a assinatura visual do modo.

### 2.5 Emblemas e mandalas (onde o fractal vive)

- Emblema = **conjunto de células gerado por órbita** (`rot60`), portanto com
  simetria declarada 6, 3 ou 2 — verificável por igualdade de conjunto.
- Mandala: raio 8, remove anéis `≡ 1 (mod 3)`, acede os 6 raios
  (`q == 0 ou r == 0 ou q + r == 0`) em `#FFB03A`, hexágonos aninhados nas
  células externas. É a arte de lobby/HUD/abertura de round.
- **Não** tente fractal dentro do peão de 16px: não cabe, vira sujeira.

### 2.6 Hellball

- Preenchimento de carga `#FF8C1A` (mais escuro nas bordas), **núcleo
  branco-quente**, hexágonos aninhados nas células a partir do anel 2.
- Raio **0 / 1 / 2** (1 / 7 / 19 hexágonos) = tell principal do tier; a cor
  reforça.
- T3 e supercarga: anel interno amarelo `#FFD23F` (aviso).
- Bola refletida por parry: **rastro ciano `#4DC9FF`** + anel ciano de 0,1 s no
  aparador. Ciano no repo é "teleporte/info"; reflexo é informação + deslocamento
  — **documente essa extensão de significado em `docs/gamefeel/05_color_palette.md`**
  (exigência do invariante C1).

## 3. O jogo (spec fechada)

### 3.1 Tabuleiro e morte

| Item | Regra |
|---|---|
| Tabuleiro | ilha hexagonal raio 5 (91 hexes); fora da ilha = **abismo** (célula ausente) |
| Bloqueio | **passo e dash não entram** em célula vazia nem ocupada — cair é **sempre** consequência de um empurrão |
| Queda | perder 1 vida + respawn no hexágono central após 1,0 s de invulnerabilidade; crédito do abate = `last_attacker_id` |
| Vida | 3 por round; soco e explosão tiram 1; quem chega a 0 é eliminado |
| Round | vence o último de pé; rounds até `MatchSettings.rounds_to_win` (5) |
| Jogadores | 2–4; no editor/solo = 1 humano + 3 bots (padrão Ninjas) |

### 3.2 Movimento — a proposta nova: **não existe andar**

Só existem dois deslocamentos, e **ambos são por hexágono inteiro**:

| Ação | Entrada | Regra |
|---|---|---|
| **Passo** | segurar direção | 1 hex a cada **0,16 s** (antecipação 0,05 → deslocamento instantâneo → recuperação). Célula ocupada/vazia = bloqueada (clank + 0,10 s de trava) |
| **Dash** | `hex_dash` (X / Espaço) | **1 hex instantâneo**, cooldown **0,45 s**, imune a empurrão por 0,14 s, rastro + stretch. Cancela o wind-up do soco; **não** cancela a carga da bola |

- **Direção**: 6 direções digitais (a mais próxima do input). WASD/analógico
  esquerdo para mover; **mira = mouse (desktop) / analógico direito / última
  direção de movimento (gamepad)** → define `facing` (1 das 6), **replicado**.
- Colisão de peões: ninguém entra no hexágono do outro (bloqueio de corpo =
  profundidade competitiva, e é o que torna o abismo ameaça de verdade).

### 3.3 Hellpunch — `hex_punch` (botão quadrado = joy 2, clique esquerdo)

Alvo: **cunha de 3 hexágonos à frente** (o hex da frente + os 2 frontais
adjacentes), definida pelo `facing`.

| Fase | Duração | O que acontece |
|---|---|---|
| **Parry** | 0,10 s (ao apertar) | Bola que entrar em contato é **refletida na direção de origem**, velocidade **×1,6**, dono = quem aparou, pavio reinicia em 1,2 s, rastro ciano. Soco no parry de outro soco = **clash**: ambos recuam 1 hex, sem dano |
| **Ativo** | 0,14 s (depois) | Peão na cunha leva **1 vida + empurrão**. Bola é apenas **desviada** (deflexão de ±60° determinística, velocidade ×1,0): funciona, mas não é a jogada boa |
| **Recuperação** | 0,16 s | vulnerável (é o custo de spammar); cooldown total **0,40 s** |
| Recuo | — | o socador **não** se move (só recoil visual de 0,05 s) |

**Momento (o coração do "impacto com momento")** — empurrão **em hexágonos**:

```
hexes = 1
      + (tier da bola refletida - 1)          # parry de T3 empurra 3
      + 1 se o alvo estava em dash na direção do golpe   # counter
teto = 4
```

O empurrão é resolvido hexágono a hexágono e **para** na primeira célula
ocupada. Bola refletida fica 0,15 s sem poder ferir o dono original (evita
auto-abate injusto).

### 3.4 Hellball — `hex_ball` (botão bola = joy 1, clique direito)

| Fase | Regra |
|---|---|
| **Conjurar** (apertar) | nasce no hexágono **à frente**; se estiver ocupado ou vazio, nasce no **seu próprio** hexágono |
| **Ancorada** | a bola **não segue** o jogador: fica no hexágono e é **sólida** (ninguém entra). Vira obstáculo, armadilha e "batata quente" |
| **Carregar** (segurar) | tier por tempo: **T1** imediato (raio 0), **T2** em 0,45 s (raio 1 = 7 hexes), **T3** em 1,00 s (raio 2 = 19 hexes), **supercarga** em 1,60 s; segurar até **2,40 s** = explode na mão. Pisca amarelo nos últimos 0,5 s |
| Custo | enquanto carrega, o intervalo do passo **dobra** (0,32 s); o dash continua livre (dá para largar a bola e fugir) |
| **Chute** (soltar) | só funciona se você estiver **adjacente** à bola: ela é lançada no hex à frente e viaja em linha reta (**4,5 hex/s**; T2 3,5; T3 2,5 — bola maior é mais lenta e mais fácil de aparar), explodindo no primeiro peão atingido ou no fim do **pavio de 2,5 s** |
| **Chute perfeito** | soltar até **0,06 s** do fim de uma janela de tier → detona **na hora**, no hex à frente, com o raio do tier (o "chuta e explode" da fantasia, e a janela de execução dos competitivos) |
| Chute falho | soltar longe da bola: ela continua ancorada, perde **1 tier a cada 1,5 s** e explode ao chegar a 0 |
| Bola × bola | ambas explodem (sem vencedor) |
| Bola fora da ilha | cai no abismo e explode sem efeito (nega área, não mata) |

**Explosão**: dano 1 vida; empurrão `tier + 1` hexes na direção radial a partir do
centro da bola (quem está no hexágono central é empurrado na direção oposta ao
seu último movimento); células atingidas ficam **rachadas**; 2º rachado vira
**buraco** — a arena encolhe ao longo do round.

### 3.5 Por que serve aos três públicos (não é retórica: é requisito de design)

| Público | O que o jogo dá |
|---|---|
| **Casual** | 3 botões, uma tela, regra em uma frase ("aperte para criar uma bomba e bata nela para jogar no amigo"), bots, respawn, partidas curtas |
| **Competitivo** | parry de 0,10 s, chute perfeito de ±0,06 s, empurrão em hexágonos (matemática de espaço), bloqueio de corpo, cooldown de dash, leitura de bola ancorada, counter-hit |
| **Criativo** | bola ancorada como armadilha/obstáculo, deixar a bola carregando e fugir, aparar a própria bola na cara, empurrar o rival para o abismo com T3, desviar bola para negar área, clash de socos, dash atravessando a linha de tiro |

## 4. Prioridades — se o tempo apertar, corte nesta ordem

- **P0 (não corte nada disto)**: tabuleiro hexagonal; passo por hex + dash de 1
  hex; hellpunch com janela de parry (reflete) e janela ativa (dano + desvio);
  hellball com tiers por tempo e chute; explosão radial por tier com empurrão em
  hexes; abismo = perde vida + respawn; rounds, placar e bots; combate no host.
- **P1**: chute perfeito; supercarga/explosão na mão; bola ancorada sólida;
  células rachadas virando buraco; clash de socos; HUD do tier/cooldown.
- **P2 (pode ficar de fora, documentado)**: bola × bola; pavio; mira por mouse;
  mandala de fundo; GIF do round de bots.

## 5. Arquitetura (espelhe o Ninjas; nada de reinvenção)

| Arquivo | Papel |
|---|---|
| `scripts/hex/hex_grid.gd` (`class_name HexGrid`, `RefCounted`) | **só matemática**: lattice, `pixel↔hex`, `dist`, `rot60`, `flower`, `ring`, vizinhos. Fonte única usada pela arte **e** pela regra. Sem dependência de cena |
| `scripts/hex/hex_art.gd` (`class_name HexArt`, `RefCounted`) | toda a arte procedural: tiles, peões (16×20 e 24×30), hellball por tier, anel de parry, rastro, hachura de abismo, mandala, emblemas. Contorno automático de 1px (padrão `NinjaArt`) |
| `scripts/hex/hex_level.gd` (`Node2D`) | desenha o tabuleiro por Voronoi com 1 px de contorno, spawns, câmera de zoom inteiro, `hex_to_world`/`world_to_hex`, **colisão por hexágono (não por pixel)**, rachados e buracos |
| `scripts/hex/hex_ball.gd` | hellball: tier, dono, ancorada/viajante, pavio, reflexão, explosão. Simulada no host, estado replicado |
| `scripts/hex/hex_player.gd` | peão: passo, dash, `facing`, punch (parry/ativo/recuperação), carga, stun, hit-stop **local** (`freeze`), bots |
| `scripts/hex/hex_manager.gd` | regras do **host**: vidas, morte por abismo, respawn, explosões, empurrão em hexes, rounds, placar, `to_host`/`_all`, validação de remetente. Usa o HUD pelo grupo `"hud"` (`show_mode_hint`, `show_event_announcement`, `update_round_wins`), como `ninja_manager.gd` |
| `scenes/levels/hex_arena.tscn` | cena da arena (árvore de nós montada por script é aceitável, como o Ninjas) |
| `scenes/player/hex_player.tscn` | cena do peão |
| `tools/test/hex_mechanics.gd` | testes de regra headless |
| `tools/test/hex_net.gd` | teste host + cliente (2 processos) |
| `tools/art/gen_hex_sheet.gd` | folha de contato + GIF + checagens de simetria/contraste |
| `docs/hexpunch.md` | design, controles, arquitetura, testes, decisões em aberto |
| `docs/arte_hexpunch.md` | gramática da arte: lattice, simetria, hierarquia de contraste, limitações honestas |

Alterações mínimas em arquivos existentes (**opt-in, risco zero de regressão** —
lição do protótipo PICO-8 em `docs/arte_prototipo_pico8.md` §8.2):

- `project.godot` → **adicionar** as ações `hex_punch` (clique esquerdo, joy 2,
  tecla E), `hex_ball` (clique direito, joy 1, tecla Q), `hex_dash` (Espaço,
  Shift, joy 0). Não alterar ações existentes.
- `scripts/ui/mode_select.gd`, `scripts/ui/lobby.gd` → entrada `"hexpunch"` →
  `res://scenes/levels/hex_arena.tscn`.
- `scripts/ui/hud.gd` → rótulo do modo.
- `tests/netcode/validate_scripts.gd` → incluir os scripts novos em `TARGETS`.
- `docs/gamefeel/05_color_palette.md` → só a linha nova de "reflexo = ciano".
- `AGENTS.md` → tabela de arquivos-chave (mínimo).
- **Nenhum modo existente pode mudar de comportamento.**

## 6. Rede (invariantes N1–N4 — inegociável)

- **Movimento** é do dono do nó (padrão do Ninjas/PICO-8); **todo o combate é do
  host**: os clientes só pedem (`to_host`) e o host valida e transmite (`_all`).
  Sem peer (F6 no editor), tudo roda local com 3 bots.
- Replicados: `facing`, `charging`, `tier`, hexágono da bola, `stun`, `vidas`,
  `hexes empurrados`. Projétil/bola pode ser prevista localmente; **estado não**.
- **Validar `get_remote_sender_id()` em todo RPC novo** de efeito
  (parry/reflexo/empurrão/morte).
- Sem `Engine.time_scale`: hit-stop é **freeze local por jogador** (G1).
- Identidade pelo nome do nó (`"bot_<i>"` / `"<peer_id>"`) derivando
  `player_index`, `is_bot` e autoridade no `_enter_tree` — **não** use o estado
  de spawn do `MultiplayerSynchronizer` (armadilha documentada em `docs/ninjas.md`).

## 7. Game feel — por ação (números, não adjetivos)

Toda ação tem **2+ canais** de feedback (visual + sonoro; vibração quando houver
gamepad). Squash & stretch sempre por `create_tween()` com `TRANS_BACK`/
`TRANS_ELASTIC` — **nunca** escalar por frame, e **nunca** no nó de movimento
(anime o `scale` do visual).

| Ação | Antecipação | Impacto | Feedback |
|---|---|---|---|
| Passo | encolhe y×0,92 por 50 ms | desloca 1 hex | poeira 3–4 partículas + tick de som, tom com `pitch_scale` 0,9–1,1 |
| Dash | stretch na direção do salto | deslocamento instantâneo | rastro de 8–12 partículas, slow-out 0,12 s |
| Soco | wind-up 80 ms | parry 100 ms → ativo 140 ms | slash + rastro, hit-stop **40 ms** local |
| Parry | flash branco 1 frame | anel ciano 100 ms | hit-stop **60 ms**, shake 0,15 s, "clank" |
| Acerto de soco | — | flash branco 80 ms (`modulate`, nunca 100% opaco) | squash 100 ms, anel, shake 0,18 s, som grave |
| Carga | orbe cresce por tier + shake leve contínuo **proporcional** | pisca amarelo perto do fim | som de carga com tom subindo |
| Chute | recoil 100 ms | bola sai | quemosh + poeira, shake leve |
| Chute perfeito | 1 frame de flash branco | detonação | hit-stop **80 ms**, shake 0,25 s, anel duplo |
| Explosão | aviso amarelo 500 ms na área | flash + anel de choque | hit-stop 60 ms, shake por tier (0,15/0,20/0,28 s), poeira 0,8 s |
| Queda no abismo | 1 frame de stretch | some | silêncio curto + som grave, shake 0,2 s |
| Morte/eliminação | — | squash forte | anel + anúncio 2,0 s no HUD |

Tempos: impacto < 0,1 s; movimento secundário 0,2–0,4 s; anúncio 2–4 s.
Nunca sobrepor 3+ sons/efeitos grandes (o mais importante vence).

## 8. Testes obrigatórios (é isto que eu vou olhar)

`tools/test/hex_mechanics.gd` (headless, **≥ 25 checagens**), no estilo de
`tools/test/ninja_mechanics.gd`:

- grade: round-trip `pixel↔hex` de todas as 91 células; `dist`/`rot60` corretos;
  nenhuma célula duplicada em `flower`/`ring`; **tiling sem furo/sobreposição**;
- passo bloqueado por célula vazia e por peão; dash move **exatamente 1 hex**,
  respeita cooldown e concede imunidade a empurrão só durante a janela;
- parry reflete na direção de origem com ×1,6; fora da janela de parry a bola é
  desviada (não refletida); clash de socos não tira vida;
- fórmula do empurrão: tier 1/2/3 → 1/2/3 hexes; counter +1; teto 4; **para** em
  célula ocupada;
- tiers por tempo (0 / 0,45 / 1,00 / 1,60 s); supercarga explode na mão em 2,40 s;
- chute só com o jogador adjacente; chute perfeito dispara na tolerância e não
  fora dela; pavio de 2,5 s; bola ancorada não segue o dono e bloqueia a célula;
  perda de tier por tempo (1 a cada 1,5 s) e explosão ao zerar;
- explosão: raios 7 e 19 hexes, 1 vida de dano, empurrão `tier + 1`; célula
  rachada vira buraco no 2º acerto;
- abismo: perder 1 vida, respawn no centro, invulnerabilidade de 1,0 s, crédito a
  `last_attacker_id`; eliminação em 0 vidas; round para o último de pé;
- **arte**: contraste ≥ 3:1 das 6 cores erguidas contra o fundo (o teste deve
  **falhar** se alguém remover o `_lift`); simetria D2 dos 6 peões em 16×20 e
  24×30; silhuetas distintas entre si; tiling 224 amostras por célula;
- determinismo: a mesma sequência de entradas produz o mesmo resultado (rode 2×).

`tools/test/hex_net.gd` (host + cliente, 2 processos — copie a estrutura de
`tools/test/ninja_net.gd`): o cliente vê o mesmo tabuleiro/vidas; um cliente que
tenta matar/empurrar sem passar pelo host **não consegue**; RPC com remetente
inválido é rejeitado; o reflexo validado no host chega igual nos dois lados.

`tools/art/gen_hex_sheet.gd`: folha de contato (`assets/art/preview/`), ampliações
por fator inteiro, os testes de simetria/contraste do spike, e **um GIF de um
round de bots** (use `tools/art/gif_writer.gd`) — é o artefato que dá a leitura de
game feel para o humano sem ele abrir o editor.

**Não quebre o que existe** — rode e cole a saída de:

```powershell
$GODOT = "C:\Program Files (x86)\Steam\steamapps\common\Godot Engine\godot.windows.opt.tools.64.exe"

# novos
& $GODOT --headless --path . --script res://tools/test/hex_mechanics.gd
& $GODOT --headless --path . --script res://tools/art/gen_hex_sheet.gd
& $GODOT --headless --path . --script res://tools/test/hex_net.gd -- host
& $GODOT --headless --path . --script res://tools/test/hex_net.gd -- client

# regressão (têm de continuar verdes)
& $GODOT --headless --path . --script res://tests/netcode/validate_scripts.gd
& $GODOT --path . --script res://tools/test/ninja_mechanics.gd
& $GODOT --headless --path . --script res://tools/test/ninja_net.gd -- host
& $GODOT --headless --path . --script res://tools/test/ninja_net.gd -- client
& $GODOT --headless --path . --scene res://tests/netcode/moba_smoke_test.tscn
& $GODOT --headless --path . --script res://tests/netcode/validate_pico8_arena.gd
```

> Esperado e inofensivo: em headless o Godot reclama de `user://logs` e do
> "root certificate store". O código de saída do PowerShell pode aparecer como 1
> por causa desse stderr — o que vale é a última linha do processo
> (`=== ... OK ===`).

## 9. Critérios de aceite

- [ ] Todos os invariantes de `docs/design_invariants.md` respeitados (C1–C5, G1–G6, I1–I3, N1–N4).
- [ ] P0 completo e jogável; P1 conforme o tempo; P2 declarado como fora.
- [ ] Números da spec implementados como estão (janelas 0,10/0,14/0,16; cooldown 0,40; dash 0,45; tiers 0,45/1,00/1,60/2,40; empurrão `1 + (tier−1)`, teto 4).
- [ ] Arte 100% procedural, com contorno de 1px, paleta funcional e `_lift` aplicado.
- [ ] Ações básicas preservadas (Invariant I1): o minigame **redefine** Punch/Dash por decisão de design (documentado) e **não** tem Guard — justifique no doc.
- [ ] Só artefatos novos + alterações opt-in; **nenhum modo existente muda de comportamento**.
- [ ] Testes novos rodados e suítes antigas verdes, **com a saída colada**.
- [ ] `docs/hexpunch.md` e `docs/arte_hexpunch.md` escritos, com uma seção
      **"Decisões em aberto"** e uma seção **"Limitações honestas"**.
- [ ] Comentários, nomes de UI e textos em **pt-BR**.

## 10. Anti-metas (não faça)

- ❌ Não implemente nada em 3D nem escreva `.gdshader`. A direção de arte está
  decidida (Parte 0 deste documento) e a razão é verificabilidade: sem GPU, o
  resultado 3D não pode ser testado nem inspecionado por você.
- ❌ Não use `Engine.time_scale` para hit-stop; não sete `scale` por frame.
- ❌ Não invente significado novo para uma cor sem documentar (C1).
- ❌ Não use `randf()` em regra de combate.
- ❌ Não mexa em assinaturas públicas, cenas ou cenas de UI dos modos existentes.
- ❌ Não use asset externo, fonte baixada ou pacote novo.
- ❌ Não escreva "pronto" sem colar a saída dos testes. Se algo não rodou, diga
  que não rodou e por quê.
- ❌ Não deixe nenhuma célula do tabuleiro "meio desenhada": se uma decisão de
  arte ficou ambígua, escolha a opção mais simples que preserve o P0 e registre
  em "Decisões em aberto".

## 11. O que eu quero receber de volta

1. Árvore de arquivos criados/alterados (caminhos completos).
2. Para cada bloco de regra (movimento, punch, ball, explosão, rede): o trecho de
   código que implementa e uma frase dizendo onde os números da spec aparecem.
3. Saída **crua** de todos os comandos da seção 8 (inclusive as falhas).
4. Os artefatos visuais gerados (folha de contato, ampliações, GIF).
5. Uma seção curta: **"O que o humano deve olhar primeiro"** — os 3 pontos que
   mais provavelmente vão precisar de ajuste de feel (com o número atual e o que
   mudaria se estiver errado).
6. O que ficou de fora (P2) e por quê.

▲▲▲ ATÉ AQUI ▲▲▲

---

## Como usar

1. Abra uma sessão de LLM **com acesso a este repositório** (o prompt manda ler
   arquivos do repo; sem acesso, ela vai chutar os padrões).
2. Cole tudo entre `▼▼▼ COPIE DAQUI ▼▼▼` e `▲▲▲ ATÉ AQUI ▲▲▲`.
3. Ao receber a resposta, confira primeiro a **seção 8** (saída dos testes) e
   depois a folha de contato — se o veredito de arte mudar de ideia, o spike
   `tools/art/gen_hex_spike.gd` é o lugar de mexer (é barato: arte é gerada por
   código).
