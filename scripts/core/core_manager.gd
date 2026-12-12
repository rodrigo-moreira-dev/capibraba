extends Node
class_name CoreManager

## CoreManager - Regras do Núcleo Universal no HOST (docs/nucleo_universal.md).
##
## O host decide todo o combate. Os jogadores só pedem (`to_host`) e o host
## resolve tudo por UM caminho: `resolve_hit(vítima, golpe)`, que aplica as três
## classes de efeito (§3):
##   Dano      quebra o escudo (0,3 s de invulnerabilidade); sem escudo, mata
##   Empurrão  desloca (o RPC único de deslocamento: `_b_push`)
##   Controle  stun/congelar/imobilizar/lentidão + 1 s de imunidade a Controle
## Ordem: invulnerável → dash (i-frames) → janela de defesa → passivas da vítima
## → Guard (frente) → estilhaço (congelado + empurrão = Dano) → aplica → passivas
## do atacante.
##
## Também cuida de: meditação (3 s parado regeneram o escudo), perigo do mapa
## (Dano + rebote), morte súbita (meditação desliga e a faixa de perigo cresce),
## rodadas melhor-de-3 e integração com a Sessão (mesmo padrão do NinjaManager).

const RULES := preload("res://scripts/core/core_rules.gd")
const PLAYER := preload("res://scripts/core/core_player.gd")
const ART := preload("res://scripts/core/core_art.gd")
const PROJ := preload("res://scripts/core/core_projectile.gd")

## Scripts dos itens: id -> caminho (os 24 de docs/nucleo_universal.md §8).
const ITEM_SCRIPTS := {
	"armas_ninja":  "res://scripts/core/items/armas_ninja.gd",
	"botas_ninja":  "res://scripts/core/items/botas_ninja.gd",
	"jutsus_ninja": "res://scripts/core/items/jutsus_ninja.gd",
	"bola_de_fogo": "res://scripts/core/items/bola_de_fogo.gd",
	"selo":         "res://scripts/core/items/selo.gd",
	"espelho":      "res://scripts/core/items/espelho.gd",
	"martelo":      "res://scripts/core/items/martelo.gd",
	"brado":        "res://scripts/core/items/brado.gd",
	"couraca":      "res://scripts/core/items/couraca.gd",
	"luvas_impacto":   "res://scripts/core/items/luvas_impacto.gd",
	"botas_investida": "res://scripts/core/items/botas_investida.gd",
	"colar_furia":     "res://scripts/core/items/colar_furia.gd",
	"cetro_gelo":   "res://scripts/core/items/cetro_gelo.gd",
	"onda_choque":  "res://scripts/core/items/onda_choque.gd",
	"aura_lenta":   "res://scripts/core/items/aura_lenta.gd",
	"cajado_luz":   "res://scripts/core/items/cajado_luz.gd",
	"vinculo":      "res://scripts/core/items/vinculo.gd",
	"santuario":    "res://scripts/core/items/santuario.gd",
	"detonador":    "res://scripts/core/items/detonador.gd",
	"rede":         "res://scripts/core/items/rede.gd",
	"isca":         "res://scripts/core/items/isca.gd",
	"asas":         "res://scripts/core/items/asas.gd",
	"salto_duplo":  "res://scripts/core/items/salto_duplo.gd",
	"gancho":       "res://scripts/core/items/gancho.gd",
}

## Arquétipos jogáveis e seus itens padrão (fase N3 liga ao CharacterCatalog).
const DEFAULT_ROUNDS := 2

@export var player_scene: PackedScene
@export var min_players := 4    ## completa com bots até este número

@onready var _players_node: Node2D             = $"../Players"
@onready var _spawner:      MultiplayerSpawner = $"../MultiplayerSpawner"
@onready var _fx_node:      Node2D             = $"../Effects"
@onready var _level:        Node2D             = $".."

# ── Estado do host ─────────────────────────────────────────────────────────
var _bot_ids: Array[int] = []
var _alive := {}
var _shield := {}
var _invuln_until := {}
var _immune_until := {}     ## imunidade a Controle
var _ctl_until := {}
var _ctl_kind := {}
var _med_t := {}
var _med_grace := {}        ## Firmeza: tempo fora da meditação sem perder o progresso
var _last_hit := {}         ## pid -> [atacante, tempo]
var _hazard_cd := {}
var _windows := {}          ## pid -> {"item": id, "t0": float, "t1": float}
var _wins := {}
var _deaths := {}
var _kills := {}
var _round := 0
var _round_live := false
var _round_time := 0.0
var _hazard_grow_t := 0.0
var _match_over := false
var _target_wins := DEFAULT_ROUNDS
var _clock := 0.0           ## relógio de física do host (janelas, imunidades)

# ── Estado de todos os peers ─────────────────────────────────────────────────
var sudden_death := false
var hazard_extra := 0.0
var _projs := {}            ## id -> CoreProjectile (todos os peers)
var _proj_seq := 0


func _ready() -> void:
	add_to_group("core_manager")
	_fx_node.add_to_group("core_fx")
	GameSettings.selected_mode = "nucleo"
	if player_scene:
		_spawner.add_spawnable_scene(player_scene.resource_path)
	if not multiplayer.is_server():
		Session.report_scene_ready()
		return

	await Session.wait_scene_ready()
	_target_wins = MatchSettings.core_rounds_to_win if MatchSettings.core_rounds_to_win > 0 else DEFAULT_ROUNDS
	_setup_bots()
	for id: int in NetworkManager.players:
		if Session.is_spectator(id):
			continue
		_init_player(id)
		_spawn_player(id)
	NetworkManager.players_updated.connect(_on_players_updated)

	await get_tree().process_frame
	_all("_b_intro", [])
	_start_round()


