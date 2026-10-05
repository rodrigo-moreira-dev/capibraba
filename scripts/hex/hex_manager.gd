extends Node
class_name HexManager

## HexManager - regras e rede do 「六 · Hexpunch」.
##
## HOST: dono do HexSim. Roda o tick fixo (60 Hz), os bots, valida as entradas
## dos clientes (remetente = dono do peão — Invariant N2) e transmite:
##   - snapshot do estado (30 Hz, unreliable_ordered) — vidas, hexágonos,
##     facing, carga, tier, bolas, células: tudo replicado (N3);
##   - eventos do tick (reliable) — para efeitos e som em todos os peers.
## CLIENTE: só manda entrada (direção segurada, mira, apertos) e desenha o
## espelho. Nenhum cliente decide dano, empurrão, morte ou troca (N1).
##
## Rede só por RPC (sem MultiplayerSpawner/Synchronizer): os nós dos peões são
## criados localmente a partir do roster do snapshot. Handshake de cena: o
## cliente avisa "pronto" e o host só lhe manda snapshot/evento depois (lição da
## fase C0, docs/composicao.md §6).
##
## Sem peer (F6 no editor): 1 humano + 3 bots, tudo local.

const Grid := preload("res://scripts/hex/hex_grid.gd")
const Sim := preload("res://scripts/hex/hex_sim.gd")
const Ball := preload("res://scripts/hex/hex_ball.gd")
const Art := preload("res://scripts/hex/hex_art.gd")
const Player := preload("res://scripts/hex/hex_player.gd")
const Wx := preload("res://scripts/hex/hex_wuxing.gd")
const Wave := preload("res://scripts/hex/hex_wave.gd")
const COOP_ROUNDS := 2               ## 五行: melhor de 3 (rounds_to_win = 2)
const PLAYER_SCENE := preload("res://scenes/player/hex_player.tscn")

const DEFAULT_ROUNDS := 5
const ROUND_GAP := 2.5
const SNAPSHOT_EVERY := 2            ## ticks (60 Hz → 30 Hz)
const READY_RETRY := 0.3

## Prioridade de som (Invariant G5: nunca 3+ sons grandes no mesmo tick).
const SOUND_PRIORITY := ["eliminated", "fall", "perfect", "explosion", "parry", "clash",
	"punch_hit", "blast_hit", "overcharge", "kick", "dash", "punch", "conjure", "tier",
	"deflect", "blocked", "step"]

@onready var _level = $".."         ## HexLevel (sem tipo: membros do script)
@onready var _pawns_node: Node2D = $"../Pawns"
@onready var _fx_node: Node2D = $"../Effects"

var sim: Sim                         ## host: autoritativo · cliente: espelho
var target_wins := DEFAULT_ROUNDS
var rejected := 0                    ## RPCs de entrada rejeitadas (testes)
var last_events: Array = []          ## últimos eventos recebidos (testes)
var host_hash := 0                   ## hash enviado pelo host no snapshot

var _brains := {}                    ## pid -> BotBrain (host)
## Bots agindo? (host) — toggle na tela ou tecla B. Pausados, ficam parados no
## lugar (continuam no jogo: dá para socar, empurrar e testar combos neles).
var bots_enabled := true
var _bot_toggle: CheckButton
## 五行 Wǔxíng (co-op contra ondas) em vez do PvP. Host: vem do modo escolhido;
## cliente: vem do snapshot (sim.mode).
var coop := false
var _wx_label: Label
var _ready_peers: Array = []         ## clientes com a cena pronta (host)
var _got_snapshot := false           ## cliente
var _retry := 0.0
var _round_timer := -1.0
var _match_over := false
var _snap_tick := 0


