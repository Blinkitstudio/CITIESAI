extends RefCounted
## Acciones del intendente. submit() decide si una acción se ejecuta ya
## (facultad ejecutiva / decreto) o se envía al Concejo como proyecto de ley.
## execute() aplica la acción. resolve_decision() resuelve decisiones de
## eventos, protestas, huelgas y ofertas de soborno.
## Todas las acciones son Dictionaries: {"type": "...", ...parámetros}.

const Catalog = preload("res://simulation/data/catalog.gd")
const M = preload("res://simulation/core/sim_math.gd")
const Transport = preload("res://simulation/systems/transport_system.gd")
const Investors = preload("res://simulation/systems/investor_system.gd")
const Elections = preload("res://simulation/systems/election_system.gd")
const Budget = preload("res://simulation/systems/budget_system.gd")

static func ok(msg: String, extra: Dictionary = {}) -> Dictionary:
	var r = {"ok": true, "message": msg}
	r.merge(extra)
	return r

static func fail(msg: String) -> Dictionary:
	return {"ok": false, "message": msg}

static func needs_law(state: Dictionary, action: Dictionary) -> bool:
	var t: String = action.get("type", "")
	if state["options"]["institutions"] == "simplificado" or state["politics"]["regime"] != "democracia":
		return false
	if t == "build_transport" and str(action.get("mode", "bus")) in ["subway", "train"]:
		return true
	if t == "borrow" and float(action.get("amount", 0.0)) > Budget.debt_room(state):
		return true
	return t in Catalog.LAW_ACTIONS

static func submit(state: Dictionary, action: Dictionary, rng: RandomNumberGenerator) -> Dictionary:
	if state["game_over"] != "" and state["options"]["game_over_stops"]:
		return fail("La partida terminó: " + state["game_over"])
	var v = validate(state, action)
	if not v["ok"]:
		return v
	if needs_law(state, action):
		var a = action.duplicate(true)
		if a["type"] == "build_transport":
			a["type"] = "build_rail"
		if a["type"] == "borrow":
			a["type"] = "approve_debt"
		var pol: Dictionary = state["politics"]
		var id: int = pol["next_bill_id"]
		pol["next_bill_id"] += 1
		var bill = {"id": id, "title": law_title(a), "action": a, "direction": law_direction(state, a),
			"supermajority": a["type"] in Catalog.SUPERMAJORITY_ACTIONS, "status": "pendiente", "proposed": state["month"],
			"concessions": {}, "votes_for": 0.0}
		pol["bills"].append(bill)
		state["signals"].append({"type": "bill_proposed", "bill": bill.duplicate(true)})
		return ok("Proyecto enviado al %s: %s. Se vota el mes próximo." % [pol["council"]["name"], bill["title"]], {"pending": true, "bill_id": id})
	return execute(state, action, rng)

static func validate(state: Dictionary, a: Dictionary) -> Dictionary:
	var t: String = a.get("type", "")
	match t:
		"set_tax":
			if not state["policy"]["taxes"].has(str(a.get("tax", ""))):
				return fail("Impuesto desconocido")
		"set_ministry_budget", "set_privatization":
			if not state["services"].has(str(a.get("ministry", ""))):
				return fail("Ministerio desconocido")
			if t == "set_ministry_budget" and state["budget"]["frozen_months"] > 0:
				var s: Dictionary = state["services"][a["ministry"]]
				if float(a.get("budget", 0.0)) > s["approved_budget"]:
					return fail("Presupuesto prorrogado: no se pueden aumentar partidas por %d meses" % state["budget"]["frozen_months"])
		"set_economic_model":
			if not Catalog.ECONOMIC_MODELS.has(str(a.get("model", ""))):
				return fail("Modelo económico desconocido")
		"public_work":
			if not Catalog.PUBLIC_WORKS.has(str(a.get("kind", ""))):
				return fail("Obra desconocida")
			if int(a.get("district", -1)) < 0 or int(a.get("district", -1)) >= state["districts"].size():
				return fail("Distrito inválido")
		"set_zoning":
			if int(a.get("district", -1)) < 0 or int(a.get("district", -1)) >= state["districts"].size():
				return fail("Distrito inválido")
		"build_transport":
			var stops: Array = a.get("stops", [])
			if stops.size() < 2:
				return fail("La línea necesita al menos dos paradas")
		"self_coup":
			if state["politics"]["regime"] == "dictadura":
				return fail("Ya gobernás sin Concejo")
		"restore_democracy":
			if state["politics"]["regime"] != "dictadura":
				return fail("No hay dictadura que levantar")
		"declare_emergency":
			if state["politics"]["regime"] != "democracia":
				return fail("Sólo desde la democracia")
		"":
			return fail("Acción sin tipo")
	return ok("")

