extends Control

## Menu do Núcleo Universal (docs/nucleo_universal.md §9). O Default é o beta;
## os outros 7 modos entram nas fases N6/N7.
const MODES := [
	{id = "session",   name = "Núcleo · Default", desc = "8 arquétipos, melhor-de-3.\n1 golpe quebra o escudo.", color = Color(0.55, 0.40, 0.85), available = true},
	{id = "custom",    name = "Custom",          desc = "Monte o seu com 3\ndos 24 itens.",           color = Color(0.40, 0.55, 0.85), available = false},
	{id = "race",      name = "Corrida",         desc = "Cronometrado até a\nlinha de chegada.",       color = Color(0.25, 0.70, 0.30), available = false},
	{id = "soccer",    name = "Futebol",         desc = "Leve a bola ao gol\nadversário.",             color = Color(0.20, 0.60, 0.45), available = false},
	{id = "survival",  name = "Sobrevivência",   desc = "Último de pé numa\narena que encolhe.",       color = Color(0.80, 0.25, 0.15), available = false},
	{id = "collect",   name = "Coleta",          desc = "Segure os cristais\npor mais tempo.",         color = Color(0.60, 0.25, 0.75), available = false},
	{id = "king",      name = "Rei da Colina",   desc = "Domine a zona central\ne acumule pontos.",    color = Color(0.15, 0.55, 0.80), available = false},
	{id = "chaos",     name = "Caos Total",      desc = "Free-for-all com\npower-ups no mapa.",       color = Color(0.90, 0.55, 0.05), available = false},
]

