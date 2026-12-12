extends Control

## SessionLobby - o intervalo entre um mapa e outro de uma Sessão (fase C0).
## Mostra o placar acumulado, o personagem/loadout de cada jogador e o critério
## do próximo mapa. O host configura e inicia; os demais escolhem o próprio
## perfil e votam (no modo Votação). Tudo é reconstruído a cada mudança de
## estado da Session ou da lista de jogadores.

const CORE_ART := preload("res://scripts/core/core_art.gd")

const C_BG := Color(0.08, 0.06, 0.07)
const C_PANEL := Color(0.14, 0.12, 0.15)
const C_ACCENT := Color(0.95, 0.72, 0.15)
const C_DIM := Color(0.72, 0.72, 0.72)
const C_OK := Color(0.30, 0.85, 0.39)       # sucesso (#4CD964)
const C_WARN := Color(1.0, 0.82, 0.25)      # aviso (#FFD23F)

var _header: Label
var _score_box: VBoxContainer
var _profile_box: VBoxContainer
var _next_box: VBoxContainer
var _history_lbl: Label
var _footer: HBoxContainer


func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_build_layout()
	Session.state_changed.connect(_rebuild)
	NetworkManager.players_updated.connect(_rebuild)
	_rebuild()


# ═══════════════════════════════════════════════════════════════════════════════
# LAYOUT FIXO
# ═══════════════════════════════════════════════════════════════════════════════

func _build_layout() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = C_BG
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 24)
	add_child(margin)

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 14)
	margin.add_child(root)

	_header = Label.new()
	_header.add_theme_font_size_override("font_size", 24)
	_header.add_theme_color_override("font_color", C_ACCENT)
	root.add_child(_header)

	# Rolagem: o rodapé (iniciar/sair) fica sempre visível, qualquer que seja a janela
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	root.add_child(scroll)
	var cols := HBoxContainer.new()
	cols.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cols.add_theme_constant_override("separation", 14)
	scroll.add_child(cols)
	_score_box = _panel(cols, "PLACAR DA SESSÃO")
	_profile_box = _panel(cols, "SEU PERSONAGEM")
	_next_box = _panel(cols, "PRÓXIMO MAPA")

	_history_lbl = Label.new()
	_history_lbl.add_theme_font_size_override("font_size", 13)
	_history_lbl.add_theme_color_override("font_color", C_DIM)
	_history_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	root.add_child(_history_lbl)

	_footer = HBoxContainer.new()
	_footer.alignment = BoxContainer.ALIGNMENT_END
	_footer.add_theme_constant_override("separation", 12)
	root.add_child(_footer)


## Painel com título; devolve a caixa de conteúdo (reconstruída a cada refresh).
func _panel(parent: Control, title: String) -> VBoxContainer:
	var pc := PanelContainer.new()
	pc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var sb := StyleBoxFlat.new()
	sb.bg_color = C_PANEL
	sb.set_corner_radius_all(10)
	sb.content_margin_left = 16
	sb.content_margin_right = 16
	sb.content_margin_top = 12
	sb.content_margin_bottom = 12
	pc.add_theme_stylebox_override("panel", sb)
	parent.add_child(pc)
	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 8)
	pc.add_child(outer)
	var t := Label.new()
	t.text = title
	t.add_theme_font_size_override("font_size", 15)
	t.add_theme_color_override("font_color", C_ACCENT)
	outer.add_child(t)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	outer.add_child(box)
	return box


# ═══════════════════════════════════════════════════════════════════════════════
# CONTEÚDO (reconstruído)
# ═══════════════════════════════════════════════════════════════════════════════

func _rebuild() -> void:
	if not is_inside_tree():
		return
	var host := Session.is_host()
	_header.text = "Núcleo Universal   ·   mapas jogados: %d   ·   %s" % [
		Session.maps_played, "você é o host" if host else "aguardando o host"]
	_rebuild_scores()
	_rebuild_profile()
	_rebuild_next(host)
	_rebuild_history()
	_rebuild_footer(host)


