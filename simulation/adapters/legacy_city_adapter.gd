extends RefCounted
## Adaptador entre el motor nuevo (simulation/sim_engine.gd) y la interfaz del
## prototipo (city.gd / main.gd). Expone los mismos campos y métodos que
## city.gd, así main.gd puede cambiar
##     const City = preload("res://city.gd")
## por
##     const City = preload("res://simulation/adapters/legacy_city_adapter.gd")
## sin tocar el resto. city.gd no se modifica.
##
## Correspondencias:
##   b[j] = [educación, delito, transporte(accesibilidad)]  (0-100)
##   health[j] = estado medio de los edificios; growth[j] = desarrollo (valor del suelo real)
##   jobs[j] = [obra, trimestres restantes]; built[j][k] = obra k terminada (k < 5)
##   cash, income() = caja y saldo trimestral del motor; q = trimestre (3 meses)
##   mode 0/1/2 = privatizacion_total / mixta / comunismo
##   dictatorship, conflict = régimen y resistencia del motor
##   advance() = avanza 3 meses
## main.gd modifica directamente mode, cash, dictatorship y deals: el adaptador
## detecta esos cambios en el siguiente advance() (o al llamar sync_actions())
## y los traduce en acciones del motor.

const SimEngine = preload("res://simulation/sim_engine.gd")
const Catalog = preload("res://simulation/data/catalog.gd")

const NAMES = ["Los Pinos", "Norte", "Mirador", "Oeste", "Centro", "Puerto", "El Prado", "Estación", "Ribera"]
const JOB = ["Pavimento", "Parque", "Viviendas", "Escuela", "Prevención", "Reparaciones"]
const WORK_KIND = ["pavimento", "parque", "vivienda_social", "escuela", "prevencion", "reparaciones"]
const MODES = ["Privatización total", "Economía mixta", "Comunismo"]
const MODE_MODEL = ["privatizacion_total", "mixta", "comunismo"]
const DEAL_PARTNERS = ["Bahía Azul", "Santa Clara"]

var engine = SimEngine.new()
var COST = [16, 12, 22, 14, 9, 7]
var TIME = [2, 2, 3, 2, 1, 1]
var b = []
var health = []
var growth = []
var jobs = {}
var built = []
var lines = []
var deals = []
var cash = 120
var q = 0
var mode = 1
var dictatorship = false
var conflict = 0
var news = "Elegí un barrio. Las grúas indican obras en curso."

var _last = {}

func _init(city_id: String = "puerto_sur", seed_value: int = 1, options: Dictionary = {}) -> void:
	var opts = {"institutions": "simplificado"}
	opts.merge(options, true)
	engine.new_game(city_id, seed_value, opts)
	_sync_from_engine()

func _district_count() -> int:
	return mini(9, engine.state["districts"].size())

