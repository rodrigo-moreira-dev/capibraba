# Questionário — Minigame Ninjas (homenagem ao TowerFall)

**Base:** pedido original + varredura do repositório (modo PICO-8, Espadas, `ArenaRulesBase`, plano de arquitetura).
**Como responder:** marque um `[x]`. O ✅ é a recomendação (default). Se concordar com todos os ✅, basta dizer "tudo default". Onde for livre, escreva uma linha.
**Prévia da arte:** `assets/art/preview/ninja_folha.png` e `assets/art/preview/ninja_arena.png` (gerar de novo: `godot --headless --path . --script res://tools/art/gen_ninja_sheet.gd`).

**O que já está decidido (não precisa responder):**

- Base técnica = modo **PICO-8** (`pico8_platform_manager.gd` / `pico8_platform_player.gd`): plataforma 2D, bots, roda direto do editor (F6), warp nas bordas, índice de jogador estável.
- Resolução da morte = modelo do **Espadas** (`sword_manager_2d.gd`): o host decide no fim da janela ativa do golpe, o que dá espaço para o Kawarimi e o parry. Segue o ADR-08 (favor-the-attacker com validação no host).
- Parede/teto sem sprite novo: o sprite de corrida é girado/espelhado.
- Nada de lava por padrão (ver Q18).

---

## Bloco A — Enquadramento

### Q1. Multijogador

**Contexto:** o TowerFall é sofá (vários controles numa tela). Todos os modos daqui são online (ENet) + bots, e toda a leitura de input usa ações globais (`Input.is_action_pressed("jump")`) — não existe input por dispositivo. O ADR-16 prevê splitscreen por slot, mas ainda não foi feito.

- [x] a) Online + bots, igual ao PICO-8 — ✅ (reusa tudo)
- [ ] b) Local (vários controles, uma tela) — exige criar input por dispositivo
- [ ] c) Os dois (online agora, local depois)
      **Sua resposta:**

### Q2. Estrutura da partida

**Contexto:** kunai e shuriken matam em 1 golpe. `MatchSettings` já tem `rounds_to_win` e `lives_per_player`.

- [x] a) Rounds estilo TowerFall: 1 vida por round, recomeça todo mundo, primeiro a N vitórias (default N=5) — ✅
- [ ] b) Vidas (3) com respawn, último vivo vence
      **Sua resposta:**

### Q3. Escala da arena

**Contexto:** o mock usa 320×180 com tiles de 8px, ampliado 4× (1280×720) — proporção do TowerFall. As arenas PICO-8 atuais são 1024×512 com tiles de 16px e sprite ampliado 2,4×.

- [x] a) 320×180 nativo, tiles 8px, zoom inteiro 4× (pixel perfeito) — ✅
- [ ] b) Padrão das arenas PICO-8 (1024×512, 16px)
      **Sua resposta:**

### Q4. Arte

- [x] a) Aprovada como está — ✅
- [ ] b) Ajustes (descreva): **\_\_**
      **Sua resposta:**

### Q5. Nome no menu

- [x] a) "Ninjas" — ✅
- [ ] b) "Kawarimi"
- [ ] c) Outro: **\_\_**
      **Sua resposta:**

---

## Bloco B — Movimento

### Q6. Como gruda em parede e teto

- [x] a) Parede: encostar segurando a direção dela. Teto: bater a cabeça segurando pulo/cima. Pulo solta (wall jump); baixo solta do teto — ✅
- [ ] b) Gruda automaticamente em qualquer superfície que tocar
- [ ] c) Botão dedicado "grudar"
      **Sua resposta:**

### Q7. Limite de escalada

- [ ] a) Ilimitado — ✅ (o ninja é o mestre das superfícies; o equilíbrio vem da letalidade)
- [x] b) Stamina (ex.: 2 s grudado, recarrega no chão), como o Celeste
      **Sua resposta:**

### Q8. Quinas

- [x] a) Contínuo: anda da parede para o teto (e vice-versa) dobrando a quina — ✅
- [ ] b) Na quina ele solta
      **Sua resposta:**

### Q9. Atravessar a borda da tela (wrap)

**Contexto:** o `warp_zone.gd` atual só faz o wrap horizontal. O TowerFall faz os dois.

- [x] a) Horizontal e vertical, como o TowerFall — ✅ (shuriken também atravessa)
- [ ] b) Só horizontal (reusa o WarpZone)
- [ ] c) Sem wrap
      **Sua resposta:**

