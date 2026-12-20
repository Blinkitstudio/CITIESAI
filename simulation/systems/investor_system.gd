extends RefCounted
## Inversores autónomos. Cada mes evalúan sitios candidatos (lotes vacíos,
## abandonados o subutilizados, solos o agrupados en lotes contiguos) y calculan
## la rentabilidad esperada de cada tipo de edificio según precio del suelo,
## demanda, accesibilidad, seguridad, impuestos, infraestructura, mano de obra,
## proveedores/consumidores (ocupación sectorial) y riesgo político. Construyen
## si el rendimiento supera su tasa mínima. Los especuladores compran tierra
## vacía para revenderla. También gestiona las obras públicas de vivienda.

const Catalog = preload("res://simulation/data/catalog.gd")
const M = preload("res://simulation/core/sim_math.gd")
const RE = preload("res://simulation/systems/real_estate_system.gd")

const NAMES := ["Grupo Austral", "Inversiones del Plata", "Fondo Meridiano", "Desarrollos Atlántico", "Capital Horizonte",
	"Inmobiliaria Cóndor", "Grupo Ceibo", "Fideicomiso Norte", "Hoteles del Río", "Logística Pampa", "Industrias Delta",
	"Constructora Andes", "Fondo Pacífico", "Grupo Tango", "Patrimonio Sur", "Inversora Litoral", "Grupo Mirador",
	"Fondo Aurora", "Capital Estuario", "Grupo Quebracho", "Desarrollos Cumbre", "Fondo Brisa", "Grupo Lapacho", "Inversiones Faro"]
const KINDS := {
	"desarrollador": {"prefs": {"apartments": 1.0, "mixed": 0.7, "house": 0.3}, "risk": 0.5},
	"corporativo": {"prefs": {"offices": 1.0, "mixed": 0.4}, "risk": 0.4},
	"comercial": {"prefs": {"retail": 1.0, "mixed": 0.6}, "risk": 0.5},
	"industrial": {"prefs": {"factory": 1.0, "warehouse": 0.8}, "risk": 0.5},
	"hotelero": {"prefs": {"hotel": 1.0, "mixed": 0.3}, "risk": 0.55},
	"especulador": {"prefs": {"vacant": 1.0, "apartments": 0.4}, "risk": 0.8},
	"fondo": {"prefs": {"apartments": 0.7, "offices": 0.7, "retail": 0.4, "hotel": 0.4, "warehouse": 0.4}, "risk": 0.35},
}
const KIND_CYCLE := ["desarrollador", "fondo", "corporativo", "comercial", "desarrollador", "industrial", "hotelero", "especulador", "desarrollador", "fondo", "industrial", "comercial"]

static func _new_investor(state: Dictionary, rng: RandomNumberGenerator, kind: String, capital: float, foreign: bool) -> Dictionary:
	var idx: int = state["investors"].size()
	var risk: float = KINDS[kind]["risk"]
	var name: String = NAMES[idx % NAMES.size()]
	if idx >= NAMES.size():
		name += " %d" % (idx / NAMES.size() + 1)
	if foreign:
		name += " (internacional)"
	return {"id": idx, "name": name, "kind": kind, "capital": capital, "risk": risk,
		"hurdle": 0.005 + 0.02 * (1.0 - risk) + rng.randf() * 0.015, "active": 0,
		"max_active": 2 + (1 if capital > state["city"]["investor_capital"] / maxf(state["city"]["investors"], 1) * 1.2 else 0),
		"foreign": foreign, "invested_total": 0.0, "income_total": 0.0, "status": "activo", "joined": state["month"]}

