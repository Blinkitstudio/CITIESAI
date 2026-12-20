extends RefCounted
## Economía urbana: contexto macro (nacional/global), inflación local,
## salarios, mercado laboral, márgenes y ocupación de los sectores privados,
## quiebras, producto bruto, exportaciones e importaciones, confianza.
## Todo se mide relativo al equilibrio inicial calibrado.

const Catalog = preload("res://simulation/data/catalog.gd")
const M = preload("res://simulation/core/sim_math.gd")

static func planned(state: Dictionary) -> float:
	return float(Catalog.ECONOMIC_MODELS[state["policy"]["economic_model"]]["planned"])

## Primera pasada: empleo inicial (lo necesita el transporte).
static func init(state: Dictionary) -> void:
	_labor(state, true)

## Segunda pasada, después del transporte: fija las líneas de base.
static func post_init(state: Dictionary) -> void:
	var econ: Dictionary = state["economy"]
	_labor(state, true)
	econ["u0"] = econ["unemployment"]
	for d in state["districts"]:
		var yu = 0.0
		var yp = 0.0
		for g in d["groups"]:
			g["u0"] = g["unemp"]
			if g["age"] == "joven":
				yu += g["unemp"] * g["pop"]
				yp += g["pop"]
		d["youth_u0"] = yu / maxf(yp, 1.0)
	# El empleo de la construcción de base ya está dentro de la calibración de
	# los sectores; sólo cuentan las obras que se sumen.
	econ["construction_jobs0"] = 0.0
	econ["construction_jobs"] = 0.0
	econ["tourism0"] = _tourism_raw(state)
	econ["tourism"] = 1.0
	econ["hotel_cap0"] = maxf(_sector_cap(state, "tourism"), 1.0)
	econ["safety0"] = _city_safety(state)
	econ["edu0"] = _city_edu(state)
	econ["access0"] = _city_access(state)
	_output(state)
	econ["gdp0"] = econ["gdp"]

static func _sector_cap(state: Dictionary, sector: String) -> float:
	var c = 0.0
	for d in state["districts"]:
		c += d["cap"].get(sector, 0.0)
	return c

static func _city_safety(state: Dictionary) -> float:
	var s = 0.0
	var p = 0.0
	for d in state["districts"]:
		s += (100.0 - d["crime"]) * d["population"]
		p += d["population"]
	return s / maxf(p, 1.0)

static func _city_edu(state: Dictionary) -> float:
	var s = 0.0
	var p = 0.0
	for d in state["districts"]:
		for g in d["groups"]:
			s += g["edu"] * g["pop"]
			p += g["pop"]
	return s / maxf(p, 1.0)

static func _city_access(state: Dictionary) -> float:
	var s = 0.0
	var p = 0.0
	for d in state["districts"]:
		s += d["access"] * d["population"]
		p += d["population"]
	return s / maxf(p, 1.0)

static func _tourism_raw(state: Dictionary) -> float:
	var nat: Dictionary = state["economy"]["national"]
	var t: float = state["city"]["tourism_base"]
	t *= pow(state["services"]["tourism"]["quality"], 0.4) * pow(state["services"]["culture"]["quality"], 0.3)
	t *= pow(maxf(_city_safety(state), 1.0) / 60.0, 0.6) * pow(nat["exchange"], 0.8)
	return t

static func update(state: Dictionary, rng: RandomNumberGenerator) -> void:
	_macro(state, rng)
	_labor(state, false)
	_sectors(state, rng)
	_output(state)

