extends Node
class_name NinjaManager

## NinjaManager - Regras do minigame Ninjas (homenagem ao TowerFall).
##
## O HOST decide todo o COMBATE; os jogadores só pedem (`to_host`):
##   - KUNAI: morte instantânea. Resolvida no FIM da janela ativa (modelo do
##     Espadas), o que abre espaço para:
##       · PARRY: duas kunais ativas, de frente → empurrão, ninguém morre;
##       · KAWARIMI: se a janela de 0,30 s do alvo cruzou o golpe, o alvo deixa
##         um TRONCO no lugar e reaparece ATRÁS do atacante.
##   - SHURIKEN: reta, atordoa 0,7 s. Kawarimi também a anula (reaparece atrás de
##     quem lançou, numa nuvem de poeira). Crava na parede e pode ser recolhida.
##   - PISÃO: stun de 0,7 s, com 1 s de imunidade a novo stun depois.
##   - DASH: intangível (nada acerta quem está no dash).
## Partida em ROUNDS (Q2): 1 vida por round; primeiro a N vitórias vence.
##
## Como o PICO-8, identifica jogadores por `player_index` (bots dividem a
## autoridade 1) e roda direto do editor (F6) sem rede: os helpers `_all` /
## `to_host` executam localmente quando não há peer.

const LEVEL := preload("res://scripts/ninja/ninja_level.gd")
const SHURIKEN := preload("res://scripts/ninja/ninja_shuriken.gd")
const NINJA := preload("res://scripts/ninja/ninja_player.gd")
const ART := preload("res://scripts/ninja/ninja_art.gd")

const START_SHURIKENS := 3
const START_KAWARIMIS := 3
const MAX_SHURIKENS := 5
const DEFAULT_ROUNDS := 5

const ATTACK_ACTIVE := 0.10
const ATTACK_REACH := 8.0     # centro do golpe à frente do atacante
const ATTACK_RADIUS := 9.0
const PARRY_RANGE := 20.0
const PARRY_PUSH := 150.0
const KAWARIMI_WINDOW := 0.30
const BEHIND_DIST := 11.0
const STUN_TIME := 0.7
const STUN_IMMUNITY := 1.0
const SHURIKEN_HIT_R := 6.0
const PICKUP_R := 8.0

const ROUND_LOCK := 1.0
const ROUND_END_DELAY := 0.9
const ROUND_GAP := 2.2

const C_DANGER := Color(0.90, 0.23, 0.18)   # #E63A2E
const C_INFO   := Color(0.30, 0.79, 1.00)   # #4DC9FF
const C_SPARK  := Color(0.95, 0.95, 1.00)
const C_DUST   := Color(0.80, 0.76, 0.68, 0.9)

@export var player_scene: PackedScene

@onready var _players_node: Node2D             = $"../Players"
@onready var _spawner:      MultiplayerSpawner = $"../MultiplayerSpawner"
@onready var _fx_node:      Node2D             = $"../Effects"
@onready var _level:        NinjaLevel         = $".."

# ── Estado do host ─────────────────────────────────────────────────────────
var _bot_ids: Array[int] = []
var _alive := {}
var _wins := {}
var _deaths := {}
var _kills := {}
var _shurikens := {}
var _kawarimis := {}
var _kawa_window := {}     # pid -> [inicio, fim]
var _immune_until := {}    # pid -> tempo (imunidade a stun)
var _stunned_until := {}
var _swings := {}          # pid -> {"dir": Vector2, "start": float, "end": float}
var _round := 0
var _round_live := false
var _match_over := false
var _target_wins := DEFAULT_ROUNDS
var _next_sid := 1

# ── Estado local (todos os peers) ──────────────────────────────────────────
var _shuriken_nodes := {}  # sid -> NinjaShuriken


