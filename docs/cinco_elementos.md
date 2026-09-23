# Cinco Elementos — MOBA 2D Topdown (Wu Xing)

> **Minigame:** `cinco_elementos` · **Formato primário:** **1v1** · **Secundários:**
> 2v2 e Todos contra Todos · **Perspectiva:** 2D topdown, pixel-art ·
> **Arquétipo:** MOBA de lanes com invocação de golems elementais e magia por
> orbes (2 a 2) · **Plataforma:** Godot 4.7, GDScript, ENet.
>
> Este documento é a **bíblia de design** da camada elemental. Ele define
> números, ciclos, imunidades, receitas de magia e regras de rede. Onde houver
> conflito com código já escrito, este doc **manda no design** — a implementação
> se ajusta a ele, não o contrário.
>
> Documentos irmãos: `docs/items.md` (ações básicas e itens),
> `docs/design_invariants.md` (invariantes não-negociáveis),
> `docs/hellball.md` (padrão de modo), `docs/relatorio_roadmap_minigames.md`
> (faseamento e infraestrutura).

---

## 0. Estado da implementação (o que JÁ existe no repositório)

> Esta seção é a ponte entre este design e o código. Ela é mantida à mão e deve
> ser atualizada quando o código mudar.

| Sistema do doc | Arquivo no repositório | Estado |
|---|---|---|
| Os 5 elementos, ciclos 生/克, matriz de dano | `scripts/moba/elements.gd` | ✅ implementado (`damage_multiplier` = 1.35 / 0.85 / 0.25 / 1.0) |
| As 10 magias (2 orbs, ordem indiferente) | `scripts/moba/spell_catalog.gd` | ✅ implementado, cobertura validada |
| Os 5 golems + imunidades | `scripts/moba/golem_catalog.gd` | ✅ implementado |
| O rio elemental (aviso → fluxo → power-up) | `scripts/moba/element_river.gd` | ✅ implementado (aviso 4 s, fluxo 8 s, 6%/s + empurrão 260) |
| Power-up do rio | `scripts/moba/river_powerup.gd` | ✅ implementado |
| Zonas de magia (Amargura, Apego, Cinza) | `scripts/moba/spell_zone.gd` | ✅ implementado |
| Projéteis de magia (Nostalgia, Frieza) | `scripts/moba/spell_projectile.gd` | ✅ implementado |
| Golem como unidade servidor-autoritativa | `scripts/units/golem.gd` + `scenes/units/golem.tscn` | ✅ implementado |
| Jogador (orbs, conjuração, invocação, recursos) | `scripts/player/moba_player.gd` + `scenes/player/moba_player.tscn` | ✅ implementado |
| Modos 1v1 / 2v2 / FFA + vitória por time | `scripts/game/moba_match_manager.gd` | ✅ implementado |
| Arena (lane, rio, bases, obstáculos) | `scenes/levels/moba_arena.tscn` | ✅ implementado |
| Hanzi como arte (glifo rasterizado em pixel-art) | `scripts/arena/hanzi_glyph.gd` | ✅ implementado |
| Tiles e sprites procedurais | `scripts/arena/moba_tiles.gd`, `scripts/units/golem_sprites.gd` | ✅ implementado (placeholder → troca por Aseprite) |
| HUD de receita de orbs + faixa do rio | `scripts/ui/hud.gd` | ✅ implementado |
| Validação de invariantes (headless) | `tests/netcode/validate_five_elements.gd` | ✅ 462 checagens |
| Teste de runtime (arena sobe e joga) | `tests/netcode/moba_smoke_test.gd` | ✅ 41 checagens |

**Divergências conscientes entre este doc e a primeira implementação** (o código
é a versão jogável; o doc é a ambição):

1. **Nomes de magia**: foram unificados com os do §5.1 — os 10 nomes deste doc são
   os que o código usa (Êxtase, Amargura, Fúria, Melancolia, Nostalgia, Frieza,
   Inveja, Esperança, Apego, Ternura).
2. **Tier 2 (pares ordenados)** e os **道 (caminhos de progressão)** do §7 **não
   estão implementados** — o campo `ordered_tier` existe reservado no catálogo.
3. **Estruturas (torres/muros)** não existem nesta fatia: `structure_bonus` já
   viaja na zona de magia, pronto para o map maker.
4. **O golem de Fogo no código se chama "Golem de Lava"** e tem `heal_per_hit`
   de 14 HP por instância (o doc cita +8; o cap de 24 HP/s é o mesmo mecanismo).
5. **Map maker** e o formato `.flmap` do §9 são design puro, ainda sem código.

### Como rodar o que existe

```bash
GODOT="C:/Program Files (x86)/Steam/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe"

# Invariantes (10 magias, matriz, imunidade do golem de lava, rio determinístico)
"$GODOT" --headless --path . --script res://tests/netcode/validate_five_elements.gd

# Runtime: a arena sobe, o jogador spawna, conjura e invoca
"$GODOT" --headless --path . --scene res://tests/netcode/moba_smoke_test.tscn
```

No editor: **Play** → menu → modo **五 · Cinco Elementos** → *Iniciar Jogo*.
Controles: **1..5** orbs · **Q** conjurar · **F** invocar golem · **E** soco ·
**Ctrl** guarda · **Shift** dash (1,3 s, bloqueado dentro do rio).

---

## 1. Visão e posicionamento

**Cinco Elementos** é um MOBA **solitário e esportivo**. O 1v1 não é um modo de
aquecimento: é o **formato competitivo primário**. A aposta é deliberada — um
esporte mais solitário, onde cada erro é seu e cada leitura do adversário é
inteiramente sua responsabilidade. Onde o Hellball é festa, Cinco Elementos é
**duelo com macro**.

Ao mesmo tempo, o time é **respeitado e desejado**, não tolerado:

- **1v1** é o esporte. É onde o balanceamento é calibrado e onde os números
  deste documento são medidos.
- **2v2** é o formato de time: mesmas regras, dois papéis (invocador + mago),
  leitura compartilhada do rio elemental.
- **Todos contra Todos (Até 4)** é o caos controlado: o rio vira rei-maker e o
  terceiro lugar decide partidas.

O **map maker** é o convite principal para o público de time: quem gosta de
jogar com amigos é convidado a **desenhar o campo** em que os duelos acontecem
(seção 9). Um MOBA vive ou morre de mapas; tratar o editor como produto, não
como ferramenta interna, é o diferencial.

### 1.1 Pilares de design

| # | Pilar | O que significa na prática |
|---|---|---|
| **P1** | **A filosofia elemental dirige o playstyle** | Você não escolhe um personagem; você escolhe **como o mundo se comporta com você**. Madeira cresce (ganha tempo), Fogo pressiona (mata janelas), Terra ocupa (nega espaço), Metal perfura (quebra defesa), Água escoa (reposiciona). O estilo nasce do elemento, não de um kit fixo. |
| **P2** | **Assimetria por build, não por campeão** | Todos os jogadores têm os mesmos 5 orbes, os mesmos 5 golems e as mesmas 10 magias. A assimetria vem de **afinidade, itens, investimento de essência e caminho (道)**. Nenhum balanceamento depende de "este campeão é forte demais". |
| **P3** | **Amplitude estratégica com um conjunto pequeno e 100% aprendível** | 10 magias, 5 golems, 1 rio. Um jogador novo aprende **tudo** em uma partida e passa o resto da vida aprendendo **quando** usar. Profundidade vem de timing e leitura, não de volume de conteúdo. |
| **P4** | **A forma carrega o significado** | Todo elemento é identificável por **silhueta** (seção 2.2) antes de ser identificável por cor. Dalto-nismo não é acessibilidade opcional: é requisito de leitura de jogo. |
| **P5** | **O lane nunca é estático** | O **rio elemental** (seção 6) atravessa a lane em intervalos fixos e reescreve o mapa tático a cada 45 s. Nenhuma partida é decidida por 20 minutos de congelamento de lane. |
| **P6** | **Servidor autoritativo, sempre** | Nada de "matei". Toda morte, ouro, dano, resolução de magia e timing do rio é decidido no servidor (`design_invariants.md` §5, N1–N4). |

### 1.2 O que este modo NÃO é

| Não é | Por quê |
|---|---|
| Um MOBA de 5v5 | O custo de coordenação de 5 pessoas mata o pilar "solitário". O teto é 2v2. |
| Um jogo de campeões | Sem seleção de personagem. A escolha é de **elemento** e de **build**. |
| Um RTS | Golems são cooldown + essência, não colheita de recursos nem micro de exército. Teto de 3 golems vivos por jogador. |
| Um clone de Invoker | São 5 orbes e **10 receitas**, não 10 orbes e 14 receitas. A complexidade está na escolha, não na memorização. |

---

## 2. Hanzi — a arte como sistema

A identidade do jogo é carregada por **caracteres chineses como FORMA**
(glifos), não como decoração. Um hanzi aqui é: (a) um ícone de UI legível em
16×16 px, (b) um marcador de sistema (aquele glifo **é** aquela mecânica), e
(c) parte do vocabulário visual de mundo (tiles, selos, projéteis).

### 2.1 Conjunto de glifos

Sete glifos, dos quais **um é o glifo-âncora do título**.

| Glifo | Pinyin | Significado | O que representa no jogo | Onde aparece na tela |
|---|---|---|---|---|
| **五** | wǔ | cinco | **Glifo-âncora do modo.** O número cinco é a assinatura: cinco orbes, cinco golems, cinco elementos. Aparece sozinho como marca do modo. | Tela de seleção de modo, splash de abertura, marca d'água no canto superior direito do HUD, marca no mapa no minimapa |
| **行** | xíng | andar / mover / ciclo | **Os cinco orbes** e o ciclo 生. O giro dos cinco orbes na roda do jogador é o `行` em movimento. | Roda de orbes do HUD (pentágono, 5 posições), botão de ciclar orbe, animação de rotação quando um orbe entra em cooldown |
| **器** | qì | utensílio / ferramenta | **Itens e economia.** Tudo que você *carrega* é 器: slots de item, ouro acumulado, a loja. | Slots de item no HUD (2 caixas com `器` como fundo em baixa opacidade), ícone da loja, moeda de ouro no placar |
| **式** | shì | fórmula / padrão / método | **A magia.** Uma magia é uma **fórmula de dois orbes**. O `式` é o selo que se desenha ao invocar. | Botão de invocação (grande, canto inferior direito), selo desenhado no chão durante o wind-up, anel de receita da UI |
| **令** | lìng | ordem / decreto | **Invocação de golems.** Você dá uma 令 a um elemental, não *spawna* um bicho. | Roda de invocação (5 posições, uma por golem), barras de vida dos golems aliados/Inimigos no campo, botão de recall de golem |
| **河** | hé | rio | **O rio elemental**, a mecânica-assinatura. Também é o glifo do powerup que o rio deixa na margem. | Anúncio central de evento (2–4 s), marcador no minimapa, ícone de buff acima do jogador, textura animada da água |
| **道** | dào | caminho / via | **Especialização e progressão.** Os "caminhos" (道) que você percorre com afinidade elemental e talentos. | Tela de build/loadout, ícone de caminho no placar, moldura do avatar tingida pelo caminho ativo |

**Por que estes sete e não outros.** O conjunto cobre **uma mecânica por glifo**,
sem sinônimos: 五 (identidade), 行 (recursos), 器 (itens), 式 (magia), 令
(invocação), 河 (evento), 道 (progressão). São sete caracteres de traço simples,
todos legíveis a 16 px de altura mínima, e nenhum depende de detalhe fino que
desapareça em pixel-art. O conjunto é **fechado**: nenhum glifo novo entra sem
remover outro, para preservar a promessa do pilar P3.

**Regra de uso:** um glifo nunca aparece como textura decorativa em parede ou
chão sem função. Se está na tela, está nomeando um sistema.

### 2.2 Gramática de forma (silhueta por elemento)

Cada elemento tem uma **geometria-base** que se repete em escala: orbe → magia →
golem. Assim, um golem é identificável pela **silhueta** mesmo em tela
dessaturada, em daltonismo, ou a 2 px de distância.

| Elemento | Hanzi | Silhueta-base | Detalhe de traço | Golem (silhueta) | Projétil/zona |
|---|---|---|---|---|---|
| **Madeira** | 木 | **Barra fina vertical com ramificação** | tronco reto + 2 ramos simétricos, cantos vivos | Tronco alto e estreito com dois "braços" em V | Dardo alongado (3×1 px) + vinha fina |
| **Fogo** | 火 | **Triângulo invertido (chama)** | ponta superior irregular, base larga | Massa baixa e larga, com topo pontudo | Cone curto e largo; zona com borda serrilhada |
| **Terra** | 土 | **Quadrado maciço** | cantos perfeitamente retos, preenchimento chapado | Bloco cúbico, quase sem pescoço | Onda quadrada / retângulo que avança |
| **Metal** | 金 | **Círculo com losango interno** | anel fino contínuo, losango de 4 pontas no centro | Corpo circular com "ombros" em losango | Disco perfurante com rastro reto |
| **Água** | 水 | **Onda dupla (duas senoides)** | duas linhas paralelas com fase oposta | Corpo de gota com base ondulada | Fita ondulada contínua |

**Regras de leitura (invariantes de arte):**

1. **Silhueta primeiro.** Um teste de aceite visual é "reduza a screenshot a 1 bit
   (preto e branco): ainda dá para dizer qual elemento é qual?".
2. **Glifo no corpo.** Todo golem carrega o seu hanzi como *decals* frontal e
   dorsal. Em 2D topdown isso resolve a orientação: o glifo fica sempre voltado
   para cima (não sofre rotação), então `木` legível = golem de Madeira, sempre.
3. **Cor é reforço, nunca a informação.** Cor + forma + glifo, os três, em toda
   leitura de elemento (invariante C3).
4. **Contorno escuro obrigatório.** Todo sprite de elemento tem outline de 1 px
   em `#1A1420` para sobreviver a fundos pastel.

### 2.3 Pipeline de arte

O modo é **2D topdown pixel-art**, com quatro fontes de asset, em ordem de
precedência:

