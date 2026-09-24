extends CharacterBody2D
class_name Pico8PlatformPlayer

## Pico8PlatformPlayer - Jogador do modo PICO-8 (Hellball Plataforma).
## Porta fiel do protótipo HTML (hellball_proto.html): 3 habilidades e leveza.
##   - Barrigada (SHIFT): dash curto + arremessa rivais + reflete bola de fogo.
##   - Bola de fogo (botão esq.): segura p/ carregar (até 2s); "aumentada" (vermelha)
##     quando carga >= 85%; knockback que acumula leveza no alvo.
##   - Selo (botão dir. ou C): lança selo; re-ativa p/ teleportar; acertar rival = troca.
## Leveza: cada hit deixa o alvo mais leve (knockback multiplicado).
## Lava: 1 vida por contato (gerente remove vida e respawna/elimina).
## Warp Pac-Man: as bordas da arena (WarpZone) teletransportam.
##
## Escala: 1 unidade = 1 px (colisor e sprite coerentes).

const FIREBALL_SCENE := preload("res://scenes/player/pico8_fireball.tscn")
const SEAL_SCENE     := preload("res://scenes/player/pico8_seal.tscn")
const CAPY           := preload("res://scripts/player/pico8_capybara.gd")
const NAME_LABEL     := preload("res://scripts/ui/name_label_2d.gd")

const PALETTE: Array[Color] = [
	Color(0.72, 0.56, 0.28),
	Color(0.40, 0.24, 0.12),
	Color(0.75, 0.30, 0.15),
	Color(0.60, 0.60, 0.60),
	Color(0.90, 0.55, 0.08),
	Color(0.50, 0.25, 0.78),
]

# ── Movimento ──────────────────────────────────────────────────────────────
const GRAVITY           := 1000.0
const JUMP_VELOCITY     := -430.0
const DOUBLE_JUMP_VEL   := -380.0
const SPEED             := 190.0
const ACCEL             := 1400.0
const AIR_ACCEL         := 900.0

# ── Barrigada ───────────────────────────────────────────────────────────────
const BELLY_CD         := 2.0
const BELLY_DASH_SPEED := 430.0
const BELLY_DASH_TIME  := 0.16
const BELLY_THROW_X    := 520.0
const BELLY_THROW_Y    := -420.0
const BELLY_REFLECT    := 1.8

# ── Bola de fogo ────────────────────────────────────────────────────────────
const FIRE_CD          := 1.0
const FIRE_CHARGE_MAX  := 2.0
const FIRE_BIG_THRESHOLD := 0.85
const FIRE_FORCE_MIN   := 240.0
const FIRE_FORCE_MAX   := 560.0

# ── Selo ────────────────────────────────────────────────────────────────────
const SEAL_CD          := 4.0

# ── Leveza ──────────────────────────────────────────────────────────────────
const LEVEZA_MULT      := 0.22
const LEVEZA_CAP       := 8

# ── Lava / Warp ─────────────────────────────────────────────────────────────
const LAVA_REPORT_CD   := 0.6
const WARP_CD          := 0.3

# Identidade (definido pelo gerente ANTES de add_child)
var player_index := 1
var is_bot := false
var facing := 1.0

var leveza := 0
var last_attacker_id := -1

# Estado interno
var _jumps := 0
var _jump_buffer := 0.0
var _drop_timer := 0.0

var _belly_cd := 0.0
var _belly_timer := 0.0
var _belly_dir := 1.0

var _fire_cd := 0.0
var _is_charging := false
var _charge := 0.0

var _seal_cd := 0.0
var _seal_active: Node2D = null
var _seal_pressed := false

var _lava_report_cd := 0.0
var _warp_cd := 0.0

# Bot
var _bot_dir := 1.0
var _bot_think := 0.0

# Visual / game feel
var _visual: Node2D
var _body: Sprite2D
var _charge_indicator: Polygon2D
var _leveza_bar: Polygon2D
var _body_color := Color.WHITE
var _base_scale := Vector2.ONE
var _squash_scale := Vector2.ONE
var _hitstop_count := 0
var _name_label


