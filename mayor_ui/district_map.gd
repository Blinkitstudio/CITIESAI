extends Control
## Minimapa esquemático de distritos: un círculo por distrito en su posición
## de referencia (0-100), con tamaño según población y color según el
## indicador elegido. Sirve para jugar sin el mapa de Codex y como selector.

const UITheme = preload("res://mayor_ui/ui_theme.gd")

signal district_selected(district_id: int)

## id -> [etiqueta, alto es bueno (1), bajo es bueno (-1) o neutro (0), formato]
const METRICS = {
	"approval": ["Aprobación", 1, "%.0f%%"],
	"unemployment": ["Desempleo", -1, "pct"],
	"crime": ["Delito", -1, "%.0f"],
	"education": ["Educación", 1, "%.0f"],
	"land_value": ["Valor del suelo", 0, "%.0f US$/m²"],
	"happiness": ["Felicidad", 1, "%.0f"],
	"investment": ["Inversión privada", 1, "%.0f"],
	"income": ["Ingreso", 1, "%.0f"],
	"congestion": ["Congestión", -1, "pct"],
	"commute_minutes": ["Viaje al trabajo", -1, "%.0f min"],
	"condition": ["Estado de los edificios", 1, "%.0f"],
	"gentrification": ["Gentrificación", -1, "pct"],
	"pollution": ["Contaminación", -1, "pct"],
	"vacancy": ["Viviendas vacías", -1, "pct"],
	"housing_demand": ["Demanda de vivienda", 0, "pct"],
	"office_demand": ["Demanda de oficinas", 0, "pct"],
	"flood_risk": ["Riesgo de inundación", -1, "pct"],
}

var districts: Array = []
var metric: String = "approval"
var selected: int = -1
var hovered: int = -1
var _lo = 0.0
var _hi = 1.0

func _init() -> void:
	custom_minimum_size = Vector2(240, 200)
	mouse_filter = Control.MOUSE_FILTER_STOP

static func format_value(m: String, v: float) -> String:
	var f: String = METRICS.get(m, ["", 0, "%.2f"])[2]
	if f == "pct":
		return "%.1f%%" % (v * 100.0)
	return f % v

func set_data(snaps: Array, m: String) -> void:
	districts = snaps
	metric = m
	_lo = INF
	_hi = -INF
	for d in districts:
		var v = float(d.get(metric, 0.0))
		_lo = minf(_lo, v)
		_hi = maxf(_hi, v)
	if not is_finite(_lo) or _hi - _lo < 1e-6:
		_hi = _lo + 1.0
	queue_redraw()

func color_for(v: float) -> Color:
	var x = (v - _lo) / (_hi - _lo)
	var dir = int(METRICS.get(metric, ["", 0, ""])[1])
	if dir == 0:
		return Color("1f4e79").lerp(Color("7fd1ff"), x)
	return UITheme.grade(x if dir > 0 else 1.0 - x)

func _layout() -> Array:
	var out = []
	var max_pop = 1.0
	var mn = Vector2(INF, INF)
	var mx = Vector2(-INF, -INF)
	for d in districts:
		max_pop = maxf(max_pop, float(d["population"]))
		var p: Array = d.get("position", [50, 50])
		mn = Vector2(minf(mn.x, float(p[0])), minf(mn.y, float(p[1])))
		mx = Vector2(maxf(mx.x, float(p[0])), maxf(mx.y, float(p[1])))
	var span = Vector2(maxf(mx.x - mn.x, 1.0), maxf(mx.y - mn.y, 1.0))
	var margin = 40.0
	var area = Vector2(maxf(size.x - 2.0 * margin, 10.0), maxf(size.y - 2.0 * margin - 20.0, 10.0))
	# Misma escala en x e y para no deformar la ciudad.
	var k = minf(area.x / span.x, area.y / span.y)
	var off = Vector2(margin, margin + 20.0) + (area - span * k) * 0.5
	var centers = []
	for d in districts:
		var p: Array = d.get("position", [50, 50])
		centers.append(off + (Vector2(float(p[0]), float(p[1])) - mn) * k)
	# Radio según población, sin invadir al vecino más cercano.
	var r_max = clampf(minf(size.x, size.y) / 8.0, 16.0, 52.0)
	for i in centers.size():
		var nn = INF
		for j in centers.size():
			if i != j:
				nn = minf(nn, centers[i].distance_to(centers[j]))
		var r = r_max * sqrt(float(districts[i]["population"]) / max_pop)
		if is_finite(nn):
			r = minf(r, 0.52 * nn)
		out.append([centers[i], maxf(r, 9.0)])
	return out

