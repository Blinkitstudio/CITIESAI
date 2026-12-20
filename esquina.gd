extends RefCounted
# Fachada continua y ochava. Se hornea una sola malla por variante.
var v=PackedVector3Array()
var normals=PackedVector3Array()
var colors=PackedColorArray()
var indices=PackedInt32Array()
const U=Vector3.UP
const STONE="dfcba9"
const EDGE="f5e4c6"
const SLATE="405063"
const IRON="263440"
const GLASS="28405280"
const PLAN=[Vector3(-5,0,-5),Vector3(5,0,-5),Vector3(5,0,2.45),Vector3(2.45,0,5),Vector3(-5,0,5)]

func quad(a,b,c,d,tint):
	var first=v.size()
	var normal=(c-a).cross(b-a).normalized()
	for p in [a,b,c,d]:
		v.append(p)
		normals.append(normal)
		colors.append(Color(tint))
	for i in [0,1,2,0,2,3]: indices.append(first+i)

func beam(center,t,w,h,depth,tint):
	var x=t*w*.5
	var y=U*h*.5
	var z=U.cross(t)*depth*.5
	quad(center-x-y+z,center+x-y+z,center+x+y+z,center-x+y+z,tint)
	quad(center+x-y-z,center-x-y-z,center-x+y-z,center+x+y-z,tint)
	quad(center+x-y+z,center+x-y-z,center+x+y-z,center+x+y+z,tint)
	quad(center-x-y-z,center-x-y+z,center-x+y+z,center-x+y-z,tint)
	quad(center-x+y+z,center+x+y+z,center+x+y-z,center-x+y-z,tint)
	quad(center-x-y-z,center+x-y-z,center+x-y+z,center-x-y+z,tint)

func band(y,h,r,r2,tint):
	for i in 5:
		var a=PLAN[i]
		var b=PLAN[(i+1)%5]
		quad(a*r+U*y,b*r+U*y,b*r2+U*(y+h),a*r2+U*(y+h),tint)
		if i>0 and i<4:
			quad(PLAN[0]*r2+U*(y+h),a*r2+U*(y+h),b*r2+U*(y+h),b*r2+U*(y+h),tint)

func dome(p):
	var profile=[[0,1.64],[.42,1.64],[.52,1.78],[.69,1.74],[1.36,1.58],[2.12,1.24],[2.85,.72],[3.14,.32],[3.35,.33],[3.48,.14],[4.16,.035]]
	for n in 12:
		var a=Vector3(cos(n*PI/6),0,sin(n*PI/6))
		var b=Vector3(cos((n+1)*PI/6),0,sin((n+1)*PI/6))
		for k in range(1,profile.size()):
			var lo=profile[k-1]
			var hi=profile[k]
			quad(p+a*lo[1]+U*lo[0],p+b*lo[1]+U*lo[0],p+b*hi[1]+U*hi[0],p+a*hi[1]+U*hi[0],"86785a" if k in [2,3,8,10] else ("455767" if n%2 else "364a5b"))

func make(floors,classic,material):
	var wall=STONE if classic else "ac7256"
	var roof=3.4+floors*2.84
	band(0,3.35,1,1,"887665" if classic else "675e55")
	band(3.35,roof-3.35,1,1,wall)
	band(3.24,.31,1.065,1.065,EDGE)
	band(roof-.32,.21,1.025,1.065,STONE)
	band(roof-.11,.23,1.085,1.085,EDGE)
	if classic:
		band(roof+.12,2.68,1.025,.716,SLATE)
		band(roof+2.80,.2,.73,.73,"627181")
		dome(Vector3(2.62,roof+.42,2.62))
		for x in [-3.1,-1.9]:
			beam(Vector3(x,roof+3.05,-1.85),Vector3.RIGHT,.65,2.18,.78,"a16c50")
			beam(Vector3(x,roof+4.15,-1.85),Vector3.RIGHT,.84,.22,.97,EDGE)
	else:
		band(roof+.13,.27,1,1,"827e77")
		beam(Vector3(-2,roof+1,-1),Vector3.RIGHT,3,1.7,2.6,wall)
	for i in 5:
		var a=PLAN[i]
		var b=PLAN[(i+1)%5]
		var t=a.direction_to(b)
		var out=U.cross(t)
		var mid=(a+b)*.5
		var length=a.distance_to(b)
		var bays=[4,3,1,3,4][i]
		var step=length/bays
		var detailed=i in [1,2,3]
		for n in bays:
			var p=a+t*(step*(n+.5))
			var w=1.42 if i!=2 else 1.9
			beam(p+U*1.55+out*.04,t,step-.36,2.75,.12,GLASS)
			beam(p+U*1.6+out*.14,t,.1,2.84,.11,IRON)
			beam(p+U*2.41+out*.15,t,step-.25,.11,.12,IRON)
			beam(p-t*step*.5+U*1.59+out*.14,t,.32,3.21,.34,STONE)
			if detailed:
				for stripe in 6:
					beam(p+t*(stripe-2.5)*(step/6)+U*2.82+out*.56,t,step/6,.21,1.08,"225347" if stripe%2==0 else "356958")
			for level in floors:
				var q=p+U*(4.91+level*2.84)
				beam(q+out*.048,t,w,2.04,.12,GLASS)
				if not detailed: continue
				for sign in [-1,1]:
					beam(q+t*sign*(w*.5+.055)+out*.115,t,.13,2.22,.26,EDGE)
				beam(q+out*.12,t,.07,2.04,.09,"a59b86")
				beam(q+U*.54+out*.12,t,w,.085,.09,EDGE)
				beam(q+U*1.11+out*.17,t,w+.41,.18,.36,EDGE)
				beam(q-U*1.04+out*.16,t,w+.27,.15,.34,EDGE)
				if level==0 and classic:
					beam(q+U*1.24+out*.16,t,w*.72,.14,.28,STONE)
			if classic and detailed and i!=2:
				var q=p*.86+U*(roof+1.22)
				beam(q,t,1.26,1.69,1.46,EDGE)
				beam(q+out*.75,t,.95,1.3,.13,GLASS)
				beam(q+U*.86,t,1.55,.18,1.6,SLATE)
		if detailed:
			for level in floors:
				if level!=0 and level!=floors-1 and i!=2: continue
				var q=mid+U*(3.79+level*2.84)
				beam(q+out*.38,t,length+.15,.18,.94,EDGE)
				beam(q+out*.81+U*.88,t,length+.44,.11,.12,IRON)
				beam(q+out*.81+U*.24,t,length+.44,.08,.12,IRON)
				var count=ceili(length/.43)
				for k in range(count+1):
					beam(q+t*length*(float(k)/count-.5)+out*.81+U*.55,t,.053,.7,.064,IRON)
	var data=[]
	data.resize(Mesh.ARRAY_MAX)
	data[Mesh.ARRAY_VERTEX]=v
	data[Mesh.ARRAY_NORMAL]=normals
	data[Mesh.ARRAY_COLOR]=colors
	data[Mesh.ARRAY_INDEX]=indices
	var mesh=ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,data)
	mesh.surface_set_material(0,material)
	return mesh