func _rebuild_scores() -> void:
	_clear(_score_box)
	_score_box.add_child(_row(["Jogador", "Pts", "V", "A", ""], true))
	for r: Dictionary in Session.ranking(Session.scores):
		var status := "" if r.online else "offline"
		var row := _row([r.name, str(r.points), str(r.wins), str(r.kills), status], false)
		if not r.online:
			row.modulate = Color(1, 1, 1, 0.5)
		_score_box.add_child(row)

	var sep := HSeparator.new()
	_score_box.add_child(sep)
	var who := Label.new()
	who.text = "Na sala agora:"
	who.add_theme_color_override("font_color", C_DIM)
	_score_box.add_child(who)
	for id: int in NetworkManager.players:
		var d: Dictionary = NetworkManager.players[id]
		if d.get("bot", false):
			continue
		var items: Array = d.get("loadout", [])
		var names := items.map(func(i): return CharacterCatalog.item_name(str(i)))
		var lbl := Label.new()
		lbl.text = "• %s%s — %s%s" % [
			d.get("name", "?"), " (você)" if id == multiplayer.get_unique_id() else "",
			CharacterCatalog.character_name(str(d.get("character", ""))),
			(": " + ", ".join(names)) if not names.is_empty() else " (sem itens)"]
		lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		lbl.custom_minimum_size = Vector2(120, 0)
		lbl.add_theme_font_size_override("font_size", 13)
		_score_box.add_child(lbl)


func _rebuild_profile() -> void:
	_clear(_profile_box)
	var me: Dictionary = NetworkManager.players.get(multiplayer.get_unique_id(), NetworkManager.my_data)
	var my_char := str(me.get("character", "ninja"))
	var my_items: Array = me.get("loadout", [])
	var playable: Array = CoreManager.playable_archetypes()

	# Os 8 arquétipos (4 por linha). Os que ainda não têm os 3 itens ficam travados.
	var chars := GridContainer.new()
	chars.columns = 4
	chars.add_theme_constant_override("h_separation", 8)
	chars.add_theme_constant_override("v_separation", 8)
	_profile_box.add_child(chars)
	for cid: String in CharacterCatalog.ORDER:
		chars.add_child(_character_button(cid, cid == my_char, playable.has(cid)))

	var mode_lbl := Label.new()
	mode_lbl.text = "Modo: " + Session.LOADOUT_MODES.get(Session.loadout_mode, "?")
	mode_lbl.add_theme_color_override("font_color", C_DIM)
	_profile_box.add_child(mode_lbl)

	if Session.loadout_mode == "loadout":
		var hint := Label.new()
		hint.text = "Escolha até %d itens (o mesmo item não se repete):" % CharacterCatalog.MAX_ITEMS
		hint.add_theme_font_size_override("font_size", 13)
		_profile_box.add_child(hint)
		# Um arquétipo por linha: Ataque | Utilidade | Defesa (descrição no tooltip)
		var grid := GridContainer.new()
		grid.columns = 3
		_profile_box.add_child(grid)
		for item_id: String in CharacterCatalog.ITEM_ORDER:
			var cb := CheckBox.new()
			var it: Dictionary = CharacterCatalog.ITEMS[item_id]
			cb.text = it.name
			cb.tooltip_text = it.desc
			cb.button_pressed = my_items.has(item_id)
			var ready: bool = CoreManager.ITEM_SCRIPTS.has(item_id)
			cb.disabled = not ready or (not cb.button_pressed and my_items.size() >= CharacterCatalog.MAX_ITEMS)
			cb.add_theme_font_size_override("font_size", 12)
			cb.toggled.connect(func(on: bool) -> void: _toggle_item(item_id, on, my_char, my_items))
			grid.add_child(cb)
	else:
		_profile_box.add_child(_small("%s · verbo: %s" % [
			CharacterCatalog.character_role(my_char),
			CharacterCatalog.CHARACTERS.get(my_char, {}).get("verb", "")]))
	for item_id in my_items:
		var it: Dictionary = CharacterCatalog.ITEMS.get(str(item_id), {})
		var lbl := Label.new()
		lbl.text = "• [%s] %s — %s" % [it.get("button", "?"), it.get("name", item_id),
			CharacterCatalog.AXIS_NAMES.get(str(it.get("axis", "")), "")]
		lbl.add_theme_font_size_override("font_size", 14)
		_profile_box.add_child(lbl)
		_profile_box.add_child(_small(str(it.get("desc", ""))))

	_profile_box.add_child(_small("Sempre: U punch (segure) · I guard · Shift dash · parado no chão medita. Controle: R2 punch · RB guard · L2 dash."))