static func init(state: Dictionary, rng: RandomNumberGenerator) -> void:
	var n: int = state["city"]["investors"]
	var total: float = state["city"]["investor_capital"]
	for i in n:
		var kind: String = KIND_CYCLE[i % KIND_CYCLE.size()]
		state["investors"].append(_new_investor(state, rng, kind, total / n * rng.randf_range(0.6, 1.4), false))
	# Propiedad inicial: cada inversor posee algunos lotes de su rubro.
	for inv in state["investors"]:
		var prefs: Dictionary = KINDS[inv["kind"]]["prefs"]
		var want = rng.randi_range(2, 4)
		var tries = 0
		while want > 0 and tries < 40:
			tries += 1
			var d: Dictionary = state["districts"][rng.randi_range(0, state["districts"].size() - 1)]
			var lot: Dictionary = d["lots"][rng.randi_range(0, d["lots"].size() - 1)]
			if lot["owner"] == -1 and prefs.has(lot["type"]) and not lot["public"]:
				lot["owner"] = inv["id"]
				lot["bought_at"] = RE.lot_value(state, d, lot)
				want -= 1

static func _redevelopable(d: Dictionary, lot: Dictionary, inv_id: int) -> bool:
	if lot["project"] >= 0 or lot["public"] or lot["type"] == "informal":
		return false
	if lot["owner"] >= 0 and lot["owner"] != inv_id and lot["type"] != "vacant":
		return false
	if lot["type"] == "vacant" or lot["abandoned"] >= 0:
		return true
	var max_f: int = d["zoning"]["max_floors"]
	return lot["floors"] < maxi(2, int(max_f * 0.35)) and lot["cond"] < 55.0

static func _demand_for(d: Dictionary, type: String) -> float:
	match type:
		"house", "apartments":
			return d["housing_demand"]
		"mixed":
			return (d["housing_demand"] + d["retail_demand"]) * 0.5
		"offices":
			return d["office_demand"]
		"retail":
			return d["retail_demand"]
		"hotel":
			return d["hotel_demand"]
		"factory", "warehouse":
			return d["industrial_demand"]
		"vacant":
			return 0.3
	return 0.3

static func _expected_occ(state: Dictionary, d: Dictionary, type: String, lots: Array, floors: int) -> float:
	var b: Dictionary = Catalog.BUILDINGS[type]
	if b["sector"] == "" or type == "mixed":
		return clampf(1.0 - d["vacancy"] + 0.4 * (d["housing_demand"] - 0.5), 0.3, 0.98)
	var s: String = b["sector"]
	var occ: float = clampf(d["occ"][s] + 0.4 * (_demand_for(d, type) - 0.5), 0.2, 0.98)
	# Mirada de mercado: si el sector tiene oferta ociosa en toda la ciudad, o
	# si el proyecto es grande respecto del stock, se espera menos ocupación.
	var socc: Dictionary = state["derived"].get("sector_occ", {})
	var scap: Dictionary = state["derived"].get("sector_cap", {})
	occ *= minf(1.0, float(socc.get(s, 0.9)) / 0.88)
	var old_cap = 0.0
	for lot in lots:
		if lot["type"] != "vacant" and Catalog.BUILDINGS[lot["type"]]["sector"] == s:
			old_cap += float(Catalog.BUILDINGS[lot["type"]]["jobs"]) * lot["floors"]
	var added: float = maxf(0.0, float(b["jobs"]) * floors * lots.size() - old_cap) * d["job_scale"]
	occ /= 1.0 + 3.0 * added / maxf(float(scap.get(s, 1.0)), 1.0)
	return clampf(occ, 0.1, 0.98)

static func _hurdle(state: Dictionary, inv: Dictionary, d: Dictionary) -> float:
	var pol: Dictionary = state["politics"]
	# Tasa real: los alquileres se indexan con la inflación, así que el costo de
	# oportunidad relevante es la tasa de interés menos la inflación esperada.
	var econ: Dictionary = state["economy"]
	var real_rate: float = maxf(0.005, econ["national"]["interest"] - econ["inflation_annual"] * 0.9)
	var h: float = 0.5 * real_rate + inv["hurdle"]
	h += 0.025 * d["crime"] / 100.0 + 0.015 * (1.0 - d["infra"]) + 0.03 * (1.0 - econ["confidence"])
	h += 0.02 if pol["regime"] == "dictadura" else 0.0
	h += pol["institutional_crisis"] / 100.0 * 0.03
	return h

