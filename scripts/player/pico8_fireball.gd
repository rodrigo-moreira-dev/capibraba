extends Area2D

## Pico8Fireball - Bola de fogo do modo PICO-8 (Hellball Plataforma).
## Projétil com knockback que acumula "leveza" no alvo (quem apanha fica mais
## leve → mais knockback). Colidir com OUTRA bola de fogo gera uma explosão em
## área (força maior). O dono (owner) aplica o knockback via RPC para manter a
## consistência multipeer (mesmo padrão do ChargeOrb2D).
##
## Difere do ChargeOrb2D: aqui o projétil não explode sozinho — só troca
## knockback no contato, e explode quando encontra outra bola.

signal hit_player(target_id: int, pos: Vector2, dir: Vector2, force: float, dmg: int)
signal exploded(pos: Vector2, force: float)

const SPEED      := 320.0
const LIFETIME   := 2.4

var direction := Vector2.RIGHT
var force     := 240.0          # knockback base (px/s), escala com a carga
var dmg       := 1              # leveza extra aplicada ao alvo
var big       := false          # bola "aumentada" (vermelha, mais forte)
var owner_id  := 1
var owner_player: Node2D = null

var _elapsed := 0.0
var _active  := false

@onready var collision: CollisionShape2D = $Collision


func _ready() -> void:
	add_to_group("fireball")
	monitoring = false
	_build_visual()
	await get_tree().create_timer(0.08).timeout
	if not is_inside_tree():
		return
	monitoring = true
	_active    = true
	body_entered.connect(_on_body_entered)
	area_entered.connect(_on_area_entered)


func _process(delta: float) -> void:
	if not _active:
		return
	_elapsed += delta
	if _elapsed >= LIFETIME:
		_die()
		return
	global_position += direction * SPEED * delta


func _on_body_entered(body: Node2D) -> void:
	if not _active:
		return
	if body.is_in_group("player"):
		var tid: int = body.get("player_index")
		if tid == owner_id:
			return  # ignora o próprio dono
		hit_player.emit(tid, global_position, direction, force, dmg)
		_die()
		return
	# Bateu em plataforma/parede → some (sem explosão)
	_die()


func _on_area_entered(area: Area2D) -> void:
	if not _active:
		return
	if not area.is_in_group("fireball"):
		return
	# Bola × bola → explosão em área (só a primeira detecta emite)
	_active = false
	area.set("_active", false)
	exploded.emit(global_position, force * 1.6)
	queue_free()
	if is_instance_valid(area):
		area.queue_free()


func _die() -> void:
	if not _active:
		return
	_active = false
	queue_free()


func _build_visual() -> void:
	var visual := Node2D.new()
	visual.name = "Visual"
	add_child(visual)

	var col := Color(1.0, 0.3, 0.05) if big else Color(1.0, 0.6, 0.1)
	var glow := Polygon2D.new()
	glow.polygon = _circle_polygon(12.0)
	glow.color = Color(col.r, col.g, col.b, 0.30)
	visual.add_child(glow)
	var core := Polygon2D.new()
	core.polygon = _circle_polygon(7.0)
	core.color = col
	visual.add_child(core)
	# escala conforme a força (carga)
	visual.scale = Vector2.ONE * (1.0 + clampf((force - 140.0) / 500.0, 0.0, 0.8))


func _circle_polygon(radius: float, segments := 18) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in segments:
		var a := TAU * i / segments
		pts.append(Vector2(cos(a), sin(a)) * radius)
	return pts
