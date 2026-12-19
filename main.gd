extends Node2D

const City = preload("res://city.gd")
const INK = Color("142932")
const MINT = Color("9cecbb")
const GOLD = Color("ffd166")
const SAVE = "user://puerto_sur_v1.save"
var city = City.new()
var selected = 4
var origin = -1
var zoom = false
var panel = Control.new()
var confirm_reset = false
var elapsed = 0.0
var tick = 0.0
var night = 0.0
var dusk = 0.0
var season = 0
var clock_mode = 0
var district_id = 0
const SEASONS = ["Verano","Otoño","Invierno","Primavera"]
const FOLIAGE = [Color("368656"),Color("d37235"),Color("64888a"),Color("61ad64")]
const LAWNS = [Color("b1cf79"),Color("d8ac6a"),Color("d6e6ef"),Color("9ede99")]
var layer = 0

func _ready():
	add_child(panel)
	if FileAccess.file_exists(SAVE):
		var data=FileAccess.open(SAVE,FileAccess.READ).get_var()
		if data is Dictionary:
			for key in fields(): city.set(key,data[key])
	refresh()

func fields():
	return ["b","health","growth","jobs","built","lines","deals","cash","q","mode","dictatorship","conflict","news"]

func _process(delta):
	if not get_window().has_focus(): return
	elapsed+=delta
	tick+=delta
	var step=1.0/float(24 if city.lines.size() else 12)
	if tick>=step:
		tick=fmod(tick,step)
		queue_redraw()

# Adaptación 2D de terreno.gd de NUAR. El reloj visual no avanza turnos.
func atmosphere():
	season=mini(city.q,15)%4
	var sun=cos(TAU*elapsed/96.0)
	if clock_mode: sun=1.0 if clock_mode==1 else -1.0
	night=1.0-smoothstep(0.04,0.52,sun)
	dusk=1.0-smoothstep(0.0,0.40,absf(sun-0.28))

func lit(col):
	return col.lerp(Color("ff9658"),0.21*dusk).lerp(col*Color("5774a8"),night*0.88)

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
		btn.tooltip_text=["+15 transporte. Reduce el desgaste.","−8 delito. Reduce el desgaste. Cuesta $1 M por trimestre.","+1 desarrollo y +$1 M por trimestre. −5 transporte y más desgaste.","+12 educación.","−10 delito.","+32 de estado antes del desgaste."][int((y-261)/38.0)]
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
	var data={}
	for key in fields(): data[key]=city.get(key)
	FileAccess.open(SAVE,FileAccess.WRITE).store_var(data)
	for child in panel.get_children():
		panel.remove_child(child)
		child.queue_free()
	button(331,95,212,SEASONS[mini(city.q,15)%4]+"  ·  "+["Ciclo automático","Día fijo","Noche fija"][clock_mode],func(): clock_mode=(clock_mode+1)%3)
	var end=city.ending()!=""
	var j=selected
	button(1045,19,214,"Avanzar trimestre  →",func(): origin=-1; city.advance(),end,true)
	button(20,95,170,["Vista urbana","Estado","Desarrollo","Delito","Educación","Transporte"][layer],func(): layer=(layer+1)%6)
	button(689,95,166,"Ver ciudad" if zoom else "Acercar barrio",func(): zoom=not zoom)
	for k in 6:
		var label=city.JOB[k]+"    $%d M   ·   %d T"%[city.COST[k],city.TIME[k]]
		if k<3 and city.built[j][k]: label=city.JOB[k]+"   ✓"
		button(900,261+38*k,355,label,project.bind(k),not city.available(j,k))
	button(900,493,355,"Cancelar recorrido" if origin!=-1 else "Nueva línea de bus   ·   $20 M",route,end or city.cash<20,true)
	button(900,579,355,city.MODES[city.mode]+"   →   Cambiar $10 M",policy,end or city.cash<10)
	button(900,617,355,"Restaurar democracia   $12 M" if city.dictatorship else "Instaurar dictadura   $12 M",regime,end or city.cash<12)
	for n in 2:
		button(900+n*180,686,175,["Bahía Azul","Santa Clara"][n]+("  ✓" if n in city.deals else "  $18 M"),trade.bind(n),end or city.cash<18 or n in city.deals)
	var pending=confirm_reset
	button(900,750,355,"¿Confirmar reinicio?" if pending else "Nueva partida",reset.bind(pending))
	queue_redraw()

func reset(ok):
	if not ok:
		confirm_reset=true
		return
	city=City.new()
	origin=-1
	selected=4
	zoom=false
	layer=0

func project(k):
	origin=-1
	city.start(selected,k)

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
	city.news="Acuerdo firmado. Ingreso +$6 M y transporte en Puerto −1 por trimestre."

