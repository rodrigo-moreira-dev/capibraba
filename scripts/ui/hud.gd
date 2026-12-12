extends CanvasLayer

## `--headless --script` nao registra classes globais: usamos preload.
const HanziGlyph := preload("res://scripts/arena/hanzi_glyph.gd")
const Elements := preload("res://scripts/moba/elements.gd")

const MODE_NAMES := {
	"session": "Sessão · Hellball + Ninjas",
	"hexpunch": "六 · Hexpunch",
	"wuxing_hexpunch": "五行 · Wǔxíng Hexpunch",
	"last_standing": "Last Capivara Standing",
	"hellball":      "Hellball",
	"hellball_platform": "Hellball Plataforma",
	"hellball_topdown":  "Hellball Topdown",
	"pico8":         "PICO-8 (Prova de Conceito)",
	"magnet": "Ímãs",
	"swords": "Espadas",
	"moba": "五 · Cinco Elementos",
	"moba_pico8": "五 · Protótipo PICO-8",
	"ninjas": "忍 · Ninjas",
	"nucleo": "Núcleo · Default",
	"capivara_bomb": "Capivara Bomb",
	"king_of_hill":  "King of the Hill",
	"race":          "Corrida de Obstáculos",
	"food_theft":    "Roubo de Comida",
}

@onready var mode_lbl:   Label         = $VBox/ModeLbl
@onready var player_list: VBoxContainer = $VBox/PlayerList

var _scoreboard:  PanelContainer
var _score_vbox:  VBoxContainer
var _last_deaths: Dictionary = {}
var _last_kills:  Dictionary = {}
var _event_panel: PanelContainer
var _kill_streak_panel: PanelContainer
var _announce_panel: PanelContainer
var _announce_lbl: Label
var _hint_lbl: Label
var _diag_lbl: Label
var _recipe_panel: PanelContainer
var _recipe_lbl: Label
var _river_lbl: Label
var _moba_poll: float = 0.0

## Estado do rio elemental publicado pelo `ElementRiver` (o rio é Node2D e o HUD é
## CanvasLayer, então eles não compartilham a mesma classe: a comunicação é por
## estas propriedades, lidas no `_process`).
var pending_river_phase: int = 0
var pending_river_element: String = ""


func _ready() -> void:
	add_to_group("hud")
	mode_lbl.text = MODE_NAMES.get(GameSettings.selected_mode, "Modo Livre")
	NetworkManager.players_updated.connect(_refresh)
	_refresh()
	_build_scoreboard()
	_build_diagnostics()
	# Faixa do rio elemental (nasce escondida; só o modo Cinco Elementos a usa).
	_build_river_label()
	# Painel de receita do modo Cinco Elementos (só aparece quando há jogador MOBA).
	_update_moba_panels()


## Só o minigame Cinco Elementos tem orbs/magias: o HUD consulta o jogador LOCAL
## (autoridade) e atualiza o painel de receita. Faz polling lento porque mana e
## cooldown mudam sozinhos; a troca de orb também chama `update_spell_recipe`
## na hora, então a leitura responde no mesmo frame.
func _process(delta: float) -> void:
	_moba_poll += delta
	if _moba_poll < 0.2:
		return
	_moba_poll = 0.0
	_update_moba_panels()


func _update_moba_panels() -> void:
	# Faixa do rio elemental (publicada pelo ElementRiver).
	show_river_status(pending_river_phase, pending_river_element)
	var me := _local_moba_player()
	if me == null:
		return
	# Cria o painel na primeira vez que existe um jogador MOBA (não polui o HUD
	# dos outros minigames).
	if not is_instance_valid(_recipe_panel):
		_build_recipe_panel()
	update_spell_recipe(me.hud_orbs(), me.current_spell(), me.hud_cast_ready())


