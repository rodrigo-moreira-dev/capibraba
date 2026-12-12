extends "res://scripts/core/core_item.gd"

## Isca (Defesa) — docs/nucleo_universal.md §8 #18.
## CLONE (L): deixa o clone no lugar e o Armadilheiro desliza 2 tiles. Nos
## primeiros 0,3 s, um golpe recebido acerta o clone, que explode (stun de 0,7 s
## no atacante). Fora de combate, o clone dura 8 s e explode ao toque de
## inimigo. Recarga 8 s (−30% com o Detonador), gasta ao errar.
## Passiva ECO: quem destrói o clone fica revelado por 1 s (marcado).

const CD := 8.0
const WINDOW := 0.3
const STUN := 0.7
const LIFE := 8.0
const SLIDE := 150.0
const ECO := 1.0

var _clone := -1                 ## host: id do clone vivo


func _init() -> void:
	id = "isca"
	item_name = "Isca"
	axis = "defense"


func _cd() -> float:
	return CD * (0.7 if player.has_item("detonador") else 1.0)


# ── Cliente ──────────────────────────────────────────────────────────────────

func on_input(inp: Dictionary, _delta: float) -> void:
	if not inp.defense or cooldown > 0.0:
		return
	cooldown = _cd()
	var at: Vector2 = player.global_position
	request("clone", [at])
	# Desliza 2 tiles para a frente
	if player.is_grounded():
		player._dash_dir = Vector2(player.facing, 0)
		player._start_slide()
	else:
		player.velocity.x = player.facing * SLIDE


func bot_input(inp: Dictionary, target: Node, dist: float) -> void:
	if cooldown > 0.0 or target == null:
		return
	if dist < 16.0 and (target.pose == "attack" or target.charge > 0.5) and randf() < 0.3:
		inp.defense = true


# ── Host ─────────────────────────────────────────────────────────────────────

func host_request(action: String, args: Array) -> void:
	if action != "clone" or not host_ready():
		return
	host_use(_cd())
	var m := mgr()
	var at: Vector2 = args[0] if args.size() > 0 and args[0] is Vector2 else player.global_position
	if at.distance_to(player.global_position) > 24.0:
		at = player.global_position
	if _clone != -1:
		m.end_projectile(_clone, "expire")
	_clone = shoot(at, Vector2.ZERO, {
		"trap": true, "tex_arch": player.archetype, "tex_color": player.body_color,
		"tex_facing": player.facing, "color": RULES.C_WARN, "radius": 4.0, "life": LIFE,
		"hit": {"ctl": "stun", "ctl_t": STUN},
	})
	open_window(WINDOW)


## Janela: o golpe acerta o clone (que explode) e não o Armadilheiro.
func host_window_hit(hit: Dictionary) -> bool:
	var m := mgr()
	var a := int(hit.attacker)
	if hit.get("melee", false) and a != -1 and a != pid():
		m.resolve_hit(a, RULES.hit({
			"ctl": "stun", "ctl_t": STUN, "origin": player.global_position,
			"attacker": pid(), "source": id,
		}))
		m.mark(a, ECO)
	elif a != -1 and a != pid():
		m.mark(a, ECO)  # de longe: sem stun, mas o Eco revela
	if _clone != -1:
		m.end_projectile(_clone, "explode")
	return true


## Inimigo tocou o clone: explode (stun) e o Eco revela.
func host_projectile_hit(p: Node, victim: int, hit: Dictionary) -> String:
	var m := mgr()
	var res: String = m.resolve_hit(victim, hit)
	if res == "dodged" or res == "invuln":
		return res
	m.mark(victim, ECO)
	m.end_projectile(p.id, "explode")
	return res


func host_projectile_end(p: Node, why: String) -> void:
	if p.id == _clone:
		_clone = -1
	if why == "destroyed" and p.has_meta("destroyer"):
		var d := int(p.get_meta("destroyer"))
		if d != pid():
			mgr().mark(d, ECO)


func host_round_start() -> void:
	super()
	_clone = -1


# ── Todos os peers ───────────────────────────────────────────────────────────

func on_projectile(p: Node, what: String) -> void:
	match what:
		"spawn":
			SfxBus.play("kawarimi_arm")
			p.modulate = Color(1, 1, 1, 0.92)
		"explode", "hit":
			SfxBus.play("explosion", 1.5)
			CorePlayer.burst(player.fx_parent(), p.position, RULES.C_WARN, 12, 55.0, 0.3, Vector2.ZERO)
			CorePlayer.burst(player.fx_parent(), p.position, RULES.C_DUST, 8, 30.0, 0.4, Vector2(0, 40))
