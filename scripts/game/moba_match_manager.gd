extends ArenaManager2DBase
class_name MobaMatchManager

## ATENCAO (headless): referencias a outro `class_name` vem de `preload`.
const ELEMENTS := preload("res://scripts/moba/elements.gd")
const SPELLS := preload("res://scripts/moba/spell_catalog.gd")
const GOLEMS := preload("res://scripts/moba/golem_catalog.gd")
const GOLEM_SCENE := preload("res://scenes/units/golem.tscn")

## MobaMatchManager - gerente do minigame CINCO ELEMENTOS (MOBA 2D topdown).
##
## SERVIDOR-AUTORITATIVO para tudo que e critico (Invariants N1-N4): dano letal,
## morte, abate, essencia (ouro), invocacao de golem e o RESULTADO da partida. O
## cliente e autoritativo apenas para o PROPRIO movimento e para os efeitos locais
## (particulas, previsao de gasto de mana) - ele NUNCA diz "matei".
##
## MODOS (todos suportados pela mesma cena, mudando so a atribuicao de TIME e as
## TAXAS - nunca dano/HP/cooldown de magia, que sao constantes, doc secao 8):
##   1v1  -> 2 jogadores, times A e B. E o modo PRIMARIO (esporte solitario).
##   2v2  -> 4 jogadores, 2 por time. Mesma lane, rio mais frequente.
##   FFA  -> todos contra todos, cada jogador e o proprio time.
##
## A VITORIA e por TIME sobrevivente (ultimo time com alguem de pe), o que faz os
## tres modos cairem na MESMA condicao de fim - menos caminho de codigo.

## MODOS
enum Mode { DUEL_1V1, TEAMS_2V2, FREE_FOR_ALL }

@export var mode: Mode = Mode.DUEL_1V1
## Semente da partida: garante o MESMO rio em todos os peers e nos replays.
@export var match_seed: int = 20260101
@export var respawn_time: float = 8.0

## ── ARTE (opt-in) ────────────────────────────────────────────────────────────
## `art_mode` liga os sprites PICO-8 gerados no Aseprite (arena do protótipo);
## desligado, tudo fica exatamente como nas arenas antigas (procedural).
## `art_scale` é a ampliação INTEIRA do sprite de 16px na tela.
@export var art_mode: bool = false
@export var art_scale: float = 1.0

## Teto de golems SIMULTANEOS por time (protege a perf e o balanceamento).
const TEAM_GOLEM_CAP := 6
## Essencia ganha por abate de jogador.
const ESSENCE_PER_PLAYER_KILL := 40

## team_id -> Array[player_id]
var teams: Dictionary = {}
## player_id -> team_id
var player_team: Dictionary = {}
## player_id -> segundos ate renascer
var _respawn: Dictionary = {}
## team_id -> abates de jogador (placar do modo)
var team_kills: Dictionary = {}
## Direitos de dano: player_id -> {attacker_id: dano_acumulado}
var _damage_log: Dictionary = {}
var _wave_index: int = 0
var _finished := false


func _ready() -> void:
	add_to_group("moba_manager")
	add_to_group("last_standing_manager")
	# O fim de partida neste modo e por TIME, nao por vidas individuais: mantemos
	# as vidas do base altas para que ele nao elimine ninguem sozinho.
	MatchSettings.lives_per_player = 99
	if intro_text.is_empty():
		intro_text = "äº” - CINCO ELEMENTOS: 2 orbs = 1 magia. A modalidade principal e 1x1."
	if mode_hint.is_empty():
		mode_hint = "1..5: orbs  |  Q: conjurar  |  F: invocar golem  |  E: soco  |  Ctrl: guarda  |  Shift: dash (1,3 s)"
	# Os golems sao spawnados por RPC dedicado (`_create_golem`), NAO pelo
	# MultiplayerSpawner: o golem precisa de element/team/owner_id/wave no momento
	# da criacao, e um spawn replicado pelo spawner chegaria sem esses parametros.
	super._ready()
	# Liga o rio elemental (se a cena tiver um) a semente desta partida. Depois do
	# super para nao atrasar o spawn dos jogadores nem a conexao de sinais.
	_configure_river()


