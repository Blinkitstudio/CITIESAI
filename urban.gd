extends SubViewport

const Corner=preload("res://esquina.gd")
var atmosphere_map=preload("res://atmosfera.gd").new()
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
	msaa_3d=Viewport.MSAA_4X
	add_child(world)
	add_child(camera)
	camera.projection=Camera3D.PROJECTION_ORTHOGONAL
	camera.keep_aspect=Camera3D.KEEP_WIDTH
	camera.far=1800
	add_child(sun)
	sun.rotation_degrees=Vector3(-48,-40,0)
	sun.shadow_enabled=true
	sun.directional_shadow_mode=DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.directional_shadow_max_distance=1320
	sun.shadow_normal_bias=.32
	sun.shadow_blur=1.3
	env.background_mode=Environment.BG_COLOR
	env.background_color=Color("577f89")
	env.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR
	camera.environment=env
	material.shader=preload("res://ciudad.gdshader")
	foliage.shader=Shader.new()
	foliage.shader.code="""shader_type spatial;
uniform float clock;
void vertex(){
 vec3 w=MODEL_MATRIX[3].xyz;
 VERTEX.x+=sin(clock*1.7+w.x*.4+w.z*.3)*.045*(VERTEX.y+0.6);
}
void fragment(){
	float lightness=smoothstep(-.45,.4,NORMAL.y);
	ALBEDO=COLOR.rgb*mix(vec3(.58,.69,.70),vec3(1.11,1.09,.87),lightness);
	ROUGHNESS=.94;
}"""

func point(j):
	return Vector3((j%3-1)*46,0,(floori(j/3.0)-1)*46)

func screen(p):
	return camera.unproject_position(p)+Vector2(0,76)

func light(t,night,dusk):
	update_blocks()
	life.update(t)
	animate_sites(t)
	move_traffic(t)
	sun.light_energy=.73-night*.64
	sun.light_color=Color("ffe2bb").lerp(Color("ff9c59"),dusk)
	env.ambient_light_color=Color("e1ecff").lerp(Color("6d91cd"),night)
	env.ambient_light_energy=.52-night*.16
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
		for side in [-1,1]:
			solid(Vector3(length*.5,.85,.64*side),Vector3(.12,.21,.4),"ffecb4b0")
			solid(Vector3(-length*.5,.85,.64*side),Vector3(.12,.23,.35),"fd4735b0")
			if not bus:
				solid(Vector3(.16,1.42,side*.826),Vector3(.13,.75,.08),tint)
				for x in [-1.43,1.43]:
					solid(Vector3(x,.45,side*.988),Vector3(.38,.41,.09),"a6aaa9")
		if bus:
			for side in [-1,1]:
				solid(Vector3(0,.94,side*1.12),Vector3(9.42,.2,.08),"f6edce")
				for x in [-3.7,1.8]:
					solid(Vector3(x,1.28,side*1.14),Vector3(1.18,1.79,.075),"23333d")
					solid(Vector3(x,1.28,side*1.19),Vector3(.07,1.79,.04),"8aa7b1")
				for x in [-3.2,3.2]:
					for k in 8:
						var a=k*PI/4
						solid(Vector3(x+cos(a)*.28,.52+sin(a)*.28,side*1.2),Vector3(.31,.31,.09),"192429")
					solid(Vector3(x,.52,side*1.27),Vector3(.32,.32,.08),"b5bec1")
			for a in range(-4,5): solid(Vector3(a,1.78,0),Vector3(.09,1.12,2.05),"edeedd")
	elif variant!=9:
		solid(Vector3(0,h/2,0),Vector3(10,h,9),facade)
		solid(Vector3(0,0.38,0),Vector3(10.2,0.76,9.2),"666365")
		solid(Vector3(0,h,0),Vector3(10.5,0.35,9.5),trim)
		solid(Vector3(0,h+0.2,0),Vector3(9.9,0.14,8.9),"656563")
		solid(Vector3(-2,h+0.85,-1),Vector3(3,1.4,3),facade)
		solid(Vector3(-2,h+1.6,-1),Vector3(3.3,0.16,3.3),trim)
		for side in [-1,1]:
			solid(Vector3(0,h+.43,side*4.34),Vector3(10,.4,.19),trim)
			solid(Vector3(side*4.91,h+.43,0),Vector3(.19,.4,8.8),trim)
		if variant%3==0:
			solid(Vector3(1.7,h+.38,1.1),Vector3(4.3,.26,2.4),"516344")
			for i in 3: solid(Vector3(.2+i*1.38,h+.75,1.1),Vector3(.95,.55,1.2),"60925b")
		elif variant%3==1:
			for i in 3:
				solid(Vector3(2,h+.53,i*1.3-1.5),Vector3(3.1,.22,1.18),"3d6078")
		else:
			for a in [1,2]:
				solid(Vector3(2,h+0.53,a*2-3),Vector3(1.6,0.7,1.3),"b2b5ae")
				solid(Vector3(2,h+.91,a*2-3),Vector3(1.13,.06,.82),"555b5c")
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
			if side==2 and code!="ba": continue
			var across=Vector3.RIGHT if side%2==0 else Vector3.BACK
			var base=out*(4.52 if side%2==0 else 5.02)+Vector3.UP*y
			for n in 4:
				var at=base+across*((n-1.5)*2.23)
				var door=f==0 and n==1 and side==0
				var width=2.16 if variant==8 else (1.78 if variant%2 else 1.32)
				solid(at-Vector3.UP*(0.26 if door else 0.),across*width+out.abs()*.11+Vector3.UP*(2.52 if door else 1.58),"30475980")
				solid(at+Vector3.UP*0.89,across*(width+0.22)+out.abs()*.24+Vector3.UP*.15,trim)
			if side in [0,1] and f>0 and variant%3==2:
				solid(base+out*.83-Vector3.UP*.22,across*4.65+out.abs()*.08+Vector3.UP*.06,"253844")
				for rail in [-2.,-1.,0.,1.,2.]:
					solid(base+out*.84+across*rail-Vector3.UP*.51,Vector3(.055,.62,.055),"334249")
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
	atmosphere_map.stamp(p,4.1,0,175)
	var seed_value=absf(sin(p.x*6.7+p.z*1.761))
	var height=3.1+seed_value*1.75
	box(p+Vector3.UP*height*.43,Vector3(.31,height*.86,.31),"594332")
	var tint=Color(["408551","c47737","597c74","57a056"][season]).lightened(rng.randf_range(-.16,.13))
	for n in 5:
		var angle=n*2.4+seed_value
		var r=1.25 if n<4 else .1
		var offset=Vector3(cos(angle)*r,height+n*.42,sin(angle)*r)
		var w=2.45+seed_value*.85
		box(p+offset,Vector3(w,2.8+seed_value,w),tint.lightened(.045*n),"tree")

