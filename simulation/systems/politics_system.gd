extends RefCounted
## Sistema político del intendente: ideología efectiva (derivada de sus
## políticas, no declarada), aprobación por grupo/barrio/clase, Concejo y
## votación de leyes con negociación, presupuesto anual, corrupción y
## escándalos, protestas y huelgas, relaciones con gobernación y presidencia,
## régimen (democracia, emergencia, dictadura), crisis institucional y
## pérdida del poder.

const Catalog = preload("res://simulation/data/catalog.gd")
const M = preload("res://simulation/core/sim_math.gd")
const Actions = preload("res://simulation/actions.gd")

static func dist(e1: float, s1: float, e2: float, s2: float) -> float:
	return sqrt((e1 - e2) * (e1 - e2) + (s1 - s2) * (s1 - s2))

static func party(state: Dictionary, id: String) -> Dictionary:
	for p in state["politics"]["parties"]:
		if p["id"] == id:
			return p
	return {}

static func voting_weight(g: Dictionary) -> float:
	return g["pop"] * Catalog.VOTING_SHARE[g["age"]]

static func init(state: Dictionary, rng: RandomNumberGenerator) -> void:
	var pol: Dictionary = state["politics"]
	var b: Dictionary = state["baseline"]
	var tot = 0.0
	var soc = 0.0
	for m in state["services"]:
		tot += state["services"][m]["budget"]
	soc = state["services"]["social"]["budget"] + state["services"]["housing"]["budget"]
	b["social_share0"] = soc / maxf(tot, 1.0)
	var ps = 0.0
	for m in state["services"]:
		ps += state["services"][m]["private_share"]
	b["ps_avg0"] = ps / state["services"].size()
	mayor_ideology(state, true)
	pol["approval_bias"] = 0.0
	_approval(state, true)
	pol["approval_bias"] = pol["approval0"] - pol["approval"]
	_approval(state, true)
	var Elections = load("res://simulation/systems/election_system.gd")
	var votes: Dictionary = Elections.vote_totals(state, rng, false)
	pol["council"]["seats"] = M.dhondt(votes, pol["council"]["total"])
	pol["council"]["halves"] = [M.dhondt(votes, pol["council"]["total"] / 2), M.dhondt(votes, pol["council"]["total"] - pol["council"]["total"] / 2)]

static func mayor_ideology(state: Dictionary, initializing: bool) -> void:
	var pol: Dictionary = state["policy"]
	var mayor: Dictionary = state["mayor"]
	var b: Dictionary = state["baseline"]
	var model: Dictionary = Catalog.ECONOMIC_MODELS[pol["economic_model"]]
	var t: Dictionary = pol["taxes"]
	var t0: Dictionary = pol["taxes0"]
	var tax_ratio: float = (t["property"] / t0["property"] + t["commercial"] / t0["commercial"] + t["industrial"] / t0["industrial"]) / 3.0
	var ps = 0.0
	var tot = 0.0
	for m in state["services"]:
		ps += state["services"][m]["private_share"]
		tot += state["services"][m]["budget"]
	ps /= state["services"].size()
	var soc: float = (state["services"]["social"]["budget"] + state["services"]["housing"]["budget"]) / maxf(tot, 1.0)
	var policy_e: float = -0.8 * (tax_ratio - 1.0) + 1.5 * (ps - b["ps_avg0"]) - 0.25 * pol["rent_control"]
	policy_e += -0.6 * (pol["business_regulation"] - 0.5) - 3.0 * (soc - b["social_share0"]) - 2.0 * pol["vacant_land_tax"]
	var econ = clampf(0.5 * float(model["econ"]) + 0.5 * clampf(policy_e, -1.0, 1.0), -1.0, 1.0)
	var regime: String = state["politics"]["regime"]
	var social: float = float(Catalog.POLICE_APPROACHES[pol["police_approach"]]["social"]) + {"democracia": 0.0, "emergencia": 0.4, "dictadura": 1.0}[regime]
	social += 0.5 * state["politics"]["repression"] - 0.3 * (pol["transparency"] - 0.5) + 0.02 * state["politics"]["decrees"]
	social = clampf(social, -1.0, 1.0)
	mayor["econ"] = econ
	mayor["social"] = social
	if initializing:
		mayor["econ_rep"] = econ
		mayor["social_rep"] = social
	else:
		mayor["econ_rep"] = M.approach(mayor["econ_rep"], econ, 0.08)
		mayor["social_rep"] = M.approach(mayor["social_rep"], social, 0.08)
	mayor["ideology"] = Catalog.ideology_label(mayor["econ_rep"], mayor["social_rep"])

