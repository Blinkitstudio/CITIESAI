extends RefCounted
## Ministerios y servicios públicos, y condiciones urbanas por distrito
## (infraestructura, delito, contaminación, salud, amenidades).
## Calidad de cada servicio = f(presupuesto real per cápita, participación
## privada, corrupción, huelgas). Calibrado para que el estado inicial sea un
## equilibrio: sin decisiones del jugador la ciudad sólo cambia por shocks.

const Catalog = preload("res://simulation/data/catalog.gd")
const M = preload("res://simulation/core/sim_math.gd")

static func total_pop(state: Dictionary) -> float:
	var p = 0.0
	for d in state["districts"]:
		p += d["population"]
	return p

static func _efficiency(state: Dictionary, s: Dictionary) -> float:
	var pol: Dictionary = state["politics"]
	var planned = float(Catalog.ECONOMIC_MODELS[state["policy"]["economic_model"]]["planned"])
	return maxf(0.3, 1.0 + 0.15 * (s["private_share"] - s["private0"])
		- 0.25 * (pol["corruption"] - state["baseline"].get("corruption0", pol["corruption"])) / 100.0
		+ 0.1 * (state["policy"]["transparency"] - 0.5) - 0.12 * planned)

static func _coverage(state: Dictionary, s: Dictionary) -> Dictionary:
	var cov = {}
	var social_tariff: bool = state["policy"]["social_tariff"]
	for c in Catalog.CLASSES:
		var pen: float = Catalog.PRIVATE_COVERAGE_PENALTY[c] * (0.5 if social_tariff else 1.0)
		cov[c] = clampf(1.0 - s["private_share"] * pen, 0.2, 1.0)
	return cov

static func init(state: Dictionary) -> void:
	state["baseline"]["pop"] = total_pop(state)
	state["baseline"]["corruption0"] = state["politics"]["corruption"]
	for m in state["services"]:
		var s: Dictionary = state["services"][m]
		s["k"] = -log(1.0 - s["quality0"]) / _efficiency(state, s)
		s["coverage"] = _coverage(state, s)
		s["coverage0"] = s["coverage"].duplicate()
	# Emisiones industriales base por distrito, para normalizar la contaminación.
	var max_em = 1e-6
	for d in state["districts"]:
		d["emission"] = _emission(d)
		max_em = maxf(max_em, d["emission"] / maxf(d["population"], 1.0))
	for d in state["districts"]:
		d["emission0"] = maxf(d["emission"], 1e-6)
		var ind_norm: float = (d["emission"] / maxf(d["population"], 1.0)) / max_em
		var dens = 0.0
		for lot in d["lots"]:
			dens += lot["floors"]
		dens /= maxf(1.0, d["lots"].size() * 12.0)
		d["pollution"] = clampf(0.12 + 0.45 * ind_norm + 0.25 * dens, 0.05, 0.9)
		d["poll0"] = d["pollution"]
		d["cond0"] = _avg_condition(d)
		d["abandoned0"] = _abandoned_share(d)
		d["youth_u0"] = state["economy"]["u0"] * 1.8
		d["health_index"] = clampf(0.25 + 0.6 * state["services"]["health"]["quality"] - 0.15 * d["pollution"], 0.05, 0.95)
		d["health0"] = d["health_index"]
		d["amenity"] = 1.0
		d["amenity0"] = 1.0

static func _emission(d: Dictionary) -> float:
	var em = 0.0
	for lot in d["lots"]:
		if lot["abandoned"] >= 0 or lot["project"] >= 0:
			continue
		var b: Dictionary = Catalog.BUILDINGS[lot["type"]]
		var sector: String = b["sector"]
		var occ: float = d["occ"].get(sector, 0.9) if sector != "" else 1.0
		em += float(b["pollution"]) * lot["floors"] * occ
	return em * d["job_scale"]

static func _avg_condition(d: Dictionary) -> float:
	var s = 0.0
	var n = 0
	for lot in d["lots"]:
		if lot["type"] != "vacant":
			s += lot["cond"]
			n += 1
	return s / n if n > 0 else 60.0

static func _abandoned_share(d: Dictionary) -> float:
	var a = 0
	for lot in d["lots"]:
		if lot["abandoned"] >= 0:
			a += 1
	return float(a) / maxf(1.0, d["lots"].size())

static func update(state: Dictionary) -> void:
	var pi: float = state["economy"]["price_index"]
	var pop_ratio: float = state["baseline"]["pop"] / maxf(total_pop(state), 1.0)
	var mods: Dictionary = state["derived"].get("event_mods", {})
	for m in state["services"]:
		var s: Dictionary = state["services"][m]
		var r: float = (s["budget"] / pi) / maxf(s["budget0"], 1e-6) * pop_ratio
		var r_total = maxf(0.0, r + 0.6 * (s["private_share"] - s["private0"]))
		var qt = 1.0 - exp(-s["k"] * r_total * _efficiency(state, s))
		if s["strike"] > 0:
			qt *= 0.45
		qt += float(mods.get("q_" + m, 0.0))
		s["quality"] = clampf(M.approach(s["quality"], clampf(qt, 0.02, 0.98), 0.06), 0.02, 0.98)
		s["coverage"] = _coverage(state, s)
		M.push_hist(s["real_hist"], s["budget"] / pi, 13)
	update_districts(state)

