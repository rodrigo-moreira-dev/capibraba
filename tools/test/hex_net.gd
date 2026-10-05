extends SceneTree

## hex_net.gd - teste de rede do 「六 · Hexpunch」 (host + cliente, ENet 127.0.0.1).
##
## Uso (2 processos; o cliente sobe ~1 s depois):
##   godot --headless --path . --script res://tools/test/hex_net.gd -- host
##   godot --headless --path . --script res://tools/test/hex_net.gd -- client
##
## Verifica:
##   - o cliente recebe o estado e vê o MESMO tabuleiro/vidas (hash do espelho =
##     hash do host, a cada snapshot);
##   - o cliente controla só o próprio peão (o passo pedido acontece no host);
##   - um cliente que tenta empurrar/matar SEM passar pelo host não consegue:
##     entrada em nome de outro peão é rejeitada; evento/snapshot forjado pelo
##     cliente é ignorado pelo host (só o peer 1 manda estado);
##   - o reflexo (parry) validado no host chega igual nos dois lados.
##
## Modo co-op 五行: acrescente "wuxing" nos dois processos
##   ... hex_net.gd -- host wuxing   /   ... hex_net.gd -- client wuxing
## e o roteiro verifica: elemento escolhido no lobby replicado; onda validada no
## host igual nos dois lados; 生/克 forjado pelo cliente barrado; troca legítima
## de elemento passando pelo host; crédito de queda para o ELEMENTO da onda.

const ARENA := "res://scenes/levels/hex_arena.tscn"
const TEST_PORT := 7360

var role := ""
var phase := 0
var t := 0.0
var fails := 0
var cid := 0
var pressed := false
var host_parry := {}
var lives_before := 0
var start_hex := Vector2i.ZERO
var hash_ok := 0
var hash_bad := 0
var wx := false
var host_wave := {}
var seen_wave := {}               ## cliente: 1ª bola de onda vista no espelho
var wave_seen_at := -1.0          ## cliente: quando o evento `wave` chegou
var parry_seen_at := -1.0         ## cliente: quando o evento `parry` chegou
var lives_mark := 0


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	role = args[0] if args.size() > 0 else "host"
	wx = args.has("wuxing")
	await process_frame
	var nm = root.get_node("NetworkManager")
	nm.my_data["name"] = role.to_upper()
	if wx:
		root.get_node("GameSettings").selected_mode = "wuxing_hexpunch"
		nm.my_data["element"] = 3   # o cliente escolhe 金 no "lobby"
	# Porta própria de teste: não colide com uma partida aberta no editor (7350)
	if role == "host":
		nm.host(TEST_PORT)
	else:
		nm.join("127.0.0.1", TEST_PORT)


func _check(label: String, ok: bool) -> void:
	if not ok:
		fails += 1
	print("[%s] %s  %s" % [role, "OK " if ok else "XX ", label])


func _mgr():
	if current_scene == null:
		return null
	return current_scene.get_node_or_null("HexManager")


func _process(delta: float) -> bool:
	t += delta
	if t > 40.0:
		_check("timeout na fase %d" % phase, false)
		_finish()
	var nm = root.get_node("NetworkManager")
	if wx:
		if role == "host":
			_host_wx(nm)
		else:
			_client_wx(nm)
	elif role == "host":
		_host(nm)
	else:
		_client(nm)
	return false


func _finish() -> void:
	print("[%s] RESULTADO: %s (%d falhas)" % [role, "OK" if fails == 0 else "FALHOU", fails])
	quit()


# ── HOST ──────────────────────────────────────────────────────────────────────

