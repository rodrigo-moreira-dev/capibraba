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
##     host_projectile_hit(p, v, hit) projétil deste item tocou o jogador `v`
##     host_projectile_end(p, why)   projétil deste item saiu do jogo
##     host_collect(p) -> bool       o dono deste item recolhe o projétil `p`
##
##   TODOS OS PEERS:
##     on_fx(fx, args)               efeito visual/sonoro vindo do host
##     on_projectile(p, what)        projétil deste item nasceu/acabou ("spawn", "hit"...)
##     overhead() -> Array           pips sobre a cabeça: [[n, max, cor], ...]
##     draw_overlay(ci)              desenho extra sobre o jogador (aviso, carga)
##
## Regras de ouro: 2 mecânicas por item, custo e aviso em toda habilidade; o item
## de Defesa abre UMA janela de 0,25–0,35 s que gasta a carga mesmo errando.

const RULES := preload("res://scripts/core/core_rules.gd")
const ART := preload("res://scripts/core/core_art.gd")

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


func pid() -> int:
	return player.player_index


func is_owner() -> bool:
	return player != null and player.is_multiplayer_authority()


## Host: dispara um projétil deste item.
func shoot(pos: Vector2, vel: Vector2, opts: Dictionary) -> int:
	var m := mgr()
	return m.spawn_projectile(pid(), id, pos, vel, opts) if m else -1


## Host: abre a janela de defesa deste item (a carga já foi gasta).
func open_window(duration: float) -> void:
	var m := mgr()
	if m:
		m.open_window(pid(), id, duration)


## Host: recarga do host com folga de rede (o cliente também conta a sua).
func host_ready(slack := 0.1) -> bool:
	return host_cd <= now() + slack


func host_use(cd: float) -> void:
	host_cd = now() + cd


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
	host_cd = 0.0


func host_projectile_hit(_p: Node, victim: int, hit: Dictionary) -> String:
	return mgr().resolve_hit(victim, hit)


func host_projectile_end(_p: Node, _why: String) -> void:
	pass


func host_collect(_p: Node) -> bool:
	return false


func on_projectile(_p: Node, _what: String) -> void:
	pass


func draw_overlay(_ci: CanvasItem) -> void:
	pass


func on_fx(_fx: String, _args: Array) -> void:
	pass


func on_round_reset() -> void:
	cooldown = 0.0


func overhead() -> Array:
	return []


func tick_local(delta: float) -> void:
	cooldown = maxf(cooldown - delta, 0.0)