static func _approval(state: Dictionary, initializing: bool) -> void:
	var pol: Dictionary = state["politics"]
	var mayor: Dictionary = state["mayor"]
	var camp: Dictionary = pol["campaign"]
	var total = 0.0
	var wsum = 0.0
	var by_cls = {"baja": [0.0, 0.0], "media": [0.0, 0.0], "alta": [0.0, 0.0]}
	for d in state["districts"]:
		var dt = 0.0
		var dw = 0.0
		for g in d["groups"]:
			var align: float = clampf(1.0 - dist(g["econ"], g["social"], mayor["econ_rep"], mayor["social_rep"]) / 2.0, 0.0, 1.0)
			var trend: float = g["happiness"] - float(M.hist_ago(g["h_hist"], 12, g["happiness"]))
			var target: float = pol["approval_bias"] + 0.6 * g["happiness"] + 30.0 * (align - 0.6) + 20.0 * (pol["trust"] - 0.5) + 0.4 * trend
			target += pol["approval_mods"][g["cls"]] - 12.0 * pol["repression"] * (1.0 - maxf(0.0, g["social"]))
			if camp["active"] and (camp["focus"] == g["cls"] or camp["focus"] == "d%d" % d["id"]):
				target += 4.0
			target += _promise_boost(state, g["cls"])
			target = clampf(target, 0.0, 100.0)
			g["approval"] = target if initializing else M.approach(g["approval"], target, 0.15)
			var w = voting_weight(g)
			dt += g["approval"] * w
			dw += w
			by_cls[g["cls"]][0] += g["approval"] * w
			by_cls[g["cls"]][1] += w
		d["approval"] = dt / maxf(dw, 1.0)
		total += dt
		wsum += dw
	pol["approval"] = total / maxf(wsum, 1.0)
	pol["approval_by_class"] = {}
	for c in by_cls:
		pol["approval_by_class"][c] = by_cls[c][0] / maxf(by_cls[c][1], 1.0)
	M.push_hist(pol["approval_hist"], pol["approval"], 25)

static func _promise_boost(state: Dictionary, cls: String) -> float:
	var b = 0.0
	for p in state["politics"]["promises"]:
		if p["status"] == "pendiente" and cls in Catalog.PROMISES[p["id"]]["classes"]:
			b += float(Catalog.PROMISES[p["id"]]["boost"]) * 0.5
	return minf(b, 8.0)

static func update(state: Dictionary, rng: RandomNumberGenerator) -> void:
	var pol: Dictionary = state["politics"]
	for c in pol["approval_mods"]:
		pol["approval_mods"][c] *= 0.97
	mayor_ideology(state, false)
	_approval(state, false)
	_council(state, rng)
	_budget_law(state, rng)
	_corruption(state, rng)
	_protests(state, rng)
	_strikes(state, rng)
	_relations(state, rng)
	_regime(state, rng)
	pol["political_capital"] = clampf(pol["political_capital"] + 0.05 * (pol["approval"] - 45.0), 0.0, 100.0)
	pol["institutional_crisis"] = clampf(pol["institutional_crisis"] - 1.5, 0.0, 100.0)
	pol["repression"] = maxf(0.0, pol["repression"] - 0.05)
	for p in pol["parties"]:
		p["concession"] *= 0.9
		if p["coalition"] and dist(p["econ"], p["social"], state["mayor"]["econ_rep"], state["mayor"]["social_rep"]) > 1.1:
			p["coalition"] = false
			state["news"].append({"month": state["month"], "text": "%s rompe la coalición de gobierno." % p["name"]})
	state["mayor"]["months_in_office"] += 1

static func opposition_share(state: Dictionary) -> float:
	var pol: Dictionary = state["politics"]
	var opp = 0
	for pid in pol["council"]["seats"]:
		var p = party(state, pid)
		if pid != pol["player_party"] and not p.get("coalition", false):
			opp += int(pol["council"]["seats"][pid])
	return float(opp) / maxf(pol["council"]["total"], 1)

