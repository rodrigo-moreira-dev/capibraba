extends SceneTree

## core_net.gd - teste de rede do Núcleo Universal (ENet em 127.0.0.1).
##
## Uso (dois processos; o cliente sobe ~1 s depois):
##   godot --headless --path . --script res://tools/test/core_net.gd -- host
##   godot --headless --path . --script res://tools/test/core_net.gd -- client
##
## Verifica: identidade/autoridade dos nós nos dois lados; o cliente move o
## próprio jogador; o Punch carregado do CLIENTE é resolvido no HOST (stun no
## jogador do host); a quebra de escudo decidida no host chega ao cliente; a
## meditação do cliente (estado sincronizado) regenera o escudo no host e o
## escudo volta no cliente. Itens (N3): o host (Ninja) lança uma shuriken que
## quebra o escudo do cliente (projétil visto nos dois lados); o cliente
## (Demônio) lança o Selo e troca de lugar com o host.

var role := ""
var t := 0.0
var phase := 0
var fails := 0
var x0 := 0.0
var cid := 0
var stage := 0


func _initialize() -> void:
	role = "host" if OS.get_cmdline_user_args().has("host") else "client"
	await process_frame
	var nm = root.get_node("NetworkManager")
	root.get_node("MatchSettings").core_sudden_death_time = 999.0
	nm.my_data = {"name": role.to_upper(), "color_index": 0 if role == "host" else 4, "character": "ninja" if role == "host" else "demonio"}
	if role == "host":
		nm.host()
	else:
		nm.join("127.0.0.1")


func _check(ok: bool, label: String) -> void:
	if not ok:
		fails += 1
	print("[%s] %s   %s" % [role, "OK" if ok else "XX", label])


func _players() -> Node:
	return current_scene.get_node("Players") if current_scene else null


func _node(pid: int) -> Node:
	var pl := _players()
	if pl == null:
		return null
	for c in pl.get_children():
		if c.get("player_index") == pid:
			return c
	return null


func _mgr() -> Node:
	return current_scene.get_node("CoreManager")


func _process(delta: float) -> bool:
	t += delta
	var nm = root.get_node("NetworkManager")
	match phase:
		0:
			if nm.players.size() >= 2:
				phase = 1
				t = 0.0
		1:
			if (role == "client" and t > 0.1) or (role == "host" and t > 1.5):
				change_scene_to_file("res://scenes/levels/core_arena_pontes.tscn")
				phase = 2
				t = 0.0
		2:
			if role == "host" and _players():
				for p in _players().get_children():
					if p.is_bot:
						p.bot_frozen = true
			if t > 3.0:
				var me = _node(root.multiplayer.get_unique_id())
				var lst := []
				for c in _players().get_children():
					lst.append("%s(idx=%s,auth=%d,arch=%s)" % [c.name, c.get("player_index"), c.get_multiplayer_authority(), c.get("archetype")])
				print("[%s] Players: %s" % [role, lst])
				_check(me != null and me.is_multiplayer_authority(), "meu nó existe e é meu")
				for k in nm.players:
					if k != 1 and not nm.players[k].get("bot", false):
						cid = k
				me.test_input = {}
				if role == "host":
					me.global_position = Vector2(150, 147.5)
					me.facing = 1.0
				else:
					x0 = me.global_position.x
					me.test_input = {"x": -1.0}
				phase = 3
				t = 0.0
		3:
			var me = _node(root.multiplayer.get_unique_id())
			if role == "client":
				if t > 0.6 and absf(me.global_position.x - x0) > 10.0:
					me.test_input = {}
					_check(true, "cliente move o próprio jogador")
					me.global_position = Vector2(158, 147.5)
					me.velocity = Vector2.ZERO
					me.facing = -1.0
					phase = 4
					t = 0.0
				elif t > 4.0:
					print("[client] dbg pos=%s x0=%.1f locked=%.2f st=%d alive=%s" % [me.global_position, x0, me._locked, me.state, me.alive])
					_check(false, "cliente move o próprio jogador")
					phase = 4
					t = 0.0
			else:
				phase = 4
				t = 0.0
		4:
			var me = _node(root.multiplayer.get_unique_id())
			if role == "client":
				# Espera o host se posicionar (o cliente carrega a cena antes)
				var h = _node(1)
				if stage == 0:
					if h and h.global_position.distance_to(Vector2(150, 147.5)) < 2.0:
						stage = 1
						t = 0.0
					elif t > 10.0:
						_check(false, "host se posicionou para o punch")
						stage = 1
					return false
				# Carrega o Punch por 0,8 s e solta perto do host
				if t > 0.2 and t < 1.0:
					me.test_input = {"punch_held": true}
					me.facing = -1.0
				elif t >= 1.0:
					me.test_input = {}
					stage = 0
					phase = 5
					t = 0.0
			else:
				var lh: Array = _mgr()._last_hit.get(1, [])
				if lh.size() == 2 and lh[0] == cid:
					_check(true, "punch carregado do cliente acertou o host (resolvido no host)")
					_check(_mgr().has_shield(1), "punch nunca é Dano (escudo do host intacto)")
					var r: String = _mgr().resolve_hit(cid, _mgr().RULES.hit({"dano": true, "origin": Vector2(150, 147.5), "attacker": 1, "source": "teste"}))
					_check(r == "broke", "host quebra o escudo do cliente (%s)" % r)
					phase = 5
					t = 0.0
				elif t > 12.0:
					_check(false, "punch carregado do cliente acertou o host")
					phase = 5
					t = 0.0
		5:
			# Cliente: espera o escudo quebrar e depois voltar (meditação)
			var me = _node(root.multiplayer.get_unique_id())
			if role == "client":
				if me.has_shield and x0 != -1.0 and t < 10.0:
					pass
				elif not me.has_shield and x0 != -1.0:
					_check(true, "quebra do escudo chegou ao cliente")
					x0 = -1.0
					t = 0.0
				elif x0 == -1.0 and me.has_shield:
					_check(t > 2.5, "cliente meditou 3 s e o escudo voltou (%.1f s)" % t)
					_finish()
				elif t > 10.0:
					_check(false, "escudo do cliente (quebra/volta) — has=%s" % me.has_shield)
					_finish()
			else:
				if _mgr().has_shield(cid) and t > 1.0:
					_check(true, "host regenerou o escudo do cliente pela meditação (%.1f s)" % t)
					_finish()
				elif t > 10.0:
					_check(false, "host regenerou o escudo do cliente pela meditação")
					_finish()
		7:
			_items_phase()
		6:
			if t > 1.5:
				quit(0 if fails == 0 else 1)
	return false


