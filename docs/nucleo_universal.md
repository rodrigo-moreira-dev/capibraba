# Núcleo Universal — design do jogo (v1.2)

> **Status:** referência de design vigente, fechada em 2026-12-12. Substitui o
> modelo de dano e de composição de `docs/composicao.md` (ver §11). A ordem de
> implementação está no §12.
>
> **Para quem implementa (pessoa ou LLM):** os números das tabelas são o ponto de
> partida do beta, não verdades. Quando um número mudar em teste, mude aqui primeiro.

## 1. Visão

Jogo de plataforma 2D de **combate letal com segunda chance**. Rodadas curtas
(60–120 s), melhor-de-3 por padrão. Mais perto de TowerFall e Bopl Battle que de
Smash. Fácil de aprender e profundo de dominar. A meta é ter **8 modos, 8 arquétipos
e 24 itens**, em free-for-all de até 8 jogadores, com times (2v2) como opção.

**Pilares**

1. **O movimento é a alma:** dash, wall jump, slide.
2. **Toda habilidade tem custo e aviso.**
3. **O contato é forçado:** a meditação pune quem foge e a morte súbita a desliga.
4. **Leitura vale mais que reflexo:** janelas de defesa e avisos legíveis.

## 2. Núcleo (vale para todos os personagens)

| Elemento | Regra |
|---|---|
| Escudo-bolha | Começa cheio. **É binário:** inteiro ou quebrado. Sem escudo, o próximo Dano mata |
| Quebra de escudo | Quem tem o escudo quebrado ganha 0,3 s de invulnerabilidade |
| Meditação | No chão e parado, 3 s regeneram o escudo inteiro. Qualquer Dano ou Controle interrompe. Aviso visual e sonoro forte. Pode meditar com o escudo cheio (sem efeito) |
| Morte súbita | A partir de `MatchSettings.core_sudden_death_time` (**padrão 30 s** de rodada) a meditação desliga e **a faixa de perigo começa a crescer** (1 tile a cada 2,5 s, até 35% do eixo de perigo por lado). Configurável |
| Stamina | **2 cargas inteiras.** O dash gasta 1. Recupera 1 carga a cada 4 s, inclusive no ar |
| Pulo | Simples. Pulo duplo só por item |
| Wall jump | Universal, sem custo e sem recarga |
| Pisão | Universal, sem custo. Cair na cabeça de alguém dá stun de 0,7 s, com som e animação de "tonto". **Nunca causa Dano** |
| Dash | Universal: 8 direções, i-frames, gasta 1 stamina. Atravessa inimigos, projéteis e objetos, mas não plataformas |
| Slide | No fim de um dash, apertar baixo desliza de graça e conserva o momento |
| Grudar em parede ou teto | Não é universal: só por item |
| Imunidade a Controle | Depois de qualquer Controle, o jogador fica 1 s imune a novo Controle |
| Respawn | 3 s nos modos de objetivo; eliminação nos modos de combate |

### 2.1 Itens básicos (sempre disponíveis, fora dos 24)

| Item | Regra |
|---|---|
| **Punch** | **Carregável**, inclusive no ar e andando. Toque = empurrão leve. Carga cheia (0,6 s) = empurrão forte + stun de 0,5 s. **Nunca causa Dano.** Recarga de 0,4 s |
| **Guard** | Segurar **bloqueia o Dano vindo da frente**. O empurrão ainda acontece, reduzido. Movimento −50% e sem atacar enquanto segura. Não protege de Controle. **Sem custo, mas com banco de guard:** o banco esvazia cada vez mais rápido quanto mais tempo o Guard fica pressionado, e a redução de empurrão cai de 80% para 40% em 3 s. Cada Dano bloqueado gasta 30% do banco. **Banco vazio = guard break: 1 s sem Guard** (aviso amarelo antes). Soltar recarrega o banco |
| **Dash** | O dash do núcleo. Um item pode substituí-lo (ex.: Botas de Investida) |

## 3. Classes de efeito

Toda mecânica declara a sua classe. Não existe efeito sem classe.

