extends SceneTree
## Corre todas las pruebas de la simulación:
##   godot --headless --path . --script tests/simulation/run_all.gd
## Opcional: filtrar por nombre de archivo, p. ej.
##   godot --headless --path . --script tests/simulation/run_all.gd -- determinism
## Sale con código 1 si alguna prueba falla.

const TESTS = [
	"res://tests/simulation/test_determinism.gd",
	"res://tests/simulation/test_api.gd",
	"res://tests/simulation/test_save_load.gd",
	"res://tests/simulation/test_actions.gd",
	"res://tests/simulation/test_politics.gd",
	"res://tests/simulation/test_real_estate.gd",
	"res://tests/simulation/test_legacy_adapter.gd",
	"res://tests/simulation/test_balance_10y.gd",
	"res://tests/simulation/test_divergence.gd",
	"res://tests/simulation/test_performance.gd",
	"res://tests/simulation/test_mayor_ui.gd",
]

class T:
	var failures = 0
	var checks = 0
	var current = ""
	func check(cond: bool, msg: String) -> void:
		checks += 1
		if not cond:
			failures += 1
			print("    FALLA [%s] %s" % [current, msg])
	func near(a: float, b: float, tol: float, msg: String) -> void:
		check(absf(a - b) <= tol, "%s (%.4f vs %.4f)" % [msg, a, b])
	func finite(v, msg: String) -> void:
		check(typeof(v) in [TYPE_INT, TYPE_FLOAT] and not is_nan(float(v)) and not is_inf(float(v)), msg + " no es finito: " + str(v))
	func log(msg: String) -> void:
		print("    " + msg)

func _init() -> void:
	var filter = ""
	var args = OS.get_cmdline_user_args()
	if args.size() > 0:
		filter = args[0]
	var t = T.new()
	var t0 = Time.get_ticks_msec()
	var ran = 0
	for path in TESTS:
		if filter != "" and not filter in path:
			continue
		var script = load(path)
		if script == null:
			t.current = path
			t.check(false, "no se pudo cargar")
			continue
		var inst = script.new()
		for m in inst.get_method_list():
			var name: String = m["name"]
			if not name.begins_with("test_"):
				continue
			t.current = path.get_file().get_basename() + "." + name
			var before = t.failures
			var checks0 = t.checks
			var s0 = Time.get_ticks_msec()
			inst.call(name, t)
			if t.checks == checks0:
				t.check(false, "la prueba no llegó a verificar nada (¿error de script?)")
			ran += 1
			print("%s %s (%d ms)" % ["ok   " if t.failures == before else "FALLÓ", t.current, Time.get_ticks_msec() - s0])
	print("\n%d pruebas, %d verificaciones, %d fallas, %.1f s" % [ran, t.checks, t.failures, (Time.get_ticks_msec() - t0) / 1000.0])
	quit(1 if t.failures > 0 or ran == 0 else 0)
