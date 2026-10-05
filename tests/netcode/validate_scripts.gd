extends SceneTree

## validate_scripts.gd - Runner de validação (headless).
## Carrega (compila) cada script da Fase 0 POR CAMINHO, sem depender do registro
## de classes globais (que falha no executável do Steam em headless). Se um
## script tiver erro de parse/falta de dependência, `load()` retorna null e
## imprime o erro no console.
## Uso:  godot --headless --path <projeto> --script res://tests/netcode/validate_scripts.gd

const TARGETS := [
	"res://scripts/items/item_catalog.gd",
	"res://scripts/game/arena_rules_base.gd",
	"res://scripts/game/arena_manager_2d_base.gd",
	"res://scripts/game/hellball_manager_2d.gd",
	"res://scripts/game/hellball_manager.gd",
	"res://scripts/player/hellball_player_2d_base.gd",
	"res://scripts/player/arena_topdown_player_base.gd",
	"res://scripts/player/magnet_topdown_player.gd",
	"res://scripts/player/sword_topdown_player.gd",
	"res://scripts/player/hellball_platform_player.gd",
	"res://scripts/player/hellball_topdown_player.gd",
	"res://scripts/player/hellball_player.gd",
	"res://scripts/player/pico8_platform_player.gd",
	"res://scripts/player/pico8_fireball.gd",
	"res://scripts/player/pico8_seal.gd",
	"res://scripts/game/pico8_platform_manager.gd",
	"res://scripts/arena/warp_zone.gd",
	# ── Minigame CINCO ELEMENTOS (MOBA) ──────────────────────────────────────
	# Este runner é só um smoke de parse/carga; a validação de INVARIANTES do modo
	# (10 magias, matriz 生/克, imunidade do golem de lava, rio determinístico) e o
	# teste de RUNTIME estão em `validate_five_elements.gd` e `moba_smoke_test.gd`.
	"res://scripts/moba/elements.gd",
	"res://scripts/moba/spell_catalog.gd",
	"res://scripts/moba/golem_catalog.gd",
	"res://scripts/moba/element_river.gd",
	"res://scripts/moba/spell_zone.gd",
	"res://scripts/moba/spell_projectile.gd",
	"res://scripts/moba/river_powerup.gd",
	"res://scripts/arena/hanzi_glyph.gd",
	"res://scripts/arena/moba_tiles.gd",
	"res://scripts/units/golem_sprites.gd",
	"res://scripts/units/golem.gd",
	"res://scripts/player/moba_player.gd",
	"res://scripts/game/moba_match_manager.gd",
	# ── Protótipo PICO-8 (arte do Aseprite) ──────────────────────────────────
	# A validação de ARTE (banco de sprites, arena gerada, art_mode ligado) está
	# em `validate_pico8_arena.gd`, e o teste de RUNTIME na arena PICO-8 roda com
	# `DSH_MOBA_ARENA=res://scenes/levels/moba_pico8_arena.tscn`.
	"res://scripts/arena/moba_sprite_bank.gd",
	"res://tools/art/contact_sheet.gd",
	"res://tools/art/gif_writer.gd",
	# ── Minigame 六 HEXPUNCH ─────────────────────────────────────────────────
	# Regras/arte/rede: testes em tools/test/hex_mechanics.gd e hex_net.gd.
	"res://scripts/hex/hex_grid.gd",
	"res://scripts/hex/hex_ball.gd",
	"res://scripts/hex/hex_sim.gd",
	"res://scripts/hex/hex_art.gd",
	"res://scripts/hex/hex_player.gd",
	"res://scripts/hex/hex_level.gd",
	"res://scripts/hex/hex_manager.gd",
	# ── 五行 Wǔxíng Hexpunch (co-op; mesmo jogo, modo "wuxing") ─────────────────
	"res://scripts/hex/hex_wuxing.gd",
	"res://scripts/hex/hex_wave.gd",
]


func _initialize() -> void:
	var failures: Array[String] = []
	for path in TARGETS:
		var res := load(path)
		if res == null:
			failures.append(path)
			# o erro de parse já foi impresso pelo Godot no console
		else:
			print("OK   " + path)

	if failures.is_empty():
		print("=== ALL SCRIPTS LOADED OK ===")
		quit(0)
	else:
		print("=== FAILURES: " + str(failures.size()) + " ===")
		for f in failures:
			print("FAIL " + f)
		quit(1)
