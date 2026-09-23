extends Area2D

## Pico8Seal - Selo de teletransporte do modo PICO-8 (Hellball Plataforma).
## Lançado na direção do movimento; ao acertar um rival, pede a TROCA de posições
## ao gerente. Ao bater numa plataforma/parede, PLANTA (fica parado) e o dono
## pode se teletransportar até ele re-ativando o selo. Funciona em solo/bots
## (troca local) e em rede (troca validada pelo servidor).

const SPEED          := 260.0
const LIFETIME       := 6.0
const PLANT_LIFETIME := 4.0

var direction    := Vector2.RIGHT
var owner_id     := 1            # player_index do dono
var owner_player: Node2D = null
var is_active    := false

var _elapsed := 0.0
var _planted := false

@onready var collision: CollisionShape2D = $Collision


func _ready() -> void:
	add_to_group("seal")
	monitoring = false
	_build_visual()
	await get_tree().create_timer(0.08).timeout
	if not is_inside_tree():
		return
	monitoring = true
	is_active  = true
	body_entered.connect(_on_body_entered)


func _process(delta: float) -> void:
	if not is_active:
		return
	_elapsed += delta
	if _planted:
		if _elapsed >= PLANT_LIFETIME:
			_despawn()
		return
	if _elapsed >= LIFETIME:
		_despawn()
		return
	global_position += direction * SPEED * delta


func _on_body_entered(body: Node2D) -> void:
	if not is_active:
		return
	if body.is_in_group("player"):
		var other_id: int = body.get("player_index")
		if other_id == owner_id:
			return  # ignora o próprio dono
		is_active = false
		var mgr := get_tree().get_first_node_in_group("pico8_platform_manager")
		if mgr and mgr.has_method("perform_seal_swap"):
			mgr.perform_seal_swap(owner_id, other_id)
		# Cooldown do dono também entra após a troca (protótipo HTML)
		if is_instance_valid(owner_player) and owner_player.has_method("on_seal_swap"):
			owner_player.on_seal_swap()
		_notify_owner_consumed()
		queue_free()
		return
	# Bateu em parede/piso → planta
	if not _planted:
		_planted = true
		_elapsed = 0.0
		if is_instance_valid(collision):
			collision.set_deferred("disabled", false)
		_set_planted_visual()


func teleport_owner() -> Vector2:
	if not is_active:
		return Vector2.ZERO
	is_active = false
	var pos := global_position
	_notify_owner_consumed()
	queue_free()
	return pos


func _set_planted_visual() -> void:
	var visual := get_node_or_null("Visual")
	if is_instance_valid(visual):
		visual.scale = Vector2.ONE * 1.3


func _despawn() -> void:
	if not is_active:
		return
	is_active = false
	_notify_owner_consumed()
	queue_free()


func _notify_owner_consumed() -> void:
	if is_instance_valid(owner_player) and owner_player.has_method("on_seal_consumed"):
		owner_player.on_seal_consumed(self)


func _build_visual() -> void:
	var visual := Node2D.new()
	visual.name = "Visual"
	add_child(visual)
	var glow := Polygon2D.new()
	glow.polygon = _circle_polygon(12.0)
	glow.color = Color(0.3, 0.8, 1.0, 0.28)
	visual.add_child(glow)
	var core := Polygon2D.new()
	core.polygon = _circle_polygon(7.0)
	core.color = Color(0.30, 0.80, 1.0)
	visual.add_child(core)


func _circle_polygon(radius: float, segments := 18) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in segments:
		var a := TAU * i / segments
		pts.append(Vector2(cos(a), sin(a)) * radius)
	return pts
