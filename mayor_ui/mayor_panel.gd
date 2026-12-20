extends Control
## Panel del intendente: la interfaz de gobierno del motor de simulación.
##
## Es un Control de pantalla completa armado por código, sin escenas ni
## recursos gráficos. Se puede usar solo (con el minimapa esquemático) o
## montado encima del mapa de Codex:
##
##   var panel = preload("res://mayor_ui/mayor_panel.gd").new()
##   panel.show_minimap = false        # el mapa lo dibuja la escena de Codex
##   add_child(panel)
##   panel.start_game("buenos_aires", 1234)   # o panel.attach(engine_existente)
##
## El panel sólo lee datos del motor (get_city_summary, get_district_snapshots,
## get_history) y le manda acciones con apply_action. Se actualiza una vez por
## mes simulado o después de cada acción, nunca por cuadro.

const SimEngine = preload("res://simulation/sim_engine.gd")
const Catalog = preload("res://simulation/data/catalog.gd")
const Budget = preload("res://simulation/systems/budget_system.gd")
const UITheme = preload("res://mayor_ui/ui_theme.gd")
const Sparkline = preload("res://mayor_ui/sparkline.gd")
const DistrictMap = preload("res://mayor_ui/district_map.gd")

signal action_applied(action: Dictionary, result: Dictionary)
signal district_selected(district_id: int)

## Minimapa esquemático en el centro, para jugar sin el mapa de Codex.
@export var show_minimap: bool = true
## El panel avanza el tiempo con su propio Timer. Si otra escena ya avanza el
## motor, poner en false: el panel sólo escucha month_advanced.
@export var drive_time: bool = true
## Segundos reales por mes simulado a velocidad x1.
@export var seconds_per_month: float = 2.0
@export var save_path: String = "user://cities_ai_mayor.save"

var engine = null
var speed: int = 0
var summary: Dictionary = {}
var snaps: Array = []
var selected_district: int = 0
var selected_ministry: String = "education"
var map_metric: String = "approval"
var stops: Array = []

var w = {}
var _timer: Timer
var _dock: Control
var _map = null
var _toasts: VBoxContainer
var _confirm: ConfirmationDialog
var _pending_confirm: Dictionary = {}
var _overlay: PanelContainer
var _speed_buttons = []
var _law_buttons = []
var _built = false

const CITY_LABELS = {"buenos_aires": "Buenos Aires", "sao_paulo": "São Paulo", "new_york": "Nueva York", "ciudad_de_mexico": "Ciudad de México", "puerto_sur": "Puerto Sur"}
const REV_LABELS = {"property": "Impuesto inmobiliario", "commercial": "Impuesto comercial", "industrial": "Impuesto industrial",
	"state_enterprises": "Empresas estatales", "transfers": "Transferencias", "fees": "Tasas, tarifas y peajes", "extra": "Ingresos extraordinarios"}
const EXP_LABELS = {"services": "Ministerios", "works": "Obras", "maintenance": "Mantenimiento y operación", "guaranteed_jobs": "Empleo garantizado",
	"security_extra": "Aparato de seguridad", "interest": "Intereses de la deuda"}
const TAX_LABELS = {"property": "Inmobiliario (sobre el valor)", "commercial": "Comercial (sobre ventas)", "industrial": "Industrial (sobre ventas)"}
const CLASS_LABELS = {"baja": "Clase baja", "media": "Clase media", "alta": "Clase alta"}
const REGIME_LABELS = {"democracia": "Democracia", "emergencia": "Emergencia", "dictadura": "Dictadura"}
const MODES = [["bus", "Colectivo"], ["brt", "Metrobus"], ["subway", "Subte"], ["train", "Tren"]]
const MODE_LABELS = {"bus": "Colectivo", "brt": "Metrobus", "subway": "Subte", "train": "Tren"}
const POLICE = [["comunitaria", "Policía comunitaria"], ["equilibrada", "Equilibrada"], ["mano_dura", "Mano dura"]]
const OFFERS = [["obras", "Obras en sus bastiones"], ["cargos", "Cargos en el gabinete"], ["moderar", "Moderar el proyecto"], ["coalicion", "Sumarlo a la coalición"]]
const RENT = [["0", "Alquileres libres"], ["1", "Ajuste por inflación"], ["2", "Control estricto"]]
const MODEL_ORDER = ["privatizacion_total", "liberal", "mixta", "socialdemocrata", "socialismo", "comunismo"]
const MODEL_TEXT = {
	"privatizacion_total": "Los privados prestan casi todos los servicios. Impuestos bajos y más inversión; tarifas más altas, más desigualdad y peor cobertura en los barrios pobres.",
	"liberal": "Estado chico y poca regulación. Atrae inversión y sube el valor del suelo; la red de protección social es más débil.",
	"mixta": "Equilibrio entre Estado y mercado. Pocas sorpresas y ningún extremo.",
	"socialdemocrata": "Impuestos más altos y servicios públicos amplios. Menos desigualdad, más presión fiscal y algo menos de inversión.",
	"socialismo": "El Estado presta los servicios y controla los alquileres. Gran cobertura social; la inversión privada se retrae.",
	"comunismo": "Economía planificada: empleo garantizado y desigualdad mínima, a cambio de menor productividad, escasez y presión sobre las cuentas.",
}
## [clave, título, clave en el historial, 1 si subir es bueno / -1 si es malo / 0 neutro, formato]
const KPIS = [
	["approval", "Aprobación", "approval", 1, "int%"],
	["unemployment", "Desempleo", "unemployment", -1, "pct"],
	["inflation", "Inflación anual", "inflation", -1, "pct"],
	["real_wage", "Salario real", "real_wage", 1, "x"],
	["cash", "Caja", "cash", 1, "money"],
	["balance", "Saldo mensual", "balance", 1, "money"],
	["crime", "Delito", "crime", -1, "int"],
	["inequality", "Desigualdad (Gini)", "inequality", -1, "gini"],
	["land_value", "Valor del suelo", "land_value", 0, "lv"],
	["investment", "Inversión privada", "investment", 1, "money"],
]

# ---------------------------------------------------------------- ciclo de vida

func _ready() -> void:
	if _built:
		return
	theme = UITheme.build()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_timer = Timer.new()
	_timer.timeout.connect(_on_tick)
	add_child(_timer)
	_build()
	_built = true
	_set_speed(0)
	if engine != null:
		attach(engine)

## Crea una partida nueva y la conecta al panel.
func start_game(city_id: String, seed_value: int = -1, options: Dictionary = {}) -> bool:
	if seed_value < 0:
		seed_value = int(Time.get_unix_time_from_system()) % 1000000
	var e = SimEngine.new()
	if not e.new_game(city_id, seed_value, options):
		toast("No se pudo cargar la ciudad %s" % city_id, "bad")
		return false
	attach(e)
	toast("Nueva partida en %s (semilla %d)" % [CITY_LABELS.get(city_id, city_id), seed_value], "info")
	return true

## Conecta el panel a un motor ya creado (por ejemplo el de la escena de Codex).
func attach(e) -> void:
	if engine != null and engine != e:
		_link(false)
	engine = e
	if not _built:
		return
	_link(true)
	stops.clear()
	selected_district = 0
	if _overlay != null:
		_overlay.visible = false
	_rebuild_static_lists()
	_sync_controls()
	refresh()

func _link(on: bool) -> void:
	var pairs = [[engine.month_advanced, _on_month], [engine.decision_required, _on_decision], [engine.event_triggered, _on_event],
		[engine.law_voted, _on_law], [engine.election_held, _on_election], [engine.game_over, _on_game_over]]
	for p in pairs:
		var sig: Signal = p[0]
		var cb: Callable = p[1]
		if on and not sig.is_connected(cb):
			sig.connect(cb)
		elif not on and sig.is_connected(cb):
			sig.disconnect(cb)

func has_game() -> bool:
	return engine != null and not engine.state.is_empty()

# ---------------------------------------------------------------- tiempo

func _set_speed(s: int) -> void:
	speed = s
	for i in _speed_buttons.size():
		_speed_buttons[i].set_pressed_no_signal([0, 1, 2, 4][i] == s)
	if _timer == null:
		return
	if drive_time and s > 0 and has_game() and not engine.is_game_over():
		_timer.wait_time = maxf(seconds_per_month / float(s), 0.05)
		_timer.start()
	else:
		_timer.stop()

func _on_tick() -> void:
	if has_game() and not engine.is_game_over():
		engine.advance_month()

func step_month() -> void:
	if has_game() and not engine.is_game_over():
		engine.advance_month()

