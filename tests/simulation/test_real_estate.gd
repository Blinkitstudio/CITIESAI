extends RefCounted
## Mercado inmobiliario autónomo: abandono por desinversión, construcción
## cuando hay rentabilidad, gentrificación.

const SimEngine = preload("res://simulation/sim_engine.gd")

func _abandoned(sim) -> int:
	var n = 0
	for d in sim.state["districts"]:
		for lot in d["lots"]:
			if lot["abandoned"] >= 0:
				n += 1
	return n

func test_neglect_causes_abandonment(t) -> void:
	var base = SimEngine.new()
	base.new_game("buenos_aires", 5, {"institutions": "simplificado", "game_over_stops": false, "term_limits": false})
	var neg = SimEngine.new()
	neg.new_game("buenos_aires", 5, {"institutions": "simplificado", "game_over_stops": false, "term_limits": false})
	for m in ["infrastructure", "security", "housing", "social", "waste"]:
		neg.apply_action({"type": "set_ministry_budget", "ministry": m, "budget": 0.0})
	base.advance_months(84)
	neg.advance_months(84)
	var a0 = _abandoned(base)
	var a1 = _abandoned(neg)
	var c0 = base.get_city_summary()["crime"]
	var c1 = neg.get_city_summary()["crime"]
	t.check(a1 > a0, "la desinversión no aumentó el abandono (%d vs %d)" % [a1, a0])
	t.check(c1 > c0, "la desinversión no aumentó el delito (%d vs %d)" % [c1, c0])
	t.log("abandonados %d -> %d, delito %d -> %d" % [a0, a1, c0, c1])

func test_investors_build_when_profitable(t) -> void:
	var sim = SimEngine.new()
	sim.new_game("buenos_aires", 6, {"institutions": "simplificado"})
	var started = [0, 0]
	sim.construction_started.connect(func(_id, p): started[0] += 1; if p["lots"].size() > 1: started[1] += 1)
	sim.apply_action({"type": "set_tax", "tax": "property", "rate": 0.006})
	for d in [0, 1, 13]:
		sim.apply_action({"type": "set_zoning", "district": d, "max_floors": 50})
	sim.advance_months(60)
	t.check(started[0] > 3, "con impuestos bajos y más altura casi no hubo obras (%d)" % started[0])
	t.check(started[1] > 0, "ningún inversor juntó lotes contiguos")
	t.check(sim.state["stats"]["constructions_completed"] > 0, "ninguna obra privada terminó")
	t.log("obras iniciadas %d (multilote %d), terminadas %d" % [started[0], started[1], sim.state["stats"]["constructions_completed"]])

func test_land_values_respond(t) -> void:
	var a = SimEngine.new()
	a.new_game("buenos_aires", 7, {"institutions": "simplificado", "game_over_stops": false})
	var b = SimEngine.new()
	b.new_game("buenos_aires", 7, {"institutions": "simplificado", "game_over_stops": false})
	b.apply_action({"type": "build_transport", "mode": "subway", "stops": [7, 6, 4, 0], "name": "Subte Sur"})
	b.apply_action({"type": "public_work", "kind": "comisaria", "district": 7})
	b.apply_action({"type": "public_work", "kind": "parque", "district": 7})
	a.advance_months(72)
	b.advance_months(72)
	var lv_a = a.state["districts"][7]["lv"]
	var lv_b = b.state["districts"][7]["lv"]
	t.check(lv_b > lv_a, "subte + seguridad + parque no valorizó Lugano (%.0f vs %.0f)" % [lv_b, lv_a])
	t.log("valor del suelo Lugano: %.0f sin obras, %.0f con obras" % [lv_a, lv_b])
