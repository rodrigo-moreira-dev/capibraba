extends CharacterBody2D
class_name Golem

## ATENCAO (headless): referencias a outro `class_name` vem de `preload`.
const CATALOG := preload("res://scripts/moba/golem_catalog.gd")
const ELEMENTS := preload("res://scripts/moba/elements.gd")
const SPRITES := preload("res://scripts/units/golem_sprites.gd")
const HANZI := preload("res://scripts/arena/hanzi_glyph.gd")

## Golem - uma UNIDADE INVOCADA elemental (o "creep" do modo).
##
## REGRA-ASSINATURA DO MODO: o GOLEM DE LAVA (elemento Fogo) e IMUNE a fogo -
## dano de fogo e reduzido a ZERO, sem "dano minimo" - e em vez de feri-lo o fogo
## o CURA (+14 HP por instancia, cap de 24 HP/s) e o EMPODERA com Fervura (+15%
## de dano e +10% de velocidade por carga, ate 3 cargas). Fogo e RECURSO DO
## INIMIGO contra ele, nao uma arma. O contra-jogo e Agua (ke: a Agua controla o
## Fogo) ou dano fisico.
##
## AUTORIDADE: o golem e SERVIDOR-AUTORITATIVO. IA, movimento e resolucao de dano
## rodam so no servidor; os clientes recebem posicao/estado por `_sync_body` e so
## desenham. Assim nao existe "cliente matou o golem", nao ha dessync de aggro e o
## ouro e auditavel (Invariants N1/N2).
##
## O dano elemental passa SEMPRE por `Elements.damage_multiplier_vs_list`, unica
## fonte da matriz sheng/ke e das imunidades (docs/cinco_elementos.md 3.3 e 4).

## IDENTIDADE
var element: String = "earth"
var team: int = 0                ## 0 = time A, 1 = time B
var owner_id: int = 0            ## quem invocou
var wave: int = 0                ## onda de spawn (para escalonamento)

## ARTE (opt-in). `art_mode` liga os sprites PICO-8 gerados no Aseprite; sem ele,
## o golem usa o sprite procedural do `GolemSprites` (fallback que nunca quebra).
## A arena PICO-8 liga; as arenas antigas ficam exatamente como estavam.
var art_mode: bool = false
var art_scale: float = 1.0
## Tempo acumulado, usado para escolher o frame de caminhada (o golem é
## servidor-autoritativo e não tem animação própria; o visual é dirigido por tempo).
var _art_elapsed: float = 0.0
var _art_sprite: Sprite2D = null

## ATRIBUTOS (derivados do catalogo)
var max_hp: float = 100.0
var hp: float = 100.0
var damage: float = 10.0
var attack_cooldown: float = 1.0
var speed: float = 55.0
var attack_range: float = 30.0
var immune_to: Array = []
var heal_from: String = ""
var heal_per_hit: float = 0.0

## ESTADO
var _attack_timer: float = 0.0
var _heal_budget: float = 0.0     ## cap de cura por segundo (anti-infinito)
var _fervura: int = 0             ## cargas de Fervura (so o golem de lava)
var _fervura_timer: float = 0.0
var _river_dmg_mult: float = 1.0  ## ressonancia do rio (dano)
var _river_spd_mult: float = 1.0  ## ressonancia do rio (velocidade)
var _slow_mult: float = 1.0
var _slow_timer: float = 0.0
var _root_timer: float = 0.0
var _dead := false
var _attack_flash := 0.0
var _hit_flash := 0.0
var _net_pos: Vector2 = Vector2.ZERO
var _visual: Node2D
var _sprite: Sprite2D
var _hp_bar: Polygon2D
var _hp_bg: Polygon2D
var _glyph: Sprite2D

## Alvo atual em cache (evita varrer a arvore a cada frame).
var _target: Node2D = null
var _retarget_timer: float = 0.0


## Configura a unidade ANTES de entrar na arvore (o spawner precisa disso).
func setup(element_id: String, team_id: int, owner: int, wave_index: int = 0) -> void:
	element = element_id
	team = team_id
	owner_id = owner
	wave = wave_index
	var d: Dictionary = CATALOG.get_golem(element_id)
	max_hp = float(d.get("hp", 100.0))
	# Escalonamento leve por onda: +8% de HP por onda (mantem o jogo andando).
	max_hp *= 1.0 + 0.08 * float(maxi(0, wave_index))
	hp = max_hp
	damage = float(d.get("damage", 10.0))
	attack_cooldown = float(d.get("attack_cooldown", 1.0))
	speed = float(d.get("speed", 55.0))
	attack_range = float(d.get("range", 30.0))
	immune_to = d.get("immune_to", []).duplicate()
	heal_from = str(d.get("heal_from", ""))
	heal_per_hit = float(d.get("heal_per_hit", 0.0))
	_net_pos = global_position


