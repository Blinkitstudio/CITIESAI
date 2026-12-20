extends RefCounted
## Construye el estado inicial de una partida a partir de un archivo de ciudad
## (simulation/data/cities/<id>.json). El estado es un Dictionary de datos
## planos: se guarda tal cual y no depende de nodos ni recursos gráficos.

const Catalog = preload("res://simulation/data/catalog.gd")
const M = preload("res://simulation/core/sim_math.gd")

const CITY_DIR := "res://simulation/data/cities/"

static func available_cities() -> Array:
	var out = []
	var dir = DirAccess.open(CITY_DIR)
	if dir == null:
		return out
	for f in dir.get_files():
		if f.ends_with(".json"):
			out.append(f.get_basename())
	out.sort()
	return out

static func load_config(city_id: String) -> Dictionary:
	var path = CITY_DIR + city_id + ".json"
	if not FileAccess.file_exists(path):
		push_error("Ciudad desconocida: " + city_id)
		return {}
	var data = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not (data is Dictionary):
		push_error("JSON inválido: " + path)
		return {}
	return data

static func _f(d: Dictionary, key: String, fallback: float) -> float:
	return float(d[key]) if d.has(key) else fallback

static func build_state(config: Dictionary, seed_value: int, options: Dictionary) -> Dictionary:
	var rng = RandomNumberGenerator.new()
	rng.seed = seed_value
	var macro: Dictionary = config.get("macro", {})
	var inst: Dictionary = config.get("institutions", {})
	var state = {
		"version": Catalog.SAVE_VERSION,
		"seed": seed_value,
		"rng_state": 0,
		"month": 0,
		"options": {
			"institutions": str(options.get("institutions", "completo")),
			"term_limits": bool(options.get("term_limits", true)),
			"game_over_stops": bool(options.get("game_over_stops", true)),
			"events": bool(options.get("events", true)),
		},
		"city": _city_static(config),
		"districts": [],
		"stats": {"bankruptcies_total": 0.0, "constructions_completed": 0, "constructions_started": 0, "abandoned_total": 0, "displaced_total": 0.0, "events_total": 0},
		"news": [],
		"history": [],
		"signals": [],
		"decisions": [],
		"next_decision_id": 1,
		"projects": [],
		"public_projects": [],
		"next_project_id": 1,
		"events": {"active": [], "log": [], "cooldowns": {}},
		"baseline": {},
		"derived": {},
		"game_over": "",
	}
	var unemployment0 = _f(macro, "unemployment", 0.08)
	for i in config["districts"].size():
		state["districts"].append(_make_district(i, config["districts"][i], config, unemployment0, rng))
	_symmetrize_neighbors(state["districts"])
	_policy(state, config)
	_services(state, config)
	_calibrate_jobs(state, config, unemployment0)
	_economy(state, config, unemployment0)
	_budget(state, config)
	_transport(state, config)
	_politics(state, config, inst)
	state["real_estate"] = {"sentiment": 0.0, "bubble": 0.0, "lv_hist": [], "rate_hist": [], "vacant_speculation": 0.0}
	state["investors"] = []
	state["rng_state"] = rng.state
	return state

static func _city_static(config: Dictionary) -> Dictionary:
	var macro: Dictionary = config.get("macro", {})
	return {
		"id": str(config.get("id", "ciudad")),
		"name": str(config.get("name", "Ciudad")),
		"country": str(config.get("country", "")),
		"currency": str(config.get("currency", "USD")),
		"hemisphere": str(config.get("hemisphere", "sur")),
		"start_year": int(config.get("start_year", 2027)),
		"lot_area": _f(config, "lot_area_m2", 2500.0),
		"cost_scale": _f(config, "cost_scale", 1.0),
		"construction_cost": _f(config, "construction_cost", 1.0),
		"wages": (config.get("wages", {"baja": 500, "media": 1200, "alta": 3400}) as Dictionary).duplicate(true),
		"rent_base": (config.get("rent_base", {}) as Dictionary).duplicate(true),
		"util_cost": _f(config, "util_cost", 35.0),
		"pension": _f(config, "pension", 420.0),
		"macro": macro.duplicate(true),
		"institutions": (config.get("institutions", {}) as Dictionary).duplicate(true),
		"car": (config.get("car", {}) as Dictionary).duplicate(true),
		"transit": (config.get("transit", {}) as Dictionary).duplicate(true),
		"toll_zone": (config.get("toll_zone", []) as Array).duplicate(),
		"flood_base": _f(config, "flood_base", 0.02),
		"tourism_base": _f(config, "tourism_base", 1.0),
		"investors": int(config.get("investors", 12)),
		"investor_capital": _f(config, "investor_capital", 1500.0),
		"unions": _f(config.get("institutions", {}), "unions", 0.6),
		"press_freedom": _f(config.get("institutions", {}), "press_freedom", 0.8),
	}

