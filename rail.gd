extends RefCounted

# Each link stores the origin, destination, remaining quarters and original cost.
var links=[]
var source=-1
var target=-1
var filter=-1
var atlas={}

func configure(data,saved=[]):
	atlas=data
	links=saved.duplicate(true)
	clear()
	filter=-1

func clear():
	source=-1
	target=-1

func cost():
	if source<0 or target<0: return 0
	var a=atlas.places[source]
	var b=atlas.places[target]
	var km=Vector2(a[1]-b[1],a[2]-b[2]).length()/1000.0
	return 24+roundi(10*sqrt(km))

func duration():
	return 2+int(cost()>42)+int(cost()>53)

func connected(a,b):
	for path in atlas.metro:
		for i in range(1,path.size()):
			if (path[i-1]==a and path[i]==b) or (path[i-1]==b and path[i]==a): return true
	for link in links:
		if (link[0]==a and link[1]==b) or (link[0]==b and link[1]==a): return true
	return false

func issue(city):
	if city.ending()!="": return "Mandato terminado"
	if source<0: return "Elegí el barrio de origen"
	if target<0: return "Elegí un destino en el plano"
	if target==source: return "Elegí dos barrios distintos"
	if connected(source,target): return "Ya existe un tramo entre esos barrios"
	if city.q+duration()>16: return "La obra excede el mandato"
	if cost()>city.cash: return "Presupuesto insuficiente"
	return ""

func build(city):
	if issue(city)!="": return false
	links.append([source,target,duration(),cost()])
	city.cash-=cost()
	city.news="Metro en obra · "+city.NAMES[source]+" — "+city.NAMES[target]
	clear()
	filter=-1
	return true

func advance(city):
	if city.ending()!="": return
	var due=[]
	for link in links:
		if link[2]>0:
			link[2]-=1
			if link[2]==0:
				due.append(city.NAMES[link[0]]+" — "+city.NAMES[link[1]])
				for j in [link[0],link[1]]: city.b[j][2]=mini(100,city.b[j][2]+25)
	city.advance()
	if due: city.news="Metro inaugurado · "+", ".join(due)

func title(i):
	return "ABCDEH"[i] if atlas.has("rail") else str(i+1)
