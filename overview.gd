extends Node2D
const MID=Vector2(437,327)
const PALETTE=["60d3ff","fe6470","a289ff","66dc8a","ffb363","ffe275"]
var game
var map_texture
var pan=Vector2.ZERO
var scale_factor=0.026
var dragging=false
var anchor=Vector2.ZERO
var moved=false
var polygons=[]
var labels={}
var cursor=Vector2(-100,-100)

func setup(parent,code):
	game=parent
	pan=Vector2.ZERO
	scale_factor=0.026
	map_texture=load("res://maps/"+code+".png")
	polygons.clear()
	for ring in game.atlas.borders:
		var points=PackedVector2Array()
		for v in ring: points.append(Vector2(v[0],v[1]))
		polygons.append(points)

func pin(j):
	var p=game.atlas.places[j]
	return MID+pan+Vector2(p[1],p[2])*scale_factor

func handle(event,p):
	cursor=p
	if event is InputEventMouseMotion and dragging:
		if p.distance_to(anchor)>4: moved=true
		if moved: pan+=event.relative
	elif event is InputEventMouseButton:
		if event.pressed and event.button_index in [4,5]:
			var old=scale_factor
			scale_factor=clampf(old*(1.25 if event.button_index==4 else 0.8),0.023,0.22)
			pan=p-MID-(p-MID-pan)*scale_factor/old
		if event.button_index==1:
			if event.pressed:
				anchor=p
				dragging=true
				moved=false
			elif not moved:
				var idx=-1
				var best=26.0
				for j in labels:
					if labels[j].has_point(p): idx=j
				if idx<0:
					for j in polygons.size():
						if Geometry2D.is_point_in_polygon((p-MID-pan)/scale_factor,polygons[j]):
							idx=j
							break
				if idx<0:
					for j in game.city.NAMES.size():
						if p.distance_to(pin(j))<best:
							idx=j
							best=p.distance_to(pin(j))
				if idx>=0:
					if game.diagram:
						game.choose_station(idx)
						return
					if game.origin!=-1:
						game.destination=idx
						game.refresh()
						return
					elif idx==game.selected: game.zoom=true
					game.origin=-1
					game.selected=idx
					game.refresh()
	pan=pan.clamp(Vector2.ONE*(-scale_factor*10500),Vector2.ONE*scale_factor*10500)
	queue_redraw()

func transport(route,col,is_train):
	var path=PackedVector2Array()
	for j in route: path.append(pin(int(j)))
	draw_polyline(path,Color("10202a"),6,true)
	draw_polyline(path,col,3,true)
	for p in path: draw_circle(p,3.4,Color.WHITE)
	var progress=fposmod(game.elapsed*0.25+route[0],2.0*(route.size()-1))
	var leg=pingpong(progress,float(route.size()-1))
	var k=mini(floori(leg),route.size()-2)
	var a=path[k]
	var b=path[k+1]
	var pos=a.lerp(b,leg-k)
	var dir=a.direction_to(b)
	for n in (3 if is_train else 1):
		var at=pos+dir*(n-1)*9
		draw_line(at-dir*4,at+dir*4,Color("112127"),8)
		draw_line(at-dir*3,at+dir*3,Color.WHITE if is_train else game.GOLD,5)

func subte():
	var colors=["41c1ee","f04449","3d86df","27c480","aa68d8","ffda34"]
	for n in game.atlas.rail.size():
		for coords in game.atlas.rail[n]:
			var line=PackedVector2Array()
			for pair in coords: line.append(MID+pan+Vector2(pair[0],pair[1])*scale_factor)
			draw_polyline(line,Color("142733"),6,true)
			draw_polyline(line,Color(colors[n]),3,true)
			for end in [line[0],line[-1]]: draw_circle(end,3,Color.WHITE)

func subte_trains():
	for n in game.atlas.rail.size():
		for coords in game.atlas.rail[n]:
			var line=PackedVector2Array()
			for pair in coords: line.append(MID+pan+Vector2(pair[0],pair[1])*scale_factor)
			var f=pingpong(game.elapsed*5+n*16,120.0)
			var k=mini(119,floori(f))
			var pos=line[k].lerp(line[k+1],f-k)
			var dir=line[k].direction_to(line[k+1])
			for offset in [-8,0,8]:
				var at=pos+dir*offset
				draw_line(at-dir*4,at+dir*4,Color("102029"),7)
				draw_line(at-dir*3,at+dir*3,Color.WHITE,4)

