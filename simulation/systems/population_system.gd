extends RefCounted
## Población agregada: 9 grupos por distrito (clase baja/media/alta × edad
## joven/adulto/mayor). Cada grupo tiene ingresos, gastos, poder adquisitivo,
## necesidades, felicidad, educación e ideología, y reacciona distinto a las
## políticas: migración externa e interna (gentrificación), envejecimiento,
## movilidad social y deriva ideológica.

const Catalog = preload("res://simulation/data/catalog.gd")
const M = preload("res://simulation/core/sim_math.gd")
const Services = preload("res://simulation/systems/services_system.gd")

static func group(d: Dictionary, cls_idx: int, age_idx: int) -> Dictionary:
	return d["groups"][cls_idx * 3 + age_idx]

static func init(state: Dictionary) -> void:
	var base: Dictionary = state["baseline"]
	var edu_cls = {}
	var pop_cls = {}
	for c in Catalog.CLASSES:
		edu_cls[c] = 0.0
		pop_cls[c] = 0.0
	for d in state["districts"]:
		for g in d["groups"]:
			edu_cls[g["cls"]] += g["edu"] * g["pop"]
			pop_cls[g["cls"]] += g["pop"]
	for c in Catalog.CLASSES:
		edu_cls[c] = edu_cls[c] / maxf(pop_cls[c], 1.0)
	base["edu_cls0"] = edu_cls
	base["avg_ps_tariff0"] = _avg_tariff_ps(state)
	_incomes(state)
	var inc_cls = _class_income(state)
	base["income_cls0"] = inc_cls
	for d in state["districts"]:
		for g in d["groups"]:
			g["disp0"] = g["disp"]
			g["disp_exp"] = g["disp"]
			g["burden0"] = g["burden"]
	_happiness(state, true)
	_aggregate(state)
	var econ: Dictionary = state["economy"]
	econ["inequality0"] = econ["inequality"]
	base["disp_pc0"] = state["derived"]["disp_pc"]
	base["pop0"] = state["derived"]["population"]
	econ["consumer_power"] = 1.0
	for d in state["districts"]:
		for g in d["groups"]:
			g["h0"] = g["happiness"]
		d["class_pop0"] = d["class_pop"].duplicate()
		d["edu_start"] = d["education"]
		var j = 0.0
		var a = 0.0
		var m = 0.0
		for c in 3:
			j += group(d, c, 0)["pop"]
			a += group(d, c, 1)["pop"]
			m += group(d, c, 2)["pop"]
		d["births_rate"] = (j / 360.0) / maxf(a, 1.0)
		d["death_rate"] = (a / 420.0) / maxf(m, 1.0)

static func _avg_tariff_ps(state: Dictionary) -> float:
	var s = 0.0
	for m in Catalog.TARIFF_MINISTRIES:
		s += state["services"][m]["private_share"]
	return s / Catalog.TARIFF_MINISTRIES.size()

static func _class_income(state: Dictionary) -> Dictionary:
	var inc = {}
	var pop = {}
	for c in Catalog.CLASSES:
		inc[c] = 0.0
		pop[c] = 0.0
	for d in state["districts"]:
		for g in d["groups"]:
			inc[g["cls"]] += g["income"] * g["pop"]
			pop[g["cls"]] += g["pop"]
	for c in Catalog.CLASSES:
		inc[c] = inc[c] / maxf(pop[c], 1.0)
	return inc