static func law_title(a: Dictionary) -> String:
	match a["type"]:
		"set_tax":
			return "Impuesto %s al %.2f%%" % [a["tax"], float(a["rate"]) * 100.0]
		"set_privatization":
			return "Participación privada en %s: %d%%" % [Catalog.MINISTRIES.get(a["ministry"], a["ministry"]), int(float(a["share"]) * 100.0)]
		"set_economic_model":
			return "Modelo económico: %s" % Catalog.ECONOMIC_MODELS[a["model"]]["label"]
		"set_rent_control":
			return "Control de alquileres nivel %d" % int(a["level"])
		"set_zoning":
			return "Código urbanístico del distrito %d" % int(a["district"])
		"set_toll":
			return "Peaje urbano"
		"set_vacant_land_tax":
			return "Impuesto a terrenos ociosos"
		"set_business_regulation":
			return "Regulación comercial"
		"set_env_regulation":
			return "Regulación ambiental"
		"expropriate":
			return "Ley de expropiaciones"
		"term_limit_reform":
			return "Reforma de la reelección"
		"postpone_elections":
			return "Postergación de elecciones"
		"approve_debt":
			return "Endeudamiento por %.0f M" % float(a["amount"])
		"build_rail":
			return "Nueva línea de %s" % ("subte" if a.get("mode", "") == "subway" else "tren")
		"set_price_controls":
			return "Controles de precios"
	return str(a["type"])

## Dirección ideológica de una ley: [económica, social]. Negativo = hacia
## intervención estatal / libertades; positivo = mercado / autoridad.
static func law_direction(state: Dictionary, a: Dictionary) -> Array:
	var pol: Dictionary = state["policy"]
	match a["type"]:
		"set_tax":
			var cur: float = pol["taxes"][a["tax"]]
			return [clampf(-(float(a["rate"]) / maxf(cur, 1e-6) - 1.0) * 3.0, -1.0, 1.0), 0.0]
		"set_privatization":
			var cur: float = state["services"][a["ministry"]]["private_share"]
			return [clampf((float(a["share"]) - cur) * 2.0, -1.0, 1.0), 0.0]
		"set_economic_model":
			var cur: float = Catalog.ECONOMIC_MODELS[pol["economic_model"]]["econ"]
			return [clampf(float(Catalog.ECONOMIC_MODELS[a["model"]]["econ"]) - cur, -1.0, 1.0), 0.0]
		"set_rent_control":
			return [-0.5 * (int(a["level"]) - pol["rent_control"]), 0.0]
		"set_zoning":
			var d: Dictionary = state["districts"][int(a["district"])]
			return [0.3 * signf(float(a.get("max_floors", d["zoning"]["max_floors"])) - d["zoning"]["max_floors"]), 0.0]
		"set_toll":
			return [-0.2 * signf(float(a["value"]) - pol["toll"]), 0.0]
		"set_vacant_land_tax":
			return [-0.4 * signf(float(a["rate"]) - pol["vacant_land_tax"]), 0.0]
		"set_business_regulation":
			return [-(float(a["value"]) - pol["business_regulation"]) * 1.5, 0.0]
		"set_env_regulation":
			return [-(float(a["value"]) - pol["env_regulation"]) * 1.2, -0.1]
		"expropriate":
			return [-1.0, 0.3]
		"term_limit_reform":
			return [0.0, 0.6]
		"postpone_elections":
			return [0.0, 0.9]
		"approve_debt":
			return [-0.2, 0.0]
		"build_rail":
			return [-0.2, 0.0]
		"set_price_controls":
			return [-0.7 if a.get("enabled", true) else 0.5, 0.1]
	return [0.0, 0.0]

static func _set_private(state: Dictionary, m: String, share: float) -> void:
	var s: Dictionary = state["services"][m]
	var delta: float = clampf(share, 0.0, 1.0) - s["private_share"]
	s["budget"] = maxf(0.0, s["budget"] - 0.6 * delta * s["budget0"] * state["economy"]["price_index"])
	s["approved_budget"] = s["budget"]
	s["private_share"] = clampf(share, 0.0, 1.0)