| Etapa | Fonte | Ferramenta | O que sai daqui |
|---|---|---|---|
| 1. Bloqueio de forma | Primitivas geométricas | GDScript (`Polygon2D`, `ImageTexture` procedural) | Silhuetas jogáveis de golem, orbe, zona. Zero dependência de asset. |
| 2. Referência 3D | Blocos 3D e volumetria | **Blender** (fonte, não asset final) | Renders ortográficos topdown como *guide* de proporção e sombra para o sprite 2D |
| 3. Sprite final | Pixel-art desenhada à mão | **Aseprite** | Sprites de 32×32 (golem), 16×16 (orbe/projétil), tileset 16×16 |
| 4. Shader | Pixel-art shader | Godot `CanvasItemMaterial` / `.gdshader` | Contorno, quantização, *posterize*, *dither* e dissolve de spawn |

**Coexistência procedural ↔ autoral (precedente no repositório).** O projeto já
resolveu esse problema duas vezes:

- `scripts/player/pico8_capybara.gd` — personagem gerado por código, trocável por
  sprite.
- `scripts/arena/pico8_tiles.gd` — `ground_tile_texture()` / `lava_tile_texture()`
  geram `ImageTexture` como **placeholder explícito**, e o próprio comentário do
  arquivo diz: *"É placeholder — troque por assets importados depois, mantendo o
  helper"* (`scripts/arena/pico8_tiles.gd:4-8`).

Cinco Elementos adota **exatamente esse contrato**, generalizado:

| Papel | Arquivo | Contrato |
|---|---|---|
| Tiles e paleta | `scripts/arena/element_tiles.gd` (espelho de `pico8_tiles.gd`) | `ground_tile_texture()`, `river_tile_texture()`, `wall_tile_texture()` — usados pelo *map maker* como preview e pelo jogo como fallback |
| Golem procedural | `scripts/units/element_golem_art.gd` | `build(kind) -> Node2D` com polígonos + glifo desenhado por `_draw()` |
| Sprite autoral | `scenes/units/golem_<elemento>.tscn` | Se o `PackedScene` autoral está registrado em `ElementCatalog`, ele **vence** o procedural |

**Caminho de troca placeholder → asset (explícito):**

1. **F0 — Tudo procedural.** Nenhum arquivo de arte. Golem é polígono + hanzi.
2. **F1 — Guias do Blender.** Renders ortográficos viram `assets/ref/` (não
   versionados no jogo, só guias de 256×256).
3. **F2 — Swap por elemento.** Cada elemento entra em `ElementCatalog` com o
   campo `sprite_scene`. Se `null`, usa procedural. Nada mais muda.
4. **F3 — Shader unificado.** Todos os sprites entram no mesmo
   `element_pixel.gdshader` (contorno + quantização), de modo que sprite
   autoral e procedural fiquem visualmente indistinguíveis lado a lado.
5. **Regra de ouro do swap:** nenhum sistema de jogo (colisão, hitbox, timing,
   silhueta) depende do asset. **A hitbox vem do dado, não do sprite.**

### 2.4 Paleta pastel e não-colisão com a paleta funcional

O projeto tem uma **linguagem funcional de cor não-negociável**
(`AGENTS.md` §9, `docs/design_invariants.md` §1, invariantes C1–C3):

| Significado | Cor funcional |
|---|---|
| Dano / Perigo | Vermelho `#E63A2E` |
| Teleporte / Info | Ciano `#4DC9FF` |
| Charge / Poder | Laranja `#FF8C1A` |
| Defesa | Azul `#3FA9F5` |
| Sucesso / Cura | Verde `#4CD964` |
| Aviso | Amarelo `#FFD23F` |
| Neutro | Cinza `#B8B8B8` |

Os cinco elementos **não podem roubar** esses significados. A paleta elemental é
por isso **pastel deslocada** — todas as cores vivem em L\* alto (80–90) e
saturação baixa (11–50%), enquanto as funcionais vivem em L\* 45–82 e saturação
alta (61–88%).

| Elemento | Hanzi | Hex | RGB (0–1) | Papel na paleta | Aparência |
|---|---|---|---|---|---|
| **Madeira** | 木 | `#A8DFB0` | `0.659, 0.874, 0.690` | Verde pastel **claro** (L\* 85) | Broto tenro, verde-leite |
| **Fogo** | 火 | `#F0B3A0` | `0.941, 0.702, 0.627` | Coral-rosado **dessaturado** (L\* 81) | Brasa coberta de cinza |
| **Terra** | 土 | `#D8C08A` | `0.847, 0.753, 0.541` | Ocre-areia **escurecido** (L\* 79) | Barro seco |
| **Metal** | 金 | `#CFD6E4` | `0.812, 0.839, 0.894` | Cinza-azulado **levemente frio** (L\* 85) | Prata fosca |
| **Água** | 水 | `#A9B8E8` | `0.663, 0.722, 0.910` | Índigo pastel **lavado** (L\* 76) | Água rasa ao entardecer |

**Como a colisão é evitada (obrigatório e verificável):**

1. **Dentro da família verde:** Madeira `#A8DFB0` (L\* 85, S 48%) vs. Sucesso
   `#4CD964` (L\* 75, S 63%). ΔL\* = 10 e ΔS = 15 — e, na prática, Madeira só
   aparece **com o glifo 木** ao lado; Sucesso só aparece **pareado com a cruz
   de cura** (C3). Nenhuma tela depende só do matiz.
2. **Dentro da família vermelho/laranja:** Fogo `#F0B3A0` (L\* 81, S 44%) vs.
   Dano `#E63A2E` (L\* 51, S 79%) e Charge `#FF8C1A` (L\* 71, S 100%).
   Fogo é **30 pontos de L\* mais claro** e **menos da metade da saturação** que
   Dano. Regra dura: **flash de dano, lava alta e vida perdida nunca usam a cor
   de Fogo**; zonas de Fogo usam `#F0B3A0` com borda serrilhada (forma de chama),
   nunca vermelho sólido.
3. **Dentro da família amarelo/ocre:** Terra `#D8C08A` (H 42°, L\* 79, S 50%) vs.
   Aviso `#FFD23F` (H 47°, L\* 84, S 100%). Terra é **28 pontos menos saturada e
   5 pontos mais escura**; além disso Terra é sempre **quadrado** e Aviso é
   sempre **losango/exclamação**. Aviso continua exclusivo de "prestes a
   acontecer" (cooldown, evento).
4. **Dentro da família azul/ciano:** Metal `#CFD6E4` (L\* 85, S 22%) vs. Neutro
   `#B8B8B8` (L\* 75, S 0%) — Metal tem **desvio azul mensurável** (H 221°) e
   carrega o glifo 金 + losango interno. Água `#A9B8E8` (L\* 76, H 228°) vs.
   Teleporte `#4DC9FF` (L\* 79, H 202°) e Defesa `#3FA9F5` (H 206°): Água está
   **26° de matiz adiante** (mais violeta), **34 pontos menos saturada** e é
   sempre **onda dupla**. Teleporte e Defesa continuam **saturados e brilhantes**
   — são as únicas cores azuis com brilho alto permitidas em efeito de jogo.
5. **Nenhum avatar usa cor de função pura** (invariante C2) **nem a cor pastel
   de um elemento**. As cores de jogador continuam as seis de `AGENTS.md` §9
   (areia, marrom, terracota, cinza, laranja, roxo). Isso é essencial: se um
   avatar fosse da cor de Fogo, o jogador leria "inimigo elemental" no lugar de
   "jogador 2".
6. **Todo sinal elemental é triplo:** cor pastel + forma (2.2) + hanzi (2.1).
   Cor sozinha nunca transmite elemento (C3).
7. **Emissão de efeito:** brilho aditivo de elemento usa a cor pastel com alfa
   máximo **45%** e blend ADD — igual ao teto do flash de dano (C5), para que um
   golpe elemental nunca seja confundido com um flash de dano puro.

---

## 3. Os 5 elementos (Wu Xing) e a filosofia chinesa

> **Nota de respeito.** O sistema 五行 (Wǔxíng) é uma cosmologia viva,
> estudada há mais de dois mil anos e presente na medicina, na agricultura e na
> filosofia chinesas até hoje. Este documento o usa como **sistema de jogo e
> homenagem**: as correspondências abaixo são **simplificações lúdicas**, não
> afirmações de fidelidade a uma tradição viva. Recomendamos fortemente
> consultar fontes e praticantes da tradição (e, se o projeto crescer, contratar
> consultoria cultural) para dar autenticidade ao vocabulário, à iconografia e
> aos nomes — inclusive para corrigir imprecisões deste texto.

### 3.1 Tabela elementar

| Elemento | Hanzi | Pinyin | Direção | Estação | Órgão / emoção (MTC) | Movimento 生 (gera) | Movimento 克 (controla) | Playstyle que recompensa | Identidade de recurso / invocação |
|---|---|---|---|---|---|---|---|---|---|
| **Madeira** | 木 | mù | Leste | Primavera | Fígado / **raiva** | Madeira → Fogo | Madeira → Terra | **Crescimento e tempo.** Favorece trocas longas, sustain, empurrar a lane devagar. Ganha por vantagem acumulada, não por pico. | **Sustentação e exército.** Essência regenera mais rápido; golems duram mais; cura e velocidade de ataque. |
| **Fogo** | 火 | huǒ | Sul | Verão | Coração / **alegria** | Fogo → Terra | Fogo → Metal | **Explosão e janela.** Favorece all-in: acumular e converter em dano concentrado. Perde se a partida vira maratona. | **Dano em área.** Essência mais cara, mas cada golem/feitio acerta vários alvos. Zonas de queimadura. |
| **Terra** | 土 | tǔ | Centro | Fim do verão | Baço / **preocupação** | Terra → Metal | Terra → Água | **Ocupação e negação.** Favorece controle de espaço: bloquear rota, negar camp, forçar o rival a jogar onde você quer. | **Estruturas e zona.** Pode invocar golem sem lane livre (brota no chão); torres e muralhas temporárias. |
| **Metal** | 金 | jīn | Oeste | Outono | Pulmão / **tristeza** | Metal → Água | Metal → Madeira | **Precisão e perfuração.** Favorece punir erro: armadura ignorada, dano em alvo único, execução de golem ferido. | **Controle e corte.** Pode "decretar" alvos; golems com armadura alta; essência convertida em perfuração. |
| **Água** | 水 | shuǐ | Norte | Inverno | Rim / **medo** | Água → Madeira | Água → Fogo | **Fluxo e reposicionamento.** Favorece não estar onde o golpe cai: esquiva, mobilidade, kiting, lutar em terreno que você escolheu. | **Mobilidade e utilidade.** Essência barata, cooldowns curtos, golems rápidos e frágeis; slows e escudos. |

### 3.2 O ciclo 生 (shēng) — geração

O 生 é o ciclo de **nutrição**: cada elemento alimenta o próximo. Em jogo ele é
**um canal de suporte, não de dano** — separar os dois canais é o que impede o
modo de virar uma matriz de multiplicadores ilegível.

**Regra 生 (G):** quando uma fonte elemental **aliada** do elemento X afeta um
alvo aliado/neutro cujo elemento é `gerado(X)`, os **efeitos de suporte**
(cura, escudo, buff, velocidade) são amplificados em **+20%** e a aplicação é
marcada com o selo `生`.

| # | Aresta 生 | Nome | Efeito mecânico exato |
|---|---|---|---|
| **G1** | Madeira → Fogo | **Nutrir a Chama** | Golems de Madeira aliados a até 180 px de um golem de Fogo aliado concedem **+15% de dano** a ele. Além disso, dano de Fogo aplicado por um aliado **estando em zona de Madeira** aplica **Ignisar: 3 de dano/s por 3 s**. |
| **G2** | Fogo → Terra | **Cinza Fértil** | Uma zona de Fogo que expira deixa um **núcleo de Cinza** (raio 60 px, 12 s) que cura **4 HP/s** a aliados e conta como **terreno de Terra** para todos os efeitos elementais. |
| **G3** | Terra → Metal | **Veio de Minério** | Aliado sobre ou dentro de 40 px de uma estrutura de Terra ganha **+25% de armadura** e seus ataques ignoram **1 ponto extra** de armadura do alvo (a perfuração de Metal é "afinada" pelo minério). |
| **G4** | Metal → Água | **Orvalho na Lâmina** | Um aliado de Água que acerta um alvo marcado por Metal (selo 金, 4 s) ganha **+20% de velocidade** por 3 s e o slow aplicado é **+25%** mais forte. |
| **G5** | Água → Madeira | **Chuva na Raiz** | Zonas de Água aliadas fazem **golems de Madeira regenerar 2% do HP máximo por segundo** e serem **invulneráveis a knockback**. |

**Aplicação ao dano:** 生 **nunca** aumenta dano de forma direta. Um efeito de
dano que cruze a aresta 生 recebe **1,00×** (neutro) — o bônus está no buff, não
no número. Isso mantém P3 (aprendível) e evita "matriz de 25 números".

### 3.3 O ciclo 克 (kè) — controle

O 克 é o **núcleo de pedra-papel-tesoura do modo**. É o único canal que altera
dano, e por isso tem uma forma simples e memorizável: **+35% contra quem eu
controlo, −20% contra quem me controla**.

**Regra 克 (K):** na resolução de dano, se `atacante.elemento` controla
`defensor.elemento`, aplica-se **K = 1,35**; se `defensor.elemento` controla
`atacante.elemento`, aplica-se **K = 0,80**; caso contrário **K = 1,00**.

