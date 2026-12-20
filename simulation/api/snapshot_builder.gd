extends RefCounted
## Convierte el estado interno en estructuras de datos estables para el motor
## gráfico. Nada de esto modifica la simulación. Ver docs/simulation-api.md.

const Catalog = preload("res://simulation/data/catalog.gd")
const RE = preload("res://simulation/systems/real_estate_system.gd")

static func _owner_name(state: Dictionary, owner: int) -> String:
	if owner == -1:
		return "Particulares"
	if owner == -2:
		return "Estado municipal"
	if owner >= 0 and owner < state["investors"].size():
		return state["investors"][owner]["name"]
	return ""

static func construction_projects(state: Dictionary, d: Dictionary) -> Array:
	var out = []
	for p in state["projects"]:
		if p["district"] != d["id"]:
			continue
		var ids = []
		for i in p["lots"]:
			ids.append(int(d["id"]) * 1000 + int(i))
		out.append({
			"project_id": p["id"], "lot_ids": ids, "type": p["type"], "floors": p["floors"],
			"progress": snappedf(1.0 - float(p["months_left"]) / float(p["months_total"]), 0.01),
			"months_left": p["months_left"], "owner": _owner_name(state, p["owner"]), "public": p["public"],
			"stalled": p["stalled"] > 0,
		})
	return out

static func abandoned_buildings(state: Dictionary, d: Dictionary) -> Array:
	var out = []
	for lot in d["lots"]:
		if lot["abandoned"] >= 0:
			out.append({"lot_id": RE.lot_id(d, lot), "type": lot["type"], "floors": lot["floors"], "since_month": lot["abandoned"], "condition": int(lot["cond"])})
	return out

static func district(state: Dictionary, d: Dictionary) -> Dictionary:
	var by_type = {}
	var cond = 0.0
	var built = 0
	for lot in d["lots"]:
		by_type[lot["type"]] = int(by_type.get(lot["type"], 0)) + 1
		if lot["type"] != "vacant":
			cond += lot["cond"]
			built += 1
	var pop: float = maxf(d["population"], 1.0)
	var ages = [0.0, 0.0, 0.0]
	for gi in d["groups"].size():
		ages[gi % 3] += d["groups"][gi]["pop"]
	return {
		"district_id": d["id"],
		"name": d["name"],
		"code": d["code"],
		"population": int(round(d["population"])),
		"unemployment": snappedf(d["unemployment"], 0.001),
		"crime": int(round(d["crime"])),
		"education": int(round(d["education"])),
		"land_value": int(round(d["lv"])),
		"housing_demand": snappedf(d["housing_demand"], 0.01),
		"office_demand": snappedf(d["office_demand"], 0.01),
		"industrial_demand": snappedf(d["industrial_demand"], 0.01),
		"retail_demand": snappedf(d["retail_demand"], 0.01),
		"hotel_demand": snappedf(d["hotel_demand"], 0.01),
		"investment": int(round(d["investment"])),
		"approval": int(round(d["approval"])),
		"construction_projects": construction_projects(state, d),
		"abandoned_buildings": abandoned_buildings(state, d),
		"happiness": int(round(d["happiness"])),
		"income": int(round(d["income_avg"])),
		"rent_m2": snappedf(d["rent"].get("residential", 0.0), 0.01),
		"vacancy": snappedf(d["vacancy"], 0.001),
		"gentrification": snappedf(d["gentrification"], 0.01),
		"pollution": int(round(d["pollution"] * 100.0)),
		"congestion": snappedf(clampf(d["congestion"], 0.0, 2.0), 0.01),
		"commute_minutes": int(round(d["commute"])),
		"accessibility": int(round(d["access"] * 100.0)),
		"condition": int(round(cond / built)) if built > 0 else 0,
		"infrastructure": int(round(d["infra"] * 100.0)),
		"health": int(round(d["health_index"] * 100.0)),
		"classes": {"baja": snappedf(d["class_pop"][0] / pop, 0.01), "media": snappedf(d["class_pop"][1] / pop, 0.01), "alta": snappedf(d["class_pop"][2] / pop, 0.01)},
		"ages": {"joven": snappedf(ages[0] / pop, 0.01), "adulto": snappedf(ages[1] / pop, 0.01), "mayor": snappedf(ages[2] / pop, 0.01)},
		"protests": int(d["protest"]),
		"lots_by_type": by_type,
		"zoning": d["zoning"].duplicate(),
		"flood_risk": d["flood_risk"],
		"position": d["pos"],
	}

static func lots(state: Dictionary, d: Dictionary) -> Array:
	var out = []
	for lot in d["lots"]:
		out.append({
			"lot_id": RE.lot_id(d, lot), "x": lot["x"], "y": lot["y"], "type": lot["type"], "floors": lot["floors"],
			"condition": int(round(lot["cond"])), "occupancy": snappedf(lot["occ"], 0.01),
			"owner": _owner_name(state, lot["owner"]), "public": lot["public"],
			"under_construction": lot["project"] >= 0, "project_id": lot["project"], "abandoned": lot["abandoned"] >= 0,
			"label": Catalog.BUILDINGS[lot["type"]]["label"],
		})
	return out

static func date_of(state: Dictionary) -> Dictionary:
	var m: int = state["month"]
	return {"year": int(state["city"]["start_year"]) + m / 12, "month": m % 12 + 1}

