extends "res://scripts/core/core_item.gd"

## Cetro de Gelo (Ataque) — docs/nucleo_universal.md §8 #22.
## Projétil congelante (J): lento; congela 0,7 s (Controle). A janela de defesa
## do alvo anula. Recarga 2,0 s.
## Passiva ESTILHAÇO: um alvo congelado que leva empurrão perde o escudo (Dano).
## A regra mora no CoreManager.resolve_hit: só o Cetro congela.

const CD := 2.0
const SPEED := 90.0
const FREEZE := 0.7
const C_ICE := Color(0.75, 0.92, 1.0)


func _init() -> void:
	id = "cetro_gelo"
	item_name = "Cetro de Gelo"
	axis = "attack"


func on_input(inp: Dictionary, _delta: float) -> void:
	if inp.attack and cooldown <= 0.0:
		cooldown = CD
		var a: Vector2 = player.aim_from(inp)
		if a.x != 0.0:
			player.facing = signf(a.x)
		player.show_attack(0.15)
		request("ice", [a])


func bot_input(inp: Dictionary, target: Node, dist: float) -> void:
	if target == null or cooldown > 0.0:
		return
	var d: Vector2 = target.global_position - player.global_position
	if absf(d.y) < 8.0 and dist > 16.0 and dist < 110.0 and randf() < 0.04:
		inp.attack = true
		inp.x = signf(d.x)
		inp.y = 0.0


func host_request(action: String, args: Array) -> void:
	if action != "ice" or not host_ready():
		return
	host_use(CD)
	var dir: Vector2 = args[0] if args.size() > 0 and args[0] is Vector2 else Vector2(player.facing, 0)
	dir = dir.normalized() if dir != Vector2.ZERO else Vector2(player.facing, 0)
	shoot(player.global_position + dir * 6.0, dir * SPEED, {
		"art": "ice", "color": C_ICE, "radius": 2.5, "reflectable": true, "life": 2.5,
		"trail": Color(0.8, 0.95, 1.0, 0.7),
		"hit": {"ctl": "freeze", "ctl_t": FREEZE},
	})


func on_projectile(p: Node, what: String) -> void:
	if what == "spawn":
		SfxBus.play("ice")
		CorePlayer.burst(player.fx_parent(), p.position, C_ICE, 4, 20.0, 0.2, Vector2.ZERO)
