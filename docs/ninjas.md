# 忍 Ninjas — homenagem ao TowerFall

Minigame de plataforma 2D para 2–4 ninjas (online + bots). Movimento inspirado no
TowerFall; em vez de arco e flecha, kunai letal, shurikens que atordoam e o
Kawarimi no Jutsu. Decisões fechadas em `.claude/questionario_ninjas.md`.

> ⚠️ **Regras de combate com prazo:** o Ninja passa a ser o arquétipo Assassino do
> Núcleo Universal (`docs/nucleo_universal.md`): escudo-bolha (a kunai quebra o
> escudo e mata quem está sem ele), shuriken que causa Dano em vez de stun, stamina
> em cargas e Botas com 3 cargas. Este documento descreve o jogo como ele está hoje.

## Regras

| Elemento | Regra |
|---|---|
| Partida | Rounds: 1 vida por round, recomeça todo mundo; primeiro a N vitórias (`MatchSettings.rounds_to_win`, padrão 5) |
| Kunai | Golpe em 8 direções, **mata**. Resolvido pelo host no fim da janela ativa (0,10 s) |
| Parry | Duas kunais ativas, de frente → empurrão, ninguém morre |
| Kawarimi | 3 cargas/round. Botão arma uma janela de 0,30 s; a carga é gasta mesmo se errar. Contra kunai: deixa um tronco e reaparece atrás do atacante. Contra shuriken: some numa nuvem de poeira e reaparece atrás de quem lançou |
| Shuriken | 3/round, reta (não teleguiada), 8 direções, **atordoa 0,7 s** (não mata). Crava na parede e pode ser recolhida (máx. 5) |
| Pisão | Cair na cabeça de alguém → stun de 0,7 s + quique. 1 s de imunidade a novo stun depois |
| Dash | 8 direções, 0,16 s, cooldown 0,65 s, **intangível** (kunai/shuriken/pisão não pegam). Não atravessa parede |
| Parede | Encostar segurando a direção dela → gruda. Cima/baixo escala; pulo = wall jump; direção oposta solta; no topo, sobe na borda |
| Teto | Bater a cabeça segurando pulo/cima → gruda e anda de cabeça para baixo; baixo ou pulo solta |
| Quinas | Parede → teto segurando cima; teto → parede com o direcional horizontal puro |
| Stamina | 2 s grudado (parede + teto somados), recarrega ao tocar o chão. Pisca amarelo (aviso) no fim |
| Invisível | Segurar baixo **parado no chão** por 2 s → 3 s invisível. Rivais só veem a poeira dos passos; o dono se vê a 30%. Atacar, lançar, Kawarimi ou levar stun revela |
| Arena | 320×180 (tiles 8px), zoom inteiro. Atravessa as bordas na horizontal e na vertical (wrap), shurikens também |
| Perigos | Nenhum: morte só por kunai |

## Controles

| Ação | Teclado / mouse | Controle |
|---|---|---|
| Mover / mirar | A D (W S para escalar, mirar e agachar) | Analógico |
| Pulo | Espaço | A |
| Dash | Shift | RB |
| Kunai | J / botão esq. | X |
| Shuriken | K / botão dir. | Y |
| Kawarimi | L / Ctrl | B |

Ações de input: `ninja_attack`, `ninja_throw`, `ninja_kawarimi` (novas) + `jump`,
`dash`, `move_*` (reusadas).

## Arquitetura

| Arquivo | Papel |
|---|---|
| `scripts/ninja/ninja_art.gd` | Toda a arte, procedural (mapas de caracteres 8px + contorno automático) |
| `scripts/ninja/ninja_level.gd` | Arena a partir de um mapa de texto: desenho, colisão fundida em retângulos, spawns, zoom inteiro, `wrap_pos` |
| `scripts/ninja/ninja_player.gd` | Movimento (máquina de estados NORMAL/WALL/CEILING/DASH/STUN/DEAD), ações, IA dos bots, visual/game feel |
| `scripts/ninja/ninja_shuriken.gd` | Projétil simulado em todos os peers; host corrige com `drop_at`/`stick_at` |
| `scripts/ninja/ninja_manager.gd` | Regras do host: rounds, kunai/parry/Kawarimi, shuriken, pisão, placar |
| `scenes/levels/ninja_arena.tscn`, `scenes/player/ninja_player.tscn` | Cenas |

- **Autoridade:** movimento é do dono do nó (padrão do PICO-8); **todo o combate é
  do host** — os jogadores só pedem (`NinjaManager.to_host`) e o host valida e
  transmite (`_all`). Sem peer (F6 no editor), tudo roda localmente com 3 bots.
- **Identidade pelo nome do nó:** `"bot_<i>"` ou `"<peer_id>"`. O
  `NinjaPlayer._enter_tree` deriva `player_index`, `is_bot` e a autoridade em
  todos os peers. Não dá para usar o estado de spawn do `MultiplayerSynchronizer`
  para isso: ele é aplicado depois do `_enter_tree`, e o cliente acabava com
  autoridade errada (bots) e índice 1 em todo mundo.
- **Hit-stop por jogador** (`freeze`), não `Engine.time_scale` (Invariant G1).

## Testes

```bash
GODOT="C:/Program Files (x86)/Steam/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe"
"$GODOT" --path . --script res://tools/test/ninja_mechanics.gd          # 24 checagens de regra/movimento
"$GODOT" --headless --path . --script res://tools/test/ninja_net.gd -- host &
"$GODOT" --headless --path . --script res://tools/test/ninja_net.gd -- client   # host + cliente ENet
"$GODOT" --headless --path . --script res://tools/art/gen_ninja_sheet.gd        # prévias da arte
```