func _unhandled_key_input(event: InputEvent) -> void:
	if not (event is InputEventKey) or not event.pressed or event.echo:
		return
	match event.keycode:
		KEY_SPACE:
			_set_speed(1 if speed == 0 else 0)
		KEY_N:
			step_month()
		KEY_P:
			_toggle_dock()
		_:
			return
	get_viewport().set_input_as_handled()

# ---------------------------------------------------------------- señales del motor

func _on_month(_s: Dictionary) -> void:
	refresh()

func _on_decision(d: Dictionary) -> void:
	_set_speed(0)
	toast("Decisión pendiente: %s" % d.get("title", ""), "warn")

func _on_event(ev: Dictionary) -> void:
	var sev = float(ev.get("severity", 0.5))
	toast(str(ev.get("title", "Evento")), "bad" if sev >= 0.6 else "warn")

func _on_law(bill: Dictionary) -> void:
	var ok = bill.get("status", "") == "aprobada"
	toast("%s: %s" % [bill.get("title", "Proyecto"), "aprobado" if ok else "rechazado"], "good" if ok else "bad")

func _on_election(r: Dictionary) -> void:
	var mine = engine.state["politics"]["player_party"]
	var won = r.get("winner", "") == mine
	toast("Elecciones: %s" % ("ganaste" if won else "ganó %s" % _party_name(str(r.get("winner", "")))), "good" if won else "bad")

func _on_game_over(reason: String) -> void:
	_set_speed(0)
	w.over_reason.text = reason
	_overlay.visible = true

# ---------------------------------------------------------------- acciones

func act(a: Dictionary) -> Dictionary:
	if not has_game():
		return {"ok": false, "message": "No hay partida"}
	var r: Dictionary = engine.apply_action(a)
	var kind = "bad"
	if r.get("ok", false):
		kind = "info" if r.get("pending", false) else "good"
	var msg = str(r.get("message", ""))
	if r.get("pending", false) and msg == "":
		msg = "Proyecto enviado al Concejo"
	toast(msg, kind)
	action_applied.emit(a, r)
	refresh()
	return r

func _ask(title: String, text: String, a: Dictionary) -> void:
	_pending_confirm = a
	_confirm.title = title
	_confirm.dialog_text = text
	_confirm.popup_centered(Vector2i(420, 160))

func _law_text() -> String:
	if not has_game():
		return "Proponer"
	if engine.state["options"]["institutions"] == "completo" and engine.state["politics"]["regime"] == "democracia":
		return "Enviar al Concejo"
	return "Decretar"

# ---------------------------------------------------------------- avisos

func toast(text: String, kind: String = "info") -> void:
	if text == "" or _toasts == null:
		return
	var col = {"good": UITheme.GOOD, "bad": UITheme.BAD, "warn": UITheme.WARN}.get(kind, UITheme.ACCENT)
	var p = PanelContainer.new()
	p.theme_type_variation = "Toast"
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var h = HBoxContainer.new()
	var dot = ColorRect.new()
	dot.color = col
	dot.custom_minimum_size = Vector2(4, 0)
	h.add_child(dot)
	var l = _label(text, "", true)
	h.add_child(l)
	p.add_child(h)
	_toasts.add_child(p)
	while _toasts.get_child_count() > 3:
		var old = _toasts.get_child(0)
		_toasts.remove_child(old)
		old.queue_free()
	if not is_inside_tree():
		return
	var tw = p.create_tween()
	tw.tween_interval(3.5)
	tw.tween_property(p, "modulate:a", 0.0, 0.6)
	tw.tween_callback(p.queue_free)

# ---------------------------------------------------------------- utilidades de widgets

func _label(text: String, variation: String = "", wrap: bool = false) -> Label:
	var l = Label.new()
	l.text = text
	if variation != "":
		l.theme_type_variation = variation
	if wrap:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return l

## Etiqueta que se recorta con "…" en vez de ensanchar el panel.
func _clip(text: String, variation: String = "") -> Label:
	var l = _label(text, variation)
	l.clip_text = true
	l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.tooltip_text = text
	l.mouse_filter = Control.MOUSE_FILTER_PASS
	return l

func _section(parent: Control, text: String) -> void:
	var s = Control.new()
	s.custom_minimum_size = Vector2(0, 6)
	parent.add_child(s)
	parent.add_child(_label(text.to_upper(), "Section"))

func _hbox(parent: Control, sep: int = 8) -> HBoxContainer:
	var h = HBoxContainer.new()
	h.add_theme_constant_override("separation", sep)
	parent.add_child(h)
	return h

func _vbox(parent: Control, sep: int = 6) -> VBoxContainer:
	var v = VBoxContainer.new()
	v.add_theme_constant_override("separation", sep)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(v)
	return v

func _card(parent: Control, variation: String = "Card") -> VBoxContainer:
	var p = PanelContainer.new()
	p.theme_type_variation = variation
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(p)
	var v = VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	p.add_child(v)
	return v

func _button(text: String, cb: Callable, variation: String = "") -> Button:
	var b = Button.new()
	b.text = text
	if variation != "":
		b.theme_type_variation = variation
	b.pressed.connect(cb)
	b.focus_mode = Control.FOCUS_NONE
	return b

func _law_button(cb: Callable) -> Button:
	var b = _button("Proponer", cb, "Primary")
	b.tooltip_text = "En democracia con Concejo, la medida se vota al mes siguiente. En emergencia o dictadura se aplica por decreto."
	_law_buttons.append(b)
	return b

func _spin(minv: float, maxv: float, step: float, value: float, suffix: String = "") -> SpinBox:
	var s = SpinBox.new()
	s.min_value = minv
	s.max_value = maxv
	s.step = step
	s.value = value
	s.suffix = suffix
	s.custom_minimum_size.x = 120
	s.get_line_edit().add_theme_stylebox_override("normal", UITheme.box(UITheme.BG, 6, UITheme.BORDER, 1, 6))
	return s

func _slider(minv: float, maxv: float, step: float, value: float) -> HSlider:
	var s = HSlider.new()
	s.min_value = minv
	s.max_value = maxv
	s.step = step
	s.value = value
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.custom_minimum_size = Vector2(120, 20)
	s.focus_mode = Control.FOCUS_NONE
	return s

func _bar(color: Color = UITheme.ACCENT, width: float = 110.0) -> ProgressBar:
	var b = ProgressBar.new()
	b.show_percentage = false
	b.min_value = 0.0
	b.max_value = 100.0
	b.custom_minimum_size = Vector2(width, 9)
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tint(b, color)
	return b

func _tint(b: ProgressBar, color: Color) -> void:
	b.add_theme_stylebox_override("fill", UITheme.box(color, 4, Color(0, 0, 0, 0), 0, 0))

func _option(items: Array) -> OptionButton:
	var o = OptionButton.new()
	o.focus_mode = Control.FOCUS_NONE
	# Sin esto, el desplegable mide lo que su opción más larga y ensancha el panel.
	o.fit_to_longest_item = false
	o.clip_text = true
	o.custom_minimum_size.x = 140
	_fill_option(o, items)
	return o

func _fill_option(o: OptionButton, items: Array) -> void:
	var prev = _opt(o)
	o.clear()
	for it in items:
		o.add_item(str(it[1]))
		o.set_item_metadata(o.item_count - 1, it[0])
	for i in o.item_count:
		if str(o.get_item_metadata(i)) == prev:
			o.select(i)

func _opt(o: OptionButton) -> String:
	if o.item_count == 0 or o.selected < 0:
		return ""
	return str(o.get_item_metadata(o.selected))

func _select_opt(o: OptionButton, id: String) -> void:
	for i in o.item_count:
		if str(o.get_item_metadata(i)) == id:
			o.select(i)
			return

func _scroll(content: Control) -> ScrollContainer:
	var s = ScrollContainer.new()
	s.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	s.size_flags_vertical = Control.SIZE_EXPAND_FILL
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.add_child(content)
	return s

func _grid(parent: Control, cols: int = 2) -> GridContainer:
	var g = GridContainer.new()
	g.columns = cols
	g.add_theme_constant_override("h_separation", 14)
	g.add_theme_constant_override("v_separation", 4)
	g.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(g)
	return g

func _kv(g: GridContainer, key: String) -> Label:
	var k = _label(key, "Muted")
	k.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	g.add_child(k)
	var v = _label("—")
	v.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	g.add_child(v)
	return v

func _clear(c: Node) -> void:
	for ch in c.get_children():
		c.remove_child(ch)
		ch.queue_free()

func _clickable(p: Control, cb: Callable) -> void:
	p.mouse_filter = Control.MOUSE_FILTER_STOP
	p.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	p.gui_input.connect(func(ev):
		if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
			cb.call())

# ---------------------------------------------------------------- formatos