func street_lamp(p,facing):
	box(p+Vector3.UP*2.65,Vector3(.14,5.3,.14),"28373b")
	box(p+Vector3.UP*.49,Vector3(.29,1,.29),"273239")
	var tip=p+facing*1.3
	oriented(p+facing*.65+Vector3.UP*5.2,Vector3(1.5,.13,.15),"34424b",atan2(-facing.z,facing.x))
	box(tip+Vector3.UP*5.14,Vector3(.66,.24,.62),"ffe3a5b0")
	atmosphere_map.stamp(tip,9,1,215)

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

# Orient the bevel toward the two street fronts of the parcel.
func corner_yaw(base,angle,roads):
	var sides=[]
	for road in roads:
		var a=Vector3(road[1],0,road[2])
		var b=Vector3(road[3],0,road[4])
		var delta=Geometry3D.get_closest_point_to_segment(base,a,b)-base
		if delta.length()>road[0]*.5+13: continue
		var normal=delta.normalized().rotated(Vector3.UP,-angle)
		if absf(normal.x)>.84: sides.append(0 if normal.x>0 else 2)
		if absf(normal.z)>.84: sides.append(1 if normal.z>0 else 3)
	for k in 4:
		if k in sides and (k+1)%4 in sides: return angle-k*PI*.5
	return null

func corner_mesh(floors,classic):
	var id="ochava-"+str(classic)+"-"+str(floors)
	if not cache.has(id): cache[id]=Corner.new().make(floors,classic,material)
	return cache[id]

