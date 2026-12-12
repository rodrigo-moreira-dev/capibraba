extends RefCounted
class_name CharacterCatalog

## CharacterCatalog - personagens e itens do modo composto (docs/composicao.md).
##
## Personagem = visual + loadout padrão do seu minijogo (C-03, C-10). Cada
## minijogo se decompõe em exatamente 3 itens (C-04). O loadout livre aceita até
## 3 itens de qualquer minijogo, com repetição de personagem entre jogadores (C-11).
##
## Fase C0: é só DADO — carregado no lobby e validado no host. Os itens ganham
## comportamento no personagem unificado (fase C1). O `ItemCatalog` antigo
## (Charge Gun / Teleport Gun) continua servindo aos modos legados.

const MAX_ITEMS := 3

const CHARACTERS := {
	"ninja": {
		"name": "Ninja",
		"minigame": "ninjas",
		"items": ["botas_ninja", "armas_ninja", "jutsus_ninja"],
	},
	"demonio": {
		"name": "Demônio",
		"minigame": "hellball",
		"items": ["bola_de_fogo", "selo", "escudo_refletor"],
	},
}

const ITEMS := {
	"botas_ninja": {
		"name": "Botas do ninja", "minigame": "ninjas",
		"desc": "Parede e teto (stamina) · dash intangível",
		"replaces": "dash",
	},
	"armas_ninja": {
		"name": "Armas do ninja", "minigame": "ninjas",
		"desc": "Kunai · shuriken recolhível",
		"replaces": "",
	},
	"jutsus_ninja": {
		"name": "Jutsus ninja", "minigame": "ninjas",
		"desc": "Kawarimi · invisibilidade",
		"replaces": "",
	},
	"bola_de_fogo": {
		"name": "Bola de fogo", "minigame": "hellball",
		"desc": "Projétil carregável",
		"replaces": "",
	},
	"selo": {
		"name": "Selo", "minigame": "hellball",
		"desc": "Lança · teleporta · troca de lugar",
		"replaces": "",
	},
	"escudo_refletor": {
		"name": "Escudo refletor", "minigame": "hellball",
		"desc": "Reflete projéteis; exige ficar parado",
		"replaces": "",
	},
}

## Ordem de exibição: a tela de loadout usa 2 colunas (Ninjas | Hellball).
const ITEM_ORDER := ["botas_ninja", "bola_de_fogo", "armas_ninja", "selo",
	"jutsus_ninja", "escudo_refletor"]


static func has_character(id: String) -> bool:
	return CHARACTERS.has(id)


static func character_name(id: String) -> String:
	return CHARACTERS.get(id, {}).get("name", "?")


static func item_name(id: String) -> String:
	return ITEMS.get(id, {}).get("name", id)


## Itens padrão de um arquétipo (vazio se o arquétipo não estiver no catálogo).
static func default_items_for(character: String) -> Array:
	return CHARACTERS.get(character, {}).get("items", []).duplicate()


static func default_items(character: String) -> Array:
	return CHARACTERS.get(character, CHARACTERS["ninja"]).items.duplicate()


## Normaliza um perfil vindo da rede (o host SEMPRE passa por aqui):
##   - personagem desconhecido → ninja;
##   - modo "character" → os 3 itens do personagem, fixos (C-10);
##   - modo "loadout" → só ids conhecidos, sem repetir, no máximo 3 (C-11).
##     Loadout vazio é válido (cada slot vazio vira bônus passivo — C-09).
static func sanitize(character: String, loadout: Variant, mode: String) -> Dictionary:
	if not CHARACTERS.has(character):
		character = "ninja"
	if mode != "loadout":
		return {"character": character, "loadout": default_items(character)}
	var clean: Array = []
	if loadout is Array or loadout is PackedStringArray:
		for it in loadout:
			var id := str(it)
			if ITEMS.has(id) and not clean.has(id) and clean.size() < MAX_ITEMS:
				clean.append(id)
	return {"character": character, "loadout": clean}
