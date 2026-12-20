extends Node2D

const City = preload("res://city.gd")
const INK = Color("0e1926")
const MINT = Color("62e5c2")
const GOLD = Color("ffcc72")
const CODES=["ba","sp","ny","mx"]
const CITIES=["Buenos Aires","São Paulo","Nueva York","CDMX"]
var city_id=0
var SAVE=""
var temporary_session=false
var atlas={}
var metrics=preload("res://indicators.gd").new()
var neighbors=preload("res://vecinos.gd").new()
var layers_menu=PopupMenu.new()
var speed=1
var progress=0.0
var starts={}
var last_save=0.0
var page=0
var property_id=-1
var feed=false
var click_at=Vector2(-100,-100)
var diagram=false
var tab=0
var destination=-1
var detail=0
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
	add_child(layers_menu)
	for title in metrics.TITLES: layers_menu.add_item(title)
	layers_menu.id_pressed.connect(func(k): layer=k; change_view(false,false); overview.pan=Vector2.ZERO; overview.scale_factor=.026; refresh())
	add_child(districts)
	for title in CITIES: menu.add_item(title)
	menu.id_pressed.connect(load_city)
	districts.id_pressed.connect(visit)
	load_city(0)

func visit(j):
	property_id=-1
	feed=false
	if diagram:
		choose_station(j)
		return
	if origin!=-1:
		destination=j
		refresh()
		return
	origin=-1
	selected=j
	detail=0
	zoom=true
	confirm_reset=false
	refresh()

func load_city(id):
	if SAVE!="" and selected>=0: save_game()
	city_id=id
	clear_local()
	tab=0
	destination=-1
	detail=0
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
	if not temporary_session and FileAccess.file_exists(SAVE):
		var data=FileAccess.open(SAVE,FileAccess.READ).get_var()
		if data is Dictionary:
			rail.configure(atlas,data.get("metro_links",[]))
			metrics.previous=data.get("previous",[])
			neighbors.posts=data.get("posts",[])
			urban.book.openings=data.get("openings",{})
			progress=data.get("progress",0.0)
			starts=data.get("starts",{})
			for key in fields():
				if data.has(key): city.set(key,data[key])
	refresh()

func clear_local():
	starts={}
	metrics.previous=[]
	neighbors.posts=[]
	urban.book.openings={}
	progress=0.0
	urban.fraction=0
	property_id=-1
	feed=false
	layer=0

func step():
	if city.ending()!="": return
	metrics.capture(city)
	neighbors.advance(city,rail)
	urban.book.advance(city,rail)
	for id in starts.keys():
		if not city.jobs.has(id): starts.erase(id)
	var district=(city.q*7+selected)%city.NAMES.size()
	neighbors.add(city,district,neighbors.report(city,district))
	progress=0.0
	urban.fraction=0
	detail=0
	origin=-1
	destination=-1
	if city.ending()!="": speed=0
	refresh()

func fields():
	return ["acquisitions","tax","activity","projects","investment","uses","expansion","b","health","growth","jobs","built","lines","deals","cash","q","mode","dictatorship","conflict","news"]

func _process(delta):
	if not get_window().has_focus(): return
	update_clock(delta)

func update_clock(delta):
	elapsed+=delta
	if speed and city.ending()=="":
		progress+=delta*speed/90.0
		urban.sim_time+=delta*speed
		urban.fraction=progress
		if progress>=1: step()
		if elapsed-last_save>=5:
			save_game()
			last_save=elapsed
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


func icon(parent,kind,x,y,tint):
	var glyph=preload("res://pictogram.gd").new()
	glyph.kind=kind
	glyph.tint=tint
	glyph.position=Vector2(x,y)
	glyph.mouse_filter=Control.MOUSE_FILTER_IGNORE
	parent.add_child(glyph)

