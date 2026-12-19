extends Node2D

const City = preload("res://city.gd")
const INK = Color("142932")
const MINT = Color("9cecbb")
const GOLD = Color("ffd166")
const CODES=["ba","sp","ny","mx"]
const CITIES=["Buenos Aires","São Paulo","Nueva York","CDMX"]
var city_id=0
var SAVE=""
var atlas={}
var diagram=false
var rail=preload("res://rail.gd").new()
var overview=preload("res://overview.gd").new()
var frame=Control.new()
var menu=PopupMenu.new()
var districts=PopupMenu.new()
var signs={}
var city = City.new()
var selected = 4
var origin = -1
var zoom = true
var panel = Control.new()
var confirm_reset = false
var elapsed = 0.0
var tick = 0.0
var night = 0.0
var dusk = 0.0
var season = 0
var clock_mode = 0
var urban=preload("res://urban.gd").new()
const SEASONS = ["Verano","Otoño","Invierno","Primavera"]
var layer = 0

func _ready():
	add_child(urban)
	frame.position=Vector2(0,76)
	frame.size=Vector2(875,635)
	frame.clip_contents=true
	frame.mouse_filter=Control.MOUSE_FILTER_IGNORE
	add_child(frame)
	frame.add_child(overview)
	panel.mouse_filter=Control.MOUSE_FILTER_IGNORE
	add_child(panel)
	add_child(menu)
	add_child(districts)
	for title in CITIES: menu.add_item(title)
	menu.id_pressed.connect(load_city)
	districts.id_pressed.connect(visit)
	load_city(0)

func visit(j):
	if diagram:
		choose_station(j)
		return
	if origin!=-1: city.connect_bus(origin,j)
	origin=-1
	selected=j
	zoom=true
	confirm_reset=false
	refresh()

func load_city(id):
	city_id=id
	diagram=false
	var code=CODES[id]
	atlas=JSON.parse_string(FileAccess.get_file_as_string("res://maps/"+code+".json"))
	city=City.new()
	city.configure(atlas.places)
	SAVE="user://cities_"+code+"_v2.save"
	rail.configure(atlas)
	overview.setup(self,code)
	urban.cache.clear()
	urban.code=code
	urban.scenes=atlas.scenes
	urban.places=atlas.places
	urban.key=""
	districts.clear()
	for j in city.NAMES.size(): districts.add_item(city.NAMES[j],j)
	districts.max_size=Vector2i(350,550)
	selected=31 if id==0 else 0
	origin=-1
	zoom=true
	layer=0
	confirm_reset=false
	if FileAccess.file_exists(SAVE):
		var data=FileAccess.open(SAVE,FileAccess.READ).get_var()
		if data is Dictionary:
			rail.configure(atlas,data.get("metro_links",[]))
			for key in fields():
				if data.has(key): city.set(key,data[key])
	refresh()

func fields():
	return ["acquisitions","tax","activity","projects","investment","uses","expansion","b","health","growth","jobs","built","lines","deals","cash","q","mode","dictatorship","conflict","news"]

func _process(delta):
	if not get_window().has_focus(): return
	elapsed+=delta
	tick+=delta
	var step=1.0/24.0
	if tick>=step:
		tick=fmod(tick,step)
		if not zoom: overview.queue_redraw()
		queue_redraw()

# Adaptación 2D de terreno.gd de NUAR. El reloj visual no avanza turnos.
func atmosphere():
	season=(mini(city.q,15)+(2 if city_id>=2 else 0))%4
	var sun=cos(TAU*elapsed/96.0)
	if clock_mode: sun=1.0 if clock_mode==1 else -1.0
	night=1.0-smoothstep(0.04,0.52,sun)
	dusk=1.0-smoothstep(0.0,0.40,absf(sun-0.28))

# Bocanadas de NUAR simplificadas a círculos con edad, deriva y opacidad.
func plume(source,seed,dust=false):
	for n in 5:
		var age=fposmod(elapsed/(2.0 if dust else 4.5)+seed+n*0.2,1.0)
		var wind=sin(elapsed*1.7+seed+age*3.0)
		var pos=source+Vector2((14+wind*6)*age,-age*(14 if dust else 40))
		var tint=Color("edc998") if dust else Color("edf0f4")
		tint.a=sin(age*PI)*0.5
		draw_circle(pos,2+age*6,tint)
		draw_circle(pos+Vector2(3,wind*2),1+age*4,tint)


