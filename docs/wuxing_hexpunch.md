# 五行 · Wǔxíng Hexpunch

> *Dois a quatro cultivadores encarnam os cinco elementos e defendem a ilha
> hexagonal de ondas de hellballs elementais, encadeando geração (生) para
> amplificar o aliado e dominação (克) para quebrar a defesa da onda.*

Modo **co-op** do Hexpunch (`docs/hexpunch.md`): mesma arena, mesmo `HexSim`,
mesmos números de movimento, soco e bola. Tudo que não está aqui é idêntico ao
Hexpunch, que continua PvP. Jogar: **Jogar → 五行 · Wǔxíng Hexpunch** (escolha o
elemento no lobby) → Hospedar → Iniciar. Para testar sem rede, ajuste
`GameSettings.selected_mode = "wuxing_hexpunch"` e rode `hex_arena.tscn`.

## Os 5 elementos

| # | Hanzi | Elemento | Cor | Emblema (simetria) |
|---|---|---|---|---|
| 0 | 木 | Madeira | jade | eixo de 3 células (ordem 2) |
| 1 | 火 | Fogo | rosa-carmim | tridente (ordem 3) |
| 2 | 土 | Terra | ocre | flor de 7 (ordem 6) |
| 3 | 金 | Metal | prata fria | anel de 6 (ordem 6) |
| 4 | 水 | Água | índigo | gancho (ordem 1) |

- **生 geração:** 木→火→土→金→水→木 (`gen(i) = i + 1`)
- **克 dominação:** 木→土→水→火→金→木 (`dom(i) = i + 2`)

Fonte única: `scripts/hex/hex_wuxing.gd` (regra **e** arte).

## Regras (deltas sobre o Hexpunch)

| Regra | Número | Onde |
|---|---|---|
| Vidas do time | **5 compartilhadas** por round; toda vida perdida (queda ou dano) sai **do time e do jogador** | `HexSim.TEAM_LIVES`, `_damage()`, `_fall()` |
| Vidas individuais | 3; com 0 o jogador vira espectador até o fim do round | `LIVES` |
| Ondas | 1 hellball a cada **20 s** (a 1ª aos 3 s); elemento 木→火→土→金→水; tier T1→T2→T3→T1→T2; nasce na borda e corrige a rota ≤ 60° por célula rumo ao peão mais próximo | `scripts/hex/hex_wave.gd` |
| Round | o time vence sobrevivendo às **5 ondas**; perde com 0 vidas do time | `_check_round_wx()` |
| Partida | melhor de 3 (**2 rounds**) | `HexManager.COOP_ROUNDS` |
| Crédito de queda | vai para o **elemento** da onda (`element_kills`), nunca para um peer | `_fall()` |
| Bola de onda | **não pode ser chutada** pelo time: só aparada, desviada ou interceptada (bola × bola) | só a própria bola é chutável |
| Parry de 生 (bola do elemento que te gera) | **+1 vida do time** (teto 5) e a próxima bola nasce **1 tier acima** | `_reflect()` |
| Parry de 克 (bola do elemento que você domina) | reflexo **×2,0** (em vez de ×1,6) + trilha vermelho-escura | `REFLECT_MULT_KE` |
| Acertado pelo elemento que te domina | **−1 tier de carga + stun 0,20 s** | `_dominated_hit()`, `DOM_STUN` |
| Aliado gerador adjacente durante a carga | tiers chegam **×0,7** mais rápido | `CHARGE_ACCEL` |
| Ressonância 生 | dois aliados **adjacentes** em que um gera o outro → **3 s** de **+1 hex** em todo empurrão | `_update_resonance()`, `RESONANCE` |
| Clash aliado em 生 | ninguém recua; os dois ganham **+1 tier** na próxima bola | `_ally_clash()` |
| 克 quebra rachado | soco ativo numa célula **rachada** cujo elemento você domina → **buraco** (armadilha para a onda) | `_update_punch()` |
| Empurrão | `1 + (tier − 1) + counter + dominação + ressonância`, **teto 5** | `push_hexes_wx()`, `PUSH_CAP_WX` |
| Explosão | dano 1 (2 se o elemento da bola domina o seu); a ilha **não racha** sob a onda na célula do elemento que **gera** a onda; a bola do jogador **não racha** a célula do próprio elemento | `_explode()` |
| Elemento da célula | anel de Voronoi (distância ao centro) mod 5 — tinge o contorno | `HexWuxing.cell_hint()` |
| Fogo amigo | **desligado**: soco e bola de aliado empurram (útil para tirar o amigo da linha da onda) mas não ferem | `HexSim.friendly_fire` |

**Controles:** os do Hexpunch + **Tab / △ (joy 3)** troca o elemento (`hex_element_cycle`,
validado no host, só sem bola carregando).

**Ações básicas (I1):** herdado do Hexpunch — Punch e Dash redefinidos, sem
Guard (a defesa é o parry, o dash e o bloqueio de corpo).