func _configure_river() -> void:
	var river := get_tree().get_first_node_in_group("element_river")
	if river == null:
		return
	river.set("match_seed", match_seed)
	# So o servidor decide o ritmo; os clientes recebem por RPC.
	river.set("rate_scale", _river_rate_scale())


## 1v1 e o ritmo de referencia; 2v2 e FFA aceleram (rio mais frequente), o que
## muda a TAXA sem tocar em dano/HP/cooldown de magia (doc secao 8).
func _river_rate_scale() -> float:
	match mode:
		Mode.DUEL_1V1:
			return 1.0
		Mode.TEAMS_2V2:
			return 1.12
		Mode.FREE_FOR_ALL:
			return 1.28
	return 1.0


# â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•
# TIMES
# â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•

func _spawn_player(id: int) -> void:
	super._spawn_player(id)
	_assign_team_for(id)
	_broadcast_teams.rpc(teams, player_team)


## Atribui o time de um jogador conforme o modo e propaga ao no do jogador.
func _assign_team_for(id: int) -> void:
	if player_team.has(id):
		return
	var ids: Array = NetworkManager.players.keys()
	ids.sort()
	var team := 0
	match mode:
		Mode.DUEL_1V1:
			team = 0 if ids.find(id) == 0 else 1
		Mode.TEAMS_2V2:
			# Alterna A/B/A/B para manter os times parelhos na ordem de entrada.
			team = int(ids.find(id)) % 2
		Mode.FREE_FOR_ALL:
			team = int(ids.find(id))
	if not teams.has(team):
		teams[team] = []
	if not teams[team].has(id):
		teams[team].append(id)
	player_team[id] = team
	team_kills[team] = team_kills.get(team, 0)
	_apply_team_to_player(id, team)


## Aplica time + afinidade elemental ao no do jogador (afinidade = identidade).
func _apply_team_to_player(id: int, team: int) -> void:
	var p := get_player_node(id)
	if p == null:
		return
	p.set("team", team)
	p.set("affinity", ELEMENTS.ORDER[team % ELEMENTS.ORDER.size()])


@rpc("authority", "call_local", "reliable")
func _broadcast_teams(team_map: Dictionary, pteam: Dictionary) -> void:
	teams = team_map
	player_team = pteam
	for id: int in pteam.keys():
		_apply_team_to_player(id, int(pteam[id]))


# â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•
# DANO, MORTE E RESPAWN (servidor arbitra)
# â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•

## Cliente -> Servidor: reporta dano que ELE sofreu. O servidor acumula para
## atribuir o abate. So o dono do no pode reportar o proprio dano.
@rpc("any_peer", "call_remote", "reliable")
func report_player_damage(victim_id: int, amount: float, attacker_id: int, _element: String) -> void:
	if not multiplayer.is_server():
		return
	var sid := multiplayer.get_remote_sender_id()
	if sid != 0 and victim_id != sid:
		return
	if not _damage_log.has(victim_id):
		_damage_log[victim_id] = {}
	if attacker_id != -1 and attacker_id != victim_id:
		var log: Dictionary = _damage_log[victim_id]
		log[attacker_id] = float(log.get(attacker_id, 0.0)) + maxf(0.0, amount)


## Cliente -> Servidor: o jogador morreu. O servidor decide o que isso significa.
@rpc("any_peer", "call_remote", "reliable")
func report_player_death(victim_id: int, killer_id: int) -> void:
	if not multiplayer.is_server():
		return
	var sid := multiplayer.get_remote_sender_id()
	# O dono do no pode reportar a propria morte; a chamada local chega com sid 0.
	if sid != 0 and victim_id != sid:
		return
	_on_player_death(victim_id, killer_id)