## Identidade e autoridade vêm do NOME do nó ("bot_<i>" ou "<peer_id>"), em
## todos os peers: no cliente, o nó chega pelo MultiplayerSpawner sem a
## autoridade definida no host, e o estado de spawn chega tarde demais.
func _enter_tree() -> void:
	var n := String(name)
	is_bot = n.begins_with("bot_")
	player_index = n.trim_prefix("bot_").to_int()
	set_multiplayer_authority(1 if is_bot else player_index)
	# Portão de spawn: sincronizador SEMPRE do host. O Godot só aplica o filtro
	# de visibilidade do spawn a sincronizadores do host; com este portão, o nó
	# de um cliente também só é enviado a quem já carregou a cena (Session).
	var gate := get_node_or_null("SpawnGate")
	if gate:
		gate.set_multiplayer_authority(1)


func _ready() -> void:
	add_to_group("player")
	_build_visual()


# ═══════════════════════════════════════════════════════════════════════════════
# FÍSICA
# ═══════════════════════════════════════════════════════════════════════════════

func _physics_process(delta: float) -> void:
	# Cooldowns (rodam em todos os peers)
	_belly_cd = maxf(_belly_cd - delta, 0.0)
	_fire_cd  = maxf(_fire_cd  - delta, 0.0)
	_seal_cd  = maxf(_seal_cd  - delta, 0.0)
	_lava_report_cd = maxf(_lava_report_cd - delta, 0.0)
	_warp_cd = maxf(_warp_cd - delta, 0.0)
	_update_visual(delta)

	if not is_multiplayer_authority():
		return

	# Barrigada em curso: mantém o dash (não deixa o clamp cortar)
	if _belly_timer > 0.0:
		_belly_timer -= delta
		velocity.x = _belly_dir * BELLY_DASH_SPEED
		velocity.y = 0.0
		_belly_hit_check()
		move_and_slide()
		return

	# Gravidade
	if not is_on_floor():
		velocity.y += GRAVITY * delta

	# Movimento horizontal
	var dir := 0.0
	if is_bot:
		_bot_think -= delta
		if _bot_think <= 0.0:
			_bot_decide()
		dir = _bot_dir
	else:
		dir = Input.get_axis("move_left", "move_right")
		if dir != 0.0:
			facing = signf(dir)
		if not is_bot and Input.is_action_just_pressed("dash"):
			_do_belly()

	var accel := ACCEL if is_on_floor() else AIR_ACCEL
	velocity.x = move_toward(velocity.x, dir * SPEED, accel * delta)

	# Pulo / pulo duplo (buffer)
	_jump_buffer = maxf(_jump_buffer - delta, 0.0)
	if _jump_buffer > 0.0:
		if is_on_floor():
			velocity.y = JUMP_VELOCITY
			_jumps = 1
			_jump_buffer = 0.0
			_play_jump_feedback()
		elif _jumps < 2:
			velocity.y = DOUBLE_JUMP_VEL
			_jumps += 1
			_jump_buffer = 0.0
			_play_jump_feedback()
	if is_on_floor():
		_jumps = 0

	# Drop-through (S): desliga a camada das plataformas one-way por um instante
	_drop_timer = maxf(_drop_timer - delta, 0.0)
	if _drop_timer > 0.0:
		set_collision_mask_value(3, false)
	else:
		set_collision_mask_value(3, true)

	move_and_slide()

	# Bola de fogo (segura = carrega; solta = dispara)
	_update_fire(delta)

	# Selo (botão dir. ou C) — só humano (bots usam o próprio AI)
	if not is_bot and (Input.is_action_just_pressed("teleport_gun") or _seal_pressed):
		_do_seal()
	_seal_pressed = false


func _unhandled_input(event: InputEvent) -> void:
	if not is_multiplayer_authority() or is_bot:
		return
	if event.is_action_pressed("jump") or event.is_action_pressed("move_forward"):
		_jump_buffer = 0.12
	if event.is_action_pressed("move_back") and is_on_floor():
		_drop_timer = 0.18
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_C:
		_seal_pressed = true


# ═══════════════════════════════════════════════════════════════════════════════
# BARRIGADA
# ═══════════════════════════════════════════════════════════════════════════════

func _do_belly() -> void:
	if _belly_cd > 0.0:
		return
	_belly_cd = BELLY_CD
	_belly_timer = BELLY_DASH_TIME
	_belly_dir = facing
	velocity.y = -120.0  # leve pop no início do dash
	_play_belly_feedback()


