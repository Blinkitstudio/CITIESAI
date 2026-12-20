extends RefCounted
## Dos jugadores, misma ciudad y misma semilla, políticas opuestas: después de
## 10 años deben gobernar ciudades claramente distintas.

const SimEngine = preload("res://simulation/sim_engine.gd")

func _market(sim) -> void:
	sim.apply_action({"type": "set_economic_model", "model": "liberal"})
	sim.apply_action({"type": "set_tax", "tax": "commercial", "rate": 0.022})
	sim.apply_action({"type": "set_tax", "tax": "property", "rate": 0.008})
	sim.apply_action({"type": "set_business_regulation", "value": 0.15})
	sim.apply_action({"type": "set_police_approach", "approach": "mano_dura"})
	sim.apply_action({"type": "set_ministry_budget", "ministry": "social", "budget": sim.state["services"]["social"]["budget"] * 0.5})
	sim.apply_action({"type": "set_ministry_budget", "ministry": "housing", "budget": sim.state["services"]["housing"]["budget"] * 0.4})
	for d in [0, 1, 12, 13]:
		sim.apply_action({"type": "set_zoning", "district": d, "max_floors": 55})
	sim.apply_action({"type": "set_toll", "value": 3.0})

func _state(sim) -> void:
	sim.apply_action({"type": "set_economic_model", "model": "socialismo"})
	sim.apply_action({"type": "set_rent_control", "level": 2})
	sim.apply_action({"type": "set_tax", "tax": "property", "rate": 0.018})
	sim.apply_action({"type": "set_vacant_land_tax", "rate": 0.04})
	sim.apply_action({"type": "set_police_approach", "approach": "comunitaria"})
	sim.apply_action({"type": "set_social_tariff", "enabled": true})
	sim.apply_action({"type": "set_ministry_budget", "ministry": "social", "budget": sim.state["services"]["social"]["budget"] * 1.8})
	sim.apply_action({"type": "set_ministry_budget", "ministry": "education", "budget": sim.state["services"]["education"]["budget"] * 1.25})
	sim.apply_action({"type": "set_fare", "value": 0.0})
	sim.apply_action({"type": "build_transport", "mode": "subway", "stops": [7, 6, 4, 0], "name": "Subte Sur"})

func _run(strategy: String):
	var sim = SimEngine.new()
	sim.new_game("buenos_aires", 2027, {"institutions": "simplificado", "term_limits": false, "game_over_stops": false})
	if strategy == "mercado":
		_market(sim)
	else:
		_state(sim)
	for m in 120:
		if strategy == "estado" and m % 12 == 6:
			for d in [3, 7, 8]:
				sim.apply_action({"type": "public_work", "kind": "vivienda_social", "district": d})
				sim.apply_action({"type": "public_work", "kind": "escuela", "district": d})
		if strategy == "mercado" and m % 12 == 6:
			sim.apply_action({"type": "public_work", "kind": "pavimento", "district": 0})
		for dec in sim.get_pending_decisions():
			sim.apply_action({"type": "decide", "decision_id": dec["id"], "option": dec["options"][0]["id"]})
		sim.advance_month()
	return sim

func test_opposite_strategies_diverge(t) -> void:
	var a = _run("mercado")
	var b = _run("estado")
	var sa = a.get_city_summary()
	var sb = b.get_city_summary()
	var metrics = {
		"desigualdad (Gini)": [sa["inequality"], sb["inequality"]],
		"valor del suelo": [sa["land_value"], sb["land_value"]],
		"desempleo": [sa["unemployment"], sb["unemployment"]],
		"inversión privada acumulada": [_sum_hist(a, "investment"), _sum_hist(b, "investment")],
		"salario real": [sa["real_wage"], sb["real_wage"]],
		"delito": [sa["crime"], sb["crime"]],
		"caja": [sa["budget"]["cash"], sb["budget"]["cash"]],
		"deuda": [sa["budget"]["debt"], sb["budget"]["debt"]],
		"población": [sa["population"], sb["population"]],
		"aprobación": [sa["politics"]["approval"], sb["politics"]["approval"]],
	}
	var differing = 0
	for k in metrics:
		var va = float(metrics[k][0])
		var vb = float(metrics[k][1])
		var rel = absf(va - vb) / maxf(maxf(absf(va), absf(vb)), 1e-6)
		if rel > 0.08:
			differing += 1
		t.log("%-28s mercado %12.3f   estado %12.3f   (%+.0f%%)" % [k, va, vb, (vb - va) / maxf(absf(va), 1e-6) * 100.0])
	t.log("ideología percibida: mercado '%s', estado '%s'" % [sa["mayor"]["ideology"], sb["mayor"]["ideology"]])
	t.check(differing >= 5, "sólo %d de %d indicadores difieren más de 8%%" % [differing, metrics.size()])
	t.check(sa["mayor"]["ideology"] != sb["mayor"]["ideology"], "ambos intendentes terminaron con la misma ideología")
	var lots_a = _lot_types(a)
	var lots_b = _lot_types(b)
	var changed = 0
	for i in lots_a.size():
		if lots_a[i] != lots_b[i]:
			changed += 1
	t.check(changed >= 8, "el mapa casi no difiere entre ambas ciudades (%d lotes)" % changed)
	t.log("lotes con distinto uso o altura: %d de %d" % [changed, lots_a.size()])

func _sum_hist(sim, key: String) -> float:
	var s = 0.0
	for row in sim.get_history():
		s += float(row.get(key, 0.0))
	return s

func _lot_types(sim) -> Array:
	var out = []
	for d in sim.state["districts"]:
		for lot in d["lots"]:
			out.append("%s/%d/%s" % [lot["type"], lot["floors"], "a" if lot["abandoned"] >= 0 else ""])
	return out
