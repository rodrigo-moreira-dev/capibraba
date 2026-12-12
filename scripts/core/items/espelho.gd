extends "res://scripts/core/core_item.gd"

## Espelho (Defesa) — docs/nucleo_universal.md §8 #9.
## Reflexo (L): janela de 0,30 s. Projéteis são refletidos (passam a ser do
## Demônio) e um golpe corpo a corpo é anulado. Recarga 8 s, gasta ao errar.
## Passiva OLHO: quem tem o projétil refletido fica marcado por 2 s, visível
## através de paredes e da invisibilidade.

const WINDOW := 0.30
const CD := 8.0
const MARK := 2.0
const C_MIRROR := Color(0.85, 0.92, 1.0)

var _armed_t := 0.0


func _init() -> void:
	id = "espelho"
	item_name = "Espelho"
	axis = "defense"


# ── Cliente ──────────────────────────────────────────────────────────────────

func on_input(inp: Dictionary, _delta: float) -> void:
	if inp.defense and cooldown <= 0.0:
		cooldown = CD
		request("window")


func tick_local(delta: float) -> void:
	super(delta)
	_armed_t = maxf(_armed_t - delta, 0.0)


func bot_input(inp: Dictionary, target: Node, dist: float) -> void:
	if cooldown > 0.0:
		return
	var m := mgr()
	var threat := false
	if m and multiplayer.is_server():
		threat = not m.projectiles_near(player.global_position, 28.0, pid()).is_empty()
	if target and dist < 14.0 and (target.pose == "attack" or target.charge > 0.6):
		threat = threat or randf() < 0.3
	if threat and randf() < 0.5:
		inp.defense = true


# ── Host ─────────────────────────────────────────────────────────────────────

func host_request(action: String, _args: Array) -> void:
	if action != "window" or not host_ready():
		return
	host_use(CD)
	open_window(WINDOW)
	fx("arm", [])


func host_window_hit(hit: Dictionary) -> bool:
	var m := mgr()
	var proj := int(hit.get("proj", -1))
	if proj != -1:
		var p: Node = m.get_projectile(proj)
		if p == null or not p.opts.get("reflectable", true):
			return false
		var thrower: int = p.owner_id
		m.reflect_projectile(proj, pid())
		if thrower != -1 and thrower != pid():
			m.mark(thrower, MARK)
		fx("reflect", [])
		return true
	if hit.get("melee", false):
		fx("block", [])
		return true
	return false


# ── Todos os peers ───────────────────────────────────────────────────────────

func on_fx(fx_name: String, _args: Array) -> void:
	match fx_name:
		"arm":
			_armed_t = WINDOW
			SfxBus.play("mirror")
		"reflect":
			SfxBus.play("mark")
		"block":
			SfxBus.play("guard_block")
			CorePlayer.burst(player.fx_parent(), player.global_position, C_MIRROR, 8, 40.0, 0.2, Vector2.ZERO)


func draw_overlay(ci: CanvasItem) -> void:
	if _armed_t <= 0.0:
		return
	var k := _armed_t / WINDOW
	var c := C_MIRROR
	c.a = 0.4 + 0.6 * k
	ci.draw_arc(Vector2(0, -0.5), 8.0 + (1.0 - k) * 2.0, 0.0, TAU, 18, c, 1.0)
	ci.draw_line(Vector2(-3, -6), Vector2(3, 4), Color(1, 1, 1, c.a * 0.7), 1.0)