static func _allocate_types(mix: Dictionary, n: int) -> Array:
	var keys = mix.keys()
	keys.sort()
	var total = 0.0
	for k in keys:
		total += float(mix[k])
	var counts = {}
	var assigned = 0
	var rema = []
	for k in keys:
		var exact = float(mix[k]) / total * n
		counts[k] = int(floor(exact))
		assigned += counts[k]
		rema.append([exact - floor(exact), k])
	rema.sort_custom(func(a, b): return a[0] > b[0] if a[0] != b[0] else a[1] < b[1])
	var idx = 0
	while assigned < n and not rema.is_empty():
		counts[rema[idx % rema.size()][1]] += 1
		assigned += 1
		idx += 1
	var out = []
	for k in keys:
		for c in counts[k]:
			out.append(k)
	return out

static func _make_district(index: int, dc: Dictionary, config: Dictionary, u0: float, rng: RandomNumberGenerator) -> Dictionary:
	var grid: Array = dc.get("grid", config.get("grid", [8, 6]))
	var w = int(grid[0])
	var h = int(grid[1])
	var n = w * h
	var mix = dc.get("mix", "residencial_medio")
	if not (mix is Dictionary):
		mix = Catalog.MIX_TEMPLATES.get(str(mix), Catalog.MIX_TEMPLATES["residencial_medio"])
	var types = _allocate_types(mix, n)
	M.shuffle(rng, types)
	var vacant_count = types.count("vacant")
	var k = 0
	while vacant_count < 2 and k < n:
		if types[k] in ["house", "warehouse"]:
			types[k] = "vacant"
			vacant_count += 1
		k += 1
	var density = _f(dc, "density", 1.0)
	var max_floors = int(dc.get("zoning", 20))
	var cond_avg = _f(dc, "cond", 70.0)
	var lots = []
	for i in n:
		var t: String = types[i]
		var b: Dictionary = Catalog.BUILDINGS[t]
		var floors = 0
		if t != "vacant":
			var lo = int(b["floors"][0])
			var hi = mini(int(b["floors"][1]), maxi(lo, max_floors))
			var f = clampf(0.18 * density + rng.randf() * 0.3, 0.0, 1.0)
			floors = clampi(roundi(lerpf(lo, hi, f)), lo, hi)
		var cond = clampf(cond_avg + rng.randfn(0.0, 11.0), 12.0, 100.0)
		lots.append({
			"i": i, "x": i % w, "y": i / w, "type": t, "floors": floors, "cond": cond,
			"owner": -1, "occ": 0.95, "project": -1, "abandoned": -1, "built": -rng.randi_range(12, 720),
			"public": false, "noi": 0.0,
		})
	var cls_share: Array = dc.get("cls", [0.3, 0.5, 0.2])
	var age_share: Array = dc.get("age", [0.4, 0.45, 0.15])
	var ideo: Dictionary = config.get("ideology", {})
	var pop_total = _f(dc, "pop", 100000.0)
	var edu = _f(dc, "edu", 0.6)
	var groups = []
	for c in 3:
		for a in 3:
			var cls: String = Catalog.CLASSES[c]
			var age: String = Catalog.AGES[a]
			var base: Array = ideo.get(cls, [0.0, 0.0])
			var e = clampf(float(base[0]) + [-0.06, 0.0, 0.05][a] + rng.randfn(0.0, 0.04), -1.0, 1.0)
			var s = clampf(float(base[1]) + [-0.15, 0.0, 0.15][a] + rng.randfn(0.0, 0.04), -1.0, 1.0)
			var ge = clampf(edu * [0.78, 1.0, 1.18][c] + [0.0, 0.02, -0.06][a], 0.05, 0.97)
			groups.append({
				"cls": cls, "age": age, "pop": pop_total * float(cls_share[c]) * float(age_share[a]),
				"edu": ge, "edu0": ge, "econ": e, "social": s, "base_econ": e, "base_social": s,
				"happiness": 50.0, "h0": 50.0, "h_hist": [], "approval": 50.0, "unemp": u0, "u0": u0,
				"income": 0.0, "disp": 0.0, "disp0": 0.0, "disp_exp": 0.0, "burden": 0.0, "burden0": 0.0,
				"mood": 0.0,
			})
	var d = {
		"id": index, "name": str(dc.get("name", "Distrito %d" % index)), "code": str(dc.get("code", str(index))),
		"pos": dc.get("pos", [index * 10, 0]), "neighbors": [],
		"grid": [w, h], "lots": lots, "groups": groups,
		"res_scale": 1.0, "job_scale": 1.0, "jobs_ratio": _f(dc, "jobs", 0.5),
		"occ": {}, "margin": {}, "cap": {}, "cap0": {},
		"lv": _f(dc, "lv", 1500.0), "lv0": _f(dc, "lv", 1500.0), "lv_hist": [],
		"rent": {}, "rent0": {},
		"infra": _f(dc, "infra", 0.6), "infra0": _f(dc, "infra", 0.6),
		"crime": _f(dc, "crime", 45.0), "crime0": _f(dc, "crime", 45.0),
		"pollution": 0.3, "poll0": 0.3, "amenity": 1.0, "amenity0": 1.0, "health_index": 0.6, "health0": 0.6,
		"mods": {"infra": 0.0, "road": 0.0, "green": 0.0, "edu": 0.0, "health": 0.0, "police": 0.0, "social": 0.0, "flood": 0.0, "culture": 0.0, "industry_zone": 0.0},
		"zoning": {"max_floors": max_floors, "max_floors0": max_floors, "industry": mix.get("factory", 0.0) > 0.0 or mix.get("warehouse", 0.0) > 0.0},
		"flood_risk": _f(dc, "flood", 0.2), "tourism": _f(dc, "tourism", 0.2),
		"access": 0.5, "access0": 0.5, "commute": 30.0, "congestion": 0.5, "cong0": 0.5, "car_share": 0.3, "traffic": 0.0, "traffic0": 1.0,
		"population": pop_total, "pop0": pop_total, "unemployment": u0, "education": edu * 100.0, "happiness": 50.0,
		"approval": 50.0, "income_avg": 0.0, "employed": 0.0, "labor": 0.0,
		"housing_demand": 0.5, "office_demand": 0.5, "industrial_demand": 0.5, "retail_demand": 0.5, "hotel_demand": 0.5, "hd0": 0.5,
		"investment": 50.0, "invest_hist": [], "vacancy": 0.05, "gentrification": 0.0, "alta_hist": [], "rent_hist": [],
		"bankruptcies": 0.0, "displaced": 0.0, "protest": 0.0, "class_pop0": [0.0, 0.0, 0.0], "class_pop": [0.0, 0.0, 0.0],
		"loc_score0": [0.0, 0.0, 0.0], "births_rate": 0.0, "death_rate": 0.0, "construction_jobs": 0.0,
		"_raw_nb": dc.get("nb", []),
	}
	# Algunos lotes muy deteriorados empiezan abandonados (visibles en el mapa).
	for lot in lots:
		if lot["type"] != "vacant" and lot["cond"] < 24.0 and rng.randf() < 0.5:
			lot["abandoned"] = 0
	return d