func _ready() -> void:
	add_to_group("ninja_manager")
	_fx_node.add_to_group("ninja_fx")
	# Rodando a cena direto (F6) o lobby não definiu o modo: o HUD lê isto.
	GameSettings.selected_mode = "ninjas"
	if player_scene:
		_spawner.add_spawnable_scene(player_scene.resource_path)
	if not multiplayer.is_server():
		Session.report_scene_ready()
		return

	# Sessão: só spawna depois que todos carregaram a cena (sem sessão, volta na hora)
	await Session.wait_scene_ready()
	_target_wins = MatchSettings.rounds_to_win if MatchSettings.rounds_to_win > 0 else DEFAULT_ROUNDS
	_setup_bots()
	for id: int in NetworkManager.players:
		_init_player(id)
		_spawn_player(id)
	NetworkManager.players_updated.connect(_on_players_updated)

	# Um frame depois: o HUD (irmão posterior) já está no grupo "hud".
	await get_tree().process_frame
	_all("_b_intro", [])
	_start_round()


# ═══════════════════════════════════════════════════════════════════════════════
# SETUP / SPAWN
# ═══════════════════════════════════════════════════════════════════════════════

func _setup_bots() -> void:
	if NetworkManager.players.is_empty():
		NetworkManager.players[1] = NetworkManager.my_data.duplicate()
	# Bots de um mapa anterior (sessão) não são reaproveitados
	for id: int in NetworkManager.players.keys():
		if NetworkManager.players[id].get("bot", false):
			NetworkManager.players.erase(id)
	var next_id := 2
	while NetworkManager.players.size() < 4:
		while NetworkManager.players.has(next_id):
			next_id += 1
		_bot_ids.append(next_id)
		NetworkManager.players[next_id] = {
			"name": "Bot " + str(_bot_ids.size()),
			"color_index": (_bot_ids.size() + 1) % 6,
			"bot": true,
		}
		next_id += 1
	if not _bot_ids.is_empty():
		if multiplayer.has_multiplayer_peer():
			NetworkManager._sync_players.rpc(NetworkManager.players)
		else:
			NetworkManager._sync_players(NetworkManager.players)


func _init_player(id: int) -> void:
	_wins[id] = 0
	_deaths[id] = 0
	_kills[id] = 0
	_alive[id] = false


func _spawn_player(id: int) -> void:
	if player_scene == null:
		return
	var player := player_scene.instantiate()
	# O nome carrega a identidade (ver NinjaPlayer._enter_tree)
	player.name = NINJA.node_name(id, _bot_ids.has(id))
	player.position = _spawn_pos(id)
	Session.track_player(player)
	_players_node.add_child(player, true)


func _spawn_pos(id: int) -> Vector2:
	var ids: Array = NetworkManager.players.keys()
	ids.sort()
	var idx: int = maxi(0, ids.find(id))
	return _level.spawn_points[idx % _level.spawn_points.size()]


## Late joiner: fora de sessão, entra morto até o próximo round; numa sessão,
## é espectador (C-16) e só joga no próximo mapa. Quem SAIU tem o nó removido.
func _on_players_updated() -> void:
	# O sinal vem de um autoload: pode chegar com a cena já saindo da árvore
	if not is_inside_tree() or not multiplayer.is_server():
		return
	for p in _players_node.get_children():
		if p is NinjaPlayer and not NetworkManager.players.has(p.player_index):
			_alive[p.player_index] = false
			p.queue_free()
			_check_round_end()
	for id: int in NetworkManager.players:
		if Session.is_spectator(id):
			continue
		if not _has_player_node(id):
			_init_player(id)
			_spawn_player(id)
			_all("_b_kill_silent", [id])


func _has_player_node(id: int) -> bool:
	return get_player_node(id) != null


func get_player_node(pid: int) -> NinjaPlayer:
	for p in _players_node.get_children():
		if p is NinjaPlayer and p.player_index == pid:
			return p
	return null


func _now() -> float:
	return Time.get_ticks_msec() / 1000.0


# ═══════════════════════════════════════════════════════════════════════════════
# ROUNDS
# ═══════════════════════════════════════════════════════════════════════════════