## Arquitetura (deltas)

| Arquivo | Delta |
|---|---|
| `scripts/hex/hex_wuxing.gd` (novo) | tabelas 生/克, cores, emblemas, anel de dominação, `cell_hint` |
| `scripts/hex/hex_wave.gd` (novo) | ciclo de ondas, tier, spawn determinístico, curva da bola de onda |
| `scripts/hex/hex_sim.gd` | `mode = "wuxing"` (`set_wuxing()`); todas as regras acima atrás de `is_wuxing()` |
| `scripts/hex/hex_ball.gd` | `element`, `wave`, `dominated` |
| `scripts/hex/hex_art.gd` | peão de elemento, pips do anel, contorno tingido, bola elemental |
| `scripts/hex/hex_level.gd` | contorno tingido; linhas 生 (cheia) e 克 (tracejada) |
| `scripts/hex/hex_player.gd` | textura por elemento, anel, dessaturação ao ser dominado, Tab, `BotBrain._think_coop` |
| `scripts/hex/hex_manager.gd` | modo co-op, elemento do lobby, painel do 五行, fim de partida do time |
| `scripts/ui/lobby.gd` | escolha de elemento (só neste modo) |

**Rede (N1–N4):** igual ao Hexpunch. O snapshot replica elemento do jogador e da
bola, onda atual, vidas do time, ressonância, crédito por elemento e placar
time × ilha. A onda é decidida só no host. A troca de elemento é um pedido
(`_rx_press(…, "element")`) validado pelo remetente.

## Testes

```powershell
& $GODOT --headless --path . --script res://tools/test/hex_mechanics.gd        # 60 (38 PvP + 22 五行)
& $GODOT --headless --path . --script res://tools/art/gen_wuxing_sheet.gd
& $GODOT --headless --path . --script res://tools/test/hex_net.gd -- host wuxing
& $GODOT --headless --path . --script res://tools/test/hex_net.gd -- client wuxing
```

O `hex_net.gd` usa a porta **7360** (e não a 7350 do jogo), para não colidir com
uma partida aberta no editor.

## Decisões em aberto

O prompt de origem chegou incompleto (sem a Parte 0 nem o fim) e tinha regras
impossíveis como escritas; estas foram as escolhas (combinadas na conversa, ou
tomadas aqui por padrão — fáceis de trocar):

1. **Elementos definidos do zero** (não reaproveitam o MOBA Cinco Elementos).
2. **Ressonância:** "dois aliados em 生 mútuo" é impossível num ciclo de 5 (se A
   gera B, B não gera A). Virou **par gerador adjacente**, ativado na borda de
   subida (só reativa quando o par se desfaz e refaz).
3. **"2 alvos de 克"** no anel: cada elemento domina **1**. O anel acende **o que
   eu domino** (cheio, na cor do meu elemento) **e quem me domina** (tracejado).
4. **Ordem de simetria 4** não existe na grade hexagonal; as ordens são 2/3/6/6/1.
5. **Ondas são só hellballs** (sem inimigos novos). Por isso, no co-op, as
   regras de **soco contra peão** (dominante dano 2/empurrão +1/racha; counter)
   **não têm alvo**: estão implementadas e testadas com `friendly_fire = true`,
   mas desligadas no co-op. O soco entre aliados só **empurra** (e pode virar
   clash aliado).
6. **"Dois aliados em 克 mútuo quebram rachado"** (também impossível) virou: o
   soco de **um** jogador quebra a rachada cujo elemento ele domina.
7. **"Chute perfeito de bola gerada por aliado atravessa e gera um hexágono"**
   ficou **de fora** (só o dono chuta a própria bola, então não há bola de aliado
   para chutar).
8. **Vidas:** toda vida perdida sai do time **e** do jogador (combinado).
9. **1ª onda aos 3 s** (depois a cada 20 s), para o round não começar parado.
10. **Bola de onda corrige a rota** (≤ 60° por célula) — sem isso, uma bola por
    20 s em linha reta quase nunca acerta ninguém.
11. **Tab** troca o elemento a qualquer momento (sem bola carregando); o prompt
    falava em "o bot trocar de elemento no editor".

## Limitações honestas

- **Pressão baixa entre ondas:** 1 bola a cada 20 s deixa longos trechos sem
  ameaça. Nos testes com bots, o time chega às ondas 2–3 com 3–5 vidas. É o
  primeiro número a mexer (ver a entrega).
- **Painel do 五行** fica no `HexManager` (CanvasLayer próprio), não no
  `hud.gd`, para não alterar o HUD compartilhado além do rótulo.
- **Tab** também abre o placar do HUD (tecla já usada); no co-op o placar mostra
  mortes/abates por jogador, que pouco dizem.
- O anel de dominação (raio 12 px) encosta nos aliados adjacentes.
- Sons reaproveitados do `SfxBus` (o sino da onda é o "warp" grave).
- GIF de 5,7 MB a ~3 fps (LZW literal do `GifWriter`).
