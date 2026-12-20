extends RefCounted
## Elecciones: campaña (6 meses antes), encuestas mensuales, voto por grupo
## según distancia ideológica a cada partido y aprobación del intendente,
## balotaje opcional, límite de mandatos, renovación (total o parcial) del
## Concejo con D'Hondt y evaluación de promesas de campaña.

const Catalog = preload("res://simulation/data/catalog.gd")
const M = preload("res://simulation/core/sim_math.gd")

static func _dist(e1: float, s1: float, e2: float, s2: float) -> float:
	return sqrt((e1 - e2) * (e1 - e2) + (s1 - s2) * (s1 - s2))

static func _utilities(state: Dictionary, g: Dictionary, d: Dictionary, parties: Array) -> Array:
	var pol: Dictionary = state["politics"]
	var camp: Dictionary = pol["campaign"]
	var u = []
	for p in parties:
		var v: float = -2.2 * _dist(g["econ"], g["social"], p["econ"], p["social"]) + 3.0 * p["strength"]
		if p["id"] == pol["player_party"]:
			v += 3.0 * (g["approval"] - 50.0) / 50.0 + 1.2 * (pol["trust"] - 0.5)
			if camp["active"]:
				v += minf(camp["spent"] / maxf(state["budget"]["revenue0"], 1.0), 0.6)
				if camp["focus"] == g["cls"] or camp["focus"] == "d%d" % d["id"]:
					v += 0.25
		u.append(v)
	return u

## Votos totales por partido (mayoritaria). noise=true agrega error de encuesta.
static func vote_totals(state: Dictionary, rng: RandomNumberGenerator, noise: bool, only: Array = []) -> Dictionary:
	var pol: Dictionary = state["politics"]
	var parties = []
	for p in pol["parties"]:
		if only.is_empty() or p["id"] in only:
			parties.append(p)
	var totals = {}
	for p in parties:
		totals[p["id"]] = 0.0
	for d in state["districts"]:
		for g in d["groups"]:
			var u = _utilities(state, g, d, parties)
			var mx = -1e9
			for v in u:
				mx = maxf(mx, v)
			var s = 0.0
			var ex = []
			for v in u:
				var e = exp(v - mx)
				ex.append(e)
				s += e
			var turnout: float = 0.65 + 0.1 * (1.0 - g["happiness"] / 100.0)
			var voters: float = g["pop"] * Catalog.VOTING_SHARE[g["age"]] * turnout
			for i in parties.size():
				totals[parties[i]["id"]] += voters * ex[i] / s
	if noise:
		for k in totals:
			totals[k] *= maxf(0.1, 1.0 + rng.randfn(0.0, 0.03))
	return totals

static func shares(totals: Dictionary) -> Dictionary:
	var s = 0.0
	for k in totals:
		s += totals[k]
	var out = {}
	for k in totals:
		out[k] = totals[k] / maxf(s, 1.0)
	return out

static func _ranked(sh: Dictionary) -> Array:
	var keys = sh.keys()
	keys.sort_custom(func(a, b): return sh[a] > sh[b] if sh[a] != sh[b] else str(a) < str(b))
	return keys

static func update(state: Dictionary, rng: RandomNumberGenerator) -> void:
	var pol: Dictionary = state["politics"]
	var month: int = state["month"]
	if pol["regime"] == "dictadura":
		pol["campaign"]["active"] = false
		return
	if month == pol["next_election"] - 6 and not pol["campaign"]["active"]:
		pol["campaign"]["active"] = true
		pol["campaign"]["spent"] = 0.0
		pol["campaign"]["funds"] += pol["political_capital"] * 0.05 * state["city"]["cost_scale"]
		state["news"].append({"month": month, "text": "Comienza la campaña electoral. Elecciones en 6 meses."})
		state["signals"].append({"type": "campaign_started", "election_month": pol["next_election"]})
	pol["polls"] = shares(vote_totals(state, rng, true))
	if month >= pol["next_council_election"] and month < pol["next_election"]:
		_council_election(state, rng, vote_totals(state, rng, false))
	if month >= pol["next_election"]:
		_mayoral_election(state, rng)

static func _council_election(state: Dictionary, rng: RandomNumberGenerator, votes: Dictionary) -> void:
	var pol: Dictionary = state["politics"]
	var council: Dictionary = pol["council"]
	var total: int = council["total"]
	if pol["partial_renewal"]:
		var idx: int = int(council.get("next_half", 0))
		var size: int = total / 2 if idx == 0 else total - total / 2
		council["halves"][idx] = M.dhondt(votes, size)
		council["next_half"] = 1 - idx
		var seats = {}
		for h in council["halves"]:
			for k in h:
				seats[k] = int(seats.get(k, 0)) + int(h[k])
		council["seats"] = seats
	else:
		council["seats"] = M.dhondt(votes, total)
	pol["next_council_election"] = state["month"] + pol["council_renewal"]
	var mine: int = int(council["seats"].get(pol["player_party"], 0))
	state["news"].append({"month": state["month"], "text": "Elecciones legislativas: tu partido obtiene %d de %d bancas." % [mine, total]})
	state["signals"].append({"type": "council_election", "seats": council["seats"].duplicate(), "shares": shares(votes)})

