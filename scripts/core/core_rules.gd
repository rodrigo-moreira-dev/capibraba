extends RefCounted
class_name CoreRules

## CoreRules - Números do Núcleo Universal (docs/nucleo_universal.md §2, §3).
## Fonte única dos valores de jogo do controlador comum. Quando um número mudar
## em teste, mude no documento e aqui.
##
## Escala: 1 unidade = 1 px; 1 tile = 8 px (a escala do Ninjas).

const TILE := 8.0

# ── Classes de efeito (§3) ────────────────────────────────────────────────────
## Um golpe ("hit") é um Dictionary com as chaves abaixo; `CoreManager.resolve_hit`
## é o ÚNICO caminho que aplica Dano, Empurrão e Controle.
##   dano: bool        quebra o escudo; sem escudo, mata
##   push: Vector2     empurrão (px/s aplicados à velocidade)
##   ctl: String       "" | "stun" | "freeze" | "root" | "slow"
##   ctl_t: float      duração do Controle (só 0,5 / 0,7 / 1,0)
##   origin: Vector2   de onde o golpe vem (frente/costas para o Guard)
##   attacker: int     pid de quem causou (-1 = ninguém)
##   source: String    "punch", "stomp", "hazard", id do item...
##   melee: bool       corpo a corpo (Couraça devolve stun, etc.)
##   projectile: bool  veio de projétil (Espelho reflete, Estase para)
const CTL_TIMES := [0.5, 0.7, 1.0]

# ── Movimento (herdado do Ninjas) ──────────────────────────────────────────
const RUN_SPEED   := 88.0
const ACCEL       := 1000.0
const AIR_ACCEL   := 650.0
const GRAVITY     := 640.0
const MAX_FALL    := 230.0
const JUMP_VEL    := -215.0
const JUMP_CUT    := 0.5
const COYOTE      := 0.08
const JUMP_BUFFER := 0.10
const WALL_JUMP   := Vector2(115.0, -205.0)

# ── Stamina (cargas inteiras) ───────────────────────────────────────────────
const STAMINA_CHARGES := 2
const STAMINA_REGEN   := 4.0   ## 1 carga a cada 4 s, inclusive no ar

# ── Dash e slide ──────────────────────────────────────────────────────────────
const DASH_SPEED := 250.0
const DASH_TIME  := 0.16
const DASH_GAP   := 0.12       ## intervalo mínimo entre dois dashes
const SLIDE_SPEED := 190.0
const SLIDE_TIME  := 0.35
const SLIDE_WINDOW := 0.12     ## baixo pressionado até 0,12 s depois do dash

# ── Escudo-bolha e meditação ──────────────────────────────────────────────────
const BREAK_INVULN   := 0.3
const MEDITATE_TIME  := 3.0
const MEDITATE_SPEED := 4.0    ## acima disso não está "parado"
const CONTROL_IMMUNITY := 1.0
const HAZARD_CREDIT  := 4.0    ## abate pelo perigo vai para o último atacante (s)

# ── Pisão ───────────────────────────────────────────────────────────────────
const STOMP_STUN   := 0.7
const STOMP_BOUNCE := -190.0

# ── Punch (carregável, nunca é Dano) ─────────────────────────────────────────
const PUNCH_CHARGE_FULL := 0.6
const PUNCH_CD     := 0.4
const PUNCH_REACH  := 7.0
const PUNCH_RADIUS := 8.0
const PUNCH_LIGHT  := 140.0
const PUNCH_STRONG := 300.0
const PUNCH_LIFT   := -70.0
const PUNCH_STUN   := 0.5

# ── Guard (banco de guard) ────────────────────────────────────────────────────
const GUARD_REDUCE_MAX := 0.8  ## redução de empurrão no começo do Guard
const GUARD_REDUCE_MIN := 0.4  ## depois de GUARD_DECAY_T segurando
const GUARD_DECAY_T    := 3.0
const GUARD_DRAIN      := 0.15 ## banco/s, multiplicado por (1 + tempo segurando)
const GUARD_BLOCK_COST := 0.3  ## banco gasto por Dano bloqueado
const GUARD_REGEN      := 0.5  ## banco/s depois de soltar
const GUARD_REGEN_DELAY := 0.4
const GUARD_BREAK      := 1.0  ## banco vazio = 1 s sem Guard
const GUARD_WARN       := 0.25 ## abaixo disso, aviso amarelo
const GUARD_MOVE_MULT  := 0.5

# ── Perigo do mapa (§4) ─────────────────────────────────────────────────────
const HAZARD_BAND    := 4.0    ## faixa de perigo na borda (px)
const HAZARD_REBOUND := 260.0
const HAZARD_CD      := 0.6
const HAZARD_GROW_EVERY := 2.5 ## morte súbita: a faixa cresce 1 tile a cada 2,5 s
const HAZARD_MAX_FRACTION := 0.35  ## por lado, fração do eixo de perigo

# ── Rodadas ──────────────────────────────────────────────────────────────────
const ROUND_LOCK      := 1.0
const ROUND_END_DELAY := 0.9
const ROUND_GAP       := 2.2

# ── Cores funcionais (AGENTS.md §9) ─────────────────────────────────────────
const C_DANGER  := Color("#E63A2E")
const C_INFO    := Color("#4DC9FF")
const C_POWER   := Color("#FF8C1A")
const C_DEFENSE := Color("#3FA9F5")
const C_SUCCESS := Color("#4CD964")
const C_WARN    := Color("#FFD23F")
const C_NEUTRAL := Color("#B8B8B8")
const C_SPARK   := Color(0.95, 0.95, 1.0)
const C_DUST    := Color(0.80, 0.76, 0.68, 0.9)


## Golpe vazio com os campos padrão.
static func hit(fields: Dictionary) -> Dictionary:
	var h := {
		"dano": false, "push": Vector2.ZERO, "ctl": "", "ctl_t": 0.0,
		"origin": Vector2.ZERO, "attacker": -1, "source": "",
		"melee": false, "projectile": false,
	}
	h.merge(fields, true)
	return h