func _start_round() -> void:
	_round += 1
	_swings.clear()
	_kawa_window.clear()
	_immune_until.clear()
	_stunned_until.clear()
	var spawns := {}
	for id: int in NetworkManager.players:
		if not _wins.has(id):
			_init_player(id)
		_alive[id] = true
		_shurikens[id] = START_SHURIKENS
		_kawarimis[id] = START_KAWARIMIS
		spawns[id] = _spawn_pos(id)
	_round_live = true
	_all("_b_round_start", [_round, spawns])
	_sync_counts()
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
	await get_tree().create_timer(ROUND_END_DELAY).timeout
	if not is_inside_tree():
		return
	var winner := -1
	for id: int in _alive:
		if _alive[id]:
			winner = id  # o único vivo (0 vivos = empate)
	if winner != -1:
		_wins[winner] += 1
	_sync_score()
	if winner != -1 and _wins[winner] >= _target_wins:
		_match_over = true
		Session.record_result(winner, _kills)
		_all("_b_match_end", [winner])
		return
	_all("_b_round_end", [winner, _round])
	await get_tree().create_timer(ROUND_GAP).timeout
	if is_inside_tree() and not _match_over:
		_start_round()


# ═══════════════════════════════════════════════════════════════════════════════
# PEDIDOS DOS JOGADORES (host)
# ═══════════════════════════════════════════════════════════════════════════════

## Só o dono do nó (ou o host, pelos bots) pode pedir em nome de `pid`.
func _valid_sender(pid: int) -> bool:
	var sid := multiplayer.get_remote_sender_id()
	var p := get_player_node(pid)
	if p == null:
		return false
	if sid != 0 and sid != p.get_multiplayer_authority():
		return false
	return _round_live and _alive.get(pid, false)


@rpc("any_peer", "call_remote", "reliable")
func request_attack(pid: int, dir: Vector2) -> void:
	if not multiplayer.is_server() or not _valid_sender(pid):
		return
	if _swings.has(pid):
		return
	dir = dir.normalized() if dir != Vector2.ZERO else Vector2.RIGHT
	var start := _now()
	_swings[pid] = {"dir": dir, "start": start, "end": start + ATTACK_ACTIVE}
	_all("_b_slash", [pid, dir])

	# Parry imediato contra uma janela já ativa
	if _try_parry(pid):
		return
	await get_tree().create_timer(ATTACK_ACTIVE).timeout
	if not is_inside_tree() or not _swings.has(pid):
		return
	if _try_parry(pid):
		return
	var swing: Dictionary = _swings[pid]
	_swings.erase(pid)
	if not _round_live or not _alive.get(pid, false):
		return

	var victim := _find_kunai_target(pid, dir)
	if victim == -1:
		return
	if _kawarimi_covers(victim, swing.start, swing.end):
		_do_kawarimi(victim, pid, "log")
		return
	_kill(victim, pid, dir)


@rpc("any_peer", "call_remote", "reliable")
func request_throw(pid: int, pos: Vector2, dir: Vector2) -> void:
	if not multiplayer.is_server() or not _valid_sender(pid):
		return
	if _shurikens.get(pid, 0) <= 0:
		return
	var p := get_player_node(pid)
	if p == null or p.global_position.distance_to(pos) > 12.0:
		pos = p.global_position if p else pos
	_shurikens[pid] -= 1
	var sid := _next_sid
	_next_sid += 1
	_all("_b_spawn_shuriken", [sid, pid, pos, dir.normalized()])
	_sync_counts()


@rpc("any_peer", "call_remote", "reliable")
func request_kawarimi(pid: int) -> void:
	if not multiplayer.is_server() or not _valid_sender(pid):
		return
	if _kawarimis.get(pid, 0) <= 0:
		return
	# A carga é gasta mesmo se errar (Q13)
	_kawarimis[pid] -= 1
	var t := _now()
	_kawa_window[pid] = [t, t + KAWARIMI_WINDOW]
	_sync_counts()