static func _incomes(state: Dictionary) -> void:
	var econ: Dictionary = state["economy"]
	var city: Dictionary = state["city"]
	var wi: float = econ["wage_index"]
	var pi: float = econ["price_index"]
	var wages: Dictionary = city["wages"]
	var pl = float(Catalog.ECONOMIC_MODELS[state["policy"]["economic_model"]]["planned"])
	var edu_ref: Dictionary = state["baseline"]["edu_cls0"]
	var baja_pop = 0.0
	for d in state["districts"]:
		for g in d["groups"]:
			if g["cls"] == "baja":
				baja_pop += g["pop"]
	var social: Dictionary = state["services"]["social"]
	var social_tr: float = social["budget"] * 0.45 * 1e6 / maxf(baja_pop, 1.0) * (0.4 if social["strike"] > 0 else 1.0)
	var pension: float = city["pension"] * pi
	var ps_delta = _avg_tariff_ps(state) - float(state["baseline"]["avg_ps_tariff0"])
	var util_base: float = city["util_cost"] * pi * (1.0 + 0.6 * ps_delta)
	var t_prop: float = state["policy"]["taxes"]["property"]
	var fare: float = state["policy"]["fare"] * pi
	var cost_km: float = float(city["car"].get("cost_km", 0.2)) * pi
	var rc: int = state["policy"]["rent_control"]
	for d in state["districts"]:
		var rent_res: float = d["rent"].get("residential", 8.0 * pi)
		var lv: float = d["lv"]
		for g in d["groups"]:
			var cls: String = g["cls"]
			var part: float = Catalog.PARTICIPATION[g["age"]]
			var wage: float = float(wages[cls]) * wi * (0.8 + 0.4 * g["edu"] / maxf(edu_ref[cls], 0.05))
			wage = lerpf(wage, float(wages["media"]) * wi, 0.5 * pl)
			var income: float = part * (1.0 - g["unemp"]) * wage
			if cls == "baja":
				income += social_tr
			if g["age"] == "mayor":
				income += pension
			var area: float = Catalog.FLOOR_AREA[cls]
			var renter: float = Catalog.RENTER_SHARE[cls] * (1.0 - 0.1 * rc)
			var rent_cost: float = rent_res * area
			var housing: float = renter * rent_cost + (1.0 - renter) * t_prop * lv * area * 0.5 / 12.0
			var commute_cost: float = part * (1.0 - g["unemp"]) * 44.0 * (d["car_share"] * cost_km * 7.0 + (1.0 - d["car_share"]) * fare)
			var util: float = util_base * (0.7 if (cls == "baja" and state["policy"]["social_tariff"]) else 1.0)
			var disp: float = maxf(income - housing - commute_cost - util, 0.15 * income + 15.0)
			g["income"] = income
			g["disp"] = disp / pi
			g["burden"] = rent_cost / maxf(income, 1.0)

static func _happiness(state: Dictionary, initializing: bool) -> void:
	var pol: Dictionary = state["politics"]
	var regime: String = pol["regime"]
	var econ: Dictionary = state["economy"]
	var freedom_base: float = 1.0 - (0.45 if regime == "dictadura" else (0.15 if regime == "emergencia" else 0.0))
	freedom_base -= 0.35 * pol["repression"] + pol["corruption"] / 250.0
	var q_edu = Services.q(state, "education")
	var q_cul = Services.q(state, "culture")
	var serv = (Services.q(state, "waste") + Services.q(state, "water") + Services.q(state, "energy")) / 3.0
	for d in state["districts"]:
		var res_cap: float = maxf(d["cap"].get("res", d["population"]), 1.0)
		var overcrowd: float = maxf(0.0, d["population"] / res_cap - 1.0) * 3.0
		for g in d["groups"]:
			var cls: String = g["cls"]
			var comp = {}
			var econ_c: float = 0.5 + 0.7 * M.safe_log(g["disp"] / maxf(g["disp_exp"], 1.0))
			econ_c -= econ["shortage"] * (0.3 if cls == "baja" else 0.5)
			comp["econ"] = M.clamp01(econ_c)
			comp["job"] = M.clamp01(1.0 - g["unemp"] * 3.5)
			comp["housing"] = M.clamp01(1.0 - Catalog.RENTER_SHARE[cls] * maxf(0.0, g["burden"] - 0.3) * 2.5 - overcrowd)
			comp["safety"] = M.clamp01(1.0 - d["crime"] / 100.0)
			comp["health"] = M.clamp01(d["health_index"])
			comp["edu"] = M.clamp01(q_edu * state["services"]["education"]["coverage"][cls] * (1.0 + d["mods"]["edu"]))
			comp["transport"] = M.clamp01(1.0 - (d["commute"] - 15.0) / 70.0)
			comp["env"] = M.clamp01(1.0 - d["pollution"] + d["mods"]["green"] * 0.5)
			comp["culture"] = M.clamp01(q_cul * d["amenity"])
			comp["freedom"] = M.clamp01(freedom_base)
			comp["services"] = M.clamp01(serv)
			var w: Dictionary = (Catalog.NEED_WEIGHTS[cls] as Dictionary).duplicate()
			var adj: Dictionary = Catalog.AGE_NEED_ADJUST[g["age"]]
			for k in adj:
				w[k] = maxf(0.0, w[k] + adj[k])
			w["freedom"] *= 1.0 - 0.6 * maxf(0.0, g["social"])
			var total = 0.0
			var wsum = 0.0
			for k in w:
				total += w[k] * comp[k]
				wsum += w[k]
			var target = total / wsum * 100.0
			g["happiness"] = target if initializing else M.approach(g["happiness"], target, 0.15)
			g["needs"] = comp
			M.push_hist(g["h_hist"], g["happiness"], 13)

