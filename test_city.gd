extends SceneTree
const City = preload("res://city.gd")

func _init():
	var c = City.new()
	c.start(8,2)
	assert(c.jobs.is_empty())
	c.start(8,3)
	c.start(8,0)
	assert(c.cash==106 and c.jobs.size()==1)
	c.advance()
	assert(c.jobs[8][1]==1)
	c.advance()
	assert(c.built[8][3] and not c.jobs.has(8))
	var low=City.new()
	var high=City.new()
	low.tax=0
	high.tax=2
	assert(high.income()>low.income())
	var saw_project=false
	for t in 8:
		low.advance()
		high.advance()
		if low.projects.size(): saw_project=true
	assert(saw_project and low.expansion.max()>0)
	assert(low.investment[4]>high.investment[4])
	print("Centro investment: ",low.investment[4]," vs ",high.investment[4])
	assert(c.health[8]<48 and c.growth[8]<25 and c.growth[4]>78)
	var old=c.health[8]
	c.start(8,5)
	c.advance()
	assert(c.health[8]>old)
	c.connect_bus(8,4)
	c.connect_bus(4,8)
	assert(c.lines.size()==1)
	var idle=City.new()
	var funded=City.new()
	funded.connect_bus(8,4)
	funded.start(8,3)
	for t in 16:
		if t==2: funded.start(8,0)
		if t==4: funded.start(8,1)
		if t==6 or t==12: funded.start(8,5)
		idle.advance()
		funded.advance()
	assert(funded.growth[8]>idle.growth[8] and funded.health[8]>idle.health[8])
	print("Ribera development: ", idle.growth[8], " vs ", funded.growth[8])
	assert(idle.ending()!="")
	var win=City.new()
	win.mode=2
	for t in 16:
		win.start([8,3,6,5][t%4],5 if t%3==0 else 4)
		win.advance()
	print("Election: ",win.score())
	assert(win.score()>=60)
	var crisis=City.new()
	crisis.dictatorship=true
	crisis.conflict=99
	crisis.mode=0
	crisis.health.fill(15)
	crisis.advance()
	assert(crisis.ending()!="")
	var industrial=City.new()
	industrial.deals=[0,1]
	industrial.tax=0
	industrial.b[5]=[18,54,85]
	industrial.investment[5]=85
	industrial.advance()
	assert(industrial.projects[5]==[2,2,3])
	industrial.advance()
	industrial.advance()
	assert(industrial.acquisitions[5]==[2])
	print("PASS")
	quit()
