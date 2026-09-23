extends Node2D
class_name SpellZone

## ATENCAO (headless): referencias a outro `class_name` vem de `preload`.
const ELEMENTS := preload("res://scripts/moba/elements.gd")
const HANZI := preload("res://scripts/arena/hanzi_glyph.gd")

## SpellZone - uma ZONA persistente no chao criada por uma magia de 2 orbs.
##
## Serve a tres magias com papeis bem diferentes, e a diferenca esta nos DADOS
## (nao em codigo novo):
##   - `Amargura` (fogo+terra) : dps > 0, dot de area, deixa nucleo de Cinza
##   - `Apego`    (terra+agua) : dps = 0, slow + Enraizar + bloqueia dash
##   - nucleo de Cinza         : `heals_ally` = true, cura aliados
##
## O dano em JOGADOR e aplicado em quem tem autoridade local, que reporta ao
## servidor (mesmo padrao de RPC-efeito do projeto). O dano em GOLEM e resolvido
## no servidor pelo proprio golem (`take_elemental_damage`).
##
## Invariantes respeitadas: flash nunca 100% opaco (C5); a zona e sempre
## TELEGRAFADA com o glifo do elemento (C3) - o jogador sabe o que vai levar
## antes de levar.

var spell_id: String = ""
var element: String = "fire"
var radius: float = 60.0
var duration: float = 4.0
var tick_time: float = 0.4
var dps: float = 0.0
var owner_id: int = 0
var owner_team: int = 0
var slow: float = 0.0
var root_time: float = 0.0
var blocks_dash: bool = false
var heals_ally: bool = false
var ash_core: bool = false
var structure_bonus: float = 0.0

var _age: float = 0.0
var _tick: float = 0.0
var _rooted: Dictionary = {}       ## instance_id -> true (Enraizar uma vez/alvo)
var _visual: Polygon2D
var _ring: Polygon2D
var _glyph: Sprite2D


func _ready() -> void:
	add_to_group("spell_zone")
	z_index = -1
	_build_visual()


func _process(delta: float) -> void:
	_age += delta
	# Telegraph: a zona "acende" no primeiro 0.25 s (nunca ha dano sem aviso).
	var ramp := clampf(_age / 0.25, 0.0, 1.0)
	_update_visual(ramp)
	_apply_continuous()
	# Tick de dano/cura.
	_tick += delta
	if _tick >= tick_time:
		_tick = 0.0
		_apply_tick()
	if _age >= duration:
		_expire()


## Slow / Enraizar continuos (vale mesmo em zona sem dano - Apego).
func _apply_continuous() -> void:
	if slow <= 0.0 and root_time <= 0.0:
		return
	for p: Node2D in get_tree().get_nodes_in_group("player"):
		if _same_side(p):
			continue
		if p.global_position.distance_to(global_position) > radius:
			continue
		if slow > 0.0 and p.has_method("apply_slow"):
			p.apply_slow(slow, 0.3)   # renovado enquanto estiver dentro
		if root_time > 0.0 and not _rooted.has(p.get_instance_id()):
			_rooted[p.get_instance_id()] = true
			if p.has_method("apply_root"):
				# Teto de CC em JOGADOR: 1.5 s por aplicacao (doc secao 5.2).
				p.apply_root(minf(root_time, 1.5))


## Um tick de dano (inimigos) ou de cura (aliados).
func _apply_tick() -> void:
	if dps <= 0.0:
		return
	var dmg := dps * tick_time
	# Jogadores: so aplicamos em quem tem autoridade local (dono do no).
	for p: Node2D in get_tree().get_nodes_in_group("player"):
		if p.global_position.distance_to(global_position) > radius:
			continue
		if _same_side(p) != heals_ally:
			continue
		if heals_ally:
			if p.has_method("heal"):
				p.heal(dmg)
		elif p.is_multiplayer_authority() and p.has_method("take_elemental_damage"):
			p.take_elemental_damage(dmg, element, owner_id)
	# Golems: o dano elemental passa pela matriz sheng/ke e pelas imunidades -
	# e aqui que "nao jogue Fogo no Golem de Lava" vira realidade.
	for g: Node2D in get_tree().get_nodes_in_group("golem"):
		if g.global_position.distance_to(global_position) > radius:
			continue
		var g_allied: bool = int(g.get("team")) == owner_team
		if g_allied != heals_ally:
			continue
		if heals_ally:
			if g.has_method("heal"):
				# +50% de cura em golems aliados (doc secao 5.2, Esperanca).
				g.heal(dmg * 1.5)
		elif g.has_method("take_elemental_damage"):
			g.take_elemental_damage(dmg * (1.0 + structure_bonus), element, owner_id)