| # | Aresta 克 | Nome | K | Efeito mecânico exato |
|---|---|---|---|---|
| **K1** | Metal → Madeira | **Lâmina no Tronco** | 1,35 | Dano de Metal contra Madeira recebe **+35%** e **corta a regeneração** de efeitos de Madeira por 2 s (o `生` de Madeira no alvo é suspenso). |
| **K2** | Madeira → Terra | **Raiz Rompe Pedra** | 1,35 | Dano de Madeira contra Terra recebe **+35%**; ataques de Madeira aplicam **Enraizar 0,7 s** (imobiliza, mas permite atacar) a golems de Terra. Jogadores **não** são imobilizados — a regra vale só para unidades invocadas (evita frustração de input). |
| **K3** | Terra → Água | **Barragem** | 1,35 | Dano de Terra contra Água recebe **+35%**; sobre um alvo de Água, aplica **−35% de velocidade por 2,5 s**. Golems de Água que atravessam uma estrutura de Terra são **parados por 1 s** (bloqueio duro). |
| **K4** | Água → Fogo | **Apagar** | 1,35 | Dano de Água contra Fogo recebe **+35%**; **extingue zonas de Fogo** instantaneamente (o alvo recebe 100% do dano restante da zona de uma vez) e **desativa** qualquer cura/regeneração de Fogo no alvo por 3 s. |
| **K5** | Fogo → Metal | **Fundir** | 1,35 | Dano de Fogo contra Metal recebe **+35%**; aplica **Fundido: −6 de armadura por 4 s** (mínimo 0). O selo 金 do alvo é consumido (não pode ser reaplicado enquanto durar). |

**Regras transversais do 克 (para não virar sopa de exceções):**

1. **Um K por ação.** Um efeito só aplica o seu K primário; efeitos não se
   multiplicam. Dois efeitos elementais no mesmo frame usam **apenas o maior K**
   (ordem determinística por `seq` no servidor — ver §10).
2. **K não afeta estrutura contra estrutura fora do ciclo** — se não há aresta,
   K = 1,00, ponto.
3. **K é simétrico em leitura, assimétrico em número.** Controlar dá +35%;
   ser controlado custa apenas −20%. A diferença é intencional: perder a
   vantagem elemental é ruim, mas **não é sentença de morte**, o que preserva o
   pilar P3 e evita partidas decididas no draft.
4. **A tabela de K é a mesma tabela da imunidade dos golems** (§4.3). Não há
   duas verdades elementais no modo.
5. **Só dano elemental passa pela matriz.** Punch, Charge Gun, empurrões e
   knockback não têm elemento: recebem **K = 1,00** contra qualquer alvo, sempre.
   Isso impede que o sistema de K vire um multiplicador universal e mantém as
   ações básicas (`docs/items.md`) como ferramenta neutra de espaço.
6. **K nunca reduz dano a zero** fora das imunidades explícitas de unidade
   (§4.2/§4.3). O piso de K em combate real é **0,80**.

### 3.4 Por que 生/克 e não "vantagem de tipo" genérica

| Sistema genérico | 生/克 |
|---|---|
| Só vantagem de dano | Criar (生) **e** controlar (克) — um canal de suporte, um de dano |
| 5 arquétipos estáticos | 5 **relações** — o mesmo elemento é forte e frágil ao mesmo tempo |
| Aprende na wiki | Aprende **jogando**: o anel de 5 posições no HUD *é* o ciclo, desenhado |
| Vantagem binária | +35% / −20% — vantagem que muda decisões, não que decide partidas |

---

## 4. Os 5 golems (creeps)

Golems são a camada macro do modo: eles empurram lane, seguram rio e punem
jogador que só sabe duelar. **Cada jogador pode ter no máximo 3 golems vivos**
(4 em 2v2 por jogador, 3 em FFA); teto global de 12 unidades no mapa. Cada golem
tem **cooldown individual** e custa **essência** (recurso de invocação).

### 4.1 Tabela de golems

| Elemento | Golem | Hanzi | Custo | HP | Dano | Ataque (s) | Vel. (px/s) | Armadura / imunidade | Ao morrer | Papel na lane |
|---|---|---|---|---|---|---|---|---|---|---|
| **Madeira** | **Golem Raiz** | 根 | 2 ess. + 3 HP | 220 | 6 | 1,2 | 62 | 2 · sofre **2×** de Fogo | **Divide em 2 Raizinhas** (HP 60, dano 3, ataque 1,4 s, vel. 70, 15 s de vida) | **Empurrador lento.** Sustenta a lane, segura posição, obriga o rival a gastar dano em área. |
| **Fogo** | **Golem Brasa** | 焰 | 3 ess. + 6 HP | 140 | 11 | 0,9 | 74 | 0 · **imune a queimadura própria** | **Deixa zona de Brasa** (raio 70 px, 3 s, 5 de dano/s) | **Pressão e área.** Quebra grupos de creeps e empurra com dano em área. |
| **Terra** | **Golem Rocha** | 岩 | 3 ess. + 5 HP | 320 | 5 | 1,5 | 50 | **8** · **imune a knockback** em postura | **Deixa Monturo** (muro de 1,5 s, bloqueia movimento, 40 px de largura) | **Muralha.** Bloqueia a lane, segura golems rápidos, dá cobertura para o jogador. |
| **Metal** | **Golem Espelho** | 鏡 | 3 ess. + 4 HP | 180 | 8 | 1,0 | 60 | 5 · **reflete 25% do dano perfurante** (devolve ao atacante) | **Deixa estilhaços** que dão **+2 de armadura** a golems aliados na área por 6 s | **Anti-magia / anti-Fogo.** Pune dano elemental bruto e magias de perfuração. |
| **Água** | **Golem Maré** | 潮 | 2 ess. + 3 HP | 180 | 7 | 0,9 | 78 | 1 · **imune a slow** | **Deixa Poça** (raio 60 px, 2 s, **−35% de velocidade** a inimigos) | **Kiter e utilidade.** Lentidão de zona, escolta, rouba posição de rio. |

**Leitura da tabela (consequências de design):**

- O **Golem Raiz** é o melhor custo-benefício em HP por essência; é o golem de
  quem está perdendo e precisa segurar lane. Dividir em dois no fim de vida
  recompensa invocar **cedo**, não tarde.
- O **Golem Brasa** é o golem de **dano em área** e o único que limpa creep wave
  rápido. Tem o menor HP: invocá-lo é uma aposta de tempo.
- O **Golem Rocha** é o único imune a knockback — é o contrapeso ao Charge Gun e
  ao empurrão do Punch. Ele é a resposta a "o modo vira Hellball".
- O **Golem Espelho** existe para punir **spam de magia elemental bruta**: 25%
  do dano perfurante volta. Não é imunidade, é pedágio.
- O **Golem Maré** é o único que nega mobilidade. Contra builds de Água e
  Metal, é obrigatório.

### 4.2 O Golem de Lava — exemplo canônico de IMUNIDADE elemental

O **Golem de Lava** (熔, *róng*) é a **unidade-exemplo** que ensina ao jogador o
que "imunidade elemental" significa neste modo. Ele **não é um sexto elemento**:
é um golem **derivado de Fogo+Terra** que só aparece quando um Fogo e uma Terra
coexistem (ver 4.4).

**Regra exata (não-negociável):**

| Propriedade | Regra |
|---|---|
| **Imunidade a Fogo** | Todo dano cuja `attack_element == FOGO` é **reduzido a ZERO** antes de qualquer outro cálculo (K, armadura, perfuração). Não existe "dano mínimo de 1". |
| **Fogo CURA** | Cada instância de dano de Fogo que o atinge é **convertida em cura de +8 HP** ao próprio Golem de Lava (cap de 24 HP/s). Fogo não é neutro: é **recurso do inimigo**. |
| **Fogo EMPODERA** | Ao receber qualquer instância de Fogo, ganha **Fervura: +15% de dano e +10% de velocidade por 4 s**, acumulando até **3 cargas** (máx. +45% dano / +30% vel., 4 s renováveis). |
| **Custo / stats** | 5 essência + 8 HP · HP **400** · dano **14** · ataque **1,4 s** · vel. **46** · armadura **10** |
| **Ao morrer** | Explode em **Poça de Lava** (raio 80 px, 4 s, **12 de dano/s** a quem estiver dentro, `attack_element = FOGO`). **É o que mata o próprio Golem de Lava? Não** — a poça é de Fogo, e é justamente por isso que ela **não recria** um Golem de Lava (ver 4.4: a receita exige um canal de Terra vivo). |
| **Vulnerabilidade** | **Água ×1,35** (K4) e **Terra ×1,35** (K3 — Terra controla Água, então a receita de Lava é frágil contra Terra por *dupla* exposição: Terra quebra o canal e ainda dá K). **Água cancela Fervura** e aplica -35% de velocidade por 2,5 s. |

**Counterplay documentado (o que REALMENTE machuca o Golem de Lava):**

| Rank | Resposta | Números |
|---|---|---|
| **1** | **Magia de Água** | `Frieza` (Água+Metal) **remove todo o Fervura**, tira **−6 de armadura** por 3 s e usa K4 = 1,35 contra Fogo. |
| **2** | **Golem Maré + Poça** | A Poça de Maré não dá dano, mas o **slow de 35%** com o ataque de 1,4 s e vel. 46 do Golem de Lava o transforma num alvo imóvel. |
| **3** | **Magia de Terra** | `Apego` (Terra+Água) aplica **Enraizar 1,2 s** e **−45% de velocidade**, e usa K3 = 1,35 → 400 HP caem em 2 rotações. |
| **4** | **Perfuração de Metal** | A armadura 10 é o problema. **Ataques de Metal ignoram armadura** (§3.3 K1/G3) e o `K5` (Fogo→Metal) empilha **Fundido −6 de armadura**: leve Metal à lane, não magia. Atenção: o componente de **Fogo** de `Fúria` é **anulado e convertido em cura** — só a parte de Metal conta contra o Golem de Lava. |
| **5** | **Privação de Fogo** | Se o dono do Golem de Lava **não tem o orbe de Fogo ativo** ou o Fogo está em cooldown, o golem não recebe Fervura nem cura. **Nunca deixe o inimigo alimentar o golem de graça** — o erro clássico é jogar Fogo no Lava Golem "para ajudar". |

> **Frase de design:** *"Fogo não é o counter do Golem de Lava; Fogo é o
> combustível dele. O counter é tirar o combustível, a armadura ou a
> velocidade."*

**Feedback obrigatório (o jogador precisa aprender isso na primeira vez):**

- Ao receber Fogo: **escudo branco-rosado (absorção) + som de "abafado" + número
  de cura verde flutuante com o glifo 火 riscado**. Três canais, sempre.
- Ao ganhar Fervura: **anel pastel de Fogo subindo pelas bordas por 0,3 s** +
  tom ascendente (SfxBus) + contador de cargas ao lado da barra de vida.
- Na primeira partida da sessão, o HUD mostra a dica: *"熔 · Fogo cura este
  golem. Use Água ou Metal."* (2–4 s, `Invariant G4`).

### 4.3 Matriz de imunidade / counter (atacante × defensor)

Esta é a **única** tabela de dano elemental do modo. Ela é a tabela 克 (§3.3)
expressa em números, com as exceções de unidade listadas explicitamente.

**Multiplicador base (elemento do ataque × elemento do alvo):**

| atacante ↓ / defensor → | 木 Madeira | 火 Fogo | 土 Terra | 金 Metal | 水 Água |
|---|---|---|---|---|---|
| **木 Madeira** | 1,00 | 1,15 (生 G1) | **1,35** (K2) | 0,80 | 0,85 (生 G5) |
| **火 Fogo** | 1,15 (生 G2) | 1,00 | 1,15 (生 G2) | **1,35** (K5) | 0,80 |
| **土 Terra** | 0,80 | 0,85 (生 G2) | 1,00 | 1,15 (生 G3) | **1,35** (K3) |
| **金 Metal** | **1,35** (K1) | 0,80 | 1,15 (生 G3) | 1,00 | 1,15 (生 G4) |
| **水 Água** | 0,85 (生 G5) | **1,35** (K4) | 0,80 | 1,15 (生 G4) | 1,00 |

> **Leia esta tabela em duas camadas.** O valor **1,15** vale para **unidades**
> (golems), que não recebem *buffs* nomeados: nelas o 生 se expressa como dano
> levemente majorado. Contra **jogadores**, o 生 **não** entra na conta de dano —
> ele se aplica como buff (G1–G5, com os **+20%** da Regra 生) e a célula
> equivalente de dano é **1,00**. Exemplo: Fogo contra um **jogador** de Madeira
> causa 1,00× de dano, mas se o atacante estiver sob `Ternura` (buff 生) o dano
> sobe pelos **+20% do buff**, não pela tabela. A distinção é intencional: o
> jogador sente o 生 como poder ganho e visível, não como número inflado.

**Exceções por unidade (sobrescrevem a matriz):**

| Unidade | Fogo | Água | Terra | Metal | Madeira |
|---|---|---|---|---|---|
| **Golem de Lava 熔** | **0,00 → cura +8 HP e Fervura** | 1,35 | 1,35 | 1,15 (ignora 4 de armadura) | 0,80 |
| **Golem Espelho 鏡** | 1,35 (Fundido −6 arm.) | 1,15 | 1,15 | 0,00 contra perfuração pura (reflete 25%) | 1,35 |
| **Golem Rocha 岩** | 1,15 | 1,35 (+ slow −35%, 2,5 s) | 1,00 | 1,15 | 1,35 (+ Enraizar 0,7 s) |
| **Golem Raiz 根** | **2,00** (queima fácil) | 0,85 | 1,35 | 1,35 | 0,50 |
| **Golem Maré 潮** | 1,35 | 0,50 | 1,35 | 0,85 | 1,15 |
| **Golem Brasa 焰** | 0,00 (imune a queimadura) | 1,35 | 1,15 | 1,35 | 1,15 |

**Fórmula final de dano (referência de implementação):**

```
dano_final = round(  DANO_BASE
                   * K(atacante, defensor)        # 1,35 / 1,00 / 0,80 / 0,00
                   * E(unidade_defensora, atacante) # exceções da tabela acima
                   * (1 - min(0.75, ARMADURA / 100)) )  # armadura mitigação linear, teto 75%
```

**Invariante de balanceamento:** nenhuma unidade pode ter **0,00** contra mais de
um elemento, e nenhuma unidade pode ter **2,00** contra mais de um elemento. O
Golem Raiz é a única exceção de 2,00, e é justamente o golem mais barato — o
risco é o preço do custo baixo.

