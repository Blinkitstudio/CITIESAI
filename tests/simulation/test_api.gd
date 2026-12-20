extends RefCounted
## Contrato de datos con el motor gráfico (docs/simulation-api.md).

const SimEngine = preload("res://simulation/sim_engine.gd")
const REQUIRED = ["district_id", "population", "unemployment", "crime", "education", "land_value", "housing_demand",
	"office_demand", "industrial_demand", "investment", "approval", "construction_projects", "abandoned_buildings"]

func test_district_payload_keys(t) -> void:
	for city in SimEngine.available_cities():
		var sim = SimEngine.new()
		t.check(sim.new_game(city, 3), "no se pudo crear " + city)
		sim.advance_months(2)
		for snap in sim.get_district_snapshots():
			for k in REQUIRED:
				t.check(snap.has(k), "%s: falta %s" % [city, k])
			t.check(snap["construction_projects"] is Array and snap["abandoned_buildings"] is Array, city + ": listas mal tipadas")
			t.check(snap["population"] > 0, city + ": población no positiva")
			t.check(snap["unemployment"] >= 0.0 and snap["unemployment"] <= 1.0, city + ": desempleo fuera de rango")
			for k in ["housing_demand", "office_demand", "industrial_demand"]:
				t.check(snap[k] >= 0.0 and snap[k] <= 1.0, "%s: %s fuera de [0,1]" % [city, k])

func test_signals_and_lots(t) -> void:
	var sim = SimEngine.new()
	sim.new_game("buenos_aires", 4)
	var counts = {"district": 0, "month": 0, "started": 0}
	sim.district_updated.connect(func(_id, data): counts["district"] += 1; t.check(data.has("district_id"), "señal sin district_id"))
	sim.month_advanced.connect(func(_s): counts["month"] += 1)
	sim.construction_started.connect(func(_id, p): counts["started"] += 1; t.check(p.has("lots"), "proyecto sin lotes"))
	sim.advance_months(12)
	t.check(counts["month"] == 12, "month_advanced no se emitió 12 veces")
	t.check(counts["district"] == 12 * sim.state["districts"].size(), "district_updated no cubre todos los distritos")
	var ids = {}
	for d in sim.state["districts"]:
		for lot in sim.get_lots(d["id"]):
			t.check(not ids.has(lot["lot_id"]), "lot_id repetido %d" % lot["lot_id"])
			ids[lot["lot_id"]] = true
	var summary = sim.get_city_summary()
	for k in ["population", "unemployment", "budget", "politics", "services", "transport", "mayor"]:
		t.check(summary.has(k), "resumen sin " + k)
	t.log("señales: %s" % counts)

func test_catalog_and_cities(t) -> void:
	var cities = SimEngine.available_cities()
	for c in ["buenos_aires", "sao_paulo", "new_york", "ciudad_de_mexico", "puerto_sur"]:
		t.check(c in cities, "falta la ciudad " + c)
	var sim = SimEngine.new()
	t.check(not sim.new_game("atlantida", 1), "aceptó una ciudad inexistente")
