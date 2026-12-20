extends RefCounted
## Mercado inmobiliario: capacidad por lote, demanda por tipo de uso, valor del
## suelo (fundamentos + sentimiento especulativo → burbujas y crisis),
## alquileres (con control de alquileres opcional), ocupación, deterioro,
## abandono y gentrificación. Las decisiones de construir las toman los
## inversores autónomos (investor_system.gd).

const Catalog = preload("res://simulation/data/catalog.gd")
const M = preload("res://simulation/core/sim_math.gd")

const COVERAGE := 0.6
const RENT_KEYS := ["residential", "office", "retail", "mixed", "hotel", "industrial", "logistics"]
const SECTOR_RENT := {"commerce": "retail", "services": "office", "industry": "industrial", "logistics": "logistics", "tourism": "hotel"}

static func update_capacity(state: Dictionary) -> void:
	for d in state["districts"]:
		var cap = {"res": 0.0}
		for s in Catalog.SECTORS:
			cap[s] = 0.0
		for lot in d["lots"]:
			if lot["abandoned"] >= 0 or lot["project"] >= 0 or lot["type"] == "vacant":
				continue
			var b: Dictionary = Catalog.BUILDINGS[lot["type"]]
			var f: float = 0.7 if lot["cond"] < 30.0 else 1.0
			cap["res"] += float(b["res"]) * lot["floors"] * d["res_scale"] * f
			if b["sector"] != "":
				cap[b["sector"]] += float(b["jobs"]) * lot["floors"] * d["job_scale"] * f
		# Período de comercialización: la capacidad nueva entra con baja
		# ocupación (30%) y se llena según la demanda; no crea empleo de golpe.
		var old: Dictionary = d.get("cap", {})
		if d.has("occ") and not old.is_empty():
			for s in Catalog.SECTORS:
				var o: float = old.get(s, 0.0)
				var n: float = cap[s]
				if n > o + 1.0:
					d["occ"][s] = clampf((d["occ"][s] * o + 0.3 * (n - o)) / n, 0.1, 0.99)
		d["cap"] = cap
		if d["cap0"].is_empty():
			d["cap0"] = cap.duplicate()

static func city_avg_lv(state: Dictionary) -> float:
	var s = 0.0
	var p = 0.0
	for d in state["districts"]:
		s += d["lv"] * d["population"]
		p += d["population"]
	return s / maxf(p, 1.0)

static func init(state: Dictionary) -> void:
	var rb: Dictionary = state["city"]["rent_base"]
	var lv_ref = city_avg_lv(state)
	state["baseline"]["lv_ref"] = lv_ref
	for d in state["districts"]:
		var rel_lv: float = pow(d["lv"] / lv_ref, 0.7)
		for r in RENT_KEYS:
			d["rent"][r] = float(rb.get(r, 8.0)) * rel_lv
		d["rent0"] = d["rent"].duplicate()
		d["rent_gap"] = 0.0
		d["vacancy"] = 1.0 - d["population"] / maxf(d["cap"]["res"], 1.0)
		_demands(state, d)
		d["hd0"] = d["housing_demand"]
		_lot_occupancy(d)
	state["baseline"]["invest_ref"] = state["city"]["investor_capital"] * 0.18 / maxf(state["districts"].size(), 1)
	state["real_estate"]["lv_hist"] = [lv_ref]
	state["real_estate"]["rate_hist"] = [state["economy"]["national"]["interest"]]