### 4.4 Sinergia de invocação (por que existe um 6º golem)

O Golem de Lava não é invocado diretamente. Ele nasce de **dois canais vivos**:

> Se um **Golem Brasa (Fogo)** morre dentro de uma **zona de Cinza (生 G2,
> Fogo→Terra)** e o dono tem a receita **Fogo+Terra desbloqueada**, a zona
> consome a Cinza e invoca um **Golem de Lava 熔** no lugar. Custo adicional:
> **0** (o custo já foi pago em dois golems). Cooldown de receita: **45 s**.

Isso realiza o pilar P2 (assimetria por composição) de forma literal: o Lava
Golem é um **prêmio de build**, não um botão no menu.

---

## 5. Magias: o sistema de orbes (2 a 2)

O jogador carrega **cinco orbes** (`五`), um por elemento. Uma magia é formada
por **exatamente dois orbes** — a 式 (fórmula). **A ordem NÃO importa** na regra
inicial: `木+火` e `火+木` são a mesma magia. Isso dá exatamente
`C(5,2) = 10` magias, e cada uma é **única por par não-ordenado**.

### 5.1 As 10 magias — emoção → elementos

Cada magia é nomeada por uma **emoção humana em português**. A escolha não é
poética solta: a emoção descreve **como a magia se comporta**, e o par de
elementos é a causa. Toda magia tem um **papel mecânico distinto** — os 10
papéis juntos cobrem a amplitude estratégica do modo.

| # | Orbes | Magia | Papel | Por que ESTA emoção para ESTES elementos |
|---|---|---|---|---|
| **1** | 木 + 火 Madeira+Fogo | **Êxtase** | **Burst / all-in** | Madeira alimenta Fogo (生 G1). O crescimento vira combustível e a chama estoura de uma vez. Êxtase é o pico: você aposta tudo num instante e depois fica vazio. |
| **2** | 火 + 土 Fogo+Terra | **Amargura** | **Dot de zona / anti-estrutura** | Fogo reduz a cinza, cinza é Terra (生 G2). Amargura é o gosto do que sobra depois que tudo queimou: um resíduo que continua doendo e que **desmancha o que foi construído**. |
| **3** | 火 + 金 Fogo+Metal | **Fúria** | **Anti-armadura / execute** | Fogo funde Metal (克 K5). Fúria é a raiva que atravessa a guarda: ignora defesa e pune quem confiou na própria couraça. |
| **4** | 水 + 火 Água+Fogo | **Melancolia** | **Silence / anti-sustain (CC)** | Água apaga Fogo (克 K4). Melancolia é o oposto exato de Êxtase: o fogo não acende, a cura não vem, e sobra só o vapor. |
| **5** | 木 + 金 Madeira+Metal | **Nostalgia** | **Pull / catch de alvo único** | Metal corta Madeira (克 K1). Nostalgia é a lembrança que te arranca do lugar: puxa o alvo de volta ao ponto onde você quer que ele esteja. |
| **6** | 水 + 金 Água+Metal | **Frieza** | **Anti-magia / perfuração total** | Metal gera Água (生 G4) — o metal frio condensa. Frieza é a ausência total de calor: remove armadura e remove magia ao mesmo tempo, sem drama. |
| **7** | 土 + 金 Terra+Metal | **Inveja** | **Reflect / parry mágico** | Metal nasce da Terra (生 G3) — o minério é o que a terra esconde. Inveja é querer o que o outro tem: eu devolvo o que você me deu. |
| **8** | 木 + 水 Madeira+Água | **Esperança** | **Sustain / heal-over-time** | Água nutre Madeira (生 G5). Esperança é a única emoção do conjunto que **constrói em vez de gastar**: cresce devagar e não tem pico. |
| **9** | 土 + 水 Terra+Água | **Apego** | **Zone control / slow** | Terra barra Água (克 K3). Apego é o que não deixa ir: prende o alvo no lugar e o impede de atravessar. |
| **10** | 木 + 土 Madeira+Terra | **Ternura** | **Summon-support / buff de aliados** | Madeira rompe a Terra (克 K2) — mas quando as duas trabalham juntas, uma cobre e a outra segura. Ternura não machuca: **só fortalece quem está do seu lado**. |

**Cobertura de papéis (auditoria da amplitude estratégica):**

| Papel pedido | Magia que o cumpre |
|---|---|
| Poke | `Frieza` (toque de 90 px que perfura), `Nostalgia` (linha de 260 px) |
| Burst | **`Êxtase`** |
| Escape | `Melancolia` (vapor + esquiva), `Nostalgia` (inverte posições) |
| Zone control | **`Apego`**, `Amargura` |
| Sustain | **`Esperança`** |
| Buff | **`Ternura`** |
| Summon-support | `Ternura` (creeps e golems curados/curados por aura) |
| CC | **`Melancolia`** (silence), `Apego` (root), `Nostalgia` (pull) |
| Anti-creep | `Amargura` (dot em área contra waves) |
| Anti-structure | `Amargura` (+50% contra torres/muros), `Fúria` |
| Anti-magia | **`Frieza`**, `Inveja` |

### 5.2 As 10 magias — números

`MM` = HP máximo. Valores de dano são **brutos** (antes de K, armadura e
exceções de unidade). Escala de referência: mago de início de partida tem
**40 de dano mágico**, crescendo ~**+6 por nível de 道** (ver §7).

| Magia | Orbes | Custo (mana) | Cooldown | Alcance | Dano / Efeito | Duração |
|---|---|---|---|---|---|---|
| **Êxtase** | 木+火 | 40 | 9,0 s | 150 px (cone 70°) | **2,4 × dano mágico** (96 no início) em área, em **1 golpe único**. Aplica **Ignisar** (3/s, 3 s) nos atingidos. | Instantâneo |
| **Amargura** | 火+土 | 35 | 11,0 s | 220 px (arremesso), zona raio 90 px | **1,1 × por segundo** (44/s) na zona por 4 s. **+50% contra estruturas** (torres, muros, Golem Rocha em postura). Deixa núcleo de Cinza ao expirar (生 G2). | 4 s |
| **Fúria** | 火+金 | 45 | 14,0 s | 60 px (melee curto) | **2,0 × dano mágico** (80) e **ignora 100% da armadura** do alvo. **Executa** golem com **≤15% de HP** instantaneamente. | Instantâneo |
| **Melancolia** | 水+火 | 35 | 12,0 s | 120 px | **1,0 × dano mágico** (40) + **Silence 1,5 s** (proíbe invocar magia). **Cancela e extingue** qualquer zona de Fogo no alvo (K4) e **remove buffs de cura** (Fervura, Esperança) por 3 s. Caster ganha **+25% de velocidade** por 1,5 s (vapor). | 1,5 / 3,0 s |
| **Nostalgia** | 木+金 | 30 | 10,0 s | 260 px (linha) | **0,8 × dano mágico** (32). **Puxa** o alvo **140 px** na direção do conjurador em 0,35 s (não é teleporte: **não atravessa parede** e é **cancelável por Guard**). Aplica **Enraizar 0,5 s** ao fim do pull. | 0,85 s |
| **Frieza** | 水+金 | 45 | 16,0 s | 90 px (toque) | **1,6 × dano mágico** (64). **Remove todo buff** do alvo, **−6 de armadura** por 3 s, e aplica **Selo 金** (alvo não pode receber escudos por 4 s). Além disso, magias conjuradas **contra** o alvo (pelo próprio alvo ou por terceiros) custam **+50% de mana** por 1,0 s. | 1,0–4,0 s |
| **Inveja** | 土+金 | 40 | 15,0 s | **autocast** (raio 100 px) | Escudo de **1,8 × dano mágico em absorção** (72) por 3 s que **reflete 60%** de todo dano recebido (magia ou golpe) e **reflete projéteis** (devolve com a velocidade original). **Não reflete** dano de zona no chão. | 3,0 s |
| **Esperança** | 木+水 | 30 | 12,0 s | 200 px (alvo aliado ou self) | Cura **18/s por 5 s** (90 total) e dá **+20% de velocidade de ataque**. Em **golems aliados**, a cura é **+50%** (27/s) e concede **invulnerabilidade a knockback**. | 5,0 s |
| **Apego** | 土+水 | 35 | 13,0 s | 240 px (arremesso), zona raio 110 px | Zona que aplica **−45% de velocidade** e **Enraizar 1,2 s** a quem **entrar** (uma vez por alvo por zona). **Bloqueia dash** através da borda. **Não causa dano** — é negação pura. | 3,5 s |
| **Ternura** | 木+土 | 25 | 8,0 s | 200 px (aura que segue o caster) | Aura de **raio 180 px** que dá **+20% de dano** e **+25% de armadura** a **golems e aliados** (não a si mesma). Golems dentro da aura **regeneram 3% do HP máximo por segundo** e **não sofrem knockback**. | 6,0 s |

**Regras numéricas transversais das magias:**

1. **Nenhuma magia cura e dá dano ao mesmo tempo.** Sustain (`Esperança`) e dano
   (`Êxtase`) são escolhas exclusivas por rotação — é o que impede uma magia de
   ser sempre correta.
2. **Toda magia tem wind-up de 0,25–0,45 s** (Êxtase 0,45 s; Frieza 0,25 s;
   Apego 0,35 s) — telegrafado com o **selo 式** desenhado no chão e o glifo dos
   dois orbes. Nunca há dano sem aviso (`Invariant G4`).
3. **Hit-stop:** 40 ms em acerto comum, **80 ms** em `Êxtase`, `Fúria` e
   `Inveja` refletindo (impactos importantes, `Invariant G1`).
4. **Nenhum CC dura mais de 1,5 s em jogador.** Root, silence, enraizar: teto
   de 1,5 s por aplicação. Golems podem receber CC mais longo (até 3 s), porque
   não têm input para frustrar.
5. **Dano de magia em estrutura** (`Amargura`, `Fúria`): +50% e −50%
   respectivamente. Magias de utilidade (`Apego`, `Esperança`, `Ternura`) causam
   **0** em estrutura — cada magia tem um alvo claro.

### 5.3 Independência de ordem (regra inicial) e evolução futura

**Regra inicial (esta é a regra do modo):** a receita é um **par não-ordenado**.
A UI mostra sempre o par **em ordem canônica do ciclo 生** (木 → 火 → 土 → 金 →
水), nunca na ordem em que o jogador clicou. Consequência: 10 receitas, não 20,
e **zero fadiga de memorização**.

**Evolução pretendida (não implementar agora — Tier 2):** quando o modo já
estiver estável, habilitar **combinações ordenadas** como *segunda camada*:

| Camada | Regra | Quantidade | Estado |
|---|---|---|---|
| **Tier 1 (atual)** | Par não-ordenado | 10 magias | `element_rules.order_matters = false` |
| **Tier 2 (futuro)** | Par **ordenado**: o **primeiro orbe** é a "raiz" (define a natureza), o **segundo** é o "veículo" (define a entrega) | +20 receitas | `order_matters = true`, cooldown global de 0,6 s entre orbes |
| **Tier 3 (especulativo)** | Receita de 3 orbes para a ultimate do 道 | +5 | Só se o Tier 2 provar que vale |

**Regra de segurança do Tier 2:** as 10 receitas não-ordenadas **continuam
existindo** e continuam sendo o piso. O Tier 2 apenas **adiciona** variações
(uma magia ordenada é uma **especialização** de uma das 10, nunca uma magia
exclusiva nova). Isso preserva P3: um jogador que só aprendeu o Tier 1 continua
competitivo — perde eficiência, não acesso.

**Como a UI comunica a receita atual (2 orbes):**

| Elemento de UI | O que mostra | Onde |
|---|---|---|
| **Roda de orbes 行** | 5 posições em pentágono (uma por elemento), cada uma com o hanzi + forma. Orbe **ativo** = aceso e maior; orbe em **cooldown** = anel de recarga em volta | Inferior esquerdo |
| **Anel de receita 式** | Os **dois orbes selecionados** aparecem no centro do anel, com o **hanzi da magia** resultante entre eles. Se a receita estiver indisponível (cooldown/mana), o anel fica com borda tracejada amarela (`#FFD23F` = Aviso) | Centro inferior |
| **Prévia de efeito** | Texto curto de 4 palavras + ícone de papel (`burst`, `zona`, `cura`...) sob o nome da magia. **Nunca só a cor** (C3) | Sob o anel |
| **Glifo flutuante** | Enquanto a magia está em wind-up, o `式` + o nome aparecem flutuando sobre o caster para os rivais lerem | Sobre o personagem |
| **Avatares dos orbes** | Cada orbe, quando selecionado, muda a **forma do rastro de movimento** do próprio jogador (barra/onda/quadrado...). Leitura elemental sem UI | No mundo |

### 5.4 Modelo de input

| Entrada | Teclado/Mouse | Controle | Comportamento |
|---|---|---|---|
| **Selecionar orbe (slot 1)** | `1` `2` `3` `4` `5` | D-Pad (4) + LB | Seleciona o orbe daquele slot. O orbe selecionado vira o **slot 1** do anel. |
| **Selecionar orbe (slot 2)** | Mesmas teclas com **Shift** | D-Pad + RB | Define o **slot 2**. Se o slot 1 já estiver definido, selecionar o mesmo orbe **não faz nada** (não existe auto-par). |
| **Trocar slot 1 ↔ slot 2** | `Q` | Botão Oeste (X) | Inverte a ordem visual (não muda a magia — ordem não importa no Tier 1). |
| **Ciclar orbes** | Roda do mouse | Analógico Direito (giro) | Alternativa de fluxo: gira o pentágono 行 e atribui os slots ao soltar |
| **Invocar a 式** | **Clique Direito** | **RT (gatilho direito)** | Resolve a magia. Exige **2 orbes** selecionados + mana + cooldown do par pronto. Wind-up 0,25–0,45 s. |
| **Cancelar seleção** | `Escape` (1×) | Botão Leste (B) | Limpa os dois slots |
| **Mirar** | Mouse | Analógico Direito | Direção do `式` (a mira é **determinística**, nunca "auto-dirigida" — ver crítica 7 do roadmap) |
| **Invocar golem** | `Z` → roda de 令 | Botão Norte (Y) + roda | Abre a roda de `令`; 5 posições (um golem por elemento); confirma com o mesmo botão |
| **Recall de golem** | `X` | Botão Oeste (X) + D-Pad ↑ | Traz **1** golem de volta (cooldown 30 s); não cura, só reposiciona |