@rpc("any_peer", "call_remote", "reliable")
func request_stomp(pid: int, target: int) -> void:
	if not multiplayer.is_server() or not _valid_sender(pid):
		return
	if not _alive.get(target, false):
		return
	var a := get_player_node(pid)
	var v := get_player_node(target)
	if a == null or v == null or v.is_dashing():
		return
	# Plausibilidade: o pisador está logo acima do alvo
	var d := v.global_position - a.global_position
	if absf(d.x) > 10.0 or d.y < 2.0 or d.y > 14.0:
		return
	_try_stun(target)


# ═══════════════════════════════════════════════════════════════════════════════
# RESOLUÇÃO (host)
# ═══════════════════════════════════════════════════════════════════════════════

func _find_kunai_target(pid: int, dir: Vector2) -> int:
	var a := get_player_node(pid)
	if a == null:
		return -1
	var center := a.global_position + dir * ATTACK_REACH
	var best := -1
	var best_d := INF
	for p in _players_node.get_children():
		if not p is NinjaPlayer or p.player_index == pid:
			continue
		if not _alive.get(p.player_index, false) or p.is_dashing():
			continue
		var dd: float = p.global_position.distance_to(center)
		if dd <= ATTACK_RADIUS and dd < best_d:
			best_d = dd
			best = p.player_index
	return best


## Outra kunai ativa, perto e de frente → PARRY. True se houve parry.
func _try_parry(pid: int) -> bool:
	var now := _now()
	var a := get_player_node(pid)
	if a == null or not _swings.has(pid):
		return false
	var adir: Vector2 = _swings[pid].dir
	for qid: int in _swings.keys():
		if qid == pid:
			continue
		var q: Dictionary = _swings[qid]
		if q.end < now - 0.02:
			continue
		var b := get_player_node(qid)
		if b == null:
			continue
		var to_b := b.global_position - a.global_position
		if to_b.length() > PARRY_RANGE:
			continue
		var n := to_b.normalized()
		if n.dot(adir) > 0.3 and (-n).dot(q.dir) > 0.3:
			_swings.erase(pid)
			_swings.erase(qid)
			_all("_b_parry", [pid, qid, n * -PARRY_PUSH, n * PARRY_PUSH])
			return true
	return false


func _kawarimi_covers(pid: int, t0: float, t1: float) -> bool:
	if not _kawa_window.has(pid):
		return false
	var w: Array = _kawa_window[pid]
	return w[0] <= t1 and w[1] >= t0


## O alvo escapa: some de onde estava (tronco ou poeira) e reaparece atrás de
## `behind_of` (o atacante da kunai ou quem lançou a shuriken).
func _do_kawarimi(pid: int, behind_of: int, style: String) -> void:
	_kawa_window.erase(pid)
	var v := get_player_node(pid)
	var a := get_player_node(behind_of)
	if v == null or a == null:
		return
	var to := _behind(a, v)
	_all("_b_kawarimi", [pid, v.global_position, to, style])


## Posição livre logo atrás de `a` (costas = oposto de para onde ele olha).
func _behind(a: NinjaPlayer, v: NinjaPlayer) -> Vector2:
	var back := Vector2(-a.facing, 0.0)
	var candidates := [
		a.global_position + back * BEHIND_DIST,
		a.global_position + back * BEHIND_DIST + Vector2(0, -6),
		a.global_position + Vector2(0, -12),
		a.global_position - back * BEHIND_DIST,
	]
	for c: Vector2 in candidates:
		var w := LEVEL.wrap_pos(c)
		if _free_at(v, w):
			return w
	return v.global_position


func _free_at(body: NinjaPlayer, pos: Vector2) -> bool:
	var shape_node := body.get_node_or_null("Collision") as CollisionShape2D
	if shape_node == null:
		return true
	var q := PhysicsShapeQueryParameters2D.new()
	q.shape = shape_node.shape
	q.transform = Transform2D(0.0, pos + shape_node.position)
	q.collision_mask = 2
	return _level.get_world_2d().direct_space_state.intersect_shape(q, 1).is_empty()


