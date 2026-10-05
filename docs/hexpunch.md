# 六 · Hexpunch

> *Dois a quatro peões hexagonais se movem aos saltos por uma ilha de
> hexágonos, conjuram hellballs que crescem enquanto o botão está preso e as
> rebatem com o punho no tempo exato do parry — quem não apara, cai no abismo.*

Spec de origem: `docs/prompt_minigame_hexpunch.md` (Parte 1). Arte:
`docs/arte_hexpunch.md`. Jogar: **Jogar → 六 · Hexpunch → Hospedar → Iniciar**
(ou F6 em `scenes/levels/hex_arena.tscn`: 1 humano + 3 bots, sem rede).

## Controles

| Ação | Teclado / mouse | Controle |
|---|---|---|
| Passo (6 direções) | WASD (W/S puros escolhem a diagonal do lado para onde o peão olha) | analógico esquerdo |
| Mira (`facing`) | mouse (se mexeu nos últimos 2 s); senão a última direção | analógico direito |
| Hellpunch (`hex_punch`) | E / clique esquerdo | □ (joy 2) |
| Hellball (`hex_ball`) — segurar carrega, soltar chuta | Q / clique direito | ○ (joy 1) |
| Dash (`hex_dash`) | Espaço / Shift | ✕ (joy 0) |

## Regras (números da spec → onde estão no código)

Todas as constantes estão no topo de `scripts/hex/hex_sim.gd` (`HexSim`) e de
`scripts/hex/hex_ball.gd` (`HexBall`).

| Regra | Número | Constante |
|---|---|---|
| Ilha | raio 5 = 91 hexes | `HexSim.RADIUS` |
| Passo | 1 hex a cada 0,16 s; antecipação 0,05; bloqueado = trava 0,10 | `STEP_INTERVAL`, `STEP_ANTICIPATION`, `BLOCK_LOCK` |
| Passo carregando | 0,32 s | `STEP_INTERVAL_CHARGING` |
| Dash | 1 hex, cooldown 0,45, imune a empurrão 0,14 s | `DASH_CD`, `DASH_IMMUNE` |
| Soco | parry 0,10 → ativo 0,14 → recuperação 0,16; cooldown 0,40 | `PUNCH_PARRY`, `PUNCH_ACTIVE`, `PUNCH_RECOVERY`, `PUNCH_CD` |
| Cunha | hex da frente + 2 frontais adjacentes | `HexSim.wedge()` |
| Parry | reflete na direção de origem, ×1,6, pavio 1,2 s, dono = quem aparou | `_reflect()`, `REFLECT_MULT`, `HexBall.REFLECT_FUSE` |
| Ativo × bola | desvio de ±60° determinístico, ×1,0 | `_deflect()` |
| Clash | soco no parry de outro soco: ambos recuam 1 hex, sem dano | `_clash()` |
| Momento | `1 + (tier da bola rebatida − 1) + 1 se counter`, teto 4 | `push_hexes()`, `PUSH_CAP` |
| Tiers | T1 0 · T2 0,45 · T3 1,00 · supercarga 1,60 · explode na mão 2,40 | `HexBall.TIER_TIMES`, `OVERCHARGE` |
| Chute perfeito | ±0,06 s de um limiar → detona na hora, no hex à frente | `HexBall.PERFECT_TOL`, `is_perfect()` |
| Viagem | 4,5 / 3,5 / 2,5 hex/s (T1/T2/T3); pavio 2,5 s | `HexBall.SPEED`, `FUSE` |
| Chute falho | −1 tier a cada 1,5 s; explode ao zerar | `HexBall.DECAY_EVERY` |
| Explosão | raio 0/1/2 (1/7/19 hexes); 1 vida; empurrão `tier + 1`; racha → buraco | `HexBall.RADIUS`, `explosion_push()`, `_explode()` |
| Abismo | −1 vida; respawn no centro (ou o livre mais próximo) após 1,0 s; invulnerável 1,0 s; crédito = `last_attacker` | `RESPAWN_DELAY`, `INVULN`, `_fall()` |
| Vidas / rounds | 3 por round; último de pé vence; `MatchSettings.rounds_to_win` (5) | `LIVES`, `HexManager.target_wins` |
| Hit-stop (local, por peão) | soco 40 ms · parry 60 · explosão 60 · chute perfeito 80 | `HITSTOP_*` (`freeze_until`) |