func button(x,y,w,title,action,off=false,highlight=false):
	var btn=Button.new()
	btn.position=Vector2(x,y)
	btn.size=Vector2(w,34)
	btn.text=title
	btn.disabled=off
	btn.add_theme_font_size_override("font_size",14)
	var floating=x<875 and y>=80
	var tab_button=y==134
	var primary=highlight and not tab_button
	var glyph=-1
	if y==95 and not diagram:
		glyph={20:10,200:9,554:7,689:8}.get(x,-1)
	if glyph>=0:
		icon(btn,glyph,9,5,INK if primary else MINT)
		btn.text="      "+title
		btn.add_theme_font_size_override("font_size",13 if title.length()>16 else 14)
	btn.add_theme_color_override("font_color",INK if primary else (MINT if highlight else Color("edf4f8")))
	btn.add_theme_color_override("font_hover_color",Color.WHITE)
	btn.add_theme_color_override("font_pressed_color",Color.WHITE)
	var style=StyleBoxFlat.new()
	style.bg_color=MINT if primary else (Color("14463f") if highlight else (Color("101e2eed") if floating else Color("1b2d40")))
	style.set_border_width_all(1)
	style.border_color=Color("4d687d99") if floating else Color("2a4154")
	if highlight: style.border_color=MINT if primary else Color("378a79")
	if floating:
		style.shadow_size=4
		style.shadow_offset=Vector2(0,2)
		style.shadow_color=Color("0713214a")
	if y==750:
		style.bg_color=Color("0e1926")
		btn.add_theme_color_override("font_color",Color("a6becf"))
	if y==85:
		btn.add_theme_font_size_override("font_size",18)
		style.bg_color=Color("132333")
		style.border_color=Color("132333")
	if diagram and y==95 and w==47:
		style.bg_color=Color(overview.COLORS[int((x-312)/54)])
		btn.add_theme_color_override("font_color",INK)
	style.set_corner_radius_all(7)
	btn.add_theme_stylebox_override("normal",style)
	var hover_style=style.duplicate()
	hover_style.bg_color=Color("247968") if highlight else Color("31516b")
	btn.add_theme_stylebox_override("hover",hover_style)
	var disabled_style=style.duplicate()
	disabled_style.bg_color=Color("20353d")
	btn.add_theme_stylebox_override("disabled",disabled_style)
	btn.add_theme_color_override("font_disabled_color",Color("92a7ac"))
	btn.pressed.connect(func():
		confirm_reset=false
		action.call()
		refresh())
	panel.add_child(btn)
	return btn

func refresh():
	urban.start_fraction=starts.get(selected,0.0)
	urban.fraction=progress
	atmosphere()
	frame.visible=not zoom
	if zoom: urban.rebuild(city,selected,zoom)
	else: overview.queue_redraw()
	if property_id>=0 and not urban.property_nodes.has(property_id): property_id=-1
	if property_id>=0: page=mini(page,maxi(0,ceili(profile().units.size()/4.0)-1))
	if neighbors.posts.is_empty():
		for j in [0,1,3,5,selected]: neighbors.add(city,j,neighbors.report(city,j))
	save_game()
	for child in panel.get_children():
		panel.remove_child(child)
		child.queue_free()
	build_controls()

func save_game():
	if temporary_session or SAVE=="": return
	var data={"starts":starts,"metro_links":rail.links,"previous":metrics.previous,"openings":urban.book.openings,"posts":neighbors.posts,"progress":progress}
	for key in fields(): data[key]=city.get(key)
	FileAccess.open(SAVE,FileAccess.WRITE).store_var(data)

func _exit_tree():
	save_game()