## Votación de un proyecto de ley en el Concejo. Devuelve los votos a favor.
static func vote(state: Dictionary, bill: Dictionary, rng: RandomNumberGenerator) -> float:
	var pol: Dictionary = state["politics"]
	var de: float = bill["direction"][0]
	var ds: float = bill["direction"][1]
	var yes = 0.0
	var detail = {}
	for pid in pol["council"]["seats"]:
		var n: int = pol["council"]["seats"][pid]
		if n <= 0:
			continue
		var p = party(state, pid)
		var align: float = (de * p["econ"] + ds * p["social"]) / maxf(0.3, absf(de) + absf(ds))
		var support: float = 0.5 + 0.4 * align + float(bill["concessions"].get(pid, 0.0)) + p["concession"]
		if pid == pol["player_party"]:
			support += 0.45
		if p["coalition"]:
			support += 0.2
		support += 0.15 * (pol["approval"] - 50.0) / 50.0 - 0.1 * pol["institutional_crisis"] / 100.0
		support += rng.randfn(0.0, 0.04)
		var frac = clampf((support - 0.35) / 0.3, 0.0, 1.0)
		yes += n * frac
		detail[pid] = snappedf(n * frac, 0.1)
	bill["votes_detail"] = detail
	return yes

static func _council(state: Dictionary, rng: RandomNumberGenerator) -> void:
	var pol: Dictionary = state["politics"]
	for bill in pol["bills"]:
		if bill["status"] != "pendiente" or bill["proposed"] >= state["month"]:
			continue
		var decree: bool = pol["regime"] != "democracia" or state["options"]["institutions"] == "simplificado"
		var yes: float = pol["council"]["total"] if decree else vote(state, bill, rng)
		var needed: float = pol["council"]["total"] * (2.0 / 3.0 if bill["supermajority"] else 0.5)
		bill["votes_for"] = yes
		if yes > needed:
			bill["status"] = "aprobada"
			var res: Dictionary = Actions.execute(state, bill["action"], rng)
			bill["result"] = res.get("message", "")
			pol["rejected_streak"] = 0
			state["news"].append({"month": state["month"], "text": "Ley aprobada: %s." % bill["title"]})
		else:
			bill["status"] = "rechazada"
			pol["political_capital"] = maxf(0.0, pol["political_capital"] - 3.0)
			pol["rejected_streak"] += 1
			pol["institutional_crisis"] = minf(100.0, pol["institutional_crisis"] + 2.0 * pol["rejected_streak"])
			state["news"].append({"month": state["month"], "text": "El Concejo rechazó: %s." % bill["title"]})
		state["signals"].append({"type": "law_voted", "bill": bill.duplicate(true)})
	var keep = []
	for bill in pol["bills"]:
		if bill["status"] == "pendiente" or state["month"] - bill["proposed"] < 12:
			keep.append(bill)
	pol["bills"] = keep

## Presupuesto anual: se vota cada diciembre.
static func _budget_law(state: Dictionary, rng: RandomNumberGenerator) -> void:
	if state["month"] % 12 != 11 or state["politics"]["regime"] != "democracia" or state["options"]["institutions"] == "simplificado":
		for m in state["services"]:
			if state["month"] % 12 == 11:
				state["services"][m]["approved_budget"] = state["services"][m]["budget"]
		return
	var growth = 0.0
	var tot = 0.0
	for m in state["services"]:
		var s: Dictionary = state["services"][m]
		growth += s["budget"] - s["approved_budget"]
		tot += s["approved_budget"]
	var g: float = growth / maxf(tot, 1.0)
	var deficit: float = -state["budget"]["balance"] / maxf(state["budget"]["total_revenue"], 1.0)
	var bill = {"title": "Presupuesto anual", "direction": [clampf(-g * 4.0, -1.0, 1.0), 0.0], "concessions": {}, "supermajority": false}
	var yes = vote(state, bill, rng) + 0.0
	yes -= state["politics"]["council"]["total"] * clampf(deficit, 0.0, 0.3)
	var ok: bool = yes > state["politics"]["council"]["total"] * 0.5
	if ok:
		for m in state["services"]:
			state["services"][m]["approved_budget"] = state["services"][m]["budget"]
		state["news"].append({"month": state["month"], "text": "El Concejo aprobó el presupuesto anual."})
	else:
		for m in state["services"]:
			var s: Dictionary = state["services"][m]
			s["budget"] = minf(s["budget"], s["approved_budget"])
		state["budget"]["frozen_months"] = 6
		state["politics"]["institutional_crisis"] = minf(100.0, state["politics"]["institutional_crisis"] + 10.0)
		state["news"].append({"month": state["month"], "text": "Presupuesto rechazado: rige el anterior y se congelan aumentos por 6 meses."})
	state["signals"].append({"type": "budget_voted", "approved": ok})