func _ready() -> void:
	add_to_group("hex_manager")
	coop = GameSettings.selected_mode == "wuxing_hexpunch"
	GameSettings.selected_mode = "wuxing_hexpunch" if coop else "hexpunch"
	sim = Sim.new()
	_level.sim = sim
	_build_wx_panel()
	if not _is_host():
		return
	target_wins = MatchSettings.rounds_to_win if MatchSettings.rounds_to_win > 0 else DEFAULT_ROUNDS
	if coop:
		sim.set_wuxing()
		target_wins = COOP_ROUNDS
	_setup_roster()
	sim.start_round()
	_after_step(sim.take_events())
	NetworkManager.players_updated.connect(_on_players_updated)
	await get_tree().process_frame
	_play_intro()
	_update_hud()
	if not _brains.is_empty():
		_build_bot_toggle()


func _is_host() -> bool:
	return not multiplayer.has_multiplayer_peer() or multiplayer.is_server()


# ═══════════════════════════════════════════════════════════════════════════════
# ROSTER (host)
# ═══════════════════════════════════════════════════════════════════════════════

func _setup_roster() -> void:
	if NetworkManager.players.is_empty():
		NetworkManager.players[1] = NetworkManager.my_data.duplicate()
	for id: int in NetworkManager.players.keys():
		if NetworkManager.players[id].get("bot", false):
			NetworkManager.players.erase(id)
	var next_id := 2
	var n_bots := 0
	while NetworkManager.players.size() < 4:
		while NetworkManager.players.has(next_id):
			next_id += 1
		n_bots += 1
		NetworkManager.players[next_id] = {"name": "Bot %d" % n_bots,
			"color_index": (n_bots + 1) % 6, "bot": true}
		next_id += 1
	if multiplayer.has_multiplayer_peer() and n_bots > 0:
		NetworkManager._sync_players.rpc(NetworkManager.players)
	var ids: Array = NetworkManager.players.keys()
	ids.sort()
	for i in ids.size():
		_add_pawn(ids[i], i)


func _add_pawn(pid: int, slot: int) -> void:
	var data: Dictionary = NetworkManager.players.get(pid, {})
	var bot: bool = data.get("bot", false)
	var p := sim.add_pawn(pid, bot, slot % 6, int(data.get("color_index", slot)) % 6)
	if coop:
		# Elemento escolhido no lobby; sem escolha (bots/F6), um por vaga
		p.element = posmod(int(data.get("element", slot)), Wx.COUNT)
	if bot:
		_brains[pid] = Player.BotBrain.new(pid)


## Late joiner: entra eliminado (assiste) e joga a partir do próximo round.
## Quem sai é removido do sim.
func _on_players_updated() -> void:
	if not is_inside_tree() or not _is_host():
		return
	for pid in sim.pawns.keys():
		if not NetworkManager.players.has(pid):
			sim.remove_pawn(pid)
	var ids: Array = NetworkManager.players.keys()
	ids.sort()
	for pid in ids:
		if not sim.pawns.has(pid):
			_add_pawn(pid, sim.pawns.size())
			var p: Sim.Pawn = sim.pawns[pid]
			p.eliminated = true
			p.in_play = false


# ═══════════════════════════════════════════════════════════════════════════════
# TICK (host)
# ═══════════════════════════════════════════════════════════════════════════════

func _physics_process(delta: float) -> void:
	if not _is_host():
		_client_tick(delta)
		_sync_views()
		return
	if _match_over:
		_sync_views()
		return
	if sim.round_over:
		_round_timer -= delta
		if _round_timer <= 0.0 and _round_timer > -1.0:
			_round_timer = -1.0
			sim.start_round()
			_after_step(sim.take_events())
		_sync_views()
		_send_snapshot()
		return
	if bots_enabled:
		for pid in _brains:
			(_brains[pid] as Player.BotBrain).think(sim)
	sim.step()
	_after_step(sim.take_events())
	_sync_views()
	_snap_tick += 1
	if _snap_tick % SNAPSHOT_EVERY == 0:
		_send_snapshot()


func _after_step(evts: Array) -> void:
	if evts.is_empty():
		return
	last_events.append_array(evts)
	if last_events.size() > 200:
		last_events = last_events.slice(last_events.size() - 200)
	for e in evts:
		if e.t == "round_end":
			_on_round_end(e)
	_broadcast_events(evts)
	_play_events(evts)