**Convivência com ações básicas e itens (invariantes I1/I2/I3):**

| Ação básica | Estado neste minigame | Justificativa documentada |
|---|---|---|
| **Punch** | **Mantido.** Melee 40 px, knockback 24, hit-stop 40 ms, cooldown 0,4 s | Preserva I2 (personagem sem item tem as ações básicas) e resolve o micro-espaço: dar o último golpe em golem, empurrar o rival para fora do ripple elemental, negar camp. |
| **Guard** | **Mantido.** Escudo azul, −80% de knockback, movimento −50% | É a resposta legível a `Nostalgia` (o pull é cancelável por Guard) e a `Ternura` (buff não impede golpe). Sem Guard o modo vira "quem acerta `Nostalgia` primeiro". |
| **Dash** | **Restrito.** Mantido, mas com **cooldown 1,30 s** (o dobro do padrão 0,65 s) | A mobilidade é o **recurso de Água** (§3.1: Água = fluxo). Se o Dash básico for tão bom quanto o padrão, `Melancolia` e o repertório de Água perdem valor. O Dash continua existindo e continua invulnerável a knockback (I1 respeitado: **restrito, documentado**, nunca removido). |

| Item | Slot | Uso primário | Uso secundário |
|---|---|---|---|
| **Charge Gun** | 1 | Segurar para carregar (0,55 s cooldown), dispara orbe que **empurra** de 16→44 conforme a carga | — |
| **Teleport Gun** | 2 | Lança orbe (6 s ativo); **2ª pressão** teleporta até o orbe | Atingir rival **troca as posições** (validado no servidor, `Invariant N4`) |
| **Selos de Cinco Moedas** (novo, opcional no pool) | 1 ou 2 | **放** · Descarta as cartas de receita atuais e **zera o cooldown dos dois orbes** usados (cooldown do item: 25 s) | **藏** · Guarda os 2 orbes atuais como **receita fixada** por 12 s; a roda não pode mudar até o fim (protege contra erro de input em luta) |

- **Configuração:** `MatchSettings.item_slots = 2`,
  `items_pool = ["charge_gun", "teleport_gun", "five_coins"]` (os dois primeiros
  por padrão; o terceiro entra quando a Fase 2 do roadmap (§3) estiver pronta).
- Cada item tem **uso primário e secundário** (I3) e **nenhum item reproduz uma
  ação básica** (I3) nem substitui uma magia — o `Selos de Cinco Moedas` atua
  sobre a **economia de orbes**, não sobre o efeito da magia.
- `punch_enabled = true`, `guard_enabled = true`, `dash_enabled = true` com
  `dash_cooldown_multiplier = 2.0` (novo campo proposto em `MatchSettings`).

---

## 6. O rio elemental (mecânica-assinatura)

O **rio 河** é o que impede o modo de virar duas torres trocando sopapos. Ele
periodicamente **atravessa a lane** e reescreve o mapa tático: nega posição,
entrega poder e pune quem ignora o relógio.

### 6.1 Tempo e ciclo

| Parâmetro | Valor | Justificativa |
|---|---|---|
| **Intervalo entre rios** | **45 s** (do fim do anterior ao início do próximo) | Um rio por ~2 ondas de golems. Longo o bastante para uma luta decidir algo; curto o bastante para o jogador sempre estar esperando o próximo |
| **Ciclo completo** | **225 s** (5 rios × 45 s) | Um ciclo 生 completo. Partidas de 1v1 duram 3–4 ciclos (11–15 min) |
| **Wind-up / telegraph** | **4,0 s** | Justiça: 4 s é tempo de recuar, de terminar uma invocação ou de **se posicionar para pegar o powerup**. Nunca menos que 3 s |
| **Duração do fluxo** | **8,0 s** | Tempo suficiente para atravessar a lane inteira e ainda sobrar 2 s de "lane fechada" |
| **Retorno ao calmo** | imediato após 8,0 s | — |

**Ordem do ciclo:** o rio percorre o ciclo 生 em ordem **fixa e memorizável**:

> **木 → 火 → 土 → 金 → 水 → (repete)**

**Como o elemento é escolhido (recomendado e justificado):** **previsível com
desvio**. Na virada do ciclo, o servidor escolhe o próximo elemento com:

- **65%** de chance: o **próximo do ciclo 生** (previsível → permite planejar
  build e rotação de golem).
- **35%** de chance: um **salto de 2 posições** (surpresa → impede decorar o
  cronograma e força adaptação).

**Por que não aleatório puro, por que não previsível puro:**

| Modelo | Problema |
|---|---|
| Aleatório puro | O jogador não pode planejar build em torno de um elemento. O rio vira loteria; contradiz P2 (assimetria por build). |
| Previsível puro | Vira cronograma executado no automático; o rio perde a função de "evento" e vira rotina. |
| **Previsível com desvio (escolhido)** | O jogador pode **investir** em 1–2 elementos com confiança (65% de acerto) e ainda precisa **ler** a situação nos 35%. O RNG é **semeado no início da partida e replicado no handshake** (§10), então todos veem a mesma sequência. |

**Anúncio (3 canais, sempre):**

1. **Visual:** glifo do elemento + `河` no centro da tela por 2,0 s, com o
   **caminho do rio desenhado no minimapa** com 4,0 s de antecedência.
2. **Sonoro:** som de água subindo (SfxBus), pitch subindo nos últimos 1,5 s.
3. **Háptico:** `Input.start_joypad_vibration` curto (0,15 s) nos 3 marcos: 4 s,
   2 s e 0 s.

### 6.2 Regra do fluxo: o rio RESTRINGE posição

Enquanto o rio flui, **entrar e permanecer nele é proibitivo, mas não letal
instantâneo**. A regra exata:

| Efeito | Valor | Observação |
|---|---|---|
| **Dano por segundo** | **6% do HP máximo por segundo** | Em um jogador com 1100 de HP: **66/s**. Não mata em 1 s; mata em ~15 s (mais do que os 8 s de fluxo). **Nunca é a causa da morte** — a morte exige que o jogador ignore o rio por muito tempo ou já esteja ferido. |
| **Empurrão** | **260 px/s** empurrando para a **margem mais próxima** | Empurrão contínuo (força, não impulso). É impossível "atravessar o rio": a força excede a velocidade máxima andando (220 px/s) |
| **Bloqueio de dash** | **Dash não atravessa o rio** | Ao entrar na área durante um Dash, o impulso horizontal é zerado e a força de 260 px/s assume. O Dash vira um "toca e volta" |
| **Bloqueio de teleporte** | **Teleport Gun não funciona através do rio** | O orbe do Teleport **morre ao tocar o rio** (com estalo visual ciano) — evita atravessar a lane de graça |
| **Golems** | **Não são empurrados** (têm peso) e **não sofrem dano do rio**; recebem apenas ressonância/antipatia conforme §6.4 | Golems são a única forma de manter presença na lane durante o rio |
| **Projéteis** | Atravessam normalmente | O rio não é uma parede: é uma zona hostil a **pessoas** |

**Consequência tática (o que isso produz no jogo):**

1. **Janela de negação de lane:** por 8 s a cada 45 s, a lane fica **dividida em
   duas margens**. Quem está do lado "errado" não pode voltar.
2. **Rotação forçada:** a rotação deixa de ser escolha e passa a ser
   **obrigatória**. Isso cria ritmo — a partida respira em ondas de 45 s.
3. **Recuo de golem vira decisão:** como o rio não empurra golems, um golem
   deixado na lane **continua empurrando** enquanto o dono recua. Invocar antes
   do rio é a jogada correta; invocar durante é jogar essência fora.
4. **Punição por ganância:** o dano de 6%/s é calibrado para que **ficar 3 s no
   rio custe 18% do HP** — caro, mas sobrevivível se o prêmio valer. É
   exatamente o trade-off do §6.3.

> **Anti-frustração:** como o dano é percentual e o empurrão é 260 px/s, o rio
> **nunca mata instantaneamente**, nunca rouba o controle por mais de ~0,4 s
> (tempo de sair), e nunca é invisível. Ele **nega**, não executa.

### 6.3 O rio CONCEDE o powerup do seu elemento

Ao completar **2,0 s de fluxo**, o rio deixa **1 powerup 河 na margem oposta à
direção de onde veio** (ou seja, na margem "de trás" do rio, o lado que ele
acabou de deixar para trás — o lugar mais perigoso de alcançar de propósito).

| Parâmetro | Valor |
|---|---|
| **Posição** | Ponto fixo da margem, a **24 px da borda** do fluxo (dentro da zona de perigo: pegar exige entrar no rio) |
| **Janela de coleta** | O powerup aparece aos **2,0 s** e **desaparece aos 10,0 s** (ou seja, sobrevive **2 s após o rio baixar** — há uma janela honesta, mas apertada) |
| **Duração do buff** | **12,0 s** |
| **Quantidade** | 1 por rio (2 em FFA) |
| **Coleta** | Instantânea ao toque (sem canal). Se dois jogadores tocam no mesmo frame, o servidor decide por `seq` (§10) |

**O que cada powerup faz (por elemento):**

| Elemento | Powerup 河 | Efeito exato | Duração |
|---|---|---|---|
| **木 Madeira** | **Seiva Viva** | +40% velocidade de ataque · **+2% HP/s** de regeneração · golems aliados no mapa ganham **+20% HP máximo** (retroativo, capado no novo máximo) | 12 s |
| **火 Fogo** | **Brasa Interior** | +35% de dano mágico · todo acerto aplica **Ignisar 3/s por 3 s** · zonas de Fogo duram **+50%** | 12 s |
| **土 Terra** | **Pele de Barro** | **Imunidade total a knockback** e a pull · **+50 de armadura** · ataques aplicam **−20% de velocidade** por 1 s | 12 s |
| **金 Metal** | **Fio Afiado** | **Ignora 60% da armadura** do alvo · **+25% de dano em alvo único** · **+50% de dano em estruturas** | 12 s |
| **水 Água** | **Correnteza** | **+30% de velocidade** e **dash com cooldown 0,35 s** · imunidade a slow · **−30% de dano recebido de zona** | 12 s |

**Trade-off risco/recompensa (declarado, não acidental):**

| | Risco | Recompensa |
|---|---|---|
| **Dano** | Entrar no rio custa **6%/s**. Pegar o powerup cedo (aos 2,0 s) significa **passar ~2,5 s dentro do rio = 15% do HP** | Um buff de 12 s que, em 1v1, vale **uma rotação completa de luta** (2–3 magias) |
| **Posição** | O powerup fica na margem **de trás** do rio: pegá-lo te deixa **no lado errado** da lane se o rival está avançando | Em troca, você **escolhe** em que margem lutar — e o rival pode ter que atravessar quando o rio baixar |
| **Inversão de prioridade** | Oportunidade de ouro para o **adversário** te punir (você está com 85% de HP e fora de posição) | Oportunidade de **virar** uma lane perdida sem esperar 45 s |

> **Regra anti-degeneração:** o powerup **nunca** é obrigatório. Um jogador que
> ignora 100% dos powerups e apenas recua durante o rio não perde a partida por
> isso — perde **tempo**, não vida. É uma decisão de risco, não um QTE.

### 6.4 O rio e os golems (imunidade / ressonância)

| Elemento do rio | Efeito em golem do MESMO elemento | Efeito em golem do elemento CONTROLADO (克) | Efeito em golem do elemento que CONTROLA o rio |
|---|---|---|---|
| **木 Madeira** | **Ressoa:** +40% dano, +25% velocidade, **cura 5% HP/s** | Golem **Fogo**: +25% dano (生) | Golem **Metal**: **−35% dano**, e Metal **não pode** usar armadura dentro do rio |
| **火 Fogo** | **Ressoa:** +40% dano (aplica Ignisar 3/s), imune a dano de rio | Golem **Terra** deixa de curar | Golem **Água**: **perde 40% do HP máximo por segundo** enquanto estiver no rio (K4 duro) — a única regra do rio que pode matar uma unidade |
| **土 Terra** | **Ressoa:** +50% HP efetivo (mitigação), imune a knockback, zonas de Terra duram +50% | Golem **Água**: **parado** (bloqueio duro, como K3) | Golem **Madeira**: sofre **Enraizar contínuo** (não se move dentro do rio) |
| **金 Metal** | **Ressoa:** armadura **dobra**, dano perfura 100% da armadura do alvo | Golem **Madeira**: +2 de dano por hit, sem regeneração | Golem **Fogo**: **armadura = 0** dentro do rio (K5) |
| **水 Água** | **Ressoa:** +25% velocidade, **imune a slow**, aplica slow de 25% a quem o atacar | Golem **Fogo**: **apagado** — perde Ignisar e Fervura, −30% dano | Golem **Terra**: **não pode atravessar** o rio (é empurrado como um jogador) |

**Regra geral do rio × golem:** o rio **não dá dano a golems** (eles têm peso e
presença). Ele aplica **ressonância** (+40% para o mesmo elemento) e
**antipatia** (efeitos de K). Isso mantém os golems úteis durante o rio sem
transformá-los em vítimas.

### 6.5 Potencial de comeback e anti-snowball

