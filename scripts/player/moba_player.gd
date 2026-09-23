extends ArenaTopdownPlayerBase
class_name MobaPlayer

## ATENCAO (headless): referencias a outro `class_name` vem de `preload`.
const ELEMENTS := preload("res://scripts/moba/elements.gd")
const SPELLS := preload("res://scripts/moba/spell_catalog.gd")
const GOLEMS := preload("res://scripts/moba/golem_catalog.gd")
const HANZI := preload("res://scripts/arena/hanzi_glyph.gd")
const GOLEM_SCENE := preload("res://scenes/units/golem.tscn")
const SPRITE_BANK := preload("res://scripts/arena/moba_sprite_bank.gd")

## MobaPlayer - o jogador do minigame CINCO ELEMENTOS (MOBA 2D topdown).
##
## Herda de `ArenaTopdownPlayerBase` tudo o que ja esta validado no projeto:
## movimento 8 direcoes sem gravidade, mira (mouse/gamepad), dash, Punch, Guard e
## o Game Feel (squash & stretch, hit-stop local, shake, particulas).
##
## O que ESTE minigame acrescenta:
##   - AFINIDADE elemental: um dos 5 elementos e o seu. Define o golem que voce
##     invoca e a identidade visual. Estado replicado - todos veem.
##   - 5 ORBS: teclas 1..5 acumulam ate 2 orbs (a ORDEM nao importa).
##   - MAGIA: tecla Q conjura a magia da dupla selecionada (10 combinacoes).
##     Os nomes sao EMOCOES HUMANAS (Extase, Amargura, Furia, ...) e o glifo e a
##     forma que o jogador aprende a reconhecer.
##   - INVOCACAO: tecla F gasta essencia para invocar um golem do seu elemento -
##     o eixo "magia vs. invocacao" do modo.
##   - MANA, essencia (ouro), HP e armadura: os recursos que fazem o MOBA.
##
## LIMITACOES DE DESIGN DESTE MINIGAME (documentadas, Invariant I1):
##   - Punch e Guard continuam disponiveis.
##   - DASH E RESTRITO: cooldown 1.30 s (2x o padrao 0.65 s). A mobilidade e o
##     recurso da Agua e das magias de movimento; deixar o dash basico no padrao
##     tornaria as magias de reposicionamento irrelevantes.
##   - O dash e BLOQUEADO enquanto o jogador esta dentro do rio elemental
##     (`set_in_river`), reforcando "o rio restringe posicao".
##
## AUTORIDADE: movimento e client-autoritativo (como no resto do projeto).
## MANA, HP, morte, dano e invocacao sao arbitrados pelo `MobaMatchManager` -
## o cliente nunca decide que matou ninguem (Invariants N1/N2). Cada peer so
## altera o HP do PROPRIO no (is_multiplayer_authority).

## RECURSOS
const MAX_HP := 420.0
const MAX_MANA := 200.0
const MANA_REGEN := 8.0
const BASE_ARMOR := 4.0
## Dano magico base (o `power` das magias: doc secao 5.2 usa 40 de referencia).
const BASE_POWER := 40.0
const POWER_PER_LEVEL := 6.0        ## +6 por nivel de dao (doc secao 7)
## Essencia (ouro): passiva + por abate.
const ESSENCE_START := 60
const ESSENCE_PER_SECOND := 2.0
const ESSENCE_PER_GOLEM := 8
const ESSENCE_PER_PLAYER_KILL := 40
## Limite base de golems vivos por jogador.
const GOLEM_CAP := 3

## ORBS / CONJURACAO
## Janela para montar a dupla antes de expirar (evita "receita presa").
const ORB_HOLD_TIME := 6.0
const CAST_GLOBAL_CD := 0.35
const SUMMON_CD := 1.2

## DASH RESTRITO (ver docstring)
const MOBA_DASH_CD := 1.30

## ── ARTE (opt-in) ────────────────────────────────────────────────────────────
## `art_mode` troca o sprite procedural pela arte PICO-8 do Aseprite (avatar de
## 16px, 4 direções + ações). Sem arte, o comportamento antigo fica intacto.
var art_mode: bool = false
var art_scale: float = 1.0
var _art_avatar: Sprite2D = null
var _art_elapsed: float = 0.0

## TIME E AFINIDADE
## `team` e atribuido pelo `MobaMatchManager` (0 = time A, 1 = time B; no modo
## Todos contra Todos cada jogador tem o proprio time). Replicado.
var team: int = 0
## Elemento de afinidade: define o golem que voce invoca e a cor de identidade.
var affinity: String = "earth"
var level: int = 1

## Recursos (o servidor confirma; o cliente prediz o gasto para resposta < 100ms).
var hp: float = MAX_HP
var mana: float = MAX_MANA
var armor: float = BASE_ARMOR
var essence: int = ESSENCE_START

## Orbs selecionadas (ate 2). A ORDEM nao importa para a receita.
var orbs: Array[String] = []
var _orb_timer: float = 0.0
var _orb_cd: float = 0.0

## Cooldowns por magia.
var _spell_cd: Dictionary = {}
var _cast_cd: float = 0.0
var _summon_cd: float = 0.0

