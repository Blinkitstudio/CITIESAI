extends SubViewport

var camera=Camera3D.new()
var sun=DirectionalLight3D.new()
var env=Environment.new()
var world=Node3D.new()
var parts={}
var cache={}
var rng=RandomNumberGenerator.new()
var material=ShaderMaterial.new()
var foliage=ShaderMaterial.new()
var key=""
var focus=Vector3.ZERO
var clouds=[]
var season=0
const WALL=["c3ab8c","b67e62","e1d8c8","a66b52","e2c6a4","b7babb","e7decd","8f9fa1"]

func _init():
	size=Vector2i(875,635)
	own_world_3d=true
	render_target_update_mode=SubViewport.UPDATE_ONCE
	msaa_3d=Viewport.MSAA_2X
	add_child(world)
	add_child(camera)
	camera.projection=Camera3D.PROJECTION_ORTHOGONAL
	camera.keep_aspect=Camera3D.KEEP_WIDTH
	camera.far=600
	add_child(sun)
	sun.rotation_degrees=Vector3(-46,-32,0)
	sun.shadow_enabled=true
	sun.directional_shadow_mode=DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.directional_shadow_max_distance=430
	sun.shadow_normal_bias=0.45
	env.background_mode=Environment.BG_COLOR
	env.background_color=Color("577f89")
	env.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR
	camera.environment=env
	material.shader=Shader.new()
	material.shader.code="""shader_type spatial;
uniform float night;
uniform float snow;
varying vec3 wp;
varying float up;
void vertex(){
 wp=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
 up=(MODEL_NORMAL_MATRIX*NORMAL).y;
}
void fragment(){
 vec3 c=COLOR.rgb;
 float grit=fract(sin(dot(floor(wp*5.),vec3(17.21,91.17,4.37)))*437.27);
 ALBEDO=c*(0.94+0.09*grit);
 if(COLOR.a<0.65){
  float on=step(0.38,fract(sin(dot(floor(wp*0.45),vec3(44.,7.,37.)))*57.));
  EMISSION=vec3(1.,0.64,0.26)*night*on;
 }else if(up>0.9 && COLOR.a>0.95){
  ALBEDO=mix(ALBEDO,vec3(0.84,0.87,0.9),snow*0.82);
 }
}"""
	foliage.shader=Shader.new()
	foliage.shader.code="""shader_type spatial;
uniform float clock;
void vertex(){
 vec3 w=MODEL_MATRIX[3].xyz;
 VERTEX.x+=sin(clock*1.7+w.x*.4+w.z*.3)*.045*(VERTEX.y+0.6);
}
void fragment(){ALBEDO=COLOR.rgb;}"""

func point(j):
	return Vector3((j%3-1)*46,0,(floori(j/3.0)-1)*46)

func screen(p):
	return camera.unproject_position(p)+Vector2(0,76)

func light(t,night,dusk):
	move_traffic(t)
	sun.light_energy=1.18-night*1.08
	sun.light_color=Color("fff0d6").lerp(Color("ff9c59"),dusk)
	env.ambient_light_color=Color("d9e4f3").lerp(Color("6485ba"),night)
	env.ambient_light_energy=0.62-night*0.16
	material.set_shader_parameter("night",night)
	foliage.set_shader_parameter("clock",t)
	render_target_update_mode=SubViewport.UPDATE_ONCE

func box(p,s,c,group="stone"):
	if not parts.has(group): parts[group]=[]
	parts[group].append([Transform3D(Basis.from_scale(s),p),Color(c)])