func build_controls():
	button(174,21,186,CITIES[city_id]+"  ▾",func(): menu.popup(Rect2i(180,56,195,0)))
	button(900,85,355,city.NAMES[selected]+"  ▾",func(): districts.popup(Rect2i(890,120,355,480)))
	if not diagram: button(331,95,212,SEASONS[season]+"  ·  "+["Ciclo automático","Día fijo","Noche fija"][clock_mode],func(): clock_mode=(clock_mode+1)%3)
	var end=city.ending()!=""
	var j=selected
	button(1032,19,72,"Pausa" if speed else "Seguir",func(): speed=0 if speed else 1,end)
	button(1110,19,55,str(speed)+"×",func(): speed=4 if speed==1 else 1,end)
	button(1171,19,94,"Cerrar trim.",step,end,true).tooltip_text="Avanzar al próximo trimestre"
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
	button(20,95,170,("Indicadores" if not layer else metrics.TITLES[layer])+" ▾",func(): layers_menu.popup(Rect2i(20,130,245,0)))
	button(554,95,124,"Vecinos",toggle_feed,false,feed)
	button(200,95,116,"Subte" if city_id==0 else "Metro",func(): change_view(false,true),false,true)
	if zoom and city_id==0 and selected==31:
		button(18,624,140,"Esquina clásica" if detail!=1 else "Vista general",inspect_site.bind(1),false,detail==1)
		button(166,624,130,"Metrobús" if detail!=2 else "Vista general",inspect_site.bind(2),false,detail==2)
	if zoom:
		button(310,624,146,"Parque" if detail!=3 else "Vista general",inspect_site.bind(3),false,detail==3)
		button(468,624,126,"Policía" if detail!=4 else "Vista general",inspect_site.bind(4),false,detail==4)
		if urban.sites or urban.road_project: button(606,624,140,"Obra en curso",inspect_site.bind(5),false,detail==5)
	if feed:
		for n in mini(5,neighbors.posts.size()):
			var post=neighbors.posts[n]
			var ctrl=button(900,203+n*101,355,"",visit.bind(post[0]))
			ctrl.size.y=93
			caption(ctrl,"@"+post[3]+"   ·   "+city.NAMES[post[0]]+"   ·   T"+str(post[2]+1),10,6,14,MINT)
			caption(ctrl,post[1],10,32,14,Color.WHITE)
			var body=ctrl.get_child(1)
			body.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
			body.size=Vector2(331,57)
			body.clip_text=true
		button(900,733,355,"Volver al barrio",toggle_feed)
		return
	if property_id>=0:
		var info=profile()
		if info.units.size()>4:
			button(900,662,355,"Más unidades   →",func(): page=(page+1)%ceili(info.units.size()/4.0))
		button(900,730,355,"Cerrar ficha",close_property)
		return
	for n in 3:
		button(898+n*122,134,115,["Barrio","Movilidad","Gobierno"][n],set_tab.bind(n),false,n==tab)
	if tab==0:
		var row=0
		for k in [0,1,3,4,5]:
			var title=["Pavimentar","Crear parque","","Educación","Prevención","Reparar calles"][k]
			var built=k<2 and city.built[j][k]
			var ctrl=button(900,451+row*54,355,"",project.bind(k),not city.available(j,k))
			ctrl.size.y=49
			ctrl.tooltip_text=["+15 transporte y menor desgaste.","−8 delito y menor desgaste. Cuesta $1 millón por trimestre.","","+12 educación.","−10 delito.","+32 de estado antes del desgaste."][k]
			icon(ctrl,k,12,12,Color("68899e") if ctrl.disabled else [Color("8ccaff"),MINT,GOLD,Color("c4b1fc"),Color("ffab88"),GOLD][k])
			caption(ctrl,title,48,3,15,Color.WHITE)
			caption(ctrl,"Hecho" if built else "$%d M"%city.COST[k],277,4,15,GOLD)
			caption(ctrl,["Transporte +15","Delito −8  ·  $1 M por trimestre","","Educación +12","Delito −10","Estado +32"][k],48,25,12,Color("b6cada"))
			if not built: caption(ctrl,["2 trim.","2 trim.","","2 trim.","1 trim.","1 trim."][k],277,25,13,Color("bdd0d0"))
			row+=1
	elif tab==1:
		button(900,458,355,"Elegir destino en el mapa" if origin<0 else "Cancelar trazado",route,end or city.cash<20,origin<0)
		if origin>=0 and destination>=0:
			var ok=destination!=origin and not [origin,destination] in city.lines and not [destination,origin] in city.lines
			button(900,500,355,"Inaugurar línea por $20 M" if ok else "Elegí otro destino",confirm_bus,not ok or end,true)
		button(900,645,355,"Planificar subte" if city_id==0 else "Planificar metro",func(): change_view(false,true),false,true)
	else:
		button(900,248,355,"Tasas municipales   ·   "+city.TAX[city.tax]+"   →",taxes,end)
		button(900,348,355,"Cambiar a "+city.MODES[(city.mode+1)%3]+"   ·   $10 M",policy,end or city.cash<10)
		button(900,453,355,"Restaurar democracia   ·   $12 M" if city.dictatorship else "Instaurar dictadura   ·   $12 M",regime,end or city.cash<12)
		for n in 2:
			button(900+n*180,590,175,["Bahía Azul","Santa Clara"][n]+("  ✓" if n in city.deals else "  $18 M"),trade.bind(n),end or city.cash<18 or n in city.deals)
	var pending=confirm_reset
	button(900,750,355,"¿Confirmar reinicio?" if pending else "Nueva partida",reset.bind(pending))
	queue_redraw()

