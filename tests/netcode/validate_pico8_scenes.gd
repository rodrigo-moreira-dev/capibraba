extends SceneTree

## validate_pico8_scenes.gd - Checa se as cenas do modo PICO-8 carregam/instanciam.
## Uso: godot --headless --path <projeto> --script res://tests/netcode/validate_pico8_scenes.gd

const SCENES := [
	"res://scenes/player/pico8_platform_player.tscn",
	"res://scenes/player/pico8_fireball.tscn",
	"res://scenes/player/pico8_seal.tscn",
	"res://scenes/levels/pico8_arena.tscn",
	"res://scenes/levels/pico8_arena_2.tscn",
]


func _initialize() -> void:
	var failures: Array[String] = []
	for path in SCENES:
		var packed: PackedScene = load(path)
		if packed == null:
			failures.append(path)
			continue
		var inst := packed.instantiate()
		if inst == null:
			failures.append(path + " (instantiate)")
			continue
		# Não adiciona à árvore (evita side effects); só valida parse/instância.
		inst.free()
		print("OK   " + path)

	if failures.is_empty():
		print("=== ALL PICO-8 SCENES OK ===")
		quit(0)
	else:
		for f in failures:
			print("FAIL " + f)
		quit(1)
