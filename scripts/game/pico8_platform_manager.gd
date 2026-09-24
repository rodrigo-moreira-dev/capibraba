extends Node

## Pico8PlatformManager - Gerente do modo PICO-8 (Hellball Plataforma).
## Servidor autoritativo para vidas/mortes/abates/vitória + respawn na lava e
## troca de posições do Selo. Diferente dos gerentes 2D existentes, identifica
## jogadores por `player_index` (1..4) — e não por `multiplayer_authority` —
## porque os BOTS compartilham a autoridade 1 (servidor) mas têm índices próprios.
##
## Suporta 2 cenários:
##   - Solo/editor (sem peer): 1 humano (índice 1) + 3 bots (índices 2..4).
##   - Rede (host): jogadores reais + bots até completar 4.
##
## A cena define `player_scene`. A posição de spawn vem de `../SpawnPoints`
## (Marker2D por jogador). A lava vem de Area2D no grupo "lava_area".

@export var player_scene: PackedScene

@onready var _players_node: Node2D             = $"../Players"
@onready var _spawner:      MultiplayerSpawner = $"../MultiplayerSpawner"

var _lives:  Dictionary = {}
var _deaths: Dictionary = {}
var _kills:  Dictionary = {}
var _bot_ids: Array[int] = []
var _initial_player_count := 1
var _round_done := false


func _ready() -> void:
	add_to_group("pico8_platform_manager")
	if player_scene:
		_spawner.add_spawnable_scene(player_scene.resource_path)

	# Conecta lava (Area2D no grupo "lava_area")
	for lava in get_tree().get_nodes_in_group("lava_area"):
		if lava is Area2D:
			lava.body_entered.connect(_on_lava_body_entered)

	if not multiplayer.is_server():
		Session.report_scene_ready()
		return

	# Sessão: só spawna depois que todos carregaram a cena (sem sessão, volta na hora)
	await Session.wait_scene_ready()

	# Registra bots e prepara a lista de jogadores
	_setup_bots()
	_initial_player_count = NetworkManager.players.size()

	# Spawna todos os jogadores (humanos e bots)
	for id: int in NetworkManager.players:
		_init_player(id)
		_spawn_player(id)

	# Late joiners (humanos) entram depois
	NetworkManager.players_updated.connect(_on_players_updated)

	# Sincroniza HUD/intro UM frame depois, garantindo que o HUD (irmão posterior)
	# já tenha entrado na árvore e se registrado no grupo "hud".
	await get_tree().process_frame
	_broadcast_lives_stats()
	_broadcast_intro()


# ═══════════════════════════════════════════════════════════════════════════════
# SETUP / SPAWN
# ═══════════════════════════════════════════════════════════════════════════════

func _setup_bots() -> void:
	# Garante o humano (índice 1) na lista — cobre o caso de rodar a cena direto
	# do editor (sem passar pelo lobby), onde NetworkManager.players está vazio.
	if NetworkManager.players.is_empty():
		NetworkManager.players[1] = NetworkManager.my_data.duplicate()
	# Bots de um mapa anterior (sessão) não são reaproveitados
	for id: int in NetworkManager.players.keys():
		if NetworkManager.players[id].get("bot", false):
			NetworkManager.players.erase(id)
	# Preenche slots vazios até 4 com bots (ids 2..8 para não colidir com peers).
	# Os bots entram em `players`, então o tamanho de `players` já os conta.
	var next_id := 2
	while NetworkManager.players.size() < 4:
		while NetworkManager.players.has(next_id) or _bot_ids.has(next_id):
			next_id += 1
		_bot_ids.append(next_id)
		NetworkManager.players[next_id] = {
			"name": "Bot " + str(_bot_ids.size()),
			"color_index": (_bot_ids.size() + 1) % 6,
			"bot": true,
		}
		next_id += 1
	if not _bot_ids.is_empty():
		_broadcast_players()


func _init_player(id: int) -> void:
	_lives[id]  = MatchSettings.lives_per_player
	_deaths[id] = 0
	_kills[id]  = 0


func _spawn_player(id: int) -> void:
	if player_scene == null:
		return
	var player := player_scene.instantiate()
	# O nome carrega a identidade: o Pico8PlatformPlayer deriva índice, bot e
	# autoridade dele no _enter_tree, em TODOS os peers.
	player.name = ("bot_%d" if _bot_ids.has(id) else "%d") % id
	Session.track_player(player)

	var spawn_node := get_node_or_null("../SpawnPoints")
	if spawn_node:
		var pts := spawn_node.get_children()
		var idx: int = clampi(id - 1, 0, pts.size() - 1)
		player.position = pts[idx].position
	else:
		player.position = Vector2(160, 400)

	_players_node.add_child(player, true)


