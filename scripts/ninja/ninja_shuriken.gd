extends Node2D
class_name NinjaShuriken

## NinjaShuriken - Estrela arremessada (NÃO teleguiada: linha reta).
## Simulada em TODOS os peers a partir do mesmo spawn (posição, direção), mas só
## o HOST decide acerto em jogador e coleta — e corrige a posição final com
## `stick_at` / `drop_at` para que ninguém fique com uma shuriken fantasma.
##
## Ciclo: FLYING (reta, atravessa as bordas) → STUCK (cravada na parede, pode
## ser recolhida) ou FALLING (derrubada ao acertar alguém / tempo de voo
## esgotado) → STUCK ao tocar o chão.

const ART := preload("res://scripts/ninja/ninja_art.gd")
const LEVEL := preload("res://scripts/ninja/ninja_level.gd")

enum Phase { FLYING, FALLING, STUCK }

const SPEED := 240.0
const FLIGHT_TIME := 2.2
const FALL_GRAVITY := 500.0
const SPIN_FPS := 16.0

var sid := 0
var owner_id := 0
var direction := Vector2.RIGHT
var phase := Phase.FLYING

var _age := 0.0
var _vel := Vector2.ZERO
var _spin := 0.0
var _sprite: Sprite2D
var _tex_a: Texture2D
var _tex_b: Texture2D


func _ready() -> void:
	add_to_group("ninja_shuriken")
	_tex_a = ART.texture("shuriken_a")
	_tex_b = ART.texture("shuriken_b")
	_sprite = Sprite2D.new()
	_sprite.texture = _tex_a
	add_child(_sprite)
	_vel = direction.normalized() * SPEED


func is_flying() -> bool:
	return phase == Phase.FLYING


func is_collectable() -> bool:
	return phase == Phase.STUCK


func _physics_process(delta: float) -> void:
	match phase:
		Phase.FLYING:
			_age += delta
			_spin += delta
			_sprite.texture = _tex_a if int(_spin * SPIN_FPS) % 2 == 0 else _tex_b
			var hit := _cast(_vel * delta)
			if not hit.is_empty():
				_stick(hit.position - _vel.normalized() * 1.5)
				SfxBus.play("shuriken_stick")
				return
			global_position = LEVEL.wrap_pos(global_position + _vel * delta)
			if _age >= FLIGHT_TIME:
				_start_fall()
		Phase.FALLING:
			_vel.y = minf(_vel.y + FALL_GRAVITY * delta, 260.0)
			_vel.x = move_toward(_vel.x, 0.0, 200.0 * delta)
			var hit := _cast(_vel * delta)
			if not hit.is_empty():
				_stick(hit.position - _vel.normalized() * 1.5)
				return
			global_position = LEVEL.wrap_pos(global_position + _vel * delta)


## Correções do host (posição autoritativa).
func stick_at(pos: Vector2) -> void:
	_stick(pos)


func drop_at(pos: Vector2) -> void:
	global_position = pos
	_start_fall()
	_vel = Vector2(-direction.x * 40.0, -90.0)


func _start_fall() -> void:
	phase = Phase.FALLING
	_vel = Vector2(_vel.x * 0.2, 0.0)


func _stick(pos: Vector2) -> void:
	phase = Phase.STUCK
	global_position = pos
	# Cravada: fica na pose "+" levemente apagada (sinal de que dá para pegar).
	_sprite.texture = _tex_a
	_sprite.modulate = Color(1, 1, 1, 0.85)


## Raio contra as pedras (camada 2).
func _cast(motion: Vector2) -> Dictionary:
	var q := PhysicsRayQueryParameters2D.create(global_position, global_position + motion, 2)
	return get_world_2d().direct_space_state.intersect_ray(q)