## Reflexo de Inveja: o servidor manda o atacante aplicar o dano refletido em si.
@rpc("any_peer", "call_remote", "reliable")
func request_reflect(reflector_id: int, attacker_id: int, amount: float) -> void:
	if not multiplayer.is_server():
		return
	var sid := multiplayer.get_remote_sender_id()
	if sid != 0 and reflector_id != sid:
		return
	var atk := get_player_node(attacker_id)
	if atk == null:
		return
	# O proprio alvo aplica em si (e a autoridade do no dele).
	_apply_reflect.rpc_id(attacker_id, amount)


@rpc("authority", "call_remote", "reliable")
func _apply_reflect(amount: float) -> void:
	# Cada peer aplica no PROPRIO no do jogador atacado.
	for p: Node2D in get_tree().get_nodes_in_group("player"):
		if p.is_multiplayer_authority() and p.has_method("take_elemental_damage"):
			p.take_elemental_damage(amount, "metal", -1)
			return


func _on_player_death(victim_id: int, killer_id: int) -> void:
	if _finished:
		return
	var credit := _credit_killer(victim_id, killer_id)
	# Placar e essencia para quem matou.
	if credit != -1 and credit != victim_id:
		var killer_team: int = int(player_team.get(credit, -1))
		team_kills[killer_team] = int(team_kills.get(killer_team, 0)) + 1
		var kp := get_player_node(credit)
		if kp != null:
			kp.set("essence", int(kp.get("essence")) + ESSENCE_PER_PLAYER_KILL)
			kp.set("level", mini(18, int(kp.get("level")) + 1))
	_announce_kill.rpc(credit, victim_id)
	SfxBus.play("explosion")
	_respawn[victim_id] = respawn_time
	var vp := get_player_node(victim_id)
	if vp != null:
		vp.set("hp", 0.0)
		# Esconde o corpo durante o respawn (nao da para "matar de novo").
		vp.visible = false
		vp.set_physics_process(false)
	# O time ficou sem ninguem de pe? Entao a partida acabou.
	_check_match_end()


## Atribui o abate a quem mais causou dano na vitima (last_attacker refinado por
## log de dano). Devolve -1 se ninguem tem credito.
func _credit_killer(victim_id: int, fallback: int) -> int:
	var log: Dictionary = _damage_log.get(victim_id, {})
	_damage_log.erase(victim_id)
	var best := -1
	var best_dmg := 0.0
	for attacker: int in log.keys():
		var d := float(log[attacker])
		if d > best_dmg:
			best_dmg = d
			best = attacker
	if best != -1:
		return best
	return fallback


func _team_wiped(team_id: int) -> bool:
	if team_id < 0:
		return false
	var alive := 0
	for pid: int in player_team.keys():
		if int(player_team[pid]) != team_id:
			continue
		if not _respawn.has(pid):
			alive += 1
	return alive == 0


func _check_match_end() -> void:
	if _finished:
		return
	var alive_teams: Array[int] = []
	for t: int in teams.keys():
		if not _team_wiped(t):
			alive_teams.append(t)
	if alive_teams.size() > 1:
		return
	# Vencedor: um representante do time que sobrou (prefere quem esta de pe).
	var winner := -1
	if alive_teams.size() == 1:
		var t: int = alive_teams[0]
		var members: Array = teams.get(t, [])
		for pid: int in members:
			if not _respawn.has(pid):
				winner = pid
				break
		if winner == -1 and members.size() > 0:
			winner = members[0]
	_finish(winner)


func _finish(winner_id: int) -> void:
	if _finished:
		return
	_finished = true
	_announce_winner.rpc(winner_id)


func _physics_process(delta: float) -> void:
	if not multiplayer.is_server():
		return
	# Respawn: acumula e coleta primeiro, para nao mutar o Dictionary durante a
	# iteracao (que e o bug classico de "skip" em GDScript).
	var ready_ids: Array[int] = []
	for pid: int in _respawn.keys():
		_respawn[pid] = float(_respawn[pid]) - delta
		if float(_respawn[pid]) <= 0.0:
			ready_ids.append(pid)
	for pid: int in ready_ids:
		_respawn.erase(pid)
		_revive(pid)