static func _dec(s: String) -> String:
	return s.replace(".", ",")

static func money(v: float) -> String:
	var a = absf(v)
	var sg = "-" if v < 0.0 else ""
	if a >= 100000.0:
		return "%s%.0f mil M" % [sg, a / 1000.0]
	if a >= 10000.0:
		return _dec("%s%.1f mil M" % [sg, a / 1000.0])
	if a >= 100.0:
		return "%s%.0f M" % [sg, a]
	return _dec("%s%.1f M" % [sg, a])

static func pct(v: float, digits: int = 1) -> String:
	return _dec(("%." + str(digits) + "f%%") % (v * 100.0))

static func people(v: float) -> String:
	if v >= 1e6:
		return _dec("%.2f M hab." % (v / 1e6))
	return "%d mil hab." % int(round(v / 1000.0))

func _fmt(kind: String, v: float) -> String:
	match kind:
		"int%":
			return "%d%%" % int(round(v))
		"pct":
			return pct(v)
		"x":
			return _dec("%.2f×" % v)
		"money":
			return money(v)
		"int":
			return "%d/100" % int(round(v))
		"gini":
			return _dec("%.3f" % v)
		"lv":
			return "US$ %d/m²" % int(round(v))
	return str(v)

func _date_text(month: int) -> String:
	const MONTHS = ["ene", "feb", "mar", "abr", "may", "jun", "jul", "ago", "sep", "oct", "nov", "dic"]
	var y = int(engine.state["city"]["start_year"]) + month / 12
	return "%s %d" % [MONTHS[month % 12], y]

static func _plural(n: int, one: String, many: String) -> String:
	return "%d %s" % [n, one if n == 1 else many]

func _party_name(pid: String) -> String:
	for p in summary.get("politics", {}).get("parties", []):
		if p["id"] == pid:
			return p["name"]
	return pid

# ---------------------------------------------------------------- construcción

func _build() -> void:
	if show_minimap:
		var bg = ColorRect.new()
		bg.color = UITheme.BG
		bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(bg)
	var root = VBoxContainer.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_theme_constant_override("separation", 0)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	root.add_child(_build_topbar())
	var margin = MarginContainer.new()
	margin.size_flags_vertical = Control.SIZE_EXPAND_FILL
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 10)
	root.add_child(margin)
	var body = HBoxContainer.new()
	body.add_theme_constant_override("separation", 10)
	body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_child(body)
	body.add_child(_build_left())
	var center: Control
	if show_minimap:
		_map = DistrictMap.new()
		_map.district_selected.connect(_on_map_pick)
		center = _map
	else:
		center = Control.new()
		center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(center)
	# Avisos flotantes arriba del área central, sin tapar los paneles.
	_toasts = VBoxContainer.new()
	_toasts.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toasts.add_theme_constant_override("separation", 4)
	_toasts.anchor_right = 1.0
	_toasts.offset_left = 12
	_toasts.offset_right = -12
	_toasts.offset_top = 30
	center.add_child(_toasts)
	_dock = _build_dock()
	body.add_child(_dock)
	_confirm = ConfirmationDialog.new()
	_confirm.ok_button_text = "Sí, hacerlo"
	_confirm.cancel_button_text = "Cancelar"
	_confirm.confirmed.connect(func(): act(_pending_confirm))
	add_child(_confirm)
	_build_overlay()

func _build_topbar() -> Control:
	var bar = PanelContainer.new()
	bar.theme_type_variation = "TopBar"
	var h = HBoxContainer.new()
	h.add_theme_constant_override("separation", 18)
	bar.add_child(h)
	var title = VBoxContainer.new()
	title.add_theme_constant_override("separation", 0)
	w.city = _label("Cities AI", "Title")
	w.date = _label("Sin partida", "Muted")
	title.add_child(w.city)
	title.add_child(w.date)
	title.custom_minimum_size.x = 150
	h.add_child(title)
	for c in [["cash", "Caja"], ["balance", "Saldo del mes"], ["debt", "Deuda"], ["approval", "Aprobación"], ["unemployment", "Desempleo"], ["inflation", "Inflación"], ["regime", "Régimen"]]:
		var v = VBoxContainer.new()
		v.add_theme_constant_override("separation", 0)
		v.add_child(_label(c[1], "Muted"))
		var val = _label("—")
		v.add_child(val)
		w["chip_" + c[0]] = val
		h.add_child(v)
	var spacer = Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(spacer)
	var times = HBoxContainer.new()
	times.add_theme_constant_override("separation", 2)
	var group = ButtonGroup.new()
	group.allow_unpress = false
	for s in [[0, "Pausa"], [1, "x1"], [2, "x2"], [4, "x4"]]:
		var b = _button(s[1], _set_speed.bind(s[0]), "Flat")
		b.toggle_mode = true
		b.button_group = group
		b.tooltip_text = "Barra espaciadora: pausa / continuar"
		_speed_buttons.append(b)
		times.add_child(b)
	h.add_child(times)
	var step = _button("+1 mes", step_month)
	step.tooltip_text = "Tecla N"
	h.add_child(step)
	var menu = MenuButton.new()
	menu.text = "Partida"
	menu.flat = false
	menu.focus_mode = Control.FOCUS_NONE
	var pm = menu.get_popup()
	var cities = SimEngine.available_cities()
	for i in cities.size():
		pm.add_item("Nueva partida: %s" % CITY_LABELS.get(cities[i], cities[i]), i)
		pm.set_item_metadata(pm.item_count - 1, cities[i])
	pm.add_separator()
	pm.add_item("Guardar partida", 100)
	pm.add_item("Cargar partida", 101)
	pm.id_pressed.connect(_on_menu.bind(pm))
	h.add_child(menu)
	h.add_child(_button("Panel", _toggle_dock, "Flat"))
	return bar

func _on_menu(id: int, pm: PopupMenu) -> void:
	if id == 100:
		if has_game():
			var err = engine.save_game(save_path)
			toast("Partida guardada" if err == OK else "No se pudo guardar", "good" if err == OK else "bad")
		return
	if id == 101:
		var e = SimEngine.new()
		if e.load_game(save_path) == OK:
			attach(e)
			toast("Partida cargada", "good")
		else:
			toast("No hay partida guardada", "bad")
		return
	var idx = pm.get_item_index(id)
	start_game(str(pm.get_item_metadata(idx)))

func _toggle_dock() -> void:
	_dock.visible = not _dock.visible

func _build_left() -> Control:
	var p = PanelContainer.new()
	p.custom_minimum_size.x = 290
	var v = VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	p.add_child(v)
	v.add_child(_label("DECISIONES", "Section"))
	var dv = VBoxContainer.new()
	dv.add_theme_constant_override("separation", 8)
	var ds = _scroll(dv)
	w.decisions_scroll = ds
	w.decisions = dv
	v.add_child(ds)
	v.add_child(_label("NOTICIAS", "Section"))
	var nv = VBoxContainer.new()
	nv.add_theme_constant_override("separation", 8)
	w.news = nv
	v.add_child(_scroll(nv))
	return p

func _build_dock() -> Control:
	var p = PanelContainer.new()
	p.custom_minimum_size.x = 540
	var tabs = TabContainer.new()
	tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	p.add_child(tabs)
	w.tabs = tabs
	var pages = [["Resumen", _tab_summary()], ["Presupuesto", _tab_budget()], ["Ministerios", _tab_ministries()],
		["Política", _tab_politics()], ["Obras", _tab_works()], ["Distritos", _tab_districts()], ["Economía", _tab_economy()]]
	for pg in pages:
		var m = MarginContainer.new()
		m.add_theme_constant_override("margin_right", 14)
		m.add_theme_constant_override("margin_left", 2)
		m.add_child(pg[1])
		var s = _scroll(m)
		tabs.add_child(s)
		tabs.set_tab_title(tabs.get_tab_count() - 1, pg[0])
	return p

func _page() -> VBoxContainer:
	var v = VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	return v

func _build_overlay() -> void:
	_overlay = PanelContainer.new()
	_overlay.anchor_left = 0.5
	_overlay.anchor_right = 0.5
	_overlay.anchor_top = 0.5
	_overlay.anchor_bottom = 0.5
	_overlay.offset_left = -220
	_overlay.offset_right = 220
	_overlay.offset_top = -90
	_overlay.offset_bottom = 90
	var v = VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	_overlay.add_child(v)
	v.add_child(_label("Fin de la partida", "Big"))
	w.over_reason = _label("", "", true)
	v.add_child(w.over_reason)
	var h = _hbox(v)
	h.add_child(_button("Nueva partida", func():
		start_game(engine.state["city"]["id"] if has_game() and engine.state["city"].has("id") else "buenos_aires"), "Primary"))
	h.add_child(_button("Seguir mirando", func(): _overlay.visible = false))
	_overlay.visible = false
	add_child(_overlay)

