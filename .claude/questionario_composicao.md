# Questionário 2 — Coleção de 8 minijogos, personagens e loadouts

**Base:** pedido de 2026-09-24 + varredura do código + `docs/relatorio_roadmap_minigames.md` §8 + `.claude/plano_arquitetura.final.md`.
**Como responder:** marque um `[x]` e **salve o arquivo** (Ctrl+S). O ✅ é a recomendação (default). Se concordar com todos os ✅, basta dizer "tudo default". Onde for livre, escreva uma linha.

---

## Diagnóstico: a arquitetura de hoje aguenta o modo composto online?

**Não.** Cada minijogo roda bem sozinho, mas eles foram construídos como jogos separados que só dividem o menu. O modo composto precisa que eles compartilhem personagem, regras e sessão, e hoje não compartilham nenhum dos três.

| #   | Lacuna                                                                                                                                                                                                                        | Evidência no código                                                                                                                                                                         | Gravidade                                              |
| --- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------ |
| L1  | **Não existe sessão entre minijogos.** Todo fim de partida desconecta a rede e volta ao menu principal                                                                                                                        | `NetworkManager.disconnect_game()` em `arena_rules_base.gd:176`, `last_standing_manager.gd:183`, `moba_match_manager.gd:512`, `pico8_platform_manager.gd:316`, `ninja_manager.gd:545`       | 🔴 bloqueia                                            |
| L2  | **4 controladores de personagem sem relação entre si**, com as mecânicas embutidas neles                                                                                                                                      | `HellballPlayer2DBase` (+ Topdown/Ímãs/Espadas/MOBA), `Pico8PlatformPlayer`, `NinjaPlayer`, `player.gd` 3D. As Botas, as Armas e os Jutsus do ninja estão todos dentro de `ninja_player.gd` | 🔴 bloqueia                                            |
| L3  | **Duas perspectivas incompatíveis**: plataforma (gravidade, parede) e topdown (8 direções, sem gravidade). As Botas do ninja não têm sentido numa arena topdown                                                               | Plataforma: Hellball Plataforma, PICO-8, Ninjas. Topdown: Hellball Topdown, Ímãs, Espadas, Cinco Elementos                                                                                  | 🔴 decisão de design                                   |
| L4  | **Escalas diferentes**: zoom de câmera de 0,9 a 4,6 e velocidade de corrida de 88 a 190 px/s. Um ninja de 8px ao lado de uma capivara de 38px quebra a leitura                                                                | `hellball_topdown.tscn` zoom 0.9, `sword_arena.tscn` 4.6, `ninja_player.gd` RUN_SPEED 88, `pico8_platform_player.gd` SPEED 190                                                              | 🟠                                                     |
| L5  | **Não há vocabulário comum de efeito/morte**: Hellball = empurrão + lava tira vida; Espadas e Ninjas = morte em 1 golpe; Cinco Elementos = HP com matriz de elementos. Uma kunai acertando um demônio com guard não tem regra | Cada gerente resolve dano do seu jeito                                                                                                                                                      | 🔴 decisão de design                                   |
| L6  | **O loadout é global, não por jogador.** `MatchSettings.items_pool` vale para todos, só tem 2 itens (Charge Gun, Teleport Gun) e não é replicado: cada peer aplica o preset localmente                                        | `match_settings.gd:41-44`, `item_catalog.gd`, CRÍTICA 8 do roadmap                                                                                                                          | 🔴 bloqueia                                            |
| L7  | **O lobby não carrega personagem nem itens**: o dado do jogador é só `{name, color_index}`                                                                                                                                    | `network_manager.gd:13`                                                                                                                                                                     | 🔴 bloqueia                                            |
| L8  | **Autoridade quebrada no cliente nos modos antigos**: o nó replicado chega ao cliente sem a autoridade do dono (o Ninjas já corrige com identidade pelo nome do nó). Há ainda `watch_mode = 0` inválido em 7 cenas            | `*_manager*.gd` só chamam `set_multiplayer_authority` no host; `scenes/player/*.tscn`                                                                                                       | 🔴 bug                                                 |
| L9  | **Identidade de jogador inconsistente**: alguns gerentes usam o `peer_id`, outros o `player_index` (bots)                                                                                                                     | `arena_manager_2d_base.gd` vs `pico8_platform_manager.gd` / `ninja_manager.gd`                                                                                                              | 🟠                                                     |
| L10 | **Powerup e evento de arena só existem em 3D**, e só nas arenas de lava, que o ADR-01 remove                                                                                                                                  | `powerup_base.gd` (`Area3D`), `arena_event_manager.gd` (`Vector3`)                                                                                                                          | 🟠 bloqueia o roadmap de conteúdo                      |
| L11 | **Não há registro de minijogos/mapas**: as listas estão copiadas à mão em 3 arquivos, e só 2 modos têm seleção de arena                                                                                                       | `mode_select.gd`, `lobby.gd`, `hud.gd`                                                                                                                                                      | 🟠                                                     |
| L12 | **Input por ação específica** (`ninja_attack`, `teleport_gun`, `cast_spell`…). Com loadout livre, o botão tem que pertencer ao **slot**, não ao item                                                                          | `project.godot [input]`                                                                                                                                                                     | 🟠                                                     |
| L13 | **Transporte só LAN/IP direto**, com no máximo 4 peers. Steam/EOS (ADR-03/10) e o envelope de 2–8 jogadores (ADR-02) estão planejados, não feitos                                                                             | `network_manager.gd:9,17`                                                                                                                                                                   | 🟡 para jogar com amigos na internet                   |
| L14 | **Movimento é do cliente.** Com itens que movem o outro (ímã puxa, Teleport troca, Kawarimi reposiciona), cada efeito precisa de um RPC "mova-se" para o dono                                                                 | `hellball_player_2d_base.gd`, `ninja_manager._b_kawarimi`                                                                                                                                   | 🟡 funciona hoje; vira fonte de dessync com mais itens |