static func _demands(state: Dictionary, d: Dictionary) -> void:
	var ratio: float = d["population"] / maxf(d["cap"]["res"], 1.0)
	d["housing_demand"] = M.sigmoid((ratio - 0.95) * 25.0 + 2.0 * float(d.get("pull", 0.0)))
	d["office_demand"] = M.clamp01(0.5 + (d["occ"]["services"] - 0.9) * 4.0 + (d["margin"]["services"] - 0.06) * 5.0)
	d["retail_demand"] = M.clamp01(0.5 + (d["occ"]["commerce"] - 0.9) * 4.0 + (d["margin"]["commerce"] - 0.06) * 5.0)
	var ind: float = 0.5 + ((d["occ"]["industry"] + d["occ"]["logistics"]) * 0.5 - 0.9) * 4.0
	ind += ((d["margin"]["industry"] + d["margin"]["logistics"]) * 0.5 - 0.06) * 5.0
	d["industrial_demand"] = M.clamp01(ind) if d["zoning"]["industry"] else 0.0
	d["hotel_demand"] = M.clamp01(0.5 + (d["occ"]["tourism"] - 0.9) * 4.0 + (d["margin"]["tourism"] - 0.06) * 5.0)

static func _lot_occupancy(d: Dictionary) -> void:
	var cond_avg = 0.0
	var n = 0
	for lot in d["lots"]:
		if lot["type"] != "vacant":
			cond_avg += lot["cond"]
			n += 1
	cond_avg = cond_avg / n if n > 0 else 60.0
	var res_occ = clampf(1.0 - d["vacancy"], 0.0, 1.0)
	for lot in d["lots"]:
		if lot["abandoned"] >= 0 or lot["project"] >= 0 or lot["type"] == "vacant":
			lot["occ"] = 0.0
			continue
		var b: Dictionary = Catalog.BUILDINGS[lot["type"]]
		var base_occ: float = res_occ if b["sector"] == "" or lot["type"] == "mixed" or lot["type"] == "informal" else d["occ"][b["sector"]]
		lot["occ"] = clampf(base_occ + (lot["cond"] - cond_avg) / 200.0, 0.0, 1.0)

## Alquiler mensual por m² de un tipo de edificio en un distrito (USD nominal).
static func rent_for(d: Dictionary, type: String) -> float:
	var key: String = Catalog.BUILDINGS[type]["rent"]
	if key == "":
		return 0.0
	return d["rent"].get(key, 5.0)

static func lot_value(state: Dictionary, d: Dictionary, lot: Dictionary) -> float:
	var area: float = state["city"]["lot_area"]
	var land: float = d["lv"] * area
	var b: Dictionary = Catalog.BUILDINGS[lot["type"]]
	var building: float = lot["floors"] * area * COVERAGE * float(b["cost"]) * state["city"]["construction_cost"] * state["economy"]["price_index"] * lot["cond"] / 100.0 * 0.5
	if lot["abandoned"] >= 0:
		building *= 0.1
	return (land + building) / 1e6