const SPRITE_BANK := preload("res://scripts/arena/moba_sprite_bank.gd")


func _ready() -> void:
	add_to_group("golem")
	add_to_group("golem_team_%d" % team)
	_build_visual()
	# Arte PICO-8 (Aseprite): troca o sprite procedural pelo PNG gerado. Feito
	# depois de `_build_visual()` para reaproveitar anel de time, glifo e barra.
	if art_mode:
		_apply_art_sprite()


func is_server_authority() -> bool:
	return not multiplayer.has_multiplayer_peer() or multiplayer.is_server()


func _physics_process(delta: float) -> void:
	if _dead:
		return
	_tick_timers(delta)
	if not is_server_authority():
		# Cliente: interpola em direcao ao ultimo estado recebido (sem IA).
		global_position = global_position.lerp(_net_pos, minf(1.0, delta * 12.0))
		_update_visual()
		return
	_ai(delta)
	move_and_slide()
	_sync_body.rpc(global_position, hp, _fervura)
	_update_visual()


func _tick_timers(delta: float) -> void:
	_art_elapsed += delta
	_attack_timer = maxf(_attack_timer - delta, 0.0)
	_retarget_timer = maxf(_retarget_timer - delta, 0.0)
	_attack_flash = maxf(_attack_flash - delta * 4.0, 0.0)
	_hit_flash = maxf(_hit_flash - delta * 5.0, 0.0)
	_heal_budget = maxf(_heal_budget - 24.0 * delta, 0.0)
	if _slow_timer > 0.0:
		_slow_timer -= delta
		if _slow_timer <= 0.0:
			_slow_mult = 1.0
	if _root_timer > 0.0:
		_root_timer -= delta
	if _fervura_timer > 0.0:
		_fervura_timer -= delta
		if _fervura_timer <= 0.0:
			_fervura = 0


# ═══════════════════════════════════════════════════════════════════════════════
# IA (servidor)
# ═══════════════════════════════════════════════════════════════════════════════

func _ai(delta: float) -> void:
	if _root_timer > 0.0:
		velocity = velocity.move_toward(Vector2.ZERO, 600.0 * delta)
		return
	if _target == null or not is_instance_valid(_target) or _retarget_timer <= 0.0:
		_target = _find_target()
		_retarget_timer = 0.4
	if _target == null:
		# Sem alvo: marcha na direcao da lane (empurra a onda).
		velocity = Vector2(signf(float(team * 2 - 1)) * speed * 0.55, 0.0)
		return
	var to := _target.global_position - global_position
	var dist := to.length()
	if dist > attack_range:
		velocity = (to / maxf(dist, 0.001)) * speed * _speed_scale()
	else:
		velocity = velocity.move_toward(Vector2.ZERO, 500.0 * delta)
		if _attack_timer <= 0.0:
			_do_attack(_target)


func _speed_scale() -> float:
	return _river_spd_mult * _slow_mult * (1.0 + 0.10 * float(_fervura))


func _find_target() -> Node2D:
	var best: Node2D = null
	var best_d := INF
	# Prioridade 1: o golem inimigo mais proximo (a lane e decidida por unidades).
	for g: Node2D in get_tree().get_nodes_in_group("golem"):
		if g == self or not is_instance_valid(g):
			continue
		if int(g.get("team")) == team:
			continue
		var d := global_position.distance_to(g.global_position)
		if d < best_d:
			best_d = d
			best = g
	if best != null and best_d < 260.0:
		return best
	# Prioridade 2: o jogador inimigo mais proximo (a unidade ajuda o dono).
	for p: Node2D in get_tree().get_nodes_in_group("player"):
		var pt_v = p.get("team")
		var pteam: int = int(pt_v) if pt_v != null else -99
		if pteam == team:
			continue
		var d2 := global_position.distance_to(p.global_position)
		if d2 < best_d:
			best_d = d2
			best = p
	return best