func _revive(pid: int) -> void:
	var p := get_player_node(pid)
	if p == null:
		return
	var spawn := _spawn_point_for(pid)
	p.global_position = spawn
	p.velocity = Vector2.ZERO
	p.set("hp", float(p.get("MAX_HP")))
	p.set("mana", float(p.get("MAX_MANA")))
	p.visible = true
	p.set_physics_process(true)
	_revive_fx.rpc(spawn, pid)


func _spawn_point_for(pid: int) -> Vector2:
	var spawn_node := get_node_or_null("../SpawnPoints")
	if spawn_node == null or spawn_node.get_child_count() == 0:
		return Vector2(0, 0)
	var pts := spawn_node.get_children()
	var idx: int = maxi(0, NetworkManager.players.keys().find(pid))
	return (pts[idx % pts.size()] as Node2D).position


@rpc("authority", "call_local", "reliable")
func _revive_fx(pos: Vector2, pid: int) -> void:
	SfxBus.play("teleport")
	spawn_burst(pos, Color(0.61, 0.72, 0.90, 0.9), 18, 0.4, 110.0)
	var p := get_player_node(pid)
	if p != null and p.has_method("play_swap_flash"):
		p.play_swap_flash()


@rpc("authority", "call_local", "reliable")
func _announce_kill(killer_id: int, victim_id: int) -> void:
	var hud := get_tree().get_first_node_in_group("hud")
	if hud == null:
		return
	var txt := "%s abateu %s" % [_name_of(killer_id), _name_of(victim_id)]
	if hud.has_method("show_event_announcement"):
		hud.show_event_announcement(txt, 2.5)
	if hud.has_method("update_scoreboard"):
		hud.update_scoreboard(team_kills, {})


func _name_of(id: int) -> String:
	if id == -1:
		return "o rio"
	var data: Dictionary = NetworkManager.players.get(id, {})
	return str(data.get("name", "Capivara"))


# â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•
# GOLEMS: INVOCACAO, ABATE E ESSENCIA
# â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•

## Cliente -> Servidor: pedido de invocacao. O SERVIDOR valida custo, cap e
## posicao, e so entao spawna (o cliente nao pode criar unidades sozinho).
@rpc("any_peer", "call_remote", "reliable")
func request_summon(owner_id: int, element: String, pos: Vector2) -> void:
	if not multiplayer.is_server():
		return
	var sid := multiplayer.get_remote_sender_id()
	if sid != 0 and owner_id != sid:
		return
	if not ELEMENTS.is_valid(element):
		return
	var p := get_player_node(owner_id)
	if p == null:
		return
	# Revalida o custo no servidor (o cliente pode ter mentido).
	var cost := GOLEMS.cost(element)
	if int(p.get("essence")) < cost:
		return
	if _count_team_golems(int(player_team.get(owner_id, -1))) >= TEAM_GOLEM_CAP:
		return
	p.set("essence", int(p.get("essence")) - cost)
	_spawn_golem(owner_id, element, pos)


func _count_team_golems(team_id: int) -> int:
	var n := 0
	for g: Node in get_tree().get_nodes_in_group("golem"):
		if int(g.get("team")) == team_id:
			n += 1
	return n


func _spawn_golem(owner_id: int, element: String, pos: Vector2) -> void:
	# Servidor decide; todos os peers criam a MESMA unidade pelos mesmos
	# parametros (deterministico), e posicao/HP passam a vir de `_sync_body`.
	var t := int(player_team.get(owner_id, 0))
	_create_golem.rpc(owner_id, element, t, pos, _wave_index)
	_wave_index += 1


@rpc("authority", "call_local", "reliable")
func _create_golem(owner_id: int, element: String, team_id: int, pos: Vector2, wave_index: int) -> void:
	var g := GOLEM_SCENE.instantiate()
	# Nome deterministico (igual em todos os peers) - evita colisao de nomes.
	g.name = "Golem_%d_%d" % [owner_id, wave_index]
	# Arte ANTES de entrar na arvore: `setup` roda antes do `_ready` do golem, e é
	# o `_ready` que aplica o sprite do Aseprite (se `art_mode`).
	g.set("art_mode", art_mode)
	g.set("art_scale", art_scale)
	g.setup(element, team_id, owner_id, wave_index)
	var container := get_node_or_null("../Golems")
	if container == null:
		container = get_tree().current_scene
	container.add_child(g)
	g.global_position = pos
	_summon_fx.rpc(pos, element)


