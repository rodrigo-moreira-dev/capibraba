extends Node2D
class_name ElementRiver

## ATENCAO (headless): `--headless --script` nao registra classes globais, entao
## referencias a outro `class_name` vem de `preload` (ver validate_scripts.gd).
const ELEMENTS := preload("res://scripts/moba/elements.gd")
const HANZI := preload("res://scripts/arena/hanzi_glyph.gd")
const TILES := preload("res://scripts/arena/moba_tiles.gd")
const SPRITE_BANK := preload("res://scripts/arena/moba_sprite_bank.gd")

## ElementRiver - O RIO ELEMENTAL, a mecanica-assinatura do modo.
##
## Um rio de energia elemental atravessa a lane INTERMITENTEMENTE. Quando flui,
## ele faz duas coisas ao mesmo tempo:
##   1) RESTRINGE POSICAO - quem fica dentro leva dano por segundo e e EMPURRADO
##      para a margem mais proxima. Ele nao mata de imediato: ele NEGA a lane, o
##      que cria janelas taticas e obriga rotacao.
##   2) ENTREGA O POWER-UP do proprio elemento - o rio deixa um pickup na margem
##      por uma janela curta. Mergulhar para pegar e risco/recompensa.
##
## FLUXO DE ESTADOS (o servidor manda, todo mundo obedece):
##   IDLE --(intervalo)--> TELEGRAPH (aviso, 4 s) --> FLOWING (8 s) --> RECEDE
##   Do TELEGRAPH ao fim do FLOWING o aviso vale; a barra fica visualmente
##   "carregada" durante o aviso para ser justo (Invariant G4: nunca ha dano sem
##   aviso).
##
## SERVIDOR AUTORITATIVO (Invariant N1): o SERVIDOR decide quando o rio corre e
## COM QUAL ELEMENTO, e replica o estado (`_sync_state`). O elemento e derivado
## de uma semente (`match_seed` + indice do rio), entao e deterministico e
## auditavel - necessario para o netcode e para replays
## (ver docs/cinco_elementos.md secao 10).

signal state_changed(phase: int, element: String)

## Fases do rio.
enum Phase { IDLE, TELEGRAPH, FLOWING, RECEDE }

## GEOMETRIA
## O rio e uma FAIXA HORIZONTAL que cruza a lane. `band_y` e o centro da faixa e
## `band_half_height` a meia-altura (a lane e mais larga que alta, entao uma
## faixa horizontal atravessa de margem a margem).
@export var band_y: float = 0.0
@export var band_half_height: float = 34.0
## X das duas margens: o empurrao vai para a mais proxima.
@export var bank_left_x: float = -110.0
@export var bank_right_x: float = 110.0

## CICLO (segundos)
@export var idle_time: float = 30.0        ## espera entre rios
@export var telegraph_time: float = 4.0    ## aviso (min. 3 s, doc secao 6)
@export var flowing_time: float = 8.0      ## duracao do fluxo
@export var recede_time: float = 1.5       ## esvaziamento visual
@export var first_delay: float = 12.0      ## primeiro rio da partida (respiro)

## Semente da partida: garante o MESMO elemento em todos os peers/replays.
@export var match_seed: int = 0

## EFEITOS DO FLUXO
## Dano de posicao: fracao do HP MAXIMO por segundo (nega, nao executa).
const FLOW_DAMAGE_RATIO := 0.06
## Empurrao continuo para a margem (px/s). Some com o dano: o jogador entende
## que a posicao e o problema, nao um "hit".
const FLOW_PUSH := 260.0
## Tempo que o power-up fica disponivel na margem.
const POWERUP_WINDOW := 10.0
## Duracao do buff elemental concedido.
const POWERUP_DURATION := 12.0

var phase: int = Phase.IDLE
var current_element: String = "water"
## Indice do rio na partida (entra na derivacao deterministica do elemento).
var river_index: int = 0

var _timer: float = 0.0
var _powerup: Node2D = null

var _visual: Polygon2D
var _glow: Polygon2D
var _hanzi_sprite: Sprite2D

## Multiplicador de ritmo por modo (1v1 = 1.0; 2v2/FFA aceleram - so TAXAS
## mudam entre modos, nunca dano/HP/cooldown de magia: doc secao 8).
var rate_scale: float = 1.0

## ── ARTE (opt-in) ────────────────────────────────────────────────────────────
## `art_mode` desenha o leito e a correnteza com os tiles PICO-8 do Aseprite e
## anima a água em 2 frames. Sem ele, usa os tiles procedurais do `MobaTiles`.
@export var art_mode: bool = false
var _art_elapsed: float = 0.0
## Sprites da correnteza (repetidos na faixa) e do leito seco.
var _water_sprites: Array = []
var _bed_sprites: Array = []
var _water_frame: int = 1


