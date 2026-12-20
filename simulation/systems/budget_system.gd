extends RefCounted
## Presupuesto municipal: recaudación (inmobiliario, comercial, industrial,
## transferencias, tasas/tarifas/peajes, resultado de empresas públicas),
## gastos (ministerios, obras, mantenimiento, empleo garantizado, intereses),
## déficit/superávit, deuda, calificación crediticia y cesación de pagos.

const Catalog = preload("res://simulation/data/catalog.gd")
const M = preload("res://simulation/core/sim_math.gd")
const RE = preload("res://simulation/systems/real_estate_system.gd")

const RATINGS := [[0.3, "AAA", 0.0], [0.6, "AA", 0.005], [0.9, "A", 0.01], [1.2, "BBB", 0.02], [1.6, "BB", 0.035], [2.2, "B", 0.06], [3.0, "CCC", 0.1], [1e9, "D", 0.15]]

static func assessed_value(state: Dictionary) -> float:
	var v = 0.0
	for d in state["districts"]:
		for lot in d["lots"]:
			if not lot["public"]:
				v += RE.lot_value(state, d, lot)
	return v

static func turnover(state: Dictionary, sectors: Array) -> float:
	var econ: Dictionary = state["economy"]
	var t = 0.0
	for d in state["districts"]:
		for s in sectors:
			t += d["cap"].get(s, 0.0) * d["occ"][s] * Catalog.OUTPUT_PER_WORKER[s]
	return t * econ["productivity"] * econ["wage_index"] / 1e6

static func compliance(rate: float, rate0: float) -> float:
	return clampf(1.0 - 0.25 * (rate / maxf(rate0, 1e-6) - 1.0), 0.5, 1.1)

static func init(state: Dictionary) -> void:
	var b: Dictionary = state["budget"]
	var sh: Dictionary = b["shares"]
	var rev0: float = b["revenue0"]
	var taxes: Dictionary = state["policy"]["taxes"]
	var tr: Dictionary = state["transport"]
	var ps_tr: float = state["services"]["transport"]["private_share"]
	b["base"] = {
		"property": rev0 * float(sh.get("property", 0.2)) / (taxes["property"] / 12.0) / maxf(assessed_value(state), 1.0),
		"commercial": rev0 * float(sh.get("commercial", 0.4)) / taxes["commercial"] / maxf(turnover(state, ["commerce", "services", "tourism"]), 1.0),
		"industrial": rev0 * float(sh.get("industrial", 0.1)) / taxes["industrial"] / maxf(turnover(state, ["industry", "logistics"]), 1.0),
		"transfers": rev0 * float(sh.get("transfers", 0.15)),
		"fees": maxf(rev0 * float(sh.get("fees", 0.08)) - tr["fare_revenue"] * (1.0 - ps_tr) - tr["toll_revenue"], rev0 * 0.01),
		"business_tax0": rev0 * (float(sh.get("commercial", 0.4)) + float(sh.get("industrial", 0.1))),
	}
	b["rate"] = state["economy"]["national"]["interest"] + _rating(b["debt"] / (rev0 * 12.0))[2]
	b["rating"] = _rating(b["debt"] / (rev0 * 12.0))[1]

static func _rating(ratio: float) -> Array:
	for r in RATINGS:
		if ratio < r[0]:
			return r
	return RATINGS[RATINGS.size() - 1]

static func leader_relation(state: Dictionary) -> float:
	var leaders: Dictionary = state["politics"]["leaders"]
	if leaders.is_empty():
		return 1.0
	var s = 0.0
	for k in leaders:
		s += leaders[k]["relation"] / maxf(leaders[k]["relation0"], 1.0)
	return s / leaders.size()

static func annual_revenue(state: Dictionary) -> float:
	var b: Dictionary = state["budget"]
	var hist: Array = b["revenue_hist"]
	if hist.is_empty():
		return b["revenue0"] * 12.0 * state["economy"]["price_index"]
	var s = 0.0
	for v in hist:
		s += v
	return s / hist.size() * 12.0

static func debt_room(state: Dictionary) -> float:
	var b: Dictionary = state["budget"]
	return b["debt_limit"] * annual_revenue(state) - b["debt"]