func _on_round_end(e: Dictionary) -> void:
	_update_hud()
	if e.get("coop", false):
		if sim.team_wins >= target_wins or sim.island_wins >= target_wins:
			_match_over = true
			var team_won := sim.team_wins >= target_wins
			_broadcast("_rx_coop_end", [team_won])
			_rx_coop_end(team_won)
			return
		_round_timer = ROUND_GAP
		return
	var w: int = e.winner
	if w != -1 and sim.wins.get(w, 0) >= target_wins:
		_match_over = true
		_broadcast("_rx_match_end", [w])
		_rx_match_end(w)
		return
	_round_timer = ROUND_GAP


# ═══════════════════════════════════════════════════════════════════════════════
# TOGGLE DOS BOTS (host)
# ═══════════════════════════════════════════════════════════════════════════════

func set_bots_enabled(on: bool) -> void:
	if not _is_host() or on == bots_enabled:
		return
	bots_enabled = on
	if not on:
		# Param no lugar: soltam a direção e a bola (senão ela explode na mão)
		for pid in _brains:
			sim.set_held(pid, -1)
			var p: Sim.Pawn = sim.pawns.get(pid)
			if p and p.ball_id != 0:
				sim.release(pid, "ball")
	if _bot_toggle:
		_bot_toggle.set_pressed_no_signal(on)
	_announce("Bots ativos" if on else "Bots pausados", 1.5)


func _build_bot_toggle() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 5
	add_child(layer)
	_bot_toggle = CheckButton.new()
	_bot_toggle.text = "Bots ativos  [B]"
	_bot_toggle.button_pressed = bots_enabled
	# Sem foco: Espaço/Enter continuam sendo dash, não "clicam" o toggle
	_bot_toggle.focus_mode = Control.FOCUS_NONE
	_bot_toggle.add_theme_font_size_override("font_size", 14)
	_bot_toggle.add_theme_color_override("font_color", Color.WHITE)
	_bot_toggle.add_theme_color_override("font_outline_color", Color.BLACK)
	_bot_toggle.add_theme_constant_override("outline_size", 6)
	_bot_toggle.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_bot_toggle.position = Vector2(-190, 8)
	_bot_toggle.toggled.connect(set_bots_enabled)
	var anchor := Control.new()
	anchor.set_anchors_preset(Control.PRESET_FULL_RECT)
	anchor.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(anchor)
	anchor.add_child(_bot_toggle)


func _unhandled_input(event: InputEvent) -> void:
	if _brains.is_empty() or not _is_host():
		return
	if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_B:
		set_bots_enabled(not bots_enabled)
		get_viewport().set_input_as_handled()


## O ponteiro está sobre a interface? (o clique no toggle não vira soco/bola)
func pointer_over_ui() -> bool:
	if _bot_toggle == null or not _bot_toggle.is_visible_in_tree():
		return false
	return _bot_toggle.get_global_rect().has_point(_bot_toggle.get_viewport().get_mouse_position())


# ═══════════════════════════════════════════════════════════════════════════════
# REDE
# ═══════════════════════════════════════════════════════════════════════════════

## Cliente → host: estado segurado (direção, mira). Unreliable: o mais novo vale.
func send_input(pid: int, held: int, aim: int) -> void:
	if _is_host():
		_apply_input(1, pid, held, aim)
	else:
		_rx_input.rpc_id(1, pid, held, aim)


## Cliente → host: apertos (soco, dash, bola) — reliable.
func send_press(pid: int, action: String, pressed: bool) -> void:
	if _is_host():
		_apply_press(1, pid, action, pressed)
	else:
		_rx_press.rpc_id(1, pid, action, pressed)


@rpc("any_peer", "call_remote", "unreliable_ordered")
func _rx_input(pid: int, held: int, aim: int) -> void:
	if _is_host():
		_apply_input(multiplayer.get_remote_sender_id(), pid, held, aim)