func button(x,y,w,title,action,off=false,highlight=false):
	var btn=Button.new()
	btn.position=Vector2(x,y)
	btn.size=Vector2(w,34)
	btn.text=title
	btn.disabled=off
	if y>=261 and y<493:
		btn.tooltip_text=["+15 transporte. Reduce el desgaste.","−8 delito. Reduce el desgaste. Cuesta $1 M por trimestre.","Tasas para toda la ciudad. Bajas favorecen la inversión pero recaudan 6 M menos. Altas hacen lo contrario.","+12 educación.","−10 delito.","+32 de estado antes del desgaste."][int((y-261)/38.0)]
	btn.add_theme_font_size_override("font_size",15)
	var style=StyleBoxFlat.new()
	style.bg_color=Color("276458") if highlight else Color("294550")
	style.set_corner_radius_all(7)
	btn.add_theme_stylebox_override("normal",style)
	btn.pressed.connect(func():
		confirm_reset=false
		action.call()
		refresh())
	panel.add_child(btn)

func refresh():
	atmosphere()
	frame.visible=not zoom
	if zoom: urban.rebuild(city,selected,zoom)
	else: overview.queue_redraw()
	var data={"metro_links":rail.links}
	for key in fields(): data[key]=city.get(key)
	FileAccess.open(SAVE,FileAccess.WRITE).store_var(data)
	for child in panel.get_children():
		panel.remove_child(child)
		child.queue_free()
	button(180,21,182,CITIES[city_id]+"  ▾",func(): menu.popup(Rect2i(180,56,195,0)))
	button(900,85,355,city.NAMES[selected]+"  ▾",func(): districts.popup(Rect2i(890,120,355,480)))
	if not diagram: button(331,95,212,SEASONS[season]+"  ·  "+["Ciclo automático","Día fijo","Noche fija"][clock_mode],func(): clock_mode=(clock_mode+1)%3)
	var end=city.ending()!=""
	var j=selected
	button(1045,19,214,"Avanzar trimestre  →",func(): origin=-1; rail.advance(city),end,true)
	button(689,95,166,"Mapa general" if zoom else "Ver barrio 3D",func(): change_view(not zoom,false))
	if diagram:
		button(20,95,146,"Mapa general",func(): change_view(false,false))
		button(180,95,120,"Toda la red",func(): rail.filter=-1; overview.center_rail())
		for n in atlas.metro.size():
			button(312+n*54,95,47,rail.title(n),focus_route.bind(n),false,rail.filter==n)
		button(900,342,355,"Iniciar obra" if rail.issue(city)=="" else rail.issue(city),func(): rail.build(city),rail.issue(city)!="",true)
		button(900,382,355,"Borrar selección",func(): rail.clear())
		queue_redraw()
		return
	button(20,95,170,["Vista urbana","Estado","Desarrollo","Delito","Educación","Transporte"][layer],func(): layer=(layer+1)%6; change_view(false,false))
	button(200,95,116,"Subte" if city_id==0 else "Metro",func(): change_view(false,true),false,true)
	for k in 6:
		if k==2:
			button(900,337,355,"Tasas municipales   ·   "+city.TAX[city.tax]+"   →",taxes,end)
			continue
		var label=city.JOB[k]+"    $%d M   ·   %d T"%[city.COST[k],city.TIME[k]]
		if k<2 and city.built[j][k]: label=city.JOB[k]+"   ✓"
		button(900,261+38*k,355,label,project.bind(k),not city.available(j,k))
	button(900,493,355,"Cancelar recorrido" if origin!=-1 else "Nueva línea de bus   ·   $20 M",route,end or city.cash<20,true)
	button(900,579,355,city.MODES[city.mode]+"   →   Cambiar $10 M",policy,end or city.cash<10)
	button(900,617,355,"Restaurar democracia   $12 M" if city.dictatorship else "Instaurar dictadura   $12 M",regime,end or city.cash<12)
	for n in 2:
		button(900+n*180,686,175,["Bahía Azul","Santa Clara"][n]+("  ✓" if n in city.deals else "  $18 M"),trade.bind(n),end or city.cash<18 or n in city.deals)
	var pending=confirm_reset
	button(900,750,355,"¿Confirmar reinicio?" if pending else "Nueva partida",reset.bind(pending))
	queue_redraw()

