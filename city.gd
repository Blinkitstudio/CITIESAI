extends RefCounted

const NAMES = ["Los Pinos","Norte","Mirador","Oeste","Centro","Puerto","El Prado","Estación","Ribera"]
const JOB = ["Pavimento","Parque","Viviendas","Escuela","Prevención","Reparaciones"]
const COST = [16,12,22,14,9,7]
const TIME = [2,2,3,2,1,1]
const MODES = ["Privatización total","Economía mixta","Comunismo"]
var b = [[68,21,40],[60,32,52],[75,18,60],[38,56,22],[72,28,80],[46,52,46],[42,48,20],[53,39,58],[36,62,25]]
var health = [82,76,88,57,90,65,55,70,48]
var growth = [54,55,67,32,78,42,33,51,25]
var jobs = {}
var built = []
var lines = []
var deals = []
var cash = 120
var q = 0
var mode = 1
var dictatorship = false
var conflict = 0
var news = "Elegí un barrio. Las grúas indican obras en curso."

func _init():
	for j in 9:
		built.append([0,0,0,0,0])

func income():
	var result = [24,17,9][mode]+6*deals.size()-lines.size()-(3 if dictatorship else 0)
	for w in built:
		result += w[2]-w[1]
	return result

func score():
	var total = 0
	for j in 9:
		total += b[j][0]+100-b[j][1]+b[j][2]+health[j]*0.5+growth[j]*0.5
	return roundi(total/36.0)

func ending():
	if cash < 0: return "Quiebra municipal"
	if conflict >= 100: return "Cayó la dictadura por una crisis social"
	if q < 16: return ""
	if dictatorship: return "Conservaste el poder durante el escenario"
	return "Ganaste la reelección" if score() >= 60 else "Perdiste las elecciones"

func available(j,k):
	return ending()=="" and not jobs.has(j) and cash>=COST[k] and (k>=3 or built[j][k]==0)

func start(j,k):
	if not available(j,k): return
	cash -= COST[k]
	jobs[j] = [k,TIME[k]]
	news = NAMES[j]+" · "+JOB[k]+" en marcha."

func connect_bus(a,z):
	if a==z or [a,z] in lines or [z,a] in lines or cash<20 or ending()!="":
		news = "Elegí dos barrios distintos sin línea directa."
		return
	lines.append([a,z])
	cash -= 20
	for j in [a,z]: b[j][2] = mini(100,b[j][2]+20)
	news = NAMES[a]+" — "+NAMES[z]+" · Nueva línea. Mantenimiento $1 M por trimestre."

func complete(j,k):
	var d = b[j]
	if k<5: built[j][k]=1
	match k:
		0: d[2]+=15
		1: d[1]-=8
		2: d[2]-=5
		3: d[0]+=12
		4: d[1]-=10
		5: health[j]=mini(100,health[j]+32)
	for n in 3: d[n]=clampi(d[n],0,100)

func advance():
	if ending()!="": return
	cash+=income()
	q+=1
	var finished = []
	for j in jobs.keys():
		jobs[j][1]-=1
		if jobs[j][1]==0:
			var k=jobs[j][0]
			complete(j,k)
			finished.append(NAMES[j]+" · "+JOB[k])
			jobs.erase(j)
	for j in 9:
		var d=b[j]
		var w=built[j]
		var wear=3+int(d[1]>=55)+w[2]-w[0]-w[1]
		health[j]=maxi(0,health[j]-wear)
		for n in [0,2]:
			var change = (3 if d[2]>=50 else -1) if mode==0 else (1 if mode==1 else (4 if d[n]<60 else 0))
			d[n]=clampi(d[n]+change-int(health[j]<35)-(deals.size() if j==5 and n==2 else 0),0,100)
		d[1]=clampi(d[1]+2-int(d[0]>=60)-int(d[2]>=55)+int(health[j]<40),0,100)
		var demand=(d[0]+100-d[1]+d[2]+health[j])/4.0
		growth[j]=clampi(growth[j]+clampi(roundi((demand-50)/5.0),-5,5)+w[2],0,100)
	if dictatorship: conflict=clampi(conflict+ceili((55-score())/2.0),0,100)
	news = "Finalizadas: "+", ".join(finished) if finished else "Más desgaste en "+NAMES[health.find(health.min())]+". Las reparaciones recuperan 32 puntos."