func stop_platform(side,z):
	var p=Vector3(side*9.5,0,z)
	var sign=Label3D.new()
	sign.text="METROBUS   /   9 DE JULIO"
	sign.font_size=44
	sign.pixel_size=.009
	sign.modulate=Color("fff3bb")
	sign.outline_size=6
	sign.position=p+Vector3(-side*1.94,3.5,0)
	sign.rotation.y=-side*PI/2
	world.add_child(sign)
	box(p+Vector3(-side*1.86,3.5,0),Vector3(.12,.73,6.4),"20323b")
	box(p+Vector3.UP*.27,Vector3(3.4,.55,18),"b9b8af")
	box(p+Vector3(-side*1.44,.58,0),Vector3(.26,.1,18),"efbf33")
	for x in [-1.22,1.22]:
		for offset in [-6,0,6]:
			box(p+Vector3(x,2.1,offset),Vector3(.14,3.2,.16),"37494e")
	for k in range(-3,4):
		box(p+Vector3(0,3.86,k*1.83),Vector3(3.65,.14,1.78),"789ca0")
	for x in [-1.84,1.84]:
		box(p+Vector3(x,3.7,0),Vector3(.12,.45,13.1),"f5bd1c")
	box(p+Vector3(side*1.25,1.69,0),Vector3(.09,2.12,11.8),"71a4af")
	box(p+Vector3(.44*side,1,0),Vector3(.65,.24,5),"37444d")
	for end in [-1,1]:
		box(p+Vector3(0,3.5,end*6.61),Vector3(3.7,.68,.12),"192e36")
		for mark in range(-2,3):
			box(p+Vector3(mark*.49,3.5,end*6.69),Vector3(.34,.2,.06),"f9df91")
		for k in 4:
			box(p+Vector3(0,.41-k*.11,end*(9.25+k*.5)),Vector3(3.25,.22,.55),"c1baa7")

func vehicle(a,b,bus,index,rapid=false):
	var node=Node3D.new()
	world.add_child(node)
	var body=MeshInstance3D.new()
	body.mesh=building(0,21 if bus else 22+index%4)
	node.add_child(body)
	traffic.append([node,a,b,bus,index,rapid])