## Script de um item (os jogadores criam os itens do loadout com isto).
func item_script(item_id: String) -> Script:
	var path: String = ITEM_SCRIPTS.get(item_id, "")
	return load(path) if not path.is_empty() else null


## Arquétipos com os 3 itens implementados (o lobby e os bots só usam estes).
static func playable_archetypes() -> Array:
	var out: Array = []
	for arch: String in CharacterCatalog.ORDER:
		var ok := true
		for it in CharacterCatalog.default_items_for(arch):
			ok = ok and ITEM_SCRIPTS.has(str(it))
		if ok:
			out.append(arch)
	return out


# ═══════════════════════════════════════════════════════════════════════════════
# SETUP / SPAWN
# ═══════════════════════════════════════════════════════════════════════════════

func _setup_bots() -> void:
	if NetworkManager.players.is_empty():
		NetworkManager.players[1] = NetworkManager.my_data.duplicate()
	for id: int in NetworkManager.players.keys():
		if NetworkManager.players[id].get("bot", false):
			NetworkManager.players.erase(id)
	var archs: Array = playable_archetypes()
	var next_id := 2
	while NetworkManager.players.size() < min_players:
		while NetworkManager.players.has(next_id):
			next_id += 1
		_bot_ids.append(next_id)
		var arch: String = archs[(next_id * 3 + randi() % archs.size()) % archs.size()]
		NetworkManager.players[next_id] = {
			"name": "Bot " + str(_bot_ids.size()),
			"color_index": (_bot_ids.size() + 1) % 6,
			"bot": true,
			"character": arch,
			"loadout": default_loadout(arch),
		}
		next_id += 1
	# Humanos sem arquétipo válido (rodando a cena direto): ninja
	for id: int in NetworkManager.players:
		var d: Dictionary = NetworkManager.players[id]
		if not archs.has(str(d.get("character", ""))):
			d["character"] = "ninja"
		if not d.has("loadout") or d.get("loadout") == null:
			d["loadout"] = default_loadout(str(d.character))
	if multiplayer.has_multiplayer_peer():
		NetworkManager._sync_players.rpc(NetworkManager.players)
	else:
		NetworkManager._sync_players(NetworkManager.players)


## Itens padrão de um arquétipo (N3 liga ao CharacterCatalog).
func default_loadout(arch: String) -> Array:
	return CharacterCatalog.default_items_for(arch)


func _init_player(id: int) -> void:
	_wins[id] = _wins.get(id, 0)
	_deaths[id] = _deaths.get(id, 0)
	_kills[id] = _kills.get(id, 0)
	_alive[id] = false


func _spawn_player(id: int) -> void:
	if player_scene == null:
		return
	var player := player_scene.instantiate()
	player.name = PLAYER.node_name(id, _bot_ids.has(id))
	player.position = _spawn_pos(id)
	Session.track_player(player)
	_players_node.add_child(player, true)


func _spawn_pos(id: int) -> Vector2:
	var ids: Array = NetworkManager.players.keys()
	ids.sort()
	var idx: int = maxi(0, ids.find(id))
	var pts: Array = _level.spawn_points
	return pts[idx % pts.size()]


func _on_players_updated() -> void:
	if not is_inside_tree() or not multiplayer.is_server():
		return
	for p in _players_node.get_children():
		if p is CorePlayer and not NetworkManager.players.has(p.player_index):
			_alive[p.player_index] = false
			p.queue_free()
			_check_round_end()
	for id: int in NetworkManager.players:
		if Session.is_spectator(id):
			continue
		if get_player_node(id) == null:
			_init_player(id)
			_spawn_player(id)
			_all("_b_kill_silent", [id])


func get_player_node(pid: int) -> CorePlayer:
	for p in _players_node.get_children():
		if p is CorePlayer and p.player_index == pid:
			return p
	return null


func players() -> Array:
	var out: Array = []
	for p in _players_node.get_children():
		if p is CorePlayer:
			out.append(p)
	return out


func is_alive(pid: int) -> bool:
	return _alive.get(pid, false)


func has_shield(pid: int) -> bool:
	return _shield.get(pid, false)


## Relógio do host em tempo de FÍSICA (não o relógio de parede): janelas de
## defesa, invulnerabilidade e imunidade andam junto com o movimento.
func now() -> float:
	return _clock


# ═══════════════════════════════════════════════════════════════════════════════
# RODADAS
# ═══════════════════════════════════════════════════════════════════════════════

func _start_round() -> void:
	_round += 1
	_round_time = 0.0
	_hazard_grow_t = 0.0
	sudden_death = false
	hazard_extra = 0.0
	_invuln_until.clear()
	_immune_until.clear()
	_ctl_until.clear()
	_ctl_kind.clear()
	_med_t.clear()
	_last_hit.clear()
	_hazard_cd.clear()
	_windows.clear()
	var spawns := {}
	for p in players():
		var id: int = p.player_index
		_init_player(id)
		_alive[id] = true
		_shield[id] = true
		spawns[id] = _spawn_pos(id)
		for it in p.items:
			it.host_round_start()
	_round_live = true
	_all("_b_round_start", [_round, spawns])
	_sync_score()


