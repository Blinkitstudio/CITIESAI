extends RefCounted
## Elecciones, Concejo, dictadura y pérdida del poder.

const SimEngine = preload("res://simulation/sim_engine.gd")

func test_elections_happen(t) -> void:
	var sim = SimEngine.new()
	sim.new_game("buenos_aires", 8, {"term_limits": false, "game_over_stops": false})
	var held = []
	sim.election_held.connect(func(r): held.append(r))
	sim.advance_months(50)
	t.check(held.size() == 1, "debería haber una elección de jefe de gobierno en 50 meses (hubo %d)" % held.size())
	var seats = 0
	for p in sim.state["politics"]["council"]["seats"]:
		seats += int(sim.state["politics"]["council"]["seats"][p])
	t.check(seats == sim.state["politics"]["council"]["total"], "las bancas no suman el total (%d)" % seats)
	if held.size() > 0:
		var tot = 0.0
		for p in held[0]["shares"]:
			tot += held[0]["shares"][p]
		t.near(tot, 1.0, 1e-6, "los votos no suman 100%")
		t.log("elección: ganó %s" % held[0]["winner"])

func test_term_limit_ends_game(t) -> void:
	var sim = SimEngine.new()
	sim.new_game("ciudad_de_mexico", 8)
	sim.advance_months(31)
	t.check(sim.is_game_over(), "en CDMX no hay reelección: la partida debía terminar en la elección")

func test_dictatorship_path(t) -> void:
	var coups = 0
	var failed = 0
	for s in 12:
		var sim = SimEngine.new()
		sim.new_game("puerto_sur", 100 + s, {"game_over_stops": false})
		var r = sim.apply_action({"type": "self_coup"})
		if r["ok"]:
			coups += 1
			t.check(sim.state["politics"]["regime"] == "dictadura", "autogolpe exitoso sin dictadura")
			var elections = sim.state["politics"]["elections"].size()
			sim.advance_months(60)
			t.check(sim.state["politics"]["elections"].size() == elections or sim.state["politics"]["regime"] != "dictadura", "hubo elecciones en dictadura")
			t.check(sim.state["politics"]["resistance"] >= 0.0, "resistencia negativa")
		else:
			failed += 1
			t.check(sim.is_game_over(), "autogolpe fallido sin fin de partida")
	t.check(coups > 0 and failed > 0, "el autogolpe debería poder salir bien o mal (éxitos %d, fracasos %d)" % [coups, failed])
	t.log("autogolpes: %d exitosos, %d fallidos" % [coups, failed])

func test_scandal_and_corruption(t) -> void:
	var sim = SimEngine.new()
	sim.new_game("buenos_aires", 9, {"game_over_stops": false, "term_limits": false})
	sim.state["politics"]["corruption"] = 95.0
	sim.state["policy"]["transparency"] = 1.0
	var appr0 = sim.state["politics"]["approval"]
	sim.advance_months(36)
	var scandal: bool = sim.state["politics"]["scandals"] > 0
	t.check(scandal or sim.is_game_over(), "con corrupción 95 y transparencia total debía estallar un escándalo")
	t.check(sim.state["politics"]["approval"] < appr0, "el escándalo no bajó la aprobación")
	t.log("escándalos %d, aprobación %.0f -> %.0f, fin: '%s'" % [sim.state["politics"]["scandals"], appr0, sim.state["politics"]["approval"], sim.state["game_over"]])