static func _mayoral_election(state: Dictionary, rng: RandomNumberGenerator) -> void:
	var pol: Dictionary = state["politics"]
	_evaluate_promises(state)
	var votes = vote_totals(state, rng, false)
	var sh = shares(votes)
	var ranked = _ranked(sh)
	var winner: String = ranked[0]
	var runoff = false
	var second_round = {}
	if pol["runoff"] > 0.0 and sh[winner] < pol["runoff"] and ranked.size() > 1:
		runoff = true
		second_round = shares(vote_totals(state, rng, false, [ranked[0], ranked[1]]))
		winner = _ranked(second_round)[0]
	var term_limited: bool = state["options"]["term_limits"] and pol["terms_won"] >= pol["max_terms"]
	var result = {"month": state["month"], "shares": sh, "winner": winner, "runoff": runoff, "second_round": second_round,
		"player_party": pol["player_party"], "player_ran": not term_limited}
	pol["elections"].append(result)
	_council_election(state, rng, votes)
	pol["campaign"]["active"] = false
	pol["campaign"]["focus"] = ""
	pol["next_election"] = state["month"] + pol["term_months"]
	var won: bool = winner == pol["player_party"]
	if term_limited:
		var party_name: String = winner
		for p in pol["parties"]:
			if p["id"] == winner:
				party_name = p["name"]
		if won:
			state["game_over"] = "Mandato cumplido: tu partido retuvo la ciudad con un sucesor"
		else:
			state["game_over"] = "Mandato cumplido: ganó %s" % party_name
		result["outcome"] = "fin_de_mandato"
	elif won:
		pol["terms_won"] += 1
		pol["political_capital"] = minf(100.0, pol["political_capital"] + 15.0)
		result["outcome"] = "reelecto"
		state["news"].append({"month": state["month"], "text": "¡Reelección! %.0f%% de los votos%s." % [(second_round.get(winner, sh[winner])) * 100.0, " en el balotaje" if runoff else ""]})
	else:
		result["outcome"] = "derrota"
		state["game_over"] = "Perdiste las elecciones"
	state["signals"].append({"type": "election_held", "result": result.duplicate(true)})

## Registra una promesa con el valor de referencia actual.
static func make_promise(state: Dictionary, id: String) -> Dictionary:
	if not Catalog.PROMISES.has(id):
		return {"ok": false, "message": "Promesa desconocida"}
	for p in state["politics"]["promises"]:
		if p["id"] == id and p["status"] == "pendiente":
			return {"ok": false, "message": "Ya prometiste eso"}
	var p = {"id": id, "month": state["month"], "status": "pendiente", "ref": _metric(state, id)}
	state["politics"]["promises"].append(p)
	return {"ok": true, "message": "Promesa: %s" % Catalog.PROMISES[id]["label"]}

static func _metric(state: Dictionary, id: String) -> float:
	var econ: Dictionary = state["economy"]
	match id:
		"reducir_delito":
			var s = 0.0
			var p = 0.0
			for d in state["districts"]:
				s += d["crime"] * d["population"]
				p += d["population"]
			return s / maxf(p, 1.0)
		"bajar_desempleo":
			return econ["unemployment"]
		"no_subir_impuestos":
			var t: Dictionary = state["policy"]["taxes"]
			return t["property"] + t["commercial"] + t["industrial"]
		"mejorar_educacion":
			var s = 0.0
			var p = 0.0
			for d in state["districts"]:
				s += d["education"] * d["population"]
				p += d["population"]
			return s / maxf(p, 1.0)
		"construir_viviendas":
			return float(state["stats"].get("public_housing_completed", 0))
		"nueva_linea":
			var n = 0
			for line in state["transport"]["lines"]:
				if line["status"] == "activa" and (line["mode"] == "subway" or line["mode"] == "train"):
					n += 1
			return float(n)
		"bajar_tarifas":
			return state["policy"]["fare"]
		"presupuesto_equilibrado":
			var s = 0.0
			for v in state["budget"]["balance_hist"]:
				s += v
			return s
		"ciudad_verde":
			var s = 0.0
			for d in state["districts"]:
				s += d["pollution"]
			return s
		"atraer_inversion":
			var s = 0.0
			for v in econ["inv_hist"]:
				s += v
			return s / maxf(econ["price_index"], 0.01)
	return 0.0

static func _kept(state: Dictionary, p: Dictionary) -> bool:
	var now = _metric(state, p["id"])
	var ref: float = p["ref"]
	match p["id"]:
		"reducir_delito":
			return now <= ref - 10.0
		"bajar_desempleo":
			return now <= ref - 0.02
		"no_subir_impuestos":
			return now <= ref + 1e-6
		"mejorar_educacion":
			return now >= ref + 4.0
		"construir_viviendas":
			return now >= ref + 3.0
		"nueva_linea":
			return now >= ref + 1.0
		"bajar_tarifas":
			return now <= ref + 1e-6
		"presupuesto_equilibrado":
			return now >= 0.0
		"ciudad_verde":
			return now <= ref * 0.9
		"atraer_inversion":
			return now >= ref * 1.3
	return false

static func _evaluate_promises(state: Dictionary) -> void:
	var pol: Dictionary = state["politics"]
	for p in pol["promises"]:
		if p["status"] != "pendiente":
			continue
		if _kept(state, p):
			p["status"] = "cumplida"
			pol["trust"] = minf(1.0, pol["trust"] + 0.06)
		else:
			p["status"] = "incumplida"
			pol["trust"] = maxf(0.0, pol["trust"] - 0.1)
			for c in Catalog.PROMISES[p["id"]]["classes"]:
				pol["approval_mods"][c] -= 4.0
		state["signals"].append({"type": "promise_evaluated", "promise": p.duplicate()})