func route():
	origin=selected if origin==-1 else -1
	zoom=false

func center(j):
	return Vector2(438,373)+Vector2(j%3-floori(j/3.0),j%3+floori(j/3.0)-2)*Vector2(139,79)

func _unhandled_input(event):
	if event is InputEventMouseButton and event.pressed and event.button_index==1 and not zoom:
		for j in 9:
			var p=(event.position-center(j)).abs()
			if p.x/139+p.y/79<=1:
				if origin!=-1: city.connect_bus(origin,j)
				origin=-1
				selected=j
				confirm_reset=false
				refresh()
				return

func txt(x,y,value,size=16,color=Color.WHITE,width=-1):
	draw_string(ThemeDB.fallback_font,Vector2(x,y),str(value),HORIZONTAL_ALIGNMENT_LEFT,width,size,color)

func diamond(p,r,col):
	draw_colored_polygon(PackedVector2Array([p-Vector2(r,0),p-Vector2(0,r*0.568),p+Vector2(r,0),p+Vector2(0,r*0.568)]),col)

func tower(p,r,h,col):
	col=lit(col)
	var top=p-Vector2(0,h)
	for a in [-1,1]:
		var side=Vector2(a*r,0)
		var front=Vector2(0,r*0.568)
		draw_colored_polygon(PackedVector2Array([p+side,top+side,top+front,p+front]),col.darkened(0.13 if a<0 else 0.36))
		for n in range(6,h-2,8):
			for t in [0.3,0.7]:
				draw_rect(Rect2(p+side*t+front*(1-t)-Vector2(2,n),Vector2(4,4)),Color("678c9c").lerp(GOLD,night) if a>0 or (n+int(p.x+t*10))%3==0 else INK)
	diamond(top,r,col.lerp(lit(Color("ecf6fc")),0.75 if season==2 else 0.0))

# Fase espacial y caída estacional de hoja.gdshader de NUAR.
func tree(p):
	var sway=sin(elapsed*1.7+p.x*0.4+p.y*0.3+district_id)*2.2
	var crown=p+Vector2(sway,-14)
	draw_line(p,crown,lit(Color("775036")),3)
	var leaves=FOLIAGE[season]
	if season==1 and p.x<0: leaves=Color("ecb343")
	if season==2 and p.x<0:
		for a in [-1,1]: draw_line(p-Vector2(0,6),crown+Vector2(a*6,-3),lit(Color("76523c")),2)
		return
	draw_circle(crown,8,lit(leaves))
	draw_circle(crown+Vector2(-2+sway*0.35,-4),5,lit(Color.WHITE if season==2 else leaves.lightened(0.3)))