| Mecanismo | Como funciona | Anti-snowball? |
|---|---|---|
| **Ciclo previsível** | Pontos fortes de um elemento sempre chegam. Um jogador atrás **sabe quando** sua janela vem | ✅ O perdedor tem um relógio a favor |
| **Powerup na margem errada** | O powerup fica do lado que o líder abandonou. O perdedor, que já está recuado, está **mais perto** dele | ✅ Vantagem posicional ao perdedor |
| **Dano percentual** | 6%/s fere o líder tanque e o perdedor frágil **igualmente** — mas o líder tem mais a perder em tempo de lane | ✅ Neutro-positivo |
| **Golem não é empurrado** | O perdedor pode deixar **golems baratos (Raiz, 2 ess.)** segurando a lane enquanto recua, negando o push do líder | ✅ Barato para quem tem pouco ouro |
| **Ressonância de elemento** | O buff de +40% do rio iguala o dano do perdedor ao do líder por 8 s, independentemente de ouro | ✅ Poder desvinculado de ouro |
| **Teto de 3 golems** | O líder não pode converter vantagem em exército infinito | ✅ Limita snowball |
| **Torres não caem para creep** | Só magia (`Amargura`, `Fúria`) e jogador derrubam estrutura: o líder não vence sozinho de push passivo | ✅ |

---

## 7. Progressão, especializações e builds

### 7.1 Eixos de expressão

A criatividade do jogador se expressa em **quatro eixos**, todos escolhidos
**dentro da partida** (não há loadout pré-partida obrigatório):

| Eixo | O que é | Como muda o jogo |
|---|---|---|
| **A) Afinidade de orbe (attunement)** | Ao longo da partida você ganha **pontos de afinidade** (1 por abate, 1 por golem morto pelo rival, 2 por estrutura). Cada ponto investido em um elemento dá **+6% de efeito** daquele elemento (dano, cura, duração) e **−2% de cooldown** das magias que o contêm | Um mago com 5 pontos em Fogo faz `Êxtase` e `Fúria` 30% mais fortes — e as magias sem Fogo ficam **relativamente** piores. A especialização tem custo de oportunidade real |
| **B) Papel: invocador vs. mago** | **Essência** (recurso de invocação) e **Mana** (recurso de magia) competem pelo mesmo ouro de compra de itens e pela mesma atenção | Invocador tem lane sempre empurrando e luta atrás de golems; mago tem luta direta e golem só de apoio |
| **C) Itens (2 slots)** | 1 item defensivo/utilitário + 1 ofensivo/mobilidade. Cada item tem primário e secundário (I3) | Escolha concreta e legível: Charge+Teleport (agressivo), Selos+Charge (econômico), Selos+Teleport (controle) |
| **D) Caminho (道)** | Uma escolha de **um entre cinco** caminhos, feita no minuto **4:00** da partida. Cada caminho tem **3 nós** (nos minutos 4, 7 e 10) e um **nó final no minuto 13** | É a "árvore de talentos", mas com 4 decisões, não 40. Cada nó é um número, não um parágrafo |

### 7.2 Os cinco caminhos 道

| Caminho | Hanzi | Nó 1 (4:00) | Nó 2 (7:00) | Nó 3 (10:00) | Final (13:00) |
|---|---|---|---|---|---|
| **道 do Cultivo** | 生 | Essência +20% | Golems +15% HP | Invocação −20% custo | Golems ganham **Ressoa Permanente** com o elemento do último rio |
| **道 da Chama** | 火 | +8% dano mágico | +1,0 s de duração em zonas | `Êxtase` +15% dano | `Êxtase` **não tem cooldown** por 1 uso a cada 60 s |
| **道 da Muralha** | 岩 | +10 de armadura | Guard reduz 90% de knockback | Estruturas +20% HP | **Inveja** reflete 100% por 3 s (cooldown dobrado) |
| **道 da Lâmina** | 金 | +8% dano em alvo único | Perfuração +15% | `Fúria` executa até 25% de HP | **Fúria** não tem custo de mana por 1 uso a cada 45 s |
| **道 da Corrente** | 水 | +10% velocidade | Dash cooldown −30% | Slow +20% | `Melancolia` silencia por **2,5 s** (acima do teto normal de 1,5 s — **exceção documentada**) |

> **Regra dura:** o único CC acima do teto de 1,5 s em jogador é o nó final do
> **道 da Corrente**, e ele exige **10 minutos de investimento**. Está
> documentado aqui exatamente porque quebra uma regra — regra quebrada sem
> registro é bug de design.

### 7.3 Builds de exemplo (3 completas)

#### Build 1 — **"Cultivador do Rio"** (invocador / sustain)

| Campo | Valor |
|---|---|
| **Orbes de afinidade** | 木 Madeira (5 pts) · 土 Terra (3 pts) |
| **Magias prioritárias** | **Ternura** (buff de golems) → **Esperança** (cura de golem +50%) → **Amargura** (zona anti-estrutura) |
| **Golems** | **Golem Raiz** como linha de frente e **Golem Rocha** para travar a lane. Nunca invoca Brasa |
| **Itens** | Charge Gun (empurrar o rival para fora da lane) + **Selos de Cinco Moedas** (fixar a receita `木+土` com **藏**) |
| **Caminho 道** | 生 (Cultivo) |
| **Padrão de jogo** | Invoca 2 Raiz **antes** do rio (eles não param). Troca `Ternura` nos golems para +20% dano / +25% armadura e regeneração de 3%/s. Fica **atrás** da própria linha. Quando o rival tenta limpar os golems, usa **Amargura** para punir o agrupamento. Ganha a partida **afogando o rival em lane**, nunca duelando |
| **Fraqueza explorável** | `Fúria` (Fogo+Metal) executa golems ≤15% HP e ignora armadura; `Melancolia` remove `Esperança`. Contra este build, jogue Água |
| **Por que é forte** | `Ternura` (25 mana, 8 s CD) + golems baratos (2 ess.) = lane sempre empurrando a custo mínimo |

#### Build 2 — **"Vidraça"** (mago poke / zone control)

| Campo | Valor |
|---|---|
| **Orbes de afinidade** | 水 Água (4 pts) · 金 Metal (4 pts) |
| **Magias prioritárias** | **Apego** (root de zona) → **Frieza** (remove buff + selo 金) → **Melancolia** (silence + extinção) |
| **Golems** | **Golem Maré** (slow de Poça) e **Golem Espelho** (pedágio contra magia) |
| **Itens** | Teleport Gun (escape + troca de posição) + Charge Gun (empurrar para dentro do `Apego`) |
| **Caminho 道** | 水 (Corrente) |
| **Padrão de jogo** | Nunca entra em lane aberta. Aplica **Apego** no gargalo da lane, força o rival a lutar **dentro da zona de −45% velocidade** e **Enraizar 1,2 s**. Fecha com **Frieza**: remove armadura e escudos. Usa o Teleport **apenas** de escape (o rio bloqueia teleporte — sabe disso e joga com isso) |
| **Fraqueza explorável** | Terra dá K3 1,35 contra Água e **para golems de Água por 1 s**; `Êxtase` mata antes do `Apego` armar. Contra este build, jogue Terra+Fogo |
| **Por que é forte** | Três magias de negação (root, silence, removal) tornam impossível "trocar dano" com ele |

#### Build 3 — **"Bigorna"** (anti-golem / anti-armadura)

| Campo | Valor |
|---|---|
| **Orbes de afinidade** | 火 Fogo (4 pts) · 金 Metal (5 pts) |
| **Magias prioritárias** | **Fúria** (ignora 100% da armadura, executa golem) → **Êxtase** (burst de luta) → **Inveja** (reflect como defesa) |
| **Golems** | **Golem Espelho** (reflete 25% do dano perfurante) + **Golem Brasa** (limpar wave) |
| **Itens** | Charge Gun + Teleport Gun (build de luta direta, sem economia) |
| **Caminho 道** | 金 (Lâmina) |
| **Padrão de jogo** | Deixa o rival empurrar lane. Cada golem que cruza a linha média recebe **Fúria**: 100% de armadura ignorada + execução a ≤15% de HP. **Nunca luta com golem na frente** — luta **depois** que o golem morre. Usa **Inveja** para sobreviver ao burst de `Êxtase` e devolver 60% |
| **Fraqueza explorável** | `Melancolia` silencia Fúria; o pull de `Nostalgia` ignora Guard; e `Inveja` **não reflete dano de zona** — `Amargura` e `Apego` furam o escudo. Contra este build, jogue Água+Terra (o "Vidraça") |
| **Por que é forte** | Um build de 3 magias que resolve exatamente o meta de invocadores, e roda sem nenhum ouro de economia |

### 7.4 A diversidade vem de COMPOSIÇÃO, não de lista

| Fonte de diversidade | Números |
|---|---|
| **Composição elemental** | 5 elementos → **10 pares** → cada build tem **1 par dominante** = 10 identidades distintas |
| **Investimento de afinidade** | Distribuição de ~13 pontos entre 5 elementos: **concentrado** (mago) vs. **espalhado** (flexível) |
| **Papel** | Invocador (essência) vs. Mago (mana) vs. Híbrido = **3 arquétipos** |
| **Itens** | Pool de 3 com 2 slots = **3 combinações** úteis |
| **Caminhos 道** | **5** caminhos × 4 nós |
| **Tamanho do conjunto de magias** | **10, fixo, igual para todos** |

> **Compromisso público:** o número de magias **não cresce**. Toda profundidade
> adicional vem de composição, timing e do rio. Se algum dia for proposto um 6º
> elemento ou uma 11ª magia, a resposta padrão é **não** — e a proposta precisa
> derrubar um destes números, não adicionar.

---

## 8. Modos: 1v1, 2v2, All x All

### 8.1 Comparativo

| | **1v1 — "O Duelo"** | **2v2 — "O Rio Partilhado"** | **FFA — "Todos contra Todos"** |
|---|---|---|---|
| **Jogadores** | 2 | 4 (2 times) | 3–4 (cada um por si) |
| **Status** | **PRIMÁRIO (esport)** | Secundário | Secundário |
| **Formato do mapa** | Retângulo **simétrico rotacional 180°**, 1 lane diagonal, 2 camps (um por lado), rio perpendicular à lane | Mesmo mapa do 1v1 com **lane 40% mais longa** e **1 camp extra por lado** | Mapa **radial**: 1 lane circular/anel, 4 bases nas diagonais, **centro aberto** com os camps |
| **Lanes** | **1** | **1** (dupla na mesma lane) | **1 anel** com 4 entradas |
| **Condição de vitória** | **2 estruturas** (a base do rival tem 2 torres + 1 núcleo). Derruba o núcleo | **3 estruturas** (núcleo do time rival) | **Pontos em 12 minutos**: 1 por abate, 2 por golem do rival, 3 por estrutura, 5 por núcleo. Mais pontos vence; empate → **morte súbita** de 90 s com torres desativadas |
| **Duração alvo** | **11–15 min** | **14–18 min** | **12 min fixos** |
| **Por que é divertido** | Cada erro é seu. Leitura pura de oponente, sem desculpa de time. O rio cria ritmo e o duelo tem **macro** | Comunicação real: um segura lane, outro faz rio. Duas builds que se cobrem (ex.: Cultivador + Vidraça) | O rio vira **rei-maker**: alianças tácitas contra o líder e a terceira colocação decide. Muito conteúdo por minuto |
| **Rio: frequência** | **45 s** | **40 s** (5 s mais rápido, o time precisa coordenar) | **35 s** |
| **Rio: powerups** | **1** | **2** (um por margem) | **2** (sempre 2 margens opostas) |
| **Rio: dano no fluxo** | 6% HP/s | 6% HP/s | **5% HP/s** (menos punitivo: em FFA não há "margem segura" garantida) |
| **Teto de golems** | **3** por jogador · 6 globais | **4** por jogador · 10 globais | **3** por jogador · 12 globais |
| **Ouro por segundo** | 1,0 | **0,85** por jogador (menos ouro individual, mais dependência de time) | **1,2** (partida curta precisa de ritmo) |
| **XP / afinidade** | 1,0× | **1,15×** (compartilhamento próximo dá 25% ao aliado) | **0,8×** (partida curta) |
| **Estruturas** | 2 torres + núcleo (HP 600 / 3000) | 3 torres + núcleo (HP 700 / 4000) | Núcleo por jogador (HP 2000, sem torres) |
| **Morte** | Respawn **14 s** + 4 s por nível de 道 | Respawn **16 s** | Respawn **12 s** |
| **Regra especial** | Nenhuma | **Ressuscitar aliado**: gastar 60% da mana revive o aliado no local em 2 s (1× por partida) | **Handicap do líder**: quem tem 6+ pontos de vantagem recebe **−15% de dano** até alguém encostar (anti-snowball explícito) |
| **Recompensa de time** | — | Aliados a ≤180 px ganham **25% do ouro** do abate um do outro | — |
| **Observação / espectador** | Placar com ouro, essência, afinidade e **próximo elemento do rio** sempre visível | Placar por time + indicador de combo (abates em ≤10 s = +10% ouro) | Placar com distância de pontos e **tempo restante** em destaque |

### 8.2 Enquadramento explícito

- **1v1 é o esporte.** Toda calibração de números deste documento é feita
  **para o 1v1**. 2v2 e FFA ajustam **taxas** (rio, ouro, teto de golem) mas
  **nunca** mudam dano, HP ou cooldown de magia. Isso garante que aprender uma
  magia no 1v1 valha no 2v2 — e mantém o balanceamento com **um só conjunto de
  números**.
- **2v2 e FFA são secundários por escopo, não por qualidade.** Eles existem para
  (a) dar entrada ao público de time e (b) **ensinar** o 1v1: quem joga 2v2
  aprende a ler o rio e a build de duas composições antes de duelar.
- **Suporte ao time, em concreto:** o 2v2 tem **respawn de aliado**, **divisão de
  ouro em proximidade** e **powerups em duas margens**. Nada disso existe no
  1v1. O time não é um 1v1 dobrado — tem mecânicas próprias.
- **Progressão de entrada:** o fluxo recomendado é
  `FFA (aprender magias e rio) → 2v2 (aprender coordenação e composição) →
  1v1 (o esporte)`. O map maker (seção 9) existe para o público que quer
  **construir** o campo do 2v2 antes de competir no 1v1.

---

## 9. Map maker

O map maker é **produto de primeira classe**. Ele não é uma ferramenta de
debug: é o convite ao público de time ("desenhe o mapa em que vocês vão jogar") e
a garantia de que o 2v2 terá mapas feitos **para** coordenação.

### 9.1 O que um jogador pode autorizar