# ---------------------------------------------------------------- pestaña Resumen

func _tab_summary() -> Control:
	var v = _page()
	w.mayor = _label("", "Title")
	v.add_child(w.mayor)
	w.mayor_sub = _label("", "Muted", true)
	v.add_child(w.mayor_sub)
	var g = GridContainer.new()
	g.columns = 2
	g.add_theme_constant_override("h_separation", 8)
	g.add_theme_constant_override("v_separation", 8)
	v.add_child(g)
	for k in KPIS:
		var p = PanelContainer.new()
		p.theme_type_variation = "Card"
		p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var cv = VBoxContainer.new()
		cv.add_theme_constant_override("separation", 2)
		p.add_child(cv)
		cv.add_child(_label(k[1], "Muted"))
		var val = _label("—", "Big")
		cv.add_child(val)
		var sp = Sparkline.new()
		sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cv.add_child(sp)
		w["kpi_" + k[0]] = [val, sp]
		g.add_child(p)
	_section(v, "Aprobación por clase")
	for cls in ["baja", "media", "alta"]:
		var h = _hbox(v)
		var l = _label(CLASS_LABELS[cls])
		l.custom_minimum_size.x = 110
		h.add_child(l)
		var b = _bar(UITheme.ACCENT, 200)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h.add_child(b)
		var n = _label("—")
		n.custom_minimum_size.x = 44
		n.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		h.add_child(n)
		w["cls_" + cls] = [b, n]
	_section(v, "La ciudad")
	var cg = _grid(v)
	for k in [["pop", "Población"], ["gdp", "PBI del mes"], ["exports", "Exportaciones"], ["imports", "Importaciones"], ["bankrupt", "Quiebras del mes"],
			["confidence", "Confianza empresarial"], ["tourism", "Turismo"], ["bubble", "Burbuja inmobiliaria"], ["commute", "Viaje al trabajo"],
			["car", "Viajes en auto"], ["abandoned", "Edificios abandonados"]]:
		w["c_" + k[0]] = _kv(cg, k[1])
	return v

func _kpi_value(key: String) -> float:
	match key:
		"approval":
			return float(summary["politics"]["approval"])
		"inflation":
			return float(summary["inflation_annual"])
		"cash":
			return float(summary["budget"]["cash"])
		"balance":
			return float(summary["budget"]["balance"])
		"investment":
			return float(summary["private_investment"])
	return float(summary.get(key, 0.0))

func _refresh_summary(hist: Array) -> void:
	var mayor: Dictionary = summary["mayor"]
	var pol: Dictionary = summary["politics"]
	w.mayor.text = "Intendente: %s" % mayor["ideology"]
	var months = int(mayor["months_in_office"])
	var left = int(pol["next_election"]) - int(summary["month"])
	var tenure = _plural(months / 12, "año", "años")
	if months % 12 > 0:
		tenure = (tenure + " y " if months >= 12 else "") + _plural(months % 12, "mes", "meses")
	var sub = "%s · %s en el cargo · %s" % [_party_name(str(mayor["party"])), tenure, _plural(pol["terms_won"], "mandato ganado", "mandatos ganados")]
	if pol["regime"] == "democracia" and left > 0:
		sub += " · elecciones en %d meses" % left
	if pol["campaign"]:
		sub += " · en campaña"
	w.mayor_sub.text = sub
	var tail = hist.slice(maxi(0, hist.size() - 36))
	for k in KPIS:
		var pair = w["kpi_" + k[0]]
		var v = _kpi_value(k[0])
		pair[0].text = _fmt(k[4], v)
		var series = []
		for row in tail:
			series.append(float(row.get(k[2], 0.0)))
		var col = UITheme.ACCENT
		if series.size() >= 2 and int(k[3]) != 0:
			var d = series[series.size() - 1] - series[maxi(0, series.size() - 13)]
			if absf(d) > 1e-6:
				col = UITheme.GOOD if (d > 0) == (int(k[3]) > 0) else UITheme.BAD
		pair[1].set_values(series, col)
	var abc: Dictionary = pol["approval_by_class"]
	for cls in ["baja", "media", "alta"]:
		var a = float(abc.get(cls, pol["approval"]))
		w["cls_" + cls][0].value = a
		_tint(w["cls_" + cls][0], UITheme.grade(a / 100.0))
		w["cls_" + cls][1].text = "%d%%" % int(round(a))
	w.c_pop.text = people(summary["population"])
	w.c_gdp.text = money(summary["gdp_month"])
	w.c_exports.text = money(summary["exports"])
	w.c_imports.text = money(summary["imports"])
	w.c_bankrupt.text = _dec("%.1f empresas" % summary["bankruptcies_month"])
	w.c_confidence.text = pct(summary["confidence"], 0)
	w.c_tourism.text = _dec("%.2f×" % summary["tourism"])
	w.c_bubble.text = pct(summary["bubble"], 0)
	w.c_commute.text = "%d min" % summary["transport"]["commute_minutes"]
	w.c_car.text = pct(summary["transport"]["car_share"], 0)
	w.c_abandoned.text = str(summary["abandoned_buildings"])

# ---------------------------------------------------------------- pestaña Presupuesto

func _tab_budget() -> Control:
	var v = _page()
	var c = _card(v)
	var g = _grid(c)
	for k in [["rev", "Ingresos del mes"], ["exp", "Gastos del mes"], ["bal", "Saldo"], ["rating", "Calificación crediticia"],
			["rate", "Tasa de la deuda"], ["ratio", "Deuda / ingresos anuales"], ["room", "Margen para endeudarse"], ["frozen", "Presupuesto"]]:
		w["b_" + k[0]] = _kv(g, k[1])
	_section(v, "Ingresos")
	w.rev = _vbox(v, 4)
	_section(v, "Gastos")
	w.exp = _vbox(v, 4)
	_section(v, "Impuestos")
	v.add_child(_label("Las alícuotas altas recaudan más al principio, pero aumentan la evasión y espantan inversiones.", "Muted", true))
	for tax in TAX_LABELS:
		var h = _hbox(v)
		h.add_child(_clip(TAX_LABELS[tax]))
		var cur = _label("—", "Muted")
		cur.custom_minimum_size.x = 64
		h.add_child(cur)
		var sp = _spin(0.0, 15.0, 0.05, 1.0, " %")
		h.add_child(sp)
		h.add_child(_law_button(func(): act({"type": "set_tax", "tax": tax, "rate": sp.value / 100.0})))
		w["tax_cur_" + tax] = cur
		w["tax_spin_" + tax] = sp
	_section(v, "Deuda")
	var dh = _hbox(v)
	w.debt_amount = _spin(0.0, 1e7, 10.0, 100.0, " M")
	dh.add_child(w.debt_amount)
	dh.add_child(_button("Tomar deuda", func(): act({"type": "borrow", "amount": w.debt_amount.value})))
	dh.add_child(_button("Cancelar deuda", func(): act({"type": "repay", "amount": w.debt_amount.value})))
	w.indexation = CheckBox.new()
	w.indexation.text = "Actualizar las partidas por inflación cada mes"
	w.indexation.focus_mode = Control.FOCUS_NONE
	w.indexation.toggled.connect(func(on): act({"type": "set_budget_indexation", "enabled": on}))
	v.add_child(w.indexation)
	return v

func _money_rows(box: VBoxContainer, detail: Dictionary, labels: Dictionary, color: Color) -> void:
	_clear(box)
	var total = 0.0
	for k in detail:
		total += maxf(float(detail[k]), 0.0)
	if detail.is_empty():
		box.add_child(_label("Se calcula al cerrar el primer mes.", "Muted"))
		return
	for k in labels:
		var val = float(detail.get(k, 0.0))
		if absf(val) < 0.05:
			continue
		var h = _hbox(box)
		var l = _clip(labels[k])
		l.size_flags_horizontal = Control.SIZE_FILL
		l.custom_minimum_size.x = 190
		h.add_child(l)
		var b = _bar(color, 120)
		b.value = 100.0 * maxf(val, 0.0) / maxf(total, 1e-6)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h.add_child(b)
		var n = _label(money(val))
		n.custom_minimum_size.x = 90
		n.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		h.add_child(n)