func _same_side(p: Node2D) -> bool:
	var pt_v = p.get("team")
	var pt: int = int(pt_v) if pt_v != null else -99
	return pt == owner_team


func _expire() -> void:
	# Nucleo de Cinza (Amargura, sheng G2): ao expirar, vira cura aliada.
	if ash_core and not heals_ally:
		_spawn_ash_core()
	queue_free()


func _spawn_ash_core() -> void:
	var core := Node2D.new()
	# Mesmo script: o nucleo de Cinza e uma SpellZone de CURA (heals_ally = true),
	# o que evita um caminho de codigo novo para uma variacao de dados.
	core.set_script(load("res://scripts/moba/spell_zone.gd"))
	core.set("spell_id", "ash_core")
	core.set("element", "earth")
	core.set("radius", radius * 0.66)
	core.set("duration", 12.0)
	core.set("tick_time", 0.5)
	# 8 de dps com heals_ally = 4 HP/s efetivos de cura.
	core.set("dps", 8.0)
	core.set("owner_id", owner_id)
	core.set("owner_team", owner_team)
	core.set("heals_ally", true)
	core.set("ash_core", false)
	get_parent().add_child(core)
	core.global_position = global_position


# ═══════════════════════════════════════════════════════════════════════════════
# VISUAL
# ═══════════════════════════════════════════════════════════════════════════════

func _build_visual() -> void:
	var col := ELEMENTS.color(element)
	_visual = Polygon2D.new()
	_visual.polygon = _disc(radius)
	_visual.color = Color(col, 0.22)
	add_child(_visual)

	_ring = Polygon2D.new()
	_ring.polygon = _disc(radius)
	_ring.color = Color(ELEMENTS.color_deep(element), 0.55)
	_ring.scale = Vector2(0.97, 0.97)
	add_child(_ring)

	# Borda serrilhada para zona de DANO, lisa para utilidade - a forma distingue
	# o efeito sem depender da cor (Invariant C3).
	if dps > 0.0 and not heals_ally:
		var spikes := Line2D.new()
		spikes.width = 1.5
		spikes.default_color = Color(ELEMENTS.color_deep(element), 0.85)
		var pts := PackedVector2Array()
		for i in 28:
			var a := TAU * i / 28.0
			var rr := radius * (0.94 if i % 2 == 0 else 1.04)
			pts.append(Vector2(cos(a), sin(a)) * rr)
		pts.append(pts[0])
		spikes.points = pts
		add_child(spikes)

	# Glifo do elemento no centro: o jogador le o que e a zona.
	_glyph = Sprite2D.new()
	var tex: ImageTexture = HANZI.try_glyph_texture(ELEMENTS.hanzi(element), HANZI.SIZE_ORB)
	if tex != null:
		_glyph.texture = tex
	_glyph.self_modulate = ELEMENTS.color_deep(element)
	_glyph.scale = Vector2(1.2, 1.2)
	_glyph.modulate.a = 0.7
	add_child(_glyph)


func _update_visual(ramp: float) -> void:
	if not is_instance_valid(_visual):
		return
	var col := ELEMENTS.color(element)
	# Nunca 100% opaco (Invariant C5): teto de 0.55.
	var fade := 1.0 - 0.5 * (_age / maxf(duration, 0.001))
	var a := minf(0.22 * ramp * fade, 0.55)
	_visual.color = Color(col, maxf(a, 0.08))
	if is_instance_valid(_ring):
		_ring.color = Color(ELEMENTS.color_deep(element), 0.35 + 0.2 * ramp)


func _disc(r: float, segments := 26) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in segments:
		var a := TAU * i / segments
		pts.append(Vector2(cos(a), sin(a)) * r)
	return pts
