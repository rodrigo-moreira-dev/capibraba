extends Node

## Session - vários mapas seguidos na mesma sala, sem desconectar (fase C0).
##
## O HOST é dono do estado e o replica para todos (`_rx_state`). Decisões em
## docs/composicao.md:
##   - C-12: placar acumulado; o próximo mapa vem de PLAYLIST, VOTAÇÃO ou
##     ALEATÓRIO (o host escolhe o critério); entre mapas todos voltam ao lobby
##     da sessão e podem trocar de personagem/loadout.
##   - C-16: quem entra no meio de um mapa assiste como ESPECTADOR e joga a
##     partir do próximo.
##   - C-17: o placar é guardado pelo `uid` (NetworkManager): quem sai e volta
##     recupera os pontos. Se o HOST cair, todos voltam ao menu com o placar
##     preservado (a migração de host fica para a Fase 4, com Steam).
##
## Barreira de cena: ao carregar um mapa, cada cliente avisa quando a cena está
## pronta (`report_scene_ready`, chamado pelos gerentes) e o host só spawna
## depois (`await wait_scene_ready()`). Os `MultiplayerSynchronizer` dos
## jogadores recebem o filtro `can_see`: nada é replicado para um peer antes de
## a cena dele existir — é o que permite o espectador entrar no meio.
##
## Fora de uma sessão (`active == false`) nada muda para os modos avulsos.

signal state_changed

const LOBBY_SCENE := "res://scenes/ui/session_lobby.tscn"
const MENU_SCENE := "res://scenes/ui/main_menu.tscn"
const SUMMARY_PATH := "user://ultima_sessao.cfg"

const POINTS_WIN := 3
const POINTS_KILL := 1
const READY_TIMEOUT := 8.0

const SELECTIONS := {"playlist": "Playlist", "vote": "Votação", "random": "Aleatório"}
const LOADOUT_MODES := {"character": "Default (arquétipo, itens fixos)", "loadout": "Custom Livre (prévia: até 3 itens)"}

# ── Estado replicado (host → todos) ─────────────────────────────────────────
var active := false
var selection := "playlist"
var loadout_mode := "character"
var playlist: Array = []        ## ids de mapa habilitados, na ordem
var playlist_pos := 0
var scores := {}                ## uid -> {name, points, wins, kills, maps, online}
var votes := {}                 ## uid -> id de mapa
var current_map := ""
var in_match := false
var maps_played := 0
var history: Array = []         ## [{map, winner}]
var spectators: Array = []      ## peer ids assistindo o mapa atual

# ── Só no host ──────────────────────────────────────────────────────────────
var _roster: Array = []         ## peer ids que jogam o mapa atual
var _ready_peers: Array = []    ## peer ids com a cena do mapa carregada
var _known_peers: Array = []    ## peer ids humanos já vistos nesta sessão

# ── Local ───────────────────────────────────────────────────────────────────
## Placar da última sessão (salvo em disco a cada atualização).
var last_summary := {}
## True quando a sessão acabou porque o host caiu (o menu mostra o aviso).
var host_lost_notice := false


func _ready() -> void:
	NetworkManager.player_left.connect(_on_player_left)
	NetworkManager.players_updated.connect(_on_players_updated)
	NetworkManager.server_disconnected.connect(_on_host_lost)
	NetworkManager.disconnected.connect(_on_disconnected)
	last_summary = _load_summary()


func is_host() -> bool:
	return multiplayer.has_multiplayer_peer() and multiplayer.is_server()


# ═══════════════════════════════════════════════════════════════════════════════
# CICLO DA SESSÃO (host)
# ═══════════════════════════════════════════════════════════════════════════════

## Abre a sessão com quem está na sala e leva todos ao lobby da sessão.
func begin() -> void:
	if not is_host():
		return
	active = true
	host_lost_notice = false
	selection = "playlist"
	loadout_mode = "character"
	playlist = MapRegistry.default_playlist()
	playlist_pos = 0
	scores = {}
	votes = {}
	history = []
	maps_played = 0
	in_match = false
	current_map = ""
	spectators = []
	_known_peers = []
	for id: int in NetworkManager.players:
		if not _is_bot(id):
			_known_peers.append(id)
			_ensure_score(id)
	_resanitize_profiles()
	_sync()
	_goto_lobby.rpc()