static func evaluate(state: Dictionary, inv: Dictionary, d: Dictionary, lots: Array, type: String, floors: int) -> Dictionary:
	var econ: Dictionary = state["economy"]
	var area: float = state["city"]["lot_area"]
	var pi: float = econ["price_index"]
	var n = lots.size()
	var gfa: float = n * area * RE.COVERAGE * floors
	var land = 0.0
	var demolition = 0.0
	for lot in lots:
		if lot["owner"] != inv["id"]:
			var prem: float = 1.15 if lot["type"] != "vacant" else 1.0
			if lot["owner"] >= 0:
				prem = 1.25
			land += RE.lot_value(state, d, lot) * prem
		if lot["type"] != "vacant":
			demolition += lot["floors"] * area * 60.0 * pi / 1e6
	var build: float = gfa * float(Catalog.BUILDINGS[type]["cost"]) * state["city"]["construction_cost"] * pi * (1.0 + 0.1 * (state["policy"]["business_regulation"] - 0.5)) / 1e6
	var total: float = land + build + demolition
	var revenue: float = gfa * RE.rent_for(d, type) * 12.0 * _expected_occ(state, d, type, lots, floors) / 1e6
	var noi: float = revenue * 0.7 - state["policy"]["taxes"]["property"] * (land + build)
	var yld: float = noi / maxf(total, 1e-6)
	var lv_old: float = float(M.hist_ago(d["lv_hist"], 12, d["lv"] / pi))
	var trend: float = (d["lv"] / pi) / maxf(lv_old, 1.0) - 1.0
	var appreciation: float = maxf(0.0, state["real_estate"]["bubble"] * 0.3 + trend * 0.5) * (1.0 if inv["kind"] == "especulador" else 0.35)
	var score: float = yld + appreciation - _hurdle(state, inv, d)
	return {"score": score, "land": land, "build": build + demolition, "yield": yld, "floors": floors, "type": type, "lots": lots, "district": d["id"]}

## Junta lotes contiguos para un proyecto grande. Además de terrenos vacíos o
## abandonados, el inversor puede comprar edificios bajos de particulares
## (paga prima y demolición, ver evaluate) si son mucho más bajos que lo que
## planea construir.
static func _gather(d: Dictionary, anchor: Dictionary, want: int, inv_id: int, buy_below: int = 0) -> Array:
	var chosen = [anchor]
	var frontier = [anchor]
	while chosen.size() < want and not frontier.is_empty():
		var cur: Dictionary = frontier.pop_front()
		for nb in RE.neighbors(d, cur):
			if chosen.size() >= want:
				break
			if nb in chosen:
				continue
			var ok: bool = _redevelopable(d, nb, inv_id)
			if not ok and buy_below > 0 and nb["project"] < 0 and not nb["public"] and nb["type"] != "informal":
				ok = (nb["owner"] == -1 or nb["owner"] == inv_id) and nb["floors"] * 3 <= buy_below
			if ok:
				chosen.append(nb)
				frontier.append(nb)
	return chosen

static func _floors_for(d: Dictionary, type: String, rng: RandomNumberGenerator, bonus: float = 1.0) -> int:
	var b: Dictionary = Catalog.BUILDINGS[type]
	var lo: int = b["floors"][0]
	var hi: int = mini(int(b["floors"][1]), int(d["zoning"]["max_floors"] * bonus))
	# Escala comprimida: cada lote representa varias manzanas, así que un
	# proyecto no puede multiplicar la densidad del barrio de golpe.
	var fsum = 0.0
	var n = 0
	for lot in d["lots"]:
		if lot["type"] != "vacant":
			fsum += lot["floors"]
			n += 1
	var avg: float = fsum / n if n > 0 else 2.0
	hi = mini(hi, maxi(lo, int(avg * 1.8) + 2))
	if hi < lo:
		return 0
	return clampi(roundi(hi * rng.randf_range(0.6, 1.0)), lo, hi)

