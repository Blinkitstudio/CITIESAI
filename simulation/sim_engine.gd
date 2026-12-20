extends RefCounted
## Motor de simulación de Cities AI (fachada pública).
##
##   var sim = preload("res://simulation/sim_engine.gd").new()
##   sim.new_game("buenos_aires", 1234)
##   sim.district_updated.connect(_on_district)   # datos para el motor gráfico
##   sim.apply_action({"type": "set_tax", "tax": "property", "rate": 0.009})
##   sim.advance_month()
##
## La simulación es determinista: misma ciudad + misma semilla + mismas
## acciones en los mismos meses => mismo resultado. No usa el RNG global, ni
## el reloj, ni nodos, ni recursos gráficos. Ver docs/simulation-api.md.

const Catalog = preload("res://simulation/data/catalog.gd")
const M = preload("res://simulation/core/sim_math.gd")
const Loader = preload("res://simulation/core/city_loader.gd")
const Services = preload("res://simulation/systems/services_system.gd")
const Transport = preload("res://simulation/systems/transport_system.gd")
const Economy = preload("res://simulation/systems/economy_system.gd")
const Population = preload("res://simulation/systems/population_system.gd")
const RealEstate = preload("res://simulation/systems/real_estate_system.gd")
const Investors = preload("res://simulation/systems/investor_system.gd")
const Budget = preload("res://simulation/systems/budget_system.gd")
const Politics = preload("res://simulation/systems/politics_system.gd")
const Elections = preload("res://simulation/systems/election_system.gd")
const Events = preload("res://simulation/systems/event_system.gd")
const Actions = preload("res://simulation/actions.gd")
const Snapshot = preload("res://simulation/api/snapshot_builder.gd")

signal month_advanced(summary: Dictionary)
signal district_updated(district_id: int, data: Dictionary)
signal event_triggered(event: Dictionary)
signal decision_required(decision: Dictionary)
signal construction_started(district_id: int, project: Dictionary)
signal construction_finished(district_id: int, project: Dictionary)
signal construction_cancelled(district_id: int, project: Dictionary)
signal building_abandoned(district_id: int, lot_id: int, building_type: String)
signal transport_line_opened(line: Dictionary)
signal law_voted(bill: Dictionary)
signal election_held(result: Dictionary)
signal game_over(reason: String)
## Todas las notificaciones internas, sin filtrar (para depuración o UI).
signal simulation_signal(data: Dictionary)

var state: Dictionary = {}
var rng = RandomNumberGenerator.new()
var _known_decisions = {}
var _game_over_emitted = false

static func available_cities() -> Array:
	return Loader.available_cities()

func new_game(city_id: String, seed_value: int = 1, options: Dictionary = {}) -> bool:
	var config = Loader.load_config(city_id)
	if config.is_empty():
		return false
	return new_game_from_config(config, seed_value, options)

func new_game_from_config(config: Dictionary, seed_value: int, options: Dictionary = {}) -> bool:
	state = Loader.build_state(config, seed_value, options)
	rng = RandomNumberGenerator.new()
	rng.seed = seed_value
	rng.state = state["rng_state"]
	RealEstate.update_capacity(state)
	Services.init(state)
	Economy.init(state)
	Transport.init(state)
	Economy.post_init(state)
	RealEstate.init(state)
	Population.init(state)
	Budget.init(state)
	Politics.init(state, rng)
	Investors.init(state, rng)
	state["derived"]["event_mods"] = {}
	state["signals"] = []
	state["rng_state"] = rng.state
	_known_decisions = {}
	_game_over_emitted = false
	_record_history()
	return true

## Avanza un mes. Devuelve el resumen de la ciudad.
func advance_month() -> Dictionary:
	if state.is_empty():
		return {}
	if state["game_over"] != "" and state["options"]["game_over_stops"]:
		return get_city_summary()
	rng.state = state["rng_state"]
	_tick()
	state["rng_state"] = rng.state
	_flush_signals()
	var summary = get_city_summary()
	month_advanced.emit(summary)
	return summary

func advance_months(n: int) -> Dictionary:
	var s = {}
	for i in n:
		s = advance_month()
	return s

func _tick() -> void:
	state["month"] += 1
	Events.tick_active(state)
	Events.aggregate_mods(state)
	RealEstate.update_capacity(state)
	Services.update(state)
	Transport.update(state)
	Economy.update(state, rng)
	Population.update(state, rng)
	RealEstate.update(state, rng)
	Investors.update(state, rng)
	Actions.progress_public_works(state)
	Budget.update(state)
	Politics.update(state, rng)
	Elections.update(state, rng)
	Events.update(state, rng)
	Politics.expire_decisions(state, rng)
	if state["budget"]["arrears"] >= 12 and state["game_over"] == "":
		state["game_over"] = "Cesación de pagos prolongada: las finanzas municipales fueron intervenidas"
	while state["news"].size() > 60:
		state["news"].remove_at(0)
	_record_history()