## Jogos avulsos: saíram do menu (N-10), continuam no repositório e servem de
## fonte de conteúdo. `SHOW_LEGACY = true` os mostra de novo (desenvolvimento).
const SHOW_LEGACY := false
const LEGACY_MODES := [
	{id = "session",        name = "Sessão
Hellball + Ninjas",   desc = "Vários mapas seguidos na
mesma sala. Placar acumulado.", color = Color(0.55, 0.40, 0.85), available = true},
	{id = "last_standing", name = "Last Capivara\nStanding",  desc = "Plataformas somem.\nÚltimo de pé vence.",  color = Color(0.80, 0.25, 0.15), available = true},
	{id = "hellball",      name = "Hellball",                 desc = "Charge Gun empurra para a lava.\nTeleport Gun troca de lugar!", color = Color(0.95, 0.40, 0.05), available = true},
	{id = "hellball_platform", name = "Hellball\nPlataforma",  desc = "2D de lado. Pulos e\nplataformas na lava.",   color = Color(0.90, 0.55, 0.15), available = true},
	{id = "pico8", name = "PICO-8\nProva de Conceito",  desc = "Barrigada, bola de fogo\ne selo. Warp Pac-Man.",   color = Color(0.85, 0.30, 0.55), available = true},
	{id = "hellball_topdown",  name = "Hellball\nTopdown",     desc = "2D visto de cima.\nMira no mouse.",          color = Color(0.95, 0.65, 0.10), available = true},
	{id = "magnet",         name = "Ímãs",                     desc = "Polos opostos se atraem.\nArrraste rivais para a lava!", color = Color(0.30, 0.55, 1.00), available = true},
	{id = "swords",         name = "Espadas",                  desc = "Espada 1-hit-kill.\nEspada x Espada = parry!", color = Color(0.80, 0.30, 0.25), available = true},
	{id = "moba",           name = "五 · Cinco\nElementos",     desc = "MOBA 1x1 topdown. 2 orbs\n= 1 magia. Rio elemental.", color = Color(0.63, 0.72, 0.86), available = true},
	{id = "moba_pico8",     name = "五 · Protótipo\nPICO-8",    desc = "O mesmo MOBA com arte\ndo Aseprite. 8px, 16 cores.", color = Color(0.99, 0.80, 0.10), available = true},
	{id = "ninjas",         name = "忍 · Ninjas",               desc = "TowerFall com ninjas. Kunai
mata, Kawarimi salva.",     color = Color(0.36, 0.34, 0.46), available = true},
	{id = "hexpunch",       name = "六 · Hexpunch",            desc = "Peões num tabuleiro hexagonal.
Rebata a bola no tempo!", color = Color(0.85, 0.42, 0.10), available = true},
	{id = "wuxing_hexpunch", name = "五行 · Wǔxíng\nHexpunch",  desc = "Co-op: 5 elementos defendem\na ilha de ondas de hellballs.", color = Color(0.30, 0.52, 0.40), available = true},
	{id = "capivara_bomb", name = "Capivara Bomb",            desc = "Passe a bomba antes\nque exploda.",         color = Color(0.90, 0.55, 0.05), available = false},
	{id = "king_of_hill",  name = "King of the Hill",         desc = "Domine a zona e\nacumule pontos.",          color = Color(0.15, 0.55, 0.80), available = false},
	{id = "race",          name = "Corrida de\nObstáculos",   desc = "Primeiro ao fim\nvence.",                   color = Color(0.25, 0.70, 0.30), available = false},
	{id = "food_theft",    name = "Roubo de Comida",          desc = "Roube comida da\ntoca dos rivais.",         color = Color(0.60, 0.25, 0.75), available = false},
]

@onready var modes_grid: GridContainer = $Layout/CC/ModesGrid
@onready var back_btn:   Button        = $Layout/Header/BackBtn


func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	back_btn.pressed.connect(
		func(): get_tree().change_scene_to_file("res://scenes/ui/main_menu.tscn")
	)
	_style_back(back_btn)
	for m: Dictionary in MODES:
		modes_grid.add_child(_make_card(m))
	if SHOW_LEGACY:
		for m: Dictionary in LEGACY_MODES:
			modes_grid.add_child(_make_card(m))


func _make_card(mode: Dictionary) -> Control:
	var available: bool = mode.get("available", false)
	var color: Color    = mode.get("color", Color.GRAY)

	var vbox := VBoxContainer.new()
	vbox.custom_minimum_size = Vector2(210, 0)

	var btn := Button.new()
	btn.text                = mode.get("name", "?")
	btn.custom_minimum_size = Vector2(0, 90)
	btn.disabled            = not available
	btn.autowrap_mode       = TextServer.AUTOWRAP_WORD_SMART
	_style_card_btn(btn, color, available)
	if available:
		var mode_id: String = mode.get("id", "")
		btn.pressed.connect(func(): _select(mode_id))
	vbox.add_child(btn)

	var desc := Label.new()
	desc.text                 = mode.get("desc", "")
	desc.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	desc.autowrap_mode        = TextServer.AUTOWRAP_WORD_SMART
	desc.add_theme_font_size_override("font_size", 12)
	desc.modulate             = Color(0.85, 0.85, 0.85) if available else Color(0.45, 0.45, 0.45)
	vbox.add_child(desc)

	if not available:
		var soon := Label.new()
		soon.text                 = "— Em Breve —"
		soon.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		soon.add_theme_font_size_override("font_size", 11)
		soon.modulate             = Color(0.45, 0.45, 0.45)
		vbox.add_child(soon)

	return vbox


func _style_card_btn(btn: Button, color: Color, available: bool) -> void:
	var off := Color(0.18, 0.18, 0.22)
	for state: String in ["normal", "hover", "pressed", "disabled"]:
		var s := StyleBoxFlat.new()
		match state:
			"normal":   s.bg_color = color if available else off
			"hover":    s.bg_color = color.lightened(0.20) if available else off.lightened(0.08)
			"pressed":  s.bg_color = color.darkened(0.20)  if available else off
			"disabled": s.bg_color = off
		s.set_corner_radius_all(10)
		s.content_margin_left   = 12
		s.content_margin_right  = 12
		s.content_margin_top    = 8
		s.content_margin_bottom = 8
		btn.add_theme_stylebox_override(state, s)
	var fc := Color.WHITE if available else Color(0.45, 0.45, 0.45)
	btn.add_theme_color_override("font_color", fc)
	btn.add_theme_color_override("font_disabled_color", fc)
	btn.add_theme_font_size_override("font_size", 16)


func _style_back(btn: Button) -> void:
	for state: String in ["normal", "hover", "pressed"]:
		var s := StyleBoxFlat.new()
		s.bg_color = Color(0.18, 0.22, 0.35) if state == "normal" else Color(0.25, 0.30, 0.45)
		s.set_corner_radius_all(6)
		btn.add_theme_stylebox_override(state, s)
	btn.add_theme_color_override("font_color", Color.WHITE)


func _select(mode_id: String) -> void:
	GameSettings.selected_mode = mode_id
	# Last Standing e PICO-8 têm uma etapa extra de seleção de arena
	if mode_id == "last_standing" or mode_id == "pico8":
		get_tree().change_scene_to_file("res://scenes/ui/arena_select.tscn")
	else:
		get_tree().change_scene_to_file("res://scenes/ui/lobby.tscn")
