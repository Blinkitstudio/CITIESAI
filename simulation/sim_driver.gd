extends Node
## Nodo opcional para usar el motor dentro de una escena. Avanza la simulación
## con un Timer (nunca por cuadro): por defecto un mes cada 2 segundos.
## La lógica sigue en sim_engine.gd; este nodo sólo marca el tiempo y reenvía
## las señales del motor.
##
##   var driver = preload("res://simulation/sim_driver.gd").new()
##   add_child(driver)
##   driver.start_game("buenos_aires", 1234)
##   driver.engine.district_updated.connect(_on_district_updated)

const SimEngine = preload("res://simulation/sim_engine.gd")

## Segundos reales por mes simulado (con speed = 1).
@export var seconds_per_month: float = 2.0
## Multiplicador de velocidad: 0 pausa; 1, 2, 4… acelera.
@export var speed: float = 1.0:
	set(v):
		speed = maxf(v, 0.0)
		_update_timer()
## Pausar automáticamente cuando aparece una decisión pendiente.
@export var pause_on_decision: bool = true

var engine = SimEngine.new()
var paused: bool = true:
	set(v):
		paused = v
		_update_timer()
var _timer: Timer

func _ready() -> void:
	_timer = Timer.new()
	_timer.one_shot = false
	_timer.timeout.connect(_on_tick)
	add_child(_timer)
	engine.decision_required.connect(_on_decision)
	engine.game_over.connect(func(_r): paused = true)
	_update_timer()

func start_game(city_id: String, seed_value: int = 1, options: Dictionary = {}) -> bool:
	var ok: bool = engine.new_game(city_id, seed_value, options)
	paused = not ok
	return ok

func step() -> Dictionary:
	return engine.advance_month()

func _on_tick() -> void:
	if not paused and not engine.state.is_empty():
		engine.advance_month()

func _on_decision(_d: Dictionary) -> void:
	if pause_on_decision:
		paused = true

func _update_timer() -> void:
	if _timer == null:
		return
	if paused or speed <= 0.0:
		_timer.stop()
	else:
		_timer.wait_time = maxf(seconds_per_month / speed, 0.05)
		if _timer.is_stopped():
			_timer.start()
