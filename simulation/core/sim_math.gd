extends RefCounted
## Utilidades numéricas puras (sin estado). Todas las funciones son deterministas
## y nunca usan el generador aleatorio global de Godot.

static func clamp01(x: float) -> float:
	return clampf(x, 0.0, 1.0)

static func approach(current: float, target: float, rate: float) -> float:
	return current + (target - current) * rate

static func sigmoid(x: float) -> float:
	return 1.0 / (1.0 + exp(-clampf(x, -40.0, 40.0)))

static func safe_div(a: float, b: float, fallback: float = 0.0) -> float:
	return a / b if absf(b) > 1e-9 else fallback

## (value / base) ^ exponent, protegido contra ceros.
static func rel(value: float, base: float, exponent: float = 1.0) -> float:
	if base <= 1e-9:
		return 1.0
	return pow(maxf(value, 1e-6) / base, exponent)

static func safe_log(x: float) -> float:
	return log(maxf(x, 1e-6))

## Elige un índice con probabilidad proporcional al peso usando el RNG de la partida.
static func weighted_pick(rng: RandomNumberGenerator, weights: Array) -> int:
	var total = 0.0
	for w in weights:
		total += maxf(0.0, float(w))
	if weights.is_empty():
		return -1
	if total <= 0.0:
		return rng.randi_range(0, weights.size() - 1)
	var r = rng.randf() * total
	for i in weights.size():
		r -= maxf(0.0, float(weights[i]))
		if r <= 0.0:
			return i
	return weights.size() - 1

## Mezcla determinista (Fisher-Yates) con el RNG de la partida.
static func shuffle(rng: RandomNumberGenerator, arr: Array) -> void:
	for i in range(arr.size() - 1, 0, -1):
		var j = rng.randi_range(0, i)
		var tmp = arr[i]
		arr[i] = arr[j]
		arr[j] = tmp

## Reparto de bancas por el sistema D'Hondt. votes: {party_id: votos}.
static func dhondt(votes: Dictionary, seats: int, threshold: float = 0.03) -> Dictionary:
	var total = 0.0
	for k in votes:
		total += float(votes[k])
	var result = {}
	var eligible = []
	for k in votes:
		result[k] = 0
		if total > 0.0 and float(votes[k]) / total >= threshold:
			eligible.append(k)
	if eligible.is_empty():
		eligible = votes.keys()
	for s in seats:
		var best = eligible[0]
		var best_q = -1.0
		for k in eligible:
			var q = float(votes[k]) / float(result[k] + 1)
			if q > best_q:
				best_q = q
				best = k
		result[best] += 1
	return result

## Gini aproximado sobre pares [ingreso_per_capita, población].
static func gini(pairs: Array) -> float:
	var items = pairs.duplicate()
	items.sort_custom(func(a, b): return a[0] < b[0] if a[0] != b[0] else a[1] < b[1])
	var pop_total = 0.0
	var inc_total = 0.0
	for p in items:
		pop_total += p[1]
		inc_total += p[0] * p[1]
	if pop_total <= 0.0 or inc_total <= 0.0:
		return 0.0
	var cum_inc = 0.0
	var area = 0.0
	for p in items:
		var dp: float = p[1] / pop_total
		var di: float = p[0] * p[1] / inc_total
		area += dp * (cum_inc * 2.0 + di)
		cum_inc += di
	return clampf(1.0 - area, 0.0, 1.0)

## Agrega un valor a un historial acotado.
static func push_hist(arr: Array, value, max_len: int) -> void:
	arr.append(value)
	while arr.size() > max_len:
		arr.remove_at(0)

## Valor de hace `months` meses en un historial (o el más antiguo disponible).
static func hist_ago(arr: Array, months: int, fallback):
	if arr.is_empty():
		return fallback
	var idx = arr.size() - 1 - months
	return arr[maxi(idx, 0)]
