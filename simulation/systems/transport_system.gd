extends RefCounted
## Demanda de transporte agregada por distrito.
## Red vial (autos, colectivos, BRT) + red ferroviaria (subte, tren).
## Cada mes: tiempos por modo (Floyd-Warshall, N ≤ ~20), viajes al trabajo por
## modelo gravitacional, elección modal logit (tiempo, tarifa, peaje, auto
## propio), carga de autos en la red, congestión, accesibilidad al empleo,
## ingresos por tarifas y peajes. La representación gráfica es de Codex.

const Catalog = preload("res://simulation/data/catalog.gd")
const M = preload("res://simulation/core/sim_math.gd")

const INF := 1e9
const BETA := 1.0 / 30.0
const PEAK := 0.12
const MODE_SPEED := {"subway": 34.0, "train": 42.0}

static func edge_index(state: Dictionary, a: int, b: int) -> int:
	return int(state["transport"]["lookup"].get("%d-%d" % [mini(a, b), maxi(a, b)], -1))

## Camino más corto en km entre dos distritos (lista de índices de aristas).
static func road_path(state: Dictionary, from: int, to: int) -> Array:
	var n: int = state["districts"].size()
	var dist = []
	var prev = []
	var done = []
	for i in n:
		dist.append(INF)
		prev.append(-1)
		done.append(false)
	dist[from] = 0.0
	for _iter in n:
		var u = -1
		var best = INF
		for i in n:
			if not done[i] and dist[i] < best:
				best = dist[i]
				u = i
		if u == -1:
			break
		done[u] = true
		for pair in state["districts"][u]["neighbors"]:
			var v = int(pair[0])
			var nd: float = dist[u] + float(pair[1])
			if nd < dist[v]:
				dist[v] = nd
				prev[v] = u
	var path = []
	var cur = to
	while cur != from and cur != -1:
		var p: int = prev[cur]
		if p == -1:
			return []
		path.push_front(edge_index(state, p, cur))
		cur = p
	return path

static func line_segments(state: Dictionary, stops: Array) -> Array:
	var segs = []
	for i in range(stops.size() - 1):
		for e in road_path(state, int(stops[i]), int(stops[i + 1])):
			if not (e in segs):
				segs.append(e)
	return segs

static func line_km(state: Dictionary, line: Dictionary) -> float:
	var km = 0.0
	for e in line["segments"]:
		km += state["transport"]["edges"][e]["km"]
	return km

static func init(state: Dictionary) -> void:
	var tr: Dictionary = state["transport"]
	for line in tr["lines"]:
		line["segments"] = line_segments(state, line["stops"])
		if line["mode"] == "brt":
			for e in line["segments"]:
				tr["edges"][e]["brt"] = true
	# Distancias en km para costos de viaje.
	var n: int = state["districts"].size()
	var dk = _matrix(n, INF)
	for i in n:
		dk[i][i] = 1.5
	for e in tr["edges"]:
		dk[e["a"]][e["b"]] = e["km"]
		dk[e["b"]][e["a"]] = e["km"]
	_floyd(dk, null)
	tr["dist_km"] = dk
	for e in tr["edges"]:
		e["capacity"] = 1e12
	update(state, true)
	var vc0: float = float(state["city"]["car"].get("congestion", 0.8))
	for e in tr["edges"]:
		e["capacity"] = maxf(e["load"] / vc0, 50.0)
		e["capacity0"] = e["capacity"]
		e["vc"] = e["load"] / e["capacity"]
	update(state, true)
	for d in state["districts"]:
		d["access0"] = d["access"]
		d["traffic0"] = maxf(d["traffic"], 1e-6)
		d["cong0"] = d["congestion"]
		d["commute0"] = d["commute"]
	state["baseline"]["ridership"] = tr["ridership"]

static func _matrix(n: int, v: float) -> Array:
	var m = []
	for i in n:
		var row = []
		row.resize(n)
		row.fill(v)
		m.append(row)
	return m

static func _floyd(dist: Array, nxt) -> void:
	var n = dist.size()
	for k in n:
		var dk: Array = dist[k]
		for i in n:
			var di: Array = dist[i]
			var dik: float = di[k]
			if dik >= INF:
				continue
			for j in n:
				var alt: float = dik + dk[j]
				if alt < di[j]:
					di[j] = alt
					if nxt != null:
						nxt[i][j] = nxt[i][k]

