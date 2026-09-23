extends SceneTree

## Valida que a arena PICO-8 gerada carrega, instancia e tem a estrutura certa.
## Roda sem renderizador: só checa nós, recursos e configuração de arte.

const ARENA := "res://scenes/levels/moba_pico8_arena.tscn"
const SPRITES := preload("res://scripts/arena/moba_sprite_bank.gd")


func _initialize() -> void:
	print("=== VALIDA ARENA PICO-8 ===")
	var failures: Array[String] = []

	# 1) O banco de sprites enxerga a arte?
	if not SPRITES.is_available():
		failures.append("MobaSpriteBank não encontrou os PNGs do Aseprite")
	else:
		print("  ok   banco de sprites encontrou a arte")
	# Amostras de cada família.
	var checks := {
		"golem fire": SPRITES.golem("fire", 1),
		"golem wood f2": SPRITES.golem("wood", 2),
		"avatar down": SPRITES.avatar("down", 1),
		"avatar punch": SPRITES.avatar_action("punch"),
		"orb metal": SPRITES.orb("metal"),
		"tile ground": SPRITES.tile("ground"),
		"river water f2": SPRITES.river("water", 2),
		"powerup earth": SPRITES.powerup("earth"),
	}
	for label: String in checks:
		if checks[label] == null:
			failures.append("textura ausente: " + label)
		else:
			print("  ok   textura %s (%dx%d)" % [label,
				(checks[label] as Texture2D).get_width(),
				(checks[label] as Texture2D).get_height()])

	# 2) A cena carrega e instancia?
	var ps := load(ARENA) as PackedScene
	if ps == null:
		failures.append("arena não carregou")
		return _finish(failures)
	var arena := ps.instantiate()
	if arena == null:
		failures.append("arena não instanciou")
		return _finish(failures)
	print("  ok   arena instanciou")

	# 3) Estrutura esperada pelo gerente.
	for path: String in ["Camera2D", "Background", "ElementRiver", "Lane", "BaseA",
			"BaseB", "Wall1", "SpawnPoints", "Players", "Golems",
			"MultiplayerSpawner", "Manager", "HUD", "PauseMenu"]:
		if arena.get_node_or_null(path) == null:
			failures.append("nó ausente: " + path)
		else:
			print("  ok   nó %s" % path)

	# 4) Contagem de tiles (prova que a pele foi aplicada de verdade).
	var lane := arena.get_node_or_null("Lane")
	if lane != null:
		var n := lane.get_child_count()
		if n < 100:
			failures.append("Lane tem só %d tiles (esperado centenas)" % n)
		else:
			print("  ok   lane tem %d tiles" % n)
		# Um tile precisa ter textura de verdade.
		var first := lane.get_child(0) as Sprite2D
		if first == null or first.texture == null:
			failures.append("tile da lane sem textura")
		else:
			print("  ok   tile da lane usa textura %s" % first.texture.resource_path.get_file())

	# 5) O rio está em modo de arte e com geometria coerente.
	var river := arena.get_node_or_null("ElementRiver")
	if river != null:
		if not bool(river.get("art_mode")):
			failures.append("rio não está em art_mode")
		else:
			print("  ok   rio em art_mode")
		if float(river.get("bank_left_x")) >= float(river.get("bank_right_x")):
			failures.append("geometria do rio incoerente")

	# 6) O gerente está em modo de arte e aponta para o jogador PICO-8.
	var mgr := arena.get_node_or_null("Manager")
	if mgr != null:
		if not bool(mgr.get("art_mode")):
			failures.append("gerente não está em art_mode")
		else:
			print("  ok   gerente em art_mode (scale=%s)" % str(mgr.get("art_scale")))
		var scene: PackedScene = mgr.get("player_scene")
		if scene == null:
			failures.append("gerente sem player_scene")
		else:
			print("  ok   player_scene = %s" % scene.resource_path.get_file())

	arena.free()
	return _finish(failures)


func _finish(failures: Array[String]) -> void:
	print("")
	if failures.is_empty():
		print("=== ARENA PICO-8: PASS ===")
		quit(0)
		return
	print("=== ARENA PICO-8: FAIL (%d) ===" % failures.size())
	for f in failures:
		print("FAIL " + f)
	quit(1)
