extends "res://scripts/core/core_item.gd"

## Rede (Utilidade) — docs/nucleo_universal.md §8 #17.
## REDE (K): coloca uma rede no chão (máx. 2 ativas). Quem pisa fica
## imobilizado 1,0 s (Controle). Recarga 3 s (−30% com o Detonador: Economia).
## Passiva CAMUFLAGEM: depois de 3 s, a rede fica semi-invisível e brilha a
## cada 1 s. Destrutível por projéteis e golpes; o dash passa por cima.

const CD := 3.0
const MAX_ACTIVE := 2
const ROOT := 1.0
const CAMO := 3.0
const LIFE := 40.0
const C_NET := Color(0.78, 0.7, 0.5)


func _init() -> void:
	id = "rede"
	item_name = "Rede"
	axis = "utility"


func _cd() -> float:
	return CD * (0.7 if player.has_item("detonador") else 1.0)


func on_input(inp: Dictionary, _delta: float) -> void:
	if inp.utility and cooldown <= 0.0 and player.is_grounded():
		cooldown = _cd()
		player.squash(Vector2(1.15, 0.85), 0.12)
		request("net")


func bot_input(inp: Dictionary, target: Node, dist: float) -> void:
	if target and cooldown <= 0.0 and dist > 20.0 and dist < 70.0 and randf() < 0.02:
		inp.utility = true


func host_request(action: String, _args: Array) -> void:
	if action != "net" or not host_ready():
		return
	host_use(_cd())
	var m := mgr()
	var mine: Array = m.projectiles_of(pid(), id)
	while mine.size() >= MAX_ACTIVE:
		var oldest: Node = mine[0]
		for n in mine:
			if n.id < oldest.id:
				oldest = n
		m.end_projectile(oldest.id, "expire")
		mine.erase(oldest)
	shoot(player.global_position + Vector2(0, 3), Vector2.ZERO, {
		"trap": true, "art": "net", "color": C_NET, "radius": 3.0, "life": LIFE,
		"camo": CAMO, "hit": {"ctl": "root", "ctl_t": ROOT},
	})


func on_projectile(p: Node, what: String) -> void:
	match what:
		"spawn":
			SfxBus.play("trap_set")
		"hit":
			SfxBus.play("net")
			CorePlayer.burst(player.fx_parent(), p.position, C_NET, 8, 25.0, 0.3, Vector2(0, 40))
