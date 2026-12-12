extends "res://scripts/core/core_item.gd"

## Detonador (Ataque) — docs/nucleo_universal.md §8 #16.
## DETONAR (J): aviso de 0,4 s (as suas armadilhas e o clone piscam) e tudo
## explode: Dano num raio de 1,5 tile. Consome as armadilhas. Recarga 10 s.
## Passiva ECONOMIA: −30% de recarga na Rede e na Isca (os itens consultam).

const CD := 10.0
const TELL := 0.4
const RADIUS := 12.0
const PUSH := 150.0

var _h_boom := -1.0              ## host: hora da explosão


func _init() -> void:
	id = "detonador"
	item_name = "Detonador"
	axis = "attack"


func on_input(inp: Dictionary, _delta: float) -> void:
	if inp.attack and cooldown <= 0.0:
		cooldown = CD
		player.show_attack(0.2)
		request("detonate")


func bot_input(inp: Dictionary, _target: Node, _dist: float) -> void:
	if cooldown > 0.0:
		return
	var m := mgr()
	if m == null or not multiplayer.is_server():
		return
	# Detona se algum inimigo está perto de uma armadilha sua
	for tr in m.projectiles_of(pid()):
		if not tr.opts.get("trap", false):
			continue
		if not m.targets_in(tr.position, RADIUS, pid()).is_empty():
			inp.attack = true
			return


func host_request(action: String, _args: Array) -> void:
	if action != "detonate" or not host_ready():
		return
	host_use(CD)
	_h_boom = now() + TELL
	fx("arm", [])


func host_tick(_delta: float) -> void:
	if _h_boom < 0.0 or now() < _h_boom:
		return
	_h_boom = -1.0
	var m := mgr()
	var me := pid()
	var centers: Array = []
	for tr in m.projectiles_of(me):
		if not tr.opts.get("trap", false):
			continue
		var c: Vector2 = tr.position
		centers.append(c)
		for vid: int in m.targets_in(c, RADIUS, me):
			var v: Node = m.get_player_node(vid)
			var dir: Vector2 = (v.global_position - c).normalized()
			if dir == Vector2.ZERO:
				dir = Vector2.UP
			m.resolve_hit(vid, RULES.hit({
				"dano": true, "push": dir * PUSH + Vector2(0, -50), "origin": c,
				"attacker": me, "source": id,
			}))
		m.end_projectile(tr.id, "boom")
	fx("boom", [centers])


func host_round_start() -> void:
	super()
	_h_boom = -1.0


func on_fx(fx_name: String, args: Array) -> void:
	var m := mgr()
	match fx_name:
		"arm":
			SfxBus.play("fuse")
			if m:
				for tr in m.projectiles_of(pid()):
					if tr.opts.get("trap", false):
						tr.blink(TELL)
		"boom":
			for c: Vector2 in args[0]:
				SfxBus.play("explosion")
				CorePlayer.burst(player.fx_parent(), c, RULES.C_POWER, 14, 70.0, 0.3, Vector2.ZERO)
				CorePlayer.burst(player.fx_parent(), c, RULES.C_DANGER, 8, 50.0, 0.25, Vector2.ZERO)
			if m and not (args[0] as Array).is_empty():
				m.shake(2.0, 0.2)
