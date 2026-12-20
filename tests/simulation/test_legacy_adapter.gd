extends RefCounted
## El adaptador ofrece la interfaz de city.gd sobre el motor nuevo.

const Adapter = preload("res://simulation/adapters/legacy_city_adapter.gd")

func test_shape_matches_city_gd(t) -> void:
	var c = Adapter.new()
	t.check(c.b.size() == 9 and c.b[0].size() == 3, "b no tiene forma 9x3")
	t.check(c.health.size() == 9 and c.growth.size() == 9 and c.built.size() == 9, "health/growth/built mal formados")
	t.check(c.NAMES.size() == 9 and c.JOB.size() == 6 and c.COST.size() == 6 and c.TIME.size() == 6, "constantes mal formadas")
	t.check(c.ending() == "", "la partida empezó terminada")
	for j in 9:
		for n in 3:
			t.check(c.b[j][n] >= 0 and c.b[j][n] <= 100, "b fuera de rango")

func test_start_and_complete_work(t) -> void:
	var c = Adapter.new()
	t.check(c.available(4, 0), "no se puede pavimentar el Centro")
	c.start(4, 0)
	t.check(c.jobs.has(4), "la obra no figura en jobs")
	t.check(not c.available(4, 1), "se permitió una segunda obra simultánea en el mismo barrio")
	c.advance()
	t.check(c.built[4][0] == 1, "el pavimento no figura como construido")
	t.check(c.q == 1, "q no avanzó un trimestre")

func test_direct_mutations_from_main(t) -> void:
	var c = Adapter.new()
	c.mode = 2
	c.cash -= 10
	c.deals.append(0)
	c.cash -= 18
	var expected = c.cash
	c.sync_actions()
	t.check(c.engine.state["policy"]["economic_model"] == "comunismo", "el cambio de modo no llegó al motor")
	t.check(c.engine.state["policy"]["trade_agreements"].size() == 1, "el acuerdo comercial no llegó al motor")
	t.near(c.cash, expected, 1.0, "el costo se cobró dos veces")
	c.connect_bus(0, 8)
	t.check(c.lines.size() == 1, "no se creó la línea de bus")
	c.advance()
	t.check(c.q == 1 and c.ending() == "" or c.ending() != "", "advance falló")