func caption(parent,title,x,y,size,tint):
	var label=Label.new()
	if feed and y==32:
		label.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
		label.size=Vector2(331,57)
	label.text=title
	label.position=Vector2(x,y)
	label.mouse_filter=Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size",size)
	label.add_theme_color_override("font_color",tint)
	parent.add_child(label)

func inspect_site(id):
	property_id=-1
	feed=false
	detail=0 if detail==id else id
	urban.inspect_site(detail)

func set_tab(index):
	tab=index
	origin=-1
	destination=-1

func confirm_bus():
	city.connect_bus(origin,destination)
	neighbors.add(city,origin,"¡Ya funciona la línea a "+city.NAMES[destination]+"! Me ahorro el transbordo.")
	origin=-1
	destination=-1

func change_view(close,plan):
	property_id=-1
	feed=false
	if detail: urban.inspect_site(0)
	detail=0
	destination=-1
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
	clear_local()
	speed=1
	city=City.new()
	city.configure(atlas.places)
	rail.configure(atlas)
	tab=0
	detail=0
	destination=-1
	origin=-1
	selected=31 if city_id==0 else 0
	zoom=false
	layer=0

func project(k):
	origin=-1
	if city.available(selected,k): starts[selected]=progress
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
	if detail: urban.inspect_site(0)
	destination=-1
	origin=selected if origin==-1 else -1
	zoom=false
	detail=0
	overview.center_rail()

