extends RefCounted
## Misma ciudad + misma semilla + mismas acciones => mismo estado.

const SimEngine = preload("res://simulation/sim_engine.gd")

func _play(seed_value: int) -> String:
	var sim = SimEngine.new()
	sim.new_game("buenos_aires", seed_value)
	for m in 30:
		if m == 3:
			sim.apply_action({"type": "set_tax", "tax": "commercial", "rate": 0.03})
		if m == 5:
			sim.apply_action({"type": "public_work", "kind": "escuela", "district": 7})
		if m == 8:
			sim.apply_action({"type": "set_police_approach", "approach": "comunitaria"})
		sim.advance_month()
	return sim.state_hash()

func test_same_seed_same_result(t) -> void:
	var a = _play(11)
	var b = _play(11)
	t.check(a == b, "dos partidas con la misma semilla divergieron")

func test_different_seed_differs(t) -> void:
	t.check(_play(11) != _play(12), "semillas distintas dieron el mismo estado")

func test_no_global_rng_dependency(t) -> void:
	seed(999)
	var a = _play(5)
	seed(123456)
	randi()
	var b = _play(5)
	t.check(a == b, "el resultado depende del RNG global")