func _record_history() -> void:
	var c = Snapshot.city(state)
	var row = {
		"month": state["month"], "population": c["population"], "unemployment": c["unemployment"],
		"inflation": c["inflation_annual"], "approval": c["politics"]["approval"], "cash": c["budget"]["cash"],
		"debt": c["budget"]["debt"], "balance": c["budget"]["balance"], "gdp": c["gdp_month"], "crime": c["crime"],
		"land_value": c["land_value"], "abandoned": c["abandoned_buildings"], "regime": c["politics"]["regime"],
		"econ": c["mayor"]["econ"], "social": c["mayor"]["social"], "inequality": c["inequality"],
		"investment": c["private_investment"], "projects": state["projects"].size(), "real_wage": c["real_wage"],
	}
	state["history"].append(row)

func _flush_signals() -> void:
	var queue: Array = state["signals"]
	state["signals"] = []
	for s in queue:
		simulation_signal.emit(s)
		match s["type"]:
			"event":
				event_triggered.emit(s["event"])
			"construction_started":
				construction_started.emit(s["district_id"], s["project"])
			"construction_finished":
				construction_finished.emit(s["district_id"], s["project"])
			"construction_cancelled":
				construction_cancelled.emit(s["district_id"], s["project"])
			"building_abandoned":
				building_abandoned.emit(s["district_id"], s["lot_id"], s["building"])
			"transport_line_opened":
				transport_line_opened.emit(s["line"])
			"law_voted":
				law_voted.emit(s["bill"])
			"election_held":
				election_held.emit(s["result"])
	for dec in state["decisions"]:
		if not _known_decisions.has(dec["id"]):
			_known_decisions[dec["id"]] = true
			decision_required.emit(dec.duplicate(true))
	for d in state["districts"]:
		district_updated.emit(d["id"], Snapshot.district(state, d))
	if state["game_over"] != "" and not _game_over_emitted:
		_game_over_emitted = true
		game_over.emit(state["game_over"])

## Aplica una acción del intendente. Ver docs/simulation-api.md (Acciones).
func apply_action(action: Dictionary) -> Dictionary:
	if state.is_empty():
		return {"ok": false, "message": "No hay partida"}
	rng.state = state["rng_state"]
	var r = Actions.submit(state, action, rng)
	state["rng_state"] = rng.state
	if not state["signals"].is_empty():
		_flush_signals()
	return r

# --- Consultas -------------------------------------------------------------

func get_district_snapshot(district_id: int) -> Dictionary:
	if district_id < 0 or district_id >= state["districts"].size():
		return {}
	return Snapshot.district(state, state["districts"][district_id])

func get_district_snapshots() -> Array:
	var out = []
	for d in state["districts"]:
		out.append(Snapshot.district(state, d))
	return out

func get_city_summary() -> Dictionary:
	return Snapshot.city(state)

func get_lots(district_id: int) -> Array:
	if district_id < 0 or district_id >= state["districts"].size():
		return []
	return Snapshot.lots(state, state["districts"][district_id])

func get_pending_decisions() -> Array:
	return state["decisions"].duplicate(true)

func get_history() -> Array:
	return state["history"].duplicate(true)

func get_catalog() -> Dictionary:
	return {
		"buildings": Catalog.BUILDINGS, "ministries": Catalog.MINISTRIES, "economic_models": Catalog.ECONOMIC_MODELS,
		"public_works": Catalog.PUBLIC_WORKS, "promises": Catalog.PROMISES, "law_actions": Catalog.LAW_ACTIONS,
		"police_approaches": Catalog.POLICE_APPROACHES,
	}

func is_game_over() -> bool:
	return state.get("game_over", "") != ""

# --- Guardado / carga --------------------------------------------------------

func to_save_data() -> Dictionary:
	state["rng_state"] = rng.state
	return state.duplicate(true)

func from_save_data(data: Dictionary) -> bool:
	if int(data.get("version", -1)) != Catalog.SAVE_VERSION:
		push_error("Versión de partida incompatible")
		return false
	state = data.duplicate(true)
	rng = RandomNumberGenerator.new()
	rng.seed = int(state["seed"])
	rng.state = state["rng_state"]
	_known_decisions = {}
	for dec in state["decisions"]:
		_known_decisions[dec["id"]] = true
	_game_over_emitted = state["game_over"] != ""
	return true

func save_game(path: String) -> int:
	var f = FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_var(to_save_data())
	f.close()
	return OK

func load_game(path: String) -> int:
	if not FileAccess.file_exists(path):
		return ERR_FILE_NOT_FOUND
	var f = FileAccess.open(path, FileAccess.READ)
	if f == null:
		return FileAccess.get_open_error()
	var data = f.get_var()
	f.close()
	if not (data is Dictionary) or not from_save_data(data):
		return ERR_INVALID_DATA
	return OK

## Huella SHA-256 del estado completo (para verificar determinismo).
func state_hash() -> String:
	state["rng_state"] = rng.state
	var ctx = HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(var_to_bytes(state))
	return ctx.finish().hex_encode()