| Categoria | O que dá para fazer | Limites |
|---|---|---|
| **Terreno** | Pintar chão, parede, arbusto, água rasa, **leito de rio** | Paredes não podem criar bolsão fechado sem spawn (validado) |
| **Emissores elementais** | Colocar até **3 emissores** no mapa, um por elemento, que dão **+10% de efeito** daquele elemento a quem estiver num raio de 120 px | Máx. 3; **não pode haver emissor do mesmo elemento nas duas metades** (simetria) |
| **Camps de golem** | Posicionar pontos de invocação selvagem (golems neutros que dão ouro a quem matar) | **2 por lado, simétricos**, a ≥200 px da lane e ≥300 px da base |
| **Marcadores** | Spawn A/B, base/núcleo, torres, **âncora do rio**, ponto do powerup | Exatamente **1 âncora de rio** por mapa; se ausente, o validador **insere** uma perpendicular no meio da lane |
| **Decoração** | Tiles de tema, **sem função de jogo** | Não pode alterar leitura (não pode usar a cor pastel de um elemento em tile decorativo — §2.4, regra 6) |
| **Regras do mapa** | Intervalo do rio (30–60 s), duração do fluxo (6–10 s), teto de golems (2–4), ouro/s (0,8–1,3) | Só dentro da faixa; fora da faixa o validador **rejeita** (mapas extremos não entram no pool público) |

### 9.2 Vocabulário de tiles e brushes

| Tile | ID | `layer` | Jogável | Efeito de jogo |
|---|---|---|---|---|
| Chão neutro | `fl_ground` | `terrain` | ✅ | — |
| Parede | `fl_wall` | `terrain` | ❌ | Bloqueia movimento e projéteis |
| Arbusto | `fl_bush` | `terrain` | ✅ | Esconde o nome/barra de vida; atravessável por magia |
| Água rasa | `fl_shallow` | `terrain` | ✅ | **−20% de velocidade**, conta como **terreno de Água** (生/克) |
| Leito do rio | `fl_riverbed` | `terrain` | ✅ | Onde o rio 河 corre; define o traçado |
| Margem | `fl_bank` | `terrain` | ✅ | Único lugar onde o powerup 河 pode nascer |
| Spawn | `fl_spawn` | `markers` | ✅ | Simetria obrigatória |
| Base / Núcleo | `fl_core` | `markers` | — | Estrutura final |
| Torre | `fl_tower` | `markers` | — | Estrutura (3 por lado no 2v2) |
| Camp | `fl_camp` | `markers` | ✅ | Golem selvagem neutro |
| Emissor elemental | `fl_emitter` | `emitters` | ✅ | +10% de efeito do elemento |
| Âncora do rio | `fl_river_anchor` | `markers` | ✅ | Direção e ponto onde o rio nasce |

**Brushes:** pincel quadrado 1×1 / 3×3 / 5×5, **linha reta** (para corredores),
**retângulo preenchido** (para bases) e **espelho automático** (pinta de um lado e
o editor replica em **rotação 180°** — a ferramenta de simetria é o caminho
padrão, não a exceção). O editor tem um botão **"Simetrizar agora"** que roda o
validador de simetria e corrige divergências.

### 9.3 Validação automática (o mapa só é publicável se passar)

| # | Regra | Como é checada | Falha = |
|---|---|---|---|
| **V1** | **Simetria de spawn (1v1)** | Para cada tile/marcador da metade A, existe o equivalente em **rotação 180°** na metade B (tolerância zero) | ❌ rejeita |
| **V2** | **Conectividade de lane** | Flood fill do spawn A **alcança** o núcleo B sem atravessar parede; caminho com **largura mínima 3 tiles (48 px)** | ❌ rejeita |
| **V3** | **O rio cruza a lane** | A reta do leito (`fl_riverbed`) **intersecciona** o caminho de lane em ≥1 ponto, e o cruzamento tem ≥3 tiles de largura | ❌ rejeita (insere âncora automática se ausente e **revalida**) |
| **V4** | **Margens utilizáveis** | Existe ao menos **1 tile `fl_bank`** de cada lado do cruzamento, alcançável a pé do lane | ❌ rejeita |
| **V5** | **Camps legais** | 2 por lado, simétricos, ≥200 px da lane, ≥300 px da base, sem sobrepor parede | ❌ rejeita |
| **V6** | **Emissores simétricos** | Nenhum elemento repetido entre as metades; máx. 3 no total | ❌ rejeita |
| **V7** | **Bolsões fechados** | Nenhuma área jogável isolada > 8 tiles sem conexão com o lane | ❌ rejeita |
| **V8** | **Distância de spawn** | Spawn A ↔ Spawn B ≥ 320 px; spawn ↔ núcleo próprio ≥ 100 px | ❌ rejeita |
| **V9** | **Faixa de regras** | Rio 30–60 s · fluxo 6–10 s · teto de golem 2–4 · ouro 0,8–1,3 | ❌ rejeita |
| **V10** | **Tempo de travessia** | O caminho mais curto spawn→núcleo leva **entre 22 s e 40 s** a 62 px/s (velocidade base) | ⚠️ avisa (mapa muito curto/longo) |

**Fairness score (0–100):** `100 − 8×(nº de avisos V10) − 25×(nº de correções
automáticas)`. O score aparece no card do mapa na galeria. Mapas com score
< 70 **não entram** em partidas ranqueadas de 1v1, mas continuam jogáveis em
partida privada.

### 9.4 Compartilhamento

| Aspecto | Decisão |
|---|---|
| **Formato** | `.flmap` — **JSON** com 3 camadas de tiles (`terrain`, `markers`, `emitters`) + cabeçalho (`name`, `author`, `version`, `rules`, `river_anchor`, `simmetry_mode`) |
| **Tamanho** | ≤ 64 KB (mapa 128×96 tiles, RLE nos tiles) |
| **Hash** | SHA-256 do payload no cabeçalho: o servidor **recusa** mapa cujo hash não bata (impede mapa editado depois de publicado) |
| **Repositório** | Galeria local (`user://maps/`) + export/import por arquivo. Servidor de galeria online é **fase futura** |
| **Compatibilidade** | Se `version` for mais nova que a do jogo, `Engine` mostra "mapa requer versão X" e **não carrega** (nunca carrega parcial) |
| **Autoria** | `author` é obrigatório; o mapa carrega o nome do autor no card |

### 9.5 Encaixe técnico (o formato que as cenas existentes carregam)

O formato espelha a estrutura já usada em
`scenes/levels/magnet_arena.tscn` (**referência canônica**), generalizada:

| Elemento da cena existente (`magnet_arena.tscn`) | Equivalente no mapa de Cinco Elementos |
|---|---|
| `Node2D` raiz (`MagnetArena`) | `Node2D` raiz (`FiveElementsArena`) montada em tempo de execução a partir do `.flmap` |
| `Camera2D` com `arena_camera_2d.gd` (`:20-22`) | Mesmo script, `zoom` ajustado ao tamanho do mapa |
| `SafePlatform` (`Node2D` com `Polygon2D` de visual) | `Terrain` — `TileMapLayer` + colisão gerada dos tiles `fl_wall` |
| `Area2D` de lava no grupo **`lava_area`** (`:78-124`) | `Area2D` do rio no grupo **`element_river_area`** (o gerente conecta por grupo, igual ao padrão de `arena_manager_2d_base.gd:26-29`) |
| `SpawnPoints` com `Marker2D` (`:126-138`) | `SpawnPoints` gerados dos tiles `fl_spawn` |
| `Players` (`Node2D`) + `MultiplayerSpawner` (`spawn_path = "../Players"`, `:140-143`) | **Idêntico** — é o contrato que o gerente já espera (`arena_manager_2d_base.gd:17-18`) |
| `Manager` (`Node` com `arena_manager_2d_base.gd`, `player_scene`, `mode_hint`, `intro_text`) | `Manager` com `scripts/game/five_elements_manager.gd` (estende `ArenaManager2DBase`), recebendo `player_scene` e o mapa carregado |
| `HUD` + `PauseMenu` (`:151-153`) | **Idênticos** |

**Fluxo de carregamento:** `MapFormat.load_file(path) -> Dictionary` →
`MapValidator.validate(map) -> Report` → `FiveElementsArena.build(map)` instancia
tiles, marcadores, emissores e o `ElementRiver`; o `Manager` então recebe os
spawns e o `river_anchor`. **Nenhum mapa precisa de cena própria** — é isso que
torna o map maker viável com um só `.tscn` de arena.

---

## 10. Rede e servidor autoritativo

O modo segue `docs/design_invariants.md` §5 (**N1–N4**): nada de estado crítico
no cliente, validação de remetente em todo RPC novo, estado de ataque replicado.

### 10.1 Divisão de autoridade

| Estado | Autoridade | Mecanismo |
|---|---|---|
| **Movimento do jogador** | **Cliente (dono)** | `CharacterBody2D` com autoridade do peer; posição replicada. Cliente **nunca** decide quanto andou de fato em caso de correção do servidor |
| **Timing do rio (início, elemento, fim)** | **Servidor** | Semente + `match_time`; servidor anuncia `_river_announce.rpc(element, start_ms, flow_s)` |
| **Posição do powerup do rio** | **Servidor** | `_river_powerup_spawn.rpc(bank_index, element)` |
| **Coleta do powerup** | **Servidor** | Cliente pede `request_pickup(id)`; servidor valida **distância ≤ 40 px** e o frame; concede com `_grant_powerup.rpc(id, element)` |
| **Invocação de golem (custo e spawn)** | **Servidor** | `request_summon(golem_id)` → servidor valida essência, cooldown, teto de 3 e posição legal → `_spawn_golem.rpc(...)` |
| **Dano em golem e morte de golem** | **Servidor** | Servidor é dono do HP do golem; clientes só interpolam visualmente |
| **Abate de golem / ouro** | **Servidor** | Último atacante registrado pelo servidor (`last_attacker_id`) — **cliente nunca manda "matei"** (N1) |
| **Resolução de magia (forma 式)** | **Servidor** | Cliente envia `request_cast(orb_a, orb_b, aim_dir)`; servidor valida par, mana, cooldown, silence e wind-up; resolve e transmite |
| **Dano em jogador / knockback / pull** | **Servidor** | `_apply_spell_effect.rpc(...)` com o servidor como emissor |
| **Silence / root / slow em jogador** | **Servidor** | Replicado como estado (`silenced_until`, `rooted_until`), como `guarding`/`facing` já são (N3) |
| **Dano em estrutura e queda de núcleo** | **Servidor** | Só o servidor decrementa HP de estrutura e declara vitória |
| **Vitória / eliminação / respawn** | **Servidor** | — |
| **Estado de ataque (punch, guard, dash, wind-up da 式)** | **Replicado** | `_replicate_state()` transmite `punching`, `guarding`, `dashing`, `casting`, `orbs[2]`, `facing` — todos os peers veem o mesmo momento (N3) |
| **Aim direção** | Cliente | Vai junto com `request_cast` (o servidor não tenta adivinhar mira) |

**Validação de remetente (N2):** todo RPC novo deste modo começa com:
```gdscript
if get_remote_sender_id() != _owner_peer_of(subject):
    return
```
Os RPCs do modo usam `@rpc("any_peer", "call_local", "reliable")` **apenas** para
*requests*; todos os *efeitos* são `@rpc("authority", "call_local", "reliable")`.

### 10.2 Riscos de dessincronização específicos deste modo

| Risco | Por que é grave aqui | Resolução determinística |
|---|---|---|
| **D1 — Timing do rio** | O rio decide quem morre. 200 ms de diferença = uma morte injusta | **Relógio autoritativo:** o servidor envia `_sync_clock(server_ms)`. O cliente computa `start_ms` do rio no **tempo do servidor** e só desenha o telegraph quando `server_ms >= start_ms`. O dano do rio é aplicado **pelo servidor** na janela, nunca pelo cliente |
| **D2 — Anúncio do rio chega tarde** | Jogador não vê o telegraph e morre | O anúncio é **reliable + redundante**: enviado a 4,0 s, 2,0 s e 0,5 s antes do fluxo. O cliente **extrapola** o telegraph do relógio (se o pacote de 4 s se perdeu, o de 2 s corrige) |
| **D3 — Invocação simultânea de 2 orbes** | Dois jogadores invocam no mesmo frame; ordem indefinida = um morre "antes" do outro sem razão | **Fila de resolução no servidor:** cada `request_cast` recebe um `seq` incremental; o servidor resolve **em ordem estrita de `seq`**, um por tick. Empate de `seq` (impossível na prática) resolve por `peer_id` crescente. **Nunca há resolução paralela de duas magias** |
| **D4 — Aggro de golem** | Golem pega alvo diferente em cada peer = golem "tremendo" e dano inconsistente | **Aggro só no servidor:** o servidor escolhe o alvo por regra determinística (mais próximo com desempate por `peer_id`, priorizando quem atacou nos últimos 3 s) e transmite `golem_state(id, target, pos)` a **15 Hz**; o cliente só interpola |
| **D5 — Cura/dano de `Esperança` e `Ternura` sobrepostos** | Duas fontes de cura no mesmo frame — cada peer pode ordenar diferente | **Um único acumulador por alvo no servidor**: cura e dano no mesmo tick são somados em `delta_hp` e aplicados **uma vez**, com clamps na ordem canônica (dano → cura → clamp em `[0, max_hp]`) |
| **D6 — K elemental em dois efeitos simultâneos** | §3.3, regra 1: apenas o maior K vale | O servidor aplica **apenas o maior K do tick**, ordenando por `seq`. O cliente nunca calcula K |
| **D7 — Troca de posição (Teleport Gun) durante o rio** | O rio proíbe teleporte; se um peer deixar e outro não, há dessync grosso | O servidor valida: se qualquer ponta do teleporte estiver **dentro da área do rio**, o `request_swap` é **rejeitado** com feedback visual ciano de "bloqueado" (o cliente mostra o bloqueio, mas quem decide é o servidor) |
| **D8 — Semente de RNG do rio** | Cada peer escolhendo elemento = rios diferentes | A semente é gerada no **servidor** no início da partida e entra no handshake (`match_seed`). A escolha do elemento é `hash(match_seed, river_index)` — determinística e idêntica em todos os peers |
| **D9 — Latência em hit-stop** | Hit-stop local com `Engine.time_scale` global dessincroniza os relógios | **Hit-stop local/por-jogador** (exigência da CRÍTICA 6 do roadmap e do `Invariant G1`) — o `time_scale` global **nunca** é usado no modo multi |