func move_traffic(t):
	for trip in traffic:
		var a=trip[1]
		var b=trip[2]
		var d=a.direction_to(b)
		var l=a.distance_to(b)
		var phase=fposmod(t*(6 if trip[3] else 9)+trip[4]*19,l*2)
		if trip[5]:
			var cycle=fposmod(t+(trip[4]-31)*3.8,28.0)
			var path=[0.,24.,24.,64.,64.,l]
			var times=[0.,3.,6.,11.,14.,28.]
			for k in 5:
				if cycle<=times[k+1]:
					phase=lerpf(path[k],path[k+1],smoothstep(times[k],times[k+1],cycle))
					break
			trip[0].position=a+d*phase
			trip[0].rotation.y=atan2(-d.z,d.x)
			continue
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
	property_nodes.clear()
	rings.clear()
	outskirts.clear()
	outer_lots.clear()
	sites.clear()
	road_project.clear()
	var j=selected
	current=j
	var central=code=="ba" and j==31
	camera.size=149 if central else 114
	focus=Vector3(0,16 if central else 6,0)
	home=focus+Vector3(142,166,187)*3
	default_home=home
	default_size=camera.size
	camera.position=home
	camera.look_at(focus)
	box(Vector3(0,-.55,0),Vector3(2100,1,2100),"839066")
	var roads=scenes[j][0]
	exits=street_exits(j,roads,scenes[j][2])
	var lots=scenes[j][1]
	atmosphere_map.begin()
	district_grid()
	park.prepare(self,j,lots)
	park.park()
	life.populate(self,city,j,roads)
	var joins={}
	for segment in roads:
		var w=segment[0]
		var a=Vector3(segment[1],0,segment[2])
		var b=Vector3(segment[3],0,segment[4])
		var direction=a.direction_to(b)
		for tip in [a,b]:
			joins[tip]=maxf(joins.get(tip,0.0),w)
		if maxf(absf(a.x),absf(a.z))>=165: a=a*160/maxf(absf(a.x),absf(a.z))
		if maxf(absf(b.x),absf(b.z))>=165: b=b*160/maxf(absf(b.x),absf(b.z))
		var length=a.distance_to(b)
		var angle=atan2(-direction.z,direction.x)
		var mid=(a+b)*.5
		oriented(mid,Vector3(length+3,.14,w+4),"bfb8a9",angle)
		oriented(mid+Vector3.UP*.09,Vector3(length+1,.07,w),"414851d0",angle)
		if length>22 and mid.length()<185:
			var side=Vector3(-direction.z,0,direction.x)
			for k in range(10,int(length-6),21):
				var center=a+direction*k
				var sign_side=1 if k%2 else -1
				street_lamp(center+side*sign_side*(w*.5+1.35),-side*sign_side)
				if k%3==1 and center.length()>21:
					tree(center-side*sign_side*(w*.5+1.6))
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
		for x in [-24,24]:
			for z in [-69,0,69]:
				for side in [-1,1]:
					for stripe in range(-3,4):
						box(Vector3(x+stripe*.89,.188,z+side*6.6),Vector3(.5,.035,2.25),"e3ded0d0")
					var pole=Vector3(x+side*4.45,0,z+side*5.65)
					box(pole+Vector3.UP*1.9,Vector3(.14,3.8,.14),"31383d")
					box(pole+Vector3.UP*3.68,Vector3(.46,1.18,.46),"25292b")
					box(pole+Vector3(0,3.37,.26),Vector3(.27,.24,.1),"51e399b0")
		for side in [-1,1]:
			for i in range(4,150,5):
				if i<20: continue
				var center=Vector3(side*13.3,0,side*i)
				box(center+Vector3.UP*.34,Vector3(1.35,.64,4.65),"477b47")
				if i%3==0: street_lamp(center+Vector3(side*3.5,0,0),Vector3(side,0,0))
			for i in range(4,150,4):
				if i<20: continue
				var center=Vector3(-side*8,0,side*i)
				if i%3: tree(center)
				else: street_lamp(center,Vector3(side,0,0))
		for x in [-4,4]:
			for z in [-4,4]: atmosphere_map.stamp(Vector3(x,0,z),9,1,245)
		box(Vector3(0,.23,0),Vector3(13,.3,12),"d2cebe")
		for i in 4:
			box(Vector3(0,.48+i*.24,0),Vector3(11.8-i*1.02,.26,11.8-i*1.02),"ddd7c3")
		box(Vector3(0,2.42,3.13),Vector3(1.48,2.32,.29),"50483e")
		var monument=MeshInstance3D.new()
		if not cache.has("obelisco"):
			begin_mesh()
			for section in [[1.22,60.4,3.1,1.85],[60.4,65.7,1.85,.01]]:
				var start=vertices.size()
				solid(Vector3.UP*(section[0]+section[1])*.5,Vector3(2,section[1]-section[0],2),"ede4d3bf")
				for i in range(start,vertices.size()):
					var radius=section[3] if vertices[i].y>section[0]+.1 else section[2]
					vertices[i]*=Vector3(radius,1,radius)
					if normals[i].y==0:
						normals[i]=(normals[i]+Vector3.UP*(section[2]-section[3])/(section[1]-section[0])).normalized()
			finish_mesh("obelisco")
		monument.mesh=cache["obelisco"]
		world.add_child(monument)
		for sign_side in [-1,1]:
			box(Vector3(sign_side*1.89,58.7,0),Vector3(.16,1.4,.9),"263039")
			box(Vector3(0,58.7,sign_side*1.89),Vector3(.9,1.4,.16),"263039")
		for direction in [-1,1]:
			var x=direction*4.5
			var road=Vector3(x,.17,direction*102)
			oriented(road,Vector3(7,.14,178),"874939d0",0)
			oriented(road+Vector3(3.4,.1,0),Vector3(.2,.06,178),"fbdd82d0",0)
			for z in [43,83]: stop_platform(direction,z*direction)
			for offset in [0,3]:
				vehicle(Vector3(direction*6,.15,direction*19),Vector3(direction*6,.15,direction*185),true,30+direction+offset,true)
			for k in 10:
				var lamp=Vector3(direction*15,0,direction*(24+10*k))
				tree(lamp)
				box(lamp+Vector3(1,2.5,0),Vector3(.13,5,.13),"465355")
				box(lamp+Vector3(1,5,0),Vector3(.65,.23,.65),"ffebad80")
			for k in 8:
				box(Vector3(direction*(2+k*1.28),.27,direction*16),Vector3(.59,.04,2.4),"e9e5dbd0")
	if city.jobs.has(j) and city.jobs[j][0] in [0,5]:
		for segment in roads:
			if Vector2(segment[1],segment[2]).distance_to(Vector2(segment[3],segment[4]))>28:
				pave(segment,city.jobs[j],city.TIME[city.jobs[j][0]])
				break
	var w=city.built[j]
	heritage="paris" if code=="ba" and j in [27,28] else ("madrid" if code=="ba" and j in [16,32] else "")
	if code=="ba" and j==5: initial_boca=true
	else: initial_boca=false
	var initial_density=[54,55,67,32,78,42,33,51,25][j%9]
	for n in lots.size():
		if n in park.lots: continue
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
			var duration=city.TIME[job[0]] if public_work else 2
			add_site(base,angle,size_x,duration,job[1],2 if merged else floors+1,public_work)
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
			atmosphere_map.stamp(base,10,0,222)
			var block=MeshInstance3D.new()
			var yaw=corner_yaw(base,angle,roads) if sector<0 and n!=6 and n!=8 else null
			if central and n==2: yaw=PI*.5
			var classic=code=="ba" and j in [16,27,28,31,32] and sector<0
			if yaw!=null:
				block.mesh=corner_mesh(clampi(floors,3,5) if classic else clampi(floors,1,4),classic)
				block.rotation.y=angle if yaw==null else yaw
				block.name=("EsquinaFrancesa" if classic else "Ochava")+str(n)
			else:
				block.mesh=building(floors,variant)
				block.rotation.y=angle
			world.add_child(block)
			if merged: block.scale.x=2.36
			block.position=base+Vector3.UP*.22
			var corner=yaw!=null
			var school=n==6 and w[3]==1
			var shop="" if sector>=0 or school else book.shop(code,j,n,variant,corner)
			if shop!="": signage(block,shop,corner)
			var actual=clampi(floors,3,5)+1 if corner and classic else (clampi(floors,1,4)+1 if corner else floors)
			register(n,block.transform,block.mesh.get_aabb(),actual,variant,sector,shop,corner,school)
			if variant==9:
				clouds.append([base+block.basis*Vector3(4.5,10,-3),false])
			elif n==0 and season==2:
				var chimney=base+Vector3(3,floors*2.75+1.4,2)
				box(chimney,Vector3(.85,2.4,.85),"905e4f")
				clouds.append([chimney+Vector3.UP*1.2,false])
		if n%4==1: tree(base+Vector3(4.6,0,5.4).rotated(Vector3.UP,angle))
		if w[0]: oriented(base+Vector3(0,.23,5.3).rotated(Vector3.UP,angle),Vector3(10,.07,.65),"d2cfc4",angle)
	atmosphere_map.upload(material)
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
		elif group=="tree" or group=="petal":
			var ball=SphereMesh.new()
			ball.radial_segments=7
			ball.rings=4
			ball.height=1
			ball.material=foliage if group=="tree" else material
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