| Classe | O que faz | Exemplos |
|---|---|---|
| **Dano** | Quebra o escudo. Sem escudo, mata | Kunai, shuriken, Bola de fogo cheia, Martelo, perigo do mapa |
| **Empurrão** | Só desloca. Mata indiretamente, porque o perigo do mapa é Dano | Punch, Onda de Choque, Brado |
| **Controle** | Stun, congelar, imobilizar ou lentidão. **Nunca é Dano** | Pisão, Rede, Cetro de Gelo |

**Durações de Controle:** só 0,5, 0,7 ou 1,0 s. Nada passa de 1,0 s.

## 4. Mapas

| Tipo | Portais (atravessa e reaparece do outro lado) | Perigo |
|---|---|---|
| **Horizontal** | Bordas esquerda e direita | Bordas de cima e de baixo |
| **Vertical** | Bordas de cima e de baixo | Bordas esquerda e direita |

**O perigo é Dano:** quebra o escudo e devolve o jogador para dentro (rebote).
Sem escudo, mata. Escala do Ninjas: tiles de 8 px, personagem de 8–10 px, zoom
inteiro. "1 tile" nas tabelas = 8 px.

## 5. Controles

| Ação | Teclado | Controle |
|---|---|---|
| Mover / mirar (8 direções) | WASD | Analógico |
| Pulo | Espaço | A |
| Dash | Shift | L2 |
| Item de **Ataque** | J / clique esquerdo | X |
| Item de **Utilidade** | K / clique direito | Y |
| Item de **Defesa** | L / Ctrl | B |
| Punch (segurar carrega) | U | R2 |
| Guard | I | RB |

Mecânicas de contato (grudar na parede), de gesto (invisibilidade) e de pulo
(pulo duplo) não ocupam botão.

## 6. Regras de item

1. **Cada item tem 2 mecânicas**, em geral 1 ativa + 1 passiva.
2. **Toda habilidade tem custo e aviso.**
3. **Cada item pertence a um eixo:** Ataque (J), Utilidade (K) ou Defesa (L).
   Todo arquétipo tem exatamente 1 item de cada eixo.
4. **Todo arquétipo tem pelo menos 1 fonte de Dano** (o item de Ataque).
5. **Todo arquétipo tem exatamente 1 janela de defesa** (o item de Defesa):
   0,25–0,35 s, gasta a carga mesmo errando.
6. **Toda passiva vale no FFA.** Efeitos de time são bônus extras. Nada de
   bônus de 15% ou menos: o mínimo é 20%, ou um efeito discreto.
7. **A stamina é contada em cargas inteiras.**
8. **Nomes únicos** em todo o jogo.

## 7. Os 8 arquétipos

| # | Arquétipo | Verbo | Fantasia | Ataque (J) | Utilidade (K) | Defesa (L) |
|---|---|---|---|---|---|---|
| 1 | **Assassino** (Ninja) | emboscar | letalidade e furtividade | Armas do Ninja | Botas do Ninja | Jutsus Ninja |
| 2 | **Rushdown** | avançar | pressão constante | Luvas de Impacto | Botas de Investida | Colar da Fúria |
| 3 | **Zoner** (Demônio) | posicionar | dono do espaço | Bola de Fogo | Selo | Espelho |
| 4 | **Tanque** | resistir | ninguém me move | Martelo Pesado | Brado | Couraça |
| 5 | **Suporte** | sustentar | manter vivo, virar lutas | Cajado de Luz | Vínculo | Santuário |
| 6 | **Armadilheiro** | preparar | ganhar antes de você chegar | Detonador | Rede | Isca |
| 7 | **Mobilidade** | reposicionar | rotas que ninguém tem | Asas Planadoras | Salto Duplo | Gancho |
| 8 | **Controle** | interromper | ditar o ritmo | Cetro de Gelo | Onda de Choque | Aura Lenta |

## 8. Os 24 itens

Colunas: **Ativa** e **Passiva** (com classe de efeito), **Custo/recarga**,
**Aviso** (o que o rival vê ou ouve) e **Counterplay**.