---

## 11. Encaixe no projeto

Convenções do repositório: `scripts/<área>/`, `scenes/<área>/`, UI com par
`.tscn` + `.gd` na mesma pasta (`AGENTS.md` §5), gerentes de arena 2D estendendo
`ArenaManager2DBase` (`scripts/game/arena_manager_2d_base.gd`).

| Sistema | Arquivo pretendido | Observação |
|---|---|---|
| Regras elementais (生/克, K, tabela de imunidade) | `scripts/moba/element_rules.gd` | Fonte única de verdade numérica de §3 e §4.3. Estático, sem estado (padrão `ItemCatalog`) |
| Catálogo de elementos (hanzi, forma, cor, silhueta) | `scripts/moba/element_catalog.gd` | Espelha `scripts/items/item_catalog.gd`: `_data()` + `get_element(id)` |
| Catálogo das 10 magias | `scripts/moba/spell_catalog.gd` | Receitas de 2 orbes → magia, custo, cooldown, papel, wind-up (§5.2) |
| Estado de orbes e resolução da 式 no jogador | `scripts/player/moba_player.gd` | Estende `scripts/player/arena_topdown_player_base.gd`; mantém Punch/Guard/Dash, restringe o Dash (cooldown **1,30 s** = 2× o padrão de 0,65 s) |
| Roda de orbes e anel de receita | `scripts/ui/orb_wheel.gd` + `scenes/ui/orb_wheel.tscn` | Par `.tscn`+`.gd` na mesma pasta (§5 do `AGENTS.md`) |
| Roda de invocação `令` | `scripts/ui/summon_wheel.gd` + `scenes/ui/summon_wheel.tscn` | 5 posições, uma por golem |
| Golem (unidade) | `scripts/units/golem.gd` | `CharacterBody2D`; HP/aggro/armadura do servidor; tabela de §4.1 |
| Arte procedural do golem (placeholder) | `scripts/units/element_golem_art.gd` | Espelha `scripts/arena/pico8_tiles.gd`: polígono + hanzi; trocável por sprite autoral |
| Catálogo de golems e custos | `scripts/units/golem_catalog.gd` | Custo em essência + HP, cooldown, receita de Lava (§4.4) |
| Rio elemental | `scripts/moba/element_river.gd` | `Node2D` com `Line2D` (traçado) + `Area2D` no grupo `element_river_area`; timing/estado no servidor |
| Powerup do rio | `scripts/powerups/powerup_elemental.gd` | Estende `scripts/powerups/powerup_base.gd` (convenção `AGENTS.md` §5) |
| Formato e validação de mapa `.flmap` | `scripts/moba/map_format.gd` + `scripts/moba/map_validator.gd` | §9.3/§9.4; V1–V10 com relatório e fairness score |
| Editor de mapas (UI) | `scripts/ui/map_editor.gd` + `scenes/ui/map_editor.tscn` | Brushes + espelho 180° + "Simetrizar agora" |
| Montagem da arena a partir do mapa | `scripts/game/five_elements_arena_builder.gd` | `build(map) -> Node2D`, espelhando a estrutura de `scenes/levels/magnet_arena.tscn` |
| Gerente do modo | `scripts/game/five_elements_manager.gd` | Estende `ArenaManager2DBase`; dono de ouro, essência, afinidade, estruturas, 道 e vitória |
| Cena da arena | `scenes/levels/five_elements_arena.tscn` | `Node2D` + `Camera2D` (`arena_camera_2d.gd`) + `Players` + `MultiplayerSpawner` + `Manager` + `HUD` + `PauseMenu` + `ElementRiver` |
| Cena do golem | `scenes/units/golem.tscn` | Uma cena parametrizada por `element`, não cinco cenas |
| Registro do modo | `scripts/ui/mode_select.gd` (entrada nova no array `MODES`) | `{id = "cinco_elementos", name = "Cinco\nElementos", ...}` |
| Seleção de 道 e build | `scripts/ui/dao_select.gd` + `scenes/ui/dao_select.tscn` | Escolha do caminho no minuto 4:00 |
| Configuração de partida | `scripts/game/match_settings.gd` (campos novos) | `element_dash_cooldown_multiplier`, `river_interval_s`, `golem_cap_per_player`, `gold_per_second` |
| Testes determinísticos | `tests/netcode/cinco_elementos_sim.gd` | Segue o padrão de `tests/netcode/simulation_test.gd`: convergência de dano elemental, K e morte de golem em headless |
| **Este documento** | `docs/cinco_elementos.md` | — |

**Ordem de implementação sugerida (respeita o roadmap por fases):**

| Fase | Entrega | Depende de |
|---|---|---|
| **F1 — Núcleo elemental** | `element_rules.gd`, `element_catalog.gd`, paleta, glifos, `orb_wheel` (sem magias ainda) | Fase 0 do roadmap (§3 do `relatorio_roadmap_minigames.md`) |
| **F2 — As 10 magias** | `spell_catalog.gd` + resolução no servidor + `moba_player.gd` | F1 |
| **F3 — Golems** | `golem.gd`, `golem_catalog.gd`, aggro no servidor, Golem de Lava | F1 |
| **F4 — Rio** | `element_river.gd`, powerups, semente determinística | F1 |
| **F5 — Macro** | Ouro, essência, afinidade, estruturas, `five_elements_manager.gd` | F2–F4 |
| **F6 — 道 e builds** | `dao_select`, nós, builds de exemplo | F5 |
| **F7 — Modos** | 2v2 e FFA com os ajustes de taxa de §8 | F5 |
| **F8 — Map maker** | `map_format`, `map_validator`, `map_editor` | F5 (precisa do arena builder) |

---

## 12. Checklist de aceite

> Verificável por inspeção de código/cena, no estilo de
> `docs/design_invariants.md` §7. Cada item é binário: passa ou falha.

### Paleta, arte e acessibilidade

- [ ] **C1/C2** Nenhum avatar de jogador usa cor de função pura nem cor pastel de elemento (`grep` por `E63A2E|4DC9FF|4CD964|A8DFB0|F0B3A0|D8C08A|CFD6E4|A9B8E8` em `scripts/player/` sem contexto de elemento/dano).
- [ ] **C3** Todo sinal elemental aparece **triplo** (cor + forma + hanzi); nenhuma leitura de elemento depende só de cor.
- [ ] **C4** Todo `Label`/`RichTextLabel` do HUD elemental tem `outline_size >= 6`.
- [ ] **C5** Nenhum flash de elemento passa de **45% de alfa + ADD**; flash de dano em 40–60% e nunca 100% opaco.
- [ ] **A1** O **teste de 1 bit** passa: screenshot reduzida a preto e branco ainda distingue os 5 golems pela silhueta (§2.2).
- [ ] **A2** O glifo do golem é sempre legível e **não rotaciona** (fica voltado para cima em topdown).
- [ ] **A3** A troca placeholder→asset é um **campo** (`ElementCatalog.sprite_scene`), não um `if` no código de jogo; a hitbox vem do dado, não do sprite.

### Elementos e ciclos

- [ ] **E1** `element_rules.gd` é a **única** fonte de K, 生 e exceções de unidade; nenhum literal `1.35`/`0.80` fora dele.
- [ ] **E2** Existem exatamente **10** receitas não-ordenadas; `orb_pair(a,b) == orb_pair(b,a)` é testado.
- [ ] **E3** Nenhuma unidade tem K `0.00` contra mais de um elemento, e só o Golem Raiz tem `2.00`.
- [ ] **E4** Nenhum CC em **jogador** passa de 1,5 s, exceto o nó final do 道 da Corrente, documentado.
- [ ] **E5** 生 nunca altera dano em jogador (apenas buff); verificar que a tabela 1,15 só se aplica a unidades.

### Golems

- [ ] **G1** Todo golem tem **counter documentado** (§4.1/§4.3) e um motivo explícito para ser invocado.
- [ ] **G2** **Golem de Lava 熔 é imune a Fogo** (`0.00`, sem dano mínimo), **cura +8 HP por instância** e ganha **Fervura** (+15% dano, 3 cargas).
- [ ] **G3** O counterplay do Golem de Lava é verificável: Água remove Fervura; Metal perfura armadura; Terra enraíza.
- [ ] **G4** Feedback de imunidade em **3 canais** (absorção visual + som abafado + número de cura com 火 riscado) e a dica de HUD na 1ª partida.
- [ ] **G5** Teto de golems respeitado no servidor: 3 (1v1/FFA), 4 (2v2); teto global 6/10/12.
- [ ] **G6** Dano `0.00` só existe nos **dois** casos documentados: **Lava 熔 × Fogo** (vira cura +8 HP e Fervura) e **Espelho 鏡 × perfuração pura** (reflete 25%). Nenhuma outra unidade tem imunidade total.

### Magias

- [ ] **S1** As **10 magias são mecanicamente distintas** — nenhum par de magias compartilha (papel, alvo, tipo de efeito).
- [ ] **S2** Os **10 papéis** de §5.1 estão cobertos (poke, burst, escape, zona, sustain, buff, summon-support, CC, anti-creep, anti-estrutura).
- [ ] **S3** Toda magia tem wind-up de 0,25–0,45 s, com o selo 式 visível no chão.
- [ ] **S4** Nenhuma magia cura e dá dano na mesma aplicação.
- [ ] **S5** Mana de todas as magias entre 20 e 45; cooldown entre 8 e 16 s; nenhuma magia abaixo de 8 s de cooldown.
- [ ] **S6** A UI mostra a receita atual (2 orbes) + nome + papel, sempre com forma/ícone (nunca só cor).

### Rio elemental

- [ ] **R1** O rio é **sempre telegrafado** com ≥ 3,0 s (padrão 4,0 s) e o telegraph é visível no mapa e no minimapa.
- [ ] **R2** O dano do fluxo é **percentual** (6% HP/s; 5% em FFA) e **nunca** mata instantaneamente.
- [ ] **R3** O empurrão de 260 px/s é contínuo e **bloqueia dash e teleporte** através do rio.
- [ ] **R4** O elemento do rio é `hash(match_seed, river_index)` — determinístico e idêntico em todos os peers.
- [ ] **R5** Existe exatamente **1 powerup** por rio em 1v1 (2 em 2v2/FFA), com janela de coleta de 10 s e buff de 12 s.
- [ ] **R6** O rio **não dá dano a golems** — só ressonância/antipatia.
- [ ] **R7** Ignorar 100% dos powerups **não perde a partida** (verificável por simulação: build passiva sobrevive).

### Rede (N1–N4)

- [ ] **N1** Servidor autoritativo para abate de golem, ouro, **timing do rio**, resolução de magia e dano.
- [ ] **N2** Todo RPC de efeito novo valida `get_remote_sender_id()`.
- [ ] **N3** `punching`, `guarding`, `dashing`, `casting`, `orbs`, `facing`, `silenced_until`, `rooted_until` são replicados.
- [ ] **N4** Troca de posição (Teleport Gun) validada pelo servidor, inclusive o bloqueio dentro do rio (D7).
- [ ] **N5** Nenhum cliente envia "matei"; existe `grep` que prova que só o servidor chama `_eliminate_*`.
- [ ] **N6** `Engine.time_scale` **não** é usado para hit-stop no modo multi (hit-stop local/por-jogador).

### Game feel

- [ ] **GF1** Hit-stop 40–80 ms nos impactos importantes (`Êxtase`, `Fúria`, `Inveja` refletindo = 80 ms).
- [ ] **GF2** Screen shake só em impacto, nunca contínuo.
- [ ] **GF3** Squash & stretch por `create_tween()` com `TRANS_BACK`/`TRANS_ELASTIC`; nunca `scale =` por frame.
- [ ] **GF4** Escala animada no **visual**, não no corpo (2D) / `mesh_pivot` (3D).
- [ ] **GF5** Anúncios de evento entre 2 e 4 s; nenhum anúncio cobre outro.
- [ ] **GF6** Nunca 3+ sons grandes no mesmo frame (morte > magia > golem > passo).

### Ações básicas e itens (I1–I3)

- [ ] **I1** Punch, Guard e Dash continuam existindo; a **única** restrição é o Dash com cooldown 1,30 s, documentado em §5.4 e em `MatchSettings`.
- [ ] **I2** Personagem sem item tem Punch/Guard/Dash.
- [ ] **I3** Cada item do pool tem uso primário **e** secundário definidos; nenhum item reproduz uma ação básica.

### Modos e mapas

- [ ] **M1** **Fairness 1v1:** todo mapa publicável passa em V1 (simetria 180°), V2 (conectividade, largura ≥ 48 px) e V8 (distância de spawn ≥ 320 px).
- [ ] **M2** Os **números de combate não mudam** entre 1v1, 2v2 e FFA (só taxas: rio, ouro, teto de golem).
- [ ] **M3** O rio **cruza a lane** em todo mapa (V3); o validador insere âncora automática se ausente e revalida.
- [ ] **M4** O map maker tem **espelho 180°** e o botão "Simetrizar agora" (a simetria é o caminho padrão, não exceção).
- [ ] **M5** `.flmap` tem SHA-256 e versão; mapa com hash divergente ou versão futura é **recusado**.
- [ ] **M6** Fairness score < 70 é bloqueado em 1v1 ranqueado (mas liberado em partida privada).
- [ ] **M7** `scenes/levels/five_elements_arena.tscn` carrega um `.flmap` sem cena própria, respeitando `Players` + `MultiplayerSpawner` + `Manager` + `HUD` + `PauseMenu`.
- [ ] **M8** Partida de 1v1 dura entre **11 e 15 min** em simulação headless (10 partidas, mediana).
