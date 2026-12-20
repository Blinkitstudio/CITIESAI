extends RefCounted
## Guardar y cargar continúa exactamente la misma partida.

const SimEngine = preload("res://simulation/sim_engine.gd")

func test_roundtrip_continues_identically(t) -> void:
	var a = SimEngine.new()
	a.new_game("sao_paulo", 21)
	a.apply_action({"type": "set_economic_model", "model": "socialdemocrata"})
	a.advance_months(30)
	var path = "user://cities_ai_test.save"
	t.check(a.save_game(path) == OK, "no se pudo guardar")
	var b = SimEngine.new()
	t.check(b.load_game(path) == OK, "no se pudo cargar")
	t.check(a.state_hash() == b.state_hash(), "el estado cargado difiere del guardado")
	a.advance_months(24)
	b.advance_months(24)
	t.check(a.state_hash() == b.state_hash(), "la partida cargada divergió al continuar")
	t.check(typeof(b.state["month"]) == TYPE_INT, "el mes perdió su tipo entero")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

func test_rejects_bad_file(t) -> void:
	var path = "user://cities_ai_bad.save"
	var f = FileAccess.open(path, FileAccess.WRITE)
	f.store_var({"version": -5})
	f.close()
	var sim = SimEngine.new()
	t.check(sim.load_game(path) != OK, "aceptó una partida de versión incompatible")
	t.check(sim.load_game("user://no_existe.save") == ERR_FILE_NOT_FOUND, "no informó archivo inexistente")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