func _local_moba_player() -> Node:
	for p: Node in get_tree().get_nodes_in_group("player"):
		if not p.is_multiplayer_authority():
			continue
		if p.has_method("hud_orbs") and p.has_method("current_spell"):
			return p
	return null


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey:
		var ke := event as InputEventKey
		if ke.physical_keycode == KEY_TAB:
			_scoreboard.visible = ke.pressed
			get_viewport().set_input_as_handled()
		if ke.physical_keycode == KEY_F3 and ke.pressed:
			TelemetryStats.diagnostics_enabled = not TelemetryStats.diagnostics_enabled
			if is_instance_valid(_diag_lbl):
				_diag_lbl.visible = TelemetryStats.diagnostics_enabled
			get_viewport().set_input_as_handled()


# ── Side panel ────────────────────────────────────────────────────────────────

func _refresh() -> void:
	for child in player_list.get_children():
		child.queue_free()
	for id: int in NetworkManager.players:
		var data: Dictionary = NetworkManager.players[id]
		var lbl := Label.new()
		lbl.text = "• " + data.get("name", "Capivara")
		lbl.add_theme_font_size_override("font_size", 14)
		player_list.add_child(lbl)


func update_lives(lives: Dictionary) -> void:
	var max_lives := MatchSettings.lives_per_player
	for child in player_list.get_children():
		child.queue_free()
	for id: int in NetworkManager.players:
		var data: Dictionary = NetworkManager.players[id]
		var lbl := Label.new()
		var remaining: int = lives.get(id, 0)
		var hearts: String = "♥ ".repeat(remaining).strip_edges() + " ♡".repeat(maxi(0, max_lives - remaining))
		lbl.text = "• " + data.get("name", "Capivara") + "  " + hearts
		lbl.add_theme_font_size_override("font_size", 14)
		player_list.add_child(lbl)


## Vitórias de round (modo Ninjas): "• Nome  ★★☆☆☆" até `target`.
func update_round_wins(wins: Dictionary, target: int) -> void:
	for child in player_list.get_children():
		child.queue_free()
	for id: int in NetworkManager.players:
		var data: Dictionary = NetworkManager.players[id]
		var won: int = wins.get(id, 0)
		var lbl := Label.new()
		lbl.text = "• %s  %s%s" % [data.get("name", "Ninja"), "★".repeat(won), "☆".repeat(maxi(0, target - won))]
		lbl.add_theme_font_size_override("font_size", 14)
		lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0))
		lbl.add_theme_constant_override("outline_size", 6)
		player_list.add_child(lbl)


# ── Scoreboard (TAB) ──────────────────────────────────────────────────────────

func _build_scoreboard() -> void:
	var overlay := Control.new()
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(overlay)

	_scoreboard = PanelContainer.new()
	_scoreboard.custom_minimum_size = Vector2(420, 0)
	_scoreboard.visible = false
	overlay.add_child(_scoreboard)
	_scoreboard.set_anchors_preset(Control.PRESET_CENTER)

	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.08, 0.08, 0.10, 0.92)
	bg.set_corner_radius_all(10)
	_scoreboard.add_theme_stylebox_override("panel", bg)

	var mc := MarginContainer.new()
	mc.add_theme_constant_override("margin_left",   24)
	mc.add_theme_constant_override("margin_right",  24)
	mc.add_theme_constant_override("margin_top",    18)
	mc.add_theme_constant_override("margin_bottom", 18)
	_scoreboard.add_child(mc)

	var vbox := VBoxContainer.new()
	mc.add_child(vbox)

	var title := Label.new()
	title.text = "PLACAR"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 20)
	title.modulate = Color(0.95, 0.72, 0.15)
	vbox.add_child(title)

	var sep := HSeparator.new()
	sep.add_theme_constant_override("separation", 10)
	vbox.add_child(sep)

	_score_vbox = VBoxContainer.new()
	_score_vbox.add_theme_constant_override("separation", 6)
	vbox.add_child(_score_vbox)

	_rebuild_rows()


func update_scoreboard(deaths: Dictionary, kills: Dictionary) -> void:
	_last_deaths = deaths
	_last_kills  = kills
	_rebuild_rows()