@rpc("any_peer", "call_remote", "reliable")
func _rx_press(pid: int, action: String, pressed: bool) -> void:
	if _is_host():
		_apply_press(multiplayer.get_remote_sender_id(), pid, action, pressed)


## N2: só o dono do peão (peer id == pid, humano) controla o peão.
func _valid_sender(sender: int, pid: int) -> bool:
	var p: Sim.Pawn = sim.pawns.get(pid)
	if p == null or p.is_bot:
		return false
	return sender == pid or (sender == 1 and pid == 1) or not multiplayer.has_multiplayer_peer()


func _apply_input(sender: int, pid: int, held: int, aim: int) -> void:
	if not _valid_sender(sender, pid):
		rejected += 1
		return
	sim.set_held(pid, held)
	if aim >= 0:
		sim.set_facing(pid, aim)


func _apply_press(sender: int, pid: int, action: String, pressed: bool) -> void:
	if not _valid_sender(sender, pid) or not action in ["punch", "dash", "ball", "element"]:
		rejected += 1
		return
	if action == "element":
		# Troca de elemento (Tab): só no co-op e sem bola carregando
		var p: Sim.Pawn = sim.pawns.get(pid)
		if pressed and sim.is_wuxing() and p and p.ball_id == 0:
			p.element = posmod(p.element + 1, Wx.COUNT)
		return
	if pressed:
		sim.press(pid, action)
	else:
		sim.release(pid, action)


## Cliente: avisa "cena pronta" até receber o primeiro snapshot.
func _client_tick(delta: float) -> void:
	if _got_snapshot or not multiplayer.has_multiplayer_peer():
		return
	_retry -= delta
	if _retry <= 0.0:
		_retry = READY_RETRY
		_rx_ready.rpc_id(1)


@rpc("any_peer", "call_remote", "reliable")
func _rx_ready() -> void:
	if not _is_host():
		return
	var id := multiplayer.get_remote_sender_id()
	if not _ready_peers.has(id):
		_ready_peers.append(id)
		_rx_snapshot.rpc_id(id, sim.to_snapshot(), sim.state_hash())
		_rx_intro.rpc_id(id)


func _peers() -> Array:
	var out: Array = []
	if not multiplayer.has_multiplayer_peer():
		return out
	for id in _ready_peers:
		if multiplayer.get_peers().has(id):
			out.append(id)
	return out


func _send_snapshot() -> void:
	var peers := _peers()
	if peers.is_empty():
		return
	var snap := sim.to_snapshot()
	var h := sim.state_hash()
	for id in peers:
		_rx_snapshot_u.rpc_id(id, snap, h)


func _broadcast_events(evts: Array) -> void:
	for id in _peers():
		_rx_events.rpc_id(id, evts)


func _broadcast(method: String, args: Array) -> void:
	for id in _peers():
		callv("rpc_id", [id, method] + args)


## Só o host (peer 1) pode mandar estado/eventos — qualquer outro é rejeitado.
func _from_host() -> bool:
	return multiplayer.get_remote_sender_id() == 1


@rpc("authority", "call_remote", "unreliable_ordered")
func _rx_snapshot_u(snap: Dictionary, h: int) -> void:
	_rx_snapshot(snap, h)


@rpc("authority", "call_remote", "reliable")
func _rx_snapshot(snap: Dictionary, h: int) -> void:
	if _is_host() or not _from_host():
		return
	sim.apply_snapshot(snap)
	host_hash = h
	_got_snapshot = true
	_update_hud()


@rpc("authority", "call_remote", "reliable")
func _rx_events(evts: Array) -> void:
	if _is_host() or not _from_host():
		return
	last_events.append_array(evts)
	if last_events.size() > 200:
		last_events = last_events.slice(last_events.size() - 200)
	_play_events(evts)


@rpc("authority", "call_remote", "reliable")
func _rx_intro() -> void:
	_play_intro()


