extends RefCounted
class_name CoreInput

## CoreInput - Ações de input do Núcleo Universal (docs/nucleo_universal.md §5).
## As ações são registradas em tempo de execução (não mexem no project.godot nem
## nas ações dos jogos avulsos). Movimento e pulo reusam move_* e jump.
##
##   Ação            Teclado / mouse          Controle
##   core_attack     J / clique esquerdo      X
##   core_utility    K / clique direito       Y
##   core_defense    L / Ctrl                 B
##   core_dash       Shift                    L2
##   core_punch      U (segurar carrega)      R2
##   core_guard      I                        RB

const ACTIONS := {
	"core_attack":  {"keys": [KEY_J], "mouse": [MOUSE_BUTTON_LEFT], "joy": [JOY_BUTTON_X]},
	"core_utility": {"keys": [KEY_K], "mouse": [MOUSE_BUTTON_RIGHT], "joy": [JOY_BUTTON_Y]},
	"core_defense": {"keys": [KEY_L, KEY_CTRL], "joy": [JOY_BUTTON_B]},
	"core_dash":    {"keys": [KEY_SHIFT], "axis": [JOY_AXIS_TRIGGER_LEFT]},
	"core_punch":   {"keys": [KEY_U], "axis": [JOY_AXIS_TRIGGER_RIGHT]},
	"core_guard":   {"keys": [KEY_I], "joy": [JOY_BUTTON_RIGHT_SHOULDER]},
}

static var _registered := false


## Registra as ações uma vez por execução.
static func ensure() -> void:
	if _registered:
		return
	_registered = true
	for action: String in ACTIONS:
		if InputMap.has_action(action):
			continue
		InputMap.add_action(action, 0.5)
		var cfg: Dictionary = ACTIONS[action]
		for k: int in cfg.get("keys", []):
			var ev := InputEventKey.new()
			ev.physical_keycode = k
			InputMap.action_add_event(action, ev)
		for b: int in cfg.get("mouse", []):
			var ev := InputEventMouseButton.new()
			ev.button_index = b
			InputMap.action_add_event(action, ev)
		for b: int in cfg.get("joy", []):
			var ev := InputEventJoypadButton.new()
			ev.button_index = b
			InputMap.action_add_event(action, ev)
		for a: int in cfg.get("axis", []):
			var ev := InputEventJoypadMotion.new()
			ev.axis = a
			ev.axis_value = 1.0
			InputMap.action_add_event(action, ev)


## Input vazio (jogador travado, bot sem decisão, teste).
static func empty() -> Dictionary:
	return {
		"x": 0.0, "y": 0.0, "jump": false, "jump_held": false, "dash": false,
		"punch_held": false, "guard_held": false,
		"attack": false, "attack_held": false, "attack_rel": false,
		"utility": false, "utility_held": false, "utility_rel": false,
		"defense": false, "defense_held": false, "defense_rel": false,
	}


## Lê o teclado/controle local.
static func gather() -> Dictionary:
	ensure()
	var inp := empty()
	inp.x = _snap(Input.get_axis("move_left", "move_right"))
	inp.y = _snap(Input.get_axis("move_forward", "move_back"))
	inp.jump = Input.is_action_just_pressed("jump")
	inp.jump_held = Input.is_action_pressed("jump")
	inp.dash = Input.is_action_just_pressed("core_dash")
	inp.punch_held = Input.is_action_pressed("core_punch")
	inp.guard_held = Input.is_action_pressed("core_guard")
	for slot: String in ["attack", "utility", "defense"]:
		var a := "core_" + slot
		inp[slot] = Input.is_action_just_pressed(a)
		inp[slot + "_held"] = Input.is_action_pressed(a)
		inp[slot + "_rel"] = Input.is_action_just_released(a)
	return inp


## Direcional digital (8 direções): analógico vira -1/0/1.
static func _snap(v: float) -> float:
	return 0.0 if absf(v) < 0.4 else signf(v)