# Bake every facade, roof and window into one fixed mesh, shared by variant.
var vertices=PackedVector3Array()
var normals=PackedVector3Array()
var colors=PackedColorArray()
var indices=PackedInt32Array()
func solid(p,s,c):
	for axis in [Vector3.UP,Vector3.DOWN,Vector3.RIGHT,Vector3.BACK,Vector3.LEFT,Vector3.FORWARD]:
		var u=Vector3.RIGHT if axis.y else Vector3.UP
		var v=u.cross(axis)
		var start=vertices.size()
		for corner in [-u-v,u-v,u+v,-u+v]:
			vertices.append(p+(axis+corner)*s*0.5)
			normals.append(axis)
			colors.append(Color(c))
		for k in [0,1,2,0,2,3]: indices.append(start+k)

func building(floors,variant):
	var id=code+heritage+str(initial_boca)+str(floors*100+variant)
	if cache.has(id): return cache[id]
	vertices.clear()
	colors.clear()
	normals.clear()
	indices.clear()
	var h=floors*2.75
	var facade=WALL[variant%8]
	if code=="ny": facade=["934b38","6a4942","b8825f","b4aca3"][variant%4]
	if code=="mx": facade=["df9762","c96152","f5d37d","5daea9","dc7995"][variant%5]
	if code=="sp": facade=["ebe6d9","c8d1d2","d8cbb9"][variant%3]
	if code=="ba" and variant<8: facade=["eadcc4","e4cdb0","bd8e70","a36b53","c9bda8"][variant%5]
	if initial_boca: facade=["d94637","2887b1","e6af37","44965f"][variant%4]
	if variant==9:
		solid(Vector3(0,2.4,0),Vector3(13,4.8,10),"af755b")
		for a in [-4,0,4]:
			solid(Vector3(a,4.9,0),Vector3(3.85,.4,10.5),"a5a6a3")
			solid(Vector3(a,2,5.05),Vector3(3,3.8,.14),"505d63")
			solid(Vector3(a,4.25,5.08),Vector3(3,.46,.15),"ffd68b80")
		solid(Vector3(4.5,5,-3),Vector3(1.1,10,1.1),"965744")
		solid(Vector3(4.5,9,-3),Vector3(1.15,.7,1.15),"ecdecc")
		floors=0
		h=0.0
	if variant==8: facade="6e909f"
	var trim="e5dcc9" if variant%3 else "58616a"
	if variant>=21:
		var bus=variant==21
		var length=9.6 if bus else 4.3
		var tint={"ba":"48a4b2","sp":"e2543e","ny":"4180b4","mx":"b33154"}[code] if bus else ["b8553d","e6e2da","496378","e9ae35"][variant%4]
		solid(Vector3(0,.78,0),Vector3(length,1,2.2 if bus else 1.8),tint)
		solid(Vector3(0,1.65 if bus else 1.48,0),Vector3(length-.25 if bus else 2.5,1.28 if bus else .65,2 if bus else 1.62),"263d5180")
		solid(Vector3(0,2.36 if bus else 1.83,0),Vector3(length if bus else 2.55,.16,2.18 if bus else 1.66),"f0eee6" if bus else tint)
		for a in [-1,1]:
			solid(Vector3(length*.34*a,.45,0),Vector3(.74,.66,2.32 if bus else 1.93),"232d31")
		if bus:
			for a in range(-4,5): solid(Vector3(a,1.78,0),Vector3(.09,1.12,2.05),"edeedd")
	elif variant!=9:
		solid(Vector3(0,h/2,0),Vector3(10,h,9),facade)
		solid(Vector3(0,0.38,0),Vector3(10.2,0.76,9.2),"666365")
		solid(Vector3(0,h,0),Vector3(10.5,0.35,9.5),trim)
		solid(Vector3(0,h+0.2,0),Vector3(9.9,0.14,8.9),"656563")
		solid(Vector3(-2,h+0.85,-1),Vector3(3,1.4,3),facade)
		solid(Vector3(-2,h+1.6,-1),Vector3(3.3,0.16,3.3),trim)
		for a in [1,2]:
			solid(Vector3(2,h+0.53,a*2-3),Vector3(1.6,0.7,1.3),"b2b5ae")
	if floors>0 and variant!=9:
		if code=="ny":
			solid(Vector3(-2,h+2.8,-1),Vector3(2.5,2.7,2.5),"735346")
			solid(Vector3(-2,h+4.2,-1),Vector3(2.8,.28,2.8),"454449")
		if code=="mx":
			solid(Vector3(2,h+1.5,-1),Vector3(1.5,1.7,1.5),"292b31")
		if code=="ba":
			for x in [-4.85,4.85]: solid(Vector3(x,h*.5,4.54),Vector3(.35,h,.32),"eddec5")
			solid(Vector3(0,h+.38,4.5),Vector3(10.55,.32,.66),"efe6dc")
			solid(Vector3(0,2.5,5.15),Vector3(8.5,.24,1.55),["28594c","a34034","355476"][variant%3])
	if variant==10:
		for step in 6:
			solid(Vector3(0,h+.45+step*.4,0),Vector3(10.3,.46,9.5-step*1.55),"ab593d")
	if variant==11:
		solid(Vector3(0,1.24,4.61),Vector3(9.25,2.3,.1),"28475480")
		for bay in range(-4,5):
			solid(Vector3(bay,2.51,4.92),Vector3(.98,.33,1.05),"fbe7c6" if bay%2 else "aa3d29")
	if floors and heritage=="paris":
		for level in 5:
			solid(Vector3(0,h+.55+level*.44,0),Vector3(10.2-level*.64,.46,9.2-level*.64),"536173")
		for x in [-3,0,3]:
			solid(Vector3(x,h+1.1,4.2),Vector3(1.2,1.5,.5),"e7d7b7")
			solid(Vector3(x,h+1.1,4.48),Vector3(.8,1.1,.1),"31405080")
	if floors and heritage=="madrid":
		for level in 5:
			solid(Vector3(0,h+.42+level*.28,0),Vector3(10.5,.32,9.5-level*1.8),"b75f3f")
	for f in floors:
		var y=f*2.75+1.5
		for side in [0,1,2,3]:
			var out=[Vector3.BACK,Vector3.RIGHT,Vector3.FORWARD,Vector3.LEFT][side]
			if side==2: continue
			var across=Vector3.RIGHT if side%2==0 else Vector3.BACK
			var base=out*(4.52 if side%2==0 else 5.02)+Vector3.UP*y
			for n in 4:
				var at=base+across*((n-1.5)*2.23)
				var door=f==0 and n==1 and side==0
				var width=2.16 if variant==8 else (1.78 if variant%2 else 1.32)
				solid(at-Vector3.UP*(0.26 if door else 0.),across*width+out.abs()*.11+Vector3.UP*(2.52 if door else 1.58),"30475980")
				solid(at+Vector3.UP*0.89,across*(width+0.22)+out.abs()*.24+Vector3.UP*.15,trim)
			if heritage=="madrid" and side==0 and f>0:
				for x in [-3.34,-1.12,1.12,3.34]:
					solid(base+Vector3(x,-.56,.48),Vector3(1.7,.45,.09),"343335")
			if variant%3==1 or f==0:
				solid(base+Vector3.UP*1.14+out*.24,across*8.8+out.abs()*.63+Vector3.UP*.16,trim)
			if f>0 and (variant%3==2 or code=="sp" or (code=="ba" and side==0 and variant%2==0)):
				solid(base-Vector3.UP*0.88+out*.45,across*(8.7 if code=="sp" else 4.6)+out.abs()*1.1+Vector3.UP*.24,trim)
				solid(base-Vector3.UP*0.46+out*.94,across*(8.7 if code=="sp" else 4.6)+out.abs()*.12+Vector3.UP*.75,"596772")
	var arrays=[]
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX]=vertices
	arrays[Mesh.ARRAY_NORMAL]=normals
	arrays[Mesh.ARRAY_COLOR]=colors
	arrays[Mesh.ARRAY_INDEX]=indices
	var mesh=ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	mesh.surface_set_material(0,material)
	cache[id]=mesh
	return mesh