@rpc("authority", "call_remote", "reliable")
func _rx_match_end(winner: int) -> void:
	_match_over = true
	_update_hud()
	var hud := get_tree().get_first_node_in_group("hud")
	if hud and hud.has_method("show_winner"):
		hud.show_winner(winner)
	SfxBus.play("round")
	await get_tree().create_timer(5.0).timeout
	if not is_inside_tree():
		return
	NetworkManager.disconnect_game()
	get_tree().change_scene_to_file("res://scenes/ui/main_menu.tscn")


@rpc("authority", "call_remote", "reliable")
func _rx_coop_end(team_won: bool) -> void:
	_match_over = true
	_announce("五行 — O TIME DEFENDEU A ILHA!" if team_won else "五行 — A ILHA VENCEU.", 4.0)
	SfxBus.play("round" if team_won else "ninja_kill")
	await get_tree().create_timer(5.0).timeout
	if not is_inside_tree():
		return
	NetworkManager.disconnect_game()
	get_tree().change_scene_to_file("res://scenes/ui/main_menu.tscn")


# ── Painel do Wǔxíng (onda, vidas do time, ressonância) ──────────────────────

func _build_wx_panel() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 5
	add_child(layer)
	var anchor := Control.new()
	anchor.set_anchors_preset(Control.PRESET_FULL_RECT)
	anchor.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(anchor)
	_wx_label = Label.new()
	_wx_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_wx_label.position = Vector2(-260, 8)
	_wx_label.custom_minimum_size = Vector2(520, 0)
	_wx_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_wx_label.add_theme_font_size_override("font_size", 15)
	_wx_label.add_theme_color_override("font_color", Color.WHITE)
	_wx_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_wx_label.add_theme_constant_override("outline_size", 6)
	_wx_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_wx_label.visible = false
	anchor.add_child(_wx_label)


func _process(_delta: float) -> void:
	if _wx_label == null:
		return
	_wx_label.visible = sim.is_wuxing()
	if not _wx_label.visible:
		return
	var hearts := "●".repeat(sim.team_lives) + "○".repeat(maxi(0, Sim.TEAM_LIVES - sim.team_lives))
	var wave_txt := "ondas vencidas" if sim.wave_index >= Wave.WAVES else ""
	if wave_txt == "":
		var e := Wave.element_of(sim.wave_index)
		var t_left := maxf(0.0, Wave.spawn_time(sim.round_started_at, sim.wave_index) - sim.now)
		wave_txt = "próxima: %s %s T%d em %ds" % [Wx.HANZI[e], Wx.NAMES[e], Wave.tier_of(sim.wave_index), ceili(t_left)]
	var mine := ""
	var me: Sim.Pawn = sim.pawns.get(multiplayer.get_unique_id() if multiplayer.has_multiplayer_peer() else 1)
	if me and me.element >= 0:
		mine = "  ·  você: %s %s (Tab troca)" % [Wx.HANZI[me.element], Wx.NAMES[me.element]]
	_wx_label.text = "五行 · onda %d/%d · %s\ntime %s  ·  rounds %d×%d%s%s" % [
		mini(sim.wave_index, Wave.WAVES), Wave.WAVES, wave_txt, hearts, sim.team_wins, sim.island_wins,
		mine, "  ·  生 RESSONÂNCIA" if sim.resonance_active() else ""]


# ═══════════════════════════════════════════════════════════════════════════════
# VISUAL: nós dos peões a partir do estado
# ═══════════════════════════════════════════════════════════════════════════════

func _sync_views() -> void:
	for pid in sim._sorted_pids():
		var p: Sim.Pawn = sim.pawns[pid]
		var node := get_view(pid)
		if node == null:
			node = PLAYER_SCENE.instantiate()
			node.name = ("bot_%d" if p.is_bot else "%d") % pid
			node.level = _level
			node.manager = self
			_pawns_node.add_child(node)
		node.sync_from(p, sim.now)
	for node in _pawns_node.get_children():
		if not sim.pawns.has(node.player_index):
			node.queue_free()