func _on_players_updated() -> void:
	# O sinal vem de um autoload: pode chegar com a cena já saindo da árvore
	if not is_inside_tree() or not multiplayer.is_server():
		return
	# Quem saiu no meio do mapa sai da partida
	for node in _all_player_nodes():
		var pid: int = node.get("player_index")
		if not NetworkManager.players.has(pid):
			_lives.erase(pid)
			node.queue_free()
			_broadcast_lives_stats()
			_check_win()
	for id: int in NetworkManager.players:
		if Session.is_spectator(id):
			continue  # sessão: entra no próximo mapa (C-16)
		if not _bot_ids.has(id) and not _has_player_node(id):
			if not _lives.has(id):
				_init_player(id)
			_spawn_player(id)
			_broadcast_lives_stats()


func _has_player_node(id: int) -> bool:
	return get_player_node(id) != null


func _all_player_nodes() -> Array[Node]:
	var result: Array[Node] = []
	for child in _players_node.get_children():
		result.append(child)
	return result


func get_player_node(pid: int) -> CharacterBody2D:
	for p in _players_node.get_children():
		if p.get("player_index") == pid:
			return p
	return null


# ═══════════════════════════════════════════════════════════════════════════════
# LAVA / VIDA / RESPAWN
# ═══════════════════════════════════════════════════════════════════════════════

func _on_lava_body_entered(body: Node2D) -> void:
	if body.is_in_group("player") and body.is_multiplayer_authority():
		body.on_lava_contact()


@rpc("any_peer", "call_remote", "reliable")
func client_report_lava(player_id: int, attacker_id: int) -> void:
	on_player_lava_touch(player_id, attacker_id)


func on_player_lava_touch(player_id: int, attacker_id: int = -1) -> void:
	if not multiplayer.is_server():
		return
	if not _lives.has(player_id):
		return

	_deaths[player_id] = _deaths.get(player_id, 0) + 1
	_lives[player_id] -= 1

	if _lives[player_id] <= 0:
		_lives.erase(player_id)
		if attacker_id != -1 and attacker_id != player_id and _kills.has(attacker_id):
			_kills[attacker_id] += 1
		_eliminate_player(player_id)
	else:
		_respawn_player(player_id)

	_broadcast_lives_stats()
	_check_win()

func _respawn_player(player_id: int) -> void:
	var p := get_player_node(player_id)
	if p == null:
		return
	var spawn_node := get_node_or_null("../SpawnPoints")
	var pos := Vector2(160, 400)
	if spawn_node:
		var pts := spawn_node.get_children()
		pos = pts[clampi(player_id - 1, 0, pts.size() - 1)].position
	if p.has_method("on_respawn"):
		p.on_respawn(pos)


func _eliminate_player(player_id: int) -> void:
	for node in _all_player_nodes():
		if node.get("player_index") == player_id:
			node.queue_free()
			return


# ═══════════════════════════════════════════════════════════════════════════════
# SELO — TROCA DE POSIÇÕES
# ═══════════════════════════════════════════════════════════════════════════════

## Chamado pelo selo ao acertar um rival. Funciona em solo (local) e em rede
## (valida no servidor antes de trocar).
func perform_seal_swap(owner_id: int, target_id: int) -> void:
	if not multiplayer.has_multiplayer_peer() or multiplayer.is_server():
		_do_swap(owner_id, target_id)
	else:
		_request_swap.rpc_id(1, owner_id, target_id)


@rpc("any_peer", "call_remote", "reliable")
func _request_swap(owner_id: int, target_id: int) -> void:
	if not multiplayer.is_server():
		return
	if owner_id == target_id:
		return
	if not _lives.has(owner_id) or not _lives.has(target_id):
		return
	_do_swap(owner_id, target_id)


func _do_swap(a_id: int, b_id: int) -> void:
	var a := get_player_node(a_id)
	var b := get_player_node(b_id)
	if a == null or b == null:
		return
	var a_pos := a.global_position
	var b_pos := b.global_position
	a.global_position = b_pos
	b.global_position = a_pos
	a.velocity = Vector2.ZERO
	b.velocity = Vector2.ZERO
	SfxBus.play("swap")
	_spawn_burst(a_pos, Color(0.3, 0.8, 1.0, 0.9), 16, 0.35, 90.0)
	_spawn_burst(b_pos, Color(0.3, 0.8, 1.0, 0.9), 16, 0.35, 90.0)


