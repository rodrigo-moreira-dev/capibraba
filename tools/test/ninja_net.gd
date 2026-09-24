extends SceneTree

## ninja_net.gd - teste de rede do minigame Ninjas (ENet em 127.0.0.1).
##
## Uso (dois processos; o cliente sobe ~1 s depois):
##   godot --headless --path . --script res://tools/test/ninja_net.gd -- host
##   godot --headless --path . --script res://tools/test/ninja_net.gd -- client
##
## Verifica: identidade/autoridade dos nós nos dois lados, o cliente controla o
## próprio ninja, o pedido de shuriken do cliente é validado pelo host e a
## contagem volta sincronizada (esperado 2).
var role := ""
var t := 0.0
var phase := 0
var cid := 0
var x0 := 0.0

func _initialize() -> void:
	role = "host" if OS.get_cmdline_user_args().has("host") else "client"
	await process_frame
	var nm = root.get_node("NetworkManager")
	nm.my_data = {"name": role.to_upper(), "color_index": 0 if role == "host" else 4}
	if role == "host":
		nm.host()
	else:
		nm.join("127.0.0.1")

func _process(delta: float) -> bool:
	t += delta
	var nm = root.get_node("NetworkManager")
	match phase:
		0:
			if nm.players.size() >= 2:
				phase = 1
				t = 0.0
		1:
			if role == "client" and t > 0.1:
				change_scene_to_file("res://scenes/levels/ninja_arena.tscn"); phase = 2; t = 0.0
			elif role == "host" and t > 1.5:
				change_scene_to_file("res://scenes/levels/ninja_arena.tscn"); phase = 2; t = 0.0
		2:
			if role == "host" and current_scene:
				for p in current_scene.get_node("Players").get_children():
					if p.is_bot: p._locked = 999.0
			if t > 3.0:
				var me = _node(root.multiplayer.get_unique_id())
				var lst := []
				for c in current_scene.get_node("Players").get_children():
					lst.append("%s(idx=%s,auth=%d,bot=%s)" % [c.name, c.get("player_index"), c.get_multiplayer_authority(), c.get("is_bot")])
				print("[%s] Players: %s" % [role, lst])
				if role == "client":
					print("[client] meu nó existe=%s autoridade_local=%s peers=%s" % [me != null, me.is_multiplayer_authority() if me else false, nm.players.keys()])
					x0 = me.global_position.x
					Input.action_press("move_right")
				phase = 3; t = 0.0
		3:
			if t > 0.8:
				Input.action_release("move_right")
				if role == "client":
					var me = _node(root.multiplayer.get_unique_id())
					print("[client] andou %.1f px" % (me.global_position.x - x0))
					Input.action_press("ninja_throw")
				phase = 4; t = 0.0
		4:
			if t > 0.1:
				Input.action_release("ninja_throw")
			if t > 1.2:
				if role == "host":
					for p in current_scene.get_node("Players").get_children():
						if not p.is_bot and p.player_index != 1:
							var mgr = current_scene.get_node("NinjaManager")
							print("[host] cliente %d pos=%s shurikens(host)=%d" % [p.player_index, p.global_position.round(), mgr._shurikens.get(p.player_index, -1)])
				else:
					var me = _node(root.multiplayer.get_unique_id())
					print("[client] meus shurikens=%d (esperado 2)  pos=%s" % [me.shurikens, me.global_position.round()])
				phase = 5; t = 0.0
		5:
			if t > 1.0:
				quit()
	return false

func _node(id: int):
	if current_scene == null: return null
	for p in current_scene.get_node("Players").get_children():
		if p.player_index == id: return p
	return null
