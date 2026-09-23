extends Node2D
class_name RiverPowerup

## ATENCAO (headless): referencias a outro `class_name` vem de `preload`.
const ELEMENTS := preload("res://scripts/moba/elements.gd")
const HANZI := preload("res://scripts/arena/hanzi_glyph.gd")
const SPRITE_BANK := preload("res://scripts/arena/moba_sprite_bank.gd")

## RiverPowerup - o POWER-UP que o rio elemental deixa na margem.
##
## E a segunda metade da mecanica-assinatura: o rio NEGA a lane, mas paga quem
## arrisca. Fica na margem (fora da faixa de dano) por uma janela curta; o buff
## que ele concede e do PROPRIO elemento do rio, entao o jogador aprende a
## associar "rio de Fogo" a "Brasa Interior" e a planejar a rotacao.
##
## Identidade visual (Invariant C3): losango pastel do elemento + o HANZI do
## elemento no centro + pulso. Nunca depende so de cor.
##
## O CONSUMO e autoritativo no servidor (o rio chama `consume_powerup`); aqui so
## cuidamos de visual, tempo de vida e do gatilho local de coleta.

## Elemento do rio (define a cor e o hanzi). Setado pelo `ElementRiver`.
var element: String = "water"
## Segundos ate desaparecer.
var lifetime: float = 10.0
## Duracao do buff concedido (o rio aplica de fato; aqui e so informativo).
var buff_duration: float = 12.0

var _age: float = 0.0
var _sprite: Sprite2D
var _diamond: Polygon2D
var _halo: Polygon2D
var _taken := false


func _ready() -> void:
	add_to_group("river_powerup")
	z_index = 5
	_build_visual()


func _process(delta: float) -> void:
	if _taken:
		return
	_age += delta
	# Pisca nos ultimos 3 s para avisar que vai sumir.
	var blink := 1.0
	if _age > lifetime - 3.0:
		blink = 0.45 + 0.55 * absf(sin(_age * 9.0))
	var bob := sin(_age * 3.0) * 2.0
	if is_instance_valid(_diamond):
		_diamond.modulate.a = blink
		_diamond.position.y = bob
	if is_instance_valid(_sprite):
		_sprite.modulate.a = blink
		_sprite.position.y = bob
	if is_instance_valid(_halo):
		_halo.scale = Vector2.ONE * (1.0 + 0.18 * sin(_age * 4.0))
		_halo.modulate.a = 0.30 + 0.15 * sin(_age * 4.0)

	if _age >= lifetime:
		queue_free()
		return

	# Coleta: so a autoridade local do jogador que toca empurra o pedido.
	for p: Node2D in get_tree().get_nodes_in_group("player"):
		if not p.is_multiplayer_authority():
			continue
		if p.global_position.distance_to(global_position) > 22.0:
			continue
		_try_take(p)
		return


func _try_take(player: Node) -> void:
	if _taken:
		return
	var river := get_tree().get_first_node_in_group("element_river")
	if river == null or not river.has_method("consume_powerup"):
		return
	_taken = true
	_play_pickup_feedback()
	river.consume_powerup(player, element)


func _play_pickup_feedback() -> void:
	# 2 canais de feedback (visual + sonoro).
	SfxBus.play("seal")
	var p := CPUParticles2D.new()
	p.amount = 16
	p.lifetime = 0.35
	p.one_shot = true
	p.explosiveness = 1.0
	p.emission_shape = CPUParticles2D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 10.0
	p.direction = Vector2(0, -1)
	p.spread = 180.0
	p.gravity = Vector2.ZERO
	p.initial_velocity_min = 40.0
	p.initial_velocity_max = 110.0
	p.scale_amount_min = 2.0
	p.scale_amount_max = 4.0
	p.color = ELEMENTS.color(element)
	p.position = global_position
	get_tree().current_scene.add_child(p)
	p.emitting = true
	queue_free()


# â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•
# VISUAL - losango + hanzi (forma + glifo + cor, nunca so cor)
# â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•

func _build_visual() -> void:
	# Arte PICO-8: se o PNG do Aseprite existir, ele é o visual inteiro (o losango
	# desenhado já traz forma + brilho). Sem arte, cai no losango procedural.
	var art := SPRITE_BANK.powerup(element)
	if art != null:
		_diamond = null
		_halo = null
		_sprite = Sprite2D.new()
		_sprite.texture = art
		_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		add_child(_sprite)
		return

	_halo = Polygon2D.new()
	_halo.polygon = _circle(16.0, 20)
	_halo.color = Color(ELEMENTS.color(element), 0.3)
	add_child(_halo)

	_diamond = Polygon2D.new()
	_diamond.polygon = PackedVector2Array([
		Vector2(0, -10), Vector2(9, 0), Vector2(0, 10), Vector2(-9, 0),
	])
	_diamond.color = ELEMENTS.color(element)
	add_child(_diamond)

	var inner := Polygon2D.new()
	inner.polygon = PackedVector2Array([
		Vector2(0, -6), Vector2(5.5, 0), Vector2(0, 6), Vector2(-5.5, 0),
	])
	inner.color = ELEMENTS.color_deep(element)
	add_child(inner)

	# Hanzi do elemento por cima - leitura sem cor.
	_sprite = Sprite2D.new()
	var tex: ImageTexture = HANZI.try_glyph_texture(ELEMENTS.hanzi(element), HANZI.SIZE_ORB)
	if tex != null:
		_sprite.texture = tex
	_sprite.self_modulate = Color(1, 1, 1, 0.95)
	_sprite.scale = Vector2(0.85, 0.85)
	add_child(_sprite)


func _circle(radius: float, segments: int) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in segments:
		var a := TAU * i / segments
		pts.append(Vector2(cos(a), sin(a)) * radius)
	return pts
