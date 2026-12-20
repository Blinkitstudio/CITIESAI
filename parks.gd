extends RefCounted

const SITES={
	"ba20":"Planetario Galileo Galilei","ba27":"Floralis Genérica","ba28":"Torre Monumental",
	"ba16":"Casa Rosada","ba31":"Obelisco","ba5":"La Bombonera","ba26":"Puente de la Mujer",
	"ba7":"Parque Centenario","ny0":"Empire State","sp0":"MASP","mx0":"Ángel de la Independencia"
}
var title=""
var center=Vector3.ZERO
var angle=0.0
var lots=[]
var scene
var radius=0.0
var height=5.0

func prepare(view,j,parcels):
	scene=view
	title=SITES.get(view.code+str(j),"Parque del barrio")
	lots=[]
	height=4.0
	# Only adjacent lots on the same block can become one plaza.
	var best=-INF
	for n in range(9,mini(85,parcels.size())):
		var lot=parcels[n]
		var local=Vector3(lot[0],0,lot[1])
		var cells=[]
		for k in range(9,parcels.size()):
			var other=parcels[k]
			if absf(other[2]-lot[2])>.001: continue
			var diff=(Vector3(other[0],0,other[1])-local).rotated(Vector3.UP,-lot[2])
			if absf(diff.x)<11 and absf(diff.z)<12 and absf(diff.x-snappedf(diff.x,10.6))<.1 and absf(diff.z-snappedf(diff.z,11.4))<.1:
				cells.append(k)
		var score=cells.size()*8-local.length()*.67
		if score>best:
			best=score
			lots=cells
			center=local
			angle=lot[2]
	radius=1.0 if lots.size()==9 else .62
	if lots.size()<5: radius=.45

func loc(x,y,z):
	return center+Vector3(x,y,z).rotated(Vector3.UP,angle)*radius

func rect(x,y,z,w,h,d,tint):
	scene.oriented(loc(x,y,z),Vector3(w,h,d)*radius,tint,angle)

func disc(x,y,z,w,h,d,tint):
	scene.box(loc(x,y,z),Vector3(w,h,d)*radius,tint,"junction")