static func _symmetrize_neighbors(districts: Array) -> void:
	var n = districts.size()
	var km = {}
	for d in districts:
		for pair in d["_raw_nb"]:
			var a = int(d["id"])
			var b = int(pair[0])
			if b < 0 or b >= n or a == b:
				continue
			var key = "%d-%d" % [mini(a, b), maxi(a, b)]
			km[key] = minf(float(km.get(key, 1e9)), float(pair[1]))
	for d in districts:
		d.erase("_raw_nb")
		d["neighbors"] = []
	var keys = km.keys()
	keys.sort()
	for key in keys:
		var parts: PackedStringArray = key.split("-")
		var a = int(parts[0])
		var b = int(parts[1])
		districts[a]["neighbors"].append([b, km[key]])
		districts[b]["neighbors"].append([a, km[key]])

static func _policy(state: Dictionary, config: Dictionary) -> void:
	var taxes: Dictionary = config.get("taxes", {"property": 0.01, "commercial": 0.03, "industrial": 0.025})
	var transit: Dictionary = config.get("transit", {})
	var car: Dictionary = config.get("car", {})
	state["policy"] = {
		"taxes": {"property": float(taxes["property"]), "commercial": float(taxes["commercial"]), "industrial": float(taxes["industrial"])},
		"taxes0": {"property": float(taxes["property"]), "commercial": float(taxes["commercial"]), "industrial": float(taxes["industrial"])},
		"economic_model": str(config.get("economic_model", "mixta")),
		"rent_control": 0,
		"business_regulation": 0.5,
		"env_regulation": 0.5,
		"vacant_land_tax": 0.0,
		"toll": _f(car, "toll", 0.0),
		"toll0": _f(car, "toll", 0.0),
		"fare": _f(transit, "fare", 0.6),
		"fare0": _f(transit, "fare", 0.6),
		"police_approach": "equilibrada",
		"budget_indexation": true,
		"price_controls": false,
		"social_tariff": false,
		"transparency": 0.5,
		"incentive_reform": 0.0,
		"trade_agreements": [],
		"export_bonus": 0.0,
	}