func _refresh_budget() -> void:
	var b: Dictionary = summary["budget"]
	w.b_rev.text = money(b["revenue"])
	w.b_exp.text = money(b["expenses"])
	w.b_bal.text = money(b["balance"])
	w.b_bal.add_theme_color_override("font_color", UITheme.GOOD if b["balance"] >= 0 else UITheme.BAD)
	w.b_rating.text = str(b["rating"])
	w.b_rate.text = pct(b["interest_rate"])
	w.b_ratio.text = pct(float(b["debt"]) / maxf(Budget.annual_revenue(engine.state), 1.0), 0)
	w.b_room.text = money(maxf(Budget.debt_room(engine.state), 0.0))
	w.b_frozen.text = "Prorrogado %d meses" % b["frozen_months"] if b["frozen_months"] > 0 else ("En mora" if b["arrears"] > 0 else "Aprobado")
	_money_rows(w.rev, b["revenue_detail"], REV_LABELS, UITheme.GOOD)
	_money_rows(w.exp, b["expense_detail"], EXP_LABELS, UITheme.WARN)
	for tax in TAX_LABELS:
		w["tax_cur_" + tax].text = _dec("hoy %.2f%%" % (float(summary["policy"]["taxes"][tax]) * 100.0))

# ---------------------------------------------------------------- pestaña Ministerios

func _tab_ministries() -> Control:
	var v = _page()
	v.add_child(_label("Elegí un ministerio para cambiar su presupuesto o cuánto lo prestan los privados. La calidad tarda meses en responder.", "Muted", true))
	w.min_rows = {}
	for m in Catalog.MINISTRY_ORDER:
		var p = PanelContainer.new()
		p.theme_type_variation = "Card"
		var h = HBoxContainer.new()
		h.add_theme_constant_override("separation", 8)
		h.mouse_filter = Control.MOUSE_FILTER_IGNORE
		p.add_child(h)
		var name_l = _clip(Catalog.MINISTRIES[m])
		name_l.size_flags_horizontal = Control.SIZE_FILL
		name_l.custom_minimum_size.x = 160
		h.add_child(name_l)
		var q = _bar(UITheme.ACCENT, 110)
		q.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h.add_child(q)
		var ql = _label("—", "Muted")
		ql.custom_minimum_size.x = 30
		h.add_child(ql)
		var bl = _label("—")
		bl.custom_minimum_size.x = 76
		bl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		h.add_child(bl)
		var pl = _label("—", "Muted")
		pl.custom_minimum_size.x = 70
		pl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		h.add_child(pl)
		var st = _label("", "Muted")
		st.add_theme_color_override("font_color", UITheme.BAD)
		h.add_child(st)
		_clickable(p, _select_ministry.bind(m))
		v.add_child(p)
		w.min_rows[m] = [p, q, ql, bl, pl, st]
	var e = _card(v, "CardSelected")
	w.min_title = _label("", "Title")
	e.add_child(w.min_title)
	w.min_info = _label("", "Muted", true)
	e.add_child(w.min_info)
	var h1 = _hbox(e)
	h1.add_child(_label("Presupuesto mensual"))
	w.min_budget = _spin(0.0, 1e7, 0.5, 0.0, " M")
	w.min_budget.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h1.add_child(w.min_budget)
	h1.add_child(_button("-10%", func(): w.min_budget.value *= 0.9))
	h1.add_child(_button("+10%", func(): w.min_budget.value *= 1.1))
	h1.add_child(_button("Aplicar", func(): act({"type": "set_ministry_budget", "ministry": selected_ministry, "budget": w.min_budget.value}), "Primary"))
	var h2 = _hbox(e)
	h2.add_child(_label("Gestión privada"))
	w.min_priv = _slider(0.0, 100.0, 5.0, 0.0)
	h2.add_child(w.min_priv)
	w.min_priv_val = _label("0%")
	w.min_priv_val.custom_minimum_size.x = 40
	w.min_priv.value_changed.connect(func(x): w.min_priv_val.text = "%d%%" % int(x))
	h2.add_child(w.min_priv_val)
	h2.add_child(_law_button(func(): act({"type": "set_privatization", "ministry": selected_ministry, "share": w.min_priv.value / 100.0})))
	return v

func _select_ministry(m: String) -> void:
	selected_ministry = m
	if has_game():
		var s: Dictionary = engine.state["services"][m]
		w.min_budget.value = snappedf(s["budget"], 0.5)
		w.min_priv.value = round(s["private_share"] * 20.0) * 5.0
	_refresh_ministries()

func _refresh_ministries() -> void:
	var sv: Dictionary = summary["services"]
	for m in w.min_rows:
		var r = w.min_rows[m]
		var s: Dictionary = sv[m]
		r[0].theme_type_variation = "CardSelected" if m == selected_ministry else "Card"
		r[1].value = s["quality"]
		_tint(r[1], UITheme.grade(s["quality"] / 100.0))
		r[2].text = str(s["quality"])
		r[3].text = money(s["budget"])
		r[4].text = "%d%% priv." % int(round(s["private_share"] * 100.0))
		r[5].text = "HUELGA" if s["strike"] else ""
	var cur: Dictionary = sv[selected_ministry]
	var raw: Dictionary = engine.state["services"][selected_ministry]
	w.min_title.text = Catalog.MINISTRIES[selected_ministry]
	w.min_info.text = "Calidad %d/100 · presupuesto %s/mes (al inicio %s) · %d%% en manos privadas%s" % [cur["quality"], money(cur["budget"]),
		money(float(raw["budget0"]) * float(summary["price_index"])), int(round(cur["private_share"] * 100.0)), " · en huelga" if cur["strike"] else ""]

# ---------------------------------------------------------------- pestaña Política

func _tab_politics() -> Control:
	var v = _page()
	var c = _card(v)
	var g = _grid(c, 4)
	for k in [["regime", "Régimen"], ["capital", "Capital político"], ["corruption", "Corrupción"], ["crisis", "Crisis institucional"],
			["resistance", "Resistencia"], ["trust", "Confianza"], ["protests", "Protestas activas"], ["terms", "Mandatos ganados"]]:
		w["p_" + k[0]] = _kv(g, k[1])
	_section(v, "Concejo")
	w.council = _label("", "Muted")
	v.add_child(w.council)
	w.seat_bar = HBoxContainer.new()
	w.seat_bar.add_theme_constant_override("separation", 1)
	w.seat_bar.custom_minimum_size.y = 16
	v.add_child(w.seat_bar)
	w.parties = _vbox(v, 2)
	_section(v, "Proyectos de ley")
	w.bills = _vbox(v, 4)
	_section(v, "Negociar con un partido")
	var nh = _hbox(v)
	w.neg_party = _option([])
	w.neg_party.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nh.add_child(w.neg_party)
	w.neg_offer = _option(OFFERS)
	w.neg_offer.custom_minimum_size.x = 200
	nh.add_child(w.neg_offer)
	nh.add_child(_button("Negociar", func(): act({"type": "negotiate", "party": _opt(w.neg_party), "offer": _opt(w.neg_offer)}), "Primary"))
	_section(v, "Gobernación y Presidencia")
	w.leaders = _vbox(v, 6)
	_section(v, "Campaña")
	w.campaign = _label("", "Muted", true)
	v.add_child(w.campaign)
	var ch = _hbox(v)
	var promises = []
	for k in Catalog.PROMISES:
		promises.append([k, Catalog.PROMISES[k]["label"]])
	w.promise = _option(promises)
	w.promise.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ch.add_child(w.promise)
	ch.add_child(_button("Prometer", func(): act({"type": "make_promise", "promise": _opt(w.promise)})))
	var ch2 = _hbox(v)
	w.camp_amount = _spin(0.0, 1e6, 5.0, 20.0, " M")
	ch2.add_child(w.camp_amount)
	ch2.add_child(_button("Invertir en campaña", func(): act({"type": "campaign_spend", "amount": w.camp_amount.value})))
	var ch3 = _hbox(v)
	w.focus = _option([])
	w.focus.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ch3.add_child(w.focus)
	ch3.add_child(_button("Enfocar la campaña", func(): act({"type": "campaign_focus", "target": _opt(w.focus)})))
	_section(v, "Gestión")
	var gh = _hbox(v)
	gh.add_child(_label("Transparencia"))
	w.transp = _slider(0.0, 100.0, 5.0, 50.0)
	gh.add_child(w.transp)
	gh.add_child(_button("Aplicar", func(): act({"type": "set_transparency", "value": w.transp.value / 100.0})))
	var ph = _hbox(v)
	w.police = _option(POLICE)
	w.police.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ph.add_child(w.police)
	ph.add_child(_button("Cambiar enfoque policial", func(): act({"type": "set_police_approach", "approach": _opt(w.police)})))
	_section(v, "Régimen")
	var rg = GridContainer.new()
	rg.columns = 2
	rg.add_theme_constant_override("h_separation", 6)
	rg.add_theme_constant_override("v_separation", 6)
	v.add_child(rg)
	rg.add_child(_button("Declarar la emergencia (6 meses)", func(): _ask("Emergencia", "Vas a gobernar por decreto durante 6 meses. Sube la crisis institucional.", {"type": "declare_emergency", "months": 6})))
	rg.add_child(_button("Reformar la reelección", func(): act({"type": "term_limit_reform"})))
	rg.add_child(_button("Postergar las elecciones 12 meses", func(): _ask("Postergar elecciones", "Necesita mayoría especial y erosiona la confianza.", {"type": "postpone_elections", "months": 12})))
	rg.add_child(_button("Restaurar la democracia", func(): act({"type": "restore_democracy"})))
	var coup = _button("Autogolpe", func(): _ask("Autogolpe", "Vas a intentar disolver el Concejo y gobernar sin elecciones. Si fracasa, perdés el cargo.", {"type": "self_coup"}), "Danger")
	rg.add_child(coup)
	return v