func tree(p):
	box(p+Vector3.UP*1.6,Vector3(.38,3.2,.38),"604831")
	var tint=Color(["477437","bf7329","829895","6a9b46"][season]).lightened(rng.randf_range(-.12,.14))
	for n in 3:
		box(p+Vector3(rng.randf_range(-1,1),3.1+n*.6,rng.randf_range(-.9,.9)),Vector3(3.2,3.6,3.2),tint,"tree")

var heritage=""
var initial_boca=false
var exits=[]
var places=[]
var scenes=[]
var code="ba"
var home=Vector3.ZERO
var traffic=[]

func oriented(pos,dimensions,tint,angle):
	box(pos,dimensions,tint)
	parts.stone[-1][0].basis=Basis(Vector3.UP,angle)*Basis.from_scale(dimensions)

func vehicle(a,b,bus,index):
	var node=Node3D.new()
	world.add_child(node)
	var body=MeshInstance3D.new()
	body.mesh=building(0,21 if bus else 22+index%4)
	node.add_child(body)
	traffic.append([node,a,b,bus,index])

func move_traffic(t):
	for trip in traffic:
		var a=trip[1]
		var b=trip[2]
		var d=a.direction_to(b)
		var l=a.distance_to(b)
		var phase=fposmod(t*(6 if trip[3] else 9)+trip[4]*19,l*2)
		if phase>l: d=-d
		trip[0].position=a.lerp(b,pingpong(phase,l)/l)+Vector3(-d.z,0,d.x)*1.5
		trip[0].rotation.y=atan2(-d.z,d.x)

