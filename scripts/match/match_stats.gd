class_name MatchStats
extends RefCounted
## What happened in a match, for the post-match summary. Recorded on the HOST (it
## decides every hit, kill and item use) and sent to both players with MATCH_END.
## Times are in seconds from any clock that only goes forward (the host's ticks).

var players: Dictionary = {}     # peer_id -> stats (see _blank)
var events: Array = []           # one per kill: round, killer, victim, weapon, headshot, distance, t
var rounds: Array = []           # rounds mode: round, winner, duration_s, how (the last kill)
var _start_s := 0.0
var _round_start_s := 0.0
var _fight_s := 0.0              # time actually spent fighting (not countdowns or pauses)
var _last_hit: Dictionary = {}   # victim -> {attacker, weapon, headshot, distance}


static func _blank(name: String, side: String) -> Dictionary:
	return {"name": name, "side": side, "kills": 0, "deaths": 0, "damage_dealt": 0, "damage_taken": 0,
		"shots": 0, "hits": 0, "headshots": 0, "longest_kill_m": 0.0, "heals_used": 0, "plates_used": 0,
		"grenades": 0, "rounds_won": 0}


## ids -> {name, side}
func begin(who: Dictionary, now_s: float) -> void:
	players.clear()
	events.clear()
	rounds.clear()
	_last_hit.clear()
	_fight_s = 0.0
	_start_s = now_s
	for id in who:
		players[id] = _blank(str(who[id].get("name", "?")), str(who[id].get("side", "")))


func round_started(now_s: float) -> void:
	_round_start_s = now_s
	_last_hit.clear()


## pellets: bullets in this shot (a shotgun shot is several).
func shot(id: int, pellets: int) -> void:
	if players.has(id):
		players[id].shots += pellets


func hit(id: int, headshot: bool) -> void:
	if players.has(id):
		players[id].hits += 1
		if headshot:
			players[id].headshots += 1


## amount: health + armour actually lost. weapon: display name ("" = not a gun).
func damage(attacker: int, victim: int, amount: int, weapon: String, headshot: bool, distance: float) -> void:
	if amount <= 0:
		return
	if players.has(victim):
		players[victim].damage_taken += amount
	if attacker != 0 and attacker != victim and players.has(attacker):
		players[attacker].damage_dealt += amount
		_last_hit[victim] = {"attacker": attacker, "weapon": weapon, "headshot": headshot, "distance": distance}


func kill(killer: int, victim: int, round_no: int, now_s: float) -> void:
	if players.has(victim):
		players[victim].deaths += 1
	var e := {"round": round_no, "killer": killer, "victim": victim, "weapon": "", "headshot": false,
		"distance": 0.0, "t": now_s - _round_start_s}
	var lh: Dictionary = _last_hit.get(victim, {})
	if killer != 0 and killer != victim and players.has(killer):
		players[killer].kills += 1
		if int(lh.get("attacker", 0)) == killer:
			e.weapon = str(lh.weapon)
			e.headshot = bool(lh.headshot)
			e.distance = float(lh.distance)
			if e.weapon != "" and e.distance > float(players[killer].longest_kill_m):
				players[killer].longest_kill_m = snappedf(e.distance, 0.1)
	if killer == 0 or killer == victim:
		e.weapon = "Self / world"
	events.append(e)
	_last_hit.erase(victim)


## kind: the consumables table's kind ("heal", "hot" or "plate").
func item_used(id: int, kind: String) -> void:
	if not players.has(id):
		return
	if kind == "plate":
		players[id].plates_used += 1
	else:
		players[id].heals_used += 1


func grenade(id: int) -> void:
	if players.has(id):
		players[id].grenades += 1


## The fight part of a round is over (someone won it, or time ran out).
func round_over(round_no: int, winner: int, now_s: float) -> void:
	var dur := maxf(0.0, now_s - _round_start_s)
	_fight_s += dur
	if players.has(winner):
		players[winner].rounds_won += 1
	var how: Dictionary = events.back() if not events.is_empty() and int(events.back().round) == round_no else {}
	rounds.append({"round": round_no, "winner": winner, "duration_s": snappedf(dur, 0.1), "how": how})


## Kills mode has no rounds: the time fought is added when the match ends.
func match_over(now_s: float, rounds_mode: bool) -> void:
	if not rounds_mode:
		_fight_s += maxf(0.0, now_s - _round_start_s)


func to_dict(now_s: float) -> Dictionary:
	return {"players": players.duplicate(true), "events": events.duplicate(true), "rounds": rounds.duplicate(true),
		"duration_s": snappedf(now_s - _start_s, 0.1), "fight_s": snappedf(_fight_s, 0.1)}
