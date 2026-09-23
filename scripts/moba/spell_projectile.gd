extends Node2D
class_name SpellProjectile

## ATENCAO (headless): referencias a outro `class_name` vem de `preload`.
const ELEMENTS := preload("res://scripts/moba/elements.gd")
const HANZI := preload("res://scripts/arena/hanzi_glyph.gd")

## SpellProjectile - projetil das magias de 2 orbs.
##
## Serve a `Nostalgia` (madeira+metal, puxa o alvo) e `Frieza` (agua+metal,
## perfura e remove buffs). A diferenca esta nos DADOS; o caminho de codigo e um.
##
## Movimento e colisao sao resolvidos por DISTANCIA (nao por fisica): e o mesmo
## criterio deterministico das magias de zona, e evita depender de camadas de
## colisao configuradas na cena. O hit em jogador e aplicado por quem tem
## autoridade local; o hit em golem e resolvido no servidor pelo golem.
##
## Visual: losango alongado com o glifo do elemento (forma + glifo + cor) e um
## rastro de particulas - 2 canais de feedback, como manda o game feel.

const HIT_RADIUS := 14.0

var spell_id: String = ""
var element: String = "metal"
var direction: Vector2 = Vector2.RIGHT
var speed: float = 400.0
var max_range: float = 260.0
var damage: float = 0.0
var slow: float = 0.0
var root_time: float = 0.0
var pierce: bool = false
var pulls_to_caster: bool = false
var pull_distance: float = 0.0
var owner_id: int = 0
var owner_team: int = 0
var caster: Node2D = null

var _travelled: float = 0.0
var _hit_ids: Dictionary = {}
var _visual: Polygon2D


func _ready() -> void:
	z_index = 2
	_build_visual()


func _process(delta: float) -> void:
	var step := speed * delta
	global_position += direction * step
	_travelled += step
	rotation = direction.angle()

	# Rastro (game feel: rastro emissivo).
	if randf() < 0.5:
		_trail()

	if _check_hits() or _travelled >= max_range:
		queue_free()


func _check_hits() -> bool:
	# Golems primeiro (a lane e decidida por unidades).
	for g: Node2D in get_tree().get_nodes_in_group("golem"):
		if _hit_ids.has(g.get_instance_id()):
			continue
		if int(g.get("team")) == owner_team:
			continue
		if g.global_position.distance_to(global_position) > HIT_RADIUS:
			continue
		_hit_ids[g.get_instance_id()] = true
		if g.has_method("take_elemental_damage"):
			g.take_elemental_damage(damage, element, owner_id)
		_apply_cc(g)
		if not pierce:
			return true
	# Jogadores.
	for p: Node2D in get_tree().get_nodes_in_group("player"):
		if _hit_ids.has(p.get_instance_id()):
			continue
		var pt_v = p.get("team")
		var pt: int = int(pt_v) if pt_v != null else -99
		if pt == owner_team:
			continue
		if p.global_position.distance_to(global_position) > HIT_RADIUS:
			continue
		_hit_ids[p.get_instance_id()] = true
		if p.is_multiplayer_authority() and p.has_method("take_elemental_damage"):
			p.take_elemental_damage(damage, element, owner_id)
			if pulls_to_caster and caster != null and is_instance_valid(caster) \
					and p.has_method("pull_toward"):
				p.pull_toward(caster.global_position, pull_distance)
		_apply_cc(p)
		if not pierce:
			return true
	return false


func _apply_cc(t: Node2D) -> void:
	if slow > 0.0 and t.has_method("apply_slow"):
		t.apply_slow(slow, 2.0)
	if root_time > 0.0 and t.has_method("apply_root"):
		t.apply_root(root_time)


func _trail() -> void:
	var p := CPUParticles2D.new()
	p.amount = 1
	p.lifetime = 0.22
	p.one_shot = true
	p.explosiveness = 1.0
	p.direction = Vector2(0, 0)
	p.spread = 180.0
	p.gravity = Vector2.ZERO
	p.initial_velocity_min = 4.0
	p.initial_velocity_max = 18.0
	p.scale_amount_min = 1.5
	p.scale_amount_max = 2.5
	p.color = Color(ELEMENTS.color(element), 0.8)
	p.position = global_position
	get_tree().current_scene.add_child(p)
	p.emitting = true


func _build_visual() -> void:
	var col := ELEMENTS.color(element)
	var glow := Polygon2D.new()
	glow.polygon = PackedVector2Array([
		Vector2(-9, -6), Vector2(9, -6), Vector2(9, 6), Vector2(-9, 6),
	])
	glow.color = Color(col, 0.30)
	add_child(glow)

	_visual = Polygon2D.new()
	_visual.polygon = PackedVector2Array([
		Vector2(-7, 0), Vector2(0, -4.5), Vector2(7, 0), Vector2(0, 4.5),
	])
	_visual.color = ELEMENTS.color_deep(element)
	add_child(_visual)

	# Glifo do elemento: o que esta vindo e legivel (Invariant C3).
	var glyph := Sprite2D.new()
	var tex: ImageTexture = HANZI.try_glyph_texture(ELEMENTS.hanzi(element), HANZI.SIZE_ORB)
	if tex != null:
		glyph.texture = tex
	glyph.self_modulate = Color(1, 1, 1, 0.95)
	glyph.scale = Vector2(0.65, 0.65)
	add_child(glyph)