func _try_stun(pid: int) -> void:
	var now := _now()
	if _immune_until.get(pid, 0.0) > now or _stunned_until.get(pid, 0.0) > now:
		return
	_stunned_until[pid] = now + STUN_TIME
	_immune_until[pid] = now + STUN_TIME + STUN_IMMUNITY
	_all("_b_stun", [pid, STUN_TIME])


func _kill(victim: int, attacker: int, dir: Vector2) -> void:
	if not _alive.get(victim, false):
		return
	_alive[victim] = false
	_deaths[victim] = _deaths.get(victim, 0) + 1
	if attacker != victim and _kills.has(attacker):
		_kills[attacker] += 1
	_all("_b_kill", [victim, attacker, dir])
	_sync_score()
	_check_round_end()


# ── Shurikens (host resolve acerto e coleta) ─────────────────────────────────

func _physics_process(_delta: float) -> void:
	if not multiplayer.is_server() or not _round_live:
		return
	for sid: int in _shuriken_nodes.keys():
		var s = _shuriken_nodes[sid]
		if not is_instance_valid(s):
			_shuriken_nodes.erase(sid)
			continue
		if s.is_flying():
			_shuriken_hits(s)
		elif s.is_collectable():
			_shuriken_pickup(s)


func _shuriken_hits(s: NinjaShuriken) -> void:
	for p in _players_node.get_children():
		if not p is NinjaPlayer or p.player_index == s.owner_id:
			continue
		if not _alive.get(p.player_index, false) or p.is_dashing():
			continue
		if p.global_position.distance_to(s.global_position) > SHURIKEN_HIT_R:
			continue
		var t := _now()
		if _kawarimi_covers(p.player_index, t, t):
			_do_kawarimi(p.player_index, s.owner_id, "dust")
		else:
			_try_stun(p.player_index)
		_all("_b_shuriken_drop", [s.sid, s.global_position])
		return


func _shuriken_pickup(s: NinjaShuriken) -> void:
	for p in _players_node.get_children():
		if not p is NinjaPlayer or not _alive.get(p.player_index, false):
			continue
		if p.global_position.distance_to(s.global_position) > PICKUP_R:
			continue
		if _shurikens.get(p.player_index, 0) >= MAX_SHURIKENS:
			continue
		_shurikens[p.player_index] += 1
		_all("_b_shuriken_pickup", [s.sid, p.player_index])
		_sync_counts()
		return


# ═══════════════════════════════════════════════════════════════════════════════
# BROADCASTS (rodam em todos os peers)
# ═══════════════════════════════════════════════════════════════════════════════

@rpc("authority", "call_local", "reliable")
func _b_intro() -> void:
	var hud := get_tree().get_first_node_in_group("hud")
	if hud == null:
		return
	if hud.has_method("show_mode_hint"):
		hud.show_mode_hint("J/clique esq.: kunai  ·  K/clique dir.: shuriken  ·  L/Ctrl: Kawarimi  ·  Shift: dash  ·  segure ↓ parado: invisível  ·  encoste e segure: parede/teto")
	if hud.has_method("show_event_announcement"):
		hud.show_event_announcement("忍 NINJAS — A kunai mata. Kawarimi salva. Pise na cabeça!", 3.5)


@rpc("authority", "call_local", "reliable")
func _b_round_start(round_no: int, spawns: Dictionary) -> void:
	for sid: int in _shuriken_nodes:
		if is_instance_valid(_shuriken_nodes[sid]):
			_shuriken_nodes[sid].queue_free()
	_shuriken_nodes.clear()
	for c in _fx_node.get_children():
		c.queue_free()
	for p in _players_node.get_children():
		if p is NinjaPlayer and spawns.has(p.player_index):
			p.round_reset(spawns[p.player_index], ROUND_LOCK)
	var hud := get_tree().get_first_node_in_group("hud")
	if hud and hud.has_method("show_event_announcement"):
		hud.show_event_announcement("ROUND %d" % round_no, 1.2)
	SfxBus.play("round")