## Durante o dash: arremessa rivais e reflete bolas de fogo no raio.
func _belly_hit_check() -> void:
	var hx := global_position.x + _belly_dir * 24.0
	var hy := global_position.y - 18.0
	# Arremessa jogadores
	for p in get_tree().get_nodes_in_group("player"):
		if p == self:
			continue
		var d := Vector2(p.global_position.x - hx, p.global_position.y - hy)
		if absf(d.x) < 34.0 and absf(d.y) < 40.0:
			var tid: int = p.get("player_index")
			_send_belly_throw(tid, _belly_dir)
	# Reflete bolas de fogo
	for fb in get_tree().get_nodes_in_group("fireball"):
		if not fb.get("_active"):
			continue
		var d := Vector2(fb.global_position.x - hx, fb.global_position.y - hy)
		if absf(d.x) < 30.0 and absf(d.y) < 30.0:
			fb.direction = Vector2(_belly_dir, 0)
			fb.force *= BELLY_REFLECT
			fb.owner_id = player_index
			_spawn_burst_2d(fb.global_position, Color(0.3, 0.8, 1.0, 0.9), 8, 0.25, 80.0)
			SfxBus.play("belly")


@rpc("any_peer", "call_local", "reliable")
func _broadcast_belly_throw(target_id: int, dir: float) -> void:
	var sid := multiplayer.get_remote_sender_id()
	if sid != 0 and sid != get_multiplayer_authority():
		return
	for p in get_tree().get_nodes_in_group("player"):
		if p.get("player_index") == target_id and p.is_multiplayer_authority():
			p.velocity = Vector2(dir * BELLY_THROW_X, BELLY_THROW_Y)
			p.apply_hit(1, player_index)
			if p.has_method("play_hurt_feedback"):
				p.play_hurt_feedback()
			return


# ═══════════════════════════════════════════════════════════════════════════════
# BOLA DE FOGO
# ═══════════════════════════════════════════════════════════════════════════════

func _start_charge() -> void:
	if _fire_cd > 0.0 or _is_charging:
		return
	_is_charging = true
	_charge = 0.0


func _update_fire(delta: float) -> void:
	if is_bot:
		return  # bots disparam via _bot_decide
	if _is_charging:
		_charge = minf(_charge + delta / FIRE_CHARGE_MAX, 1.0)
		if not Input.is_action_pressed("shoot") or _charge >= 1.0:
			_fire()
	elif Input.is_action_pressed("shoot"):
		_start_charge()


func _fire() -> void:
	_is_charging = false
	_fire_cd = FIRE_CD
	var big := _charge >= FIRE_BIG_THRESHOLD
	var force := (FIRE_FORCE_MAX if big else FIRE_FORCE_MIN) + _charge * 340.0
	var dmg := (2 if big else 1) + int(round(_charge * 2.0))

	var fb := FIREBALL_SCENE.instantiate()
	fb.direction = Vector2(facing, 0)
	fb.force = force
	fb.dmg = dmg
	fb.big = big
	fb.owner_id = player_index
	fb.owner_player = self
	fb.hit_player.connect(_on_fireball_hit)
	fb.exploded.connect(_on_fireball_exploded)
	get_tree().current_scene.add_child(fb)
	fb.global_position = global_position + Vector2(facing * 18.0, -18.0)

	_charge = 0.0
	SfxBus.play("bigfire" if big else "fire")
	_spawn_burst_2d(fb.global_position, Color(1.0, 0.3, 0.05, 0.9) if big else Color(1.0, 0.6, 0.1, 0.9), 6, 0.2, 70.0)


func _on_fireball_hit(target_id: int, pos: Vector2, dir: Vector2, force: float, dmg: int) -> void:
	_send_fire_hit(target_id, pos, dir, force, dmg)


@rpc("any_peer", "call_local", "reliable")
func _broadcast_fire_hit(target_id: int, pos: Vector2, dir: Vector2, force: float, dmg: int) -> void:
	var sid := multiplayer.get_remote_sender_id()
	if sid != 0 and sid != get_multiplayer_authority():
		return
	for p in get_tree().get_nodes_in_group("player"):
		if p.get("player_index") == target_id and p.is_multiplayer_authority():
			p.apply_knockback(dir * force, dmg, player_index)
			return


func _on_fireball_exploded(pos: Vector2, force: float) -> void:
	_send_explosion(pos, force)


