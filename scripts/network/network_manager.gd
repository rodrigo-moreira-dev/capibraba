extends Node

signal players_updated
signal connected_to_server
signal connection_failed
signal server_disconnected
## Um peer saiu (host). `data` é o dado dele ANTES de ser removido de `players`
## (a Session usa o `uid` para guardar o placar de quem saiu).
signal player_left(id: int, data: Dictionary)
## `disconnect_game()` foi chamado (sair da sala por vontade própria).
signal disconnected

const DEFAULT_PORT := 7350
const MAX_PEERS    := 4

const IDENTITY_PATH := "user://identidade.cfg"

# {peer_id: {name, color_index, uid, character, loadout[, bot]}} — synced on all peers
var players: Dictionary = {}
## `uid` = identidade estável desta instalação (ADR-09): o placar da sessão é
## guardado por ela, então quem cai e volta recupera os pontos.
## `character`/`loadout` = perfil do modo composto (CharacterCatalog).
var my_data: Dictionary = {
	name = "Capivara", color_index = 0, uid = "",
	character = "ninja", loadout = ["botas_ninja", "armas_ninja", "jutsus_ninja"],
}


func _ready() -> void:
	my_data["uid"] = _load_or_create_uid()


func _load_or_create_uid() -> String:
	var cfg := ConfigFile.new()
	if cfg.load(IDENTITY_PATH) == OK:
		var saved: String = cfg.get_value("identidade", "uid", "")
		if not saved.is_empty():
			return saved
	var bytes := Crypto.new().generate_random_bytes(12)
	var uid := bytes.hex_encode()
	cfg.set_value("identidade", "uid", uid)
	cfg.save(IDENTITY_PATH)
	return uid


func host(port: int = DEFAULT_PORT) -> void:
	var peer := ENetMultiplayerPeer.new()
	if peer.create_server(port, MAX_PEERS) != OK:
		return
	multiplayer.multiplayer_peer = peer
	if not multiplayer.peer_connected.is_connected(_peer_connected):
		multiplayer.peer_connected.connect(_peer_connected)
		multiplayer.peer_disconnected.connect(_peer_disconnected)
	players[1] = my_data.duplicate()
	players_updated.emit()


func join(ip: String, port: int = DEFAULT_PORT) -> void:
	var peer := ENetMultiplayerPeer.new()
	peer.create_client(ip, port)
	multiplayer.multiplayer_peer = peer
	# Reconectar (sair e voltar) não pode ligar os sinais de novo
	if not multiplayer.connected_to_server.is_connected(_connected_ok):
		multiplayer.connected_to_server.connect(_connected_ok)
		multiplayer.connection_failed.connect(_connected_fail)
		multiplayer.server_disconnected.connect(_server_disc)


func disconnect_game() -> void:
	multiplayer.multiplayer_peer = null
	players.clear()
	disconnected.emit()


# ── Server ────────────────────────────────────────────────────────────────────

func _peer_connected(_id: int) -> void:
	pass  # Waits for client to call _register


func _peer_disconnected(id: int) -> void:
	var data: Dictionary = players.get(id, {})
	players.erase(id)
	player_left.emit(id, data)
	_sync_players.rpc(players)


# ── Client ────────────────────────────────────────────────────────────────────

func _connected_ok() -> void:
	connected_to_server.emit()
	_register.rpc_id(1, my_data)


func _connected_fail() -> void:
	multiplayer.multiplayer_peer = null
	connection_failed.emit()


func _server_disc() -> void:
	multiplayer.multiplayer_peer = null
	players.clear()
	server_disconnected.emit()


# ── RPCs ──────────────────────────────────────────────────────────────────────

# Client → Server: "here's my data"
@rpc("any_peer", "call_remote", "reliable")
func _register(data: Dictionary) -> void:
	var id := multiplayer.get_remote_sender_id()
	data["uid"] = _unique_uid(id, str(data.get("uid", "")))
	data.erase("bot")  # só o host cria bots
	var clean := CharacterCatalog.sanitize(
		str(data.get("character", "")), data.get("loadout", []), Session.loadout_mode)
	data["character"] = clean.character
	data["loadout"] = clean.loadout
	players[id] = data
	_sync_players.rpc(players)  # Broadcast updated list to everyone


# Server → All: full player list
@rpc("authority", "call_local", "reliable")
func _sync_players(all_players: Dictionary) -> void:
	players = all_players
	players_updated.emit()


## Garante `uid` único na sala: duas instâncias na MESMA máquina (teste local)
## compartilham o arquivo de identidade e chegariam com o mesmo uid.
func _unique_uid(id: int, uid: String) -> String:
	if uid.is_empty():
		uid = "peer%d" % id
	for other: int in players:
		if other != id and str(players[other].get("uid", "")) == uid:
			return "%s-%d" % [uid, id]
	return uid
