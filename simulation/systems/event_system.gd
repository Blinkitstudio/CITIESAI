extends RefCounted
## Eventos dinámicos. La probabilidad de cada evento depende de las
## condiciones de la simulación (burbuja, calidad de servicios, desempleo,
## delito, tipo de cambio, abandono...), no sólo del azar. Los eventos activos
## aportan modificadores temporales que los demás sistemas leen de
## state.derived.event_mods. Algunos crean decisiones para el jugador.

const Catalog = preload("res://simulation/data/catalog.gd")
const M = preload("res://simulation/core/sim_math.gd")
const Investors = preload("res://simulation/systems/investor_system.gd")

const IDS := ["recesion", "crisis_inmobiliaria", "inundacion", "corte_electricidad", "inversion_internacional", "epidemia",
	"conflicto_sindical", "crisis_inseguridad", "auge_turistico", "fuga_capitales", "toma_de_tierras", "incendio", "ola_de_calor"]
const TITLES := {
	"recesion": "Recesión", "crisis_inmobiliaria": "Crisis inmobiliaria", "inundacion": "Inundación",
	"corte_electricidad": "Corte de electricidad", "inversion_internacional": "Inversión internacional", "epidemia": "Epidemia",
	"conflicto_sindical": "Conflicto sindical", "crisis_inseguridad": "Crisis de inseguridad", "auge_turistico": "Auge turístico",
	"fuga_capitales": "Fuga de capitales", "toma_de_tierras": "Toma de tierras", "incendio": "Incendio en edificio abandonado",
	"ola_de_calor": "Ola de calor",
}

static func aggregate_mods(state: Dictionary) -> void:
	var mods = {}
	var keep = []
	for ev in state["events"]["active"]:
		if ev["months_left"] <= 0:
			continue
		for k in ev["mods"]:
			mods[k] = float(mods.get(k, 0.0)) + float(ev["mods"][k])
		keep.append(ev)
	state["events"]["active"] = keep
	state["derived"]["event_mods"] = mods

static func tick_active(state: Dictionary) -> void:
	for ev in state["events"]["active"]:
		ev["months_left"] -= 1

static func _summer(state: Dictionary) -> bool:
	var m: int = state["month"] % 12
	if state["city"]["hemisphere"] == "sur":
		return m == 11 or m <= 1
	return m >= 5 and m <= 7

static func _city_avg(state: Dictionary, key: String) -> float:
	var s = 0.0
	var p = 0.0
	for d in state["districts"]:
		s += float(d[key]) * d["population"]
		p += d["population"]
	return s / maxf(p, 1.0)

static func _q(state: Dictionary, m: String) -> float:
	return state["services"][m]["quality"]

static func probability(state: Dictionary, id: String) -> float:
	var econ: Dictionary = state["economy"]
	var nat: Dictionary = econ["national"]
	match id:
		"recesion":
			return 0.002 * nat["volatility"] + 0.06 * maxf(0.0, -nat["growth"])
		"crisis_inmobiliaria":
			var re: Dictionary = state["real_estate"]
			var drate: float = nat["interest"] - float(M.hist_ago(re["rate_hist"], 6, nat["interest"]))
			if re["bubble"] > 0.25 and (drate > 0.01 or _city_avg(state, "vacancy") > 0.08):
				return 0.1
			return 0.0
		"inundacion":
			var infra = 0.0
			for d in state["districts"]:
				infra += d["infra"] / d["infra0"]
			infra /= state["districts"].size()
			var water: float = _q(state, "water") / state["services"]["water"]["quality0"]
			return state["city"]["flood_base"] * (1.5 if _summer(state) else 0.8) * maxf(0.1, 2.0 - 0.5 * water - 0.5 * infra)
		"corte_electricidad":
			return 0.008 + 0.2 * maxf(0.0, 0.55 - _q(state, "energy")) + (0.03 if _summer(state) else 0.0)
		"inversion_internacional":
			var p: float = 0.006 + 0.03 * maxf(0.0, econ["confidence"] - 0.6) + 0.04 * maxf(0.0, _city_avg(state, "education") / 100.0 - 0.65)
			return p * (0.3 if state["politics"]["regime"] == "dictadura" else 1.0)
		"epidemia":
			return 0.0015 + 0.02 * maxf(0.0, 0.5 - _q(state, "health")) + 0.02 * maxf(0.0, 0.5 - _q(state, "water")) + 0.015 * maxf(0.0, 0.5 - _q(state, "waste"))
		"conflicto_sindical":
			var drop: float = maxf(0.0, 1.0 - econ["real_wage"])
			var ind = 0.0
			for d in state["districts"]:
				ind += d["margin"]["industry"]
			ind /= state["districts"].size()
			return 0.004 + 0.3 * drop * state["city"]["unions"] + 0.3 * maxf(0.0, 0.03 - ind)
		"crisis_inseguridad":
			var crime = _city_avg(state, "crime")
			var crime0 = _city_avg(state, "crime0")
			return 0.12 if crime > crime0 + 8.0 else 0.0
		"auge_turistico":
			return 0.004 + 0.05 * maxf(0.0, nat["exchange"] - 1.08) + 0.04 * maxf(0.0, econ["tourism"] - 1.1)
		"fuga_capitales":
			return 0.05 if econ["confidence"] < 0.3 and Catalog.ECONOMIC_MODELS[state["policy"]["economic_model"]]["investors"] else 0.0
		"toma_de_tierras":
			for d in state["districts"]:
				if d["vacancy"] < 0.0 and _class_h(d, 0) < 45.0:
					return 0.06
			return 0.0
		"incendio":
			var ab = 0
			for d in state["districts"]:
				for lot in d["lots"]:
					if lot["abandoned"] >= 0:
						ab += 1
			return 0.004 * ab if ab >= 3 else 0.0
		"ola_de_calor":
			return 0.06 if _summer(state) else 0.0
	return 0.0

