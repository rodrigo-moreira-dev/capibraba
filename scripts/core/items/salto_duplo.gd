extends "res://scripts/core/core_item.gd"

## Salto Duplo (Utilidade) — docs/nucleo_universal.md §8 #20.
## PULO EXTRA (pulo, no ar): 1 pulo aéreo, sem custo. Aviso: anel de ar (o
## CorePlayer já desenha). Passiva IMPULSO: wall jump com +30% de altura.
## O botão K fica livre (em aberto no §10).

const WALL_JUMP_BONUS := 1.3


func _init() -> void:
	id = "salto_duplo"
	item_name = "Salto Duplo"
	axis = "utility"


func apply_stats(stats: Dictionary) -> void:
	stats.air_jumps = int(stats.air_jumps) + 1
	stats.wall_jump_mult = float(stats.wall_jump_mult) * WALL_JUMP_BONUS


func bot_input(inp: Dictionary, target: Node, _dist: float) -> void:
	if target == null or player.is_grounded():
		return
	var d: Vector2 = target.global_position - player.global_position
	if d.y < -16.0 and player.velocity.y > 0.0 and randf() < 0.1:
		inp.jump = true
		inp.jump_held = true
