extends SceneTree

func _initialize():
	call_deferred("run")

func run():
	var game=load("res://main.tscn").instantiate()
	game.temporary_session=true
	root.add_child(game)
	game.set_process(false)
	game.visit(31)
	assert(game.urban.property_nodes[2].shop=="Pizzería La Esquina")
	game.update_clock(45)
	game.project(3)
	game.refresh()
	var view=game.urban
	view.animate_sites(0)
	assert(not view.sites[0][1][0].visible)
	game.update_clock(20)
	view.animate_sites(0)
	var height=view.sites[0][1][0].scale.y
	assert(height>0)
	game.speed=0
	game.update_clock(20)
	view.animate_sites(0)
	assert(height==view.sites[0][1][0].scale.y)
	game.speed=1
	game.update_clock(25.1)
	assert(game.city.q==1 and game.city.jobs[31][1]==1)
	game.update_clock(90)
	assert(game.city.q==2 and not game.city.jobs.has(31))
	game.project(0)
	game.refresh()
	assert(view.road_project.size()>0)
	game.update_clock(30)
	view.animate_sites(0)
	assert(view.road_project[1].scale.x>0.1)
	for id in 4:
		game.load_city(id)
		for k in view.property_nodes:
			var info=view.book.profile(game.city,id,game.selected,view.property_nodes[k])
			assert(info.units.size()==info.status.reduce(func(a,b): return a+b,0))
		view.camera.size=580
		view.camera.position+=Vector3(450,0,450)
		view.update_blocks()
		assert(view.outer_lots.size()>50)
	print("PASS · clock, phases, paving, shops, property counts and streaming")
	quit()