**O que já ajuda:** a camada de regras `ArenaRulesBase`, o `ItemCatalog` declarativo (semente do sistema de itens), o combate resolvido no host (o Ninjas e o Espadas já seguem esse padrão), os bots, o mapa em texto do Ninjas e os ADRs de rede aprovados.

---

## Bloco A — Composição da coleção

### Q1. Quais são os 8 minijogos?

**Contexto:** hoje há 7 minijogos 2D distintos (Hellball Plataforma, Hellball Topdown, PICO-8, Ímãs, Espadas, Cinco Elementos, Ninjas) e 2 variantes de arte (MOBA PICO-8, e o PICO-8 é quase um Hellball Plataforma). Os modos "em breve" (Capivara Bomb, King of the Hill, Corrida, Roubo de Comida) são **regras**, não personagens com itens.

- [ ] a) Consolidar as variantes: PICO-8 vira mapa/skin do Hellball Plataforma, MOBA PICO-8 vira skin do Cinco Elementos; ficam 6 bases + 2 minijogos novos — ✅
- [ ] b) Os 7 atuais + 1 novo
- [x] c) Outra lista: Por enquanto, apenas o hellball e o ninjas
      **Sua resposta (e, se houver novos, quais homenageiam o quê):**

### Q2. Perspectiva

**Contexto:** é a decisão mais cara (L3). Plataforma e topdown têm física diferente; um mesmo item precisa de duas implementações para existir nas duas.

- [ ] a) Cada item declara em que perspectivas funciona; o **mapa** decide a perspectiva da partida; a tela de loadout só oferece itens compatíveis — ✅
- [x] b) Tudo vira plataforma (Ímãs, Espadas e Cinco Elementos ganham versão de lado)
- [ ] c) Tudo vira topdown (Hellball Plataforma, PICO-8 e Ninjas ganham versão de cima)
- [ ] d) O modo composto só mistura minijogos da mesma perspectiva
      **Sua resposta:**

### Q3. O que é um "personagem"?

- [x] a) Visual (demônio, ninja, capivara…) + o **loadout padrão** do seu minijogo. A física é comum a todos — ✅
- [ ] b) Visual + atributos passivos próprios (velocidade, peso, altura de pulo) + loadout padrão
- [ ] c) O personagem traz a física do seu minijogo (o ninja sempre anda como ninja)
      **Sua resposta:**

### Q4. Decomposição em itens

**Contexto:** você definiu o Ninjas = Botas (parede + dash intangível), Armas (kunai + shuriken), Jutsus (Kawarimi + invisibilidade). Cada item agrupa até 2 mecânicas (primária/secundária), como em `docs/items.md`.