## Host muda os critérios (qualquer argumento vazio mantém o valor atual).
func set_config(new_selection: String, new_loadout_mode: String, new_playlist: Variant = null) -> void:
	if not is_host() or in_match:
		return
	if SELECTIONS.has(new_selection):
		selection = new_selection
	if LOADOUT_MODES.has(new_loadout_mode) and new_loadout_mode != loadout_mode:
		loadout_mode = new_loadout_mode
		_resanitize_profiles()
	if new_playlist is Array:
		var clean: Array = []
		for id in new_playlist:
			if MapRegistry.has_map(str(id)) and not clean.has(str(id)):
				clean.append(str(id))
		playlist = clean
		playlist_pos = 0
	_sync()


## Sorteia/decide o próximo mapa e carrega em todos.
func start_next_map() -> void:
	if not is_host() or in_match:
		return
	var map_id := _pick_next()
	if map_id.is_empty():
		return
	in_match = true
	current_map = map_id
	spectators = []
	votes = {}
	_roster = []
	for id: int in NetworkManager.players:
		if not _is_bot(id):
			_roster.append(id)
	_ready_peers = [1]
	_sync()
	_load_map.rpc(map_id, GameSettings.selected_preset)


## Resultado do mapa (chamado pelo gerente do minijogo, no host).
## `winner` = peer id do vencedor (-1 = empate); `kills` = peer id -> abates.
func record_result(winner: int, kills: Dictionary) -> void:
	if not active or not is_host() or not in_match:
		return
	for id: int in _roster:
		var uid := _uid_of(id)
		if scores.has(uid):
			scores[uid].maps += 1
	for id in kills:
		var uid := _uid_of(int(id))
		if scores.has(uid):
			scores[uid].kills += int(kills[id])
			scores[uid].points += int(kills[id]) * POINTS_KILL
	var winner_name := "empate"
	var wuid := _uid_of(winner)
	if scores.has(wuid):
		scores[wuid].wins += 1
		scores[wuid].points += POINTS_WIN
		winner_name = scores[wuid].name
	elif winner != -1:
		winner_name = str(NetworkManager.players.get(winner, {}).get("name", "bot"))
	maps_played += 1
	history.append({"map": current_map, "winner": winner_name})
	_sync()


## Fim do mapa: todos voltam ao lobby da sessão, SEM desconectar.
func return_to_lobby() -> void:
	if not is_host():
		return
	in_match = false
	current_map = ""
	_roster = []
	_ready_peers = []
	spectators = []
	# Bots são por mapa: saem da lista de jogadores entre um mapa e outro.
	for id: int in NetworkManager.players.keys():
		if _is_bot(id):
			NetworkManager.players.erase(id)
	NetworkManager._sync_players.rpc(NetworkManager.players)
	_sync()
	_goto_lobby.rpc()


## Encerra a sessão para todos (host) ou sai dela (cliente).
func leave() -> void:
	NetworkManager.disconnect_game()
	get_tree().change_scene_to_file(MENU_SCENE)


# ═══════════════════════════════════════════════════════════════════════════════
# BARREIRA DE CENA / ESPECTADOR
# ═══════════════════════════════════════════════════════════════════════════════

## Cliente: "minha cena do mapa está pronta" (chamado no _ready do gerente).
func report_scene_ready() -> void:
	if active and multiplayer.has_multiplayer_peer() and not multiplayer.is_server():
		_rx_scene_ready.rpc_id(1)


## Host: espera todos do roster carregarem o mapa (com timeout) antes de spawnar.
func wait_scene_ready() -> void:
	if not active or not is_host():
		return
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < READY_TIMEOUT * 1000.0:
		var all_ready := true
		for id: int in _roster:
			if not _ready_peers.has(id):
				all_ready = false
				break
		if all_ready:
			return
		await get_tree().process_frame
	push_warning("Session: timeout esperando cenas prontas; seguindo sem %s" %
		str(_roster.filter(func(id): return not _ready_peers.has(id))))


## Filtro de visibilidade dos MultiplayerSynchronizer dos jogadores.
func can_see(peer: int) -> bool:
	return not active or peer == 1 or _ready_peers.has(peer)


## O gerente deve ignorar este peer (não spawnar) no mapa atual?
func is_spectator(id: int) -> bool:
	return active and spectators.has(id)


## Registra os sincronizadores de um jogador (antes do add_child, no host):
## o principal e o "SpawnGate" (que é do host e governa o spawn para os peers).
func track_player(player: Node) -> void:
	for n in ["MultiplayerSynchronizer", "SpawnGate"]:
		var sync := player.get_node_or_null(n) as MultiplayerSynchronizer
		if sync:
			sync.add_visibility_filter(can_see)
			sync.add_to_group("session_sync")


