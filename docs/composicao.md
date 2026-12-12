# Composição — coleção de minijogos, personagens e loadouts

> Decisões fechadas em 2026-09-24, a partir de `.claude/questionario_composicao.md`
> e de 4 perguntas de acompanhamento. Este documento é a referência de design do
> modo composto. O roadmap de execução está em
> `docs/relatorio_roadmap_minigames.md` §8.

> ⚠️ **Parcialmente superado em 2026-12-12** pelo `docs/nucleo_universal.md`
> (Núcleo Universal v1.2). Superadas: C-01, C-03, C-04, C-06, C-07, C-11, C-20 a
> C-23 e C-25 (o dano em % e o FRAIL dão lugar ao escudo-bolha). Ajustadas: C-05,
> C-08, C-10 e C-24. Continuam valendo: C-02 e C-12 a C-19. A tabela completa está
> no §11 do Núcleo. A §6 (Sessão) continua sendo a referência da rede.

## 1. Decisões

| # | Tema | Decisão |
|---|---|---|
| C-01 | Escopo | **Por enquanto, 2 minijogos: Hellball e Ninjas.** A meta continua sendo 8 |
| C-02 | Perspectiva | **Tudo é plataforma (vista lateral).** Ímãs, Espadas e Cinco Elementos ganham versão de lado quando entrarem na coleção |
| C-03 | Personagem | **Visual + loadout padrão do seu minijogo. A física é comum a todos** |
| C-04 | Itens | **Exatamente 3 itens por minijogo**, cada um com até 2 mecânicas |
| C-05 | Kit básico | **Punch, Guard e Dash estão sempre disponíveis.** Itens podem **substituir** uma ação básica (as Botas trocam o dash comum pelo intangível) |
| C-06 | Dano | **Estilo Smash, em tudo:** acertos somam % de dano, e quanto maior a %, maior o empurrão. **Nenhum item mata direto**: a kunai e a espada passam a dar dano com empurrão crescente |
| C-07 | Morte | **Morre-se pelo mapa:** sair por uma borda aberta mata sempre. **Perigos do mapa** (lava, espinhos…) dão dano; com **≥ 100%** o jogador entra em **FRAIL**, e qualquer dano de perigo do mapa passa a ser letal. A % continua subindo acima de 100 |
| C-08 | Regras da partida | As regras de dano e morte (C-06, C-07) são **as mesmas em qualquer mapa**; o mapa define só a geometria, as bordas (abertas ou com wrap) e os perigos |
| C-09 | Slots vazios | Cada slot vazio dá um **bônus passivo pequeno** (ex.: +10% de velocidade) |
| C-10 | Modo "personagem" | O personagem vem com os **3 itens do seu minijogo, fixos** |
| C-11 | Modo "loadout" | **Qualquer visual + até 3 itens de qualquer minijogo.** Repetição permitida (personagem e itens) |
| C-12 | Sessão | **Sessão com placar acumulado, sem desconectar entre partidas.** O host escolhe como vem o próximo mapa: **playlist, votação ou aleatório** |
| C-13 | Conexão | **ENet (LAN/IP) durante a fundação**; Steam Lobbies na Fase 4 do plano de arquitetura |
| C-14 | Jogadores | **2–4 primeiro, depois 6, e 8 no futuro** |
| C-15 | Autoridade | **Movimento no cliente, combate no host.** Todo efeito que move outro jogador vira **um único RPC de deslocamento validado** |
| C-16 | Entrada tardia | Entra como **espectador** e joga a partir do próximo mapa |
| C-17 | Saída | **O placar de quem sai é salvo** (volta com ele se reconectar). **Se o host cair:** agora, todos voltam ao menu com o placar preservado; **migração automática de host na Fase 4**, junto com o Steam (com IP direto o novo host precisaria de porta aberta) |
| C-18 | Arte | **Escala comum de personagem** (8–10 px de altura, tiles de 8 px, zoom inteiro — a escala do Ninjas). Cada minijogo mantém o estilo dos seus mapas |
| C-19 | Mapas | **Cenas no editor do Godot (TileMap).** Qualquer mapa pode ser jogado por qualquer personagem |
| C-20 | Conteúdo | Por minijogo: **8 mapas + 1 powerup + 1 evento** temáticos (o powerup e o evento aparecem nos 8 mapas) |
| C-21 | Ordem | **Fundação primeiro**, depois a fatia vertical Hellball + Ninjas nos dois modos compostos, depois conteúdo e novos minijogos |
| C-22 | Hellball | **A base do Hellball é o modo PICO-8** (bola de fogo carregável, Selo de troca). A **leveza** do PICO-8 já é a % do Smash e vira o sistema de dano comum. O Hellball Plataforma antigo vira legado. A Barrigada sai |
| C-23 | 3º item do Hellball | **Escudo refletor**, que exige ficar parado. Nenhum item do Hellball substitui ação básica, então não há conflito de dash no loadout |
| C-24 | Botões | **3 botões de slot:** teclado **J / K / L**, controle **□ / △ / ○**. Toque = mecânica primária; ↓ + botão = secundária. Mecânicas passivas (parede) e de gesto (invisibilidade) não gastam botão |
| C-25 | Lava | Segue a regra geral: **dá dano**; se o jogador estiver **FRAIL**, ele **explode** (morre) |