func street_exits(j,roads,rotation):
	var candidates=[]
	var src=Vector2(places[j][1],places[j][2])
	for road in roads:
		var a=Vector2(road[1],road[2])
		var b=Vector2(road[3],road[4])
		if a.distance_to(b)<12: continue
		for end in [a,b]:
			var start=b if end==a else a
			var dir=start.direction_to(end)
			var near=Geometry2D.get_closest_point_to_segment(Vector2.ZERO,start,end)
			if near.length()>35 or end.dot(dir)<16: continue
			var anchor=near+dir*minf(38,near.distance_to(end))
			for k in places.size():
				if k==j: continue
				var delta=(Vector2(places[k][1],places[k][2])-src).rotated(-rotation)
				var similarity=dir.dot(delta.normalized())
				if similarity<0.74: continue
				var cost=delta.length()/1600.0+(1-similarity)*6.0+near.length()/34.0-road[0]*0.035
				candidates.append([cost,k,anchor,dir])
	candidates.sort_custom(func(a,b): return a[0]<b[0])
	var result=[]
	for item in candidates:
		var valid=true
		for other in result:
			if other[1]==item[1] or other[3].dot(item[3])>0.45: valid=false
		if valid: result.append(item)
		if result.size()==3: break
	return result

func rebuild(city,selected,zoom):
	var new_key=str([code,selected,city.q,city.jobs,city.projects,city.uses,city.expansion,city.built])
	if key==new_key: return
	key=new_key
	season=(mini(city.q,15)+(2 if code in ["ny","mx"] else 0))%4
	material.set_shader_parameter("snow",0.48 if season==2 and code=="ny" else 0.0)
	for child in world.get_children():
		world.remove_child(child)
		child.queue_free()
	parts.clear()
	clouds.clear()
	traffic.clear()
	var j=selected
	var central=code=="ba" and j==31
	camera.size=149 if central else 114
	focus=Vector3(0,16 if central else 6,0)
	home=focus+Vector3(142,166,187)
	camera.position=home
	camera.look_at(focus)
	box(Vector3(0,-.55,0),Vector3(560,1,560),"839066")
	var roads=scenes[j][0]
	exits=street_exits(j,roads,scenes[j][2])
	var lots=scenes[j][1]
	var joins={}
	for segment in roads:
		var w=segment[0]
		var a=Vector3(segment[1],0,segment[2])
		var b=Vector3(segment[3],0,segment[4])
		var direction=a.direction_to(b)
		for tip in [a,b]:
			joins[tip]=maxf(joins.get(tip,0.0),w)
		if maxf(absf(a.x),absf(a.z))>=165: a-=direction*110
		if maxf(absf(b.x),absf(b.z))>=165: b+=direction*110
		var length=a.distance_to(b)
		var angle=atan2(-direction.z,direction.x)
		var mid=(a+b)*.5
		oriented(mid,Vector3(length+3,.14,w+4),"bfb8a9",angle)
		oriented(mid+Vector3.UP*.09,Vector3(length+1,.07,w),"414851d0",angle)
		if length>15:
			for k in range(3,int(length-2),6):
				oriented(a+direction*k+Vector3.UP*.15,Vector3(2.6,.024,.15),"ebe1bdd0",angle)
		if length>38 and traffic.size()<25 and (not central or Geometry3D.get_closest_point_to_segment(Vector3.ZERO,a,b).length()>16):
			vehicle(a,b,traffic.size()%4==0,traffic.size())
			if length>95 and traffic.size()<25: vehicle(b,a,false,traffic.size())
	# Rounded tarmac joins close the wedges at bends and skew intersections.
	for tip in joins:
		var width=joins[tip]
		box(tip+Vector3.UP*.094,Vector3(width,.075,width),"414851d0","junction")
	if central:
		box(Vector3(0,.23,0),Vector3(13,.3,12),"d2cebe")
		box(Vector3(0,.76,0),Vector3(10,1,10),"f2eee2")
		for k in 32:
			var w=6.2-k*.08
			box(Vector3(0,2+k*1.85,0),Vector3(w,1.88,w),"f9f2de")
		for k in 8:
			var w=3.7-k*.45
			box(Vector3(0,60.7+k*.65,0),Vector3(w,.68,w),"ece4d1")
		for direction in [-1,1]:
			var x=direction*4.5
			var road=Vector3(x,.17,direction*102)
			oriented(road,Vector3(7,.14,178),"874939d0",0)
			oriented(road+Vector3(3.4,.1,0),Vector3(.2,.06,178),"fbdd82d0",0)
			for z in [42,82]:
				box(Vector3(x+direction*4,1.65,direction*z),Vector3(.32,3.2,.32),"343b45")
				box(Vector3(x+direction*4,3.25,direction*z),Vector3(2.8,.25,12),"47798a")
			vehicle(road-Vector3(0,0,83),road+Vector3(0,0,83),true,30+direction)
		for a in [-1,1]:
			for b in [-1,1]:
				for k in 7: tree(Vector3(a*12,0,b*(30+8*k)))
	var w=city.built[j]
	heritage="paris" if code=="ba" and j in [27,28] else ("madrid" if code=="ba" and j in [16,32] else "")
	if code=="ba" and j==5: initial_boca=true
	else: initial_boca=false
	var initial_density=[54,55,67,32,78,42,33,51,25][j%9]
	for n in lots.size():
		var parcel=lots[n]
		var base=Vector3(parcel[0],0,parcel[1])
		var angle=parcel[2]
		rng.seed=163+j*1000+n
		var group_index=floori(n/3.0)
		var completed=city.acquisitions.get(j,[])
		var pending=city.projects.has(j) and group_index==completed.size()
		var sector=completed[group_index] if group_index<completed.size() else -1
		if pending: sector=city.projects[j][0]
		var merged=sector==2
		if merged and n%3!=1: continue
		if n%3!=1: sector=-1
		var size_x=31.8 if merged else 10.6
		oriented(base,Vector3(size_x,.31,11.4),"bcb5a6" if city.health[j]>40 else "998066",angle)
		var floors=clampi(int(initial_density/17.0)+rng.randi_range(-1,3),1,7)
		if code=="ny": floors+=3+n%4
		if code=="sp" and n%3==1: floors+=5
		if code=="mx": floors=maxi(1,floors-1)
		if central: floors+=2
		if initial_boca: floors=1+n%3
		if n==6 and w[3]: floors=2
		var public_work=n==6 and city.jobs.has(j) and city.jobs[j][0] in [1,2,3]
		if public_work or (pending and n%3==1):
			var job=city.jobs[j] if public_work else city.projects[j]
			var levels=1+((city.TIME[job[0]] if public_work else 2)-job[1])*2
			for floor_index in levels:
				oriented(base+Vector3.UP*(floor_index*2.7+0.45),Vector3(size_x-.4,.35,9.6),"ada79a",angle)
			for a in [-4,0,4]:
				for b in [-4,4]:
					box(base+Vector3(a,levels*1.35,b),Vector3(.44,levels*2.7,.44),"9f9184")
			box(base+Vector3(6,9,0),Vector3(.8,18,.8),"efaa21")
			box(base+Vector3(0,17,0),Vector3(19,.72,.8),"ffbd29")
			box(base+Vector3(-6,13,0),Vector3(.12,8,.12),"34363b")
			clouds.append([base+Vector3(3,1,1),true])
		elif (n==7 and w[1]) or (n>10 and n%29==0):
			box(base+Vector3.UP*.24,Vector3(7,.1,6),"58a5add0")
			for a in [-3,3]:
				for b in [-3,3]: tree(base+Vector3(a,0,b))
		else:
			var variant=(j*5+n*3)%8
			if n==6 and w[3]: variant=3
			if n==8 and w[4]: variant=7
			if sector>=0:
				variant=[2,8,9][sector]
				floors=mini(8,floors+city.expansion[j])
			elif n>8 and n%7==0 and not central and code!="ny":
				floors=1
				variant=10
			elif floors>=2 and n%3==0: variant=11
			var block=MeshInstance3D.new()
			block.mesh=building(floors,variant)
			world.add_child(block)
			block.rotation.y=angle
			if merged: block.scale.x=2.36
			block.position=base+Vector3.UP*.22
			if variant==9:
				clouds.append([base+block.basis*Vector3(4.5,10,-3),false])
			elif n==0 and season==2:
				var chimney=base+Vector3(3,floors*2.75+1.4,2)
				box(chimney,Vector3(.85,2.4,.85),"905e4f")
				clouds.append([chimney+Vector3.UP*1.2,false])
		if n%4==1: tree(base+Vector3(4.6,0,5.4).rotated(Vector3.UP,angle))
		if w[0]: oriented(base+Vector3(0,.23,5.3).rotated(Vector3.UP,angle),Vector3(10,.07,.65),"d2cfc4",angle)
	for group in parts:
		var mm=MultiMesh.new()
		mm.transform_format=MultiMesh.TRANSFORM_3D
		mm.use_colors=true
		if group=="junction":
			var disc=CylinderMesh.new()
			disc.radial_segments=12
			disc.rings=0
			disc.height=1
			disc.top_radius=.5
			disc.bottom_radius=.5
			disc.material=material
			mm.mesh=disc
		elif group=="tree":
			var ball=SphereMesh.new()
			ball.radial_segments=7
			ball.rings=4
			ball.height=1
			ball.material=foliage
			mm.mesh=ball
		else:
			mm.mesh=BoxMesh.new()
			mm.mesh.material=material
		mm.instance_count=parts[group].size()
		for k in mm.instance_count:
			mm.set_instance_transform(k,parts[group][k][0])
			mm.set_instance_color(k,parts[group][k][1])
		var batch=MultiMeshInstance3D.new()
		batch.multimesh=mm
		world.add_child(batch)
	parts.clear()