## Peers (≠ host) que já carregaram a cena do mapa: destino dos broadcasts dos
## gerentes durante uma sessão.
func broadcast_peers() -> Array:
	var out: Array = []
	for id: int in _ready_peers:
		if id != 1 and multiplayer.get_peers().has(id):
			out.append(id)
	return out


@rpc("any_peer", "call_remote", "reliable")
func _rx_scene_ready() -> void:
	if not is_host():
		return
	var id := multiplayer.get_remote_sender_id()
	if not _ready_peers.has(id):
		_ready_peers.append(id)
	# Reavalia a visibilidade: os spawns e o estado dos jogadores chegam agora.
	for sync in get_tree().get_nodes_in_group("session_sync"):
		(sync as MultiplayerSynchronizer).update_visibility(id)


# ═══════════════════════════════════════════════════════════════════════════════
# PERFIL E VOTO (qualquer peer → host)
# ═══════════════════════════════════════════════════════════════════════════════

func set_profile(character: String, loadout: Array) -> void:
	var clean := CharacterCatalog.sanitize(character, loadout, loadout_mode)
	NetworkManager.my_data["character"] = clean.character
	NetworkManager.my_data["loadout"] = clean.loadout
	if is_host():
		_apply_profile(1, clean.character, clean.loadout)
	elif multiplayer.has_multiplayer_peer():
		_rx_profile.rpc_id(1, clean.character, clean.loadout)


func vote(map_id: String) -> void:
	if is_host():
		_apply_vote(1, map_id)
	elif multiplayer.has_multiplayer_peer():
		_rx_vote.rpc_id(1, map_id)


@rpc("any_peer", "call_remote", "reliable")
func _rx_profile(character: String, loadout: Array) -> void:
	if is_host():
		_apply_profile(multiplayer.get_remote_sender_id(), character, loadout)


@rpc("any_peer", "call_remote", "reliable")
func _rx_vote(map_id: String) -> void:
	if is_host():
		_apply_vote(multiplayer.get_remote_sender_id(), map_id)


func _apply_profile(id: int, character: String, loadout: Array) -> void:
	if not NetworkManager.players.has(id) or in_match:
		return
	var clean := CharacterCatalog.sanitize(character, loadout, loadout_mode)
	NetworkManager.players[id]["character"] = clean.character
	NetworkManager.players[id]["loadout"] = clean.loadout
	NetworkManager._sync_players.rpc(NetworkManager.players)


func _apply_vote(id: int, map_id: String) -> void:
	if in_match or selection != "vote" or not playlist.has(map_id):
		return
	var uid := _uid_of(id)
	if uid.is_empty():
		return
	votes[uid] = map_id
	_sync()


# ═══════════════════════════════════════════════════════════════════════════════
# ENTRADA / SAÍDA DE JOGADORES (host)
# ═══════════════════════════════════════════════════════════════════════════════

func _on_players_updated() -> void:
	if not active or not is_host():
		return
	var changed := false
	for id: int in NetworkManager.players:
		if _is_bot(id) or _known_peers.has(id):
			continue
		# Peer novo nesta sessão
		_known_peers.append(id)
		_ensure_score(id)
		changed = true
		if in_match:
			spectators.append(id)
			_load_map.rpc_id(id, current_map, GameSettings.selected_preset)
		else:
			_goto_lobby.rpc_id(id)
	if changed:
		_sync()


func _on_player_left(id: int, data: Dictionary) -> void:
	if not active or not is_host():
		return
	var uid := str(data.get("uid", ""))
	if scores.has(uid):
		scores[uid].online = false
	_known_peers.erase(id)
	_roster.erase(id)
	_ready_peers.erase(id)
	spectators.erase(id)
	_sync()


func _ensure_score(id: int) -> void:
	var data: Dictionary = NetworkManager.players.get(id, {})
	var uid := str(data.get("uid", ""))
	if uid.is_empty():
		return
	if not scores.has(uid):
		scores[uid] = {"name": str(data.get("name", "?")), "points": 0, "wins": 0,
			"kills": 0, "maps": 0, "online": true}
	else:
		scores[uid].online = true  # voltou: recupera o placar (C-17)
		scores[uid].name = str(data.get("name", scores[uid].name))


func _resanitize_profiles() -> void:
	for id: int in NetworkManager.players:
		var d: Dictionary = NetworkManager.players[id]
		var clean := CharacterCatalog.sanitize(str(d.get("character", "")), d.get("loadout", []), loadout_mode)
		d["character"] = clean.character
		d["loadout"] = clean.loadout
	if multiplayer.has_multiplayer_peer():
		NetworkManager._sync_players.rpc(NetworkManager.players)