### 1 · Assassino (Ninja)

| # | Item | Ativa | Passiva | Custo / recarga | Aviso | Counterplay |
|---|---|---|---|---|---|---|
| 1 | **Armas do Ninja** (Ataque) | **Kunai** (J): golpe em 8 direções, Dano + empurrão. Duas kunais de frente = **parry**: os dois são empurrados e ninguém perde escudo. **Shuriken** (K): reta, 8 direções, **Dano**. Crava na parede e pode ser recolhida | — (o item tem 2 ativas) | Kunai: recarga 0,5 s. Shuriken: 2 por rodada, estoque máx. 3, recarga 1,0 s | Kunai: wind-up de 80 ms. Shuriken: brilho ao lançar | Guard bloqueia de frente; dash atravessa |
| 2 | **Botas do Ninja** (Utilidade) | **Escalada** (contato): encostar segurando a direção gruda por até 1 s; sobe, desce e passa de parede para teto | **+1 carga de stamina (3)** e **slide melhorado** (+50% de distância) | Escalada: 1 stamina | Poeira na parede | Rota previsível; escalar gasta o dash |
| 3 | **Jutsus Ninja** (Defesa) | **Kawarimi** (L): janela de 0,30 s. Contra kunai, deixa um tronco e reaparece atrás do atacante; contra shuriken, some em poeira e reaparece atrás de quem lançou | **Invisibilidade** (gesto): baixo parado por 2 s → 3 s invisível. Rivais só veem a poeira dos passos. Atacar, lançar, Kawarimi ou Controle revelam | Kawarimi: 3 cargas por rodada, gasta ao errar | Tronco / nuvem de poeira | Kawarimi gasto ao errar; o Olho do Espelho revela |

### 2 · Rushdown

| # | Item | Ativa | Passiva | Custo / recarga | Aviso | Counterplay |
|---|---|---|---|---|---|---|
| 4 | **Luvas de Impacto** (Ataque) | **Combo** (J): 3 golpes rápidos (alcance 1 tile). 1º e 2º = empurrão leve; 3º = empurrão forte e **Dano só se o 1º e o 2º conectaram** | **Ímpeto**: +1 stamina por combo completo | Recarga 0,6 s; errar = 0,4 s de recuperação | Punho brilha laranja no 3º golpe | Guard bloqueia a sequência; o erro é punível |
| 5 | **Botas de Investida** (Utilidade) | **Investida** (Shift, **substitui o dash**): dash com i-frames que dá empurrão leve em quem atravessa. Não afeta quem está no Guard | **Corrida**: 1 s correndo no chão leva à velocidade máxima; nela, o próximo combo começa no 2º golpe | 1 stamina | Rastro laranja na velocidade máxima | Não atravessa plataformas: parede para o Rushdown |
| 6 | **Colar da Fúria** (Defesa) | **Contra-ataque** (L): janela de 0,25 s. O golpe recebido é anulado e o atacante leva empurrão forte | **Sangue Quente**: com o escudo quebrado, +20% de velocidade e stamina a cada 3 s (em vez de 4 s) | Recarga 8 s, gasta ao errar | Aura vermelha no Sangue Quente | Erro punível; sem escudo, o próximo Dano mata |

### 3 · Zoner (Demônio)

Reaproveita a Bola de fogo e o Selo do Hellball PICO-8.

| # | Item | Ativa | Passiva | Custo / recarga | Aviso | Counterplay |
|---|---|---|---|---|---|---|
| 7 | **Bola de Fogo** (Ataque) | **Disparo carregável** (J, segurar): 0,2–1,0 s. Carga cheia = **Dano** + empurrão; parcial = empurrão proporcional | **Recuo**: o tiro cheio desliza o Demônio 1 tile para trás | Tiro cheio: 1 stamina. Recarga 1,0 s | O orbe cresce e brilha laranja | Carga lenta; dash atravessa; Espelho e Estase |
| 8 | **Selo** (Utilidade) | **Lançar** (K): selo voa até 10 tiles e dura 3 s; a 2ª pressão teleporta o Demônio até ele | **Troca**: se o selo toca um rival, os dois trocam de lugar (Empurrão; pode largar o rival no perigo) | Recarga 4 s | Rastro ciano; anel ciano + laranja na troca | Selo lento; ficar longe do perigo |
| 9 | **Espelho** (Defesa) | **Reflexo** (L): janela de 0,30 s. Projéteis são refletidos (passam a ser do Demônio) e um golpe corpo a corpo é anulado | **Olho**: quem tem o projétil refletido fica **marcado por 2 s**, visível através de paredes e da invisibilidade | Recarga 8 s, gasta ao errar | Brilho espelhado | Erro punível; golpe atrasado |