## Silencio (Melancolia) - proibe conjurar.
var silence_timer: float = 0.0
## Buffs ativos: id -> {"time": float, "data": Dictionary}
var buffs: Dictionary = {}
## Escudo de Inveja: absorcao restante e ratio de reflexo.
var shield_absorb: float = 0.0
var shield_reflect: float = 0.0
var shield_timer: float = 0.0
## Marca jin (Frieza).
var greed_mark_timer: float = 0.0
## Slow / root / haste.
var _slow_mult: float = 1.0
var _slow_timer: float = 0.0
var _root_timer: float = 0.0
var _haste_bonus: float = 0.0
var _haste_timer: float = 0.0
## Rio elemental.
var in_river: bool = false
var river_element: String = ""
## Aura de Ternura (segue o conjurador).
var _aura_timer: float = 0.0
var _aura_data: Dictionary = {}

## Replicacao de estado (a base ja cuida de guarding/facing/pole/swinging).
var _last_sync_affinity: String = ""
var _last_sync_orbs: String = ""

## Visuais
var _affinity_ring: Polygon2D
var _orb_dots: Array[Polygon2D] = []
var _glyph: Sprite2D
var _hp_bar: Polygon2D
var _hp_bg: Polygon2D
var _mana_bar: Polygon2D
var _river_aura: Polygon2D


func _ready() -> void:
	# Dash restrito deste minigame (documentado no docstring e no HUD).
	dash_cd_time = MOBA_DASH_CD
	super._ready()
	_build_moba_visual()
	_last_sync_affinity = affinity
	_last_sync_orbs = ""


# â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•
# REPLICACAO DE ESTADO (afinidade e orbs visiveis a todos os peers)
# â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•

func _replicated_state() -> Dictionary:
	var st := super._replicated_state()
	st["affinity"] = affinity
	st["orbs"] = "|".join(orbs)
	return st


## A base transmite (grd, face, pol, swg); aqui estendemos com um RPC proprio
## para afinidade/orbs, que sao o estado que o rival precisa ler para prever.
func _replicate_state() -> void:
	super._replicate_state()
	if not is_multiplayer_authority():
		return
	var orb_str := "|".join(orbs)
	if affinity == _last_sync_affinity and orb_str == _last_sync_orbs:
		return
	_last_sync_affinity = affinity
	_last_sync_orbs = orb_str
	if multiplayer.has_multiplayer_peer():
		_broadcast_moba_state.rpc(affinity, orb_str, team)


@rpc("any_peer", "call_remote", "reliable")
func _broadcast_moba_state(aff: String, orb_str: String, t: int) -> void:
	# Anti-cheat: so a autoridade deste no pode declarar a propria afinidade.
	var sid := multiplayer.get_remote_sender_id()
	if sid != 0 and sid != get_multiplayer_authority():
		return
	if is_multiplayer_authority():
		return
	affinity = aff
	team = t
	orbs.clear()
	if not orb_str.is_empty():
		for part in orb_str.split("|", false):
			if ELEMENTS.is_valid(part):
				orbs.append(part)


# â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•
# LOOP
# â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•

func _physics_process(delta: float) -> void:
	_tick_moba_timers(delta)
	super._physics_process(delta)
	_update_moba_visual()


func _tick_moba_timers(delta: float) -> void:
	mana = minf(MAX_MANA, mana + MANA_REGEN * delta)
	# Essencia passiva (o servidor reconcilia; aqui e so previsao local).
	if is_multiplayer_authority():
		essence += int(ESSENCE_PER_SECOND * delta)
	_cast_cd = maxf(_cast_cd - delta, 0.0)
	_summon_cd = maxf(_summon_cd - delta, 0.0)
	silence_timer = maxf(silence_timer - delta, 0.0)
	greed_mark_timer = maxf(greed_mark_timer - delta, 0.0)
	_haste_timer = maxf(_haste_timer - delta, 0.0)
	if _haste_timer <= 0.0:
		_haste_bonus = 0.0
	if _slow_timer > 0.0:
		_slow_timer -= delta
		if _slow_timer <= 0.0:
			_slow_mult = 1.0
	if _root_timer > 0.0:
		_root_timer -= delta
	if _orb_cd > 0.0:
		_orb_cd -= delta
	# Orbs expiram se o jogador nao fecha a receita.
	if not orbs.is_empty():
		_orb_timer -= delta
		if _orb_timer <= 0.0:
			orbs.clear()
	# Cooldowns de magia.
	for id: String in _spell_cd.keys():
		_spell_cd[id] = maxf(float(_spell_cd[id]) - delta, 0.0)
	# Escudo de Inveja.
	if shield_timer > 0.0:
		shield_timer -= delta
		if shield_timer <= 0.0:
			shield_absorb = 0.0
			shield_reflect = 0.0
	# Aura de Ternura.
	if _aura_timer > 0.0:
		_aura_timer -= delta
		_apply_aura_tick(delta)
	# Buffs.
	var expired: Array[String] = []
	for id: String in buffs.keys():
		var b: Dictionary = buffs[id]
		b["time"] = float(b.get("time", 0.0)) - delta
		if float(b["time"]) <= 0.0:
			expired.append(id)
	for id: String in expired:
		buffs.erase(id)


# â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•
# INPUT DOS ORBS E DA CONJURACAO
# â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•

func _unhandled_input(event: InputEvent) -> void:
	super._unhandled_input(event)
	if not is_multiplayer_authority():
		return
	# Orbs: teclas 1..5 (a ordem de escolha NAO importa).
	for i in ELEMENTS.ORDER.size():
		if event.is_action_pressed("orb_%d" % (i + 1)):
			_push_orb(ELEMENTS.ORDER[i])
			return
	if event.is_action_pressed("cast_spell"):
		try_cast()
		return
	if event.is_action_pressed("summon_golem"):
		try_summon()
		return