static func execute(state: Dictionary, a: Dictionary, rng: RandomNumberGenerator) -> Dictionary:
	var pol: Dictionary = state["policy"]
	var politics: Dictionary = state["politics"]
	var budget: Dictionary = state["budget"]
	var pi: float = state["economy"]["price_index"]
	var scale: float = state["city"]["cost_scale"]
	match str(a.get("type", "")):
		"set_tax":
			var cap: float = 0.05 if a["tax"] == "property" else 0.2
			pol["taxes"][a["tax"]] = clampf(float(a["rate"]), 0.0, cap)
			return ok("Nueva alícuota de %s: %.2f%%" % [a["tax"], pol["taxes"][a["tax"]] * 100.0])
		"set_ministry_budget":
			state["services"][a["ministry"]]["budget"] = maxf(0.0, float(a["budget"]))
			return ok("Presupuesto de %s: %.1f M/mes" % [Catalog.MINISTRIES[a["ministry"]], float(a["budget"])])
		"set_privatization":
			_set_private(state, a["ministry"], float(a["share"]))
			return ok("Participación privada en %s: %d%%" % [Catalog.MINISTRIES[a["ministry"]], int(float(a["share"]) * 100.0)])
		"set_economic_model":
			return _economic_model(state, str(a["model"]))
		"set_rent_control":
			pol["rent_control"] = clampi(int(a["level"]), 0, 2)
			return ok("Control de alquileres nivel %d" % pol["rent_control"])
		"set_zoning":
			var d: Dictionary = state["districts"][int(a["district"])]
			d["zoning"]["max_floors"] = clampi(int(a.get("max_floors", d["zoning"]["max_floors"])), 1, 60)
			if a.has("industry"):
				d["zoning"]["industry"] = bool(a["industry"])
			return ok("Zonificación de %s: hasta %d pisos" % [d["name"], d["zoning"]["max_floors"]])
		"set_toll":
			pol["toll"] = maxf(0.0, float(a["value"]))
			return ok("Peaje urbano: %.2f" % pol["toll"])
		"set_fare":
			pol["fare"] = maxf(0.0, float(a["value"]))
			return ok("Tarifa del transporte: %.2f" % pol["fare"])
		"set_vacant_land_tax":
			pol["vacant_land_tax"] = clampf(float(a["rate"]), 0.0, 0.08)
			return ok("Impuesto a terrenos ociosos: %.1f%%" % (pol["vacant_land_tax"] * 100.0))
		"set_business_regulation":
			pol["business_regulation"] = clampf(float(a["value"]), 0.0, 1.0)
			return ok("Regulación comercial: %.2f" % pol["business_regulation"])
		"set_env_regulation":
			pol["env_regulation"] = clampf(float(a["value"]), 0.0, 1.0)
			return ok("Regulación ambiental: %.2f" % pol["env_regulation"])
		"set_police_approach":
			if not Catalog.POLICE_APPROACHES.has(str(a.get("approach", ""))):
				return fail("Enfoque desconocido")
			pol["police_approach"] = str(a["approach"])
			return ok("Enfoque policial: %s" % pol["police_approach"])
		"set_price_controls":
			pol["price_controls"] = bool(a.get("enabled", true))
			return ok("Controles de precios %s" % ("activados" if pol["price_controls"] else "levantados"))
		"set_social_tariff":
			pol["social_tariff"] = bool(a.get("enabled", true))
			return ok("Tarifa social %s" % ("activada" if pol["social_tariff"] else "desactivada"))
		"set_transparency":
			pol["transparency"] = clampf(float(a.get("value", 0.5)), 0.0, 1.0)
			return ok("Transparencia: %.2f" % pol["transparency"])
		"set_budget_indexation":
			pol["budget_indexation"] = bool(a.get("enabled", true))
			return ok("Indexación automática del presupuesto %s" % ("activada" if pol["budget_indexation"] else "desactivada"))
		"incentive_reform":
			if politics["political_capital"] < 10.0:
				return fail("Falta capital político")
			politics["political_capital"] -= 10.0
			pol["incentive_reform"] = minf(1.0, pol["incentive_reform"] + 0.5)
			return ok("Reforma de incentivos productivos")
		"public_work":
			return _public_work(state, a)
		"build_transport", "build_rail":
			var mode: String = str(a.get("mode", "bus"))
			var stops = []
			for s in a.get("stops", []):
				stops.append(int(s))
			var line = Transport.add_line(state, mode, stops, str(a.get("name", "Nueva línea")))
			if line.is_empty():
				return fail("No hay camino entre esas paradas")
			line["months_total"] = line["months_left"]
			if mode == "bus":
				line["status"] = "activa"
				line["built_month"] = state["month"]
				budget["cash"] -= line["cost"]
			return ok("Línea %s (%s): %.0f M, %d meses" % [line["name"], mode, line["cost"], line["months_left"]], {"line_id": line["id"]})
		"borrow", "approve_debt":
			var amount = maxf(0.0, float(a.get("amount", 0.0)))
			if a["type"] == "borrow" and amount > Budget.debt_room(state) and state["politics"]["regime"] == "democracia" and state["options"]["institutions"] != "simplificado":
				return fail("Supera el límite de endeudamiento")
			budget["cash"] += amount
			budget["debt"] += amount
			return ok("Deuda tomada: %.0f M" % amount)
		"repay":
			var amount = clampf(float(a.get("amount", 0.0)), 0.0, minf(budget["cash"], budget["debt"]))
			budget["cash"] -= amount
			budget["debt"] -= amount
			return ok("Deuda cancelada: %.0f M" % amount)
		"negotiate":
			return _negotiate(state, a)
		"make_promise":
			return Elections.make_promise(state, str(a.get("promise", "")))
		"campaign_spend":
			var amount = maxf(0.0, float(a.get("amount", 0.0)))
			var camp: Dictionary = politics["campaign"]
			var from_funds = minf(camp["funds"], amount)
			camp["funds"] -= from_funds
			var public_part = amount - from_funds
			if public_part > 0.0:
				budget["cash"] -= public_part
				politics["corruption"] = minf(100.0, politics["corruption"] + 2.0 * public_part / maxf(budget["revenue0"] * 0.01, 0.1))
			camp["spent"] += amount
			return ok("Campaña: %.1f M invertidos" % amount)
		"campaign_focus":
			politics["campaign"]["focus"] = str(a.get("target", ""))
			return ok("Campaña enfocada en %s" % politics["campaign"]["focus"])
		"cooperate", "confront", "request_funds":
			return _leaders(state, a, rng)
		"declare_emergency":
			politics["regime"] = "emergencia"
			politics["emergency_months"] = clampi(int(a.get("months", 6)), 1, 12)
			politics["institutional_crisis"] = minf(100.0, politics["institutional_crisis"] + 20.0)
			politics["decrees"] += 1
			return ok("Emergencia declarada por %d meses: gobernás por decreto" % politics["emergency_months"])
		"self_coup":
			return _self_coup(state, rng)
		"restore_democracy":
			politics["regime"] = "democracia"
			politics["resistance"] = 0.0
			politics["intervention_risk"] = 0.0
			politics["next_election"] = state["month"] + 6
			politics["institutional_crisis"] = minf(100.0, politics["institutional_crisis"] + 15.0)
			for c in politics["approval_mods"]:
				politics["approval_mods"][c] += 5.0
			return ok("Se restablece la democracia: elecciones en 6 meses")
		"term_limit_reform":
			politics["max_terms"] += 1
			politics["trust"] = maxf(0.0, politics["trust"] - 0.05)
			return ok("Se amplía el límite de mandatos a %d" % politics["max_terms"])
		"postpone_elections":
			politics["next_election"] += clampi(int(a.get("months", 12)), 1, 48)
			politics["postponed"] = true
			politics["trust"] = maxf(0.0, politics["trust"] - 0.1)
			politics["institutional_crisis"] = minf(100.0, politics["institutional_crisis"] + 15.0)
			return ok("Elecciones postergadas al mes %d" % politics["next_election"])
		"expropriate":
			var n = Investors.expropriate_all(state)
			state["economy"]["confidence"] = maxf(0.0, state["economy"]["confidence"] - 0.3)
			return ok("Se expropiaron %d lotes" % n)
		"sign_trade_agreement":
			var partner = str(a.get("partner", "socio"))
			if partner in pol["trade_agreements"]:
				return fail("Ya existe ese acuerdo")
			var cost: float = budget["revenue0"] * 0.02 * pi
			budget["cash"] -= cost
			pol["trade_agreements"].append(partner)
			pol["export_bonus"] = minf(0.25, pol["export_bonus"] + 0.03)
			return ok("Acuerdo comercial con %s (%.0f M)" % [partner, cost])
		"decide":
			var id = int(a.get("decision_id", -1))
			for i in state["decisions"].size():
				var dec: Dictionary = state["decisions"][i]
				if dec["id"] == id:
					state["decisions"].remove_at(i)
					return resolve_decision(state, dec, str(a.get("option", dec["default"])), rng)
			return fail("Decisión inexistente")
	return fail("Acción desconocida: %s" % a.get("type", ""))