func _unhandled_input(event):
	if event is InputEventMouseButton and event.button_index==1 and not event.pressed:
		overview.dragging=false
		if zoom and click_at.distance_to(event.position)<5 and Rect2(0,76,875,635).has_point(event.position):
			var id=urban.pick_building(event.position-Vector2(0,76))
			if id>=0:
				property_id=id
				feed=false
				page=0
				refresh()
		click_at=Vector2(-100,-100)
	if not event is InputEventMouse: return
	if not Rect2(0,76,875,635).has_point(event.position): return
	if zoom:
		if event is InputEventMouseButton and event.pressed:
			if event.button_index==1: click_at=event.position
			if event.button_index==1 and not detail:
				for id in signs:
					if signs[id].has_point(event.position):
						click_at=Vector2(-100,-100)
						visit(id)
						return
			if event.button_index==MOUSE_BUTTON_WHEEL_UP: urban.camera.size=maxf(28,urban.camera.size*0.85)
			if event.button_index==MOUSE_BUTTON_WHEEL_DOWN: urban.camera.size=minf(590,urban.camera.size*1.18)
		if event is InputEventMouseMotion and event.button_mask&1:
			var shift=urban.camera.global_basis*Vector3(-event.relative.x,event.relative.y,0)*urban.camera.size/875.0
			shift.y=0
			var offset=urban.camera.position+shift-urban.home
			offset.x=clampf(offset.x,-590,590)
			offset.z=clampf(offset.z,-590,590)
			urban.camera.position=urban.home+offset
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
		if urban.code=="ba" and urban.current==31:
			var center=urban.screen(Vector3.ZERO)
			var tip=urban.screen(Vector3.UP*66)
			if rect.intersects(Rect2(tip.x-22,tip.y,44,center.y-tip.y)):
				rect.position.x=center.x-width-26 if pos.x<center.x else center.x+26
				if rect.position.x<6 or rect.end.x>869: continue
				pos.x=clampf(pos.x,rect.position.x+10,rect.end.x-10)
		var blocked=false
		for old in signs.values():
			if rect.grow(4).intersects(old): blocked=true
		if blocked: continue
		signs[target]=rect
		draw_line(pos,pos-Vector2(0,20),INK,3)
		draw_rect(rect.grow(2),Color("0d182857"))
		draw_rect(rect,Color("104943f5"))
		draw_rect(rect,Color("a1ebcc"),false,1)
		txt(rect.position.x+8,rect.position.y+18,title,14)
		var arrow=rect.end-Vector2(16,12)
		draw_line(arrow-dir*7,arrow+dir*7,Color.WHITE,2,true)
		for k in [-1,1]: draw_line(arrow+dir*7,arrow+dir.rotated(PI/2)*k*5,Color.WHITE,2,true)