**Ações básicas (Invariant I1):** o Hexpunch **redefine** Punch (Hellpunch com
janela de parry) e Dash (1 hex, imune a empurrão) e **não tem Guard**. Em grade
discreta, um Guard que reduz empurrão anularia a única forma de morrer (o
abismo); a defesa do modo é o **parry** (mais curto, mais arriscado e que devolve
a ameaça), o **dash** e o **bloqueio de corpo**. Decisão de design documentada
aqui, como o invariante exige.

## Arquitetura

| Arquivo | Papel |
|---|---|
| `scripts/hex/hex_grid.gd` (`HexGrid`) | Só matemática: lattice A=(16,0) B=(8,14), `to_pixel`/`from_pixel`, `dist`, `rot60`, `flower`, `ring`, direções |
| `scripts/hex/hex_ball.gd` (`HexBall`) | Dados e regras locais da bola (tiers, perfeito, raio, velocidade, decaimento) |
| `scripts/hex/hex_sim.gd` (`HexSim`) | **Todas as regras**, puras e determinísticas (tick 60 Hz, sem nó, sem rede, sem `randf`). Snapshot, hash, eventos |
| `scripts/hex/hex_art.gd` (`HexArt`) | Toda a arte procedural: máscaras de célula, estilos, peões, emblemas, mandala, renderizador na CPU |
| `scripts/hex/hex_level.gd` (`HexLevel`) | Desenha o estado (tabuleiro, bolas, cunhas, anéis), hex ↔ mundo, câmera de zoom inteiro |
| `scripts/hex/hex_player.gd` (`HexPlayer`) | Peão: visual, game feel, entrada do dono, e o `BotBrain` (IA determinística) |
| `scripts/hex/hex_manager.gd` (`HexManager`) | Host: tick, bots, validação de remetente, snapshot/eventos, rounds, HUD. Cliente: entrada + espelho |
| `scenes/levels/hex_arena.tscn`, `scenes/player/hex_player.tscn` | Cenas |

### Rede (N1–N4)

- **Todo o estado é do host** (`HexSim`): vidas, hexágonos, dano, empurrão,
  queda, troca, parry. Cliente manda só **entrada**: `_rx_input` (direção segurada
  + mira, unreliable) e `_rx_press` (apertos, reliable).
- **N2:** `_valid_sender()` — o remetente tem de ser o dono do peão (peer id ==
  pid, humano). Bots só no host. Rejeições contadas em `HexManager.rejected`.
- **N3:** snapshot a 30 Hz com `facing`, carga (`ball_id`), tier, hexágono da
  bola, fases do soco, dash, invulnerabilidade, vidas e células; eventos do tick
  (reliable) para efeitos. O snapshot traz o hash do host; o cliente confere.
- Estado/eventos só são aceitos do peer 1 (`@rpc("authority")` + `_from_host()`).
- **Sem MultiplayerSpawner/Synchronizer:** os nós dos peões são criados
  localmente a partir do roster do snapshot, com nome `"bot_<i>"`/`"<peer_id>"`
  (identidade e autoridade no `_enter_tree`). Handshake: o cliente repete
  `_rx_ready` a cada 0,3 s até receber o primeiro snapshot; o host só manda
  estado a quem está pronto.

## Testes