## Acumula uma orb. Regras: maximo 2; a mesma orb duas vezes nao forma magia,
## entao clicar de novo na primeira APAGA a selecao (cancela).
func _push_orb(element_id: String) -> void:
	if _orb_cd > 0.0:
		return
	if orbs.size() >= SPELLS.MAX_ORBS:
		# Receita cheia: o clique troca o conjunto pela nova orb "empurrando".
		orbs = [orbs[1], element_id]
	else:
		if orbs.has(element_id):
			orbs.erase(element_id)
			_orb_cd = 0.12
			SfxBus.play("guard")
			return
		orbs.append(element_id)
	_orb_timer = ORB_HOLD_TIME
	_orb_cd = 0.12
	SfxBus.play("seal")
	# A magia so sai no Q, dando tempo ao jogador de ver a receita no HUD.
	_refresh_moba_hud()


## A magia da dupla atual, ou {} se a dupla e invalida.
func current_spell() -> Dictionary:
	if orbs.size() < SPELLS.MAX_ORBS:
		return {}
	return SPELLS.get_spell_for(orbs[0], orbs[1])


## Estado da receita para o HUD (somente leitura). A UI chama isto.
func hud_orbs() -> Array:
	return orbs.duplicate()


func hud_cast_ready() -> bool:
	return can_cast()


## Atualiza o painel de receita do HUD imediatamente (resposta instantanea).
func _refresh_moba_hud() -> void:
	var hud := get_tree().get_first_node_in_group("hud")
	if hud and hud.has_method("update_spell_recipe"):
		hud.update_spell_recipe(orbs, current_spell(), can_cast())


func can_cast() -> bool:
	if silence_timer > 0.0 or _cast_cd > 0.0:
		return false
	var s := current_spell()
	if s.is_empty():
		return false
	var sid: String = s.get("id", "")
	if mana < _mana_cost(sid):
		return false
	return float(_spell_cd.get(sid, 0.0)) <= 0.0


## Custo de mana. A marca jin (Frieza) deixa magias mais caras contra o alvo.
func _mana_cost(spell_id: String) -> float:
	var s := SPELLS.get_spell(spell_id)
	var base := float(s.get("mana", 0.0))
	if greed_mark_timer > 0.0:
		base *= 1.5
	return base


func try_cast() -> bool:
	var s := current_spell()
	if s.is_empty():
		_flash_invalid_recipe()
		return false
	if not can_cast():
		return false
	var sid: String = s.get("id", "")
	# Predicao local para resposta imediata (o servidor reconcilia).
	mana -= _mana_cost(sid)
	_cast_cd = CAST_GLOBAL_CD
	_spell_cd[sid] = float(s.get("cooldown", 8.0))
	orbs.clear()
	TelemetryStats.begin("moba_cast")
	SfxBus.play("charge_shoot")
	TelemetryStats.mark("moba_cast")
	_resolve_spell(s)
	_report_cast(sid)
	return true


func _report_cast(sid: String) -> void:
	var mgr := get_tree().get_first_node_in_group("moba_manager")
	if mgr == null or not mgr.has_method("report_spell_cast"):
		return
	var dir := _aim_direction()
	if multiplayer.has_multiplayer_peer() and not multiplayer.is_server():
		mgr.report_spell_cast.rpc_id(1, get_multiplayer_authority(), sid, dir, global_position)
	else:
		mgr.report_spell_cast(get_multiplayer_authority(), sid, dir, global_position)


func _flash_invalid_recipe() -> void:
	# Aviso amarelo funcional + texto: nunca so cor (Invariant C3).
	if orbs.size() < SPELLS.MAX_ORBS:
		_announce_local("å¼ - Escolha 2 orbs (1..5)")
	else:
		_announce_local("å¼ - Duas orbs iguais nao formam magia")
	SfxBus.play("guard")


## Invocacao de golem: gasta essencia, respeita o cap e manda para o servidor.
func try_summon() -> bool:
	if _summon_cd > 0.0 or silence_timer > 0.0:
		return false
	# O golem invocado e do elemento de AFINIDADE (o eixo de build do jogador).
	var cost := GOLEMS.cost(affinity)
	if essence < cost:
		_announce_local("ä»¤ - Essencia insuficiente (%d)" % cost)
		return false
	if _count_my_golems() >= GOLEM_CAP:
		_announce_local("ä»¤ - Limite de golems atingido")
		return false
	essence -= cost
	_summon_cd = SUMMON_CD
	SfxBus.play("seal")
	var mgr := get_tree().get_first_node_in_group("moba_manager")
	if mgr == null or not mgr.has_method("request_summon"):
		return false
	var pos := global_position + _aim_direction() * 34.0
	if multiplayer.has_multiplayer_peer() and not multiplayer.is_server():
		mgr.request_summon.rpc_id(1, get_multiplayer_authority(), affinity, pos)
	else:
		mgr.request_summon(get_multiplayer_authority(), affinity, pos)
	return true


func _count_my_golems() -> int:
	var n := 0
	for g: Node in get_tree().get_nodes_in_group("golem"):
		if int(g.get("owner_id")) == get_multiplayer_authority():
			n += 1
	return n


# â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•
# RESOLUCAO DAS MAGIAS
# â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•
# Principio: o CLIENTE desenha e aplica os efeitos de estado (buff, zona, cura,
# empurrao), o SERVIDOR decide morte e dano letal. Mesmo padrao ja usado no
# projeto para punch/charge (efeito por RPC, estado replicado).