func _host(nm) -> void:
	var mgr = _mgr()
	match phase:
		0:
			for id in nm.players:
				if id != 1:
					cid = id
			if cid != 0:
				phase = 1
				t = 0.0
		1:
			if t > 1.5:
				change_scene_to_file(ARENA)
				phase = 2
				t = 0.0
		2:
			if mgr and mgr._ready_peers.has(cid) and t > 1.0:
				# Bots parados; posições conhecidas para o roteiro
				mgr._brains.clear()
				var s = mgr.sim
				for pid in s.pawns:
					s.set_held(pid, -1)
					s.pawns[pid].invuln_until = 0.0
				s.balls.clear()
				_place(s, 1, Vector2i(-3, 0), 0)
				_place(s, cid, Vector2i(0, 3), 4)
				var bots: Array = s._sorted_pids().filter(func(p): return s.pawns[p].is_bot)
				_place(s, bots[0], Vector2i(3, 0), 3)
				for i in range(1, bots.size()):
					_place(s, bots[i], Vector2i(-2 + i, -4), 1)
				phase = 3
				t = 0.0
		3:
			# Cliente vai pedir um passo e tentar forjar; esperamos ele
			if t > 3.0:
				_check("entrada em nome de outro peão foi REJEITADA no host (%d)" % mgr.rejected, mgr.rejected >= 1)
				var bot2 = mgr.sim.pawns.values().filter(func(p): return p.is_bot)[0]
				_check("evento/snapshot forjado pelo cliente não mudou o host (vidas do bot = %d)" % bot2.lives, bot2.lives == 3)
				# Roteiro do parry: bot chuta T1 contra o host, host apara
				var s = mgr.sim
				var bot_pid: int = bot2.pid
				s.press(bot_pid, "ball")
				phase = 4
				t = 0.0
		4:
			if t > 0.1:
				var bot_pid: int = mgr.sim.pawns.values().filter(func(p): return p.is_bot)[0].pid
				mgr.sim.release(bot_pid, "ball")
				phase = 5
				t = 0.0
		5:
			var s = mgr.sim
			for b in s.balls.values():
				if b.hex == Vector2i(-2, 0) and not pressed:
					mgr.send_press(1, "punch", true)
					pressed = true
			for e in mgr.last_events:
				if e.t == "parry":
					host_parry = e
			if not host_parry.is_empty():
				print("[host] parry: bola=%d dir=%d vel=%.2f dono_antes=%d" % [host_parry.ball, host_parry.dir, host_parry.speed, host_parry.from_owner])
				_check("host aparou e refletiu (dir=%d, vel ×1,6 = %.2f)" % [host_parry.dir, host_parry.speed],
					host_parry.dir == 0 and is_equal_approx(host_parry.speed, 7.2))
				phase = 6
				t = 0.0
			elif t > 4.0:
				_check("roteiro do parry aconteceu no host", false)
				phase = 6
				t = 0.0
		6:
			if t > 2.5:
				_finish()


func _place(s, pid: int, hex: Vector2i, facing: int) -> void:
	var p = s.pawns.get(pid)
	if p:
		p.hex = hex
		p.facing = facing
		p.in_play = true
		p.eliminated = false


# ── CLIENTE ───────────────────────────────────────────────────────────────────