func _rebuild_rows() -> void:
	if not is_instance_valid(_score_vbox):
		return
	for child in _score_vbox.get_children():
		child.queue_free()

	# Header row
	var header := _make_row("Jogador", "Mortes", "Abates", true)
	_score_vbox.add_child(header)

	var ids: Array = NetworkManager.players.keys()
	if ids.is_empty():
		ids = [1]

	for id: int in ids:
		var data: Dictionary = NetworkManager.players.get(id, {})
		var name_str: String = data.get("name", "Capivara")
		var deaths_str: String = str(_last_deaths.get(id, 0))
		var kills_str: String  = str(_last_kills.get(id, 0))
		_score_vbox.add_child(_make_row(name_str, deaths_str, kills_str, false))


func _make_row(col1: String, col2: String, col3: String, is_header: bool) -> HBoxContainer:
	var row := HBoxContainer.new()

	var name_lbl := Label.new()
	name_lbl.text = col1
	name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_lbl.add_theme_font_size_override("font_size", 15)
	if is_header:
		name_lbl.modulate = Color(0.70, 0.70, 0.70)
	row.add_child(name_lbl)

	for col_text: String in [col2, col3]:
		var lbl := Label.new()
		lbl.text = col_text
		lbl.custom_minimum_size = Vector2(80, 0)
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lbl.add_theme_font_size_override("font_size", 15)
		if is_header:
			lbl.modulate = Color(0.70, 0.70, 0.70)
		row.add_child(lbl)

	return row


# ── Winner overlay ────────────────────────────────────────────────────────────

func show_winner(winner_id: int) -> void:
	var winner_name: String = "?"
	if winner_id == -1:
		winner_name = "EMPATE!"
	else:
		var wd: Dictionary = NetworkManager.players.get(winner_id, {})
		winner_name = wd.get("name", "?")

	var panel := PanelContainer.new()
	var vp_size: Vector2i = get_viewport().size
	panel.position = (Vector2(vp_size) - Vector2(360, 140)) * 0.5
	panel.custom_minimum_size = Vector2(360, 140)
	add_child(panel)

	var mc := MarginContainer.new()
	mc.add_theme_constant_override("margin_left",   32)
	mc.add_theme_constant_override("margin_right",  32)
	mc.add_theme_constant_override("margin_top",    24)
	mc.add_theme_constant_override("margin_bottom", 24)
	panel.add_child(mc)

	var vbox := VBoxContainer.new()
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	mc.add_child(vbox)

	var title := Label.new()
	title.text = "FIM DE JOGO"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 26)
	title.modulate = Color(0.95, 0.72, 0.15)
	vbox.add_child(title)

	var sub := Label.new()
	sub.text = ("Vencedor: " + winner_name) if winner_id != -1 else "EMPATE!"
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.add_theme_font_size_override("font_size", 18)
	vbox.add_child(sub)


# ── Anúncio de evento (topo central) ─────────────────────────────────────────

func show_event_announcement(message: String, duration: float) -> void:
	if not is_instance_valid(_announce_panel):
		_build_announce_panel()
	_announce_lbl.text = message
	_announce_panel.visible = true
	_announce_panel.modulate.a = 1.0
	var tween := create_tween()
	tween.tween_interval(duration)
	tween.tween_property(_announce_panel, "modulate:a", 0.0, 0.5)
	tween.tween_callback(func() -> void: _announce_panel.visible = false)


