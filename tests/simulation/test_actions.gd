extends RefCounted
## Acciones ejecutivas, leyes en el Concejo, obras y decisiones.

const SimEngine = preload("res://simulation/sim_engine.gd")

func test_law_goes_to_council(t) -> void:
	var sim = SimEngine.new()
	sim.new_game("buenos_aires", 2)
	var r = sim.apply_action({"type": "set_tax", "tax": "property", "rate": 0.009})
	t.check(r["ok"] and r.get("pending", false), "un impuesto debería ir al Concejo: " + str(r))
	t.near(sim.state["policy"]["taxes"]["property"], 0.011, 1e-9, "el impuesto cambió antes de votarse")
	sim.advance_months(2)
	var bill = sim.state["politics"]["bills"][0]
	t.check(bill["status"] in ["aprobada", "rechazada"], "el proyecto no se votó: " + bill["status"])
	if bill["status"] == "aprobada":
		t.near(sim.state["policy"]["taxes"]["property"], 0.009, 1e-9, "ley aprobada sin efecto")
	t.log("Baja del ABL: %s con %.0f votos" % [bill["status"], bill["votes_for"]])

func test_simplified_institutions_execute(t) -> void:
	var sim = SimEngine.new()
	sim.new_game("buenos_aires", 2, {"institutions": "simplificado"})
	var r = sim.apply_action({"type": "set_tax", "tax": "property", "rate": 0.009})
	t.check(r["ok"] and not r.get("pending", false), "en modo simplificado debería ejecutarse ya")
	t.near(sim.state["policy"]["taxes"]["property"], 0.009, 1e-9, "no se aplicó")

func test_public_work_completes(t) -> void:
	var sim = SimEngine.new()
	sim.new_game("buenos_aires", 2)
	var crime0 = sim.state["districts"][7]["mods"]["police"]
	var cash0 = sim.state["budget"]["cash"]
	var r = sim.apply_action({"type": "public_work", "kind": "prevencion", "district": 7})
	t.check(r["ok"], "obra rechazada: " + str(r))
	var finished = [0]
	sim.simulation_signal.connect(func(s): if s["type"] == "public_work_finished": finished[0] += 1)
	sim.advance_months(2)
	t.check(finished[0] == 1, "la obra no terminó")
	t.check(sim.state["districts"][7]["mods"]["police"] > crime0, "la obra no aplicó su efecto")
	t.check(sim.state["budget"]["expenses"]["works"] >= 0.0 and sim.state["budget"]["cash"] != cash0, "la obra no se pagó")

func test_invalid_actions(t) -> void:
	var sim = SimEngine.new()
	sim.new_game("buenos_aires", 2)
	t.check(not sim.apply_action({"type": "volar"})["ok"], "aceptó una acción desconocida")
	t.check(not sim.apply_action({"type": "public_work", "kind": "pavimento", "district": 99})["ok"], "aceptó un distrito inválido")
	t.check(not sim.apply_action({"type": "set_tax", "tax": "inexistente", "rate": 0.1})["ok"], "aceptó un impuesto inválido")
	t.check(not sim.apply_action({"type": "restore_democracy"})["ok"], "restauró una democracia que no cayó")

func test_decisions_resolve(t) -> void:
	var sim = SimEngine.new()
	sim.new_game("buenos_aires", 2)
	var Events = load("res://simulation/systems/event_system.gd")
	var rng = RandomNumberGenerator.new()
	rng.seed = 1
	Events.trigger(sim.state, "inundacion", rng)
	var decs = sim.get_pending_decisions()
	t.check(decs.size() >= 1, "la inundación no pidió una decisión")
	if decs.size() > 0:
		var r = sim.apply_action({"type": "decide", "decision_id": decs[0]["id"], "option": decs[0]["options"][0]["id"]})
		t.check(r["ok"], "no se pudo resolver: " + str(r))
		t.check(sim.get_pending_decisions().size() == decs.size() - 1, "la decisión siguió pendiente")

func test_transport_line(t) -> void:
	# Corredor sin riel (Lugano - Liniers - Floresta): el subte debe acortar
	# viajes y subir la accesibilidad. Un trazado que ya cubren otras líneas
	# casi no cambia nada, y eso también es correcto.
	var sim = SimEngine.new()
	sim.new_game("buenos_aires", 2, {"institutions": "simplificado"})
	var base = SimEngine.new()
	base.new_game("buenos_aires", 2, {"institutions": "simplificado"})
	var r = sim.apply_action({"type": "build_transport", "mode": "subway", "stops": [7, 8, 9], "name": "Subte F"})
	t.check(r["ok"], "no se pudo licitar el subte: " + str(r))
	var opened = [false]
	sim.transport_line_opened.connect(func(_l): opened[0] = true)
	sim.advance_months(60)
	base.advance_months(60)
	t.check(opened[0], "la línea de subte no se inauguró en 5 años")
	var a0 = base.state["districts"][8]["access"]
	var a1 = sim.state["districts"][8]["access"]
	t.check(a1 > a0 + 0.01, "el subte no mejoró la accesibilidad de Liniers (%.3f vs %.3f)" % [a1, a0])
	t.check(sim.state["districts"][8]["commute"] < base.state["districts"][8]["commute"], "el subte no acortó los viajes")
	t.log("accesibilidad Liniers %.3f -> %.3f, viaje %.1f -> %.1f min" % [a0, a1, base.state["districts"][8]["commute"], sim.state["districts"][8]["commute"]])