func inspect_site(id):
	if id==0:
		camera.position=default_home
		home=default_home
		camera.size=default_size
		camera.look_at(focus)
		return
	var target=Vector3(0,16,0)
	var offset=Vector3(142,166,187)
	camera.size=149
	if id==1:
		target=Vector3(-37.75,9.5,12.35)
		offset=Vector3(148,100,-146)
		camera.size=43
	elif id==2:
		target=Vector3(6,2,43)
		offset=Vector3(-114,96,108)
		camera.size=41
	if id==3:
		target=park.center+Vector3.UP*park.height*.6
		camera.size=54+park.height
		offset=Vector3(115,181,115)
	if id==4:
		target=life.point+Vector3.UP*1.3
		camera.size=30
		offset=Vector3(22,189,110)
	if id==5 and sites:
		target=sites[0][0].position+Vector3.UP*6
		camera.size=49
		offset=Vector3(95,190,90)
	if id==5 and road_project:
		target=road_project[0].position+road_project[0].basis.x*road_project[5]*.5
		camera.size=54
		offset=Vector3(105,220,112)
	home=target+offset*3
	camera.position=home
	camera.look_at(target)
var book=preload("res://property_book.gd").new()
var park=preload("res://parks.gd").new()
var life=preload("res://streets.gd").new()
var current=0
var property_nodes={}
var rings={}
var outskirts={}
var outer_lots={}
var active_city
var default_home=Vector3.ZERO
var default_size=0.0

func begin_mesh():
	vertices.clear()
	colors.clear()
	normals.clear()
	indices.clear()