@rpc("authority", "call_local", "reliable")
func _b_round_end(winner: int, round_no: int) -> void:
	var hud := get_tree().get_first_node_in_group("hud")
	if hud == null or not hud.has_method("show_event_announcement"):
		return
	if winner == -1:
		hud.show_event_announcement("Round %d: empate!" % round_no, 2.0)
	else:
		var n: String = NetworkManager.players.get(winner, {}).get("name", "?")
		hud.show_event_announcement("Round %d: %s venceu!" % [round_no, n], 2.0)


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
		Session.return_to_lobby()  # só o host troca a cena (os outros esperam)
		return
	NetworkManager.disconnect_game()
	get_tree().change_scene_to_file("res://scenes/ui/main_menu.tscn")


@rpc("authority", "call_local", "reliable")
func _b_counts(shurikens: Dictionary, kawarimis: Dictionary) -> void:
	for p in _players_node.get_children():
		if p is NinjaPlayer:
			p.shurikens = shurikens.get(p.player_index, 0)
			p.kawarimis = kawarimis.get(p.player_index, 0)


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
func _b_slash(pid: int, dir: Vector2) -> void:
	var p := get_player_node(pid)
	if p == null:
		return
	# Arco de corte: 5 faíscas em leque na direção do golpe
	var c := p.global_position + dir * ATTACK_REACH
	for i in 5:
		var a := dir.angle() + deg_to_rad(-50.0 + i * 25.0)
		var spark := Vector2(cos(a), sin(a))
		NINJA.burst(_fx_node, c + spark * 4.0, C_SPARK, 1, 20.0, 0.12, Vector2.ZERO)


@rpc("authority", "call_local", "reliable")
func _b_kill(victim: int, attacker: int, dir: Vector2) -> void:
	var v := get_player_node(victim)
	var a := get_player_node(attacker)
	if v == null:
		return
	var pos := v.global_position
	v.apply_kill()
	if a:
		a.freeze(0.06)
	SfxBus.play("ninja_kill")
	NINJA.burst(_fx_node, pos, v.body_color, 14, 70.0, 0.5, Vector2(0, 160))
	NINJA.burst(_fx_node, pos, C_DANGER, 8, 50.0, 0.3, Vector2(0, 100))
	NINJA.burst(_fx_node, pos + dir * 3.0, C_SPARK, 6, 90.0, 0.15, Vector2.ZERO)
	_shake(2.0, 0.2)


## Late joiner: fica fora até o próximo round, sem efeito nenhum.
@rpc("authority", "call_local", "reliable")
func _b_kill_silent(victim: int) -> void:
	var v := get_player_node(victim)
	if v:
		v.apply_kill()


@rpc("authority", "call_local", "reliable")
func _b_parry(a_id: int, b_id: int, push_a: Vector2, push_b: Vector2) -> void:
	var a := get_player_node(a_id)
	var b := get_player_node(b_id)
	if a == null or b == null:
		return
	a.apply_push(push_a + Vector2(0, -60))
	b.apply_push(push_b + Vector2(0, -60))
	a.freeze(0.05)
	b.freeze(0.05)
	SfxBus.play("guard_block")
	NINJA.burst(_fx_node, (a.global_position + b.global_position) * 0.5, C_SPARK, 12, 80.0, 0.2, Vector2.ZERO)
	_shake(1.0, 0.12)


@rpc("authority", "call_local", "reliable")
func _b_kawarimi(pid: int, from: Vector2, to: Vector2, style: String) -> void:
	var v := get_player_node(pid)
	if v == null:
		return
	if style == "log":
		# Tronco no lugar + fumaça (a técnica clássica)
		var log_sprite := Sprite2D.new()
		log_sprite.texture = ART.texture("log")
		log_sprite.position = from + Vector2(0, -0.5)
		_fx_node.add_child(log_sprite)
		var tw := log_sprite.create_tween()
		tw.tween_interval(1.2)
		tw.tween_property(log_sprite, "modulate:a", 0.0, 0.4)
		tw.tween_callback(log_sprite.queue_free)
		_puff(from, Color(0.95, 0.95, 0.95, 0.85))
	else:
		# Contra shuriken: some numa nuvem de poeira
		_puff(from, C_DUST)
	_puff(to, C_DUST if style != "log" else Color(0.95, 0.95, 0.95, 0.85))
	NINJA.burst(_fx_node, to, C_INFO, 8, 40.0, 0.25, Vector2.ZERO)
	v.apply_teleport(to)
	SfxBus.play("kawarimi")