func _resolve_spell(s: Dictionary) -> void:
	var cast_type: int = int(s.get("cast_type", SPELLS.CastType.BURST))
	var values: Dictionary = s.get("values", {})
	match cast_type:
		SPELLS.CastType.BURST:
			_resolve_burst(s, values)
		SPELLS.CastType.ZONE:
			_resolve_zone(s, values)
		SPELLS.CastType.SELF:
			_resolve_self(s, values)
		SPELLS.CastType.PROJECTILE:
			_resolve_projectile(s, values)
		SPELLS.CastType.SUMMON:
			_resolve_self(s, values)


func power() -> float:
	return BASE_POWER + POWER_PER_LEVEL * float(level - 1)


func _resolve_burst(s: Dictionary, v: Dictionary) -> void:
	var sid: String = s.get("id", "")
	var dir := _aim_direction()
	var radius := float(v.get("radius", 50.0))
	var origin := global_position + dir * minf(float(s.get("range", 120.0)), 90.0)
	if not bool(s.get("aimed", true)):
		origin = global_position
	_broadcast_burst.rpc(sid, origin, radius, int(s.get("hitstop", 0.04) * 1000.0))


## Padrao do projeto: o EFEITO viaja por RPC e cada peer aplica no jogador local.
@rpc("any_peer", "call_local", "unreliable_ordered")
func _broadcast_burst(spell_id: String, origin: Vector2, radius: float, hitstop_ms: int) -> void:
	var sd := SPELLS.get_spell(spell_id)
	if sd.is_empty():
		return
	var v: Dictionary = sd.get("values", {})
	var el: String = SPELLS.primary_element(spell_id)
	var attacker := -1
	if multiplayer.has_multiplayer_peer():
		attacker = multiplayer.get_remote_sender_id()
	var dmg := power() * float(v.get("dmg_mult", 0.0))
	_burst_fx(origin, radius, ELEMENTS.color(el))
	SfxBus.play("explosion")
	for p: Node2D in get_tree().get_nodes_in_group("player"):
		if p == self or not p.is_multiplayer_authority():
			continue
		if p.global_position.distance_to(origin) > radius:
			continue
		_apply_spell_hit_on_player(p, v, el, dmg, origin, attacker)
	for g: Node2D in get_tree().get_nodes_in_group("golem"):
		if g.global_position.distance_to(origin) > radius:
			continue
		if g.has_method("take_elemental_damage"):
			g.take_elemental_damage(dmg, el, get_multiplayer_authority(),
				float(v.get("armor_pierce", 0.0)))
		_apply_spell_cc_on_golem(g, v)
	# Auto-haste (Melancolia: o vapor acelera quem conjurou).
	if float(v.get("self_haste", 0.0)) > 0.0:
		_haste_bonus = float(v["self_haste"])
		_haste_timer = float(v.get("self_haste_time", 1.5))
	if hitstop_ms >= 60:
		_hit_stop(0.06)


func _apply_spell_hit_on_player(p: Node2D, v: Dictionary, el: String,
		dmg: float, origin: Vector2, attacker: int) -> void:
	var push := float(v.get("knockback", 0.0))
	if push > 0.0:
		var dir := p.global_position - origin
		if dir.length_squared() < 1.0:
			dir = Vector2.RIGHT
		p.velocity += dir.normalized() * push
		p.last_attacker_id = attacker
	if bool(v.get("has_silence", false)) and p.has_method("apply_silence"):
		p.apply_silence(float(v.get("silence_time", 1.5)))
	if float(v.get("slow", 0.0)) > 0.0 and p.has_method("apply_slow"):
		p.apply_slow(float(v["slow"]), 2.0)
	if float(v.get("root_time", 0.0)) > 0.0 and p.has_method("apply_root"):
		p.apply_root(minf(float(v["root_time"]), 1.5))  # teto de CC em jogador
	if bool(v.get("strips_buffs", false)) and p.has_method("strip_buffs"):
		p.strip_buffs()
	if bool(v.get("greed_mark", false)) and p.has_method("apply_greed_mark"):
		p.apply_greed_mark(float(v.get("greed_mark_time", 4.0)))
	if float(v.get("armor_break", 0.0)) > 0.0 and p.has_method("apply_armor_break"):
		p.apply_armor_break(float(v["armor_break"]), float(v.get("armor_break_time", 3.0)))
	if dmg > 0.0 and p.has_method("take_elemental_damage"):
		p.take_elemental_damage(dmg, el, attacker)


func _apply_spell_cc_on_golem(g: Node2D, v: Dictionary) -> void:
	if float(v.get("slow", 0.0)) > 0.0 and g.has_method("apply_slow"):
		g.apply_slow(float(v["slow"]), 2.0)
	if float(v.get("root_time", 0.0)) > 0.0 and g.has_method("apply_root"):
		# Golems podem receber CC mais longo (nao tem input para frustrar).
		g.apply_root(float(v["root_time"]))


func _resolve_zone(s: Dictionary, v: Dictionary) -> void:
	var dir := _aim_direction()
	var origin := global_position + dir * minf(float(s.get("range", 160.0)), 160.0)
	_spawn_zone.rpc(s.get("id", ""), origin, get_multiplayer_authority())