func finish_mesh(id):
	var data=[]
	data.resize(Mesh.ARRAY_MAX)
	data[Mesh.ARRAY_VERTEX]=vertices
	data[Mesh.ARRAY_NORMAL]=normals
	data[Mesh.ARRAY_COLOR]=colors
	data[Mesh.ARRAY_INDEX]=indices
	var mesh=ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,data)
	mesh.surface_set_material(0,material)
	cache[id]=mesh
	return mesh

func person_mesh(tint,cop):
	var id="walker"+tint
	if cache.has(id): return cache[id]
	begin_mesh()
	for a in [-1,1]:
		solid(Vector3(a*.127,.37,.065*a),Vector3(.19,.74,.24),"28313d")
		solid(Vector3(a*.3,1.03,0),Vector3(.13,.55,.17),tint)
	solid(Vector3(0,1,0),Vector3(.47,.66,.32),tint)
	solid(Vector3(0,1.54,0),Vector3(.34,.39,.35),"c48d68")
	solid(Vector3(0,1.73,0),Vector3(.39,.12,.46),"132e4e" if cop else "483c36")
	if cop: solid(Vector3(0,1.2,0),Vector3(.51,.12,.35),"f8e06b")
	return finish_mesh(id)

func responder_mesh(medical):
	var id="response"+str(medical)
	if cache.has(id): return cache[id]
	begin_mesh()
	solid(Vector3(0,.75,0),Vector3(4.8,.95,2.14),"f7faf6")
	solid(Vector3(0,1.44,0),Vector3(3.36,.61,1.93),"293b51")
	solid(Vector3(0,1.81,0),Vector3(3.5,.19,2.04),"eef5f6")
	solid(Vector3(0,1,0),Vector3(4.83,.53,2.22),"f0ede7" if medical else "124791")
	for a in [-1,1]:
		solid(Vector3(1.47*a,.4,0),Vector3(.81,.69,2.32),"20282c")
		solid(Vector3(1.47*a,.4,0),Vector3(.38,.36,2.36),"9fabb0")
	if medical:
		solid(Vector3(0,1.44,.98),Vector3(.58,.14,.04),"ec4242")
		solid(Vector3(0,1.44,.98),Vector3(.14,.58,.04),"ec4242")
	return finish_mesh(id)

func signage(block,shop,corner):
	var pizza=shop=="Pizzería La Esquina"
	var sign=Label3D.new()
	sign.text="PIZZERÍA   LA ESQUINA" if pizza else shop.to_upper()
	sign.font_size=56
	sign.pixel_size=.0084
	sign.outline_size=5
	sign.modulate=Color("fff0c3")
	var front=Vector3(-1.24,2.18,5.38) if corner else Vector3(0,2.06,4.83)
	sign.position=front
	block.add_child(sign)
	if pizza and corner:
		var diagonal=Label3D.new()
		diagonal.text="PIZZA"
		diagonal.font_size=76
		diagonal.outline_size=9
		diagonal.pixel_size=.011
		diagonal.position=Vector3(4.03,2.09,4.03)
		diagonal.rotation.y=PI/4
		diagonal.modulate=Color("ffe5a7")
		block.add_child(diagonal)
	var id="shop"+str(pizza)
	var display=MeshInstance3D.new()
	if not cache.has(id):
		begin_mesh()
		solid(Vector3(0,0,-.11),Vector3(6.35,.72,.16),"792e23" if pizza else "24534e")
		for i in 15:
			solid(Vector3((i-7)*.42,.52,.14),Vector3(.42,.27,1.3),"f0d9ab" if i%2==0 else ("b53327" if pizza else "227057"))
		if pizza:
			for side in [-1,1]:
				solid(Vector3(side*1.67,-1.35,.71),Vector3(.13,1.32,.13),"392928")
				solid(Vector3(side*1.67,-.87,.71),Vector3(.94,.09,.86),"c48754")
				for x in [-1,1]:
					solid(Vector3(side*1.67+.73*x,-1.38,.71),Vector3(.44,.72,.42),"732b23")
		finish_mesh(id)
	display.mesh=cache[id]
	display.position=front
	block.add_child(display)

func pick_building(pos):
	var eye=camera.project_ray_origin(pos)
	var dir=camera.project_ray_normal(pos)
	var best=INF
	var id=-1
	for k in property_nodes:
		var entry=property_nodes[k]
		var inv=entry.transform.affine_inverse()
		var p=entry.bounds.intersects_ray(inv*eye,inv.basis*dir)
		if p==null: continue
		var dist=eye.distance_to(entry.transform*p)
		if dist<best:
			best=dist
			id=k
	return id