func _sync_from_engine() -> void:
	var st: Dictionary = engine.state
	var pi: float = st["economy"]["price_index"]
	var lv_max = 1.0
	for d in st["districts"]:
		lv_max = maxf(lv_max, d["lv0"])
	b = []
	health = []
	growth = []
	built = []
	jobs = {}
	for j in 9:
		if j >= _district_count():
			b.append([0, 0, 0])
			health.append(0)
			growth.append(0)
			built.append([0, 0, 0, 0, 0])
			continue
		var d: Dictionary = st["districts"][j]
		b.append([clampi(roundi(d["education"]), 0, 100), clampi(roundi(d["crime"]), 0, 100), clampi(roundi(d["access"] * 100.0), 0, 100)])
		var cond = 0.0
		var n = 0
		for lot in d["lots"]:
			if lot["type"] != "vacant":
				cond += lot["cond"]
				n += 1
		health.append(clampi(roundi(cond / n) if n > 0 else 0, 0, 100))
		growth.append(clampi(roundi(100.0 * d["lv"] / pi / lv_max), 0, 100))
		built.append([0, 0, 0, 0, 0])
	for p in st["public_projects"]:
		var k: int = WORK_KIND.find(p["kind"])
		var j: int = p["district"]
		if k < 0 or j >= 9:
			continue
		if p["done"]:
			if k < 5:
				built[j][k] = 1
		elif not jobs.has(j):
			jobs[j] = [k, maxi(1, ceili(p["months_left"] / 3.0))]
	for p in st["projects"]:
		if p["public"] and p["district"] < 9 and not jobs.has(p["district"]):
			jobs[p["district"]] = [2, maxi(1, ceili(p["months_left"] / 3.0))]
	for k in WORK_KIND.size():
		var w: Dictionary = Catalog.PUBLIC_WORKS[WORK_KIND[k]]
		COST[k] = maxi(1, roundi(float(w["cost"]) * st["city"]["cost_scale"] * st["economy"]["price_index"]))
		TIME[k] = maxi(1, ceili((12 if k == 2 else int(w["months"])) / 3.0))
	cash = roundi(st["budget"]["cash"])
	q = st["month"] / 3
	var model: String = st["policy"]["economic_model"]
	mode = 0 if model == "privatizacion_total" else (2 if model in ["comunismo", "socialismo"] else 1)
	dictatorship = st["politics"]["regime"] == "dictadura"
	conflict = clampi(roundi(st["politics"]["resistance"]), 0, 100)
	if not st["news"].is_empty():
		news = st["news"][-1]["text"]
	_last = {"mode": mode, "dictatorship": dictatorship, "deals": deals.size(), "cash": cash}

## Traduce los cambios que main.gd hace directamente sobre los campos.
func sync_actions() -> void:
	if _last.is_empty():
		return
	var st: Dictionary = engine.state
	var cash_delta: int = cash - int(_last["cash"])
	var before: float = st["budget"]["cash"]
	if mode != _last["mode"]:
		engine.apply_action({"type": "set_economic_model", "model": MODE_MODEL[clampi(mode, 0, 2)]})
	if dictatorship != _last["dictatorship"]:
		engine.apply_action({"type": "self_coup" if dictatorship else "restore_democracy"})
	while deals.size() > int(_last["deals"]):
		var n: int = int(deals[int(_last["deals"])])
		engine.apply_action({"type": "sign_trade_agreement", "partner": DEAL_PARTNERS[n % DEAL_PARTNERS.size()]})
		_last["deals"] += 1
	# main.gd ya cobró esas acciones en city.cash: se respeta su costo y no se
	# cobra dos veces.
	st["budget"]["cash"] = before + cash_delta
	_sync_from_engine()

func income() -> int:
	return roundi(engine.state["budget"]["balance"] * 3.0)

func score() -> int:
	return roundi(engine.state["politics"]["approval"])

func ending() -> String:
	return engine.state["game_over"]

func available(j: int, k: int) -> bool:
	return ending() == "" and j < _district_count() and not jobs.has(j) and cash >= COST[k] and (k >= 3 or built[j][k] == 0)

func start(j: int, k: int) -> void:
	if not available(j, k):
		return
	var r: Dictionary = engine.apply_action({"type": "public_work", "kind": WORK_KIND[k], "district": j})
	_sync_from_engine()
	news = NAMES[j] + " · " + JOB[k] + (" en marcha." if r["ok"] else ": " + r["message"])

func connect_bus(a: int, z: int) -> void:
	if a == z or [a, z] in lines or [z, a] in lines or cash < 20 or ending() != "":
		news = "Elegí dos barrios distintos sin línea directa."
		return
	var r: Dictionary = engine.apply_action({"type": "build_transport", "mode": "bus", "stops": [a, z], "name": "Bus %s — %s" % [NAMES[a], NAMES[z]]})
	if r["ok"]:
		lines.append([a, z])
	_sync_from_engine()
	news = (NAMES[a] + " — " + NAMES[z] + " · Nueva línea.") if r["ok"] else r["message"]

func advance() -> void:
	if ending() != "":
		return
	sync_actions()
	engine.advance_months(3)
	_sync_from_engine()

## Guardado del motor completo (main.gd guarda sólo los campos legados).
func save_engine(path: String) -> int:
	return engine.save_game(path)

func load_engine(path: String) -> int:
	var err: int = engine.load_game(path)
	if err == OK:
		_sync_from_engine()
	return err