func change_view(close,plan):
	origin=-1
	zoom=close
	diagram=plan
	if plan: overview.center_rail()
	rail.filter=-1
	rail.clear()

func choose_station(j):
	selected=j
	if rail.source<0 or rail.target>=0:
		rail.source=j
		rail.target=-1
	else: rail.target=j
	refresh()

func focus_route(n):
	rail.filter=n if rail.filter!=n else -1

func reset(ok):
	if not ok:
		confirm_reset=true
		return
	city=City.new()
	city.configure(atlas.places)
	rail.configure(atlas)
	origin=-1
	selected=31 if city_id==0 else 0
	zoom=false
	layer=0

func project(k):
	origin=-1
	city.start(selected,k)

func taxes():
	origin=-1
	city.tax=(city.tax+1)%3
	city.news=["Menos recaudación y más incentivo para invertir.","Tasas equilibradas en toda la ciudad.","Mayor recaudación inmediata y menos incentivo para invertir."][city.tax]

func policy():
	origin=-1
	city.mode=(city.mode+1)%3
	city.cash-=10
	city.news=["Privatización · Los barrios con transporte ≥50 atraen inversión.","Economía mixta · Educación y transporte suben un punto por trimestre.","Comunismo · Se priorizan los servicios por debajo de 60."][city.mode]

func regime():
	origin=-1
	city.dictatorship=not city.dictatorship
	city.cash-=12
	city.conflict=35 if city.dictatorship else 0
	city.news="Sin elecciones. Con menos de 55% de apoyo crece el conflicto." if city.dictatorship else "Se restablecieron las elecciones."

func trade(n):
	origin=-1
	city.cash-=18
	city.deals.append(n)
	city.news="Acuerdo firmado. Ingreso +$6 M y transporte en "+city.NAMES[5]+" −1 por trimestre."

func route():
	origin=selected if origin==-1 else -1
	zoom=false

func _unhandled_input(event):
	if event is InputEventMouseButton and event.button_index==1 and not event.pressed:
		overview.dragging=false
	if not event is InputEventMouse: return
	if not Rect2(0,76,875,635).has_point(event.position): return
	if zoom:
		if event is InputEventMouseButton and event.pressed:
			if event.button_index==1:
				for id in signs:
					if signs[id].has_point(event.position):
						visit(id)
						return
			if event.button_index==MOUSE_BUTTON_WHEEL_UP: urban.camera.size=maxf(60,urban.camera.size*0.85)
			if event.button_index==MOUSE_BUTTON_WHEEL_DOWN: urban.camera.size=minf(205,urban.camera.size*1.18)
		if event is InputEventMouseMotion and event.button_mask&1:
			var shift=urban.camera.global_basis*Vector3(-event.relative.x,event.relative.y,0)*urban.camera.size/875.0
			shift.y=0
			urban.camera.position=urban.home+(urban.camera.position+shift-urban.home).limit_length(55)
	else: overview.handle(event,event.position-frame.position)

func txt(x,y,value,size=16,color=Color.WHITE,width=-1):
	draw_string(ThemeDB.fallback_font,Vector2(x,y),str(value),HORIZONTAL_ALIGNMENT_LEFT,width,size,color)

func guide():
	signs.clear()
	for exit in urban.exits:
		var target=exit[1]
		var pos=urban.screen(Vector3(exit[2].x,0,exit[2].y))
		if not Rect2(10,150,850,500).has_point(pos): continue
		var dir=pos.direction_to(urban.screen(Vector3(exit[2].x+exit[3].x,0,exit[2].y+exit[3].y)))
		var title=city.NAMES[target]
		var width=ThemeDB.fallback_font.get_string_size(title,HORIZONTAL_ALIGNMENT_LEFT,-1,14).x+42
		var rect=Rect2(clampf(pos.x-width/2,6,869-width),pos.y-44,width,25)
		var blocked=false
		for old in signs.values():
			if rect.grow(4).intersects(old): blocked=true
		if blocked: continue
		signs[target]=rect
		draw_line(pos,pos-Vector2(0,20),INK,3)
		draw_rect(rect,Color("155348"))
		draw_rect(rect,Color("e5f5dc"),false,1.5)
		txt(rect.position.x+8,rect.position.y+18,title,14)
		var arrow=rect.end-Vector2(16,12)
		draw_line(arrow-dir*7,arrow+dir*7,Color.WHITE,2,true)
		for k in [-1,1]: draw_line(arrow+dir*7,arrow+dir.rotated(PI/2)*k*5,Color.WHITE,2,true)