static func _class_h(d: Dictionary, c: int) -> float:
	var s = 0.0
	var p = 0.0
	for a in 3:
		var g: Dictionary = d["groups"][c * 3 + a]
		s += g["happiness"] * g["pop"]
		p += g["pop"]
	return s / maxf(p, 1.0)

static func update(state: Dictionary, rng: RandomNumberGenerator) -> void:
	if not state["options"]["events"]:
		return
	var cd: Dictionary = state["events"]["cooldowns"]
	for id in IDS:
		var p = probability(state, id)
		var roll = rng.randf()
		if state["month"] < int(cd.get(id, 0)):
			continue
		if roll < p:
			trigger(state, id, rng)

static func _decision(state: Dictionary, kind: String, title: String, text: String, options: Array, default_opt: String, data: Dictionary) -> void:
	var id: int = state["next_decision_id"]
	state["next_decision_id"] += 1
	state["decisions"].append({"id": id, "kind": kind, "title": title, "text": text, "options": options, "default": default_opt, "expires": state["month"] + 2, "data": data})

static func _activate(state: Dictionary, id: String, months: int, mods: Dictionary, districts: Array) -> void:
	state["events"]["active"].append({"id": id, "months_left": months, "mods": mods, "districts": districts})

static func trigger(state: Dictionary, id: String, rng: RandomNumberGenerator) -> void:
	var econ: Dictionary = state["economy"]
	var cd: Dictionary = state["events"]["cooldowns"]
	var districts = []
	var text = ""
	var severity = 0.5
	match id:
		"recesion":
			econ["national"]["shock"] = -0.04 * econ["national"]["volatility"]
			_activate(state, id, 12, {"export": -0.12, "confidence": -0.1, "margin_all": -0.01}, [])
			text = "La economía nacional entra en recesión: caen la demanda y las exportaciones."
			cd[id] = state["month"] + 36
		"crisis_inmobiliaria":
			state["real_estate"]["sentiment"] = -0.4
			for inv in state["investors"]:
				inv["capital"] *= 0.85
			_activate(state, id, 18, {"confidence": -0.1, "sentiment": -0.01}, [])
			text = "Estalla la burbuja inmobiliaria: los precios caen y se frenan las obras."
			severity = 0.8
			cd[id] = state["month"] + 48
		"inundacion":
			var w = []
			for d in state["districts"]:
				w.append(maxf(0.02, d["flood_risk"] * (1.0 + d["mods"]["flood"])))
			var d: Dictionary = state["districts"][M.weighted_pick(rng, w)]
			districts = [d["id"]]
			for lot in d["lots"]:
				if rng.randf() < 0.4:
					lot["cond"] = maxf(0.0, lot["cond"] - 15.0)
			d["infra"] = maxf(0.05, d["infra"] - 0.06)
			for g in d["groups"]:
				g["pop"] *= 0.985
			_activate(state, id, 2, {"health_shock": 0.02, "crime_add_%d" % d["id"]: 3.0}, districts)
			text = "Inundación en %s: daños en viviendas y calles." % d["name"]
			_decision(state, "inundacion", "Inundación en %s" % d["name"], text,
				[{"id": "asistencia", "label": "Asistencia inmediata"}, {"id": "minima", "label": "Asistencia mínima"}], "minima", {"district": d["id"]})
			cd[id] = state["month"] + 3
		"corte_electricidad":
			_activate(state, id, 1, {"margin_industry": -0.05, "margin_commerce": -0.02}, [])
			for c in state["politics"]["approval_mods"]:
				state["politics"]["approval_mods"][c] -= 1.5
			text = "Corte masivo de electricidad: industrias y comercios paralizados."
			cd[id] = state["month"] + 2
		"inversion_internacional":
			var kind = "corporativo"
			if econ["tourism"] > 1.1:
				kind = "hotelero"
			elif econ["national"]["export_demand"] > 1.05:
				kind = "industrial"
			elif _city_avg(state, "education") < 60.0:
				kind = "desarrollador"
			var cap: float = state["city"]["investor_capital"] * 0.25
			var inv = Investors._new_investor(state, rng, kind, cap, true)
			state["investors"].append(inv)
			text = "%s llega a la ciudad con %.0f M para invertir." % [inv["name"], cap]
			severity = 0.3
			cd[id] = state["month"] + 12
		"epidemia":
			_activate(state, id, 6, {"mortality": 0.4, "health_shock": 0.05, "tourism": -0.4, "margin_commerce": -0.03, "margin_tourism": -0.06}, [])
			text = "Brote epidémico: el sistema de salud bajo presión."
			severity = 0.8
			_decision(state, "epidemia", "Epidemia", text, [{"id": "cuarentena", "label": "Cuarentena"}, {"id": "abierta", "label": "Mantener la ciudad abierta"}], "abierta", {})
			cd[id] = state["month"] + 36
		"conflicto_sindical":
			_activate(state, id, 3, {"margin_industry": -0.04, "margin_logistics": -0.03}, [])
			text = "Conflicto sindical en la industria por la pérdida del salario real."
			_decision(state, "conflicto_sindical", "Conflicto sindical", text, [{"id": "mediar", "label": "Mediar"}, {"id": "ignorar", "label": "No intervenir"}], "ignorar", {})
			cd[id] = state["month"] + 12
		"crisis_inseguridad":
			_activate(state, id, 6, {"tourism": -0.15, "margin_commerce": -0.01}, [])
			for c in state["politics"]["approval_mods"]:
				state["politics"]["approval_mods"][c] -= 4.0
			text = "Crisis de inseguridad: la ola de delitos domina la agenda."
			severity = 0.7
			_decision(state, "crisis_inseguridad", "Crisis de inseguridad", text,
				[{"id": "mano_dura", "label": "Mano dura"}, {"id": "prevencion", "label": "Prevención social"}, {"id": "nada", "label": "Sin cambios"}], "nada", {})
			cd[id] = state["month"] + 24
		"auge_turistico":
			_activate(state, id, 12, {"tourism": 0.35}, [])
			text = "Auge turístico: llegan visitantes récord."
			severity = 0.3
			cd[id] = state["month"] + 24
		"fuga_capitales":
			for inv in state["investors"]:
				inv["capital"] *= 0.8
			state["real_estate"]["sentiment"] -= 0.15
			_activate(state, id, 6, {"confidence": -0.05}, [])
			text = "Fuga de capitales: los inversores retiran sus fondos de la ciudad."
			severity = 0.7
			cd[id] = state["month"] + 24
		"toma_de_tierras":
			for d in state["districts"]:
				if d["vacancy"] < 0.0 and _class_h(d, 0) < 45.0:
					for lot in d["lots"]:
						if lot["type"] == "vacant" and lot["project"] < 0:
							lot["type"] = "informal"
							lot["floors"] = 2
							lot["cond"] = 25.0
							lot["owner"] = -1
							districts = [d["id"]]
							text = "Toma de tierras en %s: familias sin vivienda ocupan un predio." % d["name"]
							_decision(state, "toma_de_tierras", "Toma de tierras en %s" % d["name"], text,
								[{"id": "urbanizar", "label": "Urbanizar"}, {"id": "desalojar", "label": "Desalojar"}, {"id": "tolerar", "label": "Tolerar"}], "tolerar",
								{"district": d["id"], "lot": lot["i"]})
							break
					if not districts.is_empty():
						break
			if districts.is_empty():
				return
			cd[id] = state["month"] + 6
		"incendio":
			var cands = []
			for d in state["districts"]:
				for lot in d["lots"]:
					if lot["abandoned"] >= 0:
						cands.append([d, lot])
			var pick: Array = cands[rng.randi_range(0, cands.size() - 1)]
			var d: Dictionary = pick[0]
			var lot: Dictionary = pick[1]
			lot["type"] = "vacant"
			lot["floors"] = 0
			lot["abandoned"] = -1
			lot["cond"] = 0.0
			districts = [d["id"]]
			for c in state["politics"]["approval_mods"]:
				state["politics"]["approval_mods"][c] -= 1.0
			text = "Incendio en un edificio abandonado de %s." % d["name"]
			cd[id] = state["month"] + 2
		"ola_de_calor":
			_activate(state, id, 1, {"health_shock": 0.02, "mortality": 0.15, "q_energy": -0.05}, [])
			text = "Ola de calor: récord de consumo eléctrico."
			severity = 0.3
			cd[id] = state["month"] + 10
	state["stats"]["events_total"] += 1
	var ev = {"id": id, "title": TITLES[id], "text": text, "severity": severity, "districts": districts}
	state["events"]["log"].append({"month": state["month"], "id": id, "title": TITLES[id]})
	while state["events"]["log"].size() > 200:
		state["events"]["log"].remove_at(0)
	state["news"].append({"month": state["month"], "text": text})
	state["signals"].append({"type": "event", "event": ev})