func _refresh_politics() -> void:
	var pol: Dictionary = summary["politics"]
	w.p_regime.text = REGIME_LABELS.get(pol["regime"], pol["regime"])
	w.p_capital.text = str(pol["political_capital"])
	w.p_corruption.text = "%d/100" % pol["corruption"]
	w.p_crisis.text = "%d/100" % pol["institutional_crisis"]
	w.p_resistance.text = "%d/100" % pol["resistance"]
	w.p_trust.text = pct(pol["trust"], 0)
	w.p_protests.text = str(pol["protests"])
	w.p_terms.text = str(pol["terms_won"])
	w.council.text = "%s · %d bancas" % [pol["council_name"], pol["council_total"]]
	_clear(w.seat_bar)
	_clear(w.parties)
	var mine = engine.state["politics"]["player_party"]
	for p in pol["parties"]:
		if p["seats"] > 0:
			var r = ColorRect.new()
			r.color = Color(str(p["color"]))
			r.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			r.size_flags_stretch_ratio = float(p["seats"])
			r.tooltip_text = "%s: %d bancas" % [p["name"], p["seats"]]
			w.seat_bar.add_child(r)
		var h = _hbox(w.parties)
		var sw = ColorRect.new()
		sw.color = Color(str(p["color"]))
		sw.custom_minimum_size = Vector2(10, 10)
		sw.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		h.add_child(sw)
		var tag = " (tu partido)" if p["id"] == mine else (" · aliado" if p["coalition"] else "")
		h.add_child(_clip(p["name"] + tag))
		h.add_child(_label("%d bancas" % p["seats"], "Muted"))
		var pl = _label(pct(p["poll"], 0))
		pl.custom_minimum_size.x = 48
		pl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		pl.tooltip_text = "Intención de voto"
		h.add_child(pl)
	_clear(w.bills)
	var bills: Array = pol["bills"]
	if bills.is_empty():
		w.bills.add_child(_label("No hay proyectos en el Concejo.", "Muted"))
	for i in range(bills.size() - 1, maxi(-1, bills.size() - 9), -1):
		var bl: Dictionary = bills[i]
		var h = _hbox(w.bills)
		var t = _label(bl["title"], "", true)
		h.add_child(t)
		var st = _label(str(bl["status"]))
		st.add_theme_color_override("font_color", {"aprobada": UITheme.GOOD, "rechazada": UITheme.BAD}.get(bl["status"], UITheme.WARN))
		h.add_child(st)
		if bl["status"] != "pendiente":
			h.add_child(_label(_dec("%.0f votos" % bl["votes_for"]), "Muted"))
	_clear(w.leaders)
	for k in pol["leaders"]:
		var l: Dictionary = pol["leaders"][k]
		w.leaders.add_child(_label(l["title"], "", true))
		var h = _hbox(w.leaders)
		var b = _bar(UITheme.grade(l["relation"] / 100.0), 80)
		b.value = l["relation"]
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.tooltip_text = "Relación %d/100" % l["relation"]
		h.add_child(b)
		h.add_child(_button("Cooperar", act.bind({"type": "cooperate", "leader": k}), "Flat"))
		h.add_child(_button("Confrontar", act.bind({"type": "confront", "leader": k}), "Flat"))
		h.add_child(_button("Pedir fondos", act.bind({"type": "request_funds", "leader": k}), "Flat"))
	var left = int(pol["next_election"]) - int(summary["month"])
	if pol["regime"] != "democracia":
		w.campaign.text = "Sin elecciones mientras dure el régimen de %s." % REGIME_LABELS.get(pol["regime"], pol["regime"]).to_lower()
	elif pol["campaign"]:
		w.campaign.text = "Campaña en curso: faltan %d meses para votar. Las promesas suben la intención de voto, pero si no se cumplen, se pagan." % left
	else:
		w.campaign.text = "Elecciones en %d meses. La campaña empieza 6 meses antes." % left

# ---------------------------------------------------------------- pestaña Obras

func _tab_works() -> Control:
	var v = _page()
	_section(v, "Obra pública")
	var h = _hbox(v)
	var kinds = []
	for k in Catalog.PUBLIC_WORKS:
		kinds.append([k, Catalog.PUBLIC_WORKS[k]["label"]])
	w.work_kind = _option(kinds)
	w.work_kind.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	w.work_kind.item_selected.connect(func(_i): _refresh_work_cost())
	h.add_child(w.work_kind)
	w.work_district = _option([])
	w.work_district.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(w.work_district)
	var h2 = _hbox(v)
	w.work_cost = _label("", "Muted", true)
	h2.add_child(w.work_cost)
	w.btn_work = _button("Licitar la obra", func(): act({"type": "public_work", "kind": _opt(w.work_kind), "district": int(_opt(w.work_district))}), "Primary")
	h2.add_child(w.btn_work)
	_section(v, "Obras en curso")
	w.works = _vbox(v, 4)
	_section(v, "Nueva línea de transporte")
	var lh = _hbox(v)
	w.line_mode = _option(MODES)
	lh.add_child(w.line_mode)
	w.line_name = LineEdit.new()
	w.line_name.placeholder_text = "Nombre de la línea"
	w.line_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lh.add_child(w.line_name)
	v.add_child(_label("Tocá los distritos en el orden del recorrido. El subte y el tren necesitan una ley y tardan años; el colectivo arranca enseguida.", "Muted", true))
	w.stop_grid = GridContainer.new()
	w.stop_grid.columns = 3
	w.stop_grid.add_theme_constant_override("h_separation", 4)
	w.stop_grid.add_theme_constant_override("v_separation", 4)
	v.add_child(w.stop_grid)
	w.stops_label = _label("Sin paradas", "", true)
	v.add_child(w.stops_label)
	var sh = _hbox(v)
	sh.add_child(_button("Borrar paradas", _clear_stops))
	w.btn_line = _button("Construir la línea", _build_line, "Primary")
	sh.add_child(w.btn_line)
	_section(v, "Tarifas")
	var th = _hbox(v)
	th.add_child(_clip("Boleto del transporte público"))
	w.fare = _spin(0.0, 50.0, 0.05, 0.5)
	th.add_child(w.fare)
	th.add_child(_button("Aplicar", func(): act({"type": "set_fare", "value": w.fare.value})))
	var th2 = _hbox(v)
	th2.add_child(_clip("Peaje para entrar al centro en auto"))
	w.toll = _spin(0.0, 100.0, 0.1, 0.0)
	th2.add_child(w.toll)
	th2.add_child(_law_button(func(): act({"type": "set_toll", "value": w.toll.value})))
	w.social_tariff = CheckBox.new()
	w.social_tariff.text = "Tarifa social para la clase baja"
	w.social_tariff.focus_mode = Control.FOCUS_NONE
	w.social_tariff.toggled.connect(func(on): act({"type": "set_social_tariff", "enabled": on}))
	v.add_child(w.social_tariff)
	_section(v, "Líneas")
	w.lines = _vbox(v, 3)
	return v

func _clear_stops() -> void:
	stops.clear()
	_refresh_stops()

func _build_line() -> void:
	var name = w.line_name.text.strip_edges()
	if name == "":
		name = "Línea %d" % (summary["transport"]["lines"].size() + 1)
	var r = act({"type": "build_transport", "mode": _opt(w.line_mode), "stops": stops.duplicate(), "name": name})
	if r.get("ok", false):
		stops.clear()
		w.line_name.text = ""
		_refresh_stops()

func _refresh_stops() -> void:
	if stops.is_empty():
		w.stops_label.text = "Sin paradas"
		return
	var names = []
	for s in stops:
		names.append(snaps[s]["name"])
	w.stops_label.text = "Recorrido: " + " → ".join(names)

