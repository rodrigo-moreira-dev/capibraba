extends RefCounted
class_name MapRegistry

## MapRegistry - mapas da coleção jogáveis numa Sessão (fase C0).
## Uma entrada por mapa: minijogo de origem, nome, cena e o `mode` que o HUD e
## os gerentes esperam em `GameSettings.selected_mode`.
## Meta do roadmap (§8): 8 mapas por minijogo. Novos mapas entram só aqui.

const MINIGAMES := {
	"nucleo":   {"name": "Núcleo", "homage": "TowerFall, Bopl Battle"},
	"hellball": {"name": "Hellball", "homage": "Warlock, MageQuit"},
	"ninjas":   {"name": "忍 Ninjas", "homage": "TowerFall"},
}

const MAPS: Array[Dictionary] = [
	{
		"id": "core_pontes", "minigame": "nucleo", "mode": "nucleo",
		"name": "Pontes de Pedra (horizontal)",
		"scene": "res://scenes/levels/core_arena_pontes.tscn",
	},
	{
		"id": "core_poco", "minigame": "nucleo", "mode": "nucleo",
		"name": "Poço dos Portais (vertical)",
		"scene": "res://scenes/levels/core_arena_poco.tscn",
	},
	{
		"id": "hellball_passarela", "minigame": "hellball", "mode": "pico8",
		"name": "Passarela Tracejada",
		"scene": "res://scenes/levels/pico8_arena.tscn",
	},
	{
		"id": "hellball_torres", "minigame": "hellball", "mode": "pico8",
		"name": "Torres e Ilhas",
		"scene": "res://scenes/levels/pico8_arena_2.tscn",
	},
	{
		"id": "ninjas_templo", "minigame": "ninjas", "mode": "ninjas",
		"name": "Templo de Pedra",
		"scene": "res://scenes/levels/ninja_arena.tscn",
	},
]


static func ids() -> Array:
	var out: Array = []
	for m: Dictionary in MAPS:
		out.append(m.id)
	return out


## Playlist padrão de uma Sessão nova: os mapas do Núcleo (direção atual).
## Os mapas avulsos continuam registrados e o host pode habilitá-los.
static func default_playlist() -> Array:
	var out: Array = []
	for m: Dictionary in MAPS:
		if m.minigame == "nucleo":
			out.append(m.id)
	return out


static func has_map(id: String) -> bool:
	return not get_map(id).is_empty()


static func get_map(id: String) -> Dictionary:
	for m: Dictionary in MAPS:
		if m.id == id:
			return m
	return {}


## "Hellball · Passarela Tracejada"
static func display_name(id: String) -> String:
	var m := get_map(id)
	if m.is_empty():
		return "?"
	return "%s · %s" % [MINIGAMES.get(m.minigame, {}).get("name", "?"), m.name]
