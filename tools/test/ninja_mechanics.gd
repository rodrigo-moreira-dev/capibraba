extends SceneTree

## ninja_mechanics.gd - testes determinísticos do minigame Ninjas.
##
## Uso (abre uma janela; precisa de renderização para o Input simulado):
##   godot --path . --script res://tools/test/ninja_mechanics.gd
##
## Congela os bots, simula teclas no jogador 1 (Input.action_press) e chama os
## pedidos do NinjaManager direto. Cobre: parede/escalada/stamina, teto, quina
## parede→teto, invisibilidade, Kawarimi, shuriken (stun), dash intangível,
## kunai letal, parry, imunidade do pisão e coleta de shuriken.
## Saída: uma linha OK/XX por checagem e "RESULTADO: OK (0 falhas)".
var p1
var p2
var mgr
var fails := 0

func _initialize() -> void:
	change_scene_to_file("res://scenes/levels/ninja_arena.tscn")
	for i in 90:
		await process_frame
	mgr = current_scene.get_node("NinjaManager")
	for p in current_scene.get_node("Players").get_children():
		if p.player_index == 1: p1 = p
		if p.player_index == 2: p2 = p
	await _freeze_others(1.2)

	# ── A: parede + escalada + stamina ──
	p1.global_position = Vector2(12, 100); p1.velocity = Vector2.ZERO
	Input.action_press("move_left")
	await _wait(0.25)
	_check("A1 gruda na parede", p1.state == 1)
	Input.action_press("move_forward")
	var y0: float = p1.global_position.y
	await _wait(0.4)
	_check("A2 escala para cima", p1.global_position.y < y0 - 10)
	Input.action_release("move_forward")
	await _wait(1.8)
	_check("A3 stamina acaba e solta", p1.state == 0)
	Input.action_release("move_left")
	await _wait(1.0)

	# ── B: teto ──
	Input.action_press("jump")
	p1.global_position = Vector2(60, 56); p1.velocity = Vector2(0, -180)
	await _wait(0.3)
	_check("B1 gruda no teto segurando pulo", p1.state == 2)
	Input.action_release("jump")
	Input.action_press("move_right")
	var x0: float = p1.global_position.x
	await _wait(0.3)
	_check("B2 anda no teto", p1.global_position.x > x0 + 8 and p1.state == 2)
	await _wait(0.8)
	_check("B3 passa da borda e sai do teto", p1.state != 2)
	Input.action_release("move_right")
	await _wait(1.2)

	# ── C: invisibilidade ──
	p1.global_position = Vector2(20, 146); p1.velocity = Vector2.ZERO
	await _wait(0.5)
	Input.action_press("move_back")
	await _wait(1.0)
	_check("C1 ainda carregando (1 s)", not p1.invisible and p1.pose == "crouch")
	await _wait(1.2)
	_check("C2 invisível após 2 s", p1.invisible)
	Input.action_release("move_back")
	Input.action_press("ninja_attack")
	await _wait(0.05)
	Input.action_release("ninja_attack")
	await _wait(0.1)
	_check("C3 atacar revela", not p1.invisible)
	await _wait(0.5)

	# ── D: Kawarimi contra kunai ──
	p1.global_position = Vector2(20, 146); p2.global_position = Vector2(30, 146)
	p2.facing = -1.0
	await _wait(0.3)
	var kw: int = p1.kawarimis
	Input.action_press("ninja_kawarimi")
	await _wait(0.05)
	Input.action_release("ninja_kawarimi")
	mgr.request_attack(2, Vector2.LEFT)
	await _wait(0.3)
	_check("D1 sobrevive com Kawarimi", p1.state != 5)
	_check("D2 gasta 1 carga", p1.kawarimis == kw - 1)
	_check("D3 reaparece atrás do atacante", p1.global_position.x > p2.global_position.x)
	await _wait(0.5)

	# ── E: shuriken atordoa ──
	p1.global_position = Vector2(20, 146); p2.global_position = Vector2(60, 146)
	await _wait(0.3)
	mgr.request_throw(2, Vector2(54, 146), Vector2.LEFT)
	await _wait(0.4)
	_check("E1 shuriken atordoa", p1.state == 4)
	_check("E2 shuriken NÃO mata", p1.state != 5)
	await _wait(1.0)

	# ── F: dash intangível ──
	p1.global_position = Vector2(20, 146); p2.global_position = Vector2(30, 146)
	await _wait(1.1)  # passa a imunidade de stun
	Input.action_press("move_right")
	Input.action_press("dash")
	await _wait(0.03)
	mgr.request_attack(2, Vector2.LEFT)
	Input.action_release("dash")
	Input.action_release("move_right")
	await _wait(0.2)
	_check("F1 dash intangível sobrevive à kunai", p1.state != 5)
	await _wait(0.8)

	# ── G: kunai sem Kawarimi mata ──
	p1.global_position = Vector2(20, 146); p2.global_position = Vector2(30, 146)
	await _wait(0.3)
	mgr.request_attack(2, Vector2.LEFT)
	await _wait(0.3)
	_check("G1 kunai mata", p1.state == 5)

	# ── H: parry (duas kunais de frente) ──
	mgr._start_round()
	await _wait(1.2)
	p1.global_position = Vector2(20, 146); p2.global_position = Vector2(32, 146)
	await _wait(0.2)
	mgr.request_attack(1, Vector2.RIGHT)
	mgr.request_attack(2, Vector2.LEFT)
	await _wait(0.3)
	_check("H1 parry: ninguém morre", p1.state != 5 and p2.state != 5)

	# ── I: pisão atordoa, 2º pisão durante a imunidade não ──
	p1.global_position = Vector2(20, 146); p2.global_position = Vector2(20, 138)
	await _wait(0.1)
	mgr.request_stomp(2, 1)
	await _wait(0.05)
	_check("I1 pisão atordoa", p1.state == 4)
	await _wait(0.9)
	p2.global_position = Vector2(20, 138)
	mgr.request_stomp(2, 1)
	await _wait(0.05)
	_check("I2 imunidade de 1 s após o stun", p1.state != 4)
	await _wait(1.2)

	# ── J: coleta de shuriken cravada ──
	p1.global_position = Vector2(60, 146); p2.global_position = Vector2(20, 146)
	await _wait(0.2)
	var sh: int = p1.shurikens
	mgr.request_throw(1, Vector2(64, 146), Vector2.RIGHT)
	await _wait(1.2)
	_check("J1 lançar gasta 1", p1.shurikens == sh - 1)
	var stuck = null
	for n in mgr._shuriken_nodes.values():
		if is_instance_valid(n) and n.is_collectable(): stuck = n
	_check("J2 shuriken cravou", stuck != null)
	if stuck:
		p1.global_position = stuck.global_position
		await _wait(0.2)
		_check("J3 recolheu", p1.shurikens == sh)

	# ── K: quina parede → teto ──
	p1.global_position = Vector2(12, 20); p1.velocity = Vector2.ZERO
	Input.action_press("move_left")
	await _wait(0.2)
	Input.action_press("move_forward")
	await _wait(0.5)
	Input.action_release("move_left")
	_check("K1 subindo a parede vira teto na quina", p1.state == 2)
	Input.action_release("move_forward")

	print("RESULTADO: %s (%d falhas)" % ["OK" if fails == 0 else "FALHOU", fails])
	quit()

func _check(label: String, ok: bool) -> void:
	if not ok: fails += 1
	print("%s  %s   [p1 st=%d pos=%s pose=%s inv=%s kw=%d]" % ["OK " if ok else "XX ", label, p1.state, p1.global_position.round(), p1.pose, p1.invisible, p1.kawarimis])

func _wait(t: float) -> void:
	var end := Time.get_ticks_msec() + int(t * 1000)
	while Time.get_ticks_msec() < end:
		await physics_frame
		_hold()

func _freeze_others(t: float) -> void:
	await _wait(t)

func _hold() -> void:
	for p in current_scene.get_node("Players").get_children():
		if p != p1:
			p._locked = 999.0
			p.velocity = Vector2.ZERO
