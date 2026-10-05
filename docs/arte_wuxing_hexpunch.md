# Arte do 五行 · Wǔxíng Hexpunch

Herda toda a gramática do `docs/arte_hexpunch.md` (Diagrama Hexagonal: grade
como arte, contorno de 1 px `#0A0706`, zoom inteiro, hierarquia de contraste,
`lift` obrigatório). Prévias: `assets/art/preview/wuxing_folha.png`,
`wuxing_arena3x.png`, `wuxing_peoes4x.png`, `wuxing_round_coop.gif`
(`tools/art/gen_wuxing_sheet.gd`).

## 1. Peão de elemento

- Corpo hexagonal (a mesma célula de 224 px) na cor **erguida** do elemento,
  com bisel radial.
- **Emblema** no lugar do símbolo abstrato do Hexpunch: as células da órbita do
  elemento numa mini-rede (`A=(4,0) B=(2,3)` em 16×20; `(6,0)/(3,5)` em 24×30),
  em tom escuro. Identidade = **elemento + forma do emblema + cor** (C3).
- Contraste do corpo contra `#140A08`, erguido: 木 8,75 · 火 8,33 · 土 9,85 ·
  金 13,54 · 水 7,00 (o teste mede o pixel do sprite e falha abaixo de 3:1).

## 2. Emblemas (órbitas de `rot60`)

| Elemento | Células | Ordem declarada |
|---|---|---|
| 木 | eixo de 3 | 2 |
| 火 | tridente (centro + 3) | 3 |
| 土 | flor de 7 | 6 |
| 金 | anel de 6 | 6 |
| 水 | gancho de 4 | 1 |

Verificado por igualdade de conjunto: girar `6/ordem` vezes fecha a figura e,
para ordem < 6, girar 1 vez **não** fecha (a ordem declarada é a maior).

## 3. Anel de dominação

5 pips em pentágono, raio 12 px, **fora** do hexágono do peão:

- **cheio**, na cor do meu elemento, com contorno escuro: o elemento que **eu
  domino**;
- **tracejado** vermelho-escuro `#B23A2E`: o elemento que **me domina**;
- os outros 3: pontilhado apagado.

Sempre exatamente 2 acesos (testado). Forma (cheio × tracejado) carrega o
significado.

## 4. Tabuleiro

- O **preenchimento** continua a rampa escura monocromática do Hexpunch.
- Só o **contorno** de 1 px é tingido pelo elemento da célula (anel mod 5,
  escurecido 55%): o diagrama ganha os 5 anéis sem competir com os atores.

## 5. Hellball e linhas de relação

- Carga na cor do **elemento** (do conjurador ou da onda); núcleo branco-quente e
  hexágonos aninhados iguais ao Hexpunch; T3 e supercarga com anel amarelo.
- Reflexo: anel **ciano** (mantido). Reflexo por **克**: contorno vermelho-escuro
  na bola + linha tracejada do aparador até ela.
- **生 = linha cheia verde-menta `#7BE38B`** (ressonância entre os pares;
  clash aliado); **克 = linha tracejada `#B23A2E`**. Registrado em
  `docs/gamefeel/05_color_palette.md` (C1).
- Dominado: o peão fica dessaturado por 0,2 s (cinza, nunca some).

## 6. Limitações honestas

- O verde-menta do 生 é próximo do jade de 木; a forma (linha cheia, sempre entre
  dois peões) é o que distingue.
- O emblema de 木 a 16×20 tem só 3 pontos de 2 px: lê, mas é o mais fraco dos 5;
  a 24×30 lê bem.
- A **mandala dos 5 elementos** (P2) ficou de fora: o fundo usa a mandala do
  Hexpunch.
