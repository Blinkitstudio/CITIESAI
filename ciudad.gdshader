shader_type spatial;
uniform float night;
uniform float snow;
uniform sampler2D ground_map : filter_linear_mipmap, repeat_disable;
varying vec3 wp;
varying vec3 wn;
float hash(vec2 p) {
	vec3 q=fract(vec3(p.xyx)*vec3(.1031,.1030,.0973));
	q+=dot(q,q.yzx+33.33);
	return fract((q.x+q.y)*q.z);
}
void vertex(){
	wp=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
	wn=MODEL_NORMAL_MATRIX*NORMAL;
}
void fragment(){
	vec3 c=COLOR.rgb;
	vec2 coord=wp.xz+vec2(wp.y*.61,wp.y*.82);
	float fade=1.-smoothstep(.12,.45,length(fwidth(wp)));
	float grain=(hash(floor(coord*7.))-.5)*fade;
	vec3 base=c*(.98+.053*grain);
	float up=wn.y;
	float lamp=0.;
	float contact=1.;
	if (wp.y<15.0){
		vec2 shade=texture(ground_map,wp.xz/384.+.5).rg;
		contact=1.-shade.r*(1.-smoothstep(.1,6.,wp.y))*.57;
		lamp=shade.g*(1.-smoothstep(.15,9.,wp.y));
	}
	if (COLOR.a<.65){
		vec2 cell=floor(vec2((wp.x+wp.z)*.44,wp.y*.354));
		float seed=hash(cell);
		float band=fract(wp.y*.36);
		float reflection=.5+.5*sin(wp.x*.37+wp.z*.43+wp.y*.26);
		base=mix(c,vec3(.34,.57,.71),.14+.4*reflection+.13*seed);
		base*=.7+.3*smoothstep(.1,.88,band);
		ROUGHNESS=.28;
		float on=smoothstep(.43,.55,seed);
		EMISSION=mix(vec3(1.,.53,.19),vec3(1.,.91,.61),seed)*night*on*(.77+.2*band);
	} else if(COLOR.a<.73){
		EMISSION=c*(.36+night*1.35);
	} else if(COLOR.a<.78){
		float height=smoothstep(2.,65.,wp.y);
		EMISSION=night*mix(vec3(.94,.65,.33),vec3(.42,.63,.91),height)*(.58+.29*NORMAL.x);
	} else if(up>.86){
		if(wp.y<.4 && c.g>c.r*1.06 && c.g>c.b*1.11){
			float stripe=sin(wp.x*.64+wp.z*.48);
			base=mix(base,vec3(.26,.46,.22),.35)*(.98+.037*stripe+.09*grain);
		}
		if(wp.y<.39 && c.r>.52 && c.b>.42 && COLOR.a>.94){
			vec2 seams=abs(fract(wp.xz*.75)-.5);
			base*=1.-.17*fade*smoothstep(.45,.5,max(seams.x,seams.y));
		}
		if (COLOR.a>.95) base=mix(base,vec3(.78,.86,.9),snow*.68);
	} else if(abs(up)<.1 && wp.y>2. && c.r>c.b*1.24 && c.r>.4){
		vec2 brick=vec2(wp.x+wp.z,wp.y)*vec2(2.0,4.0);
		brick.x+=.5*mod(floor(brick.y),2.);
		base*=1.+fade*.11*(hash(floor(brick))-.5);
	}
	ALBEDO=base*contact;
	EMISSION+=lamp*night*vec3(.95,.54,.22)*(.22+base*.78);
}