### 4 · Tanque

| # | Item | Ativa | Passiva | Custo / recarga | Aviso | Counterplay |
|---|---|---|---|---|---|---|
| 10 | **Martelo Pesado** (Ataque) | **Golpe lento** (J): aviso de 0,5 s; área de 2 tiles à frente; **Dano** + empurrão forte. **No ar, vira Queda pesada**: desce rápido e acerta a área no pouso | **Tremor**: o golpe no chão dá stun de 0,5 s em quem está no chão a até 3 tiles; quem está no ar escapa | Recarga 1,5 s | Martelo erguido por 0,5 s | Aviso longo; pular evita o Tremor; dash atravessa |
| 11 | **Brado** (Utilidade) | **Brado** (K): empurrão em área de 2 tiles. Em times, também restaura o escudo dos aliados quebrados no raio (1 vez por aliado por rodada) | **Firmeza**: a meditação do Tanque só é interrompida por Dano | Recarga 12 s | Onda sonora visível | Recarga longa; não atravessa paredes |
| 12 | **Couraça** (Defesa) | **Bloqueio** (L): janela de 0,30 s **em 360°**. Anula Dano; atacante corpo a corpo leva stun de 0,5 s | **Peso**: −40% de empurrão recebido | Recarga 10 s, gasta ao errar | Placas acendem | Não anula Controle; erro punível |

### 5 · Suporte

Redesenhado para funcionar primeiro no FFA. No modo times, ganha alvos aliados.

| # | Item | Ativa | Passiva | Custo / recarga | Aviso | Counterplay |
|---|---|---|---|---|---|---|
| 13 | **Cajado de Luz** (Ataque) | **Raio** (J): projétil de velocidade média, alcance 12 tiles. Em inimigo = **Dano**; em aliado = restaura o escudo | **Empatia**: quando um escudo seu ou de aliado se restaura, sai um empurrão de 1 tile ao redor do dono | Recarga 2,0 s | Cajado brilha 0,2 s antes | Recarga longa; dash atravessa; Espelho reflete |
| 14 | **Vínculo** (Utilidade) | **Elo** (K): teleporta para perto do jogador mais próximo da mira (aliado ou inimigo), alcance 12 tiles | **Sintonia**: ao chegar, +1 stamina para o Suporte (e para o aliado, em times) | Recarga 6 s | Círculo no destino por 0,3 s | Quem está no destino prepara o golpe |
| 15 | **Santuário** (Defesa) | **Santuário** (L): janela de 0,30 s. O golpe recebido é anulado e abre uma zona de 3 tiles por 3 s | **Refúgio**: dentro da zona, a meditação leva 1,5 s (Suporte e aliados; inimigos não) | Recarga 10 s, gasta ao errar | Zona visível | Inimigos podem entrar na zona e atacar quem medita |

### 6 · Armadilheiro