func get_view(pid: int) -> Node:
	for node in _pawns_node.get_children():
		if node.player_index == pid and not node.is_queued_for_deletion():
			return node
	return null


# ═══════════════════════════════════════════════════════════════════════════════
# GAME FEEL dos eventos (todos os peers)
# ═══════════════════════════════════════════════════════════════════════════════

func _play_events(evts: Array) -> void:
	var sounds := {}
	for e in evts:
		_play_event(e, sounds)
	# Prioridade: no máximo 2 sons por tick, o mais importante vence
	var played := 0
	for key in SOUND_PRIORITY:
		if sounds.has(key) and played < 2:
			var s: Array = sounds[key]
			SfxBus.play(s[0], s[1])
			played += 1


func _play_event(e: Dictionary, sounds: Dictionary) -> void:
	var v: Node = get_view(e.get("pid", e.get("target", -1)))
	match e.t:
		"step_wind":
			if v: v.squash(Vector2(1.04, 0.92), 0.05)
		"step":
			if v: v.squash(Vector2(0.94, 1.08), 0.12)
			_dust(_w(e.from), 4)
			sounds["step"] = ["jump", randf_range(0.9, 1.1)]
		"blocked":
			if v: v.squash(Vector2(1.08, 0.94), 0.10)
			sounds["blocked"] = ["guard_block", 0.6]
		"dash":
			# Stretch na direção do salto (L/O = horizontal; diagonais = vertical)
			var horiz: bool = e.dir == 0 or e.dir == 3
			if v: v.squash(Vector2(1.3, 0.8) if horiz else Vector2(0.85, 1.2), 0.12)
			_trail(_w(e.from), _w(e.to), 10, Art.C_NEUTRAL)
			sounds["dash"] = ["dash", randf_range(0.9, 1.1)]
		"punch":
			if v: v.squash(Vector2(0.88, 1.10), 0.08)
			sounds["punch"] = ["punch", randf_range(0.9, 1.1)]
		"punch_hit":
			var t: Node = get_view(e.target)
			if t:
				t.flash(0.08)
				t.squash(Vector2(1.25, 0.8), 0.10)
				t.rumble(0.4, 0.6, 0.12)
			_level.cell_flash(e.hex, Color.WHITE, 0.10)
			_shake(1.5, 0.18)
			sounds["punch_hit"] = ["punch_hit", randf_range(0.9, 1.0)]
		"parry":
			if v:
				v.flash(0.02)
				v.rumble(0.6, 0.3, 0.10)
			if e.get("ke", false) and v:
				_level.line_flash(_level.world_to_hex(v.position), e.hex, Wx.C_KE, true, 0.35)
			var pv: Node = get_view(e.pid)
			if pv:
				_level.cell_flash(_level.world_to_hex(pv.position), Art.C_INFO, 0.10)
			_level.cell_flash(e.hex, Art.C_INFO, 0.12)
			_shake(1.2, 0.15)
			sounds["parry"] = ["guard_block", 1.4]
		"deflect":
			_level.cell_flash(e.hex, Color.WHITE, 0.08)
			sounds["deflect"] = ["punch", 1.3]
		"clash":
			_level.cell_flash(e.hex, Color.WHITE, 0.12)
			for id in [e.a, e.b]:
				var cv: Node = get_view(id)
				if cv: cv.squash(Vector2(1.2, 0.85), 0.12)
			_shake(1.0, 0.12)
			sounds["clash"] = ["guard_block", 1.0]
		"conjure":
			_burst(_w(e.hex), Art.C_CHARGE, 6, 25.0)
			sounds["conjure"] = ["fire", 0.8]
		"tier":
			if e.get("pid", 0) > 0 and e.tier >= 3:
				_shake(0.4, 0.10)
			sounds["tier"] = ["charge_shoot", 0.7 + 0.2 * e.tier]
		"kick":
			if v: v.squash(Vector2(1.15, 0.9), 0.10)
			_dust(_w(e.hex), 5)
			_shake(0.6, 0.10)
			sounds["kick"] = ["belly", 1.0]
		"kick_fail":
			sounds["kick"] = ["warp", 0.8]
		"perfect":
			if v: v.flash(0.02)
			_level.cell_flash(e.hex, Color.WHITE, 0.12)
			_shake(2.5, 0.25)
			sounds["perfect"] = ["bigfire", 1.1]
		"overcharge":
			sounds["overcharge"] = ["bigfire", 0.8]
		"explosion":
			var r: int = e.radius
			for c in (Grid.ring(r + 1, e.hex) if r < 3 else []):
				_level.cell_flash(c, Art.C_WARN, 0.30)
			for c in Grid.flower(r, e.hex):
				_level.cell_flash(c, Color.WHITE, 0.08)
			_burst(_w(e.hex), Art.C_CHARGE, 10 + r * 8, 50.0 + r * 20.0)
			_dust(_w(e.hex), 6 + r * 3)
			_shake([1.5, 2.0, 2.8][clampi(r, 0, 2)], [0.15, 0.20, 0.28][clampi(r, 0, 2)])
			sounds["explosion"] = ["explosion", randf_range(0.9, 1.1)]
		"blast_hit":
			var t2: Node = get_view(e.target)
			if e.get("dominant", false) and t2:
				_level.cell_flash(_level.world_to_hex(t2.position), Wx.C_KE, 0.2)
			if t2:
				t2.flash(0.08)
				t2.squash(Vector2(1.3, 0.75), 0.12)
				t2.rumble(0.5, 0.8, 0.15)
			sounds["blast_hit"] = ["hurt", 1.0]
		"hole":
			_burst(_w(e.hex), Art.C_DANGER, 6, 30.0)
		"ball_fall":
			sounds["kick"] = ["lava", 1.2]
		"fall":
			if v: v.squash(Vector2(0.7, 1.3), 0.10)
			_burst(_w(e.hex), Art.C_DANGER, 10, 40.0)
			_shake(1.5, 0.20)
			sounds["fall"] = ["lava", 0.8]
		"respawn":
			_burst(_w(e.hex), Art.C_NEUTRAL, 8, 25.0)
		"eliminated":
			_announce("%s foi eliminado" % _name(e.pid), 2.0)
			sounds["eliminated"] = ["ninja_kill", 1.0]
		"damage":
			_update_hud()
		"round_start":
			_announce("ROUND %d" % e.round, 1.5)
			sounds["perfect"] = ["round", 1.0]
		"wave_warn":
			_level.cell_flash(e.hex, Art.C_WARN, 0.5)
		"wave":
			_burst(_w(e.hex), Wx.COLORS[e.element], 12, 35.0)
			_shake(1.0, 0.15)
			_announce("Onda %d · %s %s · T%d" % [e.index + 1, Wx.HANZI[e.element], Wx.NAMES[e.element], e.tier], 2.0)
			sounds["explosion"] = ["warp", 0.5]
		"sheng_heal":
			var hv: Node = get_view(e.pid)
			if hv:
				_level.cell_flash(_level.world_to_hex(hv.position), Wx.C_SHENG, 0.15)
			sounds["parry"] = ["pickup", 1.3]
		"resonance":
			for pid2 in sim._sorted_pids():
				var rp: Sim.Pawn = sim.pawns[pid2]
				if rp.in_play:
					_level.cell_flash(rp.hex, Wx.C_SHENG, 0.2)
			sounds["tier"] = ["charge_shoot", 1.6]
		"ally_clash":
			_level.line_flash(sim.pawns[e.a].hex if sim.pawns.has(e.a) else e.hex,
				sim.pawns[e.b].hex if sim.pawns.has(e.b) else e.hex, Wx.C_SHENG, false, 0.3)
			sounds["clash"] = ["guard_block", 1.2]
		"ke_break":
			_burst(_w(e.hex), Wx.C_KE, 8, 30.0)
			sounds["deflect"] = ["punch_hit", 0.7]
		"dominated":
			if v:
				v.desaturate(0.2)
			_shake(1.2, 0.22)
			sounds["blast_hit"] = ["hurt", 0.7]
		"round_end":
			_update_hud()
			if e.get("coop", false):
				_announce("Round %d: %s" % [e.round, "o time sobreviveu às 5 ondas!" if e.winner == 1 else "a ilha venceu"], 2.5)
			elif e.winner == -1:
				_announce("Round %d: empate!" % e.round, 2.0)
			else:
				_announce("Round %d: %s venceu!" % [e.round, _name(e.winner)], 2.0)