func _check_round_end() -> void:
	if not _round_live:
		return
	var alive_ids: Array[int] = []
	for id: int in _alive:
		if _alive[id]:
			alive_ids.append(id)
	if alive_ids.size() > 1:
		return
	_round_live = false
	await get_tree().create_timer(RULES.ROUND_END_DELAY).timeout
	if not is_inside_tree():
		return
	var winner := -1
	for id: int in _alive:
		if _alive[id]:
			winner = id
	if winner != -1:
		_wins[winner] = _wins.get(winner, 0) + 1
	_sync_score()
	if winner != -1 and _wins[winner] >= _target_wins:
		_match_over = true
		Session.record_result(winner, _kills)
		_all("_b_match_end", [winner])
		return
	_all("_b_round_end", [winner, _round])
	await get_tree().create_timer(RULES.ROUND_GAP).timeout
	if is_inside_tree() and not _match_over:
		_start_round()


# ═══════════════════════════════════════════════════════════════════════════════
# LOOP DO HOST: meditação, perigo, morte súbita, itens
# ═══════════════════════════════════════════════════════════════════════════════

func _physics_process(delta: float) -> void:
	_clock += delta
	if not multiplayer.is_server() or not _round_live:
		return
	_round_time += delta
	_tick_sudden_death(delta)
	var t := now()
	_tick_projectiles()
	for p in players():
		var id: int = p.player_index
		if not _alive.get(id, false):
			continue
		_tick_meditation(p, delta)
		_tick_hazard(p, t)
		for it in p.items:
			it.host_tick(delta)


func _tick_sudden_death(delta: float) -> void:
	var sd_time: float = MatchSettings.core_sudden_death_time
	if not sudden_death and sd_time > 0.0 and _round_time >= sd_time:
		sudden_death = true
		_med_t.clear()
		_all("_b_sudden_death", [])
	if not sudden_death:
		return
	_hazard_grow_t += delta
	if _hazard_grow_t >= RULES.HAZARD_GROW_EVERY:
		_hazard_grow_t = 0.0
		var nxt := minf(hazard_extra + RULES.TILE, _level.hazard_max_extra())
		if nxt != hazard_extra:
			_all("_b_hazard", [nxt])


func _tick_meditation(p: CorePlayer, delta: float) -> void:
	var id := p.player_index
	if _shield.get(id, true) or sudden_death:
		_med_t[id] = 0.0
		return
	if not p.meditating:
		# Firmeza (Brado): empurrão e Controle só pausam; só Dano zera (resolve_hit)
		if _is_firm(p) and _med_t.get(id, 0.0) > 0.0 and _med_grace.get(id, 0.0) < 1.0:
			_med_grace[id] = _med_grace.get(id, 0.0) + delta
			return
		_med_t[id] = 0.0
		return
	_med_grace[id] = 0.0
	_med_t[id] = _med_t.get(id, 0.0) + delta
	if _med_t[id] >= meditate_time_for(p):
		_med_t[id] = 0.0
		restore_shield(id, "meditate")


## Tempo de meditação de um jogador (o Refúgio do Santuário encurta).
func meditate_time_for(p: CorePlayer) -> float:
	var t := RULES.MEDITATE_TIME
	for q in players():
		for it in q.items:
			if it.has_method("meditate_time_for"):
				t = minf(t, it.meditate_time_for(p))
	return t


func _is_firm(p: CorePlayer) -> bool:
	for it in p.items:
		if it.has_method("firm_meditation") and it.firm_meditation():
			return true
	return false


## Progresso da meditação no host (0..1), para testes e HUD.
func meditate_progress(pid: int) -> float:
	var p := get_player_node(pid)
	return clampf(_med_t.get(pid, 0.0) / meditate_time_for(p), 0.0, 1.0) if p else 0.0


## Restaura o escudo (meditação, Raio do Cajado, Brado...).
func restore_shield(pid: int, source: String) -> void:
	if not _alive.get(pid, false) or _shield.get(pid, false):
		return
	_shield[pid] = true
	_all("_b_shield", [pid, true, false, source])
	var p := get_player_node(pid)
	if p:
		for q in players():
			for it in q.items:
				if it.has_method("host_shield_restored"):
					it.host_shield_restored(pid, source)


func _tick_hazard(p: CorePlayer, t: float) -> void:
	var id := p.player_index
	if not _level.in_hazard(p.global_position):
		return
	if _hazard_cd.get(id, 0.0) > t:
		return
	_hazard_cd[id] = t + RULES.HAZARD_CD
	var n: Vector2 = _level.hazard_normal(p.global_position)
	# O rebote sempre acontece (mesmo invulnerável); o Dano segue as regras.
	_all("_b_push", [id, n * RULES.HAZARD_REBOUND])
	var credit := -1
	var lh: Array = _last_hit.get(id, [])
	if lh.size() == 2 and t - float(lh[1]) <= RULES.HAZARD_CREDIT:
		credit = lh[0]
	resolve_hit(id, RULES.hit({
		"dano": true, "source": "hazard", "attacker": credit,
		"origin": p.global_position - n * 10.0,
	}))
	_all("_b_fx_hazard", [p.global_position, n])


# ═══════════════════════════════════════════════════════════════════════════════
# RESOLUÇÃO ÚNICA (host)
# ═══════════════════════════════════════════════════════════════════════════════