| # | Item | Ativa | Passiva | Custo / recarga | Aviso | Counterplay |
|---|---|---|---|---|---|---|
| 16 | **Detonador** (Ataque) | **Detonar** (J): aviso de 0,4 s (as suas armadilhas e o clone piscam) e tudo explode: **Dano** num raio de 1,5 tile. Consome as armadilhas | **Economia**: −30% de recarga na Rede e na Isca | Recarga 10 s | Armadilhas piscam por 0,4 s | Aviso de 0,4 s; sair de perto |
| 17 | **Rede** (Utilidade) | **Rede** (K): coloca uma rede no chão (máx. 2 ativas). Quem pisa fica imobilizado 1,0 s (Controle) | **Camuflagem**: depois de 3 s, a rede fica semi-invisível e brilha a cada 1 s | Recarga 3 s | Brilho a cada 1 s | Destrutível por projéteis e golpes; dash passa por cima |
| 18 | **Isca** (Defesa) | **Clone** (L): deixa o clone no lugar e o Armadilheiro desliza 2 tiles. Nos primeiros 0,3 s, um golpe recebido acerta o clone, que explode (stun de 0,7 s no atacante). Fora de combate, o clone dura 8 s e explode ao toque de inimigo | **Eco**: quem destrói o clone fica revelado por 1 s (contorno através de paredes) | Recarga 8 s, gasta ao errar | Brilho sutil no clone | Atacar de longe destrói o clone sem levar stun |

### 7 · Mobilidade

| # | Item | Ativa | Passiva | Custo / recarga | Aviso | Counterplay |
|---|---|---|---|---|---|---|
| 19 | **Asas Planadoras** (Ataque) | **Mergulho** (J, só no ar): investida diagonal para baixo, **Dano** + empurrão. Errar deixa 0,4 s exposto no pouso | **Planeio**: segurar pulo no ar plana por até 1,5 s por salto | Recarga 1,5 s | Asas se fecham antes do mergulho | Guard bloqueia de frente; o pouso errado é punível |
| 20 | **Salto Duplo** (Utilidade) | **Pulo extra** (pulo, no ar): 1 pulo aéreo, sem custo | **Impulso**: wall jump com +30% de altura | — | Anel de ar | Depois do pulo extra só resta o dash |
| 21 | **Gancho** (Defesa) | **Puxão** (L): gancho em parede ou teto (até 8 tiles) puxa o jogador. **Os primeiros 0,25 s são a janela de defesa**: golpe recebido é anulado. Errar a mira gasta a carga e deixa 0,4 s exposto | **Balanço**: ao soltar o gancho, slide grátis com momento extra | Recarga 6 s | Linha de mira | Mira telegrafada; o erro é punível |

### 8 · Controle

| # | Item | Ativa | Passiva | Custo / recarga | Aviso | Counterplay |
|---|---|---|---|---|---|---|
| 22 | **Cetro de Gelo** (Ataque) | **Projétil congelante** (J): lento; congela 0,7 s (Controle). A janela de defesa do alvo anula | **Estilhaço**: um alvo congelado que leva empurrão **perde o escudo** (Dano). Combina com Onda de Choque, Punch ou qualquer empurrão | Recarga 2,0 s | Projétil lento e visível | Dash atravessa; imunidade a Controle depois do gelo |
| 23 | **Onda de Choque** (Utilidade) | **Cone** (K): empurrão forte num cone de 3 tiles | **Impacto**: quem é empurrado contra uma parede leva stun de 0,5 s | Recarga 4 s; aviso de 0,2 s | Cone desenhado no aviso | Wall jump foge do canto |
| 24 | **Aura Lenta** (Defesa) | **Estase** (L): janela de 0,30 s. Projéteis num raio de 2 tiles param e caem; um golpe corpo a corpo recebido é anulado | **Lentidão**: inimigos a até 2 tiles ficam 20% mais lentos (anel visível) | Recarga 8 s, gasta ao errar | Anel da aura | Sair do anel |

## 9. Os 8 modos

| # | Modo | Regra | Quando entra |
|---|---|---|---|
| 1 | **Default** | Combate com arquétipo pré-definido | **Beta** |
| 2 | **Custom** | Monte seu personagem com 3 dos 24 itens. **Eixo**: 1 item de cada eixo (Ataque, Utilidade, Defesa), o que garante Dano e janela de defesa. **Livre**: sem restrição, até 3 do mesmo arquétipo; **o mesmo item não se repete** | Depois do beta |
| 3 | Corrida | Cronometrado até a linha de chegada | Depois |
| 4 | Futebol | Leve a bola ao gol adversário | Depois |
| 5 | Sobrevivência | Último de pé numa arena que encolhe | Depois |
| 6 | Coleta | Segure cristais por mais tempo | Depois |
| 7 | Rei da Colina | Domine a zona central acumulando pontos | Depois |
| 8 | Caos Total | Free-for-all com power-ups no mapa | Depois |