static func _corruption(state: Dictionary, rng: RandomNumberGenerator) -> void:
	var pol: Dictionary = state["politics"]
	var qj: float = state["services"]["justice"]["quality"]
	var transp: float = state["policy"]["transparency"]
	var inflow: float = 0.08 * (1.0 - pol["judicial_independence"]) + (0.15 if pol["regime"] == "dictadura" else 0.0)
	pol["corruption"] = clampf(pol["corruption"] + inflow - 0.12 * qj * (0.5 + transp), 0.0, 100.0)
	var press: float = state["city"]["press_freedom"] * (0.3 if pol["regime"] == "dictadura" else 1.0)
	var p: float = pow(pol["corruption"] / 100.0, 1.5) * 0.10 * press * (1.0 + opposition_share(state))
	if rng.randf() < p:
		var sev: float = pol["corruption"] / 100.0
		for c in pol["approval_mods"]:
			pol["approval_mods"][c] -= 5.0 + 12.0 * sev
		pol["institutional_crisis"] = minf(100.0, pol["institutional_crisis"] + 8.0 + 15.0 * sev)
		pol["trust"] = maxf(0.0, pol["trust"] - 0.08)
		pol["corruption"] = maxf(0.0, pol["corruption"] - 15.0)
		pol["scandals"] += 1
		state["mayor"]["honesty"] = maxf(0.0, state["mayor"]["honesty"] - 10.0)
		var ev = {"id": "escandalo", "title": "Escándalo político", "text": "La prensa revela una trama de corrupción en el gobierno municipal.", "severity": sev, "districts": []}
		state["signals"].append({"type": "event", "event": ev})
		state["events"]["log"].append({"month": state["month"], "id": "escandalo", "title": ev["title"]})
		state["news"].append({"month": state["month"], "text": ev["text"]})
		if pol["regime"] == "democracia" and opposition_share(state) >= 2.0 / 3.0 and rng.randf() < 0.3 + sev * 0.4:
			state["game_over"] = "Destituido por juicio político tras un escándalo de corrupción"
	if pol["regime"] == "democracia" and pol["institutional_crisis"] >= 85.0 and opposition_share(state) >= 2.0 / 3.0 and rng.randf() < 0.12:
		state["game_over"] = "Destituido por el Concejo en medio de una crisis institucional"

static func _protests(state: Dictionary, rng: RandomNumberGenerator) -> void:
	var pol: Dictionary = state["politics"]
	var unions: float = state["city"]["unions"]
	for d in state["districts"]:
		d["protest"] = 0.0
	var active = []
	for pr in pol["protests"]:
		var d: Dictionary = state["districts"][pr["district"]]
		var c: int = Catalog.CLASSES.find(pr["cls"])
		var h = _class_happiness(d, c)
		var disc = maxf(0.0, (42.0 - h) / 42.0)
		pr["months"] += 1
		pr["escalation"] = maxf(0.0, pr["escalation"] + 0.08 * disc - 0.03)
		if (disc < 0.05 and pr["months"] > 2) or pr["months"] > 18:
			state["news"].append({"month": state["month"], "text": "Se disuelve la protesta en %s." % d["name"]})
			continue
		if pr["escalation"] > 1.0 and not pr.get("general_strike", false):
			pr["general_strike"] = true
			state["events"]["active"].append({"id": "huelga_general", "months_left": 2, "mods": {"margin_all": -0.03, "transit_penalty": 15.0}, "districts": []})
			state["signals"].append({"type": "event", "event": {"id": "huelga_general", "title": "Huelga general", "text": "La protesta escaló a una huelga general.", "severity": 0.8, "districts": [d["id"]]}})
			state["news"].append({"month": state["month"], "text": "Huelga general convocada desde %s." % d["name"]})
		d["protest"] += 1.0 + pr["escalation"]
		pol["approval_mods"][pr["cls"]] -= 0.3
		active.append(pr)
	pol["protests"] = active
	for d in state["districts"]:
		for c in 3:
			var h = _class_happiness(d, c)
			if h >= 42.0:
				continue
			var exists = false
			for pr in active:
				if pr["district"] == d["id"] and pr["cls"] == Catalog.CLASSES[c]:
					exists = true
			if exists:
				continue
			var org: float = unions if c < 2 else 0.35
			var pressure: float = (42.0 - h) / 42.0 * org
			if rng.randf() < pressure * 0.35:
				_start_protest(state, d, c, pressure)