@rpc("authority", "call_local", "reliable")
func _b_stun(pid: int, duration: float) -> void:
	var v := get_player_node(pid)
	if v == null:
		return
	v.apply_stun(duration)
	SfxBus.play("stun")
	NINJA.burst(_fx_node, v.global_position + Vector2(0, -4), C_SPARK, 6, 30.0, 0.25, Vector2.ZERO)
	_shake(1.0, 0.12)


@rpc("authority", "call_local", "reliable")
func _b_spawn_shuriken(sid: int, owner_pid: int, pos: Vector2, dir: Vector2) -> void:
	var s: NinjaShuriken = SHURIKEN.new()
	s.sid = sid
	s.owner_id = owner_pid
	s.direction = dir
	s.position = pos
	_fx_node.add_child(s)
	_shuriken_nodes[sid] = s
	SfxBus.play("shuriken")


@rpc("authority", "call_local", "reliable")
func _b_shuriken_drop(sid: int, pos: Vector2) -> void:
	var s = _shuriken_nodes.get(sid)
	if is_instance_valid(s):
		s.drop_at(pos)
		NINJA.burst(_fx_node, pos, C_SPARK, 4, 30.0, 0.15, Vector2.ZERO)


@rpc("authority", "call_local", "reliable")
func _b_shuriken_pickup(sid: int, _pid: int) -> void:
	var s = _shuriken_nodes.get(sid)
	if is_instance_valid(s):
		NINJA.burst(_fx_node, s.global_position, Color(0.30, 0.85, 0.39), 5, 25.0, 0.2, Vector2(0, -20))
		s.queue_free()
	_shuriken_nodes.erase(sid)
	SfxBus.play("pickup")


func _puff(pos: Vector2, color: Color) -> void:
	for off: Vector2 in [Vector2(-3, -2), Vector2(3, -1), Vector2(0, 2)]:
		var s := Sprite2D.new()
		s.texture = ART.texture("smoke")
		s.position = pos + off
		s.modulate = color
		_fx_node.add_child(s)
		var tw := s.create_tween().set_parallel()
		tw.tween_property(s, "scale", Vector2(1.6, 1.6), 0.35)
		tw.tween_property(s, "modulate:a", 0.0, 0.35)
		tw.chain().tween_callback(s.queue_free)


func _shake(strength: float, duration: float) -> void:
	var cam := get_tree().get_first_node_in_group("arena_camera")
	if cam and cam.has_method("shake"):
		cam.shake(strength, duration)


# ═══════════════════════════════════════════════════════════════════════════════
# HELPERS DE REDE (funcionam em solo/editor e em rede)
# ═══════════════════════════════════════════════════════════════════════════════

## Broadcast para todos (inclusive local). Sem peer, executa localmente.
func _all(method: String, args: Array) -> void:
	if Session.active and multiplayer.is_server():
		# Sessão: só para quem já tem a cena (um espectador carregando não pode
		# receber RPC deste nó antes de ele existir — ver Session.broadcast_peers).
		for pid: int in Session.broadcast_peers():
			callv("rpc_id", [pid, method] + args)
		callv(method, args)
	elif multiplayer.has_multiplayer_peer():
		callv("rpc", [method] + args)
	else:
		callv(method, args)


## Pedido ao host. No host (ou sem peer), executa direto.
func to_host(method: String, args: Array) -> void:
	if not multiplayer.has_multiplayer_peer() or multiplayer.is_server():
		callv(method, args)
	else:
		callv("rpc_id", [1, method] + args)


func _sync_counts() -> void:
	_all("_b_counts", [_shurikens, _kawarimis])


func _sync_score() -> void:
	_all("_b_score", [_wins, _deaths, _kills, _target_wins])