@rpc("any_peer", "call_local", "reliable")
func _broadcast_explosion(pos: Vector2, force: float) -> void:
	var sid := multiplayer.get_remote_sender_id()
	if sid != 0 and sid != get_multiplayer_authority():
		return
	for p: CharacterBody2D in get_tree().get_nodes_in_group("player"):
		if not p.is_multiplayer_authority():
			continue
		var dist: float = p.global_position.distance_to(pos)
		if dist > 80.0:
			continue
		var dir: Vector2 = (p.global_position - pos).normalized()
		p.apply_knockback(dir * force, 1, player_index)
	_spawn_burst_2d(pos, Color(1.0, 0.35, 0.05, 0.9), 22, 0.4, 130.0)
	SfxBus.play("explosion")
	_hit_stop(0.05)


# ═══════════════════════════════════════════════════════════════════════════════
# SELO
# ═══════════════════════════════════════════════════════════════════════════════

func _do_seal() -> void:
	if _seal_cd > 0.0:
		return
	# 2ª ativação: teleporta para o selo (cooldown SÓ aqui)
	if is_instance_valid(_seal_active) and _seal_active.get("is_active"):
		var pos: Vector2 = _seal_active.teleport_owner()
		if pos != Vector2.ZERO:
			global_position = pos
			velocity = Vector2.ZERO
			_seal_cd = SEAL_CD
			SfxBus.play("swap")
			_spawn_burst_2d(pos, Color(0.3, 0.8, 1.0, 0.9), 18, 0.35, 90.0)
		return
	# Lança novo selo
	var seal := SEAL_SCENE.instantiate()
	seal.direction = Vector2(facing, 0)
	seal.owner_id = player_index
	seal.owner_player = self
	get_tree().current_scene.add_child(seal)
	seal.global_position = global_position + Vector2(facing * 18.0, -18.0)
	_seal_active = seal
	SfxBus.play("seal")


func on_seal_consumed(_seal: Node2D) -> void:
	_seal_active = null


## Chamado pelo selo após uma troca bem-sucedida: cooldown também entra aqui
## (mesma regra do protótipo HTML — o cooldown só entra após teleportar/colidir).
func on_seal_swap() -> void:
	_seal_cd = SEAL_CD


# ═══════════════════════════════════════════════════════════════════════════════
# DANO / LEVEZA / LAVA / WARP
# ═══════════════════════════════════════════════════════════════════════════════

## Aplica knockback já multiplicado pela leveza acumulada do alvo.
func apply_knockback(push: Vector2, dmg: int, attacker_id: int = -1) -> void:
	var mult := 1.0 + leveza * LEVEZA_MULT
	velocity += push * mult
	apply_hit(dmg, attacker_id)
	play_hurt_feedback()


func apply_hit(dmg: int, attacker_id: int = -1) -> void:
	leveza = mini(leveza + dmg, LEVEZA_CAP)
	if attacker_id >= 0:
		last_attacker_id = attacker_id


func play_hurt_feedback() -> void:
	_squash(1.16, 0.84, 0.18)
	_flash_white()
	_shake_2d(0.35, 0.18)
	_spawn_burst_2d(global_position, Color(1, 1, 1, 0.9), 10, 0.25, 90.0)
	SfxBus.play("hurt")


## Chamado pelo gerente quando entra na lava (Area2D). Reporta 1 vida.
func on_lava_contact() -> void:
	if _lava_report_cd > 0.0:
		return
	_lava_report_cd = LAVA_REPORT_CD
	velocity = Vector2(velocity.x * 0.15, -520.0)
	_spawn_burst_2d(global_position, Color(1.0, 0.5, 0.0, 0.9), 18, 0.4, 110.0)
	_shake_2d(0.4, 0.2)
	SfxBus.play("lava")
	var mgr := get_tree().get_first_node_in_group("pico8_platform_manager")
	if mgr == null:
		return
	if not multiplayer.has_multiplayer_peer() or multiplayer.is_server():
		mgr.on_player_lava_touch(player_index, last_attacker_id)
	else:
		mgr.client_report_lava.rpc_id(1, player_index, last_attacker_id)


func can_warp() -> bool:
	return _warp_cd <= 0.0


func on_warped() -> void:
	_warp_cd = WARP_CD
	SfxBus.play("warp")
	_spawn_burst_2d(global_position, Color(0.3, 0.8, 1.0, 0.9), 8, 0.25, 80.0)