static func _macro(state: Dictionary, rng: RandomNumberGenerator) -> void:
	var econ: Dictionary = state["economy"]
	var nat: Dictionary = econ["national"]
	var mods: Dictionary = state["derived"].get("event_mods", {})
	var vol: float = nat["volatility"]
	nat["growth"] = clampf(nat["growth"] + 0.06 * (nat["growth_base"] - nat["growth"]) + rng.randfn(0.0, 0.0025 * vol) + nat["shock"] * 0.1, -0.15, 0.12)
	nat["shock"] *= 0.9
	nat["inflation"] = clampf(nat["inflation"] + 0.05 * (nat["inflation_base"] - nat["inflation"]) + rng.randfn(0.0, 0.002 * vol), -0.03, 3.0)
	var rate_t: float = maxf(0.005, nat["interest_base"] + 1.1 * (nat["inflation"] - nat["inflation_base"]) + float(mods.get("rate_shock", 0.0)))
	nat["interest"] = M.approach(nat["interest"], rate_t, 0.15)
	nat["export_demand"] = clampf(M.approach(nat["export_demand"], 1.0 + float(mods.get("export", 0.0)), 0.05) + rng.randfn(0.0, 0.01 * vol), 0.4, 1.8)
	nat["exchange"] = clampf(M.approach(nat["exchange"], 1.0, 0.04) + rng.randfn(0.0, 0.012 * vol), 0.5, 1.8)
	# Inflación local.
	var pl = planned(state)
	var controlled: bool = state["policy"]["price_controls"] or pl > 0.0
	var heat: float = (econ["u0"] - econ["unemployment"]) * 0.25 / 12.0
	var pim: float = nat["inflation"] / 12.0 + heat + float(mods.get("inflation", 0.0)) / 12.0
	if controlled:
		pim *= 0.6
		var target_short: float = 0.4 * pl + (0.25 if state["policy"]["price_controls"] else 0.0)
		econ["shortage"] = M.approach(econ["shortage"], target_short, 0.05)
	else:
		econ["shortage"] = M.approach(econ["shortage"], 0.0, 0.1)
	econ["price_index"] *= 1.0 + pim
	econ["inflation_month"] = pim
	econ["inflation_annual"] = pow(1.0 + pim, 12.0) - 1.0
	# Salarios nominales: indexación parcial a la inflación del mes y, con
	# rezago, recuperación hacia el salario real "objetivo" (tendencia de
	# productividad, ajustada por la tensión del mercado laboral). Los
	# sindicatos fuertes indexan y recuperan más rápido.
	var unions: float = state["city"]["unions"]
	var idx = 0.75 + 0.2 * unions
	econ["trend"] = float(econ.get("trend", 1.0)) * (1.0 + nat["growth_base"] / 12.0 * 0.5)
	var tight: float = clampf((econ["u0"] - econ["unemployment"]) / maxf(econ["u0"], 0.02), -1.0, 1.0)
	var target_rw: float = econ["trend"] * econ["productivity"] * (1.0 + 0.06 * tight) * (1.0 + (nat["growth"] - nat["growth_base"]))
	var catch_up: float = (0.015 + 0.02 * unions) * (target_rw / maxf(econ["real_wage"], 0.1) - 1.0)
	var wg: float = pim * idx + catch_up
	econ["wage_index"] *= 1.0 + wg
	econ["real_wage"] = econ["wage_index"] / econ["price_index"]
	# Productividad.
	var sk: float = _city_edu(state) / maxf(econ["edu0"], 0.01)
	var prod_t: float = (1.0 - 0.22 * pl + 0.08 * state["policy"]["incentive_reform"]) * pow(sk, 0.3) * M.rel(_city_access(state), econ["access0"], 0.2)
	econ["productivity"] = M.approach(econ["productivity"], prod_t, 0.01)
	# Turismo.
	var t_raw = _tourism_raw(state) * M.rel(maxf(_sector_cap(state, "tourism"), 1.0), econ["hotel_cap0"], 0.3)
	econ["tourism"] = M.approach(econ["tourism"], t_raw / econ["tourism0"] * (1.0 + float(mods.get("tourism", 0.0))), 0.2)
	# Confianza empresarial (percepción de riesgo, no ideología).
	var pol: Dictionary = state["politics"]
	var taxes: Dictionary = state["policy"]["taxes"]
	var taxes0: Dictionary = state["policy"]["taxes0"]
	var tax_ratio = (taxes["property"] / taxes0["property"] + taxes["commercial"] / taxes0["commercial"] + taxes["industrial"] / taxes0["industrial"]) / 3.0
	var conf_t: float = 0.6 + 2.0 * (nat["growth"] - nat["growth_base"]) - 0.5 * (tax_ratio - 1.0) - 0.35 * pl
	conf_t -= 0.08 * state["policy"]["rent_control"] + 0.2 * (state["policy"]["business_regulation"] - 0.5)
	conf_t -= pol["institutional_crisis"] / 100.0 * 0.3 + pol["corruption"] / 100.0 * 0.15 + pol["protests"].size() * 0.015
	conf_t -= 0.2 if pol["regime"] == "dictadura" else 0.0
	conf_t += 0.004 * (_city_safety(state) - econ["safety0"]) + 0.3 * (sk - 1.0)
	conf_t += float(mods.get("confidence", 0.0))
	econ["confidence"] = clampf(M.approach(econ["confidence"], clampf(conf_t, 0.0, 1.0), 0.1), 0.0, 1.0)