static func _economic_model(state: Dictionary, model_id: String) -> Dictionary:
	var pol: Dictionary = state["policy"]
	var model: Dictionary = Catalog.ECONOMIC_MODELS[model_id]
	var prev: Dictionary = Catalog.ECONOMIC_MODELS[pol["economic_model"]]
	for m in state["services"]:
		var target: float = model["private_share"]
		if m in ["industry", "commerce", "justice", "security", "social"]:
			target = minf(target, 0.2)
		_set_private(state, m, target)
	for t in pol["taxes"]:
		pol["taxes"][t] = pol["taxes0"][t] * float(model["tax_mult"])
	pol["rent_control"] = int(model["rent_control"])
	pol["business_regulation"] = float(model["business_regulation"])
	pol["env_regulation"] = float(model["env_regulation"])
	pol["economic_model"] = model_id
	var extra = ""
	if not model["investors"] and prev["investors"]:
		extra = " Se expropiaron %d lotes privados." % Investors.expropriate_all(state)
	elif model["investors"] and not prev["investors"]:
		for inv in state["investors"]:
			if inv["status"] == "expropiado":
				inv["status"] = "activo"
	return ok("Nuevo modelo económico: %s.%s" % [model["label"], extra])

static func _public_work(state: Dictionary, a: Dictionary) -> Dictionary:
	var kind: String = a["kind"]
	var w: Dictionary = Catalog.PUBLIC_WORKS[kind]
	var d: Dictionary = state["districts"][int(a["district"])]
	var pi: float = state["economy"]["price_index"]
	var scale: float = state["city"]["cost_scale"]
	var cost: float = float(w["cost"]) * scale * pi
	if state["budget"]["cash"] < cost * 0.25 and state["budget"]["arrears"] > 0:
		return fail("Sin fondos para la obra")
	for p in state["public_projects"]:
		if p["district"] == d["id"] and p["kind"] == kind and p["months_left"] > 0:
			return fail("Ya hay una obra igual en curso en %s" % d["name"])
	if w.get("housing", false):
		var lots = []
		for lot in d["lots"]:
			if (lot["type"] == "vacant" or lot["abandoned"] >= 0) and lot["project"] < 0 and lot["owner"] < 0:
				lots = Investors._gather(d, lot, 2, -2)
				break
		if lots.is_empty():
			return fail("No hay terrenos públicos disponibles en %s" % d["name"])
		var floors = clampi(int(d["zoning"]["max_floors"] * 0.6), 3, 12)
		var p = Investors.start_project(state, -2, d["id"], lots, "apartments", floors, cost, 0.0, true)
		state["public_projects"].append({"kind": kind, "district": d["id"], "cost": 0.0, "months_total": 1, "months_left": 0, "maintenance": float(w["maintenance"]) * scale, "done": true})
		return ok("Vivienda social en %s: %d pisos, %d meses" % [d["name"], floors, p["months_total"]], {"project_id": p["id"]})
	var months: int = int(w["months"])
	state["public_projects"].append({"kind": kind, "district": d["id"], "cost": cost, "months_total": months, "months_left": months,
		"maintenance": float(w["maintenance"]) * scale, "done": false, "start": state["month"]})
	state["signals"].append({"type": "public_work_started", "district_id": d["id"], "kind": kind, "months": months})
	return ok("%s en %s: %.1f M en %d meses" % [w["label"], d["name"], cost, months])

