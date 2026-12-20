extends Control
## Mini gráfico de línea para la evolución de un indicador. Se redibuja sólo
## cuando cambian los datos (una vez por mes), nunca por cuadro.

var values: PackedFloat32Array = PackedFloat32Array()
var color: Color = Color("4fb3ff")

func _init() -> void:
	custom_minimum_size = Vector2(80, 30)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

func set_values(v: Array, c: Color) -> void:
	values = PackedFloat32Array(v)
	color = c
	queue_redraw()

func _draw() -> void:
	var n = values.size()
	if n < 2:
		return
	var lo = values[0]
	var hi = values[0]
	for v in values:
		lo = minf(lo, v)
		hi = maxf(hi, v)
	if hi - lo < 1e-6:
		hi = lo + 1.0
		lo -= 1.0
	var pts = PackedVector2Array()
	for i in n:
		var x = float(i) / float(n - 1) * size.x
		var y = size.y - 3.0 - (values[i] - lo) / (hi - lo) * (size.y - 6.0)
		pts.append(Vector2(x, y))
	draw_line(Vector2(0, size.y - 0.5), Vector2(size.x, size.y - 0.5), Color(1, 1, 1, 0.06), 1.0)
	draw_polyline(pts, color, 1.6, true)
	draw_circle(pts[n - 1], 2.6, color)