**Formato:** free-for-all. Times (2v2) são opção. **Jogadores:** 2–4 no beta,
depois 6 e 8; rede e mapas são dimensionados para 8 desde já. **Rodadas:**
melhor-de-3 por padrão (`MatchSettings`).

## 10. Decisões fechadas

| # | Tema | Decisão |
|---|---|---|
| N-01 | Status | O Núcleo Universal substitui o modelo de `composicao.md` (ver §11) |
| N-02 | Itens básicos | Punch, Guard e Dash são sempre disponíveis, com botões próprios, e ficam fora dos 24 |
| N-03 | Punch | Carregável, inclusive no ar e andando; leve empurra pouco, forte empurra mais e atordoa; nunca é Dano |
| N-04 | Guard | Bloqueia Dano de frente; o empurrão continua, reduzido |
| N-05 | Morte | Sem escudo, qualquer Dano mata. O pisão só atordoa (0,7 s). Revisável em teste |
| N-06 | Shuriken | É Dano: quebra o escudo; sem escudo, mata. Não atordoa |
| N-07 | Mapas | Horizontais e verticais (§4); o perigo é Dano |
| N-08 | Ninja | Botas com 3 cargas de stamina e slide melhorado |
| N-09 | Demônio | É o arquétipo Zoner. Arco Longo, Mina de Pressão e Olho de Falcão (v1.1) ficam na reserva para o Custom |
| N-10 | Jogos avulsos | Hexpunch, Cinco Elementos, Hellball 3D e Topdown e Last Standing saem do menu, continuam no repositório e viram fonte de conteúdo |
| N-11 | Jogadores | Escalonado: 2–4, depois 6, depois 8 |
| N-12 | Rodadas | Melhor-de-3 por padrão, configurável |
| N-13 | Morte súbita | Configurável; padrão 30 s de rodada |
| N-14 | Custom Livre | Até 3 itens do mesmo arquétipo; o mesmo item não se repete |
| N-15 | Beta | 8 arquétipos selecionáveis no modo Default |
| N-16 | Controles | Controle: dash no L2, punch no R2 (carregável), guard no RB; LB livre. Teclado: Shift dash, U punch, I guard |
| N-17 | Banco de guard | Guard sem custo, mas o banco esvazia cada vez mais rápido e o bloqueio perde eficácia com o tempo; banco vazio = 1 s sem Guard |
| N-18 | Morte súbita | Aos 30 s (padrão) a meditação desliga e a borda de perigo começa a crescer |
| N-19 | Implementação | Controlador novo em `scripts/core/`; o Ninjas avulso continua com as regras dele. Arte e som procedurais. Teste humano a partir do beta |

### Em aberto (decidir em teste ou na fase indicada)

- Desempate se a rodada empatar (todos morrem juntos): hoje a rodada é refeita sem pontuar.
- Botão K livre no Rushdown (Investida fica no Shift) e no Mobilidade (Salto Duplo fica no pulo).
- **Custom:** as Armas do Ninja usam J e K e colidem com itens de Utilidade que têm botão (Selo, Brado, Vínculo, Rede, Onda). Resolver na fase do Custom.
- Bônus de slot vazio (C-09) no Custom.
- Todos os números das tabelas do §8.
- O Impacto da Onda de Choque é aproximado no host: há stun se existe parede
  até 2 tiles atrás do alvo na direção do empurrão (o movimento é do cliente).
- O Tremor do Martelo considera "no chão" quem não está na pose de ar e não tem
  velocidade vertical; validar no beta com latência.

## 11. Relação com `docs/composicao.md`