## Aplica um golpe à vítima. Devolve o que aconteceu:
## "ignored" (morta/fora de rodada) · "invuln" · "dodged" (dash) · "windowed"
## (janela de defesa anulou) · "blocked" (Guard) · "broke" · "killed" · "hit"
## (só empurrão/Controle).
func resolve_hit(victim: int, hit: Dictionary) -> String:
	if not _round_live or not _alive.get(victim, false):
		return "ignored"
	var v := get_player_node(victim)
	if v == null:
		return "ignored"
	var t := now()
	var hazard: bool = hit.source == "hazard"
	if _invuln_until.get(victim, 0.0) > t:
		return "invuln"
	if v.is_dashing() and not hazard:
		return "dodged"

	# Janela de defesa (item de Defesa da vítima)
	if not hazard and _windows.has(victim):
		var w: Dictionary = _windows[victim]
		if t >= w.t0 and t <= w.t1:
			var it = v.get_item(w.item)
			if it and it.host_window_hit(hit):
				_windows.erase(victim)
				return "windowed"

	for it in v.items:
		it.host_incoming(hit)

	var result := "hit"
	var push: Vector2 = hit.push

	# Guard: bloqueia Dano de frente; o empurrão passa reduzido
	if v.guarding and not hazard and v.is_front(hit.origin):
		push *= 1.0 - v.guard_reduce()
		if hit.dano:
			hit.dano = false
			result = "blocked"
			_all("_b_guard_block", [victim, hit.origin])

	# Estilhaço: congelado que leva empurrão perde o escudo
	if _ctl_kind.get(victim, "") == "freeze" and _ctl_until.get(victim, 0.0) > t \
			and push.length() > 1.0:
		hit.dano = true
		_ctl_until[victim] = 0.0
		_ctl_kind[victim] = ""
		_all("_b_end_control", [victim, "shatter"])

	push *= float(v.stats.get("push_mult", 1.0))

	if hit.attacker != -1 and hit.attacker != victim:
		_last_hit[victim] = [hit.attacker, t]

	# Dano
	if hit.dano:
		_med_t[victim] = 0.0
		if _shield.get(victim, false):
			_shield[victim] = false
			_invuln_until[victim] = t + RULES.BREAK_INVULN
			result = "broke"
			_all("_b_shield", [victim, false, true, hit.source])
		else:
			_kill(victim, hit.attacker if not hazard else hit.attacker, push)
			result = "killed"

	if result != "killed":
		if push.length() > 0.5:
			_all("_b_push", [victim, push])
		if hit.ctl != "" and hit.ctl_t > 0.0:
			if _immune_until.get(victim, 0.0) <= t:
				if not _is_firm(v):
					_med_t[victim] = 0.0
				_ctl_until[victim] = t + hit.ctl_t
				_ctl_kind[victim] = hit.ctl
				_immune_until[victim] = t + hit.ctl_t + RULES.CONTROL_IMMUNITY
				_all("_b_control", [victim, hit.ctl, hit.ctl_t])

	var a := get_player_node(hit.attacker) if hit.attacker != -1 else null
	if a:
		for it in a.items:
			it.host_landed(victim, hit, result)
	return result


## Abre a janela de defesa de um item (gasta a carga mesmo errando: quem chama
## já descontou a carga).
func open_window(pid: int, item_id: String, duration: float) -> void:
	var t := now()
	_windows[pid] = {"item": item_id, "t0": t, "t1": t + duration}


func window_open(pid: int) -> bool:
	if not _windows.has(pid):
		return false
	var w: Dictionary = _windows[pid]
	return now() <= w.t1


func is_controlled(pid: int, kind := "") -> bool:
	if _ctl_until.get(pid, 0.0) <= now():
		return false
	return kind == "" or _ctl_kind.get(pid, "") == kind


func _kill(victim: int, attacker: int, dir: Vector2) -> void:
	if not _alive.get(victim, false):
		return
	_alive[victim] = false
	_deaths[victim] = _deaths.get(victim, 0) + 1
	if attacker != -1 and attacker != victim and _kills.has(attacker):
		_kills[attacker] += 1
	_windows.erase(victim)
	_all("_b_kill", [victim, attacker, dir])
	_sync_score()
	_check_round_end()


# ═══════════════════════════════════════════════════════════════════════════════
# PEDIDOS DOS JOGADORES (host)
# ═══════════════════════════════════════════════════════════════════════════════

func _valid_sender(pid: int) -> bool:
	var sid := multiplayer.get_remote_sender_id()
	var p := get_player_node(pid)
	if p == null:
		return false
	if sid != 0 and sid != p.get_multiplayer_authority():
		return false
	return _round_live and _alive.get(pid, false)


@rpc("any_peer", "call_remote", "reliable")
func request_punch(pid: int, dir: Vector2, charge: float) -> void:
	if not multiplayer.is_server() or not _valid_sender(pid):
		return
	var a := get_player_node(pid)
	dir = dir.normalized() if dir != Vector2.ZERO else Vector2(a.facing, 0)
	charge = clampf(charge, 0.0, 1.0)
	var strong := charge >= 1.0
	_all("_b_punch_fx", [pid, dir, strong])
	destroy_traps_near(a.global_position + dir * RULES.PUNCH_REACH, RULES.PUNCH_RADIUS, pid)
	var victim := find_target(pid, a.global_position + dir * RULES.PUNCH_REACH, RULES.PUNCH_RADIUS)
	if victim == -1:
		return
	var mag := lerpf(RULES.PUNCH_LIGHT, RULES.PUNCH_STRONG, charge)
	var push := dir * mag
	if dir.y >= -0.1:
		push.y += RULES.PUNCH_LIFT * (0.5 + charge * 0.5)
	var res := resolve_hit(victim, RULES.hit({
		"push": push, "ctl": "stun" if strong else "", "ctl_t": RULES.PUNCH_STUN if strong else 0.0,
		"origin": a.global_position, "attacker": pid, "source": "punch", "melee": true,
	}))
	if res == "hit" or res == "blocked":
		_all("_b_hitstop", [pid, victim, 0.04 if not strong else 0.07])