static func _services(state: Dictionary, config: Dictionary) -> void:
	var cfg: Dictionary = config.get("services", {})
	var services = {}
	for m in Catalog.MINISTRY_ORDER:
		var row: Array = cfg.get(m, [10.0, 0.5, 0.1])
		var budget = float(row[0])
		var q = clampf(float(row[1]), 0.05, 0.95)
		services[m] = {
			"id": m, "label": Catalog.MINISTRIES[m],
			"budget": budget, "budget0": budget, "quality": q, "quality0": q,
			"private_share": clampf(float(row[2]), 0.0, 1.0), "private0": clampf(float(row[2]), 0.0, 1.0),
			"k": 1.0, "strike": 0, "real_hist": [], "coverage": {"baja": 1.0, "media": 1.0, "alta": 1.0},
			"coverage0": {"baja": 1.0, "media": 1.0, "alta": 1.0}, "approved_budget": budget,
		}
	state["services"] = services

static func _labor_force(groups: Array) -> float:
	var lf = 0.0
	for g in groups:
		lf += g["pop"] * Catalog.PARTICIPATION[g["age"]]
	return lf

static func _raw_capacity(d: Dictionary) -> Dictionary:
	var res = 0.0
	var jobs = 0.0
	for lot in d["lots"]:
		if lot["abandoned"] >= 0 or lot["project"] >= 0:
			continue
		var b: Dictionary = Catalog.BUILDINGS[lot["type"]]
		res += float(b["res"]) * lot["floors"]
		jobs += float(b["jobs"]) * lot["floors"]
	return {"res": res, "jobs": jobs}