func _character_button(cid: String, selected: bool, ready: bool) -> Control:
	var btn := Button.new()
	btn.custom_minimum_size = Vector2(104, 84)
	btn.text = CharacterCatalog.character_name(cid) + ("" if ready else "\n(em breve)")
	btn.tooltip_text = "%s — %s" % [CharacterCatalog.character_role(cid),
		", ".join(CharacterCatalog.default_items_for(cid).map(func(i): return CharacterCatalog.item_name(str(i))))]
	btn.icon = CORE_ART.icon(cid, Color(0.72, 0.56, 0.28))
	btn.expand_icon = true
	btn.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	btn.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
	btn.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	btn.add_theme_font_size_override("font_size", 13)
	btn.disabled = not ready
	_style_button(btn, Color(0.30, 0.26, 0.36) if selected else Color(0.20, 0.18, 0.22), selected)
	btn.pressed.connect(func() -> void:
		Session.set_profile(cid, CharacterCatalog.default_items(cid)
			if Session.loadout_mode != "loadout" else NetworkManager.my_data.get("loadout", [])))
	return btn


func _toggle_item(item_id: String, on: bool, my_char: String, current: Array) -> void:
	var next := current.duplicate()
	if on and not next.has(item_id):
		next.append(item_id)
	elif not on:
		next.erase(item_id)
	Session.set_profile(my_char, next)


func _rebuild_next(host: bool) -> void:
	_clear(_next_box)
	# Critério de escolha
	var sel := OptionButton.new()
	var keys := Session.SELECTIONS.keys()
	for i in keys.size():
		sel.add_item(Session.SELECTIONS[keys[i]])
		if keys[i] == Session.selection:
			sel.selected = i
	sel.disabled = not host
	sel.item_selected.connect(func(i: int) -> void: Session.set_config(keys[i], "", null))
	_next_box.add_child(_labeled("Critério:", sel))

	var lm := OptionButton.new()
	var lkeys := Session.LOADOUT_MODES.keys()
	for i in lkeys.size():
		lm.add_item(Session.LOADOUT_MODES[lkeys[i]])
		if lkeys[i] == Session.loadout_mode:
			lm.selected = i
	lm.disabled = not host
	lm.item_selected.connect(func(i: int) -> void: Session.set_config("", lkeys[i], null))
	_next_box.add_child(_labeled("Modo:", lm))

	var tally := {}
	for uid in Session.votes:
		tally[Session.votes[uid]] = tally.get(Session.votes[uid], 0) + 1
	var my_vote := str(Session.votes.get(str(NetworkManager.players.get(multiplayer.get_unique_id(), {}).get("uid", "")), ""))

	var maps_lbl := Label.new()
	maps_lbl.text = "Mapas na rotação:" if host else "Mapas:"
	maps_lbl.add_theme_color_override("font_color", C_DIM)
	_next_box.add_child(maps_lbl)
	# Só os mapas do Núcleo (os avulsos saíram do menu, N-10)
	for map_id in MapRegistry.default_playlist():
		var row := HBoxContainer.new()
		var cb := CheckBox.new()
		cb.text = MapRegistry.display_name(map_id)
		cb.button_pressed = Session.playlist.has(map_id)
		cb.disabled = not host
		cb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cb.toggled.connect(func(on: bool) -> void:
			var pl := Session.playlist.duplicate()
			if on and not pl.has(map_id):
				pl.append(map_id)
			elif not on:
				pl.erase(map_id)
			Session.set_config("", "", pl))
		row.add_child(cb)
		if Session.selection == "vote" and Session.playlist.has(map_id):
			var vb := Button.new()
			vb.text = "Votar (%d)" % tally.get(map_id, 0)
			_style_button(vb, C_OK.darkened(0.45) if my_vote == map_id else Color(0.22, 0.22, 0.28), my_vote == map_id)
			vb.pressed.connect(func() -> void: Session.vote(map_id))
			row.add_child(vb)
		_next_box.add_child(row)

	var info := Label.new()
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info.custom_minimum_size = Vector2(120, 0)
	info.add_theme_font_size_override("font_size", 13)
	match Session.selection:
		"playlist":
			if not Session.playlist.is_empty():
				var nxt: String = Session.playlist[Session.playlist_pos % Session.playlist.size()]
				info.text = "Próximo: " + MapRegistry.display_name(nxt)
		"vote":
			info.text = "O mais votado vence (empate = sorteio; sem votos = aleatório)."
		"random":
			info.text = "Sorteio entre os mapas marcados."
	if Session.playlist.is_empty():
		info.text = "Marque ao menos um mapa."
		info.add_theme_color_override("font_color", C_WARN)
	_next_box.add_child(info)