func register(id,transform,bounds,floors,variant,sector,shop,corner,school):
	property_nodes[id]={"id":id,"transform":transform,"bounds":bounds,"floors":floors,"variant":variant,"sector":sector,"shop":shop,"corner":corner,"public_use":school}

func district_grid():
	# The compact core is joined to a continuous lattice of outer streets.
	for side in [-1,1]:
		for k in 14:
			var r=side*(160+64*k)
			for s in [0,1]:
				var p=Vector3(r,0,0) if s==0 else Vector3(0,0,r)
				var size=Vector3(8,.18,2024) if s==0 else Vector3(2024,.18,8)
				box(p,size+Vector3(4,-.08,4),"bcb8a7")
				box(p+Vector3.UP*.04,size,"434a50d0")
		for k in [-96,-32,32,96]:
			for s in [0,1]:
				var p=Vector3(k,0,side*584) if s==0 else Vector3(side*584,0,k)
				var size=Vector3(8,.18,848) if s==0 else Vector3(848,.18,8)
				box(p,size+Vector3(4,-.08,4),"bcb8a7")
				box(p+Vector3.UP*.04,size,"434a50d0")

func update_blocks():
	var target=camera.position-camera.global_basis.z*(camera.position.y/camera.global_basis.z.y)
	var cell=Vector2i(roundi(target.x/64),roundi(target.z/64))
	var reach=ceili(camera.size*.79/64)+1
	var token=Vector3i(cell.x,cell.y,reach)
	if rings.has(token): return
	rings={token:true}
	var needed={}
	for x in range(cell.x-reach,cell.x+reach+1):
		for z in range(cell.y-reach,cell.y+reach+1):
			if maxi(abs(x),abs(z))<3 or maxi(abs(x),abs(z))>15: continue
			var pos=Vector2i(x,z)
			needed[pos]=true
			if outskirts.has(pos): continue
			var node=MultiMeshInstance3D.new()
			var mm=MultiMesh.new()
			mm.transform_format=MultiMesh.TRANSFORM_3D
			mm.use_colors=true
			var block_id=(x+16)*32+z+16
			var green=block_id%17==0
			var ids=[]
			var items=[]
			var center=Vector3(x*64,0,z*64)
			items.append([center,Vector3(54,.31,54),"6a9953" if green else "aaa899"])
			for i in 16:
				var base=center+Vector3((i%4-1.5)*12.4,.19,(floori(i/4.0)-1.5)*12.4)
				var id=10000+block_id*16+i
				if green:
					items.append([base+Vector3.UP*2,Vector3(.4,4,.4),"664f36"])
					items.append([base+Vector3.UP*4.6,Vector3(5,4,5),"548349"])
					continue
				var floors=1+absi(hash(Vector2i(id,current)))%(10 if code=="ny" else 6)
				var h=2.75*floors
				var size=Vector3(11,h,10.5)
				items.append([base+Vector3.UP*h*.5,size,WALL[id%8]])
				items.append([base+Vector3.UP*h,Vector3(11.4,.35,10.9),"d2cbbd"])
				for level in floors:
					items.append([base+Vector3(0,1.4+level*2.75,0),Vector3(11.08,1.32,10.56),"455b6d80"])
				register(id,Transform3D(Basis.IDENTITY,base),AABB(Vector3(-5.5,0,-5.25),size),floors,0,-1,"",false,false)
				ids.append(id)
			mm.mesh=BoxMesh.new()
			mm.mesh.material=material
			mm.instance_count=items.size()
			for k in items.size():
				mm.set_instance_transform(k,Transform3D(Basis.from_scale(items[k][1]),items[k][0]))
				mm.set_instance_color(k,Color(items[k][2]))
			node.multimesh=mm
			world.add_child(node)
			outskirts[pos]=node
			outer_lots[pos]=ids
	for pos in outskirts.keys():
		if not needed.has(pos):
			for id in outer_lots[pos]: property_nodes.erase(id)
			outskirts[pos].queue_free()
			outskirts.erase(pos)
			outer_lots.erase(pos)

