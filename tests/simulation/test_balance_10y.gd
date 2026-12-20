extends RefCounted
## Balance económico automatizado: 10 años sin intervención en cada ciudad y
## varias semillas. La ciudad debe seguir siendo plausible (sin NaN, sin
## explosiones ni colapsos sin causa).

const SimEngine = preload("res://simulation/sim_engine.gd")

func _check_state(t, sim, label: String) -> void:
	var s = sim.get_city_summary()
	for k in ["population", "unemployment", "inflation_annual", "gdp_month", "land_value", "crime", "real_wage"]:
		t.finite(s[k], label + " " + k)
	for k in ["cash", "debt", "revenue", "expenses"]:
		t.finite(s["budget"][k], label + " budget." + k)
	t.check(s["unemployment"] >= 0.01 and s["unemployment"] <= 0.3, "%s desempleo %.3f fuera de rango" % [label, s["unemployment"]])
	t.check(s["inflation_annual"] > -0.05 and s["inflation_annual"] < 0.6, "%s inflación %.3f fuera de rango" % [label, s["inflation_annual"]])
	t.check(s["real_wage"] > 0.7 and s["real_wage"] < 1.5, "%s salario real %.3f fuera de rango" % [label, s["real_wage"]])
	t.check(s["politics"]["approval"] >= 0 and s["politics"]["approval"] <= 100, label + " aprobación fuera de rango")
	t.check(s["budget"]["debt"] >= 0.0, label + " deuda negativa")
	for d in sim.get_district_snapshots():
		t.check(d["crime"] >= 0 and d["crime"] <= 100, label + " delito fuera de rango")
		t.check(d["land_value"] > 0, label + " valor del suelo no positivo")
		t.check(d["population"] > 0, label + " distrito vacío")

func test_ten_years_all_cities(t) -> void:
	for city in SimEngine.available_cities():
		for seed_value in [1, 2, 3]:
			var sim = SimEngine.new()
			sim.new_game(city, seed_value, {"term_limits": false, "game_over_stops": false})
			var pop0 = sim.get_city_summary()["population"]
			var gdp0 = sim.get_city_summary()["gdp_month"]
			sim.advance_months(120)
			var label = "%s/%d" % [city, seed_value]
			_check_state(t, sim, label)
			var s = sim.get_city_summary()
			var pr = float(s["population"]) / pop0
			t.check(pr > 0.85 and pr < 1.2, "%s población cambió %.2fx sin intervención" % [label, pr])
			var real_gdp = s["gdp_month"] / s["price_index"] / gdp0
			t.check(real_gdp > 0.75 and real_gdp < 1.6, "%s PBI real %.2fx sin intervención" % [label, real_gdp])
			t.log("%-18s pop %.3fx  u %.1f%%  infl %.1f%%  PBI real %.2fx  caja %.0f  deuda %.0f  aprob %d  abandonados %d  fin '%s'" % [label, pr,
				s["unemployment"] * 100.0, s["inflation_annual"] * 100.0, real_gdp, s["budget"]["cash"], s["budget"]["debt"],
				s["politics"]["approval"], s["abandoned_buildings"], s["game_over"]])

func test_extreme_models_stay_finite(t) -> void:
	for model in ["privatizacion_total", "liberal", "socialdemocrata", "socialismo", "comunismo"]:
		var sim = SimEngine.new()
		sim.new_game("buenos_aires", 4, {"institutions": "simplificado", "term_limits": false, "game_over_stops": false})
		sim.apply_action({"type": "set_economic_model", "model": model})
		sim.advance_months(120)
		_check_state(t, sim, "modelo " + model)
		var s = sim.get_city_summary()
		t.log("%-20s u %.1f%%  infl %.1f%%  salario real %.2f  desigualdad %.3f  inversión %.1f  caja %.0f  aprob %d  régimen %s  fin '%s'" % [model,
			s["unemployment"] * 100.0, s["inflation_annual"] * 100.0, s["real_wage"], s["inequality"], s["private_investment"],
			s["budget"]["cash"], s["politics"]["approval"], s["politics"]["regime"], s["game_over"]])
