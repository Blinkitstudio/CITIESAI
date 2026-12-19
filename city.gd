extends RefCounted

var NAMES = ["Los Pinos","Norte","Mirador","Oeste","Centro","Puerto","El Prado","Estación","Ribera"]
const JOB = ["Pavimento","Parque","Tasas","Educación","Prevención","Mantenimiento"]
const COST = [16,12,0,14,9,7]
const TIME = [2,2,3,2,1,1]
const MODES = ["Privatización total","Economía mixta","Comunismo"]
var b = [[68,21,40],[60,32,52],[75,18,60],[38,56,22],[72,28,80],[46,52,46],[42,48,20],[53,39,58],[36,62,25]]
var health = [82,76,88,57,90,65,55,70,48]
var growth = [54,55,67,32,78,42,33,51,25]
const SECTOR = ["Vivienda","Oficinas","Industria"]
const TAX = ["Bajas","Medias","Altas"]
var tax = 1
var activity = [[63,24,16],[45,57,20],[68,45,12],[35,17,60],[49,81,20],[25,27,76],[45,16,25],[46,44,47],[30,12,39]]
var investment = [28,38,36,17,54,42,18,32,12]
var acquisitions = {}
var projects = {}
var uses = [0,1,0,2,1,2,0,1,2]
var expansion = [0,0,0,0,0,0,0,0,0]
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
	for j in NAMES.size():
		built.append([0,0,0,0,0])

func configure(places):
	for j in range(9,places.size()):
		var k=(j*7+3)%9
		b.append(b[k].duplicate())
		health.append(health[k])
		growth.append(growth[k])
		activity.append(activity[k].duplicate())
		investment.append(investment[k])
		uses.append(uses[k])
		expansion.append(0)
		built.append([0,0,0,0,0])
	NAMES=places.map(func(p): return p[0])
	cash+=2*(NAMES.size()-9)

func income():
	var result = [24,17,9][mode]+6*deals.size()-lines.size()-(3 if dictatorship else 0)
	for w in built:
		result += w[2]-w[1]
	var base=0
	for row in activity: base+=row[0]+row[1]+row[2]
	return result+int((NAMES.size()-9)*0.6)+roundi((base*9.0/NAMES.size()-1027)/75.0)+(tax-1)*6

func score():
	var total = 0
	for j in NAMES.size():
		total += b[j][0]+100-b[j][1]+b[j][2]+health[j]*0.5+growth[j]*0.5
	return roundi(total/(4.0*NAMES.size()))

func ending():
	if cash < 0: return "Quiebra municipal"
	if conflict >= 100: return "Cayó la dictadura por una crisis social"
	if q < 16: return ""
	if dictatorship: return "Conservaste el poder durante el escenario"
	return "Ganaste la reelección" if score() >= 60 else "Perdiste las elecciones"

func available(j,k):
	return k!=2 and ending()=="" and not jobs.has(j) and cash>=COST[k] and (k>=3 or built[j][k]==0)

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

# Each quarter the strongest local demand competes for one redevelopment site.
func economy(j):
	var d=b[j]
	var a=activity[j]
	var safe=100-d[1]
	var access=d[2]
	var state=health[j]
	var jobs_nearby=(a[1]+a[2])*0.5
	var pressure=(1-tax)*9+[3,0,-2][mode]-int(dictatorship)*4
	var targets=[
		0.35*safe+0.25*state+0.2*access+0.2*jobs_nearby+8*built[j][1]-0.12*a[2],
		0.44*d[0]+0.31*access+0.25*safe+3*deals.size(),
		0.42*access+0.35*state+0.23*a[0]+10*deals.size()+(16 if j in [3,5,8] else -8)
	]
	var bids=[]
	for k in 3:
		var target=clampi(roundi(targets[k])+pressure,0,100)
		var change=clampi(roundi((target-a[k])/6.0),-5,5)
		a[k]=clampi(a[k]+change,0,100)
		bids.append(target+0.4*(target-a[k]))
	var best=bids.find(bids.max())
	investment[j]=clampi(roundi(investment[j]*0.6+bids[best]*0.4),0,100)
	if projects.has(j):
		projects[j][1]-=1
		if projects[j][1]==0:
			var k=projects[j][0]
			uses[j]=k
			if not acquisitions.has(j): acquisitions[j]=[]
			acquisitions[j].append(k)
			expansion[j]=mini(2,expansion[j]+1)
			a[k]=mini(100,a[k]+9)
			growth[j]=mini(100,growth[j]+4)
			d[2]=maxi(0,d[2]-3)
			projects.erase(j)
			return NAMES[j]+" · "+SECTOR[k]+" en actividad"
	elif investment[j]>=55+expansion[j]*9 and expansion[j]<2 and (q+j)%3==0 and q<=14:
		var price=3 if best==2 else 1
		projects[j]=[best,2,price]
		return NAMES[j]+(" · Compra de 3 lotes para fábrica" if best==2 else " · Inversión en "+SECTOR[best].to_lower())
	elif investment[j]<30 and expansion[j]>0:
		expansion[j]-=1
		if acquisitions.has(j) and not acquisitions[j].is_empty():
			acquisitions[j].pop_back()
			if not acquisitions[j].is_empty(): uses[j]=acquisitions[j].back()
		growth[j]=maxi(0,growth[j]-4)
		return NAMES[j]+" · Cierre por baja inversión"
	return ""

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
	for j in NAMES.size():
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
	var events=[]
	for j in NAMES.size():
		var event=economy(j)
		if event: events.append(event)
	if dictatorship: conflict=clampi(conflict+ceili((55-score())/2.0),0,100)
	news = "Finalizadas: "+", ".join(finished) if finished else "Más desgaste en "+NAMES[health.find(health.min())]+". Las reparaciones recuperan 32 puntos."
	if events: news="   /   ".join((finished+events).slice(0,2))