## 2. Jogos de origem

| Minijogo | Homenageia |
|---|---|
| Ninjas | TowerFall |
| Hellball | Warlock (mod de Warcraft III) e MageQuit |

## 3. Modelo de dano (C-06, C-07)

- Cada jogador tem uma **% de dano** (começa em 0, sem teto) e sobe a cada acerto.
- **Empurrão = força base do golpe × (1 + % × fator)**. É a leveza do PICO-8
  (`pico8_platform_player.gd`, `apply_knockback`) generalizada e sem o teto de 8.
- **FRAIL** (≥ 100%): indicador visual forte no personagem (o vermelho de perigo
  `#E63A2E`, pareado com uma forma para não depender só da cor). A partir daí, um
  perigo do mapa mata.
- **Bordas:** um mapa pode ter bordas **abertas** (sair mata sempre) ou com **wrap**
  (atravessa). Os mapas do Ninjas mantêm o wrap nas 4 bordas; neles, a morte vem
  dos perigos com FRAIL.
- **Defesas respondem ao acerto, não à morte:** o Guard reduz o empurrão, o
  Kawarimi anula o acerto inteiro e troca de lugar, o dash intangível ignora.

**Consequência para o Ninjas avulso:** a kunai deixa de ser letal e acabam os
rounds de 1 vida. O `docs/ninjas.md` descreve as regras atuais até a fase C2.

## 4. Itens da fatia vertical

| Minijogo | Item | Mecânicas |
|---|---|---|
| Ninjas | **Botas do ninja** | Andar em parede e teto (com stamina) · substitui o dash pelo dash intangível |
| Ninjas | **Armas do ninja** | Kunai (corpo a corpo) · shuriken (reta, recolhível) |
| Ninjas | **Jutsus ninja** | Kawarimi (janela de 0,30 s) · invisibilidade (segurar baixo parado) |
| Hellball | **Bola de fogo** | Projétil carregável; carga alta = "aumentada" |
| Hellball | **Selo** | Lança o selo; 2ª ativação teleporta; acertar um rival troca de lugar |
| Hellball | **Escudo refletor** | Reflete projéteis enquanto ativo; **exige ficar parado** (mover cancela) |

## 5. Perguntas ainda abertas

Nenhuma. As 4 perguntas de acompanhamento foram respondidas em 2026-09-24
(C-23 a C-25; a pergunta sobre dois itens que substituem o dash deixou de
existir com a saída da Barrigada).

## 6. Fase C0 — Sessão e rede (implementada em 2026-09-24)