@rpc("any_peer", "call_remote", "reliable")
func request_stomp(pid: int, target: int) -> void:
	if not multiplayer.is_server() or not _valid_sender(pid):
		return
	var a := get_player_node(pid)
	var v := get_player_node(target)
	if a == null or v == null or not _alive.get(target, false):
		return
	var d := v.global_position - a.global_position
	if absf(d.x) > 10.0 or d.y < 2.0 or d.y > 14.0:
		return
	resolve_hit(target, RULES.hit({
		"ctl": "stun", "ctl_t": RULES.STOMP_STUN, "origin": a.global_position,
		"attacker": pid, "source": "stomp", "melee": true,
	}))


@rpc("any_peer", "call_remote", "reliable")
func request_item(pid: int, item_id: String, action: String, args: Array) -> void:
	if not multiplayer.is_server() or not _valid_sender(pid):
		return
	var p := get_player_node(pid)
	var it = p.get_item(item_id) if p else null
	if it == null:
		return
	it.host_request(action, args)


## Alvo corpo a corpo: o mais perto de `center` dentro de `radius` (sem o próprio).
func find_target(pid: int, center: Vector2, radius: float) -> int:
	var best := -1
	var best_d := INF
	for p in players():
		if p.player_index == pid or not _alive.get(p.player_index, false):
			continue
		var dd: float = p.global_position.distance_to(center)
		if dd <= radius and dd < best_d:
			best_d = dd
			best = p.player_index
	return best


## Todos os vivos dentro de `radius` de `center` (sem `except`).
func targets_in(center: Vector2, radius: float, except := -1) -> Array:
	var out: Array = []
	for p in players():
		if p.player_index == except or not _alive.get(p.player_index, false):
			continue
		if p.global_position.distance_to(center) <= radius:
			out.append(p.player_index)
	return out


# ═══════════════════════════════════════════════════════════════════════════════
# PROJÉTEIS (o host decide; todos os peers simulam)
# ═══════════════════════════════════════════════════════════════════════════════

## Host: cria um projétil de `owner` (item `item_id`). Devolve o id.
## `opts`: ver CoreProjectile. `opts.hit` = campos do golpe (RULES.hit).
func spawn_projectile(owner: int, item_id: String, pos: Vector2, vel: Vector2, opts: Dictionary) -> int:
	_proj_seq += 1
	_all("_b_proj_spawn", [_proj_seq, owner, item_id, pos, vel, opts])
	return _proj_seq


func get_projectile(id: int) -> Node:
	var p = _projs.get(id)
	return p if is_instance_valid(p) else null


## Projéteis vivos de um dono (e item).
func projectiles_of(owner: int, item_id := "") -> Array:
	var out: Array = []
	for p in _projs.values():
		if is_instance_valid(p) and p.owner_id == owner and (item_id == "" or p.item_id == item_id):
			out.append(p)
	return out


## Projéteis voando dentro de `radius` de `center` que não são de `except`.
func projectiles_near(center: Vector2, radius: float, except := -1) -> Array:
	var out: Array = []
	for p in _projs.values():
		if is_instance_valid(p) and p.is_flying() and p.owner_id != except \
				and p.position.distance_to(center) <= radius:
			out.append(p)
	return out


## Host: o projétil passa a ser de `new_owner` e volta (Espelho).
func reflect_projectile(id: int, new_owner: int) -> void:
	var p := get_projectile(id)
	if p == null:
		return
	_all("_b_proj_reflect", [id, new_owner, p.position, -p.vel * 1.15])


## Host: tira o projétil do jogo (`why`: "hit", "expire", "collect", "stop"...).
func end_projectile(id: int, why := "hit") -> void:
	var p := get_projectile(id)
	if p == null:
		_projs.erase(id)
		return
	var o := get_player_node(p.owner_id)
	var it = o.get_item(p.item_id) if o else null
	if it:
		it.host_projectile_end(p, why)
	_all("_b_proj_end", [id, why, p.position])


func _tick_projectiles() -> void:
	for id: int in _projs.keys():
		var p := get_projectile(id)
		if p == null:
			_projs.erase(id)
			continue
		if p.life <= 0.0:
			end_projectile(id, "expire")
		elif p.opts.get("trap", false):
			_proj_hits(id, p)
		elif p.is_flying():
			if not _proj_vs_traps(id, p):
				_proj_hits(id, p)
		elif p.opts.get("collect", false):
			_proj_collect(id, p)


func _proj_hits(id: int, p: Node) -> void:
	var r: float = float(p.opts.get("radius", 3.0)) + 4.0
	for v in players():
		var vid: int = v.player_index
		if vid == p.owner_id or not _alive.get(vid, false) or p.hits.has(vid):
			continue
		if v.global_position.distance_to(p.position) > r:
			continue
		var owner0: int = p.owner_id
		var hit := RULES.hit(p.opts.get("hit", {}).duplicate())
		hit.origin = p.position
		hit.attacker = owner0
		hit.source = p.item_id
		hit.projectile = true
		hit["proj"] = id
		var o := get_player_node(owner0)
		var it = o.get_item(p.item_id) if o else null
		var res: String = it.host_projectile_hit(p, vid, hit) if it else resolve_hit(vid, hit)
		# Refletido, parado ou encerrado durante a resolução: não mexe mais
		if not _projs.has(id) or p.owner_id != owner0 or (not p.is_flying() and not p.opts.get("trap", false)):
			return
		p.hits.append(vid)
		if res == "dodged" or res == "invuln" or res == "ignored":
			continue
		if res == "windowed" or p.hits.size() > int(p.opts.get("pierce", 0)):
			end_projectile(id, "hit")
			return