# ═══════════════════════════════════════════════════════════════════════════════
# SYNC / VITÓRIA
# ═══════════════════════════════════════════════════════════════════════════════

@rpc("authority", "call_local", "reliable")
func _sync_lives(data: Dictionary) -> void:
	_lives = data
	var hud := get_tree().get_first_node_in_group("hud")
	if hud and hud.has_method("update_lives"):
		hud.update_lives(_lives)


@rpc("authority", "call_local", "reliable")
func _sync_stats(deaths: Dictionary, kills: Dictionary) -> void:
	_deaths = deaths
	_kills  = kills
	var hud := get_tree().get_first_node_in_group("hud")
	if hud and hud.has_method("update_scoreboard"):
		hud.update_scoreboard(_deaths, _kills)


func _check_win() -> void:
	if not multiplayer.is_server() or _round_done:
		return
	var with_lives := 0
	var last_id := 0
	for id: int in _lives:
		if _lives[id] > 0:
			with_lives += 1
			last_id = id
	if with_lives <= 1 and _initial_player_count > 1:
		_round_done = true
		Session.record_result(last_id if with_lives == 1 else -1, _kills)
		_broadcast_winner(last_id if with_lives == 1 else -1)


# ═══════════════════════════════════════════════════════════════════════════════
# HELPERS DE BROADCAST (funcionam em solo/editor e em rede)
# ═══════════════════════════════════════════════════════════════════════════════
# Em Godot 4, chamar `.rpc()` SEM um multiplayer_peer ativo falha (retorna erro).
# Estes helpers checam `has_multiplayer_peer()` e, quando não há rede, executam
# o método localmente (mesmo efeito, sem peer). Isso permite rodar a cena direto
# do editor (F6) com bots sem rede.

## Broadcast para todos (inclusive local). Numa sessão, só para quem já tem a
## cena (Session.broadcast_peers); sem peer, executa localmente.
func _all(method: String, args: Array) -> void:
	if Session.active and multiplayer.is_server():
		for pid: int in Session.broadcast_peers():
			callv("rpc_id", [pid, method] + args)
		callv(method, args)
	elif multiplayer.has_multiplayer_peer():
		callv("rpc", [method] + args)
	else:
		callv(method, args)


func _broadcast_players() -> void:
	if multiplayer.has_multiplayer_peer():
		NetworkManager._sync_players.rpc(NetworkManager.players)
	else:
		NetworkManager._sync_players(NetworkManager.players)


func _broadcast_lives_stats() -> void:
	_all("_sync_lives", [_lives])
	_all("_sync_stats", [_deaths, _kills])


func _broadcast_intro() -> void:
	_all("_show_intro", [])


func _broadcast_winner(winner_id: int) -> void:
	_all("_announce_winner", [winner_id])


@rpc("authority", "call_local", "reliable")
func _announce_winner(winner_id: int) -> void:
	var hud := get_tree().get_first_node_in_group("hud")
	if hud and hud.has_method("show_winner"):
		hud.show_winner(winner_id)
	await get_tree().create_timer(5.0).timeout
	if not is_inside_tree():
		return
	if Session.active:
		Session.return_to_lobby()  # só o host troca a cena (os outros esperam)
		return
	NetworkManager.disconnect_game()
	get_tree().change_scene_to_file("res://scenes/ui/main_menu.tscn")


@rpc("authority", "call_local", "reliable")
func _show_intro() -> void:
	var hud := get_tree().get_first_node_in_group("hud")
	if hud == null:
		return
	if hud.has_method("show_mode_hint"):
		hud.show_mode_hint("Barrigada: SHIFT  ·  Bola de fogo: botão esq. (segure)  ·  Selo: botão dir./C  ·  S: descer  ·  bordas: warp")
	if hud.has_method("show_event_announcement"):
		hud.show_event_announcement("⚡ PICO-8 — Empurre os rivais para a lava!", 4.0)


# ── Helpers de partículas ─────────────────────────────────────────────────────

func _spawn_burst(pos: Vector2, color: Color, amount: int, life: float, vel: float) -> void:
	var p := CPUParticles2D.new()
	p.amount = amount
	p.lifetime = life
	p.one_shot = true
	p.explosiveness = 1.0
	p.emission_shape = CPUParticles2D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 14.0
	p.direction = Vector2(0, -1)
	p.spread = 180.0
	p.gravity = Vector2.ZERO
	p.initial_velocity_min = vel * 0.5
	p.initial_velocity_max = vel
	p.scale_amount_min = 2.0
	p.scale_amount_max = 4.0
	p.color = color
	p.position = pos
	get_tree().current_scene.add_child(p)
	p.emitting = true