**Como jogar:** Jogar → **Sessão · Hellball + Ninjas** → Hospedar (ou Entrar) →
Iniciar Jogo. Entre um mapa e outro todos ficam no **lobby da sessão**: placar,
personagem/loadout de cada um e o critério do próximo mapa. O host escolhe o
critério (playlist, votação, aleatório), o modo (personagem ou loadout) e os mapas
da rotação, e aperta **Iniciar próximo mapa**.

| Peça | Arquivo | O que faz |
|---|---|---|
| Sessão | `scripts/network/session.gd` (autoload `Session`) | Estado do host replicado para todos; placar por `uid`; barreira de cena; espectador; volta ao lobby sem desconectar; placar preservado se o host cair |
| Identidade | `scripts/network/network_manager.gd` | `uid` estável por instalação (`user://identidade.cfg`), único na sala; perfil `character`/`loadout` validado no host; sinais `player_left` e `disconnected` |
| Personagens e itens | `scripts/game/character_catalog.gd` | Ninja e Demônio, os 6 itens, `sanitize()` (modo personagem = 3 itens fixos; modo loadout = até 3, sem repetir) |
| Mapas | `scripts/game/map_registry.gd` | Os 3 mapas da coleção (2 do Hellball, 1 do Ninjas) |
| Lobby da sessão | `scenes/ui/session_lobby.tscn` + `scripts/ui/session_lobby.gd` | A tela entre mapas |
| Gerentes | `ninja_manager.gd`, `pico8_platform_manager.gd` | Esperam a barreira, ignoram espectadores, removem quem sai, reportam o resultado e voltam ao lobby |

**Pontuação:** vitória no mapa = 3 pontos; cada abate = 1 ponto
(`Session.POINTS_WIN`/`POINTS_KILL`). Bots não pontuam.

**Três problemas de rede resolvidos no caminho** (valem para qualquer minijogo
que entrar na coleção):

1. **Autoridade no cliente:** o nó do jogador chega ao cliente sem a autoridade do
   dono, e o estado de spawn é aplicado tarde demais. A identidade vai no **nome do
   nó** (`"bot_<i>"` ou `"<peer_id>"`) e o `_enter_tree` do jogador a deriva em todos
   os peers. O Hellball (PICO-8) herdou a correção do Ninjas.
2. **Spawn antes de a cena existir:** o host spawnava na hora e o cliente ainda não
   tinha a cena, então o spawn se perdia. Agora o host espera a **barreira de cena**.
   Para o espectador que entra no meio, cada jogador tem um **`SpawnGate`**, um
   sincronizador que sempre pertence ao host (o Godot só aplica o filtro de
   visibilidade do spawn aos sincronizadores do host).
3. **Broadcast para quem ainda carrega:** um RPC para um nó que o peer ainda não tem
   estraga o cache de caminhos daquele nó para o resto do mapa. Numa sessão, os
   gerentes só enviam para `Session.broadcast_peers()`.

**Limitações conhecidas:**
- Os RPCs cosméticos dos próprios jogadores (fumaça do ninja, efeitos da bola de
  fogo) ainda vão para todos. Um espectador pode perder efeitos de um jogador que
  disparou algum enquanto ele carregava a cena. A jogabilidade não é afetada.
- O personagem e o loadout são guardados e validados, mas **ainda não mudam o
  jogo**: no mapa do Ninjas todos são ninjas e no do Hellball todos são capivaras.
  O efeito vem na fase C1 (personagem unificado). O ícone do Demônio no lobby é a
  capivara PICO-8 até a arte de 8 px da fase C3.
- `MAX_PEERS = 4` (C-14).

**Testes:**

```bash
GODOT="C:/Program Files (x86)/Steam/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe"
# 3 processos (host, A, e B ~7 s depois); acrescente "hellball" nos 3 para o mapa do Hellball
"$GODOT" --headless --path . --script res://tools/test/session_net.gd -- host &
sleep 1; "$GODOT" --headless --path . --script res://tools/test/session_net.gd -- a &
sleep 7; "$GODOT" --headless --path . --script res://tools/test/session_net.gd -- b
```