func _client(nm) -> void:
	if phase == 0:
		if nm.players.size() >= 2:
			change_scene_to_file(ARENA)
			phase = 1
			t = 0.0
		return
	var mgr = _mgr()
	if mgr == null:
		return
	var me := root.multiplayer.get_unique_id()
	# Hash do espelho == hash do host, snapshot a snapshot
	if mgr._got_snapshot:
		if mgr.sim.state_hash() == mgr.host_hash:
			hash_ok += 1
		else:
			hash_bad += 1
	match phase:
		1:
			if mgr._got_snapshot and mgr.get_view(me) != null and t > 4.5:
				var v = mgr.get_view(me)
				_check("cliente recebeu o estado e tem o próprio peão (autoridade local)", v.is_multiplayer_authority())
				start_hex = mgr.sim.pawns[me].hex
				# O peão local reenvia o teclado (vazio) a cada 0,1 s: desliga-o para o
				# teste ser quem segura a direção
				v.set_physics_process(false)
				mgr.send_input(me, 0, 0)       # segura L
				phase = 2
				t = 0.0
		2:
			if t > 0.45:
				mgr.send_input(me, -1, 0)
				phase = 3
				t = 0.0
		3:
			if t > 0.4:
				var now_hex: Vector2i = mgr.sim.pawns[me].hex
				_check("o passo pedido pelo cliente aconteceu no host (%s → %s)" % [start_hex, now_hex], now_hex != start_hex)
				# Tentativas de trapaça
				var bot_pid := 0
				for p in mgr.sim.pawns.values():
					if p.is_bot:
						bot_pid = p.pid
						break
				mgr._rx_press.rpc_id(1, bot_pid, "punch", true)          # em nome do bot
				mgr._rx_input.rpc_id(1, bot_pid, 3, 3)                    # em nome do bot
				mgr._rx_events.rpc_id(1, [{"t": "damage", "pid": bot_pid, "lives": 0}])
				phase = 4
				t = 0.0
		4:
			var parry := {}
			for e in mgr.last_events:
				if e.t == "parry":
					parry = e
			# O evento (reliable) chega até 1 snapshot antes da bola refletida:
			# espera o espelho alcançar (até 1,5 s)
			if not parry.is_empty() and parry_seen_at < 0.0:
				parry_seen_at = t
			var pb = mgr.sim.balls.get(parry.ball) if not parry.is_empty() else null
			var caught_up: bool = pb != null and pb.dir == parry.dir and pb.owner == 1
			if not parry.is_empty() and (caught_up or t - parry_seen_at > 1.5):
				var b = mgr.sim.balls.get(parry.ball)
				print("[client] parry: bola=%d dir=%d vel=%.2f dono_antes=%d" % [parry.ball, parry.dir, parry.speed, parry.from_owner])
				_check("o parry chegou igual: evento dir=%d e bola espelhada dir=%s, dono=%s" % [parry.dir, b.dir if b else "?", b.owner if b else "?"],
					b != null and b.dir == parry.dir and b.owner == 1 and is_equal_approx(parry.speed, 7.2))
				phase = 5
				t = 0.0
			elif t > 8.0:
				_check("o parry chegou ao cliente", false)
				phase = 5
		5:
			_check("espelho = host em %d de %d snapshots checados" % [hash_ok, hash_ok + hash_bad],
				hash_ok > 10 and hash_bad * 10 < hash_ok)
			_finish()


# ═══════════════════════════════════════════════════════════════════════════════
# 五行 (co-op)
# ═══════════════════════════════════════════════════════════════════════════════

func _host_wx(nm) -> void:
	var mgr = _mgr()
	match phase:
		0:
			for id in nm.players:
				if id != 1:
					cid = id
			if cid != 0:
				phase = 1
				t = 0.0
		1:
			if t > 1.5:
				change_scene_to_file(ARENA)
				phase = 2
				t = 0.0
		2:
			if mgr and mgr._ready_peers.has(cid) and t > 1.0:
				var s = mgr.sim
				_check("host está no modo co-op 五行", s.is_wuxing())
				_check("elemento do cliente veio do lobby (金 = 3)", s.pawns[cid].element == 3)
				mgr._brains.clear()
				for pid in s.pawns:
					s.set_held(pid, -1)
					s.pawns[pid].invuln_until = 9999.0
				# Onda já (em vez de esperar 3 s): adianta o relógio do round
				s.round_started_at = s.now - 2.0
				phase = 3
				t = 0.0
		3:
			for e in mgr.last_events:
				if e.t == "wave":
					host_wave = e
			if not host_wave.is_empty():
				print("[host] onda: idx=%d elemento=%d tier=%d hex=%s" % [host_wave.index, host_wave.element, host_wave.tier, host_wave.hex])
				lives_mark = mgr.sim.team_lives
				phase = 4
				t = 0.0
		4:
			if t > 3.0:
				var s = mgr.sim
				_check("生/克 forjado pelo cliente não mudou as vidas do time (%d)" % s.team_lives, s.team_lives == lives_mark)
				_check("pedido do cliente em nome de outro peão foi REJEITADO (%d)" % mgr.rejected, mgr.rejected >= 1)
				_check("troca de elemento legítima do cliente passou pelo host (金 → 水)", s.pawns[cid].element == 4)
				# Crédito: uma onda de 火 empurra um bot da borda para o abismo
				var bot = s.pawns.values().filter(func(p): return p.is_bot)[0]
				bot.invuln_until = 0.0
				bot.hex = Vector2i(5, 0)
				var b = load("res://scripts/hex/hex_ball.gd").new()
				b.id = 900
				b.element = 1
				b.wave = true
				b.owner = load("res://scripts/hex/hex_wave.gd").owner_of(1)
				b.tier = 1
				b.state = 1
				s.balls[900] = b
				s._explode(b, Vector2i(5, 0), 0)
				_check("crédito da queda foi para o elemento 火 (%s), nenhum peer" % str(s.element_kills),
					s.element_kills.get(1, 0) == 1 and s.kills.values().all(func(k): return k == 0))
				phase = 5
				t = 0.0
		5:
			if t > 2.5:
				_finish()


