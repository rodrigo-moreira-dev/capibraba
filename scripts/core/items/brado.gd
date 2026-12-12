extends "res://scripts/core/core_item.gd"

## Brado (Utilidade) — docs/nucleo_universal.md §8 #11.
## Brado (K): empurrão em área de 2 tiles. Em times, também restaura o escudo
## dos aliados quebrados no raio (1 vez por aliado por rodada; entra com o modo
## times na N6). Recarga 12 s. Aviso: onda sonora visível.
## Passiva FIRMEZA: a meditação do Tanque só é interrompida por Dano (empurrão e
## Controle só pausam; CoreManager._tick_meditation).

const CD := 12.0
const RADIUS := 16.0
const PUSH := 220.0
const LIFT := -70.0


func _init() -> void:
	id = "brado"
	item_name = "Brado"
	axis = "utility"


func firm_meditation() -> bool:
	return true


func on_input(inp: Dictionary, _delta: float) -> void:
	if inp.utility and cooldown <= 0.0:
		cooldown = CD
		player.squash(Vector2(1.25, 0.85), 0.16)
		request("shout")


func bot_input(inp: Dictionary, target: Node, dist: float) -> void:
	if target and cooldown <= 0.0 and dist < 14.0 and randf() < 0.05:
		inp.utility = true


func host_request(action: String, _args: Array) -> void:
	if action != "shout" or not host_ready():
		return
	host_use(CD)
	var m := mgr()
	var me := pid()
	for vid: int in m.targets_in(player.global_position, RADIUS, me):
		var v: Node = m.get_player_node(vid)
		var dir: Vector2 = (v.global_position - player.global_position).normalized()
		if dir == Vector2.ZERO:
			dir = Vector2(player.facing, 0)
		m.resolve_hit(vid, RULES.hit({
			"push": Vector2(dir.x * PUSH, LIFT + dir.y * PUSH * 0.5), "origin": player.global_position,
			"attacker": me, "source": id,
		}))
	fx("shout", [player.global_position])


func on_fx(fx_name: String, args: Array) -> void:
	if fx_name != "shout":
		return
	SfxBus.play("shout")
	var c: Vector2 = args[0]
	for ring in 2:
		for i in 14:
			var a := TAU * i / 14.0
			var r := 6.0 + ring * 6.0
			CorePlayer.burst(player.fx_parent(), c + Vector2(cos(a), sin(a)) * r, RULES.C_SPARK, 1, 30.0 + ring * 20.0, 0.25, Vector2.ZERO)
	var m := mgr()
	if m:
		m.shake(1.5, 0.15)