func cartography():
	for x in range(0,875,38):
		draw_line(Vector2(x,0),Vector2(x,635),Color("30485b48"))
	for y in range(0,635,38):
		draw_line(Vector2(0,y),Vector2(875,y),Color("30485b48"))
	var length=1000 if scale_factor<.09 else 500
	var dx=length*scale_factor
	var x=858-dx
	draw_rect(Rect2(x-16,542,dx+28,43),Color("0c192ae0"))
	draw_line(Vector2(x,574),Vector2(858,574),Color.WHITE,2)
	for edge in [x,858]: draw_line(Vector2(edge,569),Vector2(edge,576),Color.WHITE,1.5)
	draw_string(ThemeDB.fallback_font,Vector2(x-8,564),"1 km" if length==1000 else "500 m",HORIZONTAL_ALIGNMENT_LEFT,-1,13,Color.WHITE)
	draw_circle(Vector2(837,99),22,Color("101c2dec"))
	draw_colored_polygon(PackedVector2Array([Vector2(837,80),Vector2(845,104),Vector2(837,99),Vector2(829,104)]),game.MINT)
	draw_string(ThemeDB.fallback_font,Vector2(832,116),"N",HORIZONTAL_ALIGNMENT_LEFT,-1,11,Color.WHITE)

func _draw():
	draw_rect(Rect2(0,0,875,635),Color("112131"))
	if game.diagram:
		draw_diagram()
		return
	var size=Vector2.ONE*22600*scale_factor
	draw_texture_rect(map_texture,Rect2(MID+pan-size/2,size),false)
	var city=game.city
	var layer=game.layer
	if layer:
		for k in polygons.size():
			var shape=PackedVector2Array()
			for p in polygons[k]: shape.append(MID+pan+p*scale_factor)
			if shape[0]==shape[-1]: shape.remove_at(shape.size()-1)
			draw_colored_polygon(shape,Color(game.metrics.color(city,k,layer),.66))
			shape.append(shape[0])
			draw_polyline(shape,Color("0f2239c9"),1.35,true)
	if polygons.size():
		var ring=PackedVector2Array()
		for p in polygons[game.selected]: ring.append(MID+pan+p*scale_factor)
		draw_polyline(ring,game.GOLD,2,true)
	if layer: pass
	elif game.atlas.has("rail"): subte()
	else:
		for n in game.atlas.metro.size():
			transport(game.atlas.metro[n],Color(PALETTE[n]),true)
	for route in city.lines: transport(route,game.GOLD,false)
	if game.origin>=0 and game.destination>=0:
		draw_dashed_line(pin(game.origin),pin(game.destination),game.GOLD,4,7)
		draw_circle(pin(game.destination),7,game.GOLD)
	for link in game.rail.links:
		if link[2]>0: draw_dashed_line(interchange(link[0]),interchange(link[1]),game.GOLD,3,6)
		else:
			var path=[interchange(link[0]),interchange(link[1])]
			draw_line(path[0],path[1],game.MINT,5,true)
			train(path,game.elapsed*.28)
	labels.clear()
	var order=range(city.NAMES.size())
	order.erase(game.selected)
	order.push_front(game.selected)
	for j in order:
		var p=pin(j)
		var d=city.b[j]
		var value=game.metrics.label(city,j,layer)
		var col=game.GOLD if j==game.selected else Color("d0e3de")
		if layer: col=game.metrics.color(city,j,layer)
		draw_circle(p,5,game.INK)
		draw_circle(p,3.5,col)
		var title=city.NAMES[j]+(" "+str(value) if game.layer else "")
		var w=ThemeDB.fallback_font.get_string_size(title,HORIZONTAL_ALIGNMENT_LEFT,-1,13).x+10
		var rect=Rect2(p+Vector2(-w/2,-24),Vector2(w,19))
		if not Rect2(3,55,869,540).encloses(rect): continue
		var free=true
		for prev in labels.values():
			if rect.intersects(prev): free=false
		if not free: continue
		labels[j]=rect
		draw_rect(rect,game.GOLD if j==game.selected else Color("0a1828ef"))
		draw_string(ThemeDB.fallback_font,rect.position+Vector2(5,14),title,HORIZONTAL_ALIGNMENT_LEFT,-1,13,game.INK if j==game.selected else Color("f4f8ff"))
	if game.atlas.has("rail") and not layer: subte_trains()
	cartography()
	draw_rect(Rect2(0,598,875,37),game.INK)
	if layer:
		var m=game.metrics
		var legend=[[m.GREEN,"Bien"],[m.YELLOW,"Atención"],[m.RED,"Crítico"]]
		if layer>=6: legend=[[m.BLUE,"Sube >1%"],[m.GREEN,"Sube ≤1%"],[m.YELLOW,"Estable"],[m.RED,"Baja"]]
		if layer>=6 and m.previous.is_empty(): draw_string(ThemeDB.fallback_font,Vector2(16,622),"Avanzá un trimestre para medir la variación.",HORIZONTAL_ALIGNMENT_LEFT,-1,15)
		else:
			for n in legend.size():
				draw_circle(Vector2(19+128*n,616),6,legend[n][0])
				draw_string(ThemeDB.fallback_font,Vector2(31+128*n,621),legend[n][1],HORIZONTAL_ALIGNMENT_LEFT,-1,14)
	else: draw_string(ThemeDB.fallback_font,Vector2(12,621),("Subte A · B · C · D · E · H" if game.city_id==0 else "Metro simulado")+"   /   Rueda para zoom · Arrastrá para explorar",HORIZONTAL_ALIGNMENT_LEFT,-1,14)
	draw_string(ThemeDB.fallback_font,Vector2(576,621),"© OpenStreetMap contributors · ODbL",HORIZONTAL_ALIGNMENT_LEFT,-1,13)