## Pisos máximos para que un proyecto no sume más de ~1,2% del stock del
## sector en la ciudad (empleos) ni más de ~0,8% de la población (viviendas):
## en la escala comprimida un lote representa varias manzanas.
static func _fit_floors(state: Dictionary, d: Dictionary, lots: Array, type: String, floors: int) -> int:
	var b: Dictionary = Catalog.BUILDINGS[type]
	var n: int = lots.size()
	var f: int = floors
	if b["sector"] != "" and float(b["jobs"]) > 0.0:
		var scap: Dictionary = state["derived"].get("sector_cap", {})
		var city_cap: float = float(scap.get(b["sector"], 0.0))
		if city_cap > 0.0:
			var old = 0.0
			for lot in lots:
				if lot["type"] != "vacant" and Catalog.BUILDINGS[lot["type"]]["sector"] == b["sector"]:
					old += float(Catalog.BUILDINGS[lot["type"]]["jobs"]) * lot["floors"] * d["job_scale"]
			var all_jobs = 0.0
			for k in scap:
				all_jobs += float(scap[k])
			var limit: float = maxf(0.012 * city_cap, 0.005 * all_jobs)
			var per_floor: float = float(b["jobs"]) * n * d["job_scale"]
			f = mini(f, int((limit + old) / maxf(per_floor, 1.0)))
	if float(b["res"]) > 0.0:
		var pop: float = maxf(state["derived"].get("population", 1.0), 1.0)
		var old_r = 0.0
		for lot in lots:
			if lot["type"] != "vacant":
				old_r += float(Catalog.BUILDINGS[lot["type"]]["res"]) * lot["floors"] * d["res_scale"]
		var per_floor_r: float = float(b["res"]) * n * d["res_scale"]
		f = mini(f, int((0.008 * pop + old_r) / maxf(per_floor_r, 1.0)))
	return f

static func _best_candidate(state: Dictionary, inv: Dictionary, rng: RandomNumberGenerator) -> Dictionary:
	var prefs: Dictionary = KINDS[inv["kind"]]["prefs"]
	var districts: Array = state["districts"]
	var weights = []
	for d in districts:
		var w = 0.05
		for t in prefs:
			w += prefs[t] * _demand_for(d, t)
		weights.append(w)
	var best = {}
	for _k in 3:
		var d: Dictionary = districts[M.weighted_pick(rng, weights)]
		var cands = []
		for lot in d["lots"]:
			if _redevelopable(d, lot, inv["id"]):
				cands.append(lot)
		if cands.is_empty():
			continue
		for _a in mini(3, cands.size()):
			var anchor: Dictionary = cands[rng.randi_range(0, cands.size() - 1)]
			for t in prefs:
				if t == "vacant":
					continue
				if (t == "factory" or t == "warehouse") and not d["zoning"]["industry"]:
					continue
				var b: Dictionary = Catalog.BUILDINGS[t]
				var want = rng.randi_range(int(b["lots"][0]), int(b["lots"][1]))
				var floors = _floors_for(d, t, rng)
				if floors <= 0:
					continue
				var lots = _gather(d, anchor, want, inv["id"], floors)
				floors = _fit_floors(state, d, lots, t, floors)
				if floors < int(b["floors"][0]) or floors <= 0:
					continue
				var ev = evaluate(state, inv, d, lots, t, floors)
				ev["score"] += 0.01 * prefs[t]
				if ev["land"] + ev["build"] * 0.35 > inv["capital"]:
					continue
				if best.is_empty() or ev["score"] > best["score"]:
					best = ev
	return best