static func q(state: Dictionary, m: String) -> float:
	return state["services"][m]["quality"]

static func q0(state: Dictionary, m: String) -> float:
	return state["services"][m]["quality0"]

static func cov_avg(state: Dictionary, m: String, d: Dictionary) -> float:
	var cov: Dictionary = state["services"][m]["coverage"]
	var s = 0.0
	var w = 0.0
	for g in d["groups"]:
		s += cov[g["cls"]] * g["pop"]
		w += g["pop"]
	return s / w if w > 0.0 else 1.0

static func update_districts(state: Dictionary) -> void:
	var pol: Dictionary = state["policy"]
	var econ: Dictionary = state["economy"]
	var mods_ev: Dictionary = state["derived"].get("event_mods", {})
	var police_cfg: Dictionary = Catalog.POLICE_APPROACHES[pol["police_approach"]]
	var env_factor: float = 1.0 - 0.8 * (pol["env_regulation"] - 0.5)
	var ineq_rel = M.rel(econ["inequality"], econ["inequality0"], 0.6) if econ["inequality0"] > 0.0 else 1.0
	for d in state["districts"]:
		var dm: Dictionary = d["mods"]
		for key in dm:
			if key != "flood":
				dm[key] *= 0.997
		# Infraestructura: tiende a un objetivo que depende del ministerio.
		var infra_t: float = d["infra0"] * M.rel(q(state, "infrastructure"), q0(state, "infrastructure"), 0.8) + dm["infra"]
		d["infra"] = clampf(M.approach(d["infra"], clampf(infra_t, 0.05, 1.0), 0.02), 0.03, 1.0)
		# Contaminación: industria + tránsito, mitigada por regulación y servicios.
		d["emission"] = _emission(d)
		var p_ind = M.rel(d["emission"], d["emission0"]) * env_factor
		var p_tr = M.rel(d["traffic"], d["traffic0"]) if d["traffic0"] > 0.0 else 1.0
		var p_t: float = d["poll0"] * (0.5 * p_ind + 0.4 * p_tr + 0.1)
		p_t *= M.rel(q0(state, "environment"), q(state, "environment"), 0.4) * M.rel(q0(state, "waste"), q(state, "waste"), 0.3)
		p_t -= dm["green"] * 0.6
		d["pollution"] = clampf(M.approach(d["pollution"], clampf(p_t, 0.02, 1.0), 0.08), 0.02, 1.0)
		# Delito: desempleo juvenil, desigualdad, abandono, policía y política social.
		var youth_u = 0.0
		var youth_pop = 0.0
		for g in d["groups"]:
			if g["age"] == "joven":
				youth_u += g["unemp"] * g["pop"]
				youth_pop += g["pop"]
		youth_u = youth_u / maxf(youth_pop, 1.0)
		var police = q(state, "security") * cov_avg(state, "security", d) * (1.0 + dm["police"]) * (1.0 + 0.15 * (float(police_cfg["speed"]) - 1.0))
		var police0 = q0(state, "security") * 1.0
		var f = M.rel(youth_u, d["youth_u0"], 0.45) * ineq_rel
		f *= M.rel(police0, police, 0.6) * M.rel(q0(state, "social"), q(state, "social") * (1.0 + dm["social"]), 0.25)
		f *= M.rel(q0(state, "justice"), q(state, "justice"), 0.2)
		f *= 1.0 + 2.0 * (_abandoned_share(d) - d["abandoned0"]) + 0.3 * (1.0 - d["infra"] / d["infra0"])
		f *= M.rel(d["education"], d["edu_start"] if d.has("edu_start") else d["education"], -0.5)
		f *= 1.0 + 0.04 * d["protest"]
		var crime_t: float = d["crime0"] * f + float(mods_ev.get("crime_add", 0.0)) + float(mods_ev.get("crime_add_%d" % d["id"], 0.0))
		d["crime"] = clampf(M.approach(d["crime"], clampf(crime_t, 2.0, 98.0), 0.05 * float(police_cfg["speed"])), 1.0, 99.0)
		# Salud.
		var hq = q(state, "health") * cov_avg(state, "health", d) * (1.0 + dm["health"])
		var hq0 = q0(state, "health")
		var h_t: float = d["health0"] * M.rel(hq, hq0, 0.6) * M.rel(q(state, "water"), q0(state, "water"), 0.2) * (1.0 - 0.4 * (d["pollution"] - d["poll0"]))
		h_t -= float(mods_ev.get("health_shock", 0.0))
		d["health_index"] = clampf(M.approach(d["health_index"], clampf(h_t, 0.02, 0.98), 0.1), 0.02, 0.98)
		# Amenidades urbanas.
		var amen = M.rel(q(state, "culture"), q0(state, "culture"), 0.3) * M.rel(q(state, "environment"), q0(state, "environment"), 0.2)
		amen *= (1.0 + dm["green"] + dm["culture"]) * (1.0 - 0.3 * (d["pollution"] - d["poll0"])) * M.rel(_avg_condition(d), d["cond0"], 0.3)
		amen *= M.rel(q(state, "waste"), q0(state, "waste"), 0.2)
		d["amenity"] = clampf(amen, 0.2, 3.0)