static func _public_jobs(state: Dictionary) -> float:
	var total = 0.0
	var pi: float = state["economy"]["price_index"]
	for m in state["services"]:
		var s: Dictionary = state["services"][m]
		total += s["budget"] / pi * (0.4 if s["strike"] > 0 else 1.0)
	return total * 0.5 * 1e6 / (float(state["city"]["wages"]["media"]) * 1.15)

static func _labor(state: Dictionary, initializing: bool) -> void:
	var econ: Dictionary = state["economy"]
	var lf = 0.0
	var private_emp = 0.0
	for d in state["districts"]:
		var lab = 0.0
		for g in d["groups"]:
			lab += g["pop"] * Catalog.PARTICIPATION[g["age"]]
		d["labor"] = lab
		lf += lab
		var emp = 0.0
		for s in Catalog.SECTORS:
			emp += d["cap"].get(s, 0.0) * d["occ"][s]
		d["jobs_private"] = emp
		private_emp += emp
	var public_jobs = _public_jobs(state)
	var cs: float = state["baseline"]["commuter_share"]
	var construction: float = econ["construction_jobs"] - econ["construction_jobs0"]
	var j_local: float = private_emp * (1.0 - cs) + public_jobs + construction
	var u_raw = clampf(1.0 - j_local / maxf(lf, 1.0), 0.015, 0.7)
	var pl = planned(state)
	var u_eff = u_raw * (1.0 - 0.85 * pl)
	econ["guaranteed_jobs"] = (u_raw - u_eff) * lf
	econ["guaranteed_jobs_cost"] = econ["guaranteed_jobs"] * float(state["city"]["wages"]["baja"]) * econ["wage_index"] * 0.8 / 1e6
	econ["unemployment"] = u_raw if initializing else M.approach(econ["unemployment"], u_eff, 0.35)
	econ["labor_force"] = lf
	econ["public_jobs"] = public_jobs
	econ["jobs"] = j_local
	# Distribución del desempleo entre grupos: educación, acceso y clase.
	var weights = []
	var wsum = 0.0
	var cls_f = {"baja": 1.25, "media": 0.9, "alta": 0.6}
	var age_f = {"joven": 1.6, "adulto": 0.85, "mayor": 0.6}
	for d in state["districts"]:
		for g in d["groups"]:
			var f: float = exp(-2.2 * (g["edu"] - 0.6)) * (1.0 + 0.9 * (d["access0"] - d["access"])) * cls_f[g["cls"]] * age_f[g["age"]]
			f = maxf(f, 0.05)
			weights.append(f)
			wsum += f * g["pop"] * Catalog.PARTICIPATION[g["age"]]
	var k: float = econ["unemployment"] * lf / maxf(wsum, 1e-6)
	var idx = 0
	var pop_total = 0.0
	for d in state["districts"]:
		var du = 0.0
		for g in d["groups"]:
			g["unemp"] = clampf(k * weights[idx], 0.004, 0.85)
			du += g["unemp"] * g["pop"] * Catalog.PARTICIPATION[g["age"]]
			idx += 1
		d["unemployment"] = du / maxf(d["labor"], 1.0)
		pop_total += d["population"]
	for d in state["districts"]:
		d["jobs_total"] = d["jobs_private"] + public_jobs * d["population"] / maxf(pop_total, 1.0)