func _draw():
	atmosphere()
	draw_rect(Rect2(0,0,1280,800),INK)
	draw_rect(Rect2(875,76,405,724),Color("132333"))
	draw_line(Vector2(875,76),Vector2(875,800),Color("30445a"),2)
	draw_line(Vector2(0,75),Vector2(1280,75),Color("30445a"))
	draw_line(Vector2(0,712),Vector2(875,712),Color("30445a"))
	for x in [375,502,678,888,1015]:
		draw_line(Vector2(x,19),Vector2(x,54),Color("293e51"))
	if zoom:
		urban.light(elapsed,night,dusk)
		draw_texture(urban.get_texture(),Vector2(0,76))
		for source in urban.clouds:
			var loc=urban.screen(source[0])
			if Rect2(12,130,830,560).has_point(loc): plume(loc,source[0].x,source[1])
		if not detail: guide()
		if detail in [3,4]: draw_rect(Rect2(12,139,405,36),Color("112833e3"))
		if detail==3: txt(20,164,urban.park.title if urban.park.title!="Obelisco" else "Plaza de barrio",20,GOLD)
		if detail==4: txt(20,164,urban.life.incident,18,GOLD)
		if property_id>=0 and not urban.property_nodes.has(property_id):
			property_id=-1
			call_deferred("refresh")
		if property_id>=0 and urban.property_nodes.has(property_id):
			var entry=urban.property_nodes[property_id]
			var point=urban.screen(entry.transform*Vector3(0,entry.bounds.end.y,0))
			if Rect2(10,135,850,530).has_point(point):
				draw_circle(point,8,INK)
				draw_circle(point,5,GOLD)
		draw_rect(Rect2(9,672,410,28),Color("0c1b2cdb"))
		txt(16,691,"© OpenStreetMap contributors · ODbL   /   Rueda y arrastre",13)
	for k in 3:
		var h=[17,31,24][k]
		draw_rect(Rect2(20+k*9,52-h,7,h),[Color("4fa4bc"),MINT,Color("47b598")][k])
	txt(56,47,"CITIES",24,Color("f4f7fc"))
	txt(132,47,"AI",24,MINT)
	draw_rect(Rect2(390,63,604,4),Color("36484a"))
	draw_rect(Rect2(390,63,604*progress,4),MINT)
	for spec in [[390,"Trimestre","%d de 16"%mini(16,city.q+1),Color.WHITE],[523,"Caja municipal","$%d M"%city.cash,GOLD],[702,"Saldo por trimestre","%+d M"%city.income(),MINT if city.income()>=0 else GOLD],[906,"Aprobación","%d%%"%city.score(),MINT]]:
		txt(spec[0],29,spec[1],13,Color("a4bcd0"))
		txt(spec[0],54,spec[2],20,spec[3])
	if diagram:
		txt(900,150,"Transporte del barrio    %d / 100"%city.b[selected][2],16)
		transit_panel()
		return
	var j=selected
	var d=city.b[j]
	var muted=Color("a3bbcf")
	if feed:
		txt(900,161,"Vecinos",24,MINT)
		txt(900,187,"Publicaciones simuladas · Clic para ir al barrio",14)
		return
	if property_id>=0:
		draw_property()
		return
	if tab==0:
		txt(900,194,"ÍNDICES DEL BARRIO",13,muted)
		txt(1184,194,"0 — 100",13,muted)
		draw_line(Vector2(900,398),Vector2(1255,398),Color("304456"))
		var items=[["Educación",d[0]],["Transporte",d[2]],["Estado urbano",city.health[j]],["Delito",d[1]],["Desarrollo",city.growth[j]],["Inversión",city.investment[j]]]
		for i in items.size():
			var x=900+186*(i%2)
			var y=222+floori(i/2.0)*43
			var value=items[i][1]
			var tint=[Color("c4b1fc"),Color("8ccaff"),MINT,Color("ff957c"),MINT,GOLD][i]
			txt(x,y,items[i][0],14)
			txt(x+133,y,value,15,tint)
			draw_rect(Rect2(x,y+7,161,5),Color("304456"))
			draw_rect(Rect2(x,y+7,1.61*value,5),tint)
		txt(900,343,"En delito, un valor más bajo es mejor.",14,muted)
		txt(900,370,"Vivienda %d   Oficinas %d   Industria %d"%city.activity[j],14)
		if city.projects.has(j):
			var proj=city.projects[j]
			txt(900,392,city.SECTOR[proj[0]]+" en obra · %d trim. restantes"%proj[1],14,GOLD)
		var status="Inversión pública"
		if city.jobs.has(j):
			var job=city.jobs[j]
			var duration=city.TIME[job[0]]
			var pct=clampi(int(100*(duration-job[1]+progress-starts.get(j,0.0))/(duration-starts.get(j,0.0))),0,99)
			status=city.JOB[job[0]]+"   ·   %d%% completado"%pct
		txt(900,430,status,18,Color.WHITE)
		if not city.jobs.has(j): txt(1148,429,"Costo y plazo",14,muted)
	elif tab==1:
		txt(900,209,"Nueva línea de bus",22,MINT)
		txt(900,244,"Origen    "+city.NAMES[j],16)
		txt(900,272,"Destino    "+(city.NAMES[destination] if destination>=0 else "Por elegir"),16)
		txt(900,313,"Apertura                         $20 millones",16,GOLD)
		txt(900,344,"Mantenimiento           $1 millón / trimestre",15)
		txt(900,380,"El servicio empieza al confirmar.",15,muted)
		for n in range(2):
			var id=[j,destination][n]
			if id>=0:
				var v=city.b[id][2]
				txt(900,406+22*n,city.NAMES[id]+"   ·   Transporte %d → %d"%[v,mini(v+20,100)],14,MINT)
		txt(900,570,"Red de buses   ·   %d líneas"%city.lines.size(),17)
		txt(900,604,"Metro   ·   %d ampliaciones"%rail.links.size(),17)
	else:
		txt(900,201,"Política fiscal",18,MINT)
		txt(900,229,"Tasas bajas atraen inversión y recaudan menos.",14,muted)
		txt(900,322,"Modelo actual   ·   "+city.MODES[city.mode],16)
		txt(900,426,"Dictadura · Conflicto %d/100"%city.conflict if city.dictatorship else "Democracia · Meta electoral 60%",17,GOLD)
		txt(900,529,"Acuerdos comerciales",18,MINT)
		txt(900,558,"Cada pacto aporta $6 millones por trimestre.",14,muted)
		txt(900,650,"Costo local en "+city.NAMES[5],14,muted)
		txt(900,675,"−1 de transporte por pacto y trimestre.",14,muted)
	draw_circle(Vector2(21,739),4,MINT)
	txt(36,745,city.ending() if city.ending() else ("Elegí destino desde "+city.NAMES[origin] if origin!=-1 and destination<0 else city.news),17,MINT,830)
	txt(36,778,"$1 M = un millón   ·   Clic en un edificio para ver su ficha   ·   1 trimestre = 90 segundos a 1×",14,muted)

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
	draw_circle(Vector2(21,739),4,MINT)
	txt(36,745,city.ending() if city.ending() else (city.news if rail.links else "Ampliá la red seleccionando dos barrios sobre el mapa."),17,MINT,830)
	txt(24,777,"Elegí una línea para ver sus barrios. Los tramos punteados están en obra.",15)