static func _class_happiness(d: Dictionary, c: int) -> float:
	var s = 0.0
	var p = 0.0
	for a in 3:
		var g: Dictionary = d["groups"][c * 3 + a]
		s += g["happiness"] * g["pop"]
		p += g["pop"]
	return s / maxf(p, 1.0)

static func _start_protest(state: Dictionary, d: Dictionary, c: int, pressure: float) -> void:
	var pol: Dictionary = state["politics"]
	var g: Dictionary = d["groups"][c * 3 + 1]
	var needs: Dictionary = g.get("needs", {})
	var cause = "econ"
	var worst = 2.0
	for k in needs:
		if needs[k] < worst:
			worst = needs[k]
			cause = k
	var id: int = pol["next_protest_id"]
	pol["next_protest_id"] += 1
	var size: float = d["class_pop"][c] * pressure * 0.03
	var pr = {"id": id, "district": d["id"], "cls": Catalog.CLASSES[c], "cause": cause, "size": size, "months": 0, "escalation": 0.0}
	pol["protests"].append(pr)
	var labels = {"econ": "el costo de vida", "job": "el desempleo", "housing": "la vivienda", "safety": "la inseguridad", "health": "la salud", "edu": "la educación", "transport": "el transporte", "env": "la contaminación", "culture": "la cultura", "freedom": "las libertades", "services": "los servicios públicos"}
	var text = "Protesta en %s por %s (%d personas)." % [d["name"], labels.get(cause, cause), int(size)]
	state["news"].append({"month": state["month"], "text": text})
	state["signals"].append({"type": "event", "event": {"id": "protesta", "title": "Protesta", "text": text, "severity": pressure, "districts": [d["id"]], "protest_id": id}})
	var did: int = state["next_decision_id"]
	state["next_decision_id"] += 1
	state["decisions"].append({"id": did, "kind": "protesta", "title": "Protesta en %s" % d["name"], "text": text,
		"options": [{"id": "negociar", "label": "Negociar"}, {"id": "conceder", "label": "Conceder el reclamo"}, {"id": "reprimir", "label": "Reprimir"}, {"id": "ignorar", "label": "Ignorar"}],
		"default": "ignorar", "expires": state["month"] + 3, "data": {"protest": id}})

static func _strikes(state: Dictionary, rng: RandomNumberGenerator) -> void:
	var unions: float = state["city"]["unions"]
	var econ: Dictionary = state["economy"]
	for m in state["services"]:
		var s: Dictionary = state["services"][m]
		if s["strike"] > 0:
			s["strike"] -= 1
			if s["strike"] == 0:
				state["news"].append({"month": state["month"], "text": "Termina la huelga en %s." % s["label"]})
			continue
		var hist: Array = s["real_hist"]
		if hist.size() < 13:
			continue
		var cut: float = 1.0 - hist[hist.size() - 1] / maxf(hist[0], 1e-6)
		if cut > 0.12 and rng.randf() < 0.25 * unions:
			s["strike"] = rng.randi_range(2, 5)
			var text = "Huelga de trabajadores de %s por recortes salariales." % s["label"]
			state["news"].append({"month": state["month"], "text": text})
			state["signals"].append({"type": "event", "event": {"id": "huelga", "title": "Huelga", "text": text, "severity": cut, "districts": [], "ministry": m}})
			var did: int = state["next_decision_id"]
			state["next_decision_id"] += 1
			state["decisions"].append({"id": did, "kind": "huelga", "title": "Huelga en %s" % s["label"], "text": text,
				"options": [{"id": "negociar", "label": "Aumentar 8% el presupuesto"}, {"id": "esperar", "label": "Esperar"}, {"id": "descontar", "label": "Descontar los días"}],
				"default": "esperar", "expires": state["month"] + 2, "data": {"ministry": m}})