@rpc("any_peer", "call_local", "reliable")
func _spawn_zone(spell_id: String, origin: Vector2, owner_id: int) -> void:
	var sd := SPELLS.get_spell(spell_id)
	if sd.is_empty():
		return
	var v: Dictionary = sd.get("values", {})
	var el: String = SPELLS.primary_element(spell_id)
	var zone_script := load("res://scripts/moba/spell_zone.gd")
	if zone_script == null:
		return
	var zone := Node2D.new()
	zone.set_script(zone_script)
	zone.set("spell_id", spell_id)
	zone.set("element", el)
	zone.set("radius", float(v.get("radius", 60.0)))
	zone.set("duration", float(v.get("duration", 4.0)))
	zone.set("tick_time", float(v.get("tick", 0.4)))
	zone.set("dps", power() * float(v.get("dmg_mult", 0.0)))
	zone.set("owner_id", owner_id)
	zone.set("owner_team", team)
	zone.set("slow", float(v.get("slow", 0.0)))
	zone.set("root_time", float(v.get("root_time", 0.0)))
	zone.set("blocks_dash", bool(v.get("blocks_dash", false)))
	zone.set("ash_core", bool(v.get("ash_core", false)))
	zone.set("structure_bonus", float(v.get("structure_bonus", 0.0)))
	get_tree().current_scene.add_child(zone)
	zone.global_position = origin
	SfxBus.play("charge_shoot")


func _resolve_self(s: Dictionary, _v: Dictionary) -> void:
	_apply_self_buff.rpc(s.get("id", ""), get_multiplayer_authority())


@rpc("any_peer", "call_local", "reliable")
func _apply_self_buff(spell_id: String, owner_id: int) -> void:
	var sd := SPELLS.get_spell(spell_id)
	if sd.is_empty():
		return
	var v: Dictionary = sd.get("values", {})
	for p: Node2D in get_tree().get_nodes_in_group("player"):
		if p.get_multiplayer_authority() != owner_id:
			continue
		if not p.has_method("receive_buff"):
			continue
		p.receive_buff(spell_id, v)
		SfxBus.play("seal")
		return


## Aplica um buff em si mesmo (chamado por RPC).
func receive_buff(spell_id: String, v: Dictionary) -> void:
	var dur := float(v.get("duration", 4.0))
	buffs[spell_id] = {"time": dur, "data": v.duplicate()}
	match spell_id:
		"earth_metal":  # Inveja - escudo que reflete
			shield_absorb = power() * float(v.get("absorb_mult", 1.8))
			shield_reflect = float(v.get("reflect_ratio", 0.6))
			shield_timer = dur
		"water_wood":  # Esperanca - sustain
			_apply_regen(dur, power() * float(v.get("regen_mult", 0.45)))
			_haste_bonus = float(v.get("haste", 0.2))
			_haste_timer = dur
		"earth_wood":  # Ternura - aura que segue o conjurador
			_aura_timer = dur
			_aura_data = v.duplicate()
		"metal_wood":  # Nostalgia - avanco ininterrupto
			_apply_self_haste(float(v.get("duration", 0.22)))
	_flash_buff(spell_id)


## Cura ao longo do tempo. `per_second` e a taxa (Esperanca = 18/s por 5 s).
func _apply_regen(duration: float, per_second: float) -> void:
	var t := create_tween()
	t.tween_method(func(_x: float) -> void:
		heal(per_second * get_process_delta_time()), 0.0, 1.0, duration)


## Mobilidade que ignora slow (Nostalgia): surto de velocidade via modificador.
func _apply_self_haste(duration: float) -> void:
	_slow_mult = 1.0
	_slow_timer = 0.0
	_haste_bonus = maxf(_haste_bonus, 1.40)
	_haste_timer = maxf(_haste_timer, duration)


func _apply_aura_tick(delta: float) -> void:
	# Aura de Ternura: fortalece golems aliados dentro do raio.
	var radius := float(_aura_data.get("radius", 180.0))
	var regen := float(_aura_data.get("golem_regen", 0.0))
	if regen <= 0.0:
		return
	for g: Node2D in get_tree().get_nodes_in_group("golem"):
		if int(g.get("team")) != team:
			continue
		if g.global_position.distance_to(global_position) > radius:
			continue
		if g.has_method("heal"):
			g.heal(float(g.get("max_hp")) * regen * delta)


func _resolve_projectile(s: Dictionary, v: Dictionary) -> void:
	var proj_script := load("res://scripts/moba/spell_projectile.gd")
	if proj_script == null:
		return
	var proj := Node2D.new()
	proj.set_script(proj_script)
	proj.set("spell_id", s.get("id", ""))
	proj.set("element", SPELLS.primary_element(s.get("id", "")))
	proj.set("direction", _aim_direction())
	proj.set("speed", float(v.get("speed", 400.0)))
	proj.set("max_range", float(v.get("max_range", 260.0)))
	proj.set("damage", power() * float(v.get("dmg_mult", 0.0)))
	proj.set("slow", float(v.get("slow", 0.0)))
	proj.set("root_time", float(v.get("root_time", 0.0)))
	proj.set("pierce", bool(v.get("pierce", false)))
	proj.set("pulls_to_caster", bool(v.get("pulls_to_caster", false)))
	proj.set("pull_distance", float(v.get("pull_distance", 0.0)))
	proj.set("owner_id", get_multiplayer_authority())
	proj.set("owner_team", team)
	proj.set("caster", self)
	get_tree().current_scene.add_child(proj)
	proj.global_position = global_position + _aim_direction() * 12.0


# â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•
# RECEBER DANO E ESTADOS
# â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•