func _refresh_work_cost() -> void:
	if not has_game():
		return
	var k = _opt(w.work_kind)
	var wk: Dictionary = Catalog.PUBLIC_WORKS[k]
	var cost = float(wk["cost"]) * float(engine.state["city"]["cost_scale"]) * float(summary["price_index"])
	w.work_cost.text = "Costo estimado %s · %d meses de obra" % [money(cost), wk["months"]]

func _refresh_works() -> void:
	_refresh_work_cost()
	_clear(w.works)
	var any = false
	for p in engine.state["public_projects"]:
		if p["months_left"] <= 0:
			continue
		any = true
		var h = _hbox(w.works)
		h.add_child(_clip("%s en %s" % [Catalog.PUBLIC_WORKS[p["kind"]]["label"], snaps[p["district"]]["name"]]))
		var b = _bar(UITheme.ACCENT, 100)
		b.value = 100.0 * (1.0 - float(p["months_left"]) / maxf(float(p["months_total"]), 1.0))
		h.add_child(b)
		h.add_child(_label("%d meses" % p["months_left"], "Muted"))
	if not any:
		w.works.add_child(_label("No hay obras públicas en curso.", "Muted"))
	_clear(w.lines)
	for line in summary["transport"]["lines"]:
		var h = _hbox(w.lines)
		h.add_child(_clip("%s · %s" % [line["name"], MODE_LABELS.get(line["mode"], line["mode"])]))
		var st = "en obra, faltan %d meses" % line["months_left"] if line["status"] == "en_obra" else str(line["status"])
		h.add_child(_label(st, "Muted"))

# ---------------------------------------------------------------- pestaña Distritos

func _tab_districts() -> Control:
	var v = _page()
	var h = _hbox(v)
	h.add_child(_label("Indicador"))
	var items = []
	for k in DistrictMap.METRICS:
		items.append([k, DistrictMap.METRICS[k][0]])
	w.metric = _option(items)
	w.metric.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	w.metric.item_selected.connect(func(_i):
		map_metric = _opt(w.metric)
		_refresh_districts())
	h.add_child(w.metric)
	w.dtable = _vbox(v, 2)
	var c = _card(v, "CardSelected")
	w.d_title = _label("", "Title")
	c.add_child(w.d_title)
	w.d_sub = _label("", "Muted", true)
	c.add_child(w.d_sub)
	w.d_grid = _grid(c, 4)
	_section(c, "Zonificación")
	var zh = _hbox(c)
	zh.add_child(_label("Altura máxima"))
	w.zone_floors = _spin(1.0, 80.0, 1.0, 10.0, " pisos")
	zh.add_child(w.zone_floors)
	w.zone_ind = CheckBox.new()
	w.zone_ind.text = "Industria"
	w.zone_ind.focus_mode = Control.FOCUS_NONE
	zh.add_child(w.zone_ind)
	zh.add_child(_law_button(func(): act({"type": "set_zoning", "district": selected_district, "max_floors": int(w.zone_floors.value), "industry": w.zone_ind.button_pressed})))
	var qh = _hbox(c)
	qh.add_child(_button("Licitar una obra acá", func():
		_select_opt(w.work_district, str(selected_district))
		w.tabs.current_tab = 4))
	qh.add_child(_button("Enfocar la campaña acá", func(): act({"type": "campaign_focus", "target": "d%d" % selected_district})))
	return v

func _on_map_pick(id: int) -> void:
	select_district(id)

## Selecciona un distrito (también lo puede llamar el mapa de Codex).
func select_district(id: int) -> void:
	if not has_game() or id < 0 or id >= snaps.size():
		return
	selected_district = id
	var z: Dictionary = snaps[id]["zoning"]
	w.zone_floors.value = float(z.get("max_floors", 10))
	w.zone_ind.button_pressed = bool(z.get("industry", false))
	_select_opt(w.work_district, str(id))
	district_selected.emit(id)
	if _map != null:
		_map.selected = id
		_map.queue_redraw()
	_refresh_districts()

func _refresh_districts() -> void:
	_clear(w.dtable)
	var order = snaps.duplicate()
	var dir = int(DistrictMap.METRICS[map_metric][1])
	order.sort_custom(func(a, b):
		var x = float(a.get(map_metric, 0.0))
		var y = float(b.get(map_metric, 0.0))
		return x > y if dir >= 0 else x < y)
	var lo = INF
	var hi = -INF
	for d in snaps:
		lo = minf(lo, float(d.get(map_metric, 0.0)))
		hi = maxf(hi, float(d.get(map_metric, 0.0)))
	for d in order:
		var p = PanelContainer.new()
		p.theme_type_variation = "CardSelected" if d["district_id"] == selected_district else "Card"
		var h = HBoxContainer.new()
		h.add_theme_constant_override("separation", 8)
		h.mouse_filter = Control.MOUSE_FILTER_IGNORE
		p.add_child(h)
		var n = _clip(d["name"])
		n.size_flags_horizontal = Control.SIZE_FILL
		n.custom_minimum_size.x = 180
		h.add_child(n)
		var val = float(d.get(map_metric, 0.0))
		var b = _bar(_map.color_for(val) if _map != null else UITheme.ACCENT, 120)
		b.value = 100.0 * (val - lo) / maxf(hi - lo, 1e-6) if hi > lo else 50.0
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h.add_child(b)
		var t = _label(DistrictMap.format_value(map_metric, val))
		t.custom_minimum_size.x = 100
		t.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		h.add_child(t)
		_clickable(p, select_district.bind(int(d["district_id"])))
		w.dtable.add_child(p)
	var s: Dictionary = snaps[selected_district]
	w.d_title.text = s["name"]
	var cls: Dictionary = s["classes"]
	w.d_sub.text = "%s · clase baja %s, media %s, alta %s · %d obras privadas en curso · %d edificios abandonados" % [people(s["population"]),
		pct(cls.get("baja", 0.0), 0), pct(cls.get("media", 0.0), 0), pct(cls.get("alta", 0.0), 0), s["construction_projects"].size(), s["abandoned_buildings"].size()]
	_clear(w.d_grid)
	for k in [["unemployment", "Desempleo"], ["crime", "Delito"], ["education", "Educación"], ["approval", "Aprobación"],
			["land_value", "Suelo"], ["rent_m2", "Alquiler m²"], ["vacancy", "Vacancia"], ["happiness", "Felicidad"],
			["commute_minutes", "Viaje"], ["accessibility", "Accesibilidad"], ["condition", "Edificios"], ["gentrification", "Gentrificación"],
			["investment", "Inversión"], ["pollution", "Contaminación"], ["congestion", "Congestión"], ["flood_risk", "Inundación"]]:
		var lab = _kv(w.d_grid, k[1])
		var val = float(s.get(k[0], 0.0))
		if DistrictMap.METRICS.has(k[0]):
			lab.text = DistrictMap.format_value(k[0], val)
		elif k[0] == "rent_m2":
			lab.text = _dec("%.1f" % val)
		else:
			lab.text = _dec("%.2f" % val)
	if _map != null:
		_map.set_data(snaps, map_metric)
		_map.selected = selected_district

# ---------------------------------------------------------------- pestaña Economía

