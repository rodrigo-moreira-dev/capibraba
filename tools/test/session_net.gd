extends SceneTree

## session_net.gd - teste de ponta a ponta da Sessão (fase C0), ENet em 127.0.0.1.
##
## Uso (3 processos; ver docs/composicao.md §6):
##   godot --headless --path . --script res://tools/test/session_net.gd -- host
##   godot --headless --path . --script res://tools/test/session_net.gd -- a
##   godot --headless --path . --script res://tools/test/session_net.gd -- b   (≈7 s depois)
## Acrescente "hellball" depois do papel (nos 3 processos) para usar o mapa do
## Hellball em vez do Ninjas (a partida termina pela lava em vez da kunai), ou
## "nucleo" para usar a arena do Núcleo Universal (Pontes de Pedra).
##
## Roteiro: A entra → host abre a sessão → A escolhe Demônio (host valida) →
## mapa carrega com barreira de cena → B entra no meio e vira ESPECTADOR (vê os
## ninjas) → fim do mapa: todos voltam ao lobby SEM desconectar, A pontua 6
## (vitória 3 + 3 abates) → A cai e volta com o placar → host cai → A e B vão ao
## menu com o placar preservado. Cada checagem imprime "OK"/"XX".

var role := ""
var phase := 0
var t := 0.0
var a_id := 0
var b_id := 0
var fails := 0
var hellball := false
var nucleo := false
var arena := "NinjaArena"

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	role = args[0] if args.size() > 0 else "host"
	hellball = args.has("hellball")
	nucleo = args.has("nucleo")
	arena = "Pico8Arena" if hellball else ("CoreArena" if nucleo else "NinjaArena")
	await process_frame
	var nm = root.get_node("NetworkManager")
	nm.my_data["name"] = role.to_upper()
	nm.my_data["uid"] = "teste-" + role   # uid distinto por processo (mesma máquina)
	if role == "host":
		nm.host()
	else:
		nm.join("127.0.0.1")

func _check(label: String, ok: bool) -> void:
	if not ok: fails += 1
	print("[%s] %s  %s" % [role, "OK " if ok else "XX ", label])

func _scene() -> String:
	return String(current_scene.name) if current_scene else ""

func _process(delta: float) -> bool:
	t += delta
	var nm = root.get_node("NetworkManager")
	var ses = root.get_node("Session")
	if t > 60.0:
		_check("timeout na fase %d" % phase, false)
		quit()
	match role:
		"host": _host(nm, ses)
		"a": _client_a(nm, ses)
		"b": _client_b(nm, ses)
	return false