static func update(state: Dictionary, calibrating: bool = false) -> void:
	var tr: Dictionary = state["transport"]
	var districts: Array = state["districts"]
	var n = districts.size()
	var city: Dictionary = state["city"]
	var car_cfg: Dictionary = city["car"]
	var tr_cfg: Dictionary = city["transit"]
	var q_tr: float = state["services"]["transport"]["quality"]
	var strike: bool = state["services"]["transport"]["strike"] > 0
	var econ: Dictionary = state["economy"]
	var policy: Dictionary = state["policy"]
	var mods: Dictionary = state["derived"].get("event_mods", {})
	var car_speed = float(car_cfg.get("speed", 28.0))
	var bus_speed = float(tr_cfg.get("bus_speed", 16.0)) * (0.75 + 0.5 * q_tr)
	var bus_freq = (4.0 + 16.0 * q_tr) * (0.3 if strike else 1.0)
	var rail_speed = float(tr_cfg.get("rail_speed", 34.0))
	# Líneas en obra.
	if not calibrating:
		for line in tr["lines"]:
			if line["status"] == "en_obra":
				line["months_left"] -= 1
				if line["months_left"] <= 0:
					line["status"] = "activa"
					line["built_month"] = state["month"]
					for e in line["segments"]:
						if line["mode"] == "brt":
							tr["edges"][e]["brt"] = true
					state["signals"].append({"type": "transport_line_opened", "line": line.duplicate(true)})
					state["news"].append({"month": state["month"], "text": "Se inauguró la línea %s." % line["name"]})
	# Mejor tiempo ferroviario por arista y frecuencia máxima por distrito.
	var rail_time = {}
	var freq_at = []
	freq_at.resize(n)
	freq_at.fill(bus_freq)
	for line in tr["lines"]:
		if line["status"] != "activa":
			continue
		var mode: String = line["mode"]
		var f: float = line["freq"] * (0.3 if strike else 1.0) * (0.7 + 0.6 * q_tr)
		for s in line["stops"]:
			freq_at[s] = maxf(freq_at[s], f)
		if mode == "subway" or mode == "train":
			var sp: float = rail_speed * (1.2 if mode == "train" else 1.0)
			for e in line["segments"]:
				var t: float = tr["edges"][e]["km"] / sp * 60.0
				rail_time[e] = minf(float(rail_time.get(e, INF)), t)
	var car = _matrix(n, INF)
	var tra = _matrix(n, INF)
	var nxt = []
	for i in n:
		var row = []
		row.resize(n)
		row.fill(-1)
		nxt.append(row)
		car[i][i] = 8.0
		tra[i][i] = 12.0
		nxt[i][i] = i
	var infra_avg = []
	for d in districts:
		infra_avg.append(d["infra"] / d["infra0"])
	for idx in tr["edges"].size():
		var e: Dictionary = tr["edges"][idx]
		var vc: float = e["vc"]
		var tc: float = e["km"] / car_speed * 60.0 * (1.0 + 0.6 * vc * vc)
		var tb: float = e["km"] / bus_speed * 60.0 * (1.0 + (0.12 if e["brt"] else 0.35) * vc * vc) * (0.75 if e["brt"] else 1.0)
		var tt: float = minf(tb, float(rail_time.get(idx, INF)))
		car[e["a"]][e["b"]] = tc
		car[e["b"]][e["a"]] = tc
		tra[e["a"]][e["b"]] = tt
		tra[e["b"]][e["a"]] = tt
		nxt[e["a"]][e["b"]] = e["b"]
		nxt[e["b"]][e["a"]] = e["a"]
	_floyd(car, nxt)
	_floyd(tra, null)
	# Trabajadores (origen) y empleos (destino).
	var workers = []
	var jobs = []
	var ownership = []
	for d in districts:
		var w = 0.0
		var own = 0.0
		var pop = 0.0
		for g in d["groups"]:
			w += g["pop"] * Catalog.PARTICIPATION[g["age"]] * (1.0 - g["unemp"])
			own += g["pop"] * Catalog.CAR_OWNERSHIP[g["cls"]]
			pop += g["pop"]
		workers.append(w)
		ownership.append(own / maxf(pop, 1.0))
		jobs.append(maxf(float(d.get("jobs_total", d["population"] * 0.4)), 1.0))
	var vot: float = float(city["wages"]["media"]) * econ["wage_index"] / (176.0 * 60.0)
	var price: float = econ["price_index"]
	var fare: float = policy["fare"]
	var toll: float = policy["toll"]
	var cost_km: float = float(car_cfg.get("cost_km", 0.2)) * price
	var parking: float = float(car_cfg.get("parking", 2.0)) * price
	var toll_zone: Array = city["toll_zone"]
	var dk: Array = tr["dist_km"]
	var loads = []
	loads.resize(tr["edges"].size())
	loads.fill(0.0)
	var ridership = 0.0
	var toll_trips = 0.0
	var car_trips = 0.0
	var total_trips = 0.0
	var total_time = 0.0
	var crowd: float = (1.0 - q_tr) * 12.0 + float(mods.get("transit_penalty", 0.0))
	for i in n:
		var denom = 0.0
		var t_row = []
		var s_row = []
		for j in n:
			var wait: float = 30.0 / maxf(freq_at[i], 0.5)
			var t_tr: float = tra[i][j] + wait
			var is_toll: bool = (j in toll_zone) and not (i in toll_zone)
			var car_cost: float = dk[i][j] * cost_km + (toll * price if is_toll else 0.0) + (parking if j in toll_zone else 0.0)
			var u_car: float = car[i][j] + car_cost / maxf(vot, 1e-4)
			var u_tr: float = t_tr + fare * price / maxf(vot, 1e-4) + crowd
			var s: float = ownership[i] * M.sigmoid(0.12 * (u_tr - u_car)) * 1.4
			s = clampf(s, 0.0, 0.95)
			var t: float = s * car[i][j] + (1.0 - s) * t_tr
			t_row.append(t)
			s_row.append(s)
			denom += jobs[j] * exp(-BETA * t)
		var jobs_total = 0.0
		for j in n:
			jobs_total += jobs[j]
		var d: Dictionary = districts[i]
		d["access"] = clampf(denom / maxf(jobs_total, 1.0), 0.0, 1.0)
		var flow_sum = 0.0
		var time_sum = 0.0
		var car_sum = 0.0
		for j in n:
			var flow: float = workers[i] * jobs[j] * exp(-BETA * t_row[j]) / maxf(denom, 1e-9)
			flow_sum += flow
			time_sum += flow * t_row[j]
			var cars: float = flow * s_row[j]
			car_sum += cars
			ridership += (flow - cars) * 44.0
			if (j in toll_zone) and not (i in toll_zone):
				toll_trips += cars * 44.0
			if i != j:
				var cur = i
				var guard = 0
				while cur != j and guard < n:
					var nx: int = nxt[cur][j]
					if nx < 0:
						break
					var ei = edge_index(state, cur, nx)
					if ei >= 0:
						loads[ei] += cars * PEAK
					cur = nx
					guard += 1
		d["commute"] = time_sum / maxf(flow_sum, 1.0)
		d["car_share"] = car_sum / maxf(flow_sum, 1.0)
		car_trips += car_sum
		total_trips += flow_sum
		total_time += time_sum
	# Congestión por arista y por distrito.
	for idx in tr["edges"].size():
		var e: Dictionary = tr["edges"][idx]
		e["load"] = loads[idx]
		if calibrating:
			e["vc"] = loads[idx] / e["capacity"]
			continue
		var cap_factor: float = (infra_avg[e["a"]] + infra_avg[e["b"]]) * 0.5
		cap_factor *= 1.0 + e["road_bonus"] + (districts[e["a"]]["mods"]["road"] + districts[e["b"]]["mods"]["road"]) * 0.5
		var vc_new: float = loads[idx] / maxf(e["capacity"] * clampf(cap_factor, 0.3, 2.0), 1.0)
		e["vc"] = M.approach(e["vc"], clampf(vc_new, 0.0, 3.0), 0.5)
	for d in districts:
		var cong = 0.0
		var traffic = 0.0
		var cnt = 0
		for pair in d["neighbors"]:
			var e: Dictionary = tr["edges"][edge_index(state, d["id"], int(pair[0]))]
			cong += e["vc"]
			traffic += e["load"] * e["km"]
			cnt += 1
		d["congestion"] = clampf(cong / maxf(cnt, 1), 0.0, 3.0)
		d["traffic"] = traffic * 0.5 + 1.0
	tr["ridership"] = ridership
	tr["car_share"] = car_trips / maxf(total_trips, 1.0)
	tr["commute"] = total_time / maxf(total_trips, 1.0)
	tr["fare_revenue"] = ridership * fare * price * 0.9 / 1e6
	tr["toll_revenue"] = toll_trips * toll * price / 1e6