# ── Helpers de efeito ─────────────────────────────────────────────────────────

func _w(c) -> Vector2:
	return _level.hex_to_world(c)


func _name(pid: int) -> String:
	return str(NetworkManager.players.get(pid, {}).get("name", "Peão %d" % pid))


func _announce(text: String, seconds: float) -> void:
	var hud := get_tree().get_first_node_in_group("hud")
	if hud and hud.has_method("show_event_announcement"):
		hud.show_event_announcement(text, seconds)


func _play_intro() -> void:
	var hud := get_tree().get_first_node_in_group("hud")
	if hud == null:
		return
	if hud.has_method("show_mode_hint"):
		if coop or sim.is_wuxing():
			hud.show_mode_hint("WASD: passo  ·  E/□: soco (no tempo = PARRY)  ·  Q/○: bola (segure/solte)  ·  Espaço/✕: dash  ·  Tab/△: elemento")
		else:
			hud.show_mode_hint("WASD: passo  ·  E/clique esq./□: soco (aperte no tempo = PARRY)  ·  Q/clique dir./○: bola (segure = carrega, solte = chuta)  ·  Espaço/Shift/✕: dash")
	if hud.has_method("show_event_announcement"):
		if coop or sim.is_wuxing():
			hud.show_event_announcement("五行 WǓXÍNG — defendam a ilha de 5 ondas! 生 gera, 克 domina.", 3.5)
		else:
			hud.show_event_announcement("六 HEXPUNCH — rebata a bola no tempo e empurre todos para o abismo!", 3.5)


