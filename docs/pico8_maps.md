# Modo PICO-8 — Como criar mapas na interface do Godot

O modo **PICO-8** (Prova de Conceito) é a versão fiel do protótipo `hellball_proto.html`:
3 habilidades (**Barrigada**, **Bola de Fogo**, **Selo**), leveza, lava e warp Pac-Man.

Cada mapa é uma **cena `.tscn`** montada por composição de nós no editor. Criar um
mapa novo = duplicar um existente e mover/adicionar/remover nós, sem escrever código.

## Receita (o que uma cena de mapa contém)

A raiz é um `Node2D` com estes filhos (nomes são convenção; o que importa são os
grupos e scripts):

| Nó | Tipo | Obrigatório? | O que faz |
|---|---|---|---|
| `Camera2D` | `Camera2D` + `arena_camera_2d.gd` | sim | câmera fixa + screen shake |
| `Background` | `Polygon2D` | não | cor de fundo |
| plataformas | `StaticBody2D` no grupo `tiled_ground` | sim | chão/plataformas (puláveis por baixo) |
| `LavaArea` | `Area2D` no grupo `lava_area` | sim | lava que tira 1 vida |
| `WarpLeft`/`WarpRight` | `Area2D` + `warp_zone.gd` | opcional | túneis Pac-Man nas bordas |
| `SpawnPoints` | `Node2D` com 4 `Marker2D` | sim | pontos de respawn (1 por jogador) |
| `Players` | `Node2D` (vazio) | sim | container dos jogadores |
| `MultiplayerSpawner` | `MultiplayerSpawner` (spawn_path = `../Players`) | sim | replica jogadores na rede |
| `Pico8Manager` | `Node` + `pico8_platform_manager.gd` (player_scene = jogador) | sim | vidas/abates/vitória/troca/bots |
| `TileRenderer` | `Node2D` + `arena_tile_renderer.gd` | opcional | desenha tiles PICO-8 sobre os colisores |
| `HUD` | instância de `hud.tscn` | sim | vidas/placar |
| `PauseMenu` | instância de `pause_menu.tscn` | opcional | pausa |

### Regras de camadas de colisão (importante)

- **Jogador**: camada `1`, máscara `2` (colide só com plataformas).
- **Plataformas** (`StaticBody2D`): camada `2`, `one_way_collision = true`.
  - `one_way` permite pular por baixo e descer com `S`.
- **Lava** e **Warp** (`Area2D`): camada `0`, máscara `1` (detectam jogador).

Se um colisor de plataforma não estiver em `one_way_collision = true`, o jogador
bate por baixo em vez de atravessar.

## Passo a passo para criar um mapa novo

1. No painel **FileSystem**, duplique `scenes/levels/pico8_arena.tscn`
   (Ctrl+D) e renomeie (ex.: `pico8_arena_3.tscn`).
2. Abra a cena no editor 2D.
3. **Mova / redimensione / duplique** os nós `StaticBody2D` de plataforma.
   - Ajuste a `RectangleShape2D` do filho `Collision` (o `Visual` é só aparência;
     o `TileRenderer` redesenha por cima).
   - Mantenha `collision_layer = 2` e `one_way_collision = true`.
4. **Ajuste a lava** (`LavaArea` → `Collision` → `RectangleShape2D`) para cobrir a
   parte de baixo da arena.
5. **Warp (opcional)**: duplique `WarpLeft`/`WarpRight`. Cada um tem:
   - `side`: `left` ou `right` (só rótulo, não muda a lógica);
   - `target_x`: X para onde o jogador é teletransportado (coloque "logo dentro"
     da borda oposta, ex.: warp esquerdo → `target_x = 1000`).
6. **Ajuste os 4 `Marker2D` de `SpawnPoints`** para pontos seguros (sobre plataformas).
7. Salve. Abra `scenes/ui/arena_select.tscn`-listagem? Não — edite
   `scripts/ui/arena_select.gd` e `scripts/ui/lobby.gd` para registrar a nova arena
   (ver abaixo).

### Registrando a arena no menu

Duas listas precisam conhecer a nova arena:

1. `scripts/ui/arena_select.gd` → dentro de `ARENAS["pico8"]`, adicione:
   ```gdscript
   { id = "pico8_arena_3", name = "Meu Mapa", desc = "...", color = Color(0.5, 0.3, 0.7) },
   ```
2. `scripts/ui/lobby.gd` → em `ARENA_SCENES` adicione o caminho da cena:
   ```gdscript
   "pico8_arena_3": "res://scenes/levels/pico8_arena_3.tscn",
   ```
   (opcional) e em `ARENA_NAMES` o nome de exibição.

## Ajustes de jogabilidade (opcional)

Tudo o que controla a sensação vive no `scripts/player/pico8_platform_player.gd`
(constantes no topo): `GRAVITY`, `JUMP_VELOCITY`, `SPEED`, `BELLY_*`, `FIRE_*`,
`SEAL_CD`, `LEVEZA_MULT`. Mexer nelas NÃO exige editar mapas.

## Como testar

- **Solo (rápido)**: no editor, selecione `scenes/levels/pico8_arena.tscn` e
  pressione **F6** (roda a cena atual). O gerente cria 1 humano + 3 bots.
- **Pelo menu**: Jogar → "PICO-8 (Prova de Conceito)" → escolher mapa → Host →
  Iniciar Jogo.

## Controles

| Ação | Tecla |
|---|---|
| Mover | `A` / `D` |
| Pular / pulo duplo | `W` ou `Espaço` |
| Descer de plataforma | `S` |
| Barrigada | `Shift` |
| Bola de fogo (segurar = carregar) | botão esquerdo |
| Selo (lança/teleporta) | botão direito ou `C` |