## Costo de construir una línea: (M, meses).
static func line_cost(state: Dictionary, mode: String, km: float) -> Array:
	var scale: float = state["city"]["cost_scale"]
	match mode:
		"subway":
			return [km * 120.0 * scale, int(clampf(18.0 + km * 2.5, 18, 60))]
		"train":
			return [km * 45.0 * scale, int(clampf(12.0 + km * 1.5, 12, 40))]
		"brt":
			return [km * 6.0 * scale, int(clampf(4.0 + km * 0.5, 4, 14))]
	return [km * 0.8 * scale, 1]

static func add_line(state: Dictionary, mode: String, stops: Array, name: String) -> Dictionary:
	var tr: Dictionary = state["transport"]
	var segs = line_segments(state, stops)
	if segs.is_empty():
		return {}
	var line = {"id": "N%d" % tr["next_line"], "name": name, "mode": mode, "stops": stops.duplicate(), "segments": segs,
		"freq": {"bus": 10.0, "brt": 20.0, "subway": 14.0, "train": 6.0}.get(mode, 8.0), "status": "en_obra", "months_left": 1, "built_month": -1}
	tr["next_line"] += 1
	var km = 0.0
	for e in segs:
		km += tr["edges"][e]["km"]
	var cm = line_cost(state, mode, km)
	line["cost"] = cm[0]
	line["months_left"] = cm[1]
	line["km"] = km
	tr["lines"].append(line)
	return line

## Costo mensual de operación de las líneas creadas por el jugador (M).
static func extra_operating_cost(state: Dictionary) -> float:
	var c = 0.0
	var pi: float = state["economy"]["price_index"]
	for line in state["transport"]["lines"]:
		if line["status"] == "activa" and str(line["id"]).begins_with("N"):
			var km: float = line.get("km", 3.0)
			c += km * {"bus": 0.03, "brt": 0.05, "subway": 0.25, "train": 0.15}.get(line["mode"], 0.03) * state["city"]["cost_scale"]
	return c * pi
