extends RefCounted
const TITLES=["Mapa urbano","Estado urbano","Desarrollo","Delito","Educación","Transporte","Economía","Demanda de vivienda","Precio de deptos.","Valor comercial"]
const BLUE=Color("3188f0")
const GREEN=Color("49bc79")
const YELLOW=Color("f0c246")
const RED=Color("e45346")
var previous=[]
func values(city,j):
	var d=city.b[j]
	var a=city.activity[j]
	var economy=(a[0]+a[1]+a[2])/3.0
	var demand=clampf((a[0]+a[1]+d[2]+100-d[1])/4.0,0,100)
	var base=.61+.004*city.health[j]+.003*d[2]+.002*city.investment[j]
	return [0,city.health[j],city.growth[j],d[1],d[0],d[2],economy,demand,base*(.78+.004*a[0]),base*(.78+.004*a[2])]
func capture(city):
	previous.clear()
	for j in city.NAMES.size(): previous.append(values(city,j))
func delta(city,j,k):
	if previous.size()!=city.NAMES.size(): return 0.0
	var old=previous[j][k]
	return 100.0*(values(city,j)[k]-old)/maxf(.01,old)
func color(city,j,k):
	var v=values(city,j)[k]
	if k>=6:
		if previous.is_empty(): return Color("617880")
		var change=delta(city,j,k)
		if change>1: return BLUE
		if change>0: return GREEN
		if change<0: return RED
		return YELLOW
	if k==3: return RED if v>=55 else (YELLOW if v>=30 else GREEN)
	return GREEN if v>=65 else (YELLOW if v>=40 else RED)
func label(city,j,k):
	if k>=6: return "—" if previous.is_empty() else "%+.1f%%"%delta(city,j,k)
	return str(roundi(values(city,j)[k]))