func _client_wx(nm) -> void:
	if phase == 0:
		if nm.players.size() >= 2:
			change_scene_to_file(ARENA)
			phase = 1
			t = 0.0
		return
	var mgr = _mgr()
	if mgr == null:
		return
	var me := root.multiplayer.get_unique_id()
	if mgr._got_snapshot:
		if mgr.sim.state_hash() == mgr.host_hash:
			hash_ok += 1
		else:
			hash_bad += 1
		if seen_wave.is_empty():
			for b in mgr.sim.balls.values():
				if b.wave:
					seen_wave = {"ball": b.id, "element": b.element, "tier": b.tier}
	match phase:
		1:
			if mgr._got_snapshot and mgr.sim.pawns.has(me) and t > 2.5:
				_check("cliente vê o modo co-op e o próprio elemento replicado (金)",
					mgr.sim.is_wuxing() and mgr.sim.pawns[me].element == 3)
				phase = 2
				t = 0.0
		2:
			var wave := {}
			for e in mgr.last_events:
				if e.t == "wave":
					wave = e
			# O evento (reliable, na hora) chega até 1 snapshot (33 ms) antes da bola:
			# espera a bola aparecer no espelho (até 1,5 s)
			if not wave.is_empty() and wave_seen_at < 0.0:
				wave_seen_at = t
			if not wave.is_empty() and (not seen_wave.is_empty() or t - wave_seen_at > 1.5):
				print("[client] onda: idx=%d elemento=%d tier=%d hex=%s" % [wave.index, wave.element, wave.tier, wave.hex])
				_check("a onda chegou igual: evento e bola espelhada (%s) batem" % str(seen_wave),
					seen_wave.get("ball", -1) == wave.ball and seen_wave.get("element", -1) == wave.element
					and seen_wave.get("tier", -1) == wave.tier)
				# Trapaças: forjar cura 生 e trocar elemento de outro peão
				var bot_pid := 0
				for p in mgr.sim.pawns.values():
					if p.is_bot:
						bot_pid = p.pid
						break
				mgr._rx_events.rpc_id(1, [{"t": "sheng_heal", "pid": me, "healed": true, "team_lives": 5}])
				mgr._rx_press.rpc_id(1, bot_pid, "element", true)
				# Legítimo: o próprio cliente troca de elemento (Tab)
				mgr.send_press(me, "element", true)
				phase = 3
				t = 0.0
			elif t > 8.0:
				_check("a onda chegou ao cliente", false)
				phase = 3
		3:
			if t > 5.0:
				_check("cliente vê a troca de elemento validada (水) e o crédito ao elemento %s" % str(mgr.sim.element_kills),
					mgr.sim.pawns[me].element == 4 and mgr.sim.element_kills.get(1, 0) == 1)
				_check("espelho = host em %d de %d snapshots checados" % [hash_ok, hash_ok + hash_bad],
					hash_ok > 10 and hash_bad * 10 < hash_ok)
				_finish()