static func _calibrate_jobs(state: Dictionary, config: Dictionary, u0: float) -> void:
	var macro: Dictionary = config.get("macro", {})
	var wages: Dictionary = state["city"]["wages"]
	var services_total = 0.0
	for m in state["services"]:
		services_total += state["services"][m]["budget"]
	var public_jobs = services_total * 0.5 * 1e6 / (float(wages["media"]) * 1.15)
	var lf = 0.0
	var weight_total = 0.0
	for d in state["districts"]:
		lf += _labor_force(d["groups"])
		weight_total += d["population"] * d["jobs_ratio"]
	var cs = _f(macro, "commuter_share", 0.25)
	var private_local = maxf(lf * (1.0 - u0) - public_jobs, lf * 0.3)
	var private_total = private_local / (1.0 - cs)
	for d in state["districts"]:
		var raw = _raw_capacity(d)
		if raw["jobs"] <= 0.0:
			for lot in d["lots"]:
				if lot["type"] == "vacant":
					lot["type"] = "retail"
					lot["floors"] = 1
					break
			raw = _raw_capacity(d)
		var target: float = private_total * d["population"] * d["jobs_ratio"] / weight_total
		d["job_scale"] = target / maxf(raw["jobs"] * 0.9, 1e-6)
		d["res_scale"] = d["population"] / maxf(raw["res"] * 0.95, 1e-6)
		for s in Catalog.SECTORS:
			d["occ"][s] = 0.9
			d["margin"][s] = 0.06
	state["baseline"]["public_jobs"] = public_jobs
	state["baseline"]["labor_force"] = lf
	state["baseline"]["commuter_share"] = cs

static func _economy(state: Dictionary, config: Dictionary, u0: float) -> void:
	var macro: Dictionary = config.get("macro", {})
	state["economy"] = {
		"price_index": 1.0, "wage_index": 1.0, "productivity": 1.0,
		"inflation_month": _f(macro, "inflation", 0.04) / 12.0, "inflation_annual": _f(macro, "inflation", 0.04),
		"national": {
			"growth": _f(macro, "growth", 0.02), "growth_base": _f(macro, "growth", 0.02),
			"inflation": _f(macro, "inflation", 0.04), "inflation_base": _f(macro, "inflation", 0.04),
			"interest": _f(macro, "interest", 0.06), "interest_base": _f(macro, "interest", 0.06),
			"volatility": _f(macro, "volatility", 1.0), "export_demand": 1.0, "exchange": 1.0,
			"shock": 0.0,
		},
		"unemployment": u0, "u0": u0, "labor_force": 0.0, "jobs": 0.0, "public_jobs": 0.0,
		"gdp": 0.0, "gdp0": 0.0, "exports": 0.0, "imports": 0.0, "trade_balance": 0.0,
		"consumer_power": 1.0, "tourism": 1.0, "tourism0": 1.0, "confidence": 0.6, "shortage": 0.0,
		"inequality": 0.0, "inequality0": 0.0, "bankruptcies_month": 0.0, "private_investment": 0.0,
		"public_investment": 0.0, "guaranteed_jobs_cost": 0.0, "soe_result": 0.0, "real_wage": 1.0,
		"construction_jobs": 0.0, "construction_jobs0": 0.0, "pop_growth": _f(macro, "pop_growth", 0.003),
		"inv_hist": [], "u_hist": [],
	}

static func _budget(state: Dictionary, config: Dictionary) -> void:
	var b: Dictionary = config.get("budget", {})
	var shares: Dictionary = b.get("shares", {"property": 0.2, "commercial": 0.45, "industrial": 0.1, "transfers": 0.17, "fees": 0.08})
	state["budget"] = {
		"cash": _f(b, "cash", 100.0), "debt": _f(b, "debt", 0.0), "debt_limit": _f(b, "debt_limit", 1.0),
		"revenue0": _f(b, "revenue", 100.0), "shares": shares.duplicate(true),
		"revenue": {}, "expenses": {}, "total_revenue": 0.0, "total_expenses": 0.0, "balance": 0.0,
		"rate": 0.0, "rating": "BBB", "arrears": 0, "base": {}, "frozen_months": 0,
		"balance_hist": [], "revenue_hist": [], "extra": {}, "floating_debt": 0.0,
	}