func _draw():
	atmosphere()
	draw_rect(Rect2(0,0,1280,800),INK)
	if zoom:
		urban.light(elapsed,night,dusk)
		draw_texture(urban.get_texture(),Vector2(0,76))
		for source in urban.clouds:
			var loc=urban.screen(source[0])
			if Rect2(12,130,830,560).has_point(loc): plume(loc,source[0].x,source[1])
		guide()
		draw_rect(Rect2(9,672,410,28),Color("122630de"))
		txt(16,691,"© OpenStreetMap contributors · ODbL   /   Rueda y arrastre",13)
	txt(24,47,"CITIES AI",28,MINT)
	txt(377,45,"T%d / 16"%mini(16,city.q+1),17)
	txt(483,45,"$%d M   (%+d M/T)"%[city.cash,city.income()],19,GOLD)
	txt(764,45,"Aprobación   %d%%"%city.score(),19,MINT)
	var j=selected
	var d=city.b[j]

	txt(900,139,"Educación %d    Delito %d    Transporte %d"%d,15)
	txt(900,156,"Estado %d/100     Desarrollo %d/100"%[city.health[j],city.growth[j]],16,GOLD)
	if diagram:
		transit_panel()
		return
	txt(900,180,"Vivienda %d   Oficinas %d   Industria %d"%city.activity[j],15)
	var investment="Inversión %d/100"%city.investment[j]
	if city.projects.has(j):
		var project_data=city.projects[j]
		investment+="   ·   "+city.SECTOR[project_data[0]]+" en "+str(project_data[1])+" T"
	txt(900,203,investment,15,MINT)
	var status="Servicios públicos"
	if city.jobs.has(j):
		var job=city.jobs[j]
		status=city.JOB[job[0]]+" · Faltan %d T"%job[1]
	txt(900,239,status,16)

	txt(900,564,"Dictadura · Conflicto %d/100"%city.conflict if city.dictatorship else "Democracia · Meta electoral 60%",17,GOLD)
	txt(900,676,"COMERCIO   /   +$6 M POR TRIMESTRE",13)
	txt(24,745,city.ending() if city.ending() else ("Elegí el destino desde "+city.NAMES[origin] if origin!=-1 else city.news),17,MINT,830)
	txt(24,778,"Tocá los carteles verdes para cambiar de barrio. La industria reúne tres lotes vecinos.",15)

func transit_panel():
	txt(900,195,"AMPLIAR LA RED",15,MINT)
	txt(900,225,"Desde   "+(city.NAMES[rail.source] if rail.source>=0 else "—"),18)
	txt(900,252,"Hasta    "+(city.NAMES[rail.target] if rail.target>=0 else "—"),18)
	if rail.target>=0:
		txt(900,285,"$%d M   ·   %d trimestres"%[rail.cost(),rail.duration()],18,GOLD)
	else:
		txt(900,285,"Seleccioná dos barrios en el plano.",16,GOLD)
	txt(900,313,"Al abrir, +25 de transporte en ambos barrios.",15)
	var y=453
	if rail.filter>=0:
		txt(900,y,"LÍNEA "+rail.title(rail.filter)+"    /    BARRIOS",16,MINT)
		for id in atlas.metro[rail.filter]:
			y+=28
			txt(905,y,city.NAMES[int(id)],16)
	else:
		txt(900,y,"OBRAS Y APERTURAS",16,MINT)
		if rail.links.is_empty(): txt(900,y+32,"Todavía no iniciaste ampliaciones.",15)
		for index in range(rail.links.size()-1,maxi(-1,rail.links.size()-6),-1):
			var link=rail.links[index]
			y+=32
			txt(900,y,city.NAMES[link[0]]+" — "+city.NAMES[link[1]],15,Color.WHITE,355)
			y+=20
			txt(900,y,"En servicio" if link[2]==0 else "En obra · faltan %d T"%link[2],14,GOLD)
	txt(24,745,city.ending() if city.ending() else city.news,17,MINT,830)
	txt(24,777,"Elegí una línea para ver sus barrios. Los tramos punteados están en obra.",15)