func toggle_feed():
	property_id=-1
	feed=not feed

func close_property():
	property_id=-1

func profile():
	return urban.book.profile(city,city_id,selected,urban.property_nodes[property_id])

func money(value):
	var raw=str(value)
	var out=""
	for k in raw.length():
		if k>0 and (raw.length()-k)%3==0: out+="."
		out+=raw[k]
	return out

func draw_property():
	var info=profile()
	var entry=urban.property_nodes[property_id]
	txt(900,153,info.title+"   ·   Lote "+str(property_id+1),20,MINT)
	txt(900,182,"%d residentes    ·    %d unidades"%( [info.residents,info.units.size()] ),16)
	txt(900,211,entry.shop if entry.shop!="" else "Sin negocio en planta baja",16,GOLD)
	txt(900,244,"Ocupadas por dueño   %d     Alquiladas   %d"%[info.status[0],info.status[1]],14)
	txt(900,269,"Vacías   %d     Sin vender del desarrollador   %d"%[info.status[2],info.status[3]],14)
	txt(900,307,"VALORES SIMULADOS   ·   USD POR UNIDAD",14,MINT)
	txt(900,332,"Tipo / m²",14)
	txt(1040,332,"Venta media",14)
	txt(1164,332,"Alquiler/mes",14)
	for k in 4:
		var value=info.prices[k]
		var tint=Color.WHITE if info.counts[k] else Color("a2b6be")
		var y=359+k*25
		txt(900,y,["Depto.","Oficina","Industrial","Local"][k]+" · "+str(value[2]),14,tint)
		txt(1040,y,money(value[0]),14,tint)
		txt(1167,y,money(value[1]),14,tint)
	txt(900,462,"En gris, referencias del barrio para otros usos.",14)
	txt(900,501,"UNIDADES   ·   PÁGINA "+str(page+1),14,MINT)
	for k in range(page*4,mini(page*4+4,info.units.size())):
		var u=info.units[k]
		txt(900,531+(k%4)*30,["Depto.","Oficina","Nave","Local"][u[0]]+" "+str(u[1])+"  ·  "+["Propietario","Alquilada","Vacía","Sin vender"][u[2]]+("   ·   %d hab."%u[3] if u[3] else ""),15)
	if info.units.is_empty(): txt(900,531,"Equipamiento público",15)
	if info.opened>=0: txt(900,711,"Entrega en el trimestre "+str(info.opened),14,GOLD)
	txt(24,745,"Estimaciones de la simulación. Los precios cambian con la actividad y los servicios del barrio.",15,MINT)
