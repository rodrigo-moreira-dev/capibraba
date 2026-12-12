extends Node
class_name CoreItem

## CoreItem - Base dos 24 itens do Núcleo Universal (docs/nucleo_universal.md §6).
##
## Um item é um nó filho do CorePlayer e existe em TODOS os peers (o loadout de
## cada jogador é conhecido por todos). O mesmo script tem três lados:
##
##   CLIENTE (só na autoridade do jogador):
##     on_input(inp, delta)          lê o input do seu eixo e pede ao host
##     physics_override(delta, inp)  true = assumiu o movimento neste frame
##     replaces_dash() / dash(inp)   itens que trocam o dash do núcleo
##     bot_input(inp, target, d)     como o bot usa o item
##
##   HOST (no nó deste item dentro do jogador, no host):
##     host_request(action, args)    pedido validado do dono (via CoreManager)
##     host_window_hit(hit) -> bool  janela de defesa aberta: true = golpe anulado
##     host_incoming(hit)            passiva que altera golpe RECEBIDO
##     host_landed(victim, hit, res) passiva que reage a golpe CAUSADO
##     host_tick(delta)              objetos persistentes, zonas, etc.
##     host_round_start()            recarrega cargas por rodada
##
##   TODOS OS PEERS:
##     on_fx(fx, args)               efeito visual/sonoro vindo do host
##     overhead() -> Array           pips sobre a cabeça: [[n, max, cor], ...]
##
## Regras de ouro: 2 mecânicas por item, custo e aviso em toda habilidade; o item
## de Defesa abre UMA janela de 0,25–0,35 s que gasta a carga mesmo errando.

const RULES := preload("res://scripts/core/core_rules.gd")

## Metadados (sobrescritos por cada item)
var id := ""
var item_name := ""
var axis := "attack"        ## "attack" (J), "utility" (K) ou "defense" (L)

var player: Node            ## o CorePlayer dono
var cooldown := 0.0         ## espelho local (UI); o host guarda o seu em `host_cd`
var host_cd := 0.0


func setup(p: Node) -> void:
	player = p


func mgr() -> Node:
	return player.get_tree().get_first_node_in_group("core_manager") if player else null


## Pede ao host uma ação deste item (o host chama `host_request`).
func request(action: String, args: Array = []) -> void:
	var m := mgr()
	if m:
		m.to_host("request_item", [player.player_index, id, action, args])


## Host: transmite um efeito deste item para todos os peers (`on_fx`).
func fx(fx_name: String, args: Array = []) -> void:
	var m := mgr()
	if m:
		m.item_fx(player.player_index, id, fx_name, args)


func now() -> float:
	var m := mgr()
	return m.now() if m else 0.0


# ── Ganchos (padrões vazios) ──────────────────────────────────────────────────

func apply_stats(_stats: Dictionary) -> void:
	pass


func on_input(_inp: Dictionary, _delta: float) -> void:
	pass


func physics_override(_delta: float, _inp: Dictionary) -> bool:
	return false


func replaces_dash() -> bool:
	return false


func dash(_inp: Dictionary) -> void:
	pass


func bot_input(_inp: Dictionary, _target: Node, _dist: float) -> void:
	pass


func host_request(_action: String, _args: Array) -> void:
	pass


func host_window_hit(_hit: Dictionary) -> bool:
	return false


func host_incoming(_hit: Dictionary) -> void:
	pass


func host_landed(_victim: int, _hit: Dictionary, _result: String) -> void:
	pass


func host_tick(_delta: float) -> void:
	pass


func host_round_start() -> void:
	pass


func on_fx(_fx: String, _args: Array) -> void:
	pass


func on_round_reset() -> void:
	cooldown = 0.0


func overhead() -> Array:
	return []


func tick_local(delta: float) -> void:
	cooldown = maxf(cooldown - delta, 0.0)