- [x] a) Todo minijogo se decompõe em **exatamente 3 itens** (8 × 3 = 24 itens) — ✅
- [ ] b) Número variável por minijogo
      **Sua resposta (se quiser, proponha os 3 itens do Hellball: ex.: Charge Gun, Teleport Gun, Chifres/Guard?):**

### Q5. Kit básico (sem item)

**Contexto:** o `AGENTS.md` §7 diz que Punch, Guard e Dash estão **sempre** disponíveis. Mas o dash intangível agora é parte das Botas do ninja.

- [ ] a) Kit básico = andar + pular (+ punch fraco). Todo o resto vem de item — ✅ (dá peso à escolha do loadout)
- [x] b) Punch, Guard e Dash continuam sempre disponíveis; as Botas trocam o dash comum pelo intangível
      **Sua resposta:**

---

## Bloco B — Regras da partida mista

### Q6. Vocabulário comum de efeito e morte

**Contexto:** L5. Sem isto, "kunai acerta demônio que está no guard" não tem resposta.

- [ ] a) Todo item emite efeitos de um vocabulário fixo (**LETAL, STUN, EMPURRÃO, DESLOCAMENTO, DANO n**) e toda defesa responde a esse vocabulário (guard reduz empurrão, Kawarimi anula letal/stun, dash ignora tudo). Morre-se por efeito LETAL ou por perigo do mapa (lava etc.) — ✅
- [ ] b) HP universal: todo item causa dano, morre com 0
- [x] c) Estilo Smash: porcentagem de dano aumenta o empurrão; morre-se saindo da arena
      **Sua resposta:**

### Q7. Equilíbrio de loadout

**Contexto:** itens letais (kunai, espada) competem com itens de empurrão.

- [ ] a) Livre, máximo 3; o host pode banir itens por partida — ✅
- [ ] b) Orçamento de pontos (cada item custa pontos; 3 slots, orçamento fixo)
- [ ] c) Draft: jogadores escolhem em turnos, sem repetir
- [x] d) Smash: A (kunai, espada) passa a atribuir dano não-letal, mas que empurra incrementalmente
      **Sua resposta:**

### Q8. Menos itens dá compensação?

**Contexto:** "quantos itens (máximo 3)" permite ir com 1 ou 2.

- [x] a) Sim: cada slot vazio dá um bônus passivo pequeno (ex.: +10% velocidade) — ✅
- [ ] b) Não, menos itens é só desvantagem (ou estilo)
      **Sua resposta:**

### Q9. Os dois modos compostos

- Modo "personagem de preferência": [X] a) O personagem vem com os 3 itens do seu minijogo, fixos — ✅ [ ] b) Outro: **\_\_**
- Modo "loadout": [X] a) Qualquer visual + até 3 itens de qualquer minijogo — ✅ [ ] b) Só itens de até 2 minijogos diferentes
- Repetição: [X] a) Dois jogadores podem escolher o mesmo personagem/itens — ✅ [ ] b) Não podem
  **Sua resposta:**

### Q10. Sessão (vários minijogos seguidos)

**Contexto:** L1. Hoje cada partida é isolada e desconecta ao fim.

- [x] a) Sessão com placar acumulado: o host monta uma playlist de mapas; entre um e outro todos voltam ao lobby **sem desconectar** e podem trocar de personagem/loadout — ✅
- [x] b) Votação do próximo mapa ao fim de cada partida
- [x] c) Mapa aleatório
      **Sua resposta:**

### Q11. Regras do mapa numa partida mista

**Contexto:** num mapa do Hellball a lava tira vida; num do Ninjas a partida é em rounds de 1 vida.

- [ ] a) O **mapa** traz as regras do minijogo de origem (vidas, perigos, condição de vitória); os personagens trazem só os itens — ✅
- [ ] b) Regras únicas para todo o modo composto (ex.: 3 vidas, último vivo vence), independentes do mapa
- [x] c) Pensando na pluralidade de items, é mais fácil instituirmos que os items dão dano, e os personagens ficam mais leves, morrendo ao sair do mapa/tocar a lava/tocar espinhos/etc.
      **Sua resposta:**

---

## Bloco C — Online

### Q12. Como os amigos se conectam

**Contexto:** L13. Hoje é IP direto; na internet isso exige abrir porta no roteador.