func _pick_next() -> String:
	var pool: Array = playlist if not playlist.is_empty() else MapRegistry.default_playlist()
	match selection:
		"vote":
			var tally := {}
			for uid in votes:
				tally[votes[uid]] = tally.get(votes[uid], 0) + 1
			var best: Array = []
			var best_n := 0
			for map_id in tally:
				if tally[map_id] > best_n:
					best_n = tally[map_id]
					best = [map_id]
				elif tally[map_id] == best_n:
					best.append(map_id)
			if not best.is_empty():
				return str(best.pick_random())
			return str(pool.pick_random())
		"random":
			return str(pool.pick_random())
		_:
			var id: String = str(pool[playlist_pos % pool.size()])
			playlist_pos += 1
			return id


func _uid_of(id: int) -> String:
	if _is_bot(id):
		return ""
	return str(NetworkManager.players.get(id, {}).get("uid", ""))


func _is_bot(id: int) -> bool:
	return bool(NetworkManager.players.get(id, {}).get("bot", false))


# ═══════════════════════════════════════════════════════════════════════════════
# REPLICAÇÃO / TROCA DE CENA
# ═══════════════════════════════════════════════════════════════════════════════

func _sync() -> void:
	var st := {
		"selection": selection, "loadout_mode": loadout_mode, "playlist": playlist,
		"playlist_pos": playlist_pos, "scores": scores, "votes": votes,
		"current_map": current_map, "in_match": in_match, "maps_played": maps_played,
		"history": history, "spectators": spectators,
	}
	if multiplayer.has_multiplayer_peer():
		_rx_state.rpc(st)
	else:
		_rx_state(st)


@rpc("authority", "call_local", "reliable")
func _rx_state(st: Dictionary) -> void:
	active = true
	selection = st.selection
	loadout_mode = st.loadout_mode
	playlist = st.playlist
	playlist_pos = st.playlist_pos
	scores = st.scores
	votes = st.votes
	current_map = st.current_map
	in_match = st.in_match
	maps_played = st.maps_played
	history = st.history
	spectators = st.spectators
	_save_summary()
	state_changed.emit()


@rpc("authority", "call_local", "reliable")
func _load_map(map_id: String, preset: String) -> void:
	var m := MapRegistry.get_map(map_id)
	if m.is_empty():
		return
	get_tree().paused = false
	GameSettings.selected_mode = m.mode
	MatchPresets.apply_preset(preset)
	get_tree().change_scene_to_file(m.scene)


@rpc("authority", "call_local", "reliable")
func _goto_lobby() -> void:
	get_tree().paused = false
	GameSettings.selected_mode = "session"
	get_tree().change_scene_to_file(LOBBY_SCENE)


# ═══════════════════════════════════════════════════════════════════════════════
# FIM DA SESSÃO / PLACAR PRESERVADO
# ═══════════════════════════════════════════════════════════════════════════════

## Cliente: o host caiu → menu, com o placar preservado (C-17).
func _on_host_lost() -> void:
	if not active:
		return
	_save_summary()
	host_lost_notice = true
	_reset_state()
	get_tree().paused = false
	get_tree().change_scene_to_file(MENU_SCENE)


func _on_disconnected() -> void:
	if active:
		_save_summary()
	_reset_state()


func _reset_state() -> void:
	active = false
	in_match = false
	current_map = ""
	spectators = []
	votes = {}
	_roster = []
	_ready_peers = []
	_known_peers = []


func _save_summary() -> void:
	last_summary = {"scores": scores.duplicate(true), "history": history.duplicate(true),
		"maps_played": maps_played, "saved_at": Time.get_datetime_string_from_system()}
	var cfg := ConfigFile.new()
	cfg.set_value("sessao", "resumo", last_summary)
	cfg.save(SUMMARY_PATH)


func _load_summary() -> Dictionary:
	var cfg := ConfigFile.new()
	if cfg.load(SUMMARY_PATH) != OK:
		return {}
	return cfg.get_value("sessao", "resumo", {})


## Linhas do placar ordenadas por pontos (usado pelo lobby e pelo menu).
static func ranking(score_table: Dictionary) -> Array:
	var rows: Array = []
	for uid in score_table:
		var r: Dictionary = score_table[uid].duplicate()
		r["uid"] = uid
		rows.append(r)
	rows.sort_custom(func(a, b): return a.points > b.points)
	return rows