static func update(state: Dictionary, rng: RandomNumberGenerator) -> void:
	var econ: Dictionary = state["economy"]
	var re: Dictionary = state["real_estate"]
	var pi: float = econ["price_index"]
	var pim: float = econ["inflation_month"]
	var pol: Dictionary = state["policy"]
	var mods: Dictionary = state["derived"].get("event_mods", {})
	var planned = float(Catalog.ECONOMIC_MODELS[pol["economic_model"]]["planned"])
	# Sentimiento especulativo citywide.
	var lv_real = city_avg_lv(state) / pi
	M.push_hist(re["lv_hist"], lv_real, 25)
	M.push_hist(re["rate_hist"], econ["national"]["interest"], 13)
	var g12: float = lv_real / maxf(float(M.hist_ago(re["lv_hist"], 12, lv_real)), 1.0) - 1.0
	var drate: float = econ["national"]["interest"] - float(M.hist_ago(re["rate_hist"], 6, econ["national"]["interest"]))
	var s: float = re["sentiment"]
	s += 0.08 * (2.0 * g12 - s) - 0.03 * s - 0.25 * drate + rng.randfn(0.0, 0.008) + float(mods.get("sentiment", 0.0))
	s += 0.15 * (econ["confidence"] - 0.6) / 12.0
	if planned > 0.5:
		s = M.approach(s, 0.0, 0.3)
	re["sentiment"] = clampf(s, -0.6, 0.9)
	re["bubble"] = clampf(re["sentiment"], -0.35, 0.6) * (1.0 - planned)
	var t_prop: float = pol["taxes"]["property"]
	var t_prop0: float = pol["taxes0"]["property"]
	var taxcap: float = (t_prop0 + 0.05) / (t_prop + 0.05)
	var rc: int = pol["rent_control"]
	for d in state["districts"]:
		d["vacancy"] = 1.0 - d["population"] / maxf(d["cap"]["res"], 1.0)
		_demands(state, d)
		var ab = 0
		var cond_sum = 0.0
		var built = 0
		for lot in d["lots"]:
			if lot["abandoned"] >= 0:
				ab += 1
			if lot["type"] != "vacant":
				cond_sum += lot["cond"]
				built += 1
		var ab_share: float = float(ab) / d["lots"].size()
		var f = M.rel(d["access"], d["access0"], 0.8) * M.rel(101.0 - d["crime"], 101.0 - d["crime0"], 0.5)
		f *= M.rel(d["amenity"], d["amenity0"], 0.4) * (1.0 + 0.6 * (d["housing_demand"] - d["hd0"]))
		f *= 1.0 + 0.3 * (d["office_demand"] - 0.5) * 0.5
		f *= M.rel(1.0 - d["pollution"], 1.0 - d["poll0"], 0.3) * M.rel(d["education"], d["edu_start"], 0.3)
		f *= M.rel(econ["consumer_power"], 1.0, 0.6) * taxcap * (1.0 - 0.12 * rc) * M.rel(d["infra"], d["infra0"], 0.3)
		f *= 1.0 - 1.5 * maxf(0.0, ab_share - d["abandoned0"])
		f *= 1.0 - 0.3 * planned
		var lv_t: float = d["lv0"] * pi * clampf(f, 0.15, 5.0) * (1.0 + re["bubble"])
		d["lv"] = M.approach(d["lv"], lv_t, 0.05)
		M.push_hist(d["lv_hist"], d["lv"] / pi, 25)
		# Alquileres.
		var lv_rel: float = pow(maxf(d["lv"] / (d["lv0"] * pi), 0.05), 0.7)
		var ratio: float = d["population"] / maxf(d["cap"]["res"], 1.0)
		var res_mkt: float = d["rent0"]["residential"] * pi * lv_rel * clampf(1.0 + 0.8 * (ratio - 0.95), 0.4, 2.0)
		var cur: float = d["rent"]["residential"]
		var res_rent: float
		if rc == 1:
			res_rent = minf(res_mkt, cur * (1.0 + pim))
		elif rc >= 2:
			res_rent = minf(res_mkt, cur * (1.0 + 0.5 * pim))
		else:
			res_rent = M.approach(cur, res_mkt, 0.2)
		d["rent"]["residential"] = maxf(res_rent, 0.2)
		d["rent"]["mixed"] = d["rent0"]["mixed"] * pi * lv_rel * clampf(1.0 + 0.5 * (ratio - 0.95) + 0.4 * (d["occ"]["commerce"] - 0.9), 0.4, 2.0)
		if rc > 0:
			d["rent"]["mixed"] = minf(d["rent"]["mixed"], d["rent"]["residential"] * d["rent0"]["mixed"] / maxf(d["rent0"]["residential"], 0.1) * 1.1)
		d["rent_gap"] = clampf(1.0 - d["rent"]["residential"] / maxf(res_mkt, 0.01), 0.0, 0.8)
		for sec in SECTOR_RENT:
			var key: String = SECTOR_RENT[sec]
			d["rent"][key] = M.approach(d["rent"][key], d["rent0"][key] * pi * lv_rel * clampf(1.0 + 0.8 * (d["occ"][sec] - 0.9), 0.4, 2.0), 0.2)
		M.push_hist(d["rent_hist"], d["rent"]["residential"] / pi, 25)
		_lot_occupancy(d)
		_conditions(state, d, rng, cond_sum / maxf(built, 1))
		# Gentrificación: llegada de clase alta + suba real de alquileres.
		var alta_now: float = d["class_pop"][2] / maxf(d["population"], 1.0)
		var alta_old: float = float(M.hist_ago(d["alta_hist"], 24, alta_now))
		var rent_old: float = float(M.hist_ago(d["rent_hist"], 24, d["rent"]["residential"] / pi))
		var rent_growth: float = (d["rent"]["residential"] / pi) / maxf(rent_old, 0.01) - 1.0
		d["gentrification"] = M.clamp01((alta_now - alta_old) * 12.0 + maxf(0.0, rent_growth) * 1.5)
		# Índice de inversión privada (últimos 12 meses).
		var inv12 = 0.0
		for v in d["invest_hist"]:
			inv12 += v
		var ref: float = state["baseline"]["invest_ref"] * d["lv0"] / maxf(state["baseline"]["lv_ref"], 1.0) * pi
		d["investment"] = clampf(100.0 * inv12 / (inv12 + ref), 0.0, 100.0)

