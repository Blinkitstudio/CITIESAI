extends RefCounted
## El panel del intendente se arma, muestra los datos del motor y sus
## controles generan acciones válidas.

const MayorPanel = preload("res://mayor_ui/mayor_panel.gd")

func _panel(institutions: String = "completo"):
	# El runner corre en SceneTree._init, sin árbol todavía: el panel se arma
	# fuera del árbol, como lo haría _ready.
	var p = MayorPanel.new()
	p._ready()
	p.start_game("buenos_aires", 3, {"institutions": institutions})
	return p

func _done(p) -> void:
	p.free()

func test_panel_shows_engine_data(t) -> void:
	var p = _panel()
	t.check(p.has_game(), "el panel no arrancó la partida")
	t.check(p.w.chip_cash.text != "—" and p.w.chip_approval.text.ends_with("%"), "la barra superior no muestra datos")
	t.check(p.w.dtable.get_child_count() == 15, "la tabla de distritos no tiene las 15 comunas (%d)" % p.w.dtable.get_child_count())
	t.check(p.w.min_rows.size() == 16, "faltan ministerios")
	t.check(p.w.parties.get_child_count() >= 3, "no se listan los partidos del Concejo")
	var t0 = Time.get_ticks_usec()
	p.engine.advance_months(12)
	var per = (Time.get_ticks_usec() - t0) / 12000.0
	t.check(p.w.kpi_approval[1].values.size() >= 12, "los gráficos de tendencia no acumulan historia")
	t.check(p.w.news.get_child_count() > 0, "no hay noticias")
	t.check(p.w.rev.get_child_count() >= 3 and p.w.exp.get_child_count() >= 2, "no se desglosa el presupuesto")
	t.check(per < 120.0, "mes + refresco del panel demasiado lento: %.1f ms" % per)
	t.log("mes con refresco del panel: %.1f ms" % per)
	_done(p)

func test_controls_send_actions(t) -> void:
	var p = _panel()
	p.w.tax_spin_property.value = 1.5
	var r = p.act({"type": "set_tax", "tax": "property", "rate": p.w.tax_spin_property.value / 100.0})
	t.check(r.get("pending", false), "la suba del ABL no fue al Concejo")
	t.check(p._law_buttons[0].text == "Enviar al Concejo", "los botones de ley no dicen Enviar al Concejo")
	var found = false
	for row in p.w.bills.get_children():
		for c in row.get_children():
			if c is Label and "ABL" in c.text or (c is Label and "inmobiliario" in c.text.to_lower()):
				found = true
	t.check(found or p.w.bills.get_child_count() > 0, "el proyecto no aparece en la lista del Concejo")
	# Obra pública desde los controles.
	p._select_opt(p.w.work_kind, "escuela")
	p.select_district(7)
	var n0 = p.engine.state["public_projects"].size()
	p.w.btn_work.pressed.emit()
	t.check(p.engine.state["public_projects"].size() == n0 + 1, "el botón Licitar no creó la obra")
	t.check(p.w.works.get_child_count() >= 1, "la obra no aparece en curso")
	# Línea de colectivo con paradas elegidas en orden.
	p._select_opt(p.w.line_mode, "bus")
	for d in [7, 8, 9]:
		p._add_stop(d)
	p._add_stop(9)
	t.check(p.stops == [7, 8, 9], "las paradas repetidas no se filtraron")
	var l0 = p.engine.state["transport"]["lines"].size()
	p.w.btn_line.pressed.emit()
	t.check(p.engine.state["transport"]["lines"].size() == l0 + 1, "no se creó la línea")
	t.check(p.stops.is_empty(), "las paradas no se limpiaron tras construir")
	_done(p)

func test_decisions_and_game_over(t) -> void:
	var p = _panel("simplificado")
	t.check(p._law_buttons[0].text == "Decretar", "con instituciones simplificadas los botones deberían decir Decretar")
	var resolved = false
	for i in 120:
		p.engine.advance_month()
		if not p.engine.state["decisions"].is_empty():
			var card = p.w.decisions.get_child(0)
			var grid = card.get_child(0).get_child(card.get_child(0).get_child_count() - 1)
			var id0 = p.engine.state["decisions"][0]["id"]
			grid.get_child(0).pressed.emit()
			resolved = true
			for d in p.engine.state["decisions"]:
				if d["id"] == id0:
					resolved = false
			break
	t.check(resolved, "no apareció o no se pudo resolver ninguna decisión en 10 años")
	p.engine.game_over.emit("Prueba")
	t.check(p._overlay.visible and p.w.over_reason.text == "Prueba", "no se mostró el fin de partida")
	p.save_path = "user://test_mayor_ui.save"
	p._on_menu(100, null)
	var month = p.engine.state["month"]
	p._on_menu(101, null)
	t.check(p.engine.state["month"] == month, "guardar y cargar desde el menú no recuperó la partida")
	_done(p)