static func update(state: Dictionary, rng: RandomNumberGenerator) -> void:
	var econ: Dictionary = state["economy"]
	var allowed: bool = Catalog.ECONOMIC_MODELS[state["policy"]["economic_model"]]["investors"]
	var invest_month = []
	invest_month.resize(state["districts"].size())
	invest_month.fill(0.0)
	state["derived"]["invest_month"] = invest_month
	econ["construction_jobs"] = 0.0
	_progress(state, rng)
	# Rentas de los lotes propios.
	for d in state["districts"]:
		for lot in d["lots"]:
			if lot["owner"] >= 0 and lot["owner"] < state["investors"].size():
				var inv: Dictionary = state["investors"][lot["owner"]]
				inv["capital"] += lot["noi"]
				inv["income_total"] += lot["noi"]
	if allowed:
		# Fuga de capitales cuando la confianza es baja.
		var flight = 0.0
		if econ["confidence"] < 0.35:
			for inv in state["investors"]:
				var out: float = inv["capital"] * 0.015 * (0.35 - econ["confidence"]) / 0.35
				inv["capital"] -= out
				flight += out
		econ["capital_flight"] = flight
		# Capacidad de la industria de la construcción: la superficie en obra
		# no puede superar ~3% de la construida en la ciudad (y ~8% por distrito).
		var built = 0.0
		var built_d = []
		var pipe_d = []
		for d in state["districts"]:
			var bd = 0.0
			for lot in d["lots"]:
				if lot["type"] != "vacant" and lot["project"] < 0:
					bd += lot["floors"]
			built_d.append(bd)
			pipe_d.append(0.0)
			built += bd
		var pipeline = 0.0
		for p in state["projects"]:
			var fl: float = float(p["floors"]) * p["lots"].size()
			pipeline += fl
			pipe_d[p["district"]] += fl
		var order = range(state["investors"].size())
		M.shuffle(rng, order)
		var min_cap: float = 4.0 * state["city"]["cost_scale"]
		for idx in order:
			var inv: Dictionary = state["investors"][idx]
			if inv["status"] != "activo":
				continue
			if inv["kind"] == "especulador":
				_speculate(state, inv, rng)
			if inv["active"] >= inv["max_active"] or inv["capital"] < min_cap or pipeline >= 0.03 * built:
				continue
			if rng.randf() > 0.25 + 0.45 * econ["confidence"]:
				continue
			var best = _best_candidate(state, inv, rng)
			if best.is_empty() or best["score"] <= 0.0:
				continue
			var add: float = float(best["floors"]) * best["lots"].size()
			if pipe_d[best["district"]] + add > maxf(0.08 * built_d[best["district"]], 12.0):
				continue
			pipeline += add
			pipe_d[best["district"]] += add
			_maybe_bribe(state, inv, best, rng)
			start_project(state, inv["id"], best["district"], best["lots"], best["type"], best["floors"], best["build"], best["land"], false)
		# Llegada de nuevos inversores.
		if state["investors"].size() < 40 and rng.randf() < 0.025 * econ["confidence"]:
			var kind: String = KIND_CYCLE[rng.randi_range(0, KIND_CYCLE.size() - 1)]
			state["investors"].append(_new_investor(state, rng, kind, state["city"]["investor_capital"] / maxf(state["city"]["investors"], 1) * rng.randf_range(0.5, 1.3), false))
	_state_builder(state, rng)
	for i in state["districts"].size():
		M.push_hist(state["districts"][i]["invest_hist"], invest_month[i], 12)
	var tot = 0.0
	for v in invest_month:
		tot += v
	econ["private_investment"] = tot
	M.push_hist(econ["inv_hist"], tot, 24)

static func _speculate(state: Dictionary, inv: Dictionary, rng: RandomNumberGenerator) -> void:
	var pi: float = state["economy"]["price_index"]
	var bubble: float = state["real_estate"]["bubble"]
	var vlt: float = state["policy"]["vacant_land_tax"]
	for d in state["districts"]:
		for lot in d["lots"]:
			if lot["owner"] == inv["id"] and lot["type"] == "vacant" and lot["project"] < 0:
				var value = RE.lot_value(state, d, lot)
				var paid: float = lot.get("bought_at", value)
				if value > paid * 1.25 or bubble < -0.05 or vlt > 0.02 or rng.randf() < 0.01:
					lot["owner"] = -1
					inv["capital"] += value
	if bubble < 0.08 or inv["capital"] < 2.0:
		return
	var d: Dictionary = state["districts"][rng.randi_range(0, state["districts"].size() - 1)]
	var lv_old: float = float(M.hist_ago(d["lv_hist"], 12, d["lv"] / pi))
	if (d["lv"] / pi) / maxf(lv_old, 1.0) < 1.04:
		return
	for lot in d["lots"]:
		if lot["type"] == "vacant" and lot["owner"] == -1 and lot["project"] < 0 and not lot["public"]:
			var price = RE.lot_value(state, d, lot)
			if price < inv["capital"] * 0.5:
				lot["owner"] = inv["id"]
				lot["bought_at"] = price
				inv["capital"] -= price
			return

