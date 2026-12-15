class_name MatchRules
extends RefCounted
## Scoring rules only (no timers, no networking) so they can be unit-tested.
## Players are on sides (cop / robber); a side can hold several (you against up to 5
## AIs). With one player a side this is the plain 1v1 duel.
## Modes:
##   "rounds" - one life each; when everyone on a side is down the other side takes the
##              round (every member's "rounds" goes up); first side to rounds_to_win.
##   "kills"  - respawns; first side to kills_to_win (its members' kills added up), or
##              the side with most kills when time runs out.

var mode := "rounds"
var rounds_to_win := 3
var kills_to_win := 10
var suicide_point_to_opponent := true
var players: Array = []
var sides: Dictionary = {}    # peer_id -> side ("" = on its own)
var scores: Dictionary = {}   # peer_id -> {"rounds": int, "kills": int, "deaths": int}
var _down: Dictionary = {}    # rounds mode: who's out this round


## sides: peer_id -> "cop"/"robber". Left out (or "") = everyone for themselves,
## which with two players is the same as two sides.
func setup(settings: Dictionary, player_ids: Array, player_sides: Dictionary = {}) -> void:
	mode = str(settings.get("mode", "rounds"))
	rounds_to_win = int(settings.get("rounds_to_win", 3))
	kills_to_win = int(settings.get("kills_to_win", 10))
	suicide_point_to_opponent = bool(settings.get("suicide_point_to_opponent", true))
	players = player_ids.duplicate()
	sides.clear()
	for id in players:
		var s := str(player_sides.get(id, ""))
		sides[id] = s if s != "" else "p%d" % id
	scores.clear()
	for id in players:
		scores[id] = {"rounds": 0, "kills": 0, "deaths": 0}
	_down.clear()


## A new round: everyone is back up.
func new_round() -> void:
	_down.clear()


func side_of(id: int) -> String:
	return str(sides.get(id, ""))


func team_of(side: String) -> Array:
	return players.filter(func(p): return side_of(p) == side)


## Someone on the other side (the first one still up, else the first one).
func opponent_of(id: int) -> int:
	var first := 0
	for p in players:
		if p != id and side_of(p) != side_of(id):
			if not _down.has(p):
				return p
			if first == 0:
				first = p
	return first


## A side's score: rounds (shared by the side) or its kills added up.
func side_score(side: String) -> int:
	var n := 0
	for p in team_of(side):
		if mode == "rounds":
			n = maxi(n, int(scores[p]["rounds"]))
		else:
			n += int(scores[p]["kills"])
	return n


## killer == 0 or killer == victim means a self-kill (e.g. bailing out at speed).
func on_kill(killer: int, victim: int) -> Dictionary:
	var credited := killer
	if killer == victim or not scores.has(killer) or (scores.has(victim) and side_of(killer) == side_of(victim)):
		credited = opponent_of(victim) if suicide_point_to_opponent else 0
	if scores.has(victim):
		scores[victim]["deaths"] += 1
	if credited != 0:
		scores[credited]["kills"] += 1
	var out := {"type": "kill", "killer": killer, "victim": victim, "credited": credited,
		"round_over": false, "match_over": false, "winner": 0, "winner_side": ""}
	if mode == "rounds":
		_down[victim] = true
		var vside := side_of(victim)
		for p in team_of(vside):
			if not _down.has(p):
				return out                  # someone on their side is still up
		var win_side := side_of(credited) if credited != 0 else side_of(opponent_of(victim))
		out.round_over = true
		out.winner_side = win_side
		out.winner = credited if credited != 0 else opponent_of(victim)
		for p in team_of(win_side):
			scores[p]["rounds"] += 1
		if side_score(win_side) >= rounds_to_win:
			out.match_over = true
	elif credited != 0 and side_score(side_of(credited)) >= kills_to_win:
		out.match_over = true
		out.winner = credited
		out.winner_side = side_of(credited)
	return out


func on_time_up() -> Dictionary:
	if mode == "rounds":
		return {"type": "time_up", "round_over": true, "match_over": false, "winner": 0, "winner_side": ""}
	var best := ""
	var best_kills := -1
	var tie := false
	var seen := {}
	for id in players:
		var s := side_of(id)
		if seen.has(s):
			continue
		seen[s] = true
		var k := side_score(s)
		if k > best_kills:
			best = s
			best_kills = k
			tie = false
		elif k == best_kills:
			tie = true
	var winner := 0
	if not tie:
		var team := team_of(best)
		team.sort_custom(func(a, b): return int(scores[a]["kills"]) > int(scores[b]["kills"]))
		winner = team[0]
	return {"type": "time_up", "round_over": true, "match_over": true, "winner": winner, "winner_side": "" if tie else best}