static func update(state: Dictionary) -> void:
	var b: Dictionary = state["budget"]
	var econ: Dictionary = state["economy"]
	var pol: Dictionary = state["policy"]
	var pi: float = econ["price_index"]
	var pim: float = econ["inflation_month"]
	var base: Dictionary = b["base"]
	var taxes: Dictionary = pol["taxes"]
	var taxes0: Dictionary = pol["taxes0"]
	var planned = float(Catalog.ECONOMIC_MODELS[pol["economic_model"]]["planned"])
	if pol["budget_indexation"]:
		for m in state["services"]:
			state["services"][m]["budget"] *= 1.0 + pim
			state["services"][m]["approved_budget"] *= 1.0 + pim
	var rev = {}
	rev["property"] = taxes["property"] / 12.0 * base["property"] * assessed_value(state) * compliance(taxes["property"], taxes0["property"])
	rev["commercial"] = taxes["commercial"] * base["commercial"] * turnover(state, ["commerce", "services", "tourism"]) * compliance(taxes["commercial"], taxes0["commercial"]) * (1.0 - planned)
	rev["industrial"] = taxes["industrial"] * base["industrial"] * turnover(state, ["industry", "logistics"]) * compliance(taxes["industrial"], taxes0["industrial"]) * (1.0 - planned)
	# Empresas estatales: el Estado se queda con el excedente de las firmas
	# (más que los impuestos que pagaban), pero depende mucho de la
	# productividad y del nivel de actividad.
	var activity: float = econ["gdp"] / maxf(econ["gdp0"] * pi, 1e-6)
	rev["state_enterprises"] = planned * base["business_tax0"] * pi * 1.6 * pow(maxf(econ["productivity"], 0.1), 3.0) * activity
	var regime_f: float = 0.5 if state["politics"]["regime"] == "dictadura" else 1.0
	rev["transfers"] = base["transfers"] * pi * (0.7 + 0.3 * leader_relation(state)) * (1.0 + (econ["national"]["growth"] - econ["national"]["growth_base"])) * regime_f
	var tr: Dictionary = state["transport"]
	var ps_tr: float = state["services"]["transport"]["private_share"]
	var concessions = 0.0
	for m in state["services"]:
		var s: Dictionary = state["services"][m]
		concessions += maxf(0.0, s["private_share"] - s["private0"]) * s["budget0"] * 0.03 * pi
	rev["fees"] = base["fees"] * pi * sqrt(maxf(econ["gdp"] / maxf(econ["gdp0"] * pi, 1e-6), 0.1)) + tr["fare_revenue"] * (1.0 - ps_tr) + tr["toll_revenue"] + concessions
	rev["extra"] = float(b["extra"].get("pending", 0.0))
	b["extra"]["pending"] = 0.0
	var exp = {}
	var services = 0.0
	for m in state["services"]:
		services += state["services"][m]["budget"]
	exp["services"] = services
	var works = float(state["derived"].get("public_construction", 0.0))
	var maint = 0.0
	var remaining = []
	for w in state["public_projects"]:
		if w["months_left"] > 0:
			works += w["cost"] / w["months_total"]
			remaining.append(w)
		maint += float(w.get("maintenance", 0.0)) * pi
	exp["works"] = works
	for line in tr["lines"]:
		if line["status"] == "en_obra":
			works += float(line.get("cost", 0.0)) / maxf(float(line.get("months_total", line["months_left"])), 1.0)
	exp["works"] = works
	exp["maintenance"] = maint + _transport_ops(state)
	exp["guaranteed_jobs"] = econ["guaranteed_jobs_cost"]
	exp["security_extra"] = 0.03 * b["revenue0"] * pi if state["politics"]["regime"] == "dictadura" else 0.0
	exp["interest"] = b["debt"] * b["rate"] / 12.0
	var total_rev = 0.0
	for k in rev:
		total_rev += rev[k]
	var total_exp = 0.0
	for k in exp:
		total_exp += exp[k]
	b["revenue"] = rev
	b["expenses"] = exp
	b["total_revenue"] = total_rev
	b["total_expenses"] = total_exp
	b["balance"] = total_rev - total_exp
	b["cash"] += b["balance"]
	if b["cash"] < 0.0:
		var shortfall: float = -b["cash"]
		b["cash"] = 0.0
		var ratio_now: float = b["debt"] / maxf(annual_revenue(state), 1.0)
		if ratio_now < b["debt_limit"] * 1.6:
			b["debt"] += shortfall
			b["floating_debt"] += shortfall
		else:
			# Sin crédito: ajuste forzado. Se pagan sueldos y proveedores con
			# atraso y se recortan las partidas (lo que dispara huelgas).
			var serv_total: float = maxf(exp["services"], 1.0)
			var cut: float = clampf(shortfall / serv_total, 0.0, 0.15)
			for m in state["services"]:
				var sv: Dictionary = state["services"][m]
				sv["budget"] = maxf(sv["budget"] * (1.0 - cut), minf(sv["budget"], 0.35 * sv["budget0"] * pi))
				sv["approved_budget"] = sv["budget"]
			b["arrears_amount"] = float(b.get("arrears_amount", 0.0)) + shortfall
			b["forced_cuts"] = int(b.get("forced_cuts", 0)) + 1
			if int(b["forced_cuts"]) == 1 or int(b["forced_cuts"]) % 12 == 0:
				state["news"].append({"month": state["month"], "text": "Sin acceso al crédito: ajuste forzado del %.0f%% en todos los ministerios." % (cut * 100.0)})
	M.push_hist(b["balance_hist"], b["balance"], 24)
	M.push_hist(b["revenue_hist"], total_rev, 12)
	var ratio: float = b["debt"] / maxf(annual_revenue(state), 1.0)
	var r = _rating(ratio)
	b["rating"] = r[1] if b["arrears"] == 0 else "D"
	var spread: float = r[2] + (0.01 if leader_relation(state) < 0.6 else 0.0)
	b["rate"] = M.approach(b["rate"], econ["national"]["interest"] + spread, 0.05)
	b["debt_ratio"] = ratio
	if ratio > b["debt_limit"] * 1.6:
		b["arrears"] += 1
	elif ratio < b["debt_limit"] * 1.4:
		b["arrears"] = 0
	if b["frozen_months"] > 0:
		b["frozen_months"] -= 1

static func _transport_ops(state: Dictionary) -> float:
	var c = 0.0
	var pi: float = state["economy"]["price_index"]
	for line in state["transport"]["lines"]:
		if line["status"] == "activa" and str(line["id"]).begins_with("N"):
			var km: float = line.get("km", 3.0)
			c += km * float({"bus": 0.03, "brt": 0.05, "subway": 0.25, "train": 0.15}.get(line["mode"], 0.03)) * state["city"]["cost_scale"]
	return c * pi