# ── Broadcast local/rede (mesmo padrão dos gerentes) ──────────────────────────
# Sem peer (editor/F6), executa o método localmente em vez de `.rpc()`.

func _send_belly_throw(target_id: int, dir: float) -> void:
	if multiplayer.has_multiplayer_peer():
		_broadcast_belly_throw.rpc(target_id, dir)
	else:
		_broadcast_belly_throw(target_id, dir)


func _send_fire_hit(target_id: int, pos: Vector2, dir: Vector2, force: float, dmg: int) -> void:
	if multiplayer.has_multiplayer_peer():
		_broadcast_fire_hit.rpc(target_id, pos, dir, force, dmg)
	else:
		_broadcast_fire_hit(target_id, pos, dir, force, dmg)


func _send_explosion(pos: Vector2, force: float) -> void:
	if multiplayer.has_multiplayer_peer():
		_broadcast_explosion.rpc(pos, force)
	else:
		_broadcast_explosion(pos, force)


## Reset chamado pelo gerente ao respawnar (sem gastar a última vida).
func on_respawn(pos: Vector2) -> void:
	global_position = pos
	velocity = Vector2.ZERO
	leveza = 0
	last_attacker_id = -1
	_is_charging = false
	_charge = 0.0
	_seal_active = null
	_spawn_burst_2d(pos, Color(0.3, 0.8, 1.0, 0.9), 12, 0.35, 90.0)


# ═══════════════════════════════════════════════════════════════════════════════
# BOT (IA simples)
# ═══════════════════════════════════════════════════════════════════════════════

func _bot_decide() -> void:
	_bot_think = randf_range(0.4, 1.2)
	if randf() < 0.6:
		# persegue o humano mais próximo
		var best_dist := INF
		for p in get_tree().get_nodes_in_group("player"):
			if p == self:
				continue
			var d: float = absf(p.global_position.x - global_position.x)
			if d < best_dist:
				best_dist = d
				_bot_dir = signf(p.global_position.x - global_position.x)
	else:
		_bot_dir = 1.0 if randf() < 0.5 else -1.0
	facing = _bot_dir
	if randf() < 0.3:
		_jump_buffer = 0.12
	if randf() < 0.15:
		_do_belly()
	if randf() < 0.2:
		_bot_fire()
	if randf() < 0.1:
		_do_seal()


func _bot_fire() -> void:
	if _fire_cd > 0.0:
		return
	var fb := FIREBALL_SCENE.instantiate()
	fb.direction = Vector2(facing, 0)
	fb.force = FIRE_FORCE_MIN + randf() * 150.0
	fb.dmg = 1
	fb.big = randf() < 0.2
	fb.owner_id = player_index
	fb.owner_player = self
	fb.hit_player.connect(_on_fireball_hit)
	fb.exploded.connect(_on_fireball_exploded)
	get_tree().current_scene.add_child(fb)
	fb.global_position = global_position + Vector2(facing * 18.0, -18.0)
	_fire_cd = FIRE_CD
	SfxBus.play("bigfire" if fb.big else "fire")


# ═══════════════════════════════════════════════════════════════════════════════
# VISUAL / GAME FEEL
# ═══════════════════════════════════════════════════════════════════════════════

func _build_visual() -> void:
	_visual = Node2D.new()
	_visual.name = "Visual"
	add_child(_visual)

	var data: Dictionary = NetworkManager.players.get(player_index, {})
	_body_color = PALETTE[int(data.get("color_index", player_index - 1)) % PALETTE.size()]

	# Corpo (Sprite2D 16x16 → ~38px). Pés alinhados à base do colisor (y=0).
	var sprite := Sprite2D.new()
	sprite.texture = CAPY.make_texture()
	sprite.name = "Pico8Sprite"
	sprite.scale = Vector2(2.4, 2.4)
	sprite.position = Vector2(0, -19)
	sprite.self_modulate = _body_color
	sprite.centered = true
	_visual.add_child(sprite)
	_body = sprite

	# Indicador de carga da bola de fogo (círculo cresce ao carregar)
	_charge_indicator = Polygon2D.new()
	_charge_indicator.name = "ChargeIndicator"
	_charge_indicator.polygon = _circle_polygon(9.0)
	_charge_indicator.color = Color(1.0, 0.6, 0.1, 0.5)
	_charge_indicator.position = Vector2(0, -18)
	_charge_indicator.visible = false
	_visual.add_child(_charge_indicator)

	# Barra de leveza (amarela) acima da cabeça — quanto mais leve, mais cheia
	_leveza_bar = Polygon2D.new()
	_leveza_bar.name = "LevezaBar"
	_leveza_bar.polygon = PackedVector2Array([
		Vector2(-18, -42), Vector2(18, -42), Vector2(18, -37), Vector2(-18, -37),
	])
	_leveza_bar.color = Color(1.0, 0.72, 0.15)
	_leveza_bar.visible = false
	_visual.add_child(_leveza_bar)

	# Nome (rótulo custom; Label2D não existe neste build). Mostra para todos
	# exceto o humano local (bots sempre mostram; humanos remotos mostram).
	_name_label = NAME_LABEL.new()
	_name_label.position = Vector2(0, -52)
	_name_label.set_name_text(data.get("name", "Capivara " + str(player_index)))
	_name_label.visible = is_bot or not is_multiplayer_authority()
	add_child(_name_label)