## Armadilhas (Rede, clone da Isca...) são destruídas por projéteis inimigos.
func _proj_vs_traps(id: int, p: Node) -> bool:
	for tid: int in _projs.keys():
		var tr := get_projectile(tid)
		if tr == null or not tr.opts.get("trap", false) or tr.owner_id == p.owner_id:
			continue
		if tr.position.distance_to(p.position) <= 6.0:
			tr.set_meta("destroyer", p.owner_id)
			end_projectile(tid, "destroyed")
			end_projectile(id, "hit")
			return true
	return false


## Host: golpes corpo a corpo destroem armadilhas de outros donos.
func destroy_traps_near(center: Vector2, radius: float, attacker: int) -> void:
	for tid: int in _projs.keys():
		var tr := get_projectile(tid)
		if tr and tr.opts.get("trap", false) and tr.owner_id != attacker \
				and tr.position.distance_to(center) <= radius + 3.0:
			tr.set_meta("destroyer", attacker)
			end_projectile(tid, "destroyed")


func _proj_collect(id: int, p: Node) -> void:
	for v in players():
		if not _alive.get(v.player_index, false):
			continue
		if v.global_position.distance_to(p.position) > 8.0:
			continue
		var it = v.get_item(p.item_id)
		if it and it.host_collect(p):
			end_projectile(id, "collect")
			return


@rpc("authority", "call_local", "reliable")
func _b_proj_spawn(id: int, owner: int, item_id: String, pos: Vector2, vel: Vector2, opts: Dictionary) -> void:
	var p := PROJ.new()
	p.setup(id, owner, item_id, pos, vel, opts)
	p.name = "Proj_%d" % id
	_fx_node.add_child(p)
	_projs[id] = p
	if multiplayer.is_server():
		p.settled.connect(_on_proj_settled.bind(id))
	var o := get_player_node(owner)
	var it = o.get_item(item_id) if o else null
	if it:
		it.on_projectile(p, "spawn")


func _on_proj_settled(id: int) -> void:
	var p := get_projectile(id)
	if p:
		_all("_b_proj_state", [id, p.pstate, p.position])


@rpc("authority", "call_local", "reliable")
func _b_proj_state(id: int, st: int, pos: Vector2) -> void:
	var p := get_projectile(id)
	if p and not multiplayer.is_server():
		p.set_state(st, pos, Vector2.ZERO)


@rpc("authority", "call_local", "reliable")
func _b_proj_reflect(id: int, new_owner: int, pos: Vector2, v: Vector2) -> void:
	var p := get_projectile(id)
	if p == null:
		return
	p.position = pos
	p.reflect(new_owner, v)
	SfxBus.play("reflect")
	PLAYER.burst(_fx_node, pos, Color(0.85, 0.9, 1.0), 8, 50.0, 0.2, Vector2.ZERO)


@rpc("authority", "call_local", "reliable")
func _b_proj_end(id: int, why: String, pos: Vector2) -> void:
	var p := get_projectile(id)
	_projs.erase(id)
	if p == null:
		return
	var o := get_player_node(p.owner_id)
	var it = o.get_item(p.item_id) if o else null
	if it:
		it.on_projectile(p, why)
	var col: Color = p.opts.get("color", Color.WHITE)
	match why:
		"hit", "expire":
			PLAYER.burst(_fx_node, pos, col, 6, 40.0, 0.2, Vector2.ZERO)
		"stop":
			PLAYER.burst(_fx_node, pos, col, 5, 20.0, 0.4, Vector2(0, 120))
		"destroyed":
			SfxBus.play("trap_break")
			PLAYER.burst(_fx_node, pos, col, 8, 35.0, 0.3, Vector2(0, 60))
		"collect":
			SfxBus.play("pickup")
	p.queue_free()


# ═══════════════════════════════════════════════════════════════════════════════
# EFEITOS GENÉRICOS DE ITEM (o host chama; todos os peers aplicam)
# ═══════════════════════════════════════════════════════════════════════════════

## Teleporta um jogador (Selo, Kawarimi, Elo...).
func teleport(pid: int, pos: Vector2) -> void:
	_all("_b_teleport", [pid, pos])


## Marca um jogador por `t` s: visível através da invisibilidade (Olho, Eco).
func mark(pid: int, t: float) -> void:
	_all("_b_mark", [pid, t])


@rpc("authority", "call_local", "reliable")
func _b_teleport(pid: int, pos: Vector2) -> void:
	var p := get_player_node(pid)
	if p == null:
		return
	PLAYER.burst(_fx_node, p.global_position, RULES.C_INFO, 8, 40.0, 0.25, Vector2.ZERO)
	p.apply_teleport(pos)
	PLAYER.burst(_fx_node, pos, RULES.C_INFO, 10, 50.0, 0.3, Vector2.ZERO)
	SfxBus.play("teleport")


@rpc("authority", "call_local", "reliable")
func _b_mark(pid: int, t: float) -> void:
	var p := get_player_node(pid)
	if p:
		p.marked_t = maxf(p.marked_t, t)


