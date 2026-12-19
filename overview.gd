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
					if game.origin!=-1: game.city.connect_bus(game.origin,idx)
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

func _draw():
	draw_rect(Rect2(0,0,875,635),Color("142932"))
	var size=Vector2.ONE*22600*scale_factor
	draw_texture_rect(map_texture,Rect2(MID+pan-size/2,size),false)
	var city=game.city
	if polygons.size():
		var ring=PackedVector2Array()
		for p in polygons[game.selected]: ring.append(MID+pan+p*scale_factor)
		draw_polyline(ring,game.GOLD,2,true)
	if game.atlas.has("rail"): subte()
	else:
		for n in game.atlas.metro.size():
			transport(game.atlas.metro[n],Color(PALETTE[n]),true)
	for route in city.lines: transport(route,game.GOLD,false)
	labels.clear()
	var order=range(city.NAMES.size())
	order.erase(game.selected)
	order.push_front(game.selected)
	for j in order:
		var p=pin(j)
		var d=city.b[j]
		var value=[0,city.health[j],city.growth[j],d[1],d[0],d[2]][game.layer]
		var col=game.GOLD if j==game.selected else Color("d0e3de")
		if game.layer: col=Color("f27151").lerp(game.MINT,(100-value if game.layer==3 else value)/100.0)
		draw_circle(p,5,game.INK)
		draw_circle(p,3.5,col)
		var title=city.NAMES[j]+(" "+str(value) if game.layer else "")
		var w=ThemeDB.fallback_font.get_string_size(title,HORIZONTAL_ALIGNMENT_LEFT,-1,13).x+10
		var rect=Rect2(p+Vector2(-w/2,-24),Vector2(w,19))
		var free=true
		for prev in labels.values():
			if rect.intersects(prev): free=false
		if not free: continue
		labels[j]=rect
		draw_rect(rect,game.GOLD if j==game.selected else Color("10222ce8"))
		draw_string(ThemeDB.fallback_font,rect.position+Vector2(5,14),title,HORIZONTAL_ALIGNMENT_LEFT,-1,13,game.INK if j==game.selected else col)
	if game.atlas.has("rail"): subte_trains()
	draw_rect(Rect2(0,598,875,37),game.INK)
	draw_string(ThemeDB.fallback_font,Vector2(12,621),("Subte A · B · C · D · E · H" if game.city_id==0 else "Metro simulado")+"   /   Rueda para zoom · Arrastrá para explorar",HORIZONTAL_ALIGNMENT_LEFT,-1,14)
	draw_string(ThemeDB.fallback_font,Vector2(576,621),"© OpenStreetMap contributors · ODbL",HORIZONTAL_ALIGNMENT_LEFT,-1,13)