static func _aggregate(state: Dictionary) -> void:
	var pairs = []
	var disp_total = 0.0
	var pop_total = 0.0
	var consumption = 0.0
	var pi: float = state["economy"]["price_index"]
	for d in state["districts"]:
		var pop = 0.0
		var edu = 0.0
		var hap = 0.0
		var inc = 0.0
		var cp = [0.0, 0.0, 0.0]
		for gi in d["groups"].size():
			var g: Dictionary = d["groups"][gi]
			pop += g["pop"]
			edu += g["edu"] * g["pop"]
			hap += g["happiness"] * g["pop"]
			inc += g["income"] * g["pop"]
			cp[gi / 3] += g["pop"]
			pairs.append([g["income"], g["pop"]])
			disp_total += g["disp"] * g["pop"]
			consumption += g["disp"] * pi * g["pop"] * 0.85 / 1e6
		d["population"] = pop
		d["education"] = edu / maxf(pop, 1.0) * 100.0
		d["happiness"] = hap / maxf(pop, 1.0)
		d["income_avg"] = inc / maxf(pop, 1.0)
		d["class_pop"] = cp
		pop_total += pop
	state["economy"]["inequality"] = M.gini(pairs)
	state["derived"]["disp_pc"] = disp_total / maxf(pop_total, 1.0)
	state["derived"]["consumption"] = consumption
	state["derived"]["population"] = pop_total
	if state["baseline"].has("disp_pc0"):
		state["economy"]["consumer_power"] = state["derived"]["disp_pc"] / maxf(state["baseline"]["disp_pc0"], 1.0)

static func update(state: Dictionary, rng: RandomNumberGenerator) -> void:
	_incomes(state)
	for d in state["districts"]:
		for g in d["groups"]:
			g["disp_exp"] = M.approach(g["disp_exp"], g["disp"], 0.008)
	_happiness(state, false)
	_natural(state)
	_mobility(state)
	_external_migration(state)
	_internal_migration(state)
	_housing_pressure(state)
	_education(state)
	_ideology(state)
	_aggregate(state)
	for d in state["districts"]:
		M.push_hist(d["alta_hist"], d["class_pop"][2] / maxf(d["population"], 1.0), 25)

static func _add_pop(g: Dictionary, delta: float, edu_in: float) -> void:
	if delta > 0.0:
		g["edu"] = (g["edu"] * g["pop"] + edu_in * delta) / maxf(g["pop"] + delta, 1.0)
	g["pop"] = maxf(0.0, g["pop"] + delta)

static func _natural(state: Dictionary) -> void:
	var mods: Dictionary = state["derived"].get("event_mods", {})
	var mort_extra: float = float(mods.get("mortality", 0.0))
	for d in state["districts"]:
		var mort: float = (1.2 - d["health_index"]) / maxf(1.2 - d["health0"], 0.05) + mort_extra
		var housing_ok: float = 1.0 - 0.5 * maxf(0.0, d["population"] / maxf(d["cap"].get("res", 1.0), 1.0) - 1.0)
		for c in 3:
			var j = group(d, c, 0)
			var a = group(d, c, 1)
			var m = group(d, c, 2)
			var age_j: float = j["pop"] / 360.0
			var age_a: float = a["pop"] / 420.0
			var deaths: float = m["pop"] * d["death_rate"] * mort + a["pop"] * 0.00015 * mort_extra
			var births: float = a["pop"] * d["births_rate"] * clampf(housing_ok, 0.5, 1.1)
			var edu_j: float = j["edu"]
			var edu_a: float = a["edu"]
			_add_pop(j, -age_j, 0.0)
			_add_pop(j, births, edu_j)
			_add_pop(a, -age_a, 0.0)
			_add_pop(a, age_j, minf(0.97, edu_j + 0.02))
			_add_pop(m, age_a, maxf(0.05, edu_a - 0.04))
			_add_pop(m, -deaths, 0.0)

static func _move_class(d: Dictionary, from_c: int, to_c: int, fraction: float) -> void:
	for a in 3:
		var src = group(d, from_c, a)
		var dst = group(d, to_c, a)
		var amount: float = src["pop"] * fraction
		_add_pop(src, -amount, 0.0)
		_add_pop(dst, amount, src["edu"])