func _do_attack(t: Node2D) -> void:
	_attack_timer = attack_cooldown
	_attack_flash = 1.0
	SfxBus.play("punch")
	var d: Dictionary = CATALOG.get_golem(element)
	var atk := damage * (1.0 + 0.15 * float(_fervura)) * _river_dmg_mult
	# O golem ataca com o PROPRIO elemento: e isso que faz a matriz sheng/ke valer.
	if t.has_method("take_elemental_damage"):
		t.take_elemental_damage(atk, element, owner_id)
	elif t.has_method("apply_damage"):
		t.apply_damage(atk, owner_id)
	# Efeitos de ataque por elemento (do catalogo).
	match str(d.get("attack_effect", "")):
		"slow":
			if t.has_method("apply_slow"):
				t.apply_slow(float(d.get("slow", 0.3)), float(d.get("slow_time", 1.0)))
		"pull":
			if t is Node2D:
				var dir := (global_position - t.global_position).normalized()
				t.velocity += dir * float(d.get("pull_force", 80.0))
		"splash":
			_splash(t, atk, float(d.get("splash_radius", 46.0)), float(d.get("splash_mult", 0.55)))
		"taunt":
			pass  # provocar e resolvido pela propria selecao de alvo dos golems


## Onda de calor: atinge outros inimigos perto do alvo (golem de lava).
func _splash(primary: Node2D, atk: float, radius: float, mult: float) -> void:
	for g: Node2D in get_tree().get_nodes_in_group("golem"):
		if g == primary or not is_instance_valid(g):
			continue
		if int(g.get("team")) == team:
			continue
		if g.global_position.distance_to(primary.global_position) > radius:
			continue
		if g.has_method("take_elemental_damage"):
			g.take_elemental_damage(atk * mult, element, owner_id)


# ═══════════════════════════════════════════════════════════════════════════════
# DANO / IMUNIDADE / CURA POR ELEMENTO (servidor)
# ═══════════════════════════════════════════════════════════════════════════════

## Dano elemental. Resolve, nesta ordem:
##   1) IMUNIDADE (dano -> 0, sem minimo);
##   2) CURA pelo elemento (`heal_from`) + Fervura;
##   3) sheng/ke (Elements.damage_multiplier) e perfuracao de armadura.
func take_elemental_damage(amount: float, atk_element: String, attacker_id: int = -1,
		armor_pierce: float = 0.0) -> float:
	if _dead or not is_server_authority():
		return 0.0

	# 1) IMUNIDADE - o golem de lava contra fogo. Zero e zero.
	if immune_to.has(atk_element):
		# 2) ...e o proprio elemento CURA em vez de ferir.
		if heal_from == atk_element and heal_per_hit > 0.0:
			var heal := minf(heal_per_hit, 24.0 - _heal_budget)
			if heal > 0.0:
				hp = minf(max_hp, hp + heal)
				_heal_budget += heal
			# Fervura: fogo empodera o golem de lava.
			_fervura = mini(3, _fervura + 1)
			_fervura_timer = 4.0
			_play_elemental_feedback(atk_element, true)
			_net_pos = global_position
			return 0.0
		_play_elemental_feedback(atk_element, false)
		return 0.0

	# 3) Matriz sheng/ke.
	var mult: float = ELEMENTS.damage_multiplier_vs_list(atk_element, element, immune_to)
	var final := amount * mult
	# Perfuracao de armadura reduz a mitigacao da pedra (Terra).
	if element == "earth":
		final *= 1.0 + 0.25 * clampf(armor_pierce, 0.0, 1.0)
	hp -= final
	_hit_flash = 1.0
	_net_pos = global_position
	if hp <= 0.0:
		_die(attacker_id)
	return final


## Dano fisico/generico (sem elemento) - usado por punch e fontes neutras.
## Nao passa pela matriz sheng/ke (nao tem elemento), entao e a resposta correta
## contra o golem de lava: fogo nao funciona, pedrada funciona.
func apply_damage(amount: float, attacker_id: int = -1) -> float:
	if _dead or not is_server_authority():
		return 0.0
	hp -= amount
	_hit_flash = 1.0
	if hp <= 0.0:
		_die(attacker_id)
	return amount


## Dano do rio (fracao do HP maximo). Ignora a matriz sheng/ke - e o rio, nao um
## ataque elemental - exceto no caso duro Agua-em-Fogo que o rio ja filtra.
func apply_river_damage(ratio_per_second: float, _river_element: String) -> void:
	if _dead or not is_server_authority():
		return
	hp -= max_hp * ratio_per_second
	if hp <= 0.0:
		_die(-1)