static func _relations(state: Dictionary, rng: RandomNumberGenerator) -> void:
	var pol: Dictionary = state["politics"]
	var mayor: Dictionary = state["mayor"]
	var national_cycle: bool = state["month"] > 0 and (state["month"] - pol["national_election_offset"]) % 48 == 0
	for key in pol["leaders"]:
		var l: Dictionary = pol["leaders"][key]
		if national_cycle:
			l["econ"] = clampf(l["econ"] * 0.3 + rng.randfn(0.0, 0.45), -1.0, 1.0)
			l["social"] = clampf(rng.randfn(0.1, 0.3), -1.0, 1.0)
			var al = 1.0 - dist(l["econ"], l["social"], mayor["econ_rep"], mayor["social_rep"]) / 2.0
			l["relation"] = clampf(35.0 + 30.0 * al, 0.0, 100.0)
			state["news"].append({"month": state["month"], "text": "Cambio de gobierno en %s." % l["title"]})
			state["signals"].append({"type": "leader_changed", "leader": key, "econ": l["econ"], "social": l["social"]})
		var align: float = 1.0 - dist(l["econ"], l["social"], mayor["econ_rep"], mayor["social_rep"]) / 2.0
		l["coop"] = float(l.get("coop", 0.0)) * 0.97
		var target: float = l["relation0"] + 40.0 * (align - 0.6) + l["coop"]
		target -= 25.0 if pol["regime"] == "dictadura" else 0.0
		target -= 10.0 if state["budget"]["arrears"] > 0 else 0.0
		l["relation"] = clampf(M.approach(l["relation"], clampf(target, 0.0, 100.0), 0.04), 0.0, 100.0)

static func _regime(state: Dictionary, rng: RandomNumberGenerator) -> void:
	var pol: Dictionary = state["politics"]
	match pol["regime"]:
		"emergencia":
			pol["emergency_months"] -= 1
			pol["institutional_crisis"] = minf(100.0, pol["institutional_crisis"] + 2.3)
			if pol["emergency_months"] <= 0:
				pol["regime"] = "democracia"
				state["news"].append({"month": state["month"], "text": "Termina la emergencia: el Concejo recupera sus facultades."})
		"dictadura":
			var sec: float = state["services"]["security"]["quality"]
			var grow: float = 2.4 * maxf(0.0, 50.0 - pol["approval"]) / 50.0 + 0.6 * pol["protests"].size() - 0.8 * sec * (1.0 + pol["repression"]) + 0.3
			pol["resistance"] = clampf(pol["resistance"] + grow, 0.0, 100.0)
			pol["legitimacy"] = clampf(M.approach(pol["legitimacy"], pol["approval"], 0.1), 0.0, 100.0)
			var federal: bool = bool(state["city"]["institutions"].get("federal", true))
			var pres: Dictionary = pol["leaders"].get("president", {})
			if federal and not pres.is_empty():
				var tolerant: bool = pres["social"] > 0.3 and pres["relation"] > 60.0
				pol["intervention_risk"] = clampf(pol["intervention_risk"] + (0.3 if tolerant else 1.5), 0.0, 100.0)
				if rng.randf() < pol["intervention_risk"] / 400.0:
					state["game_over"] = "Intervención federal: el gobierno nacional te desplazó del poder"
			if pol["resistance"] >= 100.0:
				state["game_over"] = "Cayó el régimen: una rebelión popular terminó con la dictadura"

## Expira decisiones vencidas aplicando la opción por defecto.
static func expire_decisions(state: Dictionary, rng: RandomNumberGenerator) -> void:
	var keep = []
	var expired = []
	for dec in state["decisions"]:
		if state["month"] >= dec["expires"]:
			expired.append(dec)
		else:
			keep.append(dec)
	state["decisions"] = keep
	for dec in expired:
		Actions.resolve_decision(state, dec, dec["default"], rng)