## Excepciones de zonificación ofrecidas al intendente (corrupción opcional).
static func _maybe_bribe(state: Dictionary, inv: Dictionary, best: Dictionary, rng: RandomNumberGenerator) -> void:
	if rng.randf() > 0.04 or best["type"] == "house":
		return
	for dec in state["decisions"]:
		if dec["kind"] == "soborno":
			return
	var d: Dictionary = state["districts"][best["district"]]
	var amount: float = best["build"] * 0.02
	var id: int = state["next_decision_id"]
	state["next_decision_id"] += 1
	state["decisions"].append({
		"id": id, "kind": "soborno", "title": "Excepción de zonificación en %s" % d["name"],
		"text": "%s ofrece %.1f M a cambio de autorizar %d pisos más de lo permitido." % [inv["name"], amount, int(best["floors"] * 0.5) + 1],
		"options": [{"id": "aceptar", "label": "Aceptar el pago"}, {"id": "rechazar", "label": "Rechazar"}, {"id": "denunciar", "label": "Denunciar a la justicia"}],
		"default": "rechazar", "expires": state["month"] + 2,
		"data": {"investor": inv["id"], "district": best["district"], "amount": amount},
	})

static func start_project(state: Dictionary, owner: int, district_id: int, lots: Array, type: String, floors: int, build_cost: float, land_cost: float, public: bool) -> Dictionary:
	var d: Dictionary = state["districts"][district_id]
	var id: int = state["next_project_id"]
	state["next_project_id"] += 1
	var months: int = int(Catalog.BUILDINGS[type]["months"]) + floors / 2
	if public:
		months = int(months * 1.3)
	var lot_idx = []
	for lot in lots:
		lot_idx.append(lot["i"])
		lot["project"] = id
		lot["owner"] = owner
		lot["prev_type"] = lot["type"]
	var p = {"id": id, "owner": owner, "district": district_id, "lots": lot_idx, "type": type, "floors": floors,
		"months_total": maxi(months, 2), "months_left": maxi(months, 2), "cost": build_cost, "paid": 0.0, "land": land_cost,
		"start": state["month"], "stalled": 0, "public": public}
	state["projects"].append(p)
	if owner >= 0 and owner < state["investors"].size():
		var inv: Dictionary = state["investors"][owner]
		inv["capital"] -= land_cost
		inv["active"] += 1
	state["stats"]["constructions_started"] += 1
	state["signals"].append({"type": "construction_started", "district_id": district_id, "project": p.duplicate(true)})
	return p

static func _progress(state: Dictionary, rng: RandomNumberGenerator) -> void:
	var econ: Dictionary = state["economy"]
	var cwage: float = float(state["city"]["wages"]["baja"]) * 1.2 * econ["wage_index"]
	var remaining = []
	var public_spend = 0.0
	for p in state["projects"]:
		var monthly: float = p["cost"] / p["months_total"]
		var d: Dictionary = state["districts"][p["district"]]
		var can_pay = true
		if p["public"]:
			can_pay = state["budget"]["arrears"] == 0
			if can_pay:
				public_spend += monthly
		else:
			var inv: Dictionary = state["investors"][p["owner"]]
			if inv["capital"] < monthly * 0.5:
				can_pay = false
			else:
				inv["capital"] -= monthly
		if not can_pay:
			p["stalled"] += 1
			if p["stalled"] > 18 and not p["public"]:
				_cancel(state, p)
				continue
			remaining.append(p)
			continue
		p["paid"] += monthly
		p["months_left"] -= 1
		state["derived"]["invest_month"][p["district"]] += monthly
		econ["construction_jobs"] += monthly * 1e6 * 0.4 / maxf(cwage, 1.0)
		if p["months_left"] <= 0:
			_complete(state, p, d)
		else:
			remaining.append(p)
	state["projects"] = remaining
	state["derived"]["public_construction"] = public_spend