func _update_visual(_delta: float) -> void:
	if not is_instance_valid(_visual):
		return
	_visual.scale = _base_scale * _squash_scale
	_base_scale = Vector2(facing, 1)
	if is_instance_valid(_body):
		# leveza clareia o corpo (feedback visual de "mais leve")
		var light := 1.0 + leveza * 0.06
		_body.self_modulate = _body_color * Color(light, light, light)
	if is_instance_valid(_leveza_bar):
		_leveza_bar.visible = leveza > 0
		_leveza_bar.scale.x = float(leveza) / float(LEVEZA_CAP)
	if is_instance_valid(_charge_indicator):
		_charge_indicator.visible = _is_charging
		if _is_charging:
			_charge_indicator.scale = Vector2.ONE * (0.4 + _charge * 0.9)
			_charge_indicator.color = Color(1.0, 0.2, 0.05, 0.6) if _charge >= FIRE_BIG_THRESHOLD else Color(1.0, 0.6, 0.1, 0.5)


func _play_belly_feedback() -> void:
	_squash(1.25, 0.86, 0.18)
	SfxBus.play("belly")
	_spawn_burst_2d(global_position - Vector2(facing, 0) * 20.0, Color(1, 1, 1, 0.5), 8, 0.3, 60.0)


func _play_jump_feedback() -> void:
	_squash(0.90, 1.14, 0.18)
	SfxBus.play("jump")


func _squash(sx: float, sy: float, recover := 0.16) -> void:
	_squash_scale = Vector2(sx, sy)
	var tween := create_tween()
	tween.tween_property(self, "_squash_scale", Vector2.ONE, recover) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _flash_white() -> void:
	if not is_instance_valid(_body):
		return
	_body.self_modulate = Color.WHITE
	await get_tree().create_timer(0.08).timeout
	if is_instance_valid(_body):
		_body.self_modulate = _body_color


func _hit_stop(duration := 0.05) -> void:
	_hitstop_count += 1
	Engine.time_scale = 0.05
	await get_tree().create_timer(duration, true, false, true).timeout
	_hitstop_count -= 1
	if _hitstop_count <= 0:
		Engine.time_scale = 1.0


func _shake_2d(strength: float, duration: float) -> void:
	var cam := get_tree().get_first_node_in_group("arena_camera")
	if cam and cam.has_method("shake"):
		cam.shake(strength, duration)


func _spawn_burst_2d(pos: Vector2, color: Color, amount: int, life: float, vel: float) -> void:
	var p := CPUParticles2D.new()
	p.amount = amount
	p.lifetime = life
	p.one_shot = true
	p.explosiveness = 1.0
	p.emission_shape = CPUParticles2D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 12.0
	p.direction = Vector2(0, -1)
	p.spread = 180.0
	p.gravity = Vector2(0, 60)
	p.initial_velocity_min = vel * 0.5
	p.initial_velocity_max = vel
	p.scale_amount_min = 2.0
	p.scale_amount_max = 4.0
	p.color = color
	p.position = pos
	get_tree().current_scene.add_child(p)
	p.emitting = true


func _circle_polygon(radius: float, segments := 18) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in segments:
		var a := TAU * i / segments
		pts.append(Vector2(cos(a), sin(a)) * radius)
	return pts