func _update_hud() -> void:
	var hud := get_tree().get_first_node_in_group("hud")
	if hud == null:
		return
	# No co-op o placar é do TIME contra a ilha (painel do 五行), não por jogador
	if hud.has_method("update_round_wins") and not sim.is_wuxing():
		hud.update_round_wins(sim.wins, target_wins)
	if hud.has_method("update_scoreboard"):
		hud.update_scoreboard(sim.deaths, sim.kills)


func _shake(strength: float, duration: float) -> void:
	var cam := get_tree().get_first_node_in_group("arena_camera")
	if cam and cam.has_method("shake"):
		cam.shake(strength, duration)


func _dust(at: Vector2, amount: int) -> void:
	_burst(at + Vector2(0, 4), Color(0.55, 0.48, 0.40, 0.8), amount, 18.0, Vector2(0, 30), 0.8)


func _trail(from: Vector2, to: Vector2, amount: int, color: Color) -> void:
	for i in amount:
		var t := float(i) / float(maxi(amount - 1, 1))
		_burst(from.lerp(to, t), Color(color, 0.7), 1, 6.0, Vector2.ZERO, 0.25)


func _burst(at: Vector2, color: Color, amount: int, speed: float,
		grav: Vector2 = Vector2(0, 60), life: float = 0.35) -> void:
	var p := CPUParticles2D.new()
	p.amount = maxi(amount, 1)
	p.lifetime = life
	p.one_shot = true
	p.explosiveness = 1.0
	p.direction = Vector2(0, -1)
	p.spread = 180.0
	p.gravity = grav
	p.initial_velocity_min = speed * 0.4
	p.initial_velocity_max = speed
	p.scale_amount_min = 1.0
	p.scale_amount_max = 1.0
	p.color = color
	p.position = at
	_fx_node.add_child(p)
	p.emitting = true
	p.finished.connect(p.queue_free)
