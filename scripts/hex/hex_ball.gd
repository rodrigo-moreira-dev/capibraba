extends RefCounted
class_name HexBall

## HexBall - a hellball do 「六 · Hexpunch」: dados + regras locais da bola.
##
## Simulada SÓ no host (dentro do HexSim); os clientes recebem o estado pelo
## snapshot. Ciclo:
##   CHARGING  — o dono segura o botão: a bola fica ANCORADA (não segue o dono),
##               SÓLIDA, e sobe de tier com o tempo (T1 0 s · T2 0,45 · T3 1,00 ·
##               supercarga 1,60; 2,40 s = explode na mão).
##   ANCHORED  — soltou longe dela (chute falho): perde 1 tier a cada 1,5 s e
##               explode ao chegar a 0.
##   TRAVEL    — chutada (ou rebatida): anda em linha reta, hex a hex, e explode
##               no primeiro peão, contra outra bola ou no fim do pavio (2,5 s).
##   DEAD      — explodiu / caiu no abismo.

enum State { CHARGING, ANCHORED, TRAVEL, DEAD }

## Limiares de tier (segundos segurando): T1, T2, T3, supercarga (tier 4).
const TIER_TIMES: Array[float] = [0.0, 0.45, 1.00, 1.60]
const OVERCHARGE := 2.40          ## segurar até aqui = explode na mão
const WARN_BEFORE := 0.5          ## pisca amarelo nos últimos 0,5 s
const PERFECT_TOL := 0.06         ## chute perfeito: ±0,06 s de um limiar
const DECAY_EVERY := 1.5          ## chute falho: perde 1 tier a cada 1,5 s
const FUSE := 2.5                 ## pavio depois do chute
const REFLECT_FUSE := 1.2         ## pavio reinicia em 1,2 s no parry

## Raio da explosão por tier (1 / 7 / 19 hexágonos). Supercarga = raio 2.
const RADIUS := {1: 0, 2: 1, 3: 2, 4: 2}
## Velocidade de viagem (hexágonos por segundo). Bola maior é mais lenta.
const SPEED := {1: 4.5, 2: 3.5, 3: 2.5, 4: 2.5}

var id := 0
var owner := 0
var hex := Vector2i.ZERO
var tier := 1
var state: int = State.CHARGING
var hold_start := 0.0
var decay_next := 0.0
var dir := 0
var speed := 4.5
var progress := 0.0
var fuse_end := 0.0
var reflected := false
var grace_pid := 0               ## não fere este peão até grace_until
var grace_until := 0.0
var touched_by := {}             ## pid -> true: punhos que já agiram nesta bola
var element := -1                ## wǔxíng: elemento do conjurador / da onda
var wave := false                ## wǔxíng: bola invocada pela ilha (não chutável)
var dominated := false           ## wǔxíng: rebatida por 克 (rastro vermelho-escuro)


static func tier_for_hold(hold: float) -> int:
	var t := 1
	for i in TIER_TIMES.size():
		if hold >= TIER_TIMES[i]:
			t = i + 1
	return t


## Soltou a ±0,06 s de um limiar de tier (o fim de uma janela)?
static func is_perfect(hold: float) -> bool:
	for i in range(1, TIER_TIMES.size()):
		if absf(hold - TIER_TIMES[i]) <= PERFECT_TOL + 0.0001:
			return true
	return false


static func radius_of(t: int) -> int:
	return RADIUS.get(clampi(t, 1, 4), 0)


## Empurrão da explosão: tier + 1 hexágonos.
static func explosion_push(t: int) -> int:
	return clampi(t, 1, 4) + 1


func is_solid() -> bool:
	return state == State.CHARGING or state == State.ANCHORED


func is_alive() -> bool:
	return state != State.DEAD


## Tempo restante até explodir sozinha (para o aviso amarelo da área). INF = não.
func time_to_explode(now: float) -> float:
	match state:
		State.CHARGING:
			return hold_start + OVERCHARGE - now
		State.ANCHORED:
			return decay_next - now if tier <= 1 else INF
		State.TRAVEL:
			return fuse_end - now
	return INF


func to_array() -> Array:
	return [id, owner, hex.x, hex.y, tier, state, dir, snappedf(progress, 0.01),
		1 if reflected else 0, snappedf(hold_start, 0.001), element, 1 if wave else 0,
		1 if dominated else 0]


## (Carrega o próprio script pelo caminho: `class_name` não resolve em headless
## sem o cache global — ver HexSim.)
static func from_array(a: Array) -> RefCounted:
	var b = load("res://scripts/hex/hex_ball.gd").new()
	b.id = a[0]
	b.owner = a[1]
	b.hex = Vector2i(a[2], a[3])
	b.tier = a[4]
	b.state = a[5]
	b.dir = a[6]
	b.progress = a[7]
	b.reflected = a[8] == 1
	b.hold_start = a[9]
	if a.size() > 12:
		b.element = a[10]
		b.wave = a[11] == 1
		b.dominated = a[12] == 1
	return b