var sites=[]
var fraction=0.0
var start_fraction=0.0
var sim_time=0.0
func site_part(parent,p,size,tint):
	var node=MeshInstance3D.new()
	var shape=BoxMesh.new()
	shape.size=size
	var mat=StandardMaterial3D.new()
	mat.albedo_color=Color(tint)
	shape.material=mat
	node.mesh=shape
	node.position=p
	parent.add_child(node)
	return node

func add_site(base,angle,width,duration,left,count,public_work):
	var root=Node3D.new()
	world.add_child(root)
	root.position=base
	root.rotation.y=angle
	site_part(root,Vector3(0,.31,0),Vector3(width-.3,.35,10),"827b72")
	var decks=[]
	for k in count:
		var level=Node3D.new()
		root.add_child(level)
		level.position.y=k*2.75+.45
		for a in [-.42,0,.42]:
			for b in [-4,4]:
				site_part(level,Vector3(width*a,1.31,b),Vector3(.45,2.62,.45),"a29d90")
		site_part(level,Vector3(0,2.64,0),Vector3(width-.45,.24,9.65),"c7c0af")
		decks.append(level)
	var height=count*2.75+6
	site_part(root,Vector3(4,height/2,4),Vector3(.74,height,.74),"e79419")
	var boom=Node3D.new()
	root.add_child(boom)
	boom.position=Vector3(4,height,4)
	site_part(boom,Vector3(-3,0,0),Vector3(15,.56,.66),"ffbc27")
	site_part(boom,Vector3(3,-.5,0),Vector3(2,1,1.1),"656768")
	var cable=site_part(boom,Vector3(-7,-2,0),Vector3(.07,1,.07),"383731")
	var load_node=site_part(boom,Vector3(-7,-4,0),Vector3(1.2,.8,1),"ce8741")
	sites.append([root,decks,boom,cable,load_node,duration,left,public_work])

func animate_sites(_t):
	if road_project:
		var r=road_project
		var length=r[5]*clampf((r[3]-r[4]+fraction-start_fraction)/(r[3]-start_fraction),0,1)
		r[1].scale.x=maxf(.01,length)
		r[1].position=Vector3(length*.5,.015,r[6]*.23)
		r[2].position=Vector3(length,.05,r[6]*.23)
	for entry in sites:
		var delay=start_fraction if entry[7] else 0.0
		var progress=clampf((entry[5]-entry[6]+fraction-delay)/(float(entry[5])-delay),0,1)
		var decks=entry[1]
		for k in decks.size():
			var amount=clampf(progress*decks.size()-k,0,1)
			decks[k].visible=amount>0
			decks[k].scale.y=maxf(.001,amount)
		entry[2].rotation.y=sin(sim_time*.57)*1.2
		var length=(3+sin(sim_time*1.7)*1.6)
		entry[3].scale.y=length
		entry[3].position.y=-length*.5
		entry[4].position.y=-length

var road_project=[]
func pave(segment,job,duration):
	var a=Vector3(segment[1],.21,segment[2])
	var b=Vector3(segment[3],.21,segment[4])
	var dir=a.direction_to(b)
	var mid=Geometry3D.get_closest_point_to_segment(Vector3.ZERO,a,b)
	var end=mid+dir*minf(26,mid.distance_to(b))
	var start=mid-dir*minf(26,mid.distance_to(a))
	var distance=start.distance_to(end)
	var root=Node3D.new()
	world.add_child(root)
	root.position=start
	root.rotation.y=atan2(-dir.z,dir.x)
	var path=site_part(root,Vector3.ZERO,Vector3(1,.08,segment[0]*.43),"2c3338")
	var roller=Node3D.new()
	root.add_child(roller)
	site_part(roller,Vector3(0,.81,0),Vector3(2.7,1.16,1.74),"e69525")
	site_part(roller,Vector3(-.52,1.86,0),Vector3(1.22,1.1,1.45),"374f60")
	site_part(roller,Vector3(-.52,2.52,0),Vector3(1.44,.19,1.7),"ffc453")
	site_part(roller,Vector3(1.18,.54,0),Vector3(1.17,.99,2),"68655e")
	for n in range(0,int(distance),4):
		site_part(root,Vector3(n,.31,0),Vector3(.51,.62,.51),"ee7425")
		site_part(root,Vector3(n,.43,0),Vector3(.53,.13,.53),"fff3e1")
	road_project=[root,path,roller,duration,job[1],distance,segment[0]]