static func city(state: Dictionary) -> Dictionary:
	var econ: Dictionary = state["economy"]
	var b: Dictionary = state["budget"]
	var pol: Dictionary = state["politics"]
	var mayor: Dictionary = state["mayor"]
	var pop = 0.0
	var crime = 0.0
	var lv = 0.0
	var abandoned = 0
	for d in state["districts"]:
		pop += d["population"]
		crime += d["crime"] * d["population"]
		lv += d["lv"] * d["population"]
		for lot in d["lots"]:
			if lot["abandoned"] >= 0:
				abandoned += 1
	var services = {}
	for m in state["services"]:
		var s: Dictionary = state["services"][m]
		services[m] = {"label": s["label"], "budget": snappedf(s["budget"], 0.01), "quality": int(round(s["quality"] * 100.0)),
			"private_share": snappedf(s["private_share"], 0.01), "strike": s["strike"] > 0}
	var lines = []
	for line in state["transport"]["lines"]:
		lines.append({"id": line["id"], "name": line["name"], "mode": line["mode"], "stops": line["stops"], "status": line["status"], "months_left": line["months_left"]})
	var parties = []
	for p in pol["parties"]:
		parties.append({"id": p["id"], "name": p["name"], "econ": p["econ"], "social": p["social"], "color": p["color"],
			"seats": int(pol["council"]["seats"].get(p["id"], 0)), "poll": snappedf(float(pol["polls"].get(p["id"], 0.0)), 0.001), "coalition": p["coalition"]})
	var bills = []
	for bl in pol["bills"]:
		bills.append({"id": bl["id"], "title": bl["title"], "status": bl["status"], "votes_for": snappedf(bl["votes_for"], 0.1), "proposed": bl["proposed"]})
	var leaders = {}
	for k in pol["leaders"]:
		var l: Dictionary = pol["leaders"][k]
		leaders[k] = {"title": l["title"], "relation": int(round(l["relation"])), "econ": snappedf(l["econ"], 0.01), "social": snappedf(l["social"], 0.01)}
	return {
		"city": state["city"]["name"], "month": state["month"], "date": date_of(state),
		"population": int(round(pop)), "unemployment": snappedf(econ["unemployment"], 0.001),
		"inflation_annual": snappedf(econ["inflation_annual"], 0.001), "price_index": snappedf(econ["price_index"], 0.001),
		"real_wage": snappedf(econ["real_wage"], 0.001), "consumer_power": snappedf(econ["consumer_power"], 0.001),
		"gdp_month": snappedf(econ["gdp"], 0.1), "exports": snappedf(econ["exports"], 0.1), "imports": snappedf(econ["imports"], 0.1),
		"private_investment": snappedf(econ["private_investment"], 0.1), "bankruptcies_month": snappedf(econ["bankruptcies_month"], 0.1),
		"inequality": snappedf(econ["inequality"], 0.001), "confidence": snappedf(econ["confidence"], 0.01), "tourism": snappedf(econ["tourism"], 0.01),
		"crime": int(round(crime / maxf(pop, 1.0))), "land_value": int(round(lv / maxf(pop, 1.0))), "abandoned_buildings": abandoned,
		"bubble": snappedf(state["real_estate"]["bubble"], 0.01),
		"budget": {"cash": snappedf(b["cash"], 0.1), "debt": snappedf(b["debt"], 0.1), "revenue": snappedf(b["total_revenue"], 0.1),
			"expenses": snappedf(b["total_expenses"], 0.1), "balance": snappedf(b["balance"], 0.1), "rating": b["rating"],
			"interest_rate": snappedf(b["rate"], 0.0001), "revenue_detail": b["revenue"].duplicate(), "expense_detail": b["expenses"].duplicate(),
			"frozen_months": b["frozen_months"], "arrears": b["arrears"]},
		"policy": {"taxes": state["policy"]["taxes"].duplicate(), "economic_model": state["policy"]["economic_model"],
			"rent_control": state["policy"]["rent_control"], "fare": state["policy"]["fare"], "toll": state["policy"]["toll"],
			"police_approach": state["policy"]["police_approach"]},
		"services": services,
		"transport": {"lines": lines, "car_share": snappedf(state["transport"]["car_share"], 0.01), "commute_minutes": int(round(state["transport"]["commute"])),
			"ridership_month": int(state["transport"]["ridership"])},
		"politics": {"regime": pol["regime"], "approval": int(round(pol["approval"])), "approval_by_class": pol.get("approval_by_class", {}).duplicate(),
			"political_capital": int(round(pol["political_capital"])), "corruption": int(round(pol["corruption"])),
			"institutional_crisis": int(round(pol["institutional_crisis"])), "resistance": int(round(pol["resistance"])),
			"next_election": pol["next_election"], "campaign": pol["campaign"]["active"], "parties": parties, "bills": bills,
			"council_total": pol["council"]["total"], "council_name": pol["council"]["name"], "leaders": leaders,
			"protests": pol["protests"].size(), "terms_won": pol["terms_won"], "trust": snappedf(pol["trust"], 0.01)},
		"mayor": {"ideology": mayor["ideology"], "econ": snappedf(mayor["econ_rep"], 0.01), "social": snappedf(mayor["social_rep"], 0.01),
			"party": mayor["party"], "months_in_office": mayor["months_in_office"], "personal_wealth": snappedf(mayor["personal_wealth"], 0.1)},
		"decisions": state["decisions"].duplicate(true),
		"news": state["news"].slice(maxi(0, state["news"].size() - 8)),
		"game_over": state["game_over"],
	}