@rpc("authority", "call_local", "reliable")
func _summon_fx(pos: Vector2, element: String) -> void:
	spawn_burst(pos, ELEMENTS.color(element), 20, 0.45, 120.0)
	SfxBus.play("seal")


## Chamado pelo golem quando morre (so o servidor chega aqui).
func on_golem_died(_golem: Node, killer_id: int) -> void:
	if not multiplayer.is_server():
		return
	if killer_id == -1 or not player_team.has(killer_id):
		return
	var p := get_player_node(killer_id)
	if p == null:
		return
	# Essencia por abate de golem (o motor economico do modo).
	p.set("essence", int(p.get("essence")) + 8)


# â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•
# MAGIAS: O SERVIDOR CONFERE O QUE O CLIENTE CONJURA
# â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•

## O cliente avisa que conjurou. O servidor NAO confia no efeito: revalida que a
## magia existe e que havia mana. O efeito e local (padrao do projeto), mas a
## CONTABILIDADE e do servidor.
@rpc("any_peer", "call_remote", "reliable")
func report_spell_cast(caster_id: int, spell_id: String, dir: Vector2, _origin: Vector2) -> void:
	if not multiplayer.is_server():
		return
	var sid := multiplayer.get_remote_sender_id()
	if sid != 0 and caster_id != sid:
		return
	if not SPELLS.has_spell(spell_id):
		return
	var p := get_player_node(caster_id)
	if p == null:
		return
	# Revalidacao: mana suficiente no servidor (o cliente previu o gasto).
	var cost := float(SPELLS.get_spell(spell_id).get("mana", 0.0))
	var server_mana := float(p.get("mana"))
	if server_mana + 1.0 < cost:
		# Cliente mentiu (ou houve race): corrige a mana para o valor real.
		_correct_mana.rpc_id(caster_id, server_mana)
		return
	p.set("mana", maxf(0.0, server_mana - cost))
	# Normaliza a direcao (anti-cheat: a direcao deve ser unitaria).
	if dir.normalized().length_squared() < 0.25:
		return
	TelemetryStats.begin("moba_server_cast")
	TelemetryStats.mark("moba_server_cast")


@rpc("authority", "call_remote", "reliable")
func _correct_mana(value: float) -> void:
	for p: Node2D in get_tree().get_nodes_in_group("player"):
		if p.is_multiplayer_authority():
			p.set("mana", value)
			return


# â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•
# INTRO / FIM
# â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•

@rpc("authority", "call_local", "reliable")
func _show_intro() -> void:
	var hud := get_tree().get_first_node_in_group("hud")
	if hud == null:
		return
	if hud.has_method("show_mode_hint"):
		hud.show_mode_hint(mode_hint)
	var mode_name := "1x1"
	match mode:
		Mode.TEAMS_2V2:
			mode_name = "2x2"
		Mode.FREE_FOR_ALL:
			mode_name = "Todos contra Todos"
	if hud.has_method("show_event_announcement"):
		# UMA unica chamada: duas chamadas seguidas se cancelariam (o painel de
		# anuncio e compartilhado e a segunda reinicia o tween da primeira).
		hud.show_event_announcement("%s  |  Modo %s: a lane e sua" % [intro_text, mode_name], 5.0)


@rpc("authority", "call_local", "reliable")
func _announce_winner(winner_id: int) -> void:
	var hud := get_tree().get_first_node_in_group("hud")
	if hud and hud.has_method("show_winner"):
		hud.show_winner(winner_id)
	await get_tree().create_timer(6.0).timeout
	if not is_inside_tree():
		return
	NetworkManager.disconnect_game()
	get_tree().change_scene_to_file("res://scenes/ui/main_menu.tscn")