func _build_announce_panel() -> void:
	var overlay := Control.new()
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(overlay)

	var cc := CenterContainer.new()
	cc.set_anchors_preset(Control.PRESET_FULL_RECT)
	cc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Faixa horizontal próxima ao topo da tela
	cc.offset_top    = 60.0
	cc.offset_bottom = 210.0
	overlay.add_child(cc)

	_announce_panel = PanelContainer.new()
	_announce_panel.visible = false
	_announce_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cc.add_child(_announce_panel)

	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.10, 0.06, 0.04, 0.85)
	bg.set_corner_radius_all(10)
	bg.content_margin_left   = 26
	bg.content_margin_right  = 26
	bg.content_margin_top    = 12
	bg.content_margin_bottom = 12
	_announce_panel.add_theme_stylebox_override("panel", bg)

	var mc := MarginContainer.new()
	_announce_panel.add_child(mc)

	_announce_lbl = Label.new()
	_announce_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_announce_lbl.add_theme_font_size_override("font_size", 18)
	_announce_lbl.modulate = Color(1.0, 0.80, 0.35)
	mc.add_child(_announce_lbl)


# ── Dica de modo (rodapé) ────────────────────────────────────────────────────

func show_mode_hint(text: String) -> void:
	if not is_instance_valid(_hint_lbl):
		_hint_lbl = Label.new()
		_hint_lbl.set_anchors_preset(Control.PRESET_FULL_RECT)
		_hint_lbl.offset_left   = 24.0
		_hint_lbl.offset_right  = -24.0
		_hint_lbl.offset_top    = -60.0
		_hint_lbl.offset_bottom = -18.0
		_hint_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_hint_lbl.vertical_alignment   = VERTICAL_ALIGNMENT_BOTTOM
		_hint_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_hint_lbl.add_theme_font_size_override("font_size", 14)
		_hint_lbl.add_theme_color_override("font_color", Color(0.92, 0.92, 0.92, 0.85))
		_hint_lbl.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.6))
		_hint_lbl.add_theme_constant_override("outline_size", 6)
		add_child(_hint_lbl)
	_hint_lbl.text = text


# ── Rio elemental + receita de magia (minigame Cinco Elementos) ───────────────

## Painel de ORBS/MAGIA do jogador local. É a UI que ENSINA o sistema de 10
## receitas: mostra as orbs escolhidas (glifo + cor), a magia resultante (nome da
## emoção + glifo) ou a instrução de quantas faltam. Sem isto, um sistema
## Invoker-like de 10 combinações seria ilegível.
func update_spell_recipe(orbs: Array, spell: Dictionary, cast_ready: bool) -> void:
	if not is_instance_valid(_recipe_panel):
		_build_recipe_panel()
	var parts: Array[String] = []
	for e: String in orbs:
		parts.append("%s %s" % [
			Elements.hanzi(e), Elements.display_name(e)
		])
	var orb_txt := " + ".join(parts)
	if orb_txt.is_empty():
		orb_txt = "(nenhuma)"

	var line1 := "式 RECEITA:  %s" % orb_txt
	var line2 := ""
	if not spell.is_empty():
		var sid: String = str(spell.get("id", ""))
		var cost := int(round(float(spell.get("mana", 0.0))))
		line2 = "%s %s  —  %d mana%s" % [
			str(spell.get("hanzi", "")),
			str(spell.get("name", "")),
			cost,
			"" if cast_ready else "  (indisponível)",
		]
	elif orbs.size() < 2:
		line2 = "Escolha mais %d orb(s)  ·  Q para conjurar" % (2 - orbs.size())
	else:
		line2 = "Duas orbs iguais não formam magia"
	_recipe_lbl.text = line1 + "\n" + line2
	_recipe_lbl.modulate = Color(1, 1, 1) if (cast_ready and not spell.is_empty()) else Color(0.75, 0.75, 0.75)
	_recipe_panel.visible = true


## Faixa de status do rio elemental (aviso + elemento atual).
## `phase` segue `ElementRiver.Phase` (0 IDLE, 1 TELEGRAPH, 2 FLOWING, 3 RECEDE).
func show_river_status(phase: int, element: String) -> void:
	if not is_instance_valid(_river_lbl):
		_build_river_label()
	if element.is_empty() or phase == 0:
		_river_lbl.visible = false
		return
	var el_txt := "%s %s" % [Elements.hanzi(element), Elements.display_name(element).to_upper()]
	if phase == 1:
		_river_lbl.text = "河 AVISO — rio de %s chegando! Saia da faixa" % el_txt
		_river_lbl.modulate = Color(1.0, 0.82, 0.25)
	else:
		_river_lbl.text = "河 RIO DE %s — posição negada, empurrão ativo" % el_txt
		_river_lbl.modulate = Elements.color(element)
	_river_lbl.visible = true