## Dano elemental com a matriz sheng/ke e as defesas ativas.
## So a AUTORIDADE deste no (o dono) altera o HP; os outros peers apenas veem o
## efeito. O dono reporta o dano ao servidor, que arbitra morte/abate.
func take_elemental_damage(amount: float, atk_element: String, attacker_id: int = -1) -> float:
	if not is_multiplayer_authority():
		return 0.0
	if hp <= 0.0:
		return 0.0
	var mult := 1.0
	if not atk_element.is_empty():
		mult = ELEMENTS.damage_multiplier(atk_element, affinity, "")
	var final := amount * mult
	# Armadura mitiga (magias com armor_pierce ignoram; a mitigacao e limitada).
	var mitigated := final * (1.0 - clampf(armor / (armor + 40.0), 0.0, 0.75))
	# Escudo de Inveja absorve e REFLETE.
	if shield_absorb > 0.0:
		var absorbed := minf(shield_absorb, mitigated)
		shield_absorb -= absorbed
		mitigated -= absorbed
		if shield_reflect > 0.0 and attacker_id != -1:
			_reflect_damage(attacker_id, absorbed * shield_reflect)
		if shield_absorb <= 0.0:
			shield_timer = 0.0
	hp = maxf(0.0, hp - mitigated)
	if mitigated > 0.0:
		play_hurt_feedback_2d(Vector2.ZERO)
		_report_damage(mitigated, attacker_id, atk_element)
	if hp <= 0.0:
		_die(attacker_id)
	return mitigated


func apply_damage(amount: float, attacker_id: int = -1) -> float:
	return take_elemental_damage(amount, "", attacker_id)


## Devolve o dano ao atacante (Inveja). O servidor repassa o pedido.
func _reflect_damage(attacker_id: int, amount: float) -> void:
	var mgr := get_tree().get_first_node_in_group("moba_manager")
	if mgr == null or not mgr.has_method("request_reflect"):
		return
	if multiplayer.has_multiplayer_peer() and not multiplayer.is_server():
		mgr.request_reflect.rpc_id(1, get_multiplayer_authority(), attacker_id, amount)
	else:
		mgr.request_reflect(get_multiplayer_authority(), attacker_id, amount)


func _report_damage(amount: float, attacker_id: int, atk_element: String) -> void:
	var mgr := get_tree().get_first_node_in_group("moba_manager")
	if mgr == null or not mgr.has_method("report_player_damage"):
		return
	if multiplayer.has_multiplayer_peer() and not multiplayer.is_server():
		mgr.report_player_damage.rpc_id(1, get_multiplayer_authority(), amount,
			attacker_id, atk_element)
	else:
		mgr.report_player_damage(get_multiplayer_authority(), amount, attacker_id, atk_element)


func _die(killer_id: int) -> void:
	play_death_flash()
	var mgr := get_tree().get_first_node_in_group("moba_manager")
	if mgr == null or not mgr.has_method("report_player_death"):
		return
	if multiplayer.has_multiplayer_peer() and not multiplayer.is_server():
		mgr.report_player_death.rpc_id(1, get_multiplayer_authority(), killer_id)
	else:
		mgr.report_player_death(get_multiplayer_authority(), killer_id)


func heal(amount: float) -> void:
	if not is_multiplayer_authority():
		return
	hp = minf(MAX_HP, hp + amount)


func apply_slow(factor: float, duration: float) -> void:
	_slow_mult = clampf(1.0 - factor, 0.15, 1.0)
	_slow_timer = duration


func apply_root(duration: float) -> void:
	_root_timer = maxf(_root_timer, duration)


func apply_silence(duration: float) -> void:
	silence_timer = maxf(silence_timer, duration)
	if is_multiplayer_authority():
		_announce_local("æ‚² - Silenciado!")


func strip_buffs() -> void:
	buffs.clear()
	_haste_bonus = 0.0
	_haste_timer = 0.0
	shield_absorb = 0.0
	shield_reflect = 0.0
	shield_timer = 0.0
	_aura_timer = 0.0


func apply_armor_break(amount: float, duration: float) -> void:
	var before := armor
	armor = maxf(0.0, armor - amount)
	var t := create_tween()
	t.tween_interval(duration)
	t.tween_callback(func() -> void: armor = minf(BASE_ARMOR, armor + (before - armor)))


func apply_greed_mark(duration: float) -> void:
	greed_mark_timer = maxf(greed_mark_timer, duration)


## Dano do rio (fracao do HP maximo por segundo). O rio nega, nao executa.
func apply_river_damage(ratio_per_second: float, _element: String) -> void:
	if not is_multiplayer_authority() or hp <= 0.0:
		return
	hp = maxf(0.0, hp - MAX_HP * ratio_per_second)
	if hp <= 0.0:
		_die(-1)


func set_in_river(value: bool, element: String) -> void:
	in_river = value
	river_element = element


## Puxao (Nostalgia): move o alvo na direcao do conjurador, limitado pela
## distancia. Nao e teleporte e e cancelavel por Guard (doc secao 5.2).
func pull_toward(target_pos: Vector2, distance: float) -> void:
	if guarding:
		return
	var to := target_pos - global_position
	if to.length_squared() < 1.0:
		return
	var t := create_tween()
	t.tween_property(self, "global_position",
		global_position + to.normalized() * minf(distance, to.length()), 0.35) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