const COLORS=["49c9ff","ff5963","578fff","40ce89","c48bef","ffd849"]
func station(id):
	return pin(int(id))

func map_position(pair):
	return MID+pan+Vector2(pair[0],pair[1])*scale_factor

func center_rail():
	pan=Vector2.ZERO
	scale_factor=.038
	if game.city_id==0:
		scale_factor=.047
		pan=Vector2(-42,51)

func train(path,phase):
	var length=path.size()-1
	var progress=pingpong(phase,float(length))
	var n=mini(floori(progress),length-1)
	var pos=path[n].lerp(path[n+1],progress-n)
	var dir=path[n].direction_to(path[n+1])
	for offset in [-7,0,7]:
		var p=pos+dir*offset
		draw_line(p-dir*3.5,p+dir*3.5,Color("10252b"),6,true)
		draw_line(p-dir*2.8,p+dir*2.8,Color.WHITE,3.5,true)

func interchange(id):
	var point=station(id)
	if not game.atlas.has("stops"): return point
	var nearest=INF
	var result=point
	for i in game.atlas.metro.size():
		if not game.atlas.metro[i].has(float(id)): continue
		for stop in game.atlas.stops[i]:
			var pos=map_position(stop)
			if pos.distance_squared_to(point)<nearest:
				result=pos
				nearest=pos.distance_squared_to(point)
	return result

