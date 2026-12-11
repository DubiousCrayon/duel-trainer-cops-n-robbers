class_name MatchRules
extends RefCounted
## Scoring rules only (no timers, no networking) so they can be unit-tested.
## Modes:
##   "rounds" - one life each; a kill ends the round; first to rounds_to_win.
##   "kills"  - respawns; first to kills_to_win (or most kills when time runs out).

var mode := "rounds"
var rounds_to_win := 3
var kills_to_win := 10
var suicide_point_to_opponent := true
var players: Array = []
var scores: Dictionary = {}   # peer_id -> {"rounds": int, "kills": int, "deaths": int}


func setup(settings: Dictionary, player_ids: Array) -> void:
	mode = str(settings.get("mode", "rounds"))
	rounds_to_win = int(settings.get("rounds_to_win", 3))
	kills_to_win = int(settings.get("kills_to_win", 10))
	suicide_point_to_opponent = bool(settings.get("suicide_point_to_opponent", true))
	players = player_ids.duplicate()
	scores.clear()
	for id in players:
		scores[id] = {"rounds": 0, "kills": 0, "deaths": 0}


func opponent_of(id: int) -> int:
	for p in players:
		if p != id:
			return p
	return 0


## killer == 0 or killer == victim means a self-kill (e.g. bailing out at speed).
func on_kill(killer: int, victim: int) -> Dictionary:
	var credited := killer
	if killer == victim or not scores.has(killer):
		credited = opponent_of(victim) if suicide_point_to_opponent else 0
	if scores.has(victim):
		scores[victim]["deaths"] += 1
	if credited != 0:
		scores[credited]["kills"] += 1
	var out := {"type": "kill", "killer": killer, "victim": victim, "credited": credited,
		"round_over": false, "match_over": false, "winner": 0}
	if mode == "rounds":
		out.round_over = true
		out.winner = credited
		if credited != 0:
			scores[credited]["rounds"] += 1
			if scores[credited]["rounds"] >= rounds_to_win:
				out.match_over = true
	elif credited != 0 and scores[credited]["kills"] >= kills_to_win:
		out.match_over = true
		out.winner = credited
	return out


func on_time_up() -> Dictionary:
	if mode == "rounds":
		return {"type": "time_up", "round_over": true, "match_over": false, "winner": 0}
	var best := 0
	var best_kills := -1
	var tie := false
	for id in scores:
		var k: int = scores[id]["kills"]
		if k > best_kills:
			best = id
			best_kills = k
			tie = false
		elif k == best_kills:
			tie = true
	return {"type": "time_up", "round_over": true, "match_over": true, "winner": 0 if tie else best}
