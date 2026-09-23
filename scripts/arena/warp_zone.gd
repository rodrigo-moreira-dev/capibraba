extends Area2D

## WarpZone - Túnel de warp estilo Pac-Man (bordas esquerda/direita da arena).
## Ao entrar, teleporta o jogador para `target_x` na MESMA altura (preserva Y).
## O mapa define DUAS zonas: uma à esquerda (target_x = logo dentro da borda
## direita) e outra à direita (target_x = logo dentro da borda esquerda).
## O cooldown de warp é do jogador (`warp_cd`), evitando loop instantâneo.

@export var side := "left"  # "left" | "right" (rótulo descritivo)
## Posição X para onde o jogador é teletransportado (dentro da borda oposta).
@export var target_x: float = 0.0


func _ready() -> void:
	add_to_group("warp_zone")
	body_entered.connect(_on_body_entered)


func _on_body_entered(body: Node2D) -> void:
	if not body.is_in_group("player"):
		return
	# Só o dono do nó teleporta a si mesmo (cada jogador move a si).
	if not body.is_multiplayer_authority():
		return
	if body.has_method("can_warp") and not body.can_warp():
		return
	body.global_position.x = target_x
	if body.has_method("on_warped"):
		body.on_warped()