func _host(nm, ses) -> void:
	# Núcleo: bots congelados (os 8 arquétipos se matam sozinhos e roubariam abates)
	if nucleo and _scene() == arena and phase >= 3 and phase <= 5:
		for p in current_scene.get_node("Players").get_children():
			if p.get("is_bot"):
				p.bot_frozen = true
	match phase:
		0:
			for id in nm.players:
				if id != 1: a_id = id
			if a_id != 0:
				ses.begin(); phase = 1; t = 0.0
		1:
			if _scene() == "SessionLobby" and t > 1.0:
				ses.set_config("playlist", "character", ["hellball_passarela" if hellball else ("core_pontes" if nucleo else "ninjas_templo")]); phase = 2; t = 0.0
		2:
			if nm.players.get(a_id, {}).get("character", "") == "demonio":
				_check("host validou o perfil do A (loadout = itens do Demônio)",
					nm.players[a_id].loadout == ["bola_de_fogo", "selo", "espelho"])
				ses.start_next_map(); phase = 3; t = 0.0
		3:
			if _scene() == arena and current_scene.get_node("Players").get_child_count() >= 4:
				_check("%s carregou e spawnou 4 jogadores depois da barreira" % arena, true)
				phase = 4; t = 0.0
		4:
			for id in nm.players:
				if id != 1 and id != a_id and not nm.players[id].get("bot", false): b_id = id
			if b_id != 0 and ses.spectators.has(b_id) and ses._ready_peers.has(b_id):
				_check("B entrou no meio como espectador e carregou a cena", true)
				_check("B não ganhou personagem", current_scene.get_node("Players").get_child_count() == 4)
				phase = 5; t = 0.0
		5:
			if t > 2.0:
				if nucleo:
					var mgr = current_scene.get_node("CoreManager")
					mgr._target_wins = 1
					for p in current_scene.get_node("Players").get_children():
						if p.player_index != a_id:
							mgr._kill(p.player_index, a_id, Vector2.RIGHT)
				elif hellball:
					var mgr = current_scene.get_node("Pico8Manager")
					for p in current_scene.get_node("Players").get_children():
						if p.player_index != a_id:
							for i in 10:
								mgr.on_player_lava_touch(p.player_index, a_id)
				else:
					var mgr = current_scene.get_node("NinjaManager")
					mgr._target_wins = 1
					for p in current_scene.get_node("Players").get_children():
						if p.player_index != a_id:
							mgr._kill(p.player_index, a_id, Vector2.RIGHT)
				phase = 6; t = 0.0
		6:
			if _scene() == "SessionLobby":
				var s = ses.scores.get("teste-a", {})
				_check("voltou ao lobby sem desconectar (A ainda na sala)", nm.players.has(a_id))
				_check("A pontuou 6 (vitória 3 + 3 abates): %s" % s.get("points", -1), s.get("points", -1) == 6)
				_check("bots saíram da lista entre mapas", nm.players.values().all(func(d): return not d.get("bot", false)))
				phase = 7; t = 0.0
		7:
			if not ses.scores.get("teste-a", {}).get("online", true):
				_check("A saiu: placar guardado como offline", ses.scores["teste-a"].points == 6)
				phase = 8; t = 0.0
		8:
			if ses.scores.get("teste-a", {}).get("online", false):
				_check("A voltou e recuperou os 6 pontos", ses.scores["teste-a"].points == 6)
				phase = 9; t = 0.0
		9:
			if t > 1.5:
				print("[host] RESULTADO: %s (%d falhas) — saindo (simula queda do host)" % ["OK" if fails == 0 else "FALHOU", fails])
				quit()

func _client_a(nm, ses) -> void:
	match phase:
		0:
			if _scene() == "SessionLobby":
				ses.set_profile("demonio", []); phase = 1; t = 0.0
		1:
			if _scene() == arena:
				phase = 2; t = 0.0
		2:
			if t > 2.5:
				var me = null
				for p in current_scene.get_node("Players").get_children():
					if p.player_index == root.multiplayer.get_unique_id(): me = p
				_check("A tem o próprio personagem com autoridade local", me != null and me.is_multiplayer_authority())
				phase = 3; t = 0.0
		3:
			if _scene() == "SessionLobby":
				_check("A voltou ao lobby da sessão", true)
				phase = 31; t = 0.0
		31:
			if t > 1.5:  # dá tempo ao host de checar A na sala antes de cair
				nm.disconnect_game(); phase = 4; t = 0.0
		4:
			if t > 1.5:
				nm.join("127.0.0.1"); phase = 5; t = 0.0
		5:
			if _scene() == "SessionLobby" and ses.active:
				_check("A reentrou na sessão", ses.scores.get("teste-a", {}).get("points", -1) == 6)
				phase = 6; t = 0.0
		6:
			if _scene() == "MainMenu":
				var sc = ses.last_summary.get("scores", {})
				_check("host caiu → menu com placar preservado (A=%s)" % sc.get("teste-a", {}).get("points", "?"),
					sc.get("teste-a", {}).get("points", -1) == 6)
				print("[a] RESULTADO: %s (%d falhas)" % ["OK" if fails == 0 else "FALHOU", fails])
				quit()

func _client_b(nm, ses) -> void:
	match phase:
		0:
			if _scene() == arena:
				phase = 1; t = 0.0
		1:
			if t > 1.5:
				var n: int = current_scene.get_node("Players").get_child_count()
				_check("B (espectador) vê os %d jogadores da partida" % n, n == 4)
				phase = 2; t = 0.0
		2:
			if _scene() == "SessionLobby":
				_check("B foi ao lobby com os demais", true)
				phase = 3; t = 0.0
		3:
			if _scene() == "MainMenu":
				_check("host caiu → B no menu", ses.last_summary.has("scores"))
				print("[b] RESULTADO: %s (%d falhas)" % ["OK" if fails == 0 else "FALHOU", fails])
				quit()