static func _complete(state: Dictionary, p: Dictionary, d: Dictionary) -> void:
	for i in p["lots"]:
		var lot: Dictionary = d["lots"][i]
		lot["type"] = p["type"]
		lot["floors"] = p["floors"]
		lot["cond"] = 100.0
		lot["built"] = state["month"]
		lot["project"] = -1
		lot["abandoned"] = -1
		lot["public"] = p["public"]
	if not p["public"] and p["owner"] >= 0:
		var inv: Dictionary = state["investors"][p["owner"]]
		inv["active"] = maxi(0, inv["active"] - 1)
		inv["invested_total"] += p["cost"] + p["land"]
	state["stats"]["constructions_completed"] += 1
	if p["public"]:
		state["stats"]["public_housing_completed"] = int(state["stats"].get("public_housing_completed", 0)) + 1
	state["signals"].append({"type": "construction_finished", "district_id": d["id"], "project": p.duplicate(true)})

static func _cancel(state: Dictionary, p: Dictionary) -> void:
	var d: Dictionary = state["districts"][p["district"]]
	for i in p["lots"]:
		var lot: Dictionary = d["lots"][i]
		lot["type"] = "vacant"
		lot["floors"] = 0
		lot["project"] = -1
		lot["abandoned"] = -1
	var inv: Dictionary = state["investors"][p["owner"]]
	inv["active"] = maxi(0, inv["active"] - 1)
	state["news"].append({"month": state["month"], "text": "Obra paralizada y abandonada en %s (%s)." % [d["name"], inv["name"]]})
	state["signals"].append({"type": "construction_cancelled", "district_id": d["id"], "project": p.duplicate(true)})

## Constructor estatal: vivienda pública según demanda (modelos con state_builder).
static func _state_builder(state: Dictionary, rng: RandomNumberGenerator) -> void:
	var model: Dictionary = Catalog.ECONOMIC_MODELS[state["policy"]["economic_model"]]
	var housing: Dictionary = state["services"]["housing"]
	var share: float = 0.35 if model["state_builder"] else 0.0
	state["budget"]["housing_fund"] = float(state["budget"].get("housing_fund", 0.0)) + housing["budget"] * share * 0.5
	var fund: float = state["budget"]["housing_fund"]
	var active_public = 0
	for p in state["projects"]:
		if p["public"]:
			active_public += 1
	if share <= 0.0 or active_public >= 3:
		return
	var best_d = -1
	var best_hd = 0.55
	for d in state["districts"]:
		if d["housing_demand"] > best_hd:
			best_hd = d["housing_demand"]
			best_d = d["id"]
	if best_d < 0:
		return
	var d: Dictionary = state["districts"][best_d]
	for lot in d["lots"]:
		if (lot["type"] == "vacant" or lot["abandoned"] >= 0) and lot["project"] < 0 and lot["owner"] < 0:
			var lots = _gather(d, lot, 2, -2)
			var floors = _floors_for(d, "apartments", rng)
			if floors <= 0:
				return
			var gfa: float = lots.size() * state["city"]["lot_area"] * RE.COVERAGE * floors
			var cost: float = gfa * 1150.0 * 1.2 * state["city"]["construction_cost"] * state["economy"]["price_index"] / 1e6
			if fund < cost * 0.3:
				return
			state["budget"]["housing_fund"] = fund - cost * 0.3
			start_project(state, -2, best_d, lots, "apartments", floors, cost * 0.7, 0.0, true)
			state["news"].append({"month": state["month"], "text": "El Estado inicia viviendas públicas en %s." % d["name"]})
			return

## Expropiación: los lotes de inversores pasan a manos públicas.
static func expropriate_all(state: Dictionary) -> int:
	var n = 0
	for d in state["districts"]:
		for lot in d["lots"]:
			if lot["owner"] >= 0:
				lot["owner"] = -2
				lot["public"] = true
				n += 1
	for p in state["projects"]:
		if not p["public"]:
			p["public"] = true
			p["owner"] = -2
	for inv in state["investors"]:
		inv["status"] = "expropiado"
		inv["active"] = 0
		inv["capital"] *= 0.3
	return n