## Avance mensual de las obras públicas (llamado por el motor).
static func progress_public_works(state: Dictionary) -> void:
	for p in state["public_projects"]:
		if p["done"] or p["months_left"] <= 0:
			continue
		if state["budget"]["arrears"] > 0:
			continue
		p["months_left"] -= 1
		if p["months_left"] <= 0:
			p["done"] = true
			var w: Dictionary = Catalog.PUBLIC_WORKS[p["kind"]]
			var d: Dictionary = state["districts"][p["district"]]
			for k in w["mods"]:
				d["mods"][k] = float(d["mods"].get(k, 0.0)) + float(w["mods"][k])
			if w.has("repair"):
				for lot in d["lots"]:
					if lot["type"] != "vacant" and lot["abandoned"] < 0:
						lot["cond"] = minf(100.0, lot["cond"] + float(w["repair"]))
				d["infra"] = minf(1.0, d["infra"] + 0.04)
			if w.get("formalize", false):
				for lot in d["lots"]:
					if lot["type"] == "informal":
						lot["type"] = "house"
						lot["floors"] = 2
						lot["cond"] = 70.0
			if p["kind"] == "pavimento":
				for pair in d["neighbors"]:
					var e: int = Transport.edge_index(state, d["id"], int(pair[0]))
					if e >= 0:
						state["transport"]["edges"][e]["road_bonus"] += 0.04
			state["news"].append({"month": state["month"], "text": "Obra terminada: %s en %s." % [w["label"], d["name"]]})
			state["signals"].append({"type": "public_work_finished", "district_id": d["id"], "kind": p["kind"]})