## Buff concedido pelo power-up do rio (12 s, doc secao 6).
func grant_elemental_powerup(element: String, duration: float) -> void:
	buffs["river_%s" % element] = {"time": duration, "data": {"element": element}}
	match element:
		"wood":   # Seiva Viva
			_apply_regen(duration, MAX_HP * 0.02)
		"earth":  # Pele de Barro
			armor = BASE_ARMOR + 50.0
		"water":  # Correnteza
			_haste_bonus = 0.30
			_haste_timer = duration
	_play_buff_fx(element)
	if is_multiplayer_authority():
		_announce_local("æ²³ - %s" % ELEMENTS.display_name(element).to_upper())


# â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•
# MOVIMENTO (restricoes do modo)
# â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•

func _move(delta: float) -> void:
	# Root (Apego / Nostalgia): nao anda, mas ainda pode atacar e conjurar.
	if _root_timer > 0.0:
		velocity = velocity.move_toward(Vector2.ZERO, ACCEL * 2.0 * delta)
		return
	# O rio bloqueia o dash: a restricao de posicao da mecanica-assinatura.
	# Consumimos o input antes de a base ve-lo para que a restricao seja real.
	if in_river and Input.is_action_just_pressed("dash"):
		_announce_local("æ²³ - O rio impede o dash")
		SfxBus.play("guard")
	super._move(delta)
	# Slow e haste entram como modificador (o dash da base nao e afetado).
	if not _is_dashing:
		velocity *= _slow_mult * (1.0 + _haste_bonus)


# â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•
# GAME FEEL
# â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•

func play_death_flash() -> void:
	_squash(1.45, 0.55, 0.2)
	_spawn_burst_2d(global_position, Color(1.0, 0.95, 0.9, 0.9), 18, 0.4, 130.0)
	_shake_2d(0.5, 0.22)


func _play_buff_fx(element: String) -> void:
	_spawn_burst_2d(global_position, ELEMENTS.color(element), 14, 0.35, 90.0)


func _flash_buff(spell_id: String) -> void:
	var sd := SPELLS.get_spell(spell_id)
	if sd.is_empty():
		return
	var el: String = SPELLS.primary_element(spell_id)
	_spawn_burst_2d(global_position, ELEMENTS.color(el), 14, 0.35, 90.0)


func _burst_fx(origin: Vector2, radius: float, color: Color) -> void:
	_spawn_burst_2d(origin, color, 22, 0.4, 140.0)
	var ring := Polygon2D.new()
	ring.polygon = _circle_polygon(radius)
	ring.color = Color(color, 0.35)
	ring.position = origin
	get_tree().current_scene.add_child(ring)
	var t := create_tween()
	t.tween_property(ring, "scale", Vector2.ONE * 1.35, 0.28)
	t.parallel().tween_property(ring, "modulate:a", 0.0, 0.28)
	t.tween_callback(func() -> void: ring.queue_free())


func _announce_local(message: String) -> void:
	var hud := get_tree().get_first_node_in_group("hud")
	if hud and hud.has_method("show_event_announcement"):
		hud.show_event_announcement(message, 2.0)


# â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•
# VISUAL
# â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•

func _build_moba_visual() -> void:
	# Anel de afinidade (identidade; cor de elemento, nunca de funcao pura).
	_affinity_ring = Polygon2D.new()
	_affinity_ring.polygon = _circle_polygon(1.05)
	_affinity_ring.color = Color(ELEMENTS.color(affinity), 0.55)
	_visual.add_child(_affinity_ring)
	_visual.move_child(_affinity_ring, 0)

	# 5 marcadores de orb sobre a cabeca (a "receita" visivel para o rival).
	for i in ELEMENTS.ORDER.size():
		var dot := Polygon2D.new()
		dot.polygon = _circle_polygon(0.28)
		dot.position = Vector2(-2.2 + 1.1 * i, -5.6)
		dot.color = Color(ELEMENTS.color(ELEMENTS.ORDER[i]), 0.35)
		_visual.add_child(dot)
		_orb_dots.append(dot)

	# Hanzi da afinidade acima de tudo: forma + glifo + cor (Invariant C3).
	_glyph = Sprite2D.new()
	var tex: ImageTexture = HANZI.try_glyph_texture(ELEMENTS.hanzi(affinity), HANZI.SIZE_ORB)
	if tex != null:
		_glyph.texture = tex
	_glyph.self_modulate = ELEMENTS.color_deep(affinity)
	_glyph.position = Vector2(0, -7.4)
	_glyph.scale = Vector2(0.9, 0.9)
	_visual.add_child(_glyph)

	# Aura do rio (aparece quando dentro dele).
	_river_aura = Polygon2D.new()
	_river_aura.polygon = _circle_polygon(1.5)
	_river_aura.color = Color(1, 1, 1, 0.0)
	_river_aura.visible = false
	_visual.add_child(_river_aura)

	# Barras de vida e mana.
	_hp_bg = Polygon2D.new()
	_hp_bg.polygon = PackedVector2Array([
		Vector2(-4.4, -6.6), Vector2(4.4, -6.6), Vector2(4.4, -6.1), Vector2(-4.4, -6.1),
	])
	_hp_bg.color = Color(0.1, 0.1, 0.1, 0.7)
	_visual.add_child(_hp_bg)
	_hp_bar = Polygon2D.new()
	_hp_bar.polygon = _hp_bg.polygon
	_hp_bar.color = Color(0.86, 0.80, 0.62)
	_visual.add_child(_hp_bar)
	_mana_bar = Polygon2D.new()
	_mana_bar.polygon = PackedVector2Array([
		Vector2(-4.4, -6.0), Vector2(4.4, -6.0), Vector2(4.4, -5.6), Vector2(-4.4, -5.6),
	])
	_mana_bar.color = Color(0.55, 0.72, 0.95)
	_visual.add_child(_mana_bar)
	# Arte PICO-8: por último, para sobrepor o sprite procedural e reposicionar
	# as barras/glifo acima do avatar de 16px.
	if art_mode:
		_apply_avatar_art()


