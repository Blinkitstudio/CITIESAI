extends SceneTree
## Demo independiente del panel del intendente, sin escenas:
##
##   godot --path . --script mayor_ui/demo.gd
##   godot --path . --script mayor_ui/demo.gd -- sao_paulo 42
##   godot --path . --script mayor_ui/demo.gd -- buenos_aires 7 --months 24 --tab 2 --shot /tmp/panel.png
##   (--decision avanza hasta que aparece una decisión pendiente)

const MayorPanel = preload("res://mayor_ui/mayor_panel.gd")

var panel
var _shot = ""
var _frames = 0

func _initialize() -> void:
	var args = OS.get_cmdline_user_args()
	var city = "buenos_aires"
	var seed_value = 7
	var months = 0
	var tab = 0
	var until_decision = false
	var i = 0
	var pos = 0
	while i < args.size():
		var a: String = args[i]
		if a == "--shot" and i + 1 < args.size():
			_shot = args[i + 1]
			i += 1
		elif a == "--months" and i + 1 < args.size():
			months = int(args[i + 1])
			i += 1
		elif a == "--decision":
			until_decision = true
		elif a == "--tab" and i + 1 < args.size():
			tab = int(args[i + 1])
			i += 1
		elif pos == 0:
			city = a
			pos += 1
		else:
			seed_value = int(a)
		i += 1
	root.title = "Cities AI · Panel del intendente"
	panel = MayorPanel.new()
	root.add_child(panel)
	if not panel._built:
		panel._ready()
	panel.start_game(city, seed_value)
	if months > 0:
		panel.engine.advance_months(months)
	if until_decision:
		for _m in 120:
			if not panel.engine.state["decisions"].is_empty():
				break
			panel.engine.advance_month()
	panel.refresh()
	panel.w.tabs.current_tab = tab

func _process(_delta: float) -> bool:
	if _shot == "":
		return false
	_frames += 1
	if _frames == 20:
		var img = root.get_texture().get_image()
		img.save_png(_shot)
		print("captura: ", _shot)
		return true
	return false
