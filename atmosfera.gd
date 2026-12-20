extends RefCounted
# Dos canales en una única textura local. R da sombra de contacto y G luz de farolas.
const N=512
var pixels=PackedByteArray()
var brushes={}
func begin():
	pixels.resize(N*N*2)
	pixels.fill(0)

func stamp(p,radius,channel,strength):
	var cx=roundi(p.x*N/384.0)+N/2
	var cy=roundi(p.z*N/384.0)+N/2
	var r=ceili(radius*N/384.0)
	if cx+r<0 or cx-r>=N or cy+r<0 or cy-r>=N: return
	var key=Vector2i(r,strength)
	if not brushes.has(key):
		var kernel=[]
		for y in range(-r,r+1):
			for x in range(-r,r+1):
				var t=1.-float(x*x+y*y)/(r*r)
				if t>0: kernel.append(Vector3i(x,y,roundi(t*t*strength)))
		brushes[key]=kernel
	for offset in brushes[key]:
		var x=cx+offset.x
		var y=cy+offset.y
		if x<0 or x>=N or y<0 or y>=N: continue
		var index=2*(y*N+x)+channel
		pixels[index]=maxi(pixels[index],offset.z)

func upload(mat):
	var image=Image.create_from_data(N,N,false,Image.FORMAT_RG8,pixels)
	image.generate_mipmaps()
	mat.set_shader_parameter("ground_map",ImageTexture.create_from_image(image))