## Posição livre perto de `pos` para um teleporte (tenta alguns pixels acima).
func free_spot(pos: Vector2, fallback: Vector2) -> Vector2:
	for dy: float in [0.0, -4.0, -8.0, -12.0, 4.0]:
		var q: Vector2 = _level.wrap_pos(pos + Vector2(0, dy))
		if not _solid_box(q):
			return q
	return fallback


func _solid_box(c: Vector2) -> bool:
	for off: Vector2 in [Vector2(-3, -4), Vector2(3, -4), Vector2(-3, 3), Vector2(3, 3)]:
		var q: Vector2 = _level.wrap_pos(c + off)
		if _level.is_solid(int(floor(q.x / RULES.TILE)), int(floor(q.y / RULES.TILE))):
			return true
	return false


# ═══════════════════════════════════════════════════════════════════════════════
# BROADCASTS (rodam em todos os peers)
# ═══════════════════════════════════════════════════════════════════════════════

@rpc("authority", "call_local", "reliable")
func _b_intro() -> void:
	var hud := get_tree().get_first_node_in_group("hud")
	if hud == null:
		return
	if hud.has_method("show_mode_hint"):
		hud.show_mode_hint("J/K/L: itens  ·  U: punch (segure)  ·  I: guard  ·  Shift: dash (↓ no fim = slide)  ·  parado no chão: medita")
	if hud.has_method("show_event_announcement"):
		hud.show_event_announcement("NÚCLEO — 1 golpe quebra o escudo. Sem escudo, morre.", 3.0)


@rpc("authority", "call_local", "reliable")
func _b_round_start(round_no: int, spawns: Dictionary) -> void:
	sudden_death = false
	hazard_extra = 0.0
	if _level.has_method("set_hazard_extra"):
		_level.set_hazard_extra(0.0)
	for c in _fx_node.get_children():
		c.queue_free()
	_projs.clear()
	for p in players():
		if spawns.has(p.player_index):
			p.round_reset(spawns[p.player_index], RULES.ROUND_LOCK)
	var hud := get_tree().get_first_node_in_group("hud")
	if hud and hud.has_method("show_event_announcement"):
		hud.show_event_announcement("RODADA %d" % round_no, 1.2)
	SfxBus.play("round")


@rpc("authority", "call_local", "reliable")
func _b_round_end(winner: int, round_no: int) -> void:
	var hud := get_tree().get_first_node_in_group("hud")
	if hud == null or not hud.has_method("show_event_announcement"):
		return
	if winner == -1:
		hud.show_event_announcement("Rodada %d: empate!" % round_no, 2.0)
	else:
		var n: String = NetworkManager.players.get(winner, {}).get("name", "?")
		hud.show_event_announcement("Rodada %d: %s venceu!" % [round_no, n], 2.0)


@rpc("authority", "call_local", "reliable")
func _b_match_end(winner: int) -> void:
	var hud := get_tree().get_first_node_in_group("hud")
	if hud and hud.has_method("show_winner"):
		hud.show_winner(winner)
	SfxBus.play("round")
	await get_tree().create_timer(5.0).timeout
	if not is_inside_tree():
		return
	if Session.active:
		Session.return_to_lobby()
		return
	NetworkManager.disconnect_game()
	get_tree().change_scene_to_file("res://scenes/ui/main_menu.tscn")


@rpc("authority", "call_local", "reliable")
func _b_score(wins: Dictionary, deaths: Dictionary, kills: Dictionary, target: int) -> void:
	var hud := get_tree().get_first_node_in_group("hud")
	if hud == null:
		return
	if hud.has_method("update_round_wins"):
		hud.update_round_wins(wins, target)
	if hud.has_method("update_scoreboard"):
		hud.update_scoreboard(deaths, kills)


@rpc("authority", "call_local", "reliable")
func _b_push(pid: int, push: Vector2) -> void:
	var p := get_player_node(pid)
	if p:
		p.apply_push(push)


@rpc("authority", "call_local", "reliable")
func _b_control(pid: int, kind: String, duration: float) -> void:
	var p := get_player_node(pid)
	if p == null:
		return
	p.apply_control(kind, duration)
	if kind == "freeze":
		SfxBus.play("freeze")
		PLAYER.burst(_fx_node, p.global_position, Color(0.8, 0.95, 1.0), 8, 25.0, 0.3, Vector2.ZERO)
	elif kind == "stun":
		SfxBus.play("stun")
		PLAYER.burst(_fx_node, p.global_position + Vector2(0, -4), RULES.C_SPARK, 6, 30.0, 0.25, Vector2.ZERO)
	_shake(1.0, 0.12)


@rpc("authority", "call_local", "reliable")
func _b_end_control(pid: int, why: String) -> void:
	var p := get_player_node(pid)
	if p == null:
		return
	p.end_control()
	if why == "shatter":
		SfxBus.play("shatter")
		PLAYER.burst(_fx_node, p.global_position, Color(0.85, 0.95, 1.0), 12, 60.0, 0.3, Vector2(0, 80))


@rpc("authority", "call_local", "reliable")
func _b_shield(pid: int, value: bool, broke: bool, source: String) -> void:
	var p := get_player_node(pid)
	if p == null:
		return
	p.set_shield(value, broke)
	if broke:
		SfxBus.play("shield_break")
		PLAYER.burst(_fx_node, p.global_position, RULES.C_DEFENSE, 12, 60.0, 0.3, Vector2.ZERO)
		PLAYER.burst(_fx_node, p.global_position, RULES.C_SPARK, 6, 80.0, 0.15, Vector2.ZERO)
		p.freeze(0.05)
		_shake(1.5, 0.15)
	elif value:
		SfxBus.play("shield_up")
		PLAYER.burst(_fx_node, p.global_position, RULES.C_SUCCESS, 10, 35.0, 0.4, Vector2(0, -30))