func draw_diagram():
	var rail=game.rail
	var city=game.city
	labels.clear()
	var span=Vector2.ONE*22600*scale_factor
	draw_texture_rect(map_texture,Rect2(MID+pan-span/2,span),false)
	draw_rect(Rect2(0,0,875,635),Color("06142722"))
	var active={}
	var paths=[]
	var hover=""
	var distance=8.0
	for i in game.atlas.metro.size():
		var line=PackedVector2Array()
		if game.atlas.has("rail"):
			for pair in game.atlas.rail[i][0]: line.append(map_position(pair))
		else:
			for id in game.atlas.metro[i]: line.append(station(id))
		paths.append(line)
		var enabled=rail.filter<0 or rail.filter==i
		if enabled:
			for id in game.atlas.metro[i]: active[int(id)]=Color(COLORS[i])
		else: draw_polyline(line,Color("759099aa"),2,true)
	for j in [rail.source,rail.target]:
		if j>=0 and polygons.size():
			var ring=PackedVector2Array()
			for p in polygons[j]: ring.append(MID+pan+p*scale_factor)
			draw_colored_polygon(ring,Color("ffda652e"))
			draw_polyline(ring,game.GOLD,2,true)
	for i in paths.size():
		if rail.filter>=0 and rail.filter!=i: continue
		var path=paths[i]
		draw_polyline(path,Color("10222b"),8,true)
		draw_polyline(path,Color(COLORS[i]),4.5,true)
		if game.atlas.has("stops"):
			for stop in game.atlas.stops[i]:
				var q=map_position(stop)
				if q.distance_to(cursor)<distance:
					hover=rail.title(i)+"  ·  "+stop[2]
					distance=q.distance_to(cursor)
				draw_circle(q,3.5,Color("112632"))
				draw_circle(q,2.35,Color.WHITE)
		train(path,game.elapsed*(5.0 if game.city_id==0 else .38)+i*7)
	for link in rail.links:
		var a=interchange(link[0])
		var b=interchange(link[1])
		if link[2]>0: draw_dashed_line(a,b,game.GOLD,4,7)
		else:
			draw_line(a,b,game.MINT,6,true)
			train([a,b],game.elapsed*.28)
			active[link[0]]=game.MINT
			active[link[1]]=game.MINT
	if rail.target>=0: draw_dashed_line(interchange(rail.source),interchange(rail.target),Color.WHITE,2,5)
	var order=[]
	for j in [rail.source,rail.target]+active.keys()+range(city.NAMES.size()):
		if j>=0 and not j in order: order.append(j)
	for j in order:
		var p=station(j)
		if not Rect2(4,56,867,534).has_point(p): continue
		var chosen=j==rail.source or j==rail.target
		var col=game.GOLD if chosen else active.get(j,Color("91a9af"))
		var font=ThemeDB.fallback_font
		var size=14 if chosen or rail.filter>=0 and active.has(j) else 12
		var name=city.NAMES[j]
		var width=font.get_string_size(name,HORIZONTAL_ALIGNMENT_LEFT,-1,size).x+10
		var rect=Rect2()
		for shift in [Vector2(-width/2,8),Vector2(-width/2,-27),Vector2(10,-9),Vector2(-width-10,-9),Vector2(-width/2,26),Vector2(-width/2,-45)]:
			var option=Rect2(p+shift,Vector2(width,19))
			if not Rect2(3,55,869,539).encloses(option): continue
			var free=true
			for occupied in labels.values():
				if occupied.grow(1).intersects(option): free=false; break
			if free:
				rect=option
				break
		draw_circle(p,6 if chosen else 4,game.INK)
		draw_circle(p,4 if chosen else 2.8,col)
		if rect.size.x==0: continue
		labels[j]=rect
		if p.distance_to(rect.get_center())>26: draw_line(p,rect.get_center(),col,1)
		draw_rect(rect,game.GOLD if chosen else Color("0d232ee8"))
		draw_string(font,rect.position+Vector2(5,14),name,HORIZONTAL_ALIGNMENT_LEFT,-1,size,game.INK if chosen else (Color.WHITE if active.has(j) else Color("bdd1d3")))
	cartography()
	draw_rect(Rect2(0,595,875,40),Color("102029"))
	for i in game.atlas.metro.size():
		var pos=Vector2(24+i*38,614)
		draw_circle(pos,11,Color(COLORS[i]))
		draw_string(ThemeDB.fallback_font,pos+Vector2(-5,5),rail.title(i),HORIZONTAL_ALIGNMENT_LEFT,-1,14,game.INK)
	draw_string(ThemeDB.fallback_font,Vector2(258,620),"··· En obra     ━ Ampliación     /     Rueda y arrastre",HORIZONTAL_ALIGNMENT_LEFT,-1,13,Color("c7dddd"))
	draw_string(ThemeDB.fallback_font,Vector2(586,620),"© OpenStreetMap contributors · ODbL",HORIZONTAL_ALIGNMENT_LEFT,-1,13)

	if hover!="":
		var width=ThemeDB.fallback_font.get_string_size(hover,HORIZONTAL_ALIGNMENT_LEFT,-1,15).x+24
		var pos=Vector2(clampf(cursor.x+12,4,871-width),clampf(cursor.y-40,57,560))
		draw_rect(Rect2(pos,Vector2(width,30)),game.GOLD)
		draw_string(ThemeDB.fallback_font,pos+Vector2(12,20),hover,HORIZONTAL_ALIGNMENT_LEFT,-1,15,game.INK)