static func _sectors(state: Dictionary, rng: RandomNumberGenerator) -> void:
	var econ: Dictionary = state["economy"]
	var nat: Dictionary = econ["national"]
	var pol: Dictionary = state["policy"]
	var mods: Dictionary = state["derived"].get("event_mods", {})
	var taxes: Dictionary = pol["taxes"]
	var taxes0: Dictionary = pol["taxes0"]
	var trend: float = float(econ.get("trend", 1.0))
	var cp: float = econ["consumer_power"] / trend
	var tt: float = econ["tourism"]
	var x: float = nat["export_demand"] * pow(nat["exchange"], 0.5) * (1.0 + pol["export_bonus"])
	var w: float = econ["real_wage"] / trend
	var sk: float = _city_edu(state) / maxf(econ["edu0"], 0.01)
	var g_nat: float = nat["growth"] - nat["growth_base"]
	var d_com: float = taxes["commercial"] - taxes0["commercial"]
	var d_ind: float = taxes["industrial"] - taxes0["industrial"]
	var d_prop: float = taxes["property"] - taxes0["property"]
	var reg: float = pol["business_regulation"] - 0.5
	var env: float = pol["env_regulation"] - 0.5
	var sv: Dictionary = state["services"]
	var r_ind: float = sv["industry"]["quality"] / sv["industry"]["quality0"]
	var r_com: float = sv["commerce"]["quality"] / sv["commerce"]["quality0"]
	var energy: float = sv["energy"]["quality"] - sv["energy"]["quality0"]
	var water: float = sv["water"]["quality"] - sv["water"]["quality0"]
	var pl = planned(state)
	# Oferta laboral: por debajo del desempleo de base cuesta cada vez más
	# contratar; con desempleo friccional (~1,5%) ya no se puede crecer.
	var labor_avail: float = clampf((econ["unemployment"] - 0.015) / maxf(econ["u0"] - 0.015, 0.01), 0.0, 1.0)
	var shortage: float = econ["shortage"]
	var general: float = float(mods.get("margin_all", 0.0))
	# Competencia: si la oferta de un sector crece más rápido que su demanda,
	# los márgenes caen para todos (y los inversores dejan de construir).
	var pop_r: float = state["derived"].get("population", 1.0) / maxf(state["baseline"].get("pop0", 1.0), 1.0)
	# Elasticidades < 1 para que el multiplicador del consumo local sea estable
	# (los desocupados siguen consumiendo con transferencias y ahorro).
	var cpe: float = maxf(cp, 0.1)
	var demand_idx = {
		"commerce": pop_r * pow(cpe, 0.5) * (0.85 + 0.15 * tt),
		"services": pop_r * pow(cpe, 0.25) * (1.0 + g_nat * 3.0) * (0.8 + 0.2 * sk),
		"industry": x,
		"logistics": 0.5 * x + 0.5 * pop_r * pow(cpe, 0.5),
		"tourism": tt,
	}

	var glut = {}
	var fill = {}
	for s in Catalog.SECTORS:
		var c = 0.0
		var c0 = 0.0
		for d in state["districts"]:
			c += d["cap"].get(s, 0.0)
			c0 += d["cap0"].get(s, 0.0)
		var supply: float = c / maxf(c0, 1.0) if c0 > 0.0 else 1.0
		# La demanda (no los metros cuadrados) determina cuántos puestos hay:
		# si sobra oferta, la ocupación cae para todos.
		fill[s] = 0.9 * maxf(demand_idx[s], 0.1) / maxf(supply, 0.1)
		glut[s] = 0.1 * (supply / maxf(demand_idx[s], 0.1) - 1.0)
	var bankrupt = 0.0
	for d in state["districts"]:
		var acc: float = d["access"] - d["access0"]
		var lv_real: float = d["lv"] / maxf(d["lv0"] * econ["price_index"], 1.0)
		var crime: float = d["crime"] - d["crime0"]
		var cong: float = d["congestion"] - d["cong0"]
		var dm: Dictionary = d["mods"]
		var protest: float = 0.02 * d["protest"]
		d["bankruptcies"] = 0.0
		for s in Catalog.SECTORS:
			var m = 0.06
			match s:
				"commerce":
					m += 0.05 * (cp - 1.0) + 0.10 * acc + 0.05 * (tt - 1.0) * d["tourism"] + 0.024 * (r_com - 1.0)
					m -= 0.9 * d_com + 0.12 * (w - 1.0) + 0.04 * (lv_real - 1.0) + 0.0006 * crime + 0.02 * cong + 0.1 * shortage + 0.04 * reg
				"services":
					m += 0.10 * (sk - 1.0) + 0.12 * acc + 0.06 * g_nat * 10.0 + 0.02 * (cp - 1.0) + 0.02 * (r_com - 1.0)
					m -= 0.9 * d_com + 0.12 * (w - 1.0) + 0.03 * (lv_real - 1.0) + 0.0005 * crime + 0.04 * reg
				"industry":
					m += 0.16 * (x - 1.0) + 0.06 * energy + 0.04 * water + 0.03 * (r_ind - 1.0) + dm["industry_zone"]
					m -= 1.0 * d_ind + 0.08 * (w - 1.0) + 0.06 * env + 0.02 * cong + 0.02 * (lv_real - 1.0) + 0.02 * reg
				"logistics":
					m += 0.08 * (x - 1.0) + 0.08 * (cp - 1.0) + 0.10 * acc + 0.5 * dm["industry_zone"]
					m -= 0.8 * d_ind + 0.04 * cong + 0.04 * (w - 1.0) + 0.02 * reg
				"tourism":
					m += 0.22 * (tt - 1.0) + 0.05 * acc
					m -= 0.8 * d_com + 0.0006 * crime + 0.04 * (w - 1.0) + 0.02 * reg
			m -= 0.6 * d_prop + protest + glut[s]
			m += general + float(mods.get("margin_" + s, 0.0)) + rng.randfn(0.0, 0.004)
			d["margin"][s] = m
			# La ocupación tiende a un nivel que depende del margen: con margen
			# normal (6%) se mantiene en 90%; márgenes negativos cierran firmas.
			# Es una respuesta en nivel (no acumulativa) para que la economía no
			# se dispare por sí sola; el crecimiento de largo plazo llega por
			# nueva capacidad construida por inversores o por el Estado.
			var occ: float = d["occ"][s]
			var occ_t: float = clampf(fill[s] + 1.6 * (m - 0.06), 0.15, 0.985)
			if m < 0.0:
				occ_t -= 0.1
			if occ_t > occ:
				occ_t = occ + (occ_t - occ) * labor_avail
			var delta: float = 0.06 * (occ_t - occ)
			delta = delta * (1.0 - pl) + pl * 0.05 * (0.92 - occ)
			var new_occ = clampf(occ + delta, 0.1, 0.99)
			if new_occ < occ:
				var closed: float = (occ - new_occ) * d["cap"].get(s, 0.0) / Catalog.JOBS_PER_FIRM[s]
				d["bankruptcies"] += closed
				bankrupt += closed
			d["occ"][s] = new_occ
	econ["bankruptcies_month"] = bankrupt
	# Ocupación sectorial de toda la ciudad (la usan los inversores).
	var socc = {}
	var scap = {}
	for s in Catalog.SECTORS:
		var c = 0.0
		var j = 0.0
		for d in state["districts"]:
			c += d["cap"].get(s, 0.0)
			j += d["cap"].get(s, 0.0) * d["occ"][s]
		scap[s] = c
		socc[s] = j / c if c > 0.0 else 0.9
	state["derived"]["sector_occ"] = socc
	state["derived"]["sector_cap"] = scap
	state["stats"]["bankruptcies_total"] += bankrupt

static func _output(state: Dictionary) -> void:
	var econ: Dictionary = state["economy"]
	var gdp = 0.0
	var exports = 0.0
	var wi: float = econ["wage_index"]
	for d in state["districts"]:
		for s in Catalog.SECTORS:
			var out: float = d["cap"].get(s, 0.0) * d["occ"][s] * Catalog.OUTPUT_PER_WORKER[s] * econ["productivity"] * wi / 1e6
			gdp += out
			exports += out * Catalog.EXPORT_SHARE[s] * (econ["tourism"] if s == "tourism" else 1.0)
	gdp += econ["public_jobs"] * float(state["city"]["wages"]["media"]) * 1.15 * wi / 1e6
	econ["gdp"] = gdp
	econ["exports"] = exports
	var consumption: float = state["derived"].get("consumption", gdp * 0.55)
	econ["imports"] = consumption * 0.35
	econ["trade_balance"] = exports - econ["imports"]
