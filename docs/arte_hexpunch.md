# Arte do 六 · Hexpunch — 「Diagrama Hexagonal」

Pixel art 2D **gerada por código** (`scripts/hex/hex_art.gd`), sem asset, sem
shader, sem 3D. Por que este caminho e não 3D + shader: veredito na Parte 0 de
`docs/prompt_minigame_hexpunch.md` (verificável em headless, base reaproveitável,
risco baixo). Prévias: `assets/art/preview/hex_folha.png`, `hex_arena3x.png`,
`hex_peoes4x.png`, `hex_round_bots.gif` (gerar com `tools/art/gen_hex_sheet.gd`).

## 1. A grade é a arte

- Lattice pointy-top de **centros inteiros**: `A = (16, 0)`, `B = (8, 14)` →
  **224 px² por hexágono**, |A| = 16,00 e |B| = 16,12 (D6 a 0,78%; D2 exata).
- Uma célula = os pixels cujo centro mais próximo é ela (Voronoi, arredondamento
  de cubo). Tiling **sem furo nem sobreposição** (224 amostras por célula, testado).
- `HexArt.cell_categories()` classifica os 224 px do tile uma vez:
  contorno · anel interno · miolo · núcleo. O jogo desenha cada célula com essas
  máscaras brancas tingidas por `modulate`; a folha e o GIF pintam as mesmas
  categorias na CPU. **Arte e regra usam o mesmo `HexGrid`.**

## 2. Hierarquia de contraste

- **Tabuleiro escuro e quase monocromático**: rampa `#2E2722` (centro) →
  `#1F1A17` (borda); só o contorno desenha o diagrama.
- **Borda = beira do abismo**: anel interno ember (`#F56100` misturado com
  `#6B5A48`) nas 30 células do anel 5.
- **Atores claros**: peões com preenchimento erguido, bola laranja com núcleo
  branco-quente.
- **Mandala de fundo bem apagada** (88% fundida ao fundo) e separada da ilha por
  um **fosso vazio** de 2 anéis. Na 1ª versão ela encostava na ilha e parecia
  tabuleiro jogável; o fosso resolveu (screenshots no histórico da entrega).

## 3. Peões

- 16×20 no jogo, 24×30 para HUD/lobby; **D2 exata por construção** (autorado em
  coordenadas simétricas; os eixos de corte |2q + r| e |r| são invariantes sob os
  dois espelhos). Testado pixel a pixel nos 12 sprites.
- Bisel radial (borda escurecida) + núcleo claro: volume sem quebrar a simetria.
- **6 símbolos** de massa parecida: Disco, Anel, Fenda-V, Fenda-H, Cruz, Losango
  (o "Ponto" do spike saiu: tinta fraca demais). Menor diferença entre dois
  símbolos: 28 px (16×20).
- **`lift(cor) = cor.lerp(branco, 0,34)` é obrigatório**: o marrom cru tem
  2,10:1 contra `#140A08` e reprova o 3:1 da WCAG; erguido, 5,23:1, sem trocar a
  matiz. O teste mede o pixel do corpo do sprite e falha se o `lift` sair.
- Marca de direção (2 px brancos na borda da frente), vidas (3 pips) e, para o
  jogador local, cooldown do dash (barra; amarela quando quase pronta) e tier da
  carga (1–4 quadradinhos).

## 4. Células (significado nunca só por cor — C3)

| Estado | Cor | Forma |
|---|---|---|
| Piso | rampa escura | só contorno |
| Borda | ember | anel interno |
| Rachado | vermelho `#E63A2E` | preenchimento avermelhado + anel interno |
| Buraco | vermelho | **célula ausente + hachura** diagonal |
| Ameaçado (< 0,5 s da explosão) | amarelo `#FFD23F` | anel interno |
| Cunha do soco ativo | branco | anel interno nas 3 células |
| Parry | ciano `#4DC9FF` | anel no aparador e na bola, 0,1 s |

## 5. Hellball

- Laranja de carga `#FF8C1A` mais escuro nas bordas, núcleo branco-quente;
  hexágonos aninhados a partir do anel 2.
- **O raio é o tell do tier**: 1 / 7 / 19 hexágonos (T1/T2/T3); os anéis externos
  são translúcidos (55%) — são aviso, não parede (só a célula central é sólida).
- T3 e supercarga: anel interno amarelo (aviso); pisca nos últimos 0,5 s.
- **Refletida: anel ciano.** Extensão de significado do ciano ("teleporte/info")
  para "reflexo = informação + deslocamento", registrada em
  `docs/gamefeel/05_color_palette.md` (Invariant C1).

## 6. Emblemas e mandala (onde o fractal vive)

- Emblema = conjunto de células fechado por órbita de `rot60`, com ordem de
  simetria declarada (6, 6, 2, 2, 3, 2) — testado por igualdade de conjunto.
- Mandala: raio 8–10, some com anel ≡ 1 (mod 3) (Sierpinski hexagonal), 6 raios
  acesos em `#FFB03A`. Não se tenta fractal dentro do peão de 16 px.

## 7. Limitações honestas

- **O contorno entre duas células tem 2 px**: cada célula desenha a sua própria
  borda de 1 px (como no spike aprovado). A borda externa de um ator tem 1 px.
- **`snap_2d_transforms_to_pixel` não foi ligado** no `project.godot`: mudaria
  todos os outros modos. Em vez disso, toda posição do modo é inteira (centros da
  grade inteiros, câmera de zoom inteiro).
- **O GIF usa paleta RGB332**: as cores do GIF são aproximadas; a folha PNG é a
  referência de cor.
- Squash & stretch: o tween anima `_squash` e o visual copia o valor a cada quadro
  (mesmo padrão do Ninjas/PICO-8), nunca o nó de posição.