func _draw() -> void:
	draw_style_box(UITheme.box(UITheme.BG, 10, UITheme.BORDER, 1, 0), Rect2(Vector2.ZERO, size))
	var font = get_theme_default_font()
	if districts.is_empty():
		draw_string(font, Vector2(16, 28), "Sin partida", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, UITheme.MUTED)
		return
	var lay = _layout()
	for i in districts.size():
		var d: Dictionary = districts[i]
		var c: Vector2 = lay[i][0]
		var r: float = lay[i][1]
		var col = color_for(float(d.get(metric, 0.0)))
		draw_circle(c, r, Color(col, 0.85))
		if d["district_id"] == selected:
			draw_arc(c, r + 4.0, 0.0, TAU, 40, Color.WHITE, 2.0, true)
		if d.get("construction_projects", []).size() > 0:
			draw_circle(c + Vector2(r * 0.7, -r * 0.7), 4.0, UITheme.ACCENT)
		if d.get("protests", 0) > 0:
			draw_circle(c + Vector2(-r * 0.7, -r * 0.7), 4.0, UITheme.BAD)
		var code: String = str(d.get("code", ""))
		draw_string(font, c + Vector2(-r, 4), code, HORIZONTAL_ALIGNMENT_CENTER, 2.0 * r, 11, Color(0.05, 0.07, 0.1))
	for i in districts.size():
		var d: Dictionary = districts[i]
		if d["district_id"] != selected and d["district_id"] != hovered:
			continue
		var c: Vector2 = lay[i][0]
		var r: float = lay[i][1]
		var text = "%s  %s" % [d.get("name", ""), format_value(metric, float(d.get(metric, 0.0)))]
		var tw = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x + 14.0
		var pos = Vector2(clampf(c.x - tw * 0.5, 4.0, size.x - tw - 4.0), c.y + r + 6.0)
		if pos.y + 22.0 > size.y:
			pos.y = c.y - r - 28.0
		draw_style_box(UITheme.box(Color("222c38"), 5, UITheme.BORDER, 1, 0), Rect2(pos, Vector2(tw, 22)))
		draw_string(font, pos + Vector2(7, 15), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, UITheme.TEXT)
	var title = "%s   ·   %s – %s" % [METRICS.get(metric, [metric])[0], format_value(metric, _lo), format_value(metric, _hi)]
	draw_string(font, Vector2(12, 20), title, HORIZONTAL_ALIGNMENT_LEFT, size.x - 24, 12, UITheme.MUTED)

func _pick(pos: Vector2) -> int:
	var lay = _layout()
	var best = -1
	var best_d = INF
	for i in lay.size():
		var dist = pos.distance_to(lay[i][0])
		if dist <= lay[i][1] + 6.0 and dist < best_d:
			best = i
			best_d = dist
	return best

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var i = _pick(event.position)
		var h = districts[i]["district_id"] if i >= 0 else -1
		if h != hovered:
			hovered = h
			queue_redraw()
		return
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var best = _pick(event.position)
		if best >= 0:
			selected = districts[best]["district_id"]
			queue_redraw()
			district_selected.emit(selected)
			accept_event()