- [x] a) Manter ENet (LAN/IP) enquanto a fundação é feita; Steam Lobbies na Fase 4 do plano de arquitetura — ✅
- [ ] b) Steam Lobbies já, antes do modo composto
- [ ] c) Servidor/relay próprio
      **Sua resposta:**

### Q13. Jogadores por sala no modo composto

- [x] a) 2–4 primeiro (o `MAX_PEERS` atual); 6 depois; 8 no futuro — ✅
- [ ] b) 2–8 desde o início (ADR-02)
      **Sua resposta:**

### Q14. Autoridade de movimento

**Contexto:** L14. Hoje o dono move o próprio personagem e o host resolve o combate (etapa A do plano). Itens que movem o outro exigem RPC para o dono.

- [x] a) Manter movimento no cliente + combate no host; padronizar o "efeito de deslocamento" como RPC único validado — ✅ (mais barato; a Fase 3 do plano vem depois)
- [ ] b) Mover o movimento para o host com predição (Fase 3 do plano) antes do modo composto
      **Sua resposta:**

### Q15. Quem entra no meio da sessão

- [x] a) Entra como espectador e joga a partir do próximo mapa — ✅
- [ ] b) Não pode entrar depois que a sessão começou
      **Sua resposta:**

### Q16. Quem sai no meio da sessão

- [x] a) O jogo salva o placar do jogador, e se for o host, jogo atribui imediatamente um novo jogador como host
      **Sua resposta:**

---

## Bloco D — Conteúdo (roadmap §8)

### Q16. Arte na partida mista

**Contexto:** L4. Ninja 8px estilo TowerFall, capivara PICO-8 16px, Hellball em polígonos, Cinco Elementos com hanzi.

- [x] a) Escala comum de personagem (ex.: 8–10px de altura, tiles de 8px, zoom inteiro); cada minijogo mantém o seu estilo de mapa, mas os personagens seguem a escala comum — ✅
- [ ] b) Um estilo único para todo o jogo
- [ ] c) Cada um no seu estilo e escala; aceitar a mistura
      **Sua resposta:**

### Q17. Como os 64 mapas são feitos

- [ ] a) Mapas em texto (como `ninja_level.gd`), um formato por perspectiva; editar um mapa = editar um arquivo — ✅
- [x] b) Cenas montadas no editor do Godot (TileMap)
      **Sua resposta:**

### Q18. Mapas atravessam minijogos?

- [x] a) Sim: num modo composto, qualquer mapa da perspectiva certa pode ser jogado por qualquer personagem — ✅
- [ ] b) Não: cada mapa só existe dentro do seu minijogo
      **Sua resposta:**

### Q19. Powerup e evento: por minijogo ou por mapa?

**Contexto:** o pedido diz "cada minijogo deve possuir 8 mapas … e possuem um powerup … e um evento".

- [x] a) **Por minijogo**: 1 powerup + 1 evento temáticos, presentes nos 8 mapas daquele minijogo (8 + 8 no total) — ✅
- [ ] b) **Por mapa**: cada mapa tem o seu (64 + 64)
- [ ] c) Por minijogo, com 1–2 mapas especiais que trazem um evento próprio
      **Sua resposta:**

### Q20. Jogo de origem de cada minijogo

**Contexto:** as homenagens guiam mapas, powerup e evento. Complete (ou corrija) a tabela:

Vamos primeiro focar nos dois primeiros (Ninjas e Hellball):

| Minijogo              | Jogo de origem homenageado         |
| --------------------- | ---------------------------------- |
| Ninjas                | TowerFall                          |
| Hellball (Plataforma) | Warlock (mod warcraft 3), MageQuit |

Jogos a serem refeitos ou refinados:

| PICO-8 | **\_\_** |
| Ímãs | **\_\_** |
| Espadas | **\_\_** (Nidhogg?) |
| Cinco Elementos | **\_\_** (Dota/LoL + Magicka?) |
| 7º | **\_\_** |
| 8º | **\_\_** |

### Q21. Ordem de trabalho

- [x] a) Fundação primeiro (sessão → personagem unificado → vocabulário de efeitos), depois uma **fatia vertical** com 2 minijogos (Ninjas + Hellball Plataforma) nos dois modos compostos, depois os outros minijogos e o conteúdo — ✅
- [ ] b) Conteúdo primeiro (8 mapas por minijogo), composição depois
- [ ] c) As duas frentes em paralelo
      **Sua resposta:**
