shader_type spatial;
// Клочья и капли воды из лужи (движет splash_move.gdshader). Мутная вода: серо-бурая, без блеска и пены, сама не светится.
render_mode skip_vertex_transform, depth_draw_never, cull_disabled, specular_disabled, shadows_disabled;

uniform sampler2D noise : filter_linear_mipmap, repeat_enable;
const vec3 TINT = vec3(0.1225972, 0.1293910, 0.1293910); // линейный

varying flat vec4 seed; // зерно, возраст, вид
varying flat float strength;

void vertex() {
	vec3 at = MODEL_MATRIX[3].xyz;
	vec3 to = normalize(CAMERA_POSITION_WORLD - at);
	vec3 along = MODEL_MATRIX[1].xyz;
	float wide = length(MODEL_MATRIX[0].xyz);
	along -= to * dot(along, to);
	float len = length(along);
	along = len > 0.0001 ? along / len : vec3(0.0, 1.0, 0.0);
	vec3 right = cross(along, to);
	vec3 p = at + right * VERTEX.x * wide + along * VERTEX.y * max(len, wide);
	seed = INSTANCE_CUSTOM;
	strength = COLOR.a;
	VERTEX = (VIEW_MATRIX * vec4(p, 1.0)).xyz;
	NORMAL = normalize((VIEW_MATRIX * vec4(normalize(to + vec3(0.0, 0.9, 0.0)), 0.0)).xyz);
}

void fragment() {
	vec2 q = UV * 2.0 - 1.0;
	float r = length(q);
	float a;
	float young = 1.0 - seed.y;
	if (seed.z == 1.0) { // водяная пыль
		float puff = texture(noise, UV * 0.06 + seed.x * vec2(5.1, 2.3)).b;
		a = smoothstep(1.0, 0.1, r) * mix(0.4, 1.0, puff) * 0.075;
	} else if (seed.z > 0.0) { // лист: нити вдоль полёта, с возрастом дыр всё больше, остаются капли
		vec2 z = seed.x * vec2(7.3, 3.1);
		float torn = texture(noise, UV * vec2(0.30, 0.07) + z).b * 0.40 + texture(noise, UV * vec2(1.9, 0.40) + z.yx).b * 0.60;
		float cut = mix(0.36, 0.66, sqrt(clamp(seed.y, 0.0, 1.0))) + 0.5 * r * r * r;
		a = smoothstep(cut, cut + 0.17, torn) * mix(0.13, 0.30, young);
	} else {
		a = (1.0 - smoothstep(0.3, 1.0, r)) * 0.5;
	}
	a *= strength * (1.0 - smoothstep(0.65, 1.0, seed.y)) * smoothstep(0.25, 0.7, -VERTEX.z);
	if (a < 0.003) discard; // пустого в клочьях больше половины, а свет считался и там
	ALBEDO = TINT;
	ALPHA = a;
	ROUGHNESS = 1.0;
}

// Вода рассеивает свет во все стороны: фары видно и сзади. Красный от фонарей слабее и чистый, иначе с серым выходит розовый
void light() {
	float red = smoothstep(0.75, 0.95, 1.0 - LIGHT_COLOR.g / max(LIGHT_COLOR.r, 0.0001));
	vec3 lamp = LIGHT_COLOR;
	if (LIGHT_IS_DIRECTIONAL) { // вода прозрачная: под тёплым солнцем сплошной тон выглядел песком
		lamp = mix(lamp, vec3(dot(lamp, vec3(0.2126, 0.7152, 0.0722))), 0.75) * 0.6;
	}
	vec3 c = lamp * ATTENUATION * mix(0.35, 1.0, clamp(dot(NORMAL, LIGHT), 0.0, 1.0)) * mix(1.0, 0.45, red);
	c.gb *= 1.0 - red;
	DIFFUSE_LIGHT += c / PI;
}