@rpc("authority", "call_local", "reliable")
func _b_guard_block(pid: int, origin: Vector2) -> void:
	var p := get_player_node(pid)
	if p == null:
		return
	p.on_guard_block()
	SfxBus.play("guard_block")
	var mid := (p.global_position + origin) * 0.5
	PLAYER.burst(_fx_node, p.global_position.lerp(mid, 0.5), RULES.C_DEFENSE, 8, 50.0, 0.2, Vector2.ZERO)
	p.freeze(0.04)


@rpc("authority", "call_local", "reliable")
func _b_kill(victim: int, _attacker: int, dir: Vector2) -> void:
	var v := get_player_node(victim)
	if v == null:
		return
	var pos := v.global_position
	v.apply_kill()
	SfxBus.play("ninja_kill")
	PLAYER.burst(_fx_node, pos, v.body_color, 14, 70.0, 0.5, Vector2(0, 160))
	PLAYER.burst(_fx_node, pos, RULES.C_DANGER, 8, 50.0, 0.3, Vector2(0, 100))
	PLAYER.burst(_fx_node, pos + dir.normalized() * 3.0, RULES.C_SPARK, 6, 90.0, 0.15, Vector2.ZERO)
	_shake(2.0, 0.2)


@rpc("authority", "call_local", "reliable")
func _b_kill_silent(victim: int) -> void:
	var v := get_player_node(victim)
	if v:
		v.apply_kill()


@rpc("authority", "call_local", "reliable")
func _b_punch_fx(pid: int, dir: Vector2, strong: bool) -> void:
	var p := get_player_node(pid)
	if p == null:
		return
	var c := p.global_position + dir * RULES.PUNCH_REACH
	var col := RULES.C_POWER if strong else RULES.C_SPARK
	for i in (7 if strong else 4):
		var a := dir.angle() + deg_to_rad(-45.0 + i * (90.0 / (6 if strong else 3)))
		PLAYER.burst(_fx_node, c + Vector2(cos(a), sin(a)) * 3.0, col, 1, 25.0, 0.12, Vector2.ZERO)


@rpc("authority", "call_local", "reliable")
func _b_hitstop(a_id: int, v_id: int, t: float) -> void:
	for id in [a_id, v_id]:
		var p := get_player_node(id)
		if p:
			p.freeze(t)
	SfxBus.play("punch_hit")


@rpc("authority", "call_local", "reliable")
func _b_sudden_death() -> void:
	sudden_death = true
	var hud := get_tree().get_first_node_in_group("hud")
	if hud and hud.has_method("show_event_announcement"):
		hud.show_event_announcement("MORTE SÚBITA — sem meditação, o perigo avança!", 2.5)
	SfxBus.play("sudden_death")
	_shake(1.5, 0.3)


@rpc("authority", "call_local", "reliable")
func _b_hazard(extra: float) -> void:
	hazard_extra = extra
	if _level.has_method("set_hazard_extra"):
		_level.set_hazard_extra(extra)
	SfxBus.play("hazard_grow")


@rpc("authority", "call_local", "reliable")
func _b_fx_hazard(pos: Vector2, n: Vector2) -> void:
	SfxBus.play("lava")
	PLAYER.burst(_fx_node, pos, RULES.C_DANGER, 10, 60.0, 0.3, n * 60.0)


## Efeito de item: chega em todos os peers no nó do item do jogador.
func item_fx(pid: int, item_id: String, fx_name: String, args: Array) -> void:
	_all("_b_item_fx", [pid, item_id, fx_name, args])


@rpc("authority", "call_local", "reliable")
func _b_item_fx(pid: int, item_id: String, fx_name: String, args: Array) -> void:
	var p := get_player_node(pid)
	if p == null:
		return
	var it = p.get_item(item_id)
	if it:
		it.on_fx(fx_name, args)


func fx_node() -> Node2D:
	return _fx_node


func level() -> Node2D:
	return _level


func shake(strength: float, duration: float) -> void:
	_shake(strength, duration)


func _shake(strength: float, duration: float) -> void:
	var cam := get_tree().get_first_node_in_group("arena_camera")
	if cam and cam.has_method("shake"):
		cam.shake(strength, duration)


# ═══════════════════════════════════════════════════════════════════════════════
# HELPERS DE REDE (funcionam em solo/editor e em rede)
# ═══════════════════════════════════════════════════════════════════════════════

func _all(method: String, args: Array) -> void:
	if Session.active and multiplayer.is_server():
		for pid: int in Session.broadcast_peers():
			callv("rpc_id", [pid, method] + args)
		callv(method, args)
	elif multiplayer.has_multiplayer_peer():
		callv("rpc", [method] + args)
	else:
		callv(method, args)


## Broadcast público (itens usam para efeitos próprios do gerente).
func broadcast(method: String, args: Array) -> void:
	_all(method, args)


func to_host(method: String, args: Array) -> void:
	if not multiplayer.has_multiplayer_peer() or multiplayer.is_server():
		callv(method, args)
	else:
		callv("rpc_id", [1, method] + args)


func _sync_score() -> void:
	_all("_b_score", [_wins, _deaths, _kills, _target_wins])
