extends SceneTree
const City=preload("res://city.gd")
const Rail=preload("res://rail.gd")

func _init():
	var checked=0
	for code in ["ba","ny","sp","mx"]:
		var atlas=JSON.parse_string(FileAccess.get_file_as_string("res://maps/"+code+".json"))
		var city=City.new()
		city.configure(atlas.places)
		var rail=Rail.new()
		rail.configure(atlas)
		for path in atlas.metro:
			assert(rail.connected(int(path[1]),int(path[0])))
		for scene in atlas.scenes:
			var roads=scene[0]
			for i in roads.size():
				var seg=roads[i]
				for pt in [Vector2(seg[1],seg[2]),Vector2(seg[3],seg[4])]:
					if maxf(absf(pt.x),absf(pt.y))>=165: continue
					var nearest=INF
					for k in roads.size():
						if k==i: continue
						var edge=roads[k]
						var other=Geometry2D.get_closest_point_to_segment(pt,Vector2(edge[1],edge[2]),Vector2(edge[3],edge[4]))
						nearest=minf(nearest,pt.distance_to(other))
					assert(nearest<0.11,"Disconnected road in "+code+" "+str(pt))
			checked+=1
		if code!="ba": continue
		rail.source=12
		rail.target=13
		var initial=city.b[12][2]
		var budget=city.cash
		var price=rail.cost()
		var quarters=rail.duration()
		assert(rail.build(city) and city.cash==budget-price)
		rail.source=13
		rail.target=12
		assert(not rail.build(city))
		var restored=Rail.new()
		restored.configure(atlas,rail.links)
		for t in quarters: restored.advance(city)
		assert(restored.links[0][2]==0 and city.b[12][2]==initial+quarters+25)
		restored.advance(city)
		assert(city.b[12][2]==initial+quarters+26)
	print("PASS · ",checked," districts, road connections and metro construction")
	quit()
