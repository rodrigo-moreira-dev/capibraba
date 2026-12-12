extends "res://scripts/core/core_item.gd"

## Botas do Ninja (Utilidade) — docs/nucleo_universal.md §8 #2.
## Escalada (contato): encostar segurando a direção gruda por até 1 s (1 stamina);
## sobe, desce e passa de parede para teto. O CorePlayer faz o movimento quando
## `can_climb` está ligado.
## Passiva: +1 carga de stamina (3) e slide +50%.

const SLIDE_BONUS := 1.5


func _init() -> void:
	id = "botas_ninja"
	item_name = "Botas do Ninja"
	axis = "utility"


func apply_stats(stats: Dictionary) -> void:
	stats.can_climb = true
	stats.stamina_max = int(stats.stamina_max) + 1
	stats.slide_mult = float(stats.slide_mult) * SLIDE_BONUS


## Aviso: poeira na parede enquanto escala (todos os peers veem).
var _dust_t := 0.0


func tick_local(delta: float) -> void:
	super(delta)
	if player == null or player.invisible:
		return
	var st: int = player.state
	if st != CorePlayer.St.WALL and st != CorePlayer.St.CEILING:
		return
	_dust_t -= delta
	if _dust_t <= 0.0 and player.velocity.length() > 5.0:
		_dust_t = 0.12
		var off := Vector2(player.wall_side * 3.0, 2.0) if st == CorePlayer.St.WALL else Vector2(0, -4)
		CorePlayer.burst(player.fx_parent(), player.global_position + off, RULES.C_DUST, 2, 12.0, 0.25, Vector2(0, 30))