func _rebuild_history() -> void:
	if Session.history.is_empty():
		_history_lbl.text = "Nenhum mapa jogado ainda."
		return
	var parts: Array = []
	for h: Dictionary in Session.history:
		parts.append("%s → %s" % [MapRegistry.display_name(h.map), h.winner])
	_history_lbl.text = "Histórico: " + "   ·   ".join(parts)


func _rebuild_footer(host: bool) -> void:
	_clear(_footer)
	var leave := Button.new()
	leave.text = "Encerrar sessão" if host else "Sair da sessão"
	_style_button(leave, Color(0.35, 0.12, 0.12), false)
	leave.pressed.connect(Session.leave)
	_footer.add_child(leave)
	if host:
		var start := Button.new()
		start.text = "▶  Iniciar próximo mapa"
		start.disabled = Session.playlist.is_empty()
		start.add_theme_font_size_override("font_size", 18)
		_style_button(start, Color(0.85, 0.50, 0.08), false)
		start.pressed.connect(Session.start_next_map)
		_footer.add_child(start)
	else:
		var wait := Label.new()
		wait.text = "Aguardando o host iniciar o próximo mapa…"
		wait.add_theme_color_override("font_color", C_DIM)
		_footer.add_child(wait)


# ── Helpers de UI ─────────────────────────────────────────────────────────────

## Texto secundário com quebra de linha (não força a largura do painel).
func _small(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(120, 0)
	l.add_theme_font_size_override("font_size", 11)
	l.add_theme_color_override("font_color", C_DIM)
	return l

func _clear(box: Control) -> void:
	for c in box.get_children():
		box.remove_child(c)
		c.queue_free()


func _row(cols: Array, header: bool) -> HBoxContainer:
	var row := HBoxContainer.new()
	for i in cols.size():
		var l := Label.new()
		l.text = str(cols[i])
		if i == 0:
			l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		else:
			l.custom_minimum_size = Vector2(48, 0)
			l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.add_theme_font_size_override("font_size", 14)
		if header:
			l.add_theme_color_override("font_color", C_DIM)
		row.add_child(l)
	return row


func _labeled(text: String, ctl: Control) -> HBoxContainer:
	var row := HBoxContainer.new()
	var l := Label.new()
	l.text = text
	l.custom_minimum_size = Vector2(70, 0)
	row.add_child(l)
	ctl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(ctl)
	return row


func _style_button(btn: Button, color: Color, selected: bool) -> void:
	for state: String in ["normal", "hover", "pressed", "focus", "disabled"]:
		var s := StyleBoxFlat.new()
		match state:
			"hover": s.bg_color = color.lightened(0.15)
			"pressed": s.bg_color = color.darkened(0.15)
			"disabled": s.bg_color = color.darkened(0.4)
			_: s.bg_color = color
		s.set_corner_radius_all(8)
		s.content_margin_left = 14
		s.content_margin_right = 14
		s.content_margin_top = 8
		s.content_margin_bottom = 8
		if selected:
			s.set_border_width_all(2)
			s.border_color = C_ACCENT
		btn.add_theme_stylebox_override(state, s)
	btn.add_theme_color_override("font_color", Color.WHITE)