static func _conditions(state: Dictionary, d: Dictionary, rng: RandomNumberGenerator, cond_avg: float) -> void:
	# Deterioro: infraestructura, delito y limpieza urbana del barrio.
	var infra_f = M.rel(d["infra"], d["infra0"], 0.8) * M.rel(101.0 - d["crime"], 101.0 - d["crime0"], 0.6)
	var sv: Dictionary = state["services"]
	infra_f *= M.rel(sv["waste"]["quality"], sv["waste"]["quality0"], 0.25)
	var gap: float = d["rent_gap"]
	var area: float = state["city"]["lot_area"]
	var t_prop: float = state["policy"]["taxes"]["property"]
	var vlt: float = state["policy"]["vacant_land_tax"]
	for lot in d["lots"]:
		if lot["type"] == "vacant":
			lot["noi"] = -(t_prop + vlt) * d["lv"] * area / 12.0 / 1e6
			continue
		if lot["project"] >= 0:
			continue
		if lot["abandoned"] >= 0:
			lot["cond"] = maxf(0.0, lot["cond"] - 0.6)
			lot["noi"] = 0.0
			continue
		var b: Dictionary = Catalog.BUILDINGS[lot["type"]]
		var is_res: bool = b["rent"] == "residential" or lot["type"] == "mixed"
		var target: float = d["cond0"] * infra_f * (1.0 - 0.6 * maxf(0.0, 0.8 - lot["occ"])) * (1.0 - (0.8 * gap if is_res else 0.0))
		if lot["public"]:
			target *= M.rel(state["services"]["housing"]["quality"], state["services"]["housing"]["quality0"], 0.5)
		lot["cond"] = clampf(M.approach(lot["cond"], clampf(target, 5.0, 100.0), 0.015) + rng.randfn(0.0, 0.25), 0.0, 100.0)
		var gfa: float = lot["floors"] * area * COVERAGE
		var rent: float = rent_for(d, lot["type"])
		lot["noi"] = (gfa * rent * lot["occ"] * 0.7) / 1e6 - t_prop * lot_value(state, d, lot) / 12.0
		if lot["cond"] < 25.0 and (lot["occ"] < 0.5 or lot["noi"] < 0.0) and rng.randf() < 0.1:
			lot["abandoned"] = state["month"]
			lot["occ"] = 0.0
			state["stats"]["abandoned_total"] += 1
			state["signals"].append({"type": "building_abandoned", "district_id": d["id"], "lot_id": lot_id(d, lot), "building": lot["type"]})

static func lot_id(d: Dictionary, lot: Dictionary) -> int:
	return int(d["id"]) * 1000 + int(lot["i"])

## Lotes contiguos (vecindad 4) del mismo distrito.
static func neighbors(d: Dictionary, lot: Dictionary) -> Array:
	var w: int = d["grid"][0]
	var h: int = d["grid"][1]
	var out = []
	var x: int = lot["x"]
	var y: int = lot["y"]
	for off in [[1, 0], [-1, 0], [0, 1], [0, -1]]:
		var nx: int = x + off[0]
		var ny: int = y + off[1]
		if nx >= 0 and ny >= 0 and nx < w and ny < h:
			out.append(d["lots"][ny * w + nx])
	return out