func apply_slow(factor: float, duration: float) -> void:
	if _dead:
		return
	_slow_mult = clampf(1.0 - factor, 0.15, 1.0)
	_slow_timer = duration


func apply_root(duration: float) -> void:
	if _dead:
		return
	_root_timer = maxf(_root_timer, duration)


## Ressonancia do rio (o ElementRiver chama por frame).
func set_river_bonus(dmg_bonus: float, spd_bonus: float) -> void:
	_river_dmg_mult = 1.0 + dmg_bonus
	_river_spd_mult = 1.0 + spd_bonus


func take_knockback(force: Vector2, _attacker_id: int = -1) -> void:
	# Golems de Terra em postura sao imunes a knockback (doc secao 4).
	if element == "earth":
		return
	velocity += force


func heal(amount: float) -> void:
	if _dead:
		return
	hp = minf(max_hp, hp + amount)


func _die(killer_id: int) -> void:
	if _dead:
		return
	_dead = true
	SfxBus.play("explosion")
	var mgr := get_tree().get_first_node_in_group("moba_manager")
	if mgr and mgr.has_method("on_golem_died"):
		mgr.on_golem_died(self, killer_id)
	queue_free()


# ═══════════════════════════════════════════════════════════════════════════════
# REDE
# ═══════════════════════════════════════════════════════════════════════════════

@rpc("authority", "call_remote", "unreliable_ordered")
func _sync_body(pos: Vector2, new_hp: float, ferv: int) -> void:
	_net_pos = pos
	hp = new_hp
	_fervura = ferv


# ═══════════════════════════════════════════════════════════════════════════════
# GAME FEEL / VISUAL
# ═══════════════════════════════════════════════════════════════════════════════

func _play_elemental_feedback(atk_element: String, healed: bool) -> void:
	# "IMUNE!" precisa ser legivel: o dano nao acontece, mas o jogador ve e ouve.
	_hit_flash = 0.6
	var color := ELEMENTS.color(atk_element)
	_burst(color if healed else Color(1, 1, 1, 0.8), 8 if healed else 5)
	# "seal" ao ser curado por fogo (é o jogador alimentando o golem sem querer) e
	# "guard_block" quando o elemento é simplesmente anulado (imune, sem cura).
	SfxBus.play("seal" if healed else "guard_block")


func _burst(color: Color, amount: int) -> void:
	var p := CPUParticles2D.new()
	p.amount = amount
	p.lifetime = 0.3
	p.one_shot = true
	p.explosiveness = 1.0
	p.emission_shape = CPUParticles2D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 8.0
	p.direction = Vector2(0, -1)
	p.spread = 180.0
	p.gravity = Vector2.ZERO
	p.initial_velocity_min = 30.0
	p.initial_velocity_max = 80.0
	p.scale_amount_min = 2.0
	p.scale_amount_max = 3.0
	p.color = color
	p.position = global_position
	get_tree().current_scene.add_child(p)
	p.emitting = true


func _build_visual() -> void:
	_visual = Node2D.new()
	add_child(_visual)

	_sprite = Sprite2D.new()
	_sprite.texture = SPRITES.golem_texture(element)
	_sprite.scale = Vector2(1.9, 1.9)
	_sprite.position = Vector2(0, -8)
	_visual.add_child(_sprite)

	# Cor do time como anel no chao (identidade sem depender da cor do sprite).
	var ring := Polygon2D.new()
	ring.polygon = _circle(11.0, 18)
	ring.color = _team_color(0.55)
	_visual.add_child(ring)
	_visual.move_child(ring, 0)

	# Glifo do elemento acima da cabeca: a silhueta + o hanzi identificam o
	# elemento mesmo sem cor (Invariant C3).
	_glyph = Sprite2D.new()
	var tex: ImageTexture = HANZI.try_glyph_texture(ELEMENTS.hanzi(element), HANZI.SIZE_ORB)
	if tex != null:
		_glyph.texture = tex
	_glyph.self_modulate = ELEMENTS.color_deep(element)
	_glyph.position = Vector2(0, -24)
	_glyph.scale = Vector2(0.8, 0.8)
	_visual.add_child(_glyph)

	# Barra de vida.
	_hp_bg = Polygon2D.new()
	_hp_bg.polygon = PackedVector2Array([
		Vector2(-10, -30), Vector2(10, -30), Vector2(10, -27), Vector2(-10, -27),
	])
	_hp_bg.color = Color(0.1, 0.1, 0.1, 0.75)
	_visual.add_child(_hp_bg)

	_hp_bar = Polygon2D.new()
	_hp_bar.polygon = _hp_bg.polygon
	_hp_bar.color = _team_color(0.95)
	_visual.add_child(_hp_bar)


