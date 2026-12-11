class_name HealthState
extends RefCounted
## Health + armor for one player.
## Armor is a second bar: damage goes to armor first, overflow goes to health.
## Gas (ignores_armor) goes straight to health.

signal changed
signal died

var max_hp := 100
var hp := 100
var vest_id := "none"
var armor := 0
var armor_max := 0
var segment_size := 25
var armor_damage_mult := 1.0
var plates_require_unbroken_vest := true
var _heal_carry := 0.0


func setup(armor_table: Dictionary, vest: String, full_armor := true) -> void:
	max_hp = int(armor_table.get("max_health", 100))
	segment_size = int(armor_table.get("segment_size", 25))
	plates_require_unbroken_vest = bool(armor_table.get("plates_require_unbroken_vest", true))
	var vests: Dictionary = armor_table.get("vests", {})
	vest_id = vest if vests.has(vest) else "none"
	var v: Dictionary = vests.get(vest_id, {"protection": 0, "damage_taken_mult": 1.0})
	armor_max = int(v.get("protection", 0))
	armor_damage_mult = float(v.get("damage_taken_mult", 1.0))
	hp = max_hp
	armor = armor_max if full_armor else 0
	_heal_carry = 0.0
	changed.emit()


func is_dead() -> bool:
	return hp <= 0


## Returns {"armor_lost", "hp_lost", "killed"}.
func apply_damage(amount: int, ignores_armor := false) -> Dictionary:
	var result := {"armor_lost": 0, "hp_lost": 0, "killed": false}
	if is_dead() or amount <= 0:
		return result
	var to_hp := amount
	if not ignores_armor and armor > 0:
		var reduced := int(floor(amount * armor_damage_mult))
		var absorbed := mini(reduced, armor)
		armor -= absorbed
		result.armor_lost = absorbed
		to_hp = reduced - absorbed
	to_hp = mini(to_hp, hp)
	hp -= to_hp
	result.hp_lost = to_hp
	changed.emit()
	if hp <= 0:
		result.killed = true
		died.emit()
	return result


## Instant heal. Returns how much was actually healed.
func heal(amount: float) -> int:
	if is_dead():
		return 0
	_heal_carry += amount
	var whole := int(floor(_heal_carry))
	_heal_carry -= whole
	var before := hp
	hp = mini(max_hp, hp + whole)
	if hp == max_hp:
		_heal_carry = 0.0
	if hp != before:
		changed.emit()
	return hp - before


## Why a plate can't be used right now, or "" if it can.
func plate_block_reason() -> String:
	if armor_max <= 0:
		return "No vest"
	if armor >= armor_max:
		return "Armor is full"
	if plates_require_unbroken_vest and armor <= 0:
		return "Vest is broken"
	return ""


func restore_plate(segments: int) -> bool:
	if plate_block_reason() != "":
		return false
	armor = mini(armor_max, armor + segments * segment_size)
	changed.emit()
	return true
