extends "res://scripts/core/core_item.gd"

## Gancho (Defesa) — docs/nucleo_universal.md §8 #21.
## PUXÃO (L): gancho em parede ou teto (até 8 tiles) puxa o jogador. Os
## primeiros 0,25 s são a janela de defesa: golpe recebido é anulado. Errar a
## mira gasta a carga e deixa 0,4 s exposto. Recarga 6 s. Aviso: linha de mira.
## Passiva BALANÇO: ao soltar o gancho, slide grátis com momento extra.

const CD := 6.0
const RANGE := 64.0
const PULL := 260.0
const PULL_MAX := 0.5
const WINDOW := 0.25
const WHIFF := 0.4
const SWING := 170.0
const BIT_HOOK := 1024

var anchor := Vector2.ZERO       ## ponto do gancho (todos os peers, via fx)
var _pull := 0.0
var _dir := Vector2.ZERO
var _miss_t := 0.0


func _init() -> void:
	id = "gancho"
	item_name = "Gancho"
	axis = "defense"


# ── Cliente ──────────────────────────────────────────────────────────────────

func on_input(inp: Dictionary, _delta: float) -> void:
	if not inp.defense or cooldown > 0.0 or _pull > 0.0:
		return
	cooldown = CD
	var dir: Vector2
	if inp.x == 0.0 and inp.y == 0.0:
		dir = Vector2(player.facing, -1.0).normalized()  # padrão: diagonal para cima
	else:
		dir = Vector2(inp.x, inp.y).normalized()
	player.aim = dir
	var hit = _cast(dir)
	if hit == null:
		request("hook", [false, player.global_position + dir * RANGE])
		player.recover(WHIFF)
		_miss_t = 0.25
		anchor = player.global_position + dir * RANGE
		SfxBus.play("empty")
		return
	anchor = hit
	_dir = dir
	_pull = PULL_MAX
	player.item_state |= BIT_HOOK
	SfxBus.play("hook")
	request("hook", [true, hit])


## Raio no mapa (passo de 2 px): primeiro ponto sólido até 8 tiles.
func _cast(dir: Vector2) -> Variant:
	var lvl: Node = mgr().level()
	var o: Vector2 = player.global_position + Vector2(0, -2)
	var d := 4.0
	while d <= RANGE:
		var q: Vector2 = lvl.wrap_pos(o + dir * d)
		if lvl.is_solid(int(floor(q.x / RULES.TILE)), int(floor(q.y / RULES.TILE))):
			return o + dir * (d - 3.0)
		d += 2.0
	return null


func physics_override(delta: float, _inp: Dictionary) -> bool:
	if _pull <= 0.0:
		return false
	_pull -= delta
	var to: Vector2 = anchor - player.global_position
	if to.length() < 6.0 or _pull <= 0.0:
		_release()
		return true
	player.velocity = to.normalized() * PULL
	player.move_and_slide()
	if player.get_slide_collision_count() > 0 and player.get_real_velocity().length() < 20.0:
		_release()
	return true


## Balanço: solta com momento; no chão vira slide grátis.
func _release() -> void:
	_pull = 0.0
	player.item_state &= ~BIT_HOOK
	var sx: float = signf(_dir.x) if _dir.x != 0.0 else player.facing
	if player.is_on_floor():
		player._dash_dir = Vector2(sx, 0)
		player._start_slide()
	else:
		player.velocity = Vector2(sx * SWING, minf(_dir.y * SWING, -60.0))


func tick_local(delta: float) -> void:
	super(delta)
	_miss_t = maxf(_miss_t - delta, 0.0)


func on_round_reset() -> void:
	super()
	_pull = 0.0
	_miss_t = 0.0
	if is_owner():
		player.item_state &= ~BIT_HOOK


func bot_input(inp: Dictionary, target: Node, dist: float) -> void:
	if cooldown > 0.0:
		return
	var danger := false
	var m := mgr()
	if m and multiplayer.is_server():
		danger = not m.projectiles_near(player.global_position, 26.0, pid()).is_empty()
	if target and dist < 14.0 and (target.pose == "attack" or target.charge > 0.6):
		danger = true
	if danger and randf() < 0.4:
		inp.defense = true
		inp.x = 0.0
		inp.y = 0.0


# ── Host ─────────────────────────────────────────────────────────────────────

func host_request(action: String, args: Array) -> void:
	if action != "hook" or args.size() < 2 or not host_ready():
		return
	host_use(CD)
	var hit := bool(args[0])
	if hit:
		open_window(WINDOW)
	fx("hook", [hit, args[1]])


func host_window_hit(_hit: Dictionary) -> bool:
	fx("dodge", [])
	return true


# ── Todos os peers ───────────────────────────────────────────────────────────

func on_fx(fx_name: String, args: Array) -> void:
	match fx_name:
		"hook":
			anchor = args[1]
			if not bool(args[0]):
				_miss_t = 0.25
			else:
				CorePlayer.burst(player.fx_parent(), anchor, RULES.C_SPARK, 4, 20.0, 0.15, Vector2.ZERO)
		"dodge":
			SfxBus.play("whoosh" if SfxBus.SOUNDS.has("whoosh") else "dash")
			CorePlayer.burst(player.fx_parent(), player.global_position, Color(0.95, 0.95, 1.0), 8, 40.0, 0.2, Vector2.ZERO)


func draw_overlay(ci: CanvasItem) -> void:
	var hooking: bool = player.item_state & BIT_HOOK != 0
	if not hooking and _miss_t <= 0.0:
		return
	# Linha do gancho (ou da mira errada, piscando)
	var local: Vector2 = anchor - player.global_position
	if local.length() > RANGE + 16.0:
		return
	var c := Color(0.85, 0.8, 0.7) if hooking else RULES.C_WARN
	ci.draw_line(Vector2(0, -2), local, c, 1.0)
	ci.draw_rect(Rect2(local.x - 1, local.y - 1, 2, 2), c)