func _team_color(alpha: float) -> Color:
	# Cores de TIME nunca usam cor de funcao pura (Invariant C2).
	return Color(0.86, 0.80, 0.62, alpha) if team == 0 else Color(0.66, 0.58, 0.86, alpha)


# ═══════════════════════════════════════════════════════════════════════════════
# ARTE PICO-8 (Aseprite) — opt-in via `art_mode`
# ═══════════════════════════════════════════════════════════════════════════════

## Substitui o sprite procedural pelo PNG gerado no Aseprite. Se a arte não
## existir, NÃO faz nada: o golem continua com o sprite procedural (o jogo nunca
## depende de a ferramenta de arte ter rodado).
func _apply_art_sprite() -> void:
	var tex := SPRITE_BANK.golem(element, 1)
	if tex == null or not is_instance_valid(_sprite):
		return
	_sprite.texture = tex
	# A arte PICO-8 é 16px "de verdade": escala inteira, filtro nearest, e o
	# offset sobe o sprite para os pés ficarem na base do colisor.
	_sprite.scale = Vector2(art_scale, art_scale)
	_sprite.position = Vector2(0, -8.0 * art_scale)
	_sprite.self_modulate = Color.WHITE
	_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_art_sprite = _sprite
	# O glifo e a barra sobem junto, para continuarem acima da cabeça.
	if is_instance_valid(_glyph):
		_glyph.position = Vector2(0, -24.0 * art_scale)
	if is_instance_valid(_hp_bg):
		_hp_bg.position = Vector2(0, -6.0 * art_scale)
	if is_instance_valid(_hp_bar):
		_hp_bar.position = Vector2(0, -6.0 * art_scale)


func _update_visual() -> void:
	if not is_instance_valid(_visual):
		return
	# Barra de vida proporcional (reescala o poligono).
	var ratio := clampf(hp / maxf(max_hp, 0.001), 0.0, 1.0)
	if is_instance_valid(_hp_bar):
		_hp_bar.scale = Vector2(ratio, 1.0)
		_hp_bar.position = Vector2(-10.0 * (1.0 - ratio), _hp_bar.position.y)
		# Aviso (amarelo funcional) quando esta para morrer - pareado com a barra.
		if ratio < 0.25:
			_hp_bar.color = Color(1.0, 0.82, 0.25, 0.95)
		else:
			_hp_bar.color = _team_color(0.95)
	# Fervura (so o golem de lava): brilho quente crescente, 1..3 cargas.
	if is_instance_valid(_sprite):
		var tint := Color.WHITE
		if _hit_flash > 0.0:
			tint = tint.lerp(Color(1.0, 0.45, 0.45), _hit_flash)
		if _fervura > 0:
			tint = tint.lerp(Color(1.0, 0.62, 0.30), 0.22 * float(_fervura))
		if _attack_flash > 0.0:
			tint = tint.lerp(Color(1.0, 0.95, 0.7), _attack_flash * 0.6)
		_sprite.self_modulate = tint
		# O "punch" do ataque e um bob de escala (nao setamos escala por frame
		# fora do feedback de impacto).
		var bob := 1.0 + 0.12 * _attack_flash
		var base_scale := art_scale if art_mode else 1.9
		_sprite.scale = Vector2(base_scale / bob, base_scale * bob)
		# Animação de caminhada (só no modo de arte): a IA não anima sozinha, então
		# o frame é escolhido pelo TEMPO e pelo fato de estar se movendo.
		if _art_sprite != null:
			var moving := velocity.length_squared() > 16.0
			var frame := SPRITE_BANK.golem_walk_frame(_art_elapsed, moving)
			var tex := SPRITE_BANK.golem(element, frame)
			if tex != null:
				_art_sprite.texture = tex


func _circle(radius: float, segments: int) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in segments:
		var a := TAU * i / segments
		pts.append(Vector2(cos(a), sin(a)) * radius)
	return pts