## Itens em rede: shuriken do host → cliente; Selo do cliente → troca com o host.
func _items_phase() -> void:
	var me = _node(root.multiplayer.get_unique_id())
	if role == "client":
		match stage:
			0:
				if t > 0.5:
					me.global_position = Vector2(184, 147.5)
					me.velocity = Vector2.ZERO
					me.facing = -1.0
					stage = 1
			1:
				if current_scene.get_node("Effects").get_children().any(func(c): return String(c.name).begins_with("Proj_")):
					_check(true, "cliente vê o projétil do host (shuriken)")
					stage = 2
				elif t > 9.0:
					_check(false, "cliente vê o projétil do host (shuriken)")
					stage = 2
			2:
				if not me.has_shield:
					_check(true, "shuriken do host quebrou o escudo do cliente")
					stage = 3
					t = 0.0
				elif t > 9.0:
					_check(false, "shuriken do host quebrou o escudo do cliente")
					stage = 3
					t = 0.0
			3:
				if t > 1.0:
					me.test_input = {"utility": true, "utility_held": true, "x": -1.0}
					stage = 4
			4:
				# Solta só depois que o item leu o botão (a física pode não ter rodado)
				if me.get_item("selo").cooldown > 0.0:
					me.test_input = {}
					stage = 5
					t = 0.0
			5:
				if me.global_position.x < 150.0:
					_check(true, "Selo do cliente trocou de lugar com o host (%.0f)" % me.global_position.x)
					_finish(true)
				elif t > 4.0:
					_check(false, "Selo do cliente trocou de lugar com o host (x=%.0f)" % me.global_position.x)
					_finish(true)
	else:
		var other = _node(cid)
		match stage:
			0:
				me.global_position = Vector2(134, 147.5)
				me.velocity = Vector2.ZERO
				me.facing = 1.0
				if other and other.global_position.distance_to(Vector2(184, 147.5)) < 3.0 and t > 1.0:
					me.test_input = {"utility": true, "utility_held": true, "x": 1.0}
					stage = 1
				elif t > 9.0:
					_check(false, "cliente se posicionou para a shuriken")
					_finish(true)
			1:
				if me.get_item("armas_ninja")._cd_shu > 0.0:
					me.test_input = {}
					stage = 2
					t = 0.0
			2:
				if me.global_position.x > 170.0 and other and other.global_position.x < 150.0:
					_check(true, "host: Selo do cliente trocou os dois de lugar")
					_finish(true)
				elif t > 12.0:
					_check(false, "host: Selo do cliente trocou os dois de lugar (host x=%.0f)" % me.global_position.x)
					_finish(true)


func _finish(done := false) -> void:
	if not done:
		phase = 7
		t = 0.0
		return
	print("[%s] RESULTADO: %s" % [role, "OK (0 falhas)" if fails == 0 else "FALHOU (%d)" % fails])
	phase = 6
	t = 0.0