static func _class_stat(d: Dictionary, c: int, key: String) -> float:
	var s = 0.0
	var p = 0.0
	for a in 3:
		var g = group(d, c, a)
		s += g[key] * g["pop"]
		p += g["pop"]
	return s / maxf(p, 1.0)

static func _mobility(state: Dictionary) -> void:
	var pl = float(Catalog.ECONOMIC_MODELS[state["policy"]["economic_model"]]["planned"])
	for d in state["districts"]:
		var drivers = []
		for c in 2:
			var edu: float = _class_stat(d, c, "edu") / maxf(_class_stat(d, c, "edu0"), 0.05)
			var u0: float = _class_stat(d, c, "u0")
			var u: float = _class_stat(d, c, "unemp")
			var disp: float = _class_stat(d, c, "disp") / maxf(_class_stat(d, c, "disp0"), 1.0)
			drivers.append(clampf((edu - 1.0) * 3.0 + (u0 - u) * 4.0 + (disp - 1.0) * 2.0, -1.0, 1.0))
		var up_bm: float = 0.0006 * drivers[0]
		var up_ma: float = 0.0003 * drivers[1]
		if up_bm > 0.0:
			_move_class(d, 0, 1, up_bm)
		else:
			_move_class(d, 1, 0, -up_bm)
		if up_ma > 0.0:
			_move_class(d, 1, 2, up_ma)
		else:
			_move_class(d, 2, 1, -up_ma)
		if pl > 0.0:
			_move_class(d, 2, 1, 0.004 * pl)

static func _external_migration(state: Dictionary) -> void:
	var econ: Dictionary = state["economy"]
	var base_rate: float = econ["pop_growth"] / 12.0
	var mob = {"joven": 1.5, "adulto": 1.0, "mayor": 0.3}
	var flow = 0.0
	for d in state["districts"]:
		var vac: float = d["vacancy"]
		for g in d["groups"]:
			var a: float = clampf((g["happiness"] - g["h0"]) / 25.0 + (g["u0"] - g["unemp"]) * 4.0, -2.0, 2.0)
			var rate: float = base_rate + 0.0012 * a * mob[g["age"]]
			if g["cls"] == "alta" and Catalog.ECONOMIC_MODELS[state["policy"]["economic_model"]]["planned"] > 0.5:
				rate -= 0.002
			if rate > 0.0 and vac < 0.02:
				rate *= clampf(vac / 0.02, 0.0, 1.0)
			var delta: float = g["pop"] * rate
			flow += delta
			_add_pop(g, delta, g["edu"])
	state["derived"]["migration"] = flow

static func _location_score(state: Dictionary, d: Dictionary, c: int, inc_now: Dictionary) -> float:
	var cls: String = Catalog.CLASSES[c]
	var w: Dictionary = Catalog.LOCATION_WEIGHTS[cls]
	var inc0: Dictionary = state["baseline"]["income_cls0"]
	var rent: float = d["rent"].get("residential", 1.0)
	var rent0: float = d["rent0"].get("residential", rent)
	var aff: float = M.safe_log((inc_now[cls] / maxf(inc0[cls], 1.0)) / maxf(rent / maxf(rent0, 0.01), 0.01))
	var s: float = w["afford"] * aff
	s += w["safety"] * (d["crime0"] - d["crime"]) / 100.0 * 3.0
	s += w["access"] * (d["access"] - d["access0"]) * 3.0
	s += w["amenity"] * M.safe_log(d["amenity"] / maxf(d["amenity0"], 0.01))
	s += w["env"] * (d["poll0"] - d["pollution"]) * 2.0
	s += w["jobs"] * (_class_stat(d, c, "u0") - _class_stat(d, c, "unemp")) * 5.0
	return s