func district(j):
	district_id=j
	var p=center(j)
	if zoom: p=Vector2(436,390)
	draw_set_transform(p,0,Vector2.ONE*(2.65 if zoom else 1.0))
	var w=city.built[j]
	var h=city.health[j]
	var g=city.growth[j]
	var d=city.b[j]
	var value=[0,h,g,d[1],d[0],d[2]][layer]
	var grass=lit(Color("ac9474").lerp(LAWNS[season],0.3+h*0.007))
	if layer: grass=Color("f29d72").lerp(MINT,(100-value if layer==3 else value)/100.0)
	diamond(Vector2(0,7),139,Color("59837b"))
	diamond(Vector2.ZERO,139,GOLD if j==selected else lit(Color("f4edd6")))
	diamond(Vector2.ZERO,134,grass)
	for a in [-1,1]:
		var vec=Vector2(67*a,38)
		draw_line(-vec,vec,lit(Color("526671") if w[0] else Color("a09686")),15 if w[0] else 8)
		draw_dashed_line(-vec,vec,lit(Color.WHITE),1,6)
	for n in range(int((100-h)/15.0)):
		draw_circle(Vector2(n*18-45,(n*18-45)*0.56),3,INK)
	if h<45:
		for offset in [Vector2(-90,5),Vector2(12,41),Vector2(72,-12)]:
			draw_polyline(PackedVector2Array([offset,offset+Vector2(6,-6),offset+Vector2(9,-3),offset+Vector2(16,-9)]),Color("6c5747"),2)
	if g>=50:
		tree(Vector2(-95,0))
		tree(Vector2(97,2))
	if g>=70: tower(Vector2(82,9),13,32,Color("8cc7d9"))
	if g<30: tower(Vector2(-39,3),10,7,Color("9e8769"))
	for n in range(1+int(g/20.0)):
		var at=Vector2((n%3-1)*24,-42+floori(n/3.0)*16+abs(n%3-1)*7)
		tower(at,12,10+int(g/4.0)+n%3*5,Color("94c6d8") if h>35 else Color("897e71"))
	tower(Vector2(-64,0),23 if w[3] else 16,24 if w[3] else 13,Color("f17d56") if w[3] else Color("ffe3bd"))
	if j==5 or season==2:
		var chimney=Vector2(-64,-24 if w[3] else -13)
		draw_line(chimney,chimney-Vector2(0,8),lit(Color("974937")),5)
		plume(chimney-Vector2(0,8),j*0.37)
	if night>0.05:
		for side in [-1,1]:
			var lamp=Vector2(31*side,18*side)
			draw_circle(lamp,8,Color(1,0.74,0.2,night*0.18))
			draw_circle(lamp,2,Color(1,0.87,0.5,night))
	if w[2]: tower(Vector2(66,0),22,48,Color("a6daed"))
	else: tree(Vector2(62,0))
	if w[1]:
		diamond(Vector2(0,34),25,Color("53adcb"))
		tree(Vector2(-20,32))
		tree(Vector2(16,30))
	else: tower(Vector2(0,31),14,12,Color("e8c6a0"))
	if w[4]: tower(Vector2(-42,16),12,17,Color("598bea"))
	if city.jobs.has(j):
		plume(Vector2(53,15),j*0.7,true)
		var job=city.jobs[j]
		var progress=1.0-float(job[1])/city.TIME[job[0]]
		tower(Vector2(42,12),16,7+int(progress*38),Color("bdac94"))
		draw_line(Vector2(32,8),Vector2(32,-61),GOLD,5)
		draw_line(Vector2(14,-56),Vector2(76,-56),GOLD,5)
		draw_line(Vector2(62,-56),Vector2(62,-24),INK,1)
		draw_rect(Rect2(58,-25,8,7),GOLD)
	draw_set_transform(Vector2.ZERO)
	var label=("+ " if city.jobs.has(j) else "")+city.NAMES[j]+(" "+str(value) if layer else "")
	var width=ThemeDB.fallback_font.get_string_size(label,HORIZONTAL_ALIGNMENT_LEFT,-1,15).x
	var y=p.y+(144 if zoom else 52)
	draw_rect(Rect2(p.x-width/2-8,y-16,width+16,23),GOLD if j==selected else INK)
	txt(p.x-width/2,y+1,label,15,INK if j==selected else Color.WHITE)

func _draw():
	atmosphere()
	draw_rect(Rect2(0,0,1280,800),INK)
	draw_rect(Rect2(0,76,875,635),lit(Color("88c7d4")))
	for n in 130:
		draw_rect(Rect2((n*157)%867,80+(n*79)%620,9,2),lit(Color("afe1e3")))
	if zoom: district(selected)
	else:
		for j in [0,1,3,2,4,6,5,7,8]: district(j)
		for line in city.lines:
			var a=center(line[0])
			var b=center(line[1])
			draw_line(a,b,Color.WHITE,8)
			draw_line(a,b,Color("bf3162"),5)
			draw_circle(a.lerp(b,pingpong(elapsed/4,1)),6,GOLD)
	txt(24,47,"CITIES AI",28,MINT)
	txt(191,45,"Puerto Sur   /   T%d de 16"%mini(16,city.q+1),19)
	txt(483,45,"$%d M   (%+d M/T)"%[city.cash,city.income()],19,GOLD)
	txt(764,45,"Aprobación   %d%%"%city.score(),19,MINT)
	var j=selected
	var d=city.b[j]
	txt(900,117,city.NAMES[j],28,MINT)
	txt(900,151,"Educación %d    Delito %d    Transporte %d"%d,15)
	txt(900,181,"Estado %d/100     Desarrollo %d/100"%[city.health[j],city.growth[j]],16,GOLD)
	var status="Una obra por barrio · T = trimestre"
	if city.jobs.has(j):
		var job=city.jobs[j]
		status=city.JOB[job[0]]+" · Faltan %d T"%job[1]
	txt(900,221,status,17,MINT)
	txt(900,247,"OBRAS Y SERVICIOS",13)
	txt(900,564,"Dictadura · Conflicto %d/100"%city.conflict if city.dictatorship else "Democracia · Meta electoral 60%",17,GOLD)
	txt(900,676,"COMERCIO   /   +$6 M POR TRIMESTRE",13)
	txt(24,745,city.ending() if city.ending() else ("Elegí el destino desde "+city.NAMES[origin] if origin!=-1 else city.news),17,MINT,830)
	txt(24,778,"El estado se desgasta cada trimestre. La seguridad, la educación y el transporte atraen desarrollo.",15)