func _ready() -> void:
	add_to_group("element_river")
	_build_visual()
	_timer = first_delay
	if is_server_authority():
		current_element = element_for_index(match_seed, 0)
	_sync_state.rpc(Phase.IDLE, current_element, _timer)


func is_server_authority() -> bool:
	return not multiplayer.has_multiplayer_peer() or multiplayer.is_server()


# â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•
# CICLO DE VIDA DO RIO (so o servidor avanca o estado)
# â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•

func _process(delta: float) -> void:
	if not is_server_authority():
		_update_visual(delta)
		return
	_timer -= delta * rate_scale
	match phase:
		Phase.IDLE:
			if _timer <= 0.0:
				_enter_telegraph()
		Phase.TELEGRAPH:
			if _timer <= 0.0:
				_enter_flowing()
		Phase.FLOWING:
			if _timer <= 0.0:
				_enter_recede()
		Phase.RECEDE:
			if _timer <= 0.0:
				_enter_idle()
	_update_visual(delta)
	if phase == Phase.FLOWING:
		_apply_flow_effects(delta)


func _enter_telegraph() -> void:
	phase = Phase.TELEGRAPH
	_timer = telegraph_time
	_sync_state.rpc(phase, current_element, _timer)
	_announce("æ²³ - O rio de %s esta subindo. Saia da faixa!" % ELEMENTS.display_name(current_element))
	SfxBus.play("teleport")   # whoosh ascendente = aviso (som existente no SfxBus)


func _enter_flowing() -> void:
	phase = Phase.FLOWING
	_timer = flowing_time
	_sync_state.rpc(phase, current_element, _timer)
	_announce("æ²³ - RIO DE %s: a lane esta fechada!" % ELEMENTS.display_name(current_element).to_upper())
	SfxBus.play("lava")       # rugido grave = o rio correndo
	_spawn_river_powerup()


func _enter_recede() -> void:
	phase = Phase.RECEDE
	_timer = recede_time
	_sync_state.rpc(phase, current_element, _timer)


func _enter_idle() -> void:
	phase = Phase.IDLE
	_timer = idle_time
	river_index += 1
	current_element = element_for_index(match_seed, river_index)
	_sync_state.rpc(Phase.IDLE, current_element, _timer)


# â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•
# ELEMENTO DETERMINISTICO (seed -> elemento)
# â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•

## Elemento do rio de indice `index`, derivado deterministicamente da semente.
## Todos os peers calculam o MESMO resultado - nada de "elemento divergente".
## Regra: o primeiro rio e æœ¨ (Madeira, a origem do ciclo sheng) e cada rio
## seguinte avanca 1 passo no ciclo (65% - o que o anterior GERA) ou 2 passos
## (35% - salto). Previsivel o bastante para planejar, imprevisivel para decorar.
static func element_for_index(seed_value: int, index: int) -> String:
	if index <= 0:
		return ELEMENTS.ORDER[0]
	var order := ELEMENTS.ORDER
	var idx := 0
	for i in range(1, index + 1):
		var rng := RandomNumberGenerator.new()
		rng.seed = hash("%d:%d" % [seed_value, i])
		var advance := 1 if rng.randf() < 0.65 else 2
		idx = (idx + advance) % order.size()
	return order[idx]


# â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•
# EFEITOS SOBRE OS JOGADORES (so servidor decide; efeito replicado)
# â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•

func in_band(pos: Vector2) -> bool:
	return absf(pos.y - band_y) <= band_half_height


## Empurra para a MARGEM MAIS PROXIMA (o rio "cospe" quem esta dentro).
func bank_target_x(pos: Vector2) -> float:
	var d_left := absf(pos.x - bank_left_x)
	var d_right := absf(pos.x - bank_right_x)
	return bank_left_x if d_left <= d_right else bank_right_x


func _apply_flow_effects(delta: float) -> void:
	for p: Node2D in get_tree().get_nodes_in_group("player"):
		if not p.is_multiplayer_authority():
			continue
		var inside := in_band(p.global_position)
		if p.has_method("set_in_river"):
			p.set_in_river(inside, current_element)
		if not inside:
			continue
		# 1) Empurrao continuo para a margem - a posicao e o problema.
		var target := bank_target_x(p.global_position)
		var dir := signf(target - p.global_position.x)
		if dir == 0.0:
			dir = 1.0
		p.velocity.x += dir * FLOW_PUSH * delta * 4.0
		# 2) Dano por segundo (fracao do HP maximo). Quem aplica e o dono do no,
		#    que reporta a morte ao gerente (servidor arbitra).
		if p.has_method("apply_river_damage"):
			p.apply_river_damage(FLOW_DAMAGE_RATIO * delta, current_element)
	_apply_golem_resonance()