static func _internal_migration(state: Dictionary) -> void:
	var inc_now = _class_income(state)
	var districts: Array = state["districts"]
	for c in 3:
		var total = 0.0
		var weights = []
		var wsum = 0.0
		var pops = []
		for d in districts:
			var p = 0.0
			for a in 3:
				p += group(d, c, a)["pop"]
			pops.append(p)
			total += p
			var cap_ratio: float = d["cap"].get("res", 1.0) / maxf(d["cap0"].get("res", 1.0), 1.0)
			var wt: float = d["class_pop0"][c] * cap_ratio * exp(clampf(3.0 * _location_score(state, d, c, inc_now), -6.0, 6.0))
			weights.append(wt)
			wsum += wt
		if wsum <= 0.0 or total <= 0.0:
			continue
		var edu_city = 0.0
		for d in districts:
			for a in 3:
				var g = group(d, c, a)
				edu_city += g["edu"] * g["pop"]
		edu_city /= total
		for i in districts.size():
			var desired: float = total * weights[i] / wsum
			var delta: float = 0.004 * (desired - pops[i])
			if absf(delta) < 1.0:
				continue
			var d: Dictionary = districts[i]
			for a in 3:
				var g = group(d, c, a)
				var share: float = g["pop"] / maxf(pops[i], 1.0) if pops[i] > 1.0 else [0.4, 0.45, 0.15][a]
				_add_pop(g, delta * share, edu_city)
			if delta < 0.0 and c == 0:
				d["displaced"] += -delta

static func _housing_pressure(state: Dictionary) -> void:
	var districts: Array = state["districts"]
	var overflow = 0.0
	for d in districts:
		var pop = 0.0
		for g in d["groups"]:
			pop += g["pop"]
		var cap: float = d["cap"].get("res", pop)
		if pop > cap * 1.03:
			var excess: float = (pop - cap * 1.03) * 0.25
			for g in d["groups"]:
				_add_pop(g, -excess * g["pop"] / pop, 0.0)
			overflow += excess
			d["displaced"] += excess
			state["stats"]["displaced_total"] += excess
	if overflow <= 0.0:
		return
	var room = []
	var room_total = 0.0
	for d in districts:
		var pop = 0.0
		for g in d["groups"]:
			pop += g["pop"]
		var r: float = maxf(0.0, d["cap"].get("res", pop) * 0.98 - pop)
		room.append(r)
		room_total += r
	var placed = minf(overflow * 0.8, room_total)
	for i in districts.size():
		if room[i] <= 0.0 or room_total <= 0.0:
			continue
		var d: Dictionary = districts[i]
		var add: float = placed * room[i] / room_total
		var pop = 0.0
		for g in d["groups"]:
			pop += g["pop"]
		for g in d["groups"]:
			_add_pop(g, add * g["pop"] / maxf(pop, 1.0), g["edu"])

static func _education(state: Dictionary) -> void:
	var ed: Dictionary = state["services"]["education"]
	var q: float = ed["quality"]
	var q0: float = ed["quality0"]
	for d in state["districts"]:
		for g in d["groups"]:
			var cov: float = ed["coverage"][g["cls"]] / maxf(ed["coverage0"][g["cls"]], 0.05)
			var target: float = g["edu0"] * pow(maxf(q * cov * (1.0 + d["mods"]["edu"]) / q0, 0.05), 0.7)
			var rate = 0.004 if g["age"] == "joven" else (0.0015 if g["age"] == "adulto" else 0.0003)
			g["edu"] = clampf(M.approach(g["edu"], clampf(target, 0.05, 0.98), rate), 0.03, 0.98)

static func _ideology(state: Dictionary) -> void:
	var econ: Dictionary = state["economy"]
	var mayor: Dictionary = state["mayor"]
	var pol: Dictionary = state["politics"]
	var ineq: float = econ["inequality"] - econ["inequality0"]
	var taxes: Dictionary = state["policy"]["taxes"]
	var taxes0: Dictionary = state["policy"]["taxes0"]
	var tax_burden: float = (taxes["property"] / taxes0["property"] + taxes["commercial"] / taxes0["commercial"]) * 0.5 - 1.0
	var disorder: float = pol["protests"].size() * 0.05
	for d in state["districts"]:
		for g in d["groups"]:
			var te: float = g["base_econ"] - 1.2 * (g["unemp"] - g["u0"]) - 0.6 * ineq + 0.5 * econ["shortage"] - 0.18 * mayor["econ_rep"]
			if g["cls"] == "alta":
				te += 0.3 * tax_burden
			var ts: float = g["base_social"] + 0.012 * (d["crime"] - d["crime0"]) + disorder - 0.15 * mayor["social_rep"]
			ts -= pol["repression"] * (0.5 if g["age"] == "joven" else 0.25)
			g["econ"] = clampf(M.approach(g["econ"], clampf(te, -1.0, 1.0), 0.015), -1.0, 1.0)
			g["social"] = clampf(M.approach(g["social"], clampf(ts, -1.0, 1.0), 0.015), -1.0, 1.0)