func park():
	for k in lots:
		var parcel=scene.scenes[scene.current][1][k]
		var p=Vector3(parcel[0],0,parcel[1])
		scene.oriented(p,Vector3(10.65,.33,11.45),"64a55b",angle)
		scene.oriented(p+Vector3.UP*.19,Vector3(10.65,.05,1.32),"e6cc99",angle)
		scene.oriented(p+Vector3.UP*.19,Vector3(1.32,.05,11.45),"ebd4a5",angle)
		if p.distance_to(center)>5:
			for s in [-1,1]:
				scene.tree(p+Vector3(3*s,0,-3).rotated(Vector3.UP,angle))
			scene.oriented(p+Vector3(2,.61,1.6).rotated(Vector3.UP,angle),Vector3(2.4,.42,.65),"ae653c",angle)
			scene.oriented(p+Vector3(2,.99,1.9).rotated(Vector3.UP,angle),Vector3(2.4,.65,.14),"74472f",angle)
	if radius==1:
		disc(-9,.25,9,10,.14,8,"efe7cd")
		disc(-9,.34,9,9,.12,7,"359fae")
		for n in 5:
			disc(-9+sin(n*1.25),1,9+cos(n*1.25),.19,1.6,.19,"a7e6ef")
		for n in 5: scene.tree(loc(12,.1,-11+5*n))
	disc(0,.54,0,10,.18,10,"e8d6ad")
	match title:
		"Planetario Galileo Galilei":
			height=8
			disc(0,1.6,0,8,2,8,"77848c")
			disc(0,3,0,12,1,12,"dad5be")
			disc(0,4,0,15,1.2,15,"32495b")
			disc(0,4.8,0,16,.42,16,"dddcd2")
			for i in 16:
				var r=11.8*sqrt(1.0-pow(i/16.0,2))
				disc(0,5.1+i*.36,0,r,.38,r,"a6baca")
			for i in 24:
				rect(7.4*cos(i*PI/12),4,7.4*sin(i*PI/12),.27,1.2,.27,"ebdabb")
		"Floralis Genérica":
			disc(0,.7,0,14,.2,14,"4696aa")
			for i in 6:
				var a=i*PI/3
				scene.box(loc(sin(a)*2.5,4.8,cos(a)*2.5),Vector3(3.8,9,.85)*radius,"c4d1d8","petal")
				scene.parts.petal[-1][0].basis=Basis(Vector3.UP,a+angle)*Basis(Vector3.RIGHT,.72)*Basis.from_scale(Vector3(3.8,9,.85)*radius)
			disc(0,3.4,0,1,6,1,"d9b658")
		"Torre Monumental":
			height=10
			rect(0,8,0,5,15,5,"a55840")
			for y in [1,4,12,15,17]: rect(0,y,0,5.6,.5,5.6,"e7d9ba")
			for side in [-1,1]:
				rect(0,13.75,2.55*side,1.9,1.9,.2,"fff6db")
				rect(0,14,2.7*side,.11,.75,.1,"30383c")
			disc(0,17,0,4,3,4,"488077")
			disc(0,19,0,2,1.5,2,"39695d")
		"Casa Rosada":
			rect(0,4,0,18,7,8,"e89186")
			for x in range(-8,9,2):
				for y in [2.2,5.4]:
					rect(x,y,4.1,1.1,2,.22,"384f55")
					rect(x,y+1.1,4.25,1.5,.22,.55,"ffdebf")
			for x in [-7,7]: rect(x,8,0,4,1.3,8,"d8817d")
			rect(0,7.7,0,18.5,.4,8.5,"fff1dc")
			rect(0,10,0,.13,5,.13,"dddddd")
			for i in 3: rect(1.3,12-i*.5,0,2.6,.5,.16,"ffffff" if i==1 else "6ac4eb")
		"La Bombonera":
			rect(0,.7,0,11,.3,16,"459b44")
			for s in [-1,1]:
				for i in 5:
					rect(s*(5.6+i*.73),1.1+i,0,1.2,1.1,18,"ffc726" if i==2 else "225395")
					rect(0,1.1+i,s*(8+i*.6),12,1.1,.8,"ffc726" if i==2 else "225395")
		"Puente de la Mujer":
			rect(0,.65,0,19,.2,16,"357e95")
			rect(0,1.3,0,20,.5,2,"efefed")
			for n in 30: rect(-4+n*.23,1.6+n*.34,0,.71,.47,.62,"f7f2e5")
		"MASP":
			for x in [-8,8]:
				for z in [-4,4]: rect(x,5,z,.94,10,.94,"da3029")
			rect(0,7,0,18,5,7,"475d6a")
			for z in [-4,4]: rect(0,10,z,17,1,1,"e3332c")
		"Empire State":
			height=19
			for i in 4:
				rect(0,5.6+i*9,0,13-i*3,10,12-i*3,"c9baa1")
				for a in range(-5+i*2,6-i*2): rect(a,5.5+i*9,6.02-i*1.5,.32,8,.1,"465560")
			disc(0,41,0,1,10,1,"ccccca")
		"Ángel de la Independencia":
			height=10
			for k in 4: disc(0,.7+k*.52,0,9-k*1.6,.6,9-k*1.6,"d6c2a1")
			disc(0,8,0,1.65,12,1.65,"dfded3")
			disc(0,14,0,3,1,3,"d3b777")
			rect(0,16,0,1,3,1,"f2b934")
			for i in 6: rect(0,16+i*.3,0,2+i*.62,.32,.54,"f4c33c")
		_:
			disc(0,.7,0,8,.25,8,"5cb8c2")
			disc(0,1.4,0,.65,1.5,.65,"e6ddcb")
			disc(0,2.2,0,2.8,.2,2.8,"f4eee1")