| Decisão | Situação |
|---|---|
| C-01 (2 minijogos), C-03 (personagem por minijogo), C-04 (3 itens por minijogo), C-20 (conteúdo por minijogo), C-21 (ordem) | **Superadas:** a unidade agora é o arquétipo e o modo |
| C-06 (dano em % estilo Smash), C-07 (FRAIL), C-25 (lava e FRAIL) | **Superadas** pelo escudo-bolha (§2, §3, §4) |
| C-11 (loadout com repetição) | **Superada** pelo Custom (N-14) |
| C-22 (leveza do PICO-8 como sistema de dano), C-23 (escudo refletor parado) | **Superadas:** a Bola de fogo e o Selo ficam; a leveza sai; o Espelho é uma janela |
| C-05 (kit básico), C-08 (mesmas regras em todo mapa), C-10 (modo personagem = Default), C-24 (botões) | **Ajustadas** por N-02 a N-04, §4 e §5 |
| C-02, C-12 a C-19 | **Continuam valendo** |
| C-09 (slot vazio) | Em aberto para o Custom |

## 12. Plano de implementação

O objetivo do beta é **8 arquétipos selecionáveis no modo Default, com 2–4
jogadores**. A fundação já existe: a Sessão (fase C0), o movimento do Ninjas e a
Bola de fogo e o Selo do PICO-8.

| Fase | Entrega | Reaproveita | Pronto quando |
|---|---|---|---|
| **N1 — Núcleo** | Controlador de plataforma comum (escala do Ninjas) com escudo-bolha, invulnerabilidade de 0,3 s, meditação, morte súbita, stamina em cargas, dash 8 direções com i-frames, slide, wall jump, pisão, imunidade a Controle, Punch carregável e Guard. **Um único caminho no host** que resolve Dano, Empurrão e Controle (o RPC único de deslocamento da C-15) | `ninja_player.gd` (movimento, parede, pisão, wrap), `ninja_manager.gd` (combate no host) | Teste de mecânicas headless cobrindo cada linha do §2 e do §3 |
| **N2 — Mapas** | Bordas por tipo (horizontal ou vertical), perigo = Dano com rebote; 1 mapa horizontal e 1 vertical | `ninja_level.gd` (mapa em texto e `wrap_pos`) | Os dois mapas jogáveis com bots; teste de portal e de perigo |
| **N3 — Itens e os 2 primeiros arquétipos** | Itens como componentes ligados aos eixos J/K/L; **Ninja** e **Demônio** sobre o núcleo; seleção de arquétipo no lobby; modo Default melhor-de-3; os jogos avulsos saem do menu (nada é deletado) | Kit do Ninjas; Bola de fogo e Selo do PICO-8; `character_catalog.gd`; `session_lobby` | Partida em rede com os 2 arquétipos; `session_net` passando |
| **N4 — Os 6 arquétipos novos** | Em ordem de risco: **Tanque, Rushdown, Controle** (golpes, projéteis e áreas) → **Mobilidade** (planeio e gancho: física nova) → **Armadilheiro** (objetos persistentes no mapa) → **Suporte** (alvo aliado e teleporte para jogador). Arte mínima por arquétipo: silhueta e ícone em 8 px; a cor do jogador continua sendo a da paleta | O que N1–N3 criarem | Teste de mecânicas por arquétipo; bots com IA genérica para completar 4 jogadores |
| **Beta** | 8 arquétipos, modo Default, 2–4 jogadores, 2 mapas | — | Rodadas de teste com telemetria (`TelemetryStats`) |
| **N5 — Ajuste** | Números do §8 calibrados com a telemetria e as rodadas de teste | — | Tabela do §8 atualizada |
| **N6 — Custom e escala** | Custom Eixo e Livre (validado no host); times 2v2; 6 e depois 8 jogadores | `sanitize()` | — |
| **N7 — Modos** | Corrida, Futebol, Sobrevivência, Coleta, Rei da Colina, Caos Total | Framework 2D de powerup e evento (pré-requisito em `relatorio_roadmap_minigames.md` §8.3) | — |

As fases C1–C6 de `relatorio_roadmap_minigames.md` §8.4 são substituídas por
esta tabela. A fase C0 (Sessão) continua como base.

