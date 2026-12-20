extends RefCounted
## La simulación agregada debe correr holgada en equipos modestos: un mes de
## la ciudad más grande en pocos milisegundos (se calcula una vez por mes,
## nunca por cuadro).

const SimEngine = preload("res://simulation/sim_engine.gd")

func test_month_cost(t) -> void:
	for city in ["buenos_aires", "new_york"]:
		var sim = SimEngine.new()
		var t0 = Time.get_ticks_usec()
		sim.new_game(city, 1, {"term_limits": false, "game_over_stops": false})
		var init_ms = (Time.get_ticks_usec() - t0) / 1000.0
		t0 = Time.get_ticks_usec()
		sim.advance_months(120)
		var per_month = (Time.get_ticks_usec() - t0) / 1000.0 / 120.0
		t.log("%s: inicio %.0f ms, %.1f ms por mes" % [city, init_ms, per_month])
		t.check(per_month < 60.0, "%s tarda %.1f ms por mes" % [city, per_month])
		var bytes = var_to_bytes(sim.to_save_data()).size()
		t.log("%s: partida guardada %.0f KB" % [city, bytes / 1024.0])
		t.check(bytes < 8 * 1024 * 1024, "la partida guardada es demasiado grande")
