extends RefCounted
var people=[]
var beacons=[]
var incident=""
var scene
var point=Vector3.ZERO

func person(p,tint,officer=false):
	var holder=Node3D.new()
	scene.world.add_child(holder)
	holder.position=p
	var mesh=MeshInstance3D.new()
	mesh.mesh=scene.person_mesh(tint,officer)
	holder.add_child(mesh)
	return holder

func emergency(p,medical):
	var car=Node3D.new()
	scene.world.add_child(car)
	car.position=p
	var m=MeshInstance3D.new()
	m.mesh=scene.responder_mesh(medical)
	car.add_child(m)
	var sign=Label3D.new()
	sign.text="AMBULANCIA" if medical else "POLICÍA"
	sign.modulate=Color("173e50") if medical else Color.WHITE
	sign.font_size=56
	sign.pixel_size=.0065
	sign.outline_size=1
	sign.position=Vector3(0,1.02,1.14)
	car.add_child(sign)
	var flash=MeshInstance3D.new()
	flash.mesh=BoxMesh.new()
	flash.mesh.size=Vector3(.92,.29,.82)
	var glow=StandardMaterial3D.new()
	glow.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
	glow.albedo_color=Color("ff4444") if medical else Color("347dff")
	flash.material_override=glow
	flash.position=Vector3(0,2.08,0)
	car.add_child(flash)
	beacons.append(flash)

func populate(view,city,j,roads):
	scene=view
	people.clear()
	beacons.clear()
	var crime=city.b[j][1]
	var stress=100-city.activity[j][0]+int(city.investment[j]*.18)
	var neglect=100-city.health[j]
	var uniforms=["b04032","197c84","3d5874","db9949","8b5664","e4d9c4"]
	var count=0
	var chosen=false
	var rng=RandomNumberGenerator.new()
	rng.seed=340+j
	for segment in roads:
		var a=Vector3(segment[1],.15,segment[2])
		var b=Vector3(segment[3],.15,segment[4])
		var dir=a.direction_to(b)
		var normal=Vector3(-dir.z,0,dir.x)
		var len=a.distance_to(b)
		if len<16: continue
		var near=Geometry3D.get_closest_point_to_segment(Vector3.ZERO,a,b)
		if near.length()>108: continue
		var mid=near.lerp((a+b)*.5,.22)
		if not chosen:
			chosen=true
			point=mid+normal*(segment[0]*.5-.6)
			emergency(point,false)
			for k in 2: person(point+normal*1.8+dir*(3.2+k*1.3),"174282",true)
			incident="Patrulla preventiva"
			if crime>=45:
				incident="Denuncia de asalto · Policía en el lugar"
				person(point+normal*2.1+dir*6,"b45a29")
				if crime>=60:
					incident="Asistencia médica tras un asalto"
					emergency(point-dir*6,true)
					var patient=person(point-dir*3.5+normal*2,"af8552")
					patient.rotation.z=PI/2
					patient.position.y=.52
					person(point-dir*3+normal*2.9,"26a69b")
					if crime>=75 and (city.q+j)%4==0:
						incident="Incidente fatal · Zona acordonada"
						scene.box(point-dir*3.5+normal*2+Vector3.UP*.46,Vector3(2.3,.4,1),"e7e5df")
						scene.oriented(point-dir*3+normal*3.45+Vector3.UP*1.1,Vector3(6,.16,.08),"ffbd24",atan2(-dir.z,dir.x))
			if stress>61:
				for i in range(1+int((stress-61)/18.0)):
					var camp=point+dir*(8+i*2.5)+normal*2.4
					scene.box(camp+Vector3.UP*.24,Vector3(1.8,.3,.88),"a77958")
					person(camp+normal*1.1,"817463")
					scene.box(camp+Vector3.UP*.52,Vector3(.74,.38,.8),"776f5d")
		for side in [-1,1]:
			var shift=normal*side*(segment[0]*.5+1)
			var walk_start=mid+shift-dir*minf(mid.distance_to(a),32)
			var walk_end=mid+shift+dir*minf(mid.distance_to(b),32)
			for k in range(3+int(city.growth[j]/24.0)):
				var cop=k==0 and count%3==0
				var node=person(walk_start,"174282" if cop else uniforms[rng.randi()%6],cop)
				people.append([node,walk_start,walk_end,rng.randf()*65])
			for k in range(int((neglect+crime*.32)/16.0)):
				var pos=mid+shift+dir*rng.randf_range(-7,7)
				scene.box(pos+Vector3.UP*.22,Vector3(.55,.48,.46),"34393a" if k%2 else "987052")
				scene.box(pos+Vector3(.52,.07,.21),Vector3(.3,.05,.24),"eee5cb")
		count+=1
		if count>=10: break

func update(t):
	for i in beacons.size(): beacons[i].visible=sin(t*9+i)>-.1
	for row in people:
		var d=maxf(.1,row[1].distance_to(row[2]))
		var step=t*1.38+row[3]
		row[0].position=row[1].lerp(row[2],pingpong(step,d)/d)+Vector3.UP*absf(sin(step*4))*.085
		row[0].rotation.y=atan2(row[2].x-row[1].x,row[2].z-row[1].z)+(PI if fmod(step,2*d)>d else 0)