**Estado em 12/12/2026:** N1 a N4 implementadas (PRs empilhados #3 → #4 → #5 →
N4b). Os 8 arquétipos e os 24 itens estão jogáveis no modo Default, com bots,
nos dois mapas. Próximo passo: o **beta** (teste humano com 2–4 jogadores) e a
N5 (ajuste dos números com a telemetria).

Partes dos itens que dependem do modo times (N6) e ainda não existem no FFA:
o Brado restaurando o escudo de aliados, o Raio do Cajado restaurando aliados e
a Sintonia do Vínculo dando stamina ao aliado. No FFA, todos são inimigos.

### 12.1 Arquitetura (fase N1)

| Arquivo | Papel |
|---|---|
| `scripts/core/core_rules.gd` | Todos os números do §2 e §3; formato do golpe (`hit`) |
| `scripts/core/core_input.gd` | Ações `core_*` registradas em tempo de execução (§5) |
| `scripts/core/core_player.gd` | Controlador comum: movimento, stamina, dash, slide, Punch, Guard, meditação, pisão, bots, visual |
| `scripts/core/core_manager.gd` | Host: `resolve_hit` (caminho único de Dano/Empurrão/Controle), escudo, meditação, perigo, morte súbita, rodadas, Sessão |
| `scripts/core/core_item.gd` | Base dos 24 itens (lados cliente, host e efeitos) |
| `scripts/core/core_level.gd` | Mapas em texto, tipo horizontal/vertical, portais e faixa de perigo |
| `scripts/core/core_art.gd` | Arte procedural dos 8 arquétipos (8x8, contorno automático) |
| `scenes/core/core_player.tscn`, `scenes/levels/core_arena_*.tscn` | Jogador e arenas (Pontes de Pedra = horizontal, Poço dos Portais = vertical) |
| `scripts/core/core_projectile.gd` | Projétil genérico (fase N3): todos os peers simulam; o host decide acerto, cravar, recolher, refletir e fim |
| `scripts/core/items/*.gd` | Um script por item, registrado em `CoreManager.ITEM_SCRIPTS`; só arquétipos com os 3 itens prontos aparecem no lobby e nos bots |
| `scripts/game/character_catalog.gd` | Os 8 arquétipos e os 24 itens (nome, eixo, botão, descrição); `sanitize` do Default e do Custom (Livre e Eixo) |

**Itens (fase N3):** o item é um nó filho do jogador e existe em todos os peers.
O cliente lê o botão do seu eixo e pede ao host (`request`); o host valida a
recarga (`host_ready`/`host_use`), aplica tudo por `resolve_hit` e transmite
efeitos (`fx` → `on_fx`). Janela de defesa: `open_window` no host;
`host_window_hit` decide se anula. Projéteis: `shoot` no host;
`host_projectile_hit` muda o que o toque faz (o Selo troca de lugar);
`host_collect` recolhe (shuriken). Genéricos do gerente: `teleport`, `mark`
(Olho/Eco), `free_spot`, `reflect_projectile`, `projectiles_near`.

**Autoridade:** movimento no cliente (dono do nó), combate no host. O cliente
só pede (`to_host`); o host resolve e transmite. O relógio do host é o tempo de
física (`CoreManager.now`), não o relógio de parede.

### 12.2 Testes

```bash
GODOT="C:/Program Files (x86)/Steam/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe"
"$GODOT" --headless --path . --script res://tools/test/core_mechanics.gd     # 42 checagens do núcleo (sem itens)
"$GODOT" --headless --path . --script res://tools/test/core_items.gd         # itens por arquétipo
"$GODOT" --headless --path . --script res://tools/test/core_net.gd -- host &
"$GODOT" --headless --path . --script res://tools/test/core_net.gd -- client  # host + cliente ENet (inclui shuriken e Selo)
# Sessão de ponta a ponta na arena do Núcleo (3 processos; ver o cabeçalho do teste):
"$GODOT" --headless --path . --script res://tools/test/session_net.gd -- host nucleo   # e "a nucleo", "b nucleo"
```