static func _negotiate(state: Dictionary, a: Dictionary) -> Dictionary:
	var politics: Dictionary = state["politics"]
	var pid = str(a.get("party", ""))
	var party = {}
	for p in politics["parties"]:
		if p["id"] == pid:
			party = p
	if party.is_empty() or pid == politics["player_party"]:
		return fail("Partido inválido")
	var offer = str(a.get("offer", "obras"))
	var bill_id = int(a.get("bill_id", -1))
	var bill = {}
	for b in politics["bills"]:
		if b["id"] == bill_id and b["status"] == "pendiente":
			bill = b
	match offer:
		"obras":
			var cost: float = state["budget"]["revenue0"] * 0.015 * state["economy"]["price_index"]
			state["budget"]["cash"] -= cost
			if bill.is_empty():
				party["concession"] += 0.2
			else:
				bill["concessions"][pid] = float(bill["concessions"].get(pid, 0.0)) + 0.25
			return ok("Obras en los bastiones de %s (%.0f M)" % [party["name"], cost])
		"cargos":
			party["concession"] += 0.3
			politics["corruption"] = minf(100.0, politics["corruption"] + 4.0)
			return ok("Cargos en el gabinete para %s" % party["name"])
		"moderar":
			if bill.is_empty():
				return fail("Indicá un proyecto pendiente")
			bill["direction"] = [bill["direction"][0] * 0.5, bill["direction"][1] * 0.5]
			_moderate_action(state, bill["action"])
			bill["title"] += " (moderado)"
			return ok("Proyecto moderado para sumar apoyos")
		"coalicion":
			if politics["political_capital"] < 20.0:
				return fail("Falta capital político")
			var mayor: Dictionary = state["mayor"]
			var dd = sqrt(pow(party["econ"] - mayor["econ_rep"], 2) + pow(party["social"] - mayor["social_rep"], 2))
			if dd > 1.0:
				return fail("%s está demasiado lejos ideológicamente" % party["name"])
			politics["political_capital"] -= 20.0
			party["coalition"] = true
			return ok("Coalición de gobierno con %s" % party["name"])
	return fail("Oferta desconocida")

static func _moderate_action(state: Dictionary, a: Dictionary) -> void:
	match a["type"]:
		"set_tax":
			a["rate"] = (float(a["rate"]) + state["policy"]["taxes"][a["tax"]]) * 0.5
		"set_privatization":
			a["share"] = (float(a["share"]) + state["services"][a["ministry"]]["private_share"]) * 0.5
		"set_business_regulation", "set_env_regulation":
			var key: String = "business_regulation" if a["type"] == "set_business_regulation" else "env_regulation"
			a["value"] = (float(a["value"]) + state["policy"][key]) * 0.5
		"set_rent_control":
			a["level"] = maxi(0, int(a["level"]) - 1)
		"approve_debt":
			a["amount"] = float(a["amount"]) * 0.5