func _build_recipe_panel() -> void:
	var overlay := Control.new()
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(overlay)

	var cc := CenterContainer.new()
	cc.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	cc.offset_top = -132.0
	cc.offset_bottom = -64.0
	cc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.add_child(cc)

	_recipe_panel = PanelContainer.new()
	_recipe_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_recipe_panel.visible = false
	cc.add_child(_recipe_panel)

	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.08, 0.09, 0.12, 0.80)
	bg.set_corner_radius_all(8)
	bg.content_margin_left = 18
	bg.content_margin_right = 18
	bg.content_margin_top = 8
	bg.content_margin_bottom = 8
	_recipe_panel.add_theme_stylebox_override("panel", bg)

	_recipe_lbl = Label.new()
	_recipe_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_recipe_lbl.add_theme_font_size_override("font_size", 15)
	# Texto sempre com contorno escuro (Invariant C4: contraste >= 4.5:1).
	_recipe_lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	_recipe_lbl.add_theme_constant_override("outline_size", 6)
	# Fonte CJK para os hanzi, se houver (fallback: o texto em pt-BR continua).
	HanziGlyph.apply_to_label(_recipe_lbl, 15)
	_recipe_panel.add_child(_recipe_lbl)


func _build_river_label() -> void:
	_river_lbl = Label.new()
	_river_lbl.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_river_lbl.offset_top = 18.0
	_river_lbl.offset_bottom = 46.0
	_river_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_river_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_river_lbl.visible = false
	_river_lbl.add_theme_font_size_override("font_size", 17)
	_river_lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	_river_lbl.add_theme_constant_override("outline_size", 6)
	HanziGlyph.apply_to_label(_river_lbl, 17)
	add_child(_river_lbl)


# ── Diagnóstico de resposta (F3) ─────────────────────────────────────────────

func _build_diagnostics() -> void:
	_diag_lbl = Label.new()
	_diag_lbl.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_diag_lbl.offset_left   = 16.0
	_diag_lbl.offset_top    = -110.0
	_diag_lbl.offset_bottom = -18.0
	_diag_lbl.offset_right  = 360.0
	_diag_lbl.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	_diag_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_diag_lbl.add_theme_font_size_override("font_size", 13)
	_diag_lbl.add_theme_color_override("font_color", Color(0.3, 0.9, 0.5))
	_diag_lbl.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.7))
	_diag_lbl.add_theme_constant_override("outline_size", 6)
	_diag_lbl.visible = false
	add_child(_diag_lbl)
	# Atualiza a cada 0.25 s enquanto visível.
	_process_diag_tick(0.0)


func _process_diag_tick(dt: float) -> void:
	# Fora da árvore (troca de cena numa sessão), o laço para aqui.
	if not is_inside_tree():
		return
	await get_tree().create_timer(0.25).timeout
	if not is_inside_tree() or not is_instance_valid(_diag_lbl):
		return
	if _diag_lbl.visible:
		var s := TelemetryStats.summary()
		var lines := "RESPONSE (F3 p/ fechar)\n"
		for action: String in s:
			var d: Dictionary = s[action]
			lines += "%s  avg %d ms  p95 %d ms\n" % [action, int(d.avg_ms), int(d.p95_ms)]
		var worst := TelemetryStats.worst_p95_ms()
		var ok := worst < 100.0
		lines += "worst p95 %d ms  %s" % [int(worst), "OK<100ms" if ok else "ACIMA<100ms"]
		_diag_lbl.text = lines
	_process_diag_tick(0.0)
