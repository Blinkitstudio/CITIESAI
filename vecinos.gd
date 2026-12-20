extends RefCounted
const HANDLES=["Luz","Rafa","Mica","Teo","Irene","Max","Paz","Nico","Sol","Leo","Dani","Rocío"]
var posts=[]
func add(city,j,text):
	if posts.size() and posts[0][0]==j and posts[0][1]==text: return
	var user=HANDLES[(j*5+city.q+posts.size())%HANDLES.size()]
	posts.push_front([j,text,city.q,user])
	if posts.size()>30: posts.resize(30)

func report(city,j):
	var d=city.b[j]
	if d[1]>=60: return "Otro asalto en la zona. ¿Pueden reforzar las patrullas?"
	if city.health[j]<42: return "Hace días que no levantan las bolsas. La vereda está cada vez peor."
	if city.activity[j][0]<38: return "Hay familias durmiendo afuera. Necesitamos más vivienda accesible."
	if city.projects.has(j): return "Arrancó otra obra. ¿Van a ampliar también los servicios?"
	if d[2]<45: return "Para ir a trabajar tengo que hacer dos combinaciones. Falta un colectivo."
	if d[0]>65: return "Qué bueno tener una escuela cerca. Ahora llegamos caminando."
	return "Qué lindo quedó el parque. Los bancos nuevos ya tienen dueños."

func advance(city,rail):
	var jobs=city.jobs.duplicate(true)
	var before=city.q
	var opened=[]
	for line in rail.links:
		if line[2]==1: opened.append(line)
	if before>=16: return
	add(city,city.b.map(func(row): return row[1]).find(city.b.map(func(row): return row[1]).max()),"¿Quién más está pidiendo más seguridad al volver de noche?")
	for j in jobs:
		if jobs[j][1]==1: add(city,j,["Por fin van a terminar el pavimento de la cuadra.","¡El parque abre este trimestre!","Hay novedades en el barrio.","Se amplía la escuela. Nos hacían falta más vacantes.","Se viene el refuerzo de prevención.","Al fin están arreglando las calles."][jobs[j][0]])
	for line in opened: add(city,line[0],"¡Este trimestre llega el metro hasta "+city.NAMES[line[1]]+"!")