```powershell
$GODOT = "C:\Program Files (x86)\Steam\steamapps\common\Godot Engine\godot.windows.opt.tools.64.exe"
& $GODOT --headless --path . --script res://tools/test/hex_mechanics.gd   # 60 checagens (38 PvP + 22 do co-op 五行)
& $GODOT --headless --path . --script res://tools/art/gen_hex_sheet.gd    # folha, zooms, GIF, checagens de arte
& $GODOT --headless --path . --script res://tools/test/hex_net.gd -- host
& $GODOT --headless --path . --script res://tools/test/hex_net.gd -- client   # ~1 s depois
```

O `hex_net.gd` usa a porta **7360** (não a 7350 do jogo), para não colidir com
uma partida aberta no editor. Acrescente `wuxing` aos dois comandos para testar
o modo co-op (`docs/wuxing_hexpunch.md`).

## Decisões em aberto

Escolhas feitas onde a spec era ambígua — cada uma é fácil de trocar.

1. **O passo é decidido pelo host** (desvio do §6, "movimento é do dono"). Numa
   grade discreta com bloqueio de corpo, dois donos podiam entrar no mesmo hex no
   mesmo tick. Custo: 1 RTT por passo para clientes. Alternativa: predição do
   dono + correção do host.
2. **Counter** = o alvo estava em dash **contra** o golpe (indo na direção do
   socador). A spec diz "na direção do golpe"; li como "de encontro ao golpe".
3. **Momento:** o empurrão do soco usa o tier da bola que **este mesmo soco**
   rebateu na janela de parry ("parry de T3 empurra 3").
4. **Supercarga** = tier 4: raio 2 (como T3), empurrão 5 (`tier + 1`, sem teto).
5. **Queda:** fica fora 1,0 s, volta no centro e fica invulnerável por mais 1,0 s.
6. **Clash** não derruba no abismo (o recuo para na borda).
7. **Bola ancorada socada:** no parry sai na direção do punho ×1,6 (vira do
   socador); no ativo sai ×1,0.
8. **Graça de 0,15 s** da bola rebatida protege **quem rebateu** (o peão
   adjacente), lido de "não ferir o dono original".
9. **Uma bola carregando/ancorada por jogador** (viajantes não contam).
10. **Chute** sai na direção do `facing` e a bola é posta no hex à frente.
11. **Decaimento até 0** explode como T1. **Bola no abismo** não fere, não
    empurra e não racha.
12. **Abate** é creditado na eliminação (0 vidas); queda conta como morte.
13. **Quem entra no meio** assiste até o próximo round.

## Limitações honestas

- **Ninguém jogou com as mãos ainda.** Todos os números estão implementados e
  testados, mas o *feel* (sobretudo a janela de parry de 0,10 s com 1 RTT de
  rede) só se julga jogando.
- **Rounds curtos e quase sempre por dano**, não por abismo: com "soco tira 1
  vida", os bots esgotam as 3 vidas em 4–6 s. Ver "o que olhar primeiro" na
  entrega.
- **Sem predição/interpolação no cliente:** os peões "saltam" de hex em hex no
  ritmo do snapshot (30 Hz). Coerente com o movimento por hexágono, mas o passo
  do cliente atrasa 1 RTT.
- **Som:** reaproveita os sons procedurais existentes do `SfxBus` (com variação
  de pitch e prioridade de 2 por tick) para não alterar o autoload; não há som
  "assinatura" próprio do modo.
- **Erros de log no carregamento em rede:** o `_rx_ready` do cliente que chega
  antes de a cena do host existir gera "Node not found: HexArena/HexManager" até
  o handshake fechar. Inofensivo (o reenvio resolve), mas aparece no log.
- **GIF de 4,6 MB:** o `GifWriter` usa LZW literal (correto, não compacto).
- **Não integra a Sessão** (`Session`/`MapRegistry`): é modo avulso, como pede o
  prompt.
- **`tools/test/ninja_mechanics.gd` é sensível a carga da máquina** (espera por
  relógio real): numa rodada logo após processos pesados falhou 4 checagens; as
  duas rodadas seguintes passaram 24/24.