static func _leaders(state: Dictionary, a: Dictionary, rng: RandomNumberGenerator) -> Dictionary:
	var politics: Dictionary = state["politics"]
	var key = str(a.get("leader", "president"))
	if not politics["leaders"].has(key):
		return fail("No existe ese nivel de gobierno")
	var l: Dictionary = politics["leaders"][key]
	match a["type"]:
		"cooperate":
			l["coop"] = float(l.get("coop", 0.0)) + 10.0
			politics["political_capital"] = maxf(0.0, politics["political_capital"] - 3.0)
			for d in state["districts"]:
				for g in d["groups"]:
					if g["econ"] * l["econ"] < 0.0:
						g["approval"] -= 1.5
			return ok("Acercamiento con %s" % l["title"])
		"confront":
			l["coop"] = float(l.get("coop", 0.0)) - 12.0
			politics["political_capital"] = minf(100.0, politics["political_capital"] + 2.0)
			for d in state["districts"]:
				for g in d["groups"]:
					if g["econ"] * l["econ"] < 0.0:
						g["approval"] += 2.0
			return ok("Confrontación pública con %s" % l["title"])
		"request_funds":
			if rng.randf() < (l["relation"] - 30.0) / 60.0:
				var grant: float = state["budget"]["revenue0"] * 0.25 * state["economy"]["price_index"]
				state["budget"]["extra"]["pending"] = float(state["budget"]["extra"].get("pending", 0.0)) + grant
				l["coop"] = float(l.get("coop", 0.0)) - 3.0
				return ok("%s aprobó un aporte de %.0f M" % [l["title"], grant])
			l["coop"] = float(l.get("coop", 0.0)) - 2.0
			return fail("%s rechazó el pedido de fondos" % l["title"])
	return fail("Acción desconocida")

static func _self_coup(state: Dictionary, rng: RandomNumberGenerator) -> Dictionary:
	var politics: Dictionary = state["politics"]
	var auth = 0.0
	var tot = 0.0
	for d in state["districts"]:
		for g in d["groups"]:
			if g["social"] > 0.2:
				auth += g["pop"]
			tot += g["pop"]
	var p: float = 0.2 + 0.4 * state["services"]["security"]["quality"] + 0.3 * maxf(0.0, (politics["approval"] - 40.0) / 60.0)
	p += 0.3 * auth / maxf(tot, 1.0) - 0.3 * politics["judicial_independence"] - 0.15 * state["city"]["press_freedom"]
	if rng.randf() < clampf(p, 0.05, 0.9):
		politics["regime"] = "dictadura"
		politics["resistance"] = 20.0
		politics["intervention_risk"] = 10.0
		politics["campaign"]["active"] = false
		politics["decrees"] += 5
		for c in politics["approval_mods"]:
			politics["approval_mods"][c] -= 6.0
		state["signals"].append({"type": "regime_changed", "regime": "dictadura"})
		return ok("Autogolpe exitoso: el Concejo queda disuelto y se suspenden las elecciones")
	state["game_over"] = "Autogolpe fallido: fuiste destituido y detenido"
	return fail(state["game_over"])

