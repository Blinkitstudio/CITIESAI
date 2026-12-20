extends RefCounted
const USES=["Departamento","Oficina","Industrial","Local"]
const SHOPS=["Pizzería La Esquina","Café del Barrio","Panadería","Farmacia","Librería"]
var openings={}

func advance(city,rail):
	var completed=[]
	for j in city.projects:
		if city.projects[j][1]==1: completed.append([j,city.expansion[j]])
	var before=city.q
	rail.advance(city)
	if before!=city.q:
		for pair in completed:
			openings[str(pair[0])+"-"+str(pair[1])]=city.q

func shop(code,j,n,variant,corner):
	if code=="ba" and j==31 and n==2: return SHOPS[0]
	if variant==11 or corner: return SHOPS[(j*3+n)%5]
	return ""

func profile(city,city_id,j,record):
	var n=record.id
	var variant=record.variant
	var sector=record.sector
	var is_house=variant==10 and not record.corner
	var mixed=record.shop!=""
	var name="Casa" if is_house else ("Uso mixto" if mixed else "Residencial")
	var counts=[1 if is_house else maxi(1,record.floors-int(mixed))*3,0,0,int(mixed)]
	if sector==1 or (not mixed and not is_house and n%13==5 and sector<0 and not record.public_use):
		name="Oficinas"
		counts=[0,record.floors*2,0,0]
	if sector==2:
		name="Fábrica"
		counts=[0,0,1,0]
	if record.public_use:
		name="Escuela pública"
		counts=[0,0,0,0]
	if is_house and not record.public_use: name="Casa"
	var opened=openings.get(str(j)+"-"+str(floori(n/3.0)),-1) if sector>=0 else -1
	var r=RandomNumberGenerator.new()
	r.seed=city_id*10000000+j*10000+n*17+sector+1
	var units=[]
	var population=0
	var total=[0,0,0,0]
	var multiplier=[2050,1830,9900,2330][city_id]*(.61+.004*city.health[j]+.003*city.b[j][2]+.002*city.investment[j])
	var prices=[]
	for use in 4:
		var sale=roundi(multiplier*[1.0,1.13,.54,1.28][use]*(.78+.004*city.activity[j][mini(2,use)])*r.randf_range(.9,1.1))
		var size=[87 if is_house else 56,78,310,64][use]
		var rent=roundi(sale*size*[.004,.005,.006,.0055][use])
		prices.append([sale*size,rent,size])
		for k in counts[use]:
			var status=1 if r.randf()<.53 else 0
			var demand=city.activity[j][mini(2,use)]
			if r.randf()>.65+demand*.003: status=2
			if opened>=0 and city.q-opened<1+floori(r.randf()*5.0/(.65+demand*.008)): status=3
			if use==3: status=1
			var people=r.randi_range(1,4) if use==0 and status<2 else 0
			population+=people
			total[status]+=1
			units.append([use,k+1,status,people])
	return {"title":name,"residents":population,"prices":prices,"counts":counts,"status":total,"units":units,"opened":opened}