---

## Bloco C — Invisibilidade (segurar baixo 2 s → invisível 3 s)

### Q10. Onde pode carregar

**Contexto:** na parede e no teto, "baixo" já é movimento (descer / soltar).

- [x] a) Só parado no chão (vira a pose agachada) — ✅
- [ ] b) Em qualquer superfície, parado
      **Sua resposta:**

### Q11. O que os rivais veem

- [ ] a) Nada. Só o dono se vê (a 30%) — ✅
- [ ] b) Leve tremulação quando ele se move
- [x] c) Poeira nos passos
      **Sua resposta:**

### Q12. O que encerra antes dos 3 s

- [x] a) Atacar, lançar shuriken ou usar Kawarimi revela na hora — ✅
- [ ] b) Nada; dura sempre 3 s
      **Sua resposta:**

---

## Bloco D — Combate

### Q13. Como o Kawarimi é "aplicado"

- [x] a) Reativo: botão arma uma janela curta (~0,30 s). Se um golpe chegar nela, troca de lugar. A carga é gasta mesmo se errar — ✅ (leitura e timing, como a esquiva do TowerFall)
- [ ] b) Automático: gasta uma carga sozinho ao receber o golpe mortal
- [ ] c) Postura: fica armado até ser atingido ou por X s
      **Sua resposta:**

### Q14. O Kawarimi protege contra

- [x] a) Kunai e shuriken (na shuriken, reaparece atrás de quem lançou de uma nuvem de poeira) — ✅
- [ ] b) Só kunai
- [ ] c) Kunai, shuriken e pisão
      **Sua resposta:**

### Q15. Recarga de Kawarimi e shuriken

- [x] a) 3 de cada por round, sem recarga. Shurikens podem ser recolhidas (ver Q16) — ✅
- [ ] b) Recarregam com o tempo
      **Sua resposta:**

### Q16. Shuriken

**Contexto:** "não teleguiada" = trajetória reta. O TowerFall mira em 8 direções e as flechas cravam e podem ser recolhidas.

- Letalidade: [ ] a) Mata — ✅ [X] b) Só atordoa
- Mira: [ ] a) 8 direções pelo direcional — ✅ [ ] b) Só horizontal
- Depois: [ ] a) Crava na parede e pode ser recolhida — ✅ [ ] b) Some
  **Sua resposta:**

### Q17. Dash (intangível)

- Direção: [X] a) 8 direções — ✅ [ ] b) Só horizontal
- Intangível: atravessa jogadores, kunai e shuriken; **não** atravessa paredes — ✅ (marque se discordar: [ ])
- Pegar no ar: [ ] a) Dash por cima de uma shuriken a pega (o _catch_ do TowerFall) — ✅ [X] b) Não
- Cooldown: [X] a) 0,65 s (padrão das ações básicas do AGENTS.md) — ✅ [ ] b) Outro: **\_\_**
  **Sua resposta:**

### Q18. Perigos da arena

- [x] a) Nenhum: morte só por arma — ✅ (TowerFall puro)
- [ ] b) Lava no fundo, como o resto da coleção
      **Sua resposta:**

### Q19. Duas kunais ao mesmo tempo, de frente

- [x] a) Parry: os dois são empurrados, ninguém morre (como no Espadas) — ✅
- [ ] b) Os dois morrem
      **Sua resposta:**

### Q20. Pisão (stun de 0,7 s)

- [x] a) Depois do stun, 1 s de imunidade a novo pisão (evita stun-lock); o pisador ganha um quique — ✅
- [ ] b) Sem imunidade
      **Sua resposta:**

---

## Bloco E — Controles e bots

### Q21. Teclado / controle

**Contexto:** hoje `shoot` = botão esquerdo do mouse, `teleport_gun` = botão direito, `dash` = Shift, `punch` = E.

- [x] a) Ações novas: `ninja_attack` (J / botão esq. / X), `ninja_throw` (K / botão dir. / Y), `ninja_kawarimi` (L / cntrl), dash = Shift / RB (reusa `dash`) — ✅
- [ ] b) Reusar as existentes: kunai = `punch` (E), shuriken = `shoot`, Kawarimi = `teleport_gun`
      **Sua resposta:**

### Q22. Bots

- [x] a) Sim, completam até 4 e permitem jogar sozinho (IA simples, como no PICO-8) — ✅
- [ ] b) Não
      **Sua resposta:**
