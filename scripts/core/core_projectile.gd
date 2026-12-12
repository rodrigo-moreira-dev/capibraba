extends Node2D
class_name CoreProjectile

## CoreProjectile - Projétil genérico do Núcleo (shuriken, bola de fogo, selo,
## raio, gelo...). Simulado em TODOS os peers a partir do mesmo estado inicial;
## o HOST decide acerto, coleta, reflexo e fim (CoreManager), e corrige os
## outros peers por broadcast.
##
## Estados: FLY (voando) → STUCK (cravou na parede) · REST (parou no chão/ar) ·
## fim (some). `opts` vem do item que disparou:
##   speed/gravity/radius/life/max_dist, stick (crava), rest (para e fica),
##   collect (pode ser recolhido), reflectable, pierce (atravessa N alvos),
##   art (chave de sprite), color, spin (gira), trail (cor do rastro),
##   hit (golpe a aplicar), stuck_life (vida depois de cravar),
##   trap (objeto parado que dispara ao toque: Rede, clone), camo (s até a
##   camuflagem), tex_arch/tex_color (sprite de um arquétipo: o clone)

const RULES := preload("res://scripts/core/core_rules.gd")
const ART := preload("res://scripts/core/core_art.gd")

enum PS { FLY, STUCK, REST }

## Host: o projétil parou sozinho (cravou/parou); o gerente corrige os peers.
signal settled

const SPRITES := {
	"shuriken": [".#...", "..###", ".###.", "###..", "...#."],
	"orb_s":    [".##.", "####", "####", ".##."],
	"orb_b":    ["..##..", ".####.", "######", "######", ".####.", "..##.."],
	"seal":     ["#####", "#...#", "#.#.#", "#...#", "#####"],
	"bolt":     ["######"],
	"ice":      [".#.", "###", ".#."],
	"dot":      ["##", "##"],
	"net":      ["#.#.#.#", ".#.#.#.", "#.#.#.#"],
	"bolt_l":   [".##.", "####", ".##."],
}

var id := 0
var owner_id := -1
var item_id := ""
var vel := Vector2.ZERO
var opts := {}
var pstate: int = PS.FLY
var travelled := 0.0
var life := 0.0
var hits := []              ## pids já atingidos (pierce)
var _trail_t := 0.0
var _age := 0.0
var _blink := 0.0           ## aviso do Detonador: pisca por `_blink` s


## Camuflagem: depois de `camo` s, quase invisível para os rivais, com brilho
## a cada 1 s. O dono sempre vê.
func _tick_camo() -> void:
	if _blink > 0.0:
		_blink -= get_physics_process_delta_time()
		modulate = Color(2.0, 1.4, 0.6) if int(_blink * 20.0) % 2 == 0 else Color.WHITE
		return
	if not opts.has("camo") or _age < float(opts.camo):
		modulate = Color.WHITE
		return
	if multiplayer.get_unique_id() == owner_id or (owner_id < 0):
		modulate = Color(1, 1, 1, 0.6)
		return
	var phase := fmod(_age, 1.0)
	modulate = Color(1, 1, 1, 0.8 if phase < 0.12 else 0.12)


func blink(t: float) -> void:
	_blink = t

var _sprite: Sprite2D
var _level: Node


func setup(p_id: int, p_owner: int, p_item: String, pos: Vector2, p_vel: Vector2, p_opts: Dictionary) -> void:
	id = p_id
	owner_id = p_owner
	item_id = p_item
	position = pos
	vel = p_vel
	opts = p_opts
	life = float(opts.get("life", 3.0))
	if opts.get("trap", false):
		pstate = PS.REST


func _ready() -> void:
	add_to_group("core_projectile")
	_level = get_tree().get_first_node_in_group("core_level")
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_sprite = Sprite2D.new()
	var key: String = opts.get("art", "dot")
	var col: Color = opts.get("color", Color.WHITE)
	if opts.has("tex_arch"):
		_sprite.texture = ART.texture(str(opts.tex_arch), "idle", opts.get("tex_color", col))
		_sprite.flip_h = float(opts.get("tex_facing", 1.0)) < 0.0
	else:
		_sprite.texture = ART.sprite(key, SPRITES.get(key, SPRITES["dot"]), col)
	add_child(_sprite)
	if not opts.get("spin", false):
		_sprite.rotation = vel.angle() if vel.length() > 0.1 else 0.0


func _physics_process(delta: float) -> void:
	if pstate == PS.FLY:
		vel.y += float(opts.get("gravity", 0.0)) * delta
		var step := vel * delta
		var nxt := position + step
		if _off_world(nxt):
			life = 0.0          # saiu pelo eixo de perigo
		elif _solid_at(nxt):
			_hit_wall(nxt)
		else:
			position = _level.wrap_pos(nxt) if _level else nxt
			travelled += step.length()
			var md := float(opts.get("max_dist", 0.0))
			if md > 0.0 and travelled >= md:
				pstate = PS.REST
				settled.emit()
	if pstate == PS.FLY and opts.has("trail"):
		_trail_t -= delta
		if _trail_t <= 0.0:
			_trail_t = 0.04
			CorePlayer.burst(get_parent(), position, opts.trail, 1, 6.0, 0.25, Vector2.ZERO)
	if opts.get("spin", false) and pstate == PS.FLY:
		_sprite.rotation += delta * 18.0
	elif pstate == PS.FLY and vel.length() > 0.1:
		_sprite.rotation = vel.angle()
	life -= delta
	_age += delta
	_tick_camo()
	# O host encerra; nos outros peers só some da tela até o aviso chegar
	if life <= 0.0:
		visible = false


func _off_world(p: Vector2) -> bool:
	if _level == null:
		return false
	var w: Vector2 = CoreLevel.WORLD_SIZE
	if _level.map_type == "h":
		return p.y < -4.0 or p.y > w.y + 4.0
	return p.x < -4.0 or p.x > w.x + 4.0


func _solid_at(p: Vector2) -> bool:
	if _level == null:
		return false
	var w: Vector2 = _level.wrap_pos(p)
	return _level.is_solid(int(floor(w.x / 8.0)), int(floor(w.y / 8.0)))


func _hit_wall(nxt: Vector2) -> void:
	if opts.get("stick", false):
		# Crava a meio caminho, encostado na parede
		position = position.lerp(nxt, 0.5)
		pstate = PS.STUCK
		life = maxf(life, float(opts.get("stuck_life", 8.0)))
		SfxBus.play("shuriken_stick")
		settled.emit()
	elif opts.get("rest", false):
		pstate = PS.REST
		settled.emit()
	else:
		life = 0.0


func is_flying() -> bool:
	return pstate == PS.FLY


func is_resting() -> bool:
	return pstate != PS.FLY


## Host → todos: corrige estado (crava/para/reflete).
func set_state(st: int, pos: Vector2, p_vel: Vector2) -> void:
	pstate = st
	position = pos
	vel = p_vel
	if st == PS.FLY:
		travelled = 0.0
	elif st == PS.STUCK:
		life = maxf(life, float(opts.get("stuck_life", 8.0)))


func reflect(new_owner: int, new_vel: Vector2) -> void:
	owner_id = new_owner
	vel = new_vel
	pstate = PS.FLY
	travelled = 0.0
	hits.clear()
	life = maxf(life, 1.5)
	visible = true