## Ressonancia do rio nos golems (doc secao 6): golem do MESMO elemento fica mais
## forte; golem CONTROLADO pelo elemento do rio sofre. O golem de Agua dentro de
## um rio de FOGO e o unico caso em que o rio pode matar uma unidade (ke duro).
func _apply_golem_resonance() -> void:
	for g: Node2D in get_tree().get_nodes_in_group("golem"):
		if not in_band(g.global_position):
			continue
		var gel_v = g.get("element")
		var gel: String = str(gel_v) if gel_v != null else ""
		if gel.is_empty():
			continue
		if gel == current_element:
			if g.has_method("set_river_bonus"):
				g.set_river_bonus(0.40, 0.25)
		elif ELEMENTS.controls(current_element) == gel:
			if g.has_method("set_river_bonus"):
				g.set_river_bonus(-0.35, -0.20)
			# Caso duro: golem de Agua em rio de Fogo perde HP maximo por segundo.
			if gel == "water" and current_element == "fire" and g.has_method("apply_river_damage"):
				g.apply_river_damage(0.40, current_element)
		else:
			if g.has_method("set_river_bonus"):
				g.set_river_bonus(0.0, 0.0)


# â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•
# POWER-UP DO RIO (a recompensa por mergulhar)
# â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•

func _spawn_river_powerup() -> void:
	if _powerup != null and is_instance_valid(_powerup):
		_powerup.queue_free()
		_powerup = null
	# Metade esquerda ou direita, na margem da faixa (fora do dano, mas perto).
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("powerup:%d:%d" % [match_seed, river_index])
	var side := 1.0 if rng.randf() < 0.5 else -1.0
	var x: float = bank_left_x if side < 0.0 else bank_right_x
	var y: float = band_y + side * (band_half_height + 14.0)
	var script := load("res://scripts/moba/river_powerup.gd")
	if script == null:
		return
	_powerup = Node2D.new()
	_powerup.set_script(script)
	_powerup.name = "RiverPowerup"
	_powerup.set("element", current_element)
	_powerup.set("lifetime", POWERUP_WINDOW)
	_powerup.set("buff_duration", POWERUP_DURATION)
	get_parent().add_child(_powerup)
	_powerup.global_position = Vector2(x, y)


## Consome o power-up para `player`. So o servidor valida e replica.
func consume_powerup(player: Node, element: String) -> void:
	if not is_server_authority():
		return
	if element != current_element:
		return
	_grant_powerup.rpc(player.get_multiplayer_authority(), element)
	if _powerup != null and is_instance_valid(_powerup):
		_powerup.queue_free()
		_powerup = null


@rpc("authority", "call_local", "reliable")
func _grant_powerup(player_id: int, element: String) -> void:
	for p: Node2D in get_tree().get_nodes_in_group("player"):
		if p.get_multiplayer_authority() == player_id and p.has_method("grant_elemental_powerup"):
			p.grant_elemental_powerup(element, POWERUP_DURATION)
	SfxBus.play("seal")


# â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•
# REDE
# â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•

@rpc("authority", "call_local", "reliable")
func _sync_state(new_phase: int, element: String, remaining: float) -> void:
	phase = new_phase
	current_element = element
	_timer = remaining
	state_changed.emit(phase, element)
	_push_hud_status()


func _announce(message: String) -> void:
	var hud := get_tree().get_first_node_in_group("hud")
	if hud and hud.has_method("show_event_announcement"):
		hud.show_event_announcement(message, 3.0)


## Status persistente na tela (texto + glifo, nunca so cor - Invariant C3).
## O HUD e um CanvasLayer (Node), nao um Node2D: publicamos o estado em
## propriedades e o HUD le/renderiza no proprio `_process`.
func _push_hud_status() -> void:
	var hud := get_tree().get_first_node_in_group("hud")
	if hud == null:
		return
	if phase == Phase.TELEGRAPH or phase == Phase.FLOWING:
		hud.set("pending_river_phase", phase)
		hud.set("pending_river_element", current_element)
	else:
		hud.set("pending_river_phase", Phase.IDLE)
		hud.set("pending_river_element", "")


# â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•
# VISUAL (pixel art procedural - o rio e uma faixa de tiles elementais)
# â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•