static func _transport(state: Dictionary, config: Dictionary) -> void:
	var edges = []
	var lookup = {}
	for d in state["districts"]:
		for pair in d["neighbors"]:
			var a = int(d["id"])
			var b = int(pair[0])
			if a < b:
				lookup["%d-%d" % [a, b]] = edges.size()
				edges.append({"a": a, "b": b, "km": float(pair[1]), "capacity": 0.0, "load": 0.0, "vc": 0.0, "road_bonus": 0.0, "brt": false})
	var lines = []
	for lc in config.get("lines", []):
		var stops = []
		for s in lc.get("stops", []):
			stops.append(int(s))
		lines.append({
			"id": str(lc.get("id", "L%d" % lines.size())), "name": str(lc.get("name", "Línea")),
			"mode": str(lc.get("mode", "bus")), "stops": stops, "segments": [],
			"freq": _f(lc, "freq", 8.0), "status": "activa", "months_left": 0, "built_month": -1,
		})
	state["transport"] = {"edges": edges, "lookup": lookup, "lines": lines, "next_line": lines.size() + 1,
		"ridership": 0.0, "fare_revenue": 0.0, "toll_revenue": 0.0, "car_share": 0.3, "commute": 30.0, "dist_km": []}

static func _politics(state: Dictionary, config: Dictionary, inst: Dictionary) -> void:
	var parties = []
	for p in config.get("parties", []):
		parties.append({"id": str(p["id"]), "name": str(p["name"]), "econ": float(p["econ"]), "social": float(p["social"]),
			"strength": _f(p, "strength", 0.15), "color": str(p.get("color", "#888888")), "concession": 0.0, "coalition": false})
	var leaders = {}
	var lc: Dictionary = config.get("leaders", {})
	for key in ["governor", "president"]:
		if lc.has(key):
			var l: Dictionary = lc[key]
			leaders[key] = {"title": str(l.get("title", key)), "econ": _f(l, "econ", 0.0), "social": _f(l, "social", 0.0),
				"relation": _f(l, "relation", 50.0), "relation0": _f(l, "relation", 50.0), "name": str(l.get("name", ""))}
	var player_party = str(config.get("player_party", parties[0]["id"] if not parties.is_empty() else ""))
	state["politics"] = {
		"regime": "democracia", "parties": parties, "player_party": player_party,
		"council": {"seats": {}, "total": int(inst.get("council_seats", 30)), "name": str(inst.get("council_name", "Concejo municipal"))},
		"bills": [], "next_bill_id": 1, "corruption": _f(inst, "corruption", 15.0), "institutional_crisis": 0.0,
		"protests": [], "strikes": [], "next_protest_id": 1, "leaders": leaders,
		"approval": _f(config, "approval", 50.0), "approval0": _f(config, "approval", 50.0), "approval_bias": 0.0,
		"approval_hist": [], "approval_mods": {"baja": 0.0, "media": 0.0, "alta": 0.0},
		"promises": [], "political_capital": 40.0, "repression": 0.0, "resistance": 0.0, "legitimacy": 70.0,
		"emergency_months": 0, "intervention_risk": 0.0, "trust": 0.5, "scandals": 0, "polls": {},
		"term_months": int(inst.get("term_months", 48)), "next_election": int(inst.get("first_election", 46)),
		"council_renewal": int(inst.get("council_renewal", 24)), "next_council_election": int(inst.get("first_council_election", int(inst.get("first_election", 46)))),
		"partial_renewal": bool(inst.get("partial_renewal", false)), "max_terms": int(inst.get("max_terms", 2)),
		"runoff": _f(inst, "runoff", 0.0), "terms_won": 1, "elections": [], "campaign": {"active": false, "funds": 0.0, "spent": 0.0, "focus": ""},
		"national_election_offset": int(inst.get("national_election_offset", 22)), "judicial_independence": _f(inst, "judicial_independence", 0.6),
		"rejected_streak": 0, "decrees": 0, "postponed": false,
	}
	state["mayor"] = {
		"name": str(config.get("mayor_name", "Intendente")), "party": player_party,
		"econ": 0.0, "social": 0.0, "econ_rep": 0.0, "social_rep": 0.0, "ideology": "Centrismo",
		"personal_wealth": 0.0, "months_in_office": 0, "legacy": 0.0, "career": "intendente",
		"honesty": 70.0, "competence": 50.0,
	}