func _tab_economy() -> Control:
	var v = _page()
	_section(v, "Modelo económico")
	v.add_child(_label("Cada modelo cambia impuestos, privatizaciones, regulación y alquileres de una sola vez. Ninguno es mejor: cambian quién gana y quién pierde.", "Muted", true))
	w.models = {}
	for m in MODEL_ORDER:
		var p = PanelContainer.new()
		p.theme_type_variation = "Card"
		var h = HBoxContainer.new()
		h.add_theme_constant_override("separation", 10)
		p.add_child(h)
		var tv = VBoxContainer.new()
		tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tv.add_child(_label(Catalog.ECONOMIC_MODELS[m]["label"], "Title"))
		tv.add_child(_label(MODEL_TEXT[m], "Muted", true))
		h.add_child(tv)
		var b = _law_button(func(): act({"type": "set_economic_model", "model": m}))
		b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		b.custom_minimum_size.x = 150
		h.add_child(b)
		v.add_child(p)
		w.models[m] = [p, b]
	_section(v, "Mercado")
	var rh = _hbox(v)
	w.rent = _option(RENT)
	w.rent.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rh.add_child(w.rent)
	rh.add_child(_law_button(func(): act({"type": "set_rent_control", "level": int(_opt(w.rent))})))
	for k in [["business", "Regulación empresarial", "set_business_regulation"], ["env", "Regulación ambiental", "set_env_regulation"]]:
		var h = _hbox(v)
		var l = _clip(k[1])
		l.size_flags_horizontal = Control.SIZE_FILL
		l.custom_minimum_size.x = 170
		h.add_child(l)
		var s = _slider(0.0, 100.0, 5.0, 50.0)
		h.add_child(s)
		var t = k[2]
		h.add_child(_law_button(func(): act({"type": t, "value": s.value / 100.0})))
		w["reg_" + k[0]] = s
	var vh = _hbox(v)
	vh.add_child(_clip("Impuesto a terrenos baldíos"))
	w.vacant = _spin(0.0, 10.0, 0.1, 0.0, " %")
	vh.add_child(w.vacant)
	vh.add_child(_law_button(func(): act({"type": "set_vacant_land_tax", "rate": w.vacant.value / 100.0})))
	var ph = _hbox(v)
	w.prices = CheckBox.new()
	w.prices.text = "Control de precios"
	w.prices.focus_mode = Control.FOCUS_NONE
	w.prices.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ph.add_child(w.prices)
	ph.add_child(_law_button(func(): act({"type": "set_price_controls", "enabled": w.prices.button_pressed})))
	_section(v, "Otras medidas")
	var oh = _hbox(v)
	oh.add_child(_button("Reforma de incentivos a la inversión", func(): act({"type": "incentive_reform"})))
	var th = _hbox(v)
	w.partner = LineEdit.new()
	w.partner.placeholder_text = "Socio comercial (ciudad o país)"
	w.partner.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	th.add_child(w.partner)
	th.add_child(_button("Firmar acuerdo comercial", func():
		var pn = w.partner.text.strip_edges()
		act({"type": "sign_trade_agreement", "partner": pn if pn != "" else "socio"})))
	v.add_child(_button("Expropiar empresas", func(): _ask("Expropiar", "El Estado se queda con empresas privadas. Necesita mayoría especial, ahuyenta inversiones y puede provocar fuga de capitales.", {"type": "expropriate"}), "Danger"))
	return v

func _refresh_economy() -> void:
	var cur = summary["policy"]["economic_model"]
	var lt = _law_text()
	for m in w.models:
		w.models[m][0].theme_type_variation = "CardSelected" if m == cur else "Card"
		w.models[m][1].disabled = m == cur
		w.models[m][1].text = "Vigente" if m == cur else lt

# ---------------------------------------------------------------- columna izquierda

func _refresh_left() -> void:
	_clear(w.decisions)
	var decs: Array = summary["decisions"]
	w.decisions_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL if not decs.is_empty() else Control.SIZE_FILL
	w.decisions_scroll.custom_minimum_size.y = 260 if not decs.is_empty() else 28
	if decs.is_empty():
		w.decisions.add_child(_label("No hay decisiones pendientes.", "Muted"))
	for d in decs:
		var c = _card(w.decisions, "CardSelected")
		c.add_child(_label(str(d.get("title", "")), "Title", true))
		c.add_child(_label(str(d.get("text", "")), "Muted", true))
		var left = int(d.get("expires", summary["month"])) - int(summary["month"])
		c.add_child(_label("Si no decidís en %d meses: %s" % [maxi(left, 0), _option_label(d, str(d.get("default", "")))], "Muted", true))
		var g = VBoxContainer.new()
		g.add_theme_constant_override("separation", 4)
		c.add_child(g)
		for o in d.get("options", []):
			var b = _button(str(o["label"]), act.bind({"type": "decide", "decision_id": d["id"], "option": o["id"]}))
			b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			b.alignment = HORIZONTAL_ALIGNMENT_LEFT
			if o["id"] == d.get("default", ""):
				b.tooltip_text = "Es lo que pasa si no decidís a tiempo"
			g.add_child(b)
	_clear(w.news)
	var news: Array = summary["news"]
	for i in range(news.size() - 1, -1, -1):
		var n: Dictionary = news[i]
		var v = VBoxContainer.new()
		v.add_theme_constant_override("separation", 0)
		v.add_child(_label(_date_text(int(n.get("month", 0))), "Muted"))
		v.add_child(_label(str(n.get("text", "")), "", true))
		w.news.add_child(v)

func _option_label(d: Dictionary, id: String) -> String:
	for o in d.get("options", []):
		if o["id"] == id:
			return str(o["label"]).to_lower()
	return id

# ---------------------------------------------------------------- refresco general

## Listas que dependen de la ciudad: distritos y partidos.
func _rebuild_static_lists() -> void:
	snaps = engine.get_district_snapshots()
	summary = engine.get_city_summary()
	var ds = []
	for d in snaps:
		ds.append([str(d["district_id"]), d["name"]])
	_fill_option(w.work_district, ds)
	var focus = [["baja", "Clase baja"], ["media", "Clase media"], ["alta", "Clase alta"]]
	for d in snaps:
		focus.append(["d%d" % d["district_id"], d["name"]])
	_fill_option(w.focus, focus)
	var parties = []
	var mine = engine.state["politics"]["player_party"]
	for p in summary["politics"]["parties"]:
		if p["id"] != mine:
			parties.append([p["id"], p["name"]])
	_fill_option(w.neg_party, parties)
	_clear(w.stop_grid)
	for d in snaps:
		var id = int(d["district_id"])
		var b = _button(d["name"], _add_stop.bind(id), "Flat")
		b.clip_text = true
		b.tooltip_text = d["name"]
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		w.stop_grid.add_child(b)
	_refresh_stops()

func _add_stop(id: int) -> void:
	if stops.is_empty() or stops[stops.size() - 1] != id:
		stops.append(id)
	_refresh_stops()

## Copia al panel los valores actuales de las políticas (sólo al conectar,
## para no pisar lo que el jugador está editando).
func _sync_controls() -> void:
	var pol: Dictionary = engine.state["policy"]
	for tax in TAX_LABELS:
		w["tax_spin_" + tax].value = snappedf(float(pol["taxes"][tax]) * 100.0, 0.05)
	w.indexation.set_pressed_no_signal(bool(pol["budget_indexation"]))
	w.social_tariff.set_pressed_no_signal(bool(pol["social_tariff"]))
	w.fare.value = float(pol["fare"])
	w.toll.value = float(pol["toll"])
	w.transp.value = float(pol["transparency"]) * 100.0
	_select_opt(w.police, str(pol["police_approach"]))
	_select_opt(w.rent, str(pol["rent_control"]))
	w.reg_business.value = float(pol["business_regulation"]) * 100.0
	w.reg_env.value = float(pol.get("env_regulation", 0.5)) * 100.0
	w.vacant.value = float(pol["vacant_land_tax"]) * 100.0
	w.prices.set_pressed_no_signal(bool(pol["price_controls"]))
	w.city.text = CITY_LABELS.get(str(engine.state["city"].get("id", "")), str(engine.state["city"]["name"]))
	_select_ministry(selected_ministry)

func refresh() -> void:
	if not _built or not has_game():
		return
	summary = engine.get_city_summary()
	snaps = engine.get_district_snapshots()
	var hist: Array = engine.get_history()
	_refresh_topbar()
	_refresh_summary(hist)
	_refresh_budget()
	_refresh_ministries()
	_refresh_politics()
	_refresh_works()
	_refresh_districts()
	_refresh_economy()
	_refresh_left()
	var lt = _law_text()
	for b in _law_buttons:
		if not b.disabled:
			b.text = lt

func _refresh_topbar() -> void:
	var dt: Dictionary = summary["date"]
	const MONTHS = ["enero", "febrero", "marzo", "abril", "mayo", "junio", "julio", "agosto", "septiembre", "octubre", "noviembre", "diciembre"]
	w.city.text = str(summary["city"])
	w.date.text = "%s de %d · mes %d" % [MONTHS[int(dt["month"]) - 1], dt["year"], summary["month"]]
	var b: Dictionary = summary["budget"]
	w.chip_cash.text = money(b["cash"])
	w.chip_balance.text = money(b["balance"])
	w.chip_balance.add_theme_color_override("font_color", UITheme.GOOD if b["balance"] >= 0 else UITheme.BAD)
	w.chip_debt.text = money(b["debt"])
	var ap = int(summary["politics"]["approval"])
	w.chip_approval.text = "%d%%" % ap
	w.chip_approval.add_theme_color_override("font_color", UITheme.grade((ap - 25.0) / 40.0))
	w.chip_unemployment.text = pct(summary["unemployment"])
	w.chip_unemployment.add_theme_color_override("font_color", UITheme.grade(1.0 - (summary["unemployment"] - 0.04) / 0.12))
	w.chip_inflation.text = pct(summary["inflation_annual"])
	var reg = summary["politics"]["regime"]
	w.chip_regime.text = REGIME_LABELS.get(reg, reg)
	w.chip_regime.add_theme_color_override("font_color", UITheme.TEXT if reg == "democracia" else UITheme.BAD)