func _build_visual() -> void:
	var width := bank_right_x - bank_left_x
	var band_size := Vector2(width, band_half_height * 2.0)
	var band_center := Vector2((bank_left_x + bank_right_x) * 0.5, band_y)

	# Leito seco: sempre visivel (mostra POR ONDE o rio vai passar).
	if art_mode:
		var bed_tex := SPRITE_BANK.tile("riverbed")
		if bed_tex != null:
			_bed_sprites = SPRITE_BANK.fill_rect(self, band_center, band_size, bed_tex)
	else:
		var bed := Polygon2D.new()
		bed.polygon = PackedVector2Array([
			Vector2(bank_left_x, band_y - band_half_height),
			Vector2(bank_right_x, band_y - band_half_height),
			Vector2(bank_right_x, band_y + band_half_height),
			Vector2(bank_left_x, band_y + band_half_height),
		])
		bed.color = Color(0.76, 0.72, 0.62, 0.55)
		add_child(bed)

	# Tiles de agua elemental (a "corrente" propriamente dita).
	# Com arte: tiles PICO-8 do Aseprite, em 2 frames (a agua CORRE de verdade).
	# Sem arte: tiles procedurais do MobaTiles.
	var tex: Texture2D = null
	if art_mode:
		tex = SPRITE_BANK.river(current_element, 1)
		if tex != null:
			_water_sprites = SPRITE_BANK.fill_rect(self, band_center, band_size, tex)
	else:
		tex = TILES.element_water_texture(current_element)
		if tex != null:
			TILES.fill_rect(self, band_center, band_size, tex)

	# Brilho por cima (energia).
	_visual = Polygon2D.new()
	_visual.polygon = PackedVector2Array([
		Vector2(bank_left_x, band_y - band_half_height),
		Vector2(bank_right_x, band_y - band_half_height),
		Vector2(bank_right_x, band_y + band_half_height),
		Vector2(bank_left_x, band_y + band_half_height),
	])
	_visual.color = Color(ELEMENTS.color(current_element), 0.0)
	add_child(_visual)

	_glow = Polygon2D.new()
	_glow.polygon = PackedVector2Array([
		Vector2(bank_left_x, band_y - band_half_height - 6.0),
		Vector2(bank_right_x, band_y - band_half_height - 6.0),
		Vector2(bank_right_x, band_y + band_half_height + 6.0),
		Vector2(bank_left_x, band_y + band_half_height + 6.0),
	])
	_glow.color = Color(ELEMENTS.color(current_element), 0.0)
	add_child(_glow)

	# Hanzi do elemento, grande, no centro do rio (identidade sem depender de cor).
	_hanzi_sprite = Sprite2D.new()
	var htex: ImageTexture = HANZI.try_glyph_texture(ELEMENTS.hanzi(current_element), HANZI.SIZE_BIG)
	if htex != null:
		_hanzi_sprite.texture = htex
	_hanzi_sprite.self_modulate = ELEMENTS.color_deep(current_element)
	_hanzi_sprite.scale = Vector2(2.0, 2.0)
	_hanzi_sprite.position = Vector2(0.0, band_y)
	_hanzi_sprite.modulate.a = 0.0
	add_child(_hanzi_sprite)


## Anima a correnteza trocando a textura dos tiles (2 frames do Aseprite).
## O frame é escolhido pelo TEMPO, então todos os peers veem a mesma água.
func _animate_water() -> void:
	if _water_sprites.is_empty():
		return
	var frame := SPRITE_BANK.river_frame(_art_elapsed)
	if frame == _water_frame:
		return
	var tex := SPRITE_BANK.river(current_element, frame)
	if tex == null:
		return
	_water_frame = frame
	for s in _water_sprites:
		if is_instance_valid(s):
			s.texture = tex


func _update_visual(delta: float) -> void:
	if not is_instance_valid(_visual):
		return
	_art_elapsed += delta
	_animate_water()
	var el_color := ELEMENTS.color(current_element)
	var deep := ELEMENTS.color_deep(current_element)
	# Intensidade por fase: IDLE quase 0, TELEGRAPH pulsando, FLOWING forte.
	var target := 0.0
	var pulse := 1.0
	match phase:
		Phase.IDLE:
			target = 0.12
		Phase.TELEGRAPH:
			target = 0.35
			pulse = 0.5 + 0.5 * sin(Time.get_ticks_msec() / 90.0)
		Phase.FLOWING:
			target = 0.85
			pulse = 0.85 + 0.15 * sin(Time.get_ticks_msec() / 70.0)
		Phase.RECEDE:
			target = 0.25
	# Nunca 100% opaco em flash (Invariant C5): teto de 0.85.
	_visual.color = Color(el_color, minf(target * pulse, 0.85))
	_glow.color = Color(el_color, minf(target * 0.35, 0.5))
	if is_instance_valid(_hanzi_sprite):
		_hanzi_sprite.self_modulate = deep
		var a := 0.0
		if phase == Phase.TELEGRAPH:
			a = 0.35 + 0.35 * pulse
		elif phase == Phase.FLOWING:
			a = 0.55
		_hanzi_sprite.modulate.a = a
	# Solavanco vertical sutil no fluxo (a corrente "corre").
	if phase == Phase.FLOWING:
		position.x = sin(Time.get_ticks_msec() / 220.0) * 2.0
	else:
		position.x = 0.0