static func resolve_decision(state: Dictionary, dec: Dictionary, option: String, rng: RandomNumberGenerator) -> Dictionary:
	var politics: Dictionary = state["politics"]
	var mods: Dictionary = politics["approval_mods"]
	var data: Dictionary = dec.get("data", {})
	var msg = "%s: %s" % [dec["title"], option]
	match dec["kind"]:
		"soborno":
			var inv_id = int(data.get("investor", -1))
			if option == "aceptar":
				politics["corruption"] = minf(100.0, politics["corruption"] + 8.0)
				state["mayor"]["personal_wealth"] += float(data.get("amount", 0.0))
				politics["campaign"]["funds"] += float(data.get("amount", 0.0)) * 0.5
				var d: Dictionary = state["districts"][int(data["district"])]
				d["zoning"]["max_floors"] = int(d["zoning"]["max_floors"] * 1.2) + 1
			elif option == "denunciar":
				politics["corruption"] = maxf(0.0, politics["corruption"] - 5.0)
				state["mayor"]["honesty"] = minf(100.0, state["mayor"]["honesty"] + 5.0)
				if inv_id >= 0 and inv_id < state["investors"].size():
					state["investors"][inv_id]["status"] = "retirado"
				state["economy"]["confidence"] = maxf(0.0, state["economy"]["confidence"] - 0.02)
		"protesta":
			var pid = int(data.get("protest", -1))
			var pr = {}
			for p in politics["protests"]:
				if p["id"] == pid:
					pr = p
			if pr.is_empty():
				return ok("La protesta ya había terminado")
			var end = false
			match option:
				"negociar":
					politics["political_capital"] = maxf(0.0, politics["political_capital"] - 5.0)
					mods[pr["cls"]] += 4.0
					end = rng.randf() < 0.7
				"conceder":
					politics["political_capital"] = maxf(0.0, politics["political_capital"] - 8.0)
					mods[pr["cls"]] += 6.0
					_concede(state, pr["cause"])
					end = true
				"reprimir":
					var p_end: float = 0.5 + 0.4 * state["services"]["security"]["quality"] + (0.2 if politics["regime"] == "dictadura" else 0.0)
					end = rng.randf() < p_end
					politics["repression"] = minf(1.0, politics["repression"] + 0.3)
					if politics["regime"] == "dictadura":
						politics["resistance"] = minf(100.0, politics["resistance"] + 5.0)
					var abuse: float = Catalog.POLICE_APPROACHES[state["policy"]["police_approach"]]["abuse"]
					if rng.randf() < abuse * 2.0:
						for c in mods:
							mods[c] -= 5.0
						politics["institutional_crisis"] = minf(100.0, politics["institutional_crisis"] + 5.0)
						state["news"].append({"month": state["month"], "text": "Denuncias por violencia policial en la represión."})
			if end:
				politics["protests"].erase(pr)
				msg += " (protesta levantada)"
		"huelga":
			var m = str(data.get("ministry", ""))
			if state["services"].has(m):
				var s: Dictionary = state["services"][m]
				match option:
					"negociar":
						s["budget"] *= 1.08
						s["strike"] = 0
						s["real_hist"] = []
					"descontar":
						if rng.randf() < 0.4:
							s["strike"] = 0
						else:
							s["strike"] += 2
						mods["media"] -= 2.0
		"inundacion":
			if option == "asistencia":
				state["budget"]["cash"] -= state["budget"]["revenue0"] * 0.12 * state["economy"]["price_index"]
				mods["baja"] += 3.0
				mods["media"] += 2.0
			else:
				for c in mods:
					mods[c] -= 4.0
		"epidemia":
			if option == "cuarentena":
				for ev in state["events"]["active"]:
					if ev["id"] == "epidemia":
						ev["mods"]["mortality"] = float(ev["mods"].get("mortality", 0.0)) * 0.4
				state["events"]["active"].append({"id": "cuarentena", "months_left": 3, "mods": {"margin_all": -0.03, "tourism": -0.3}, "districts": []})
		"conflicto_sindical":
			if option == "mediar" and politics["political_capital"] >= 6.0:
				politics["political_capital"] -= 6.0
				var keep = []
				for ev in state["events"]["active"]:
					if ev["id"] != "conflicto_sindical":
						keep.append(ev)
				state["events"]["active"] = keep
		"crisis_inseguridad":
			if option == "mano_dura":
				state["policy"]["police_approach"] = "mano_dura"
				state["services"]["security"]["budget"] *= 1.1
			elif option == "prevencion":
				state["services"]["social"]["budget"] *= 1.1
				for d in state["districts"]:
					d["mods"]["social"] += 0.03
					d["mods"]["police"] += 0.02
		"toma_de_tierras":
			var d: Dictionary = state["districts"][int(data.get("district", 0))]
			if option == "urbanizar":
				return _public_work(state, {"type": "public_work", "kind": "urbanizacion", "district": d["id"]})
			if option == "desalojar":
				var lot: Dictionary = d["lots"][int(data.get("lot", 0))]
				if lot["type"] == "informal":
					lot["type"] = "vacant"
					lot["floors"] = 0
				politics["repression"] = minf(1.0, politics["repression"] + 0.25)
				mods["baja"] -= 6.0
	state["signals"].append({"type": "decision_resolved", "decision": dec.duplicate(true), "option": option})
	return ok(msg)

static func _concede(state: Dictionary, cause: String) -> void:
	var sv: Dictionary = state["services"]
	match cause:
		"econ", "housing", "job":
			sv["social"]["budget"] *= 1.05
			sv["housing"]["budget"] *= 1.05
		"transport":
			state["policy"]["fare"] *= 0.9
		"safety":
			sv["security"]["budget"] *= 1.05
		"health":
			sv["health"]["budget"] *= 1.05
		"edu":
			sv["education"]["budget"] *= 1.05
		"env":
			sv["environment"]["budget"] *= 1.08
		"freedom":
			state["politics"]["repression"] = 0.0
			state["policy"]["police_approach"] = "comunitaria"
		_:
			sv["social"]["budget"] *= 1.03