## Troca o sprite procedural do corpo pela arte do Aseprite (avatar 16px).
## Se a arte não existir, não faz nada (o jogo segue com o procedural).
func _apply_avatar_art() -> void:
	var tex := SPRITE_BANK.avatar("down", 1)
	if tex == null:
		return
	if is_instance_valid(_body):
		# O Sprite2D procedural (capivara PICO-8) fica escondido: quem desenha
		# agora é o avatar do Aseprite.
		_body.visible = false
	_art_avatar = Sprite2D.new()
	_art_avatar.texture = tex
	_art_avatar.scale = Vector2(art_scale, art_scale)
	_art_avatar.position = Vector2(0, -8.0 * art_scale)
	_art_avatar.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_visual.add_child(_art_avatar)
	_reposition_art_hud()


## Reposiciona as leituras de HUD (barras, glifo, orbes) acima do avatar e do
## anel de afinidade, escalando pelo `art_scale`.
func _reposition_art_hud() -> void:
	var s := art_scale
	if is_instance_valid(_glyph):
		_glyph.position = Vector2(0, -13.0 * s)
		_glyph.scale = Vector2(0.9 * s, 0.9 * s)
	for i in _orb_dots.size():
		_orb_dots[i].position = Vector2((-2.2 + 1.1 * i) * s, -10.4 * s)
	if is_instance_valid(_hp_bg):
		_hp_bg.position = Vector2(0, -11.6 * s)
	if is_instance_valid(_hp_bar):
		_hp_bar.position = Vector2(0, -11.6 * s)
	if is_instance_valid(_mana_bar):
		_mana_bar.position = Vector2(0, -11.0 * s)
	if is_instance_valid(_affinity_ring):
		_affinity_ring.scale = Vector2(s, s)


## Escolhe o sprite do avatar conforme a mira, o movimento e as ações.
## Devolve o nó que deve ser desenhado (o avatar de arte, se houver).
func _update_avatar_art(delta: float) -> void:
	if _art_avatar == null or not is_instance_valid(_art_avatar):
		return
	_art_elapsed += delta
	var aim := _aim_direction()
	var dir := SPRITE_BANK.dir_from_vector(aim)

	# Ações têm prioridade sobre a caminhada (leitura de intenção).
	var action := ""
	if hp <= 0.0:
		action = "hurt"
	elif guarding:
		action = "guard"
	elif _punch_cd > PUNCH_COOLDOWN * 0.55:
		action = "punch"

	var tex: Texture2D = null
	if not action.is_empty():
		tex = SPRITE_BANK.avatar_action(action)
	else:
		# Caminhada: só alterna o frame se estiver realmente andando.
		var moving := velocity.length_squared() > 100.0
		var frame := 1
		if moving:
			frame = 1 if int(_art_elapsed * 7.0) % 2 == 0 else 2
		tex = SPRITE_BANK.avatar(dir, frame)
	if tex != null:
		_art_avatar.texture = tex
	_art_avatar.flip_h = SPRITE_BANK.needs_flip(dir, aim)
	# Squash & stretch: o corpo de arte herda o `_squash_scale` que a base anima.
	_art_avatar.scale = Vector2(art_scale, art_scale)


func _update_moba_visual() -> void:
	if not is_instance_valid(_affinity_ring):
		return
	_update_avatar_art(get_process_delta_time())
	_affinity_ring.color = Color(ELEMENTS.color(affinity), 0.55)
	if is_instance_valid(_glyph):
		_glyph.self_modulate = ELEMENTS.color_deep(affinity)
	# Marcadores de orb: acesos quando selecionados.
	for i in _orb_dots.size():
		var el := ELEMENTS.ORDER[i]
		var on := orbs.has(el)
		_orb_dots[i].color = Color(ELEMENTS.color(el), 1.0 if on else 0.30)
		_orb_dots[i].scale = Vector2.ONE * (1.35 if on else 1.0)
	# Barras proporcionais (a leitura principal de recurso).
	var hr := clampf(hp / MAX_HP, 0.0, 1.0)
	if is_instance_valid(_hp_bar):
		_hp_bar.scale = Vector2(hr, 1.0)
		_hp_bar.position = Vector2(-4.4 * (1.0 - hr), 0.0)
		_hp_bar.color = Color(1.0, 0.82, 0.25) if hr < 0.25 else Color(0.86, 0.80, 0.62)
	if is_instance_valid(_mana_bar):
		var mr := clampf(mana / MAX_MANA, 0.0, 1.0)
		_mana_bar.scale = Vector2(mr, 1.0)
		_mana_bar.position = Vector2(-4.4 * (1.0 - mr), 0.0)
	# Aura do rio e marcas de estado.
	if is_instance_valid(_river_aura):
		_river_aura.visible = in_river
		if in_river:
			_river_aura.color = Color(ELEMENTS.color(river_element), 0.35)
	if is_instance_valid(_body):
		var tint := Color.WHITE
		if silence_timer > 0.0:
			tint = Color(0.72, 0.78, 1.0)     # marca de silencio (æ‚²/å†·)
		if in_river:
			tint = tint.lerp(ELEMENTS.color(river_element), 0.45)
		_body.self_modulate = tint


func add_levels(n: int) -> void:
	level = mini(18, level + n)
