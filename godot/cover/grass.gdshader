shader_type spatial;
render_mode cull_disabled, skip_vertex_transform, specular_disabled;
// Трава. Какие пучки рисовать, их высоту и пятна цвета считает grass_pick.glsl, здесь — травинки, ветер и свет.
// Вдали пучки и травинки пропадают по одной (у каждой свой номер), оставшиеся шире — края и кругов не видно.
#include "common.gdshaderinc"

uniform float reach = 190.0; // дальше травы нет

varying vec3 tone;
varying vec3 up;
varying float deep; // 0 у корня .. 1 наверху
varying float far;
varying float glow; // насколько золотится на просвет

vec2 two(float v) { // обратно к two() из grass_pick.glsl
	return vec2(floor(v / 1024.0), mod(v, 1024.0)) / 1023.0;
}

void vertex() {
	// Вместо поворота и места в матрице пучка лежат его свойства
	mat4 it = transpose(MODEL_MATRIX);
	vec2 at = it[0].xy;
	float ground = it[0].z;
	float angle = it[0].w;
	vec2 slope = it[1].xy;
	float d = distance(MAIN_CAM_INV_VIEW_MATRIX[3].xyz, vec3(at.x, ground, at.y));
	// Травинки пучка: столько хватает, чтобы младшая сетка была частью старшей (meadow.gd: STEPS)
	float some = mix(1.0, 0.4, smoothstep(5.0, 11.5, d));
	some = mix(some, 0.16, smoothstep(22.0, 39.0, d));
	bool ear = COLOR.a > 0.5;
	float weeds = INSTANCE_CUSTOM.r;
	float part = ear ? weeds * mix(1.0, 0.26, smoothstep(6.0, 39.0, d)) : some;
	float blade = clamp((part - COLOR.r) * 12.0 + 0.5, 0.0, 1.0);
	if (ear) {
		blade *= step(0.02, weeds);
	}
	vec3 shape = VERTEX;
	VERTEX = vec3(0.0, 0.0, 10.0); // за спиной, одной точкой
	if (blade > 0.0) {
		vec2 a1 = two(INSTANCE_CUSTOM.g), a2 = two(INSTANCE_CUSTOM.b);
		float trees = a1.x, rim = a1.y, bank = a2.x, h1 = a2.y;
		float c = cos(angle), n = sin(angle);
		mat3 turn = mat3(vec3(c, 0.0, -n), vec3(0.0, 1.0, 0.0), vec3(n, 0.0, c));
		vec2 off_root = (turn * vec3(UV2.x, 0.0, UV2.y)).xz * 1.6; // пучки смыкаются в сплошной ковёр
		vec2 root = at + off_root;
		vec3 p = turn * (shape - vec3(UV2.x, 0.0, UV2.y)) * (ear ? it[1].w : it[1].z) * blade;
		float lodged = it[2].y * (ear ? 0.25 : 0.6 + 0.8 * COLOR.b);
		p.xz += vec2(cos(it[2].x), sin(it[2].x)) * lodged * p.y;
		p.y /= sqrt(1.0 + lodged * lodged);
		float base = ground - dot(slope, off_root) * 0.25;
		vec2 s = sway(root, COLOR.g, TIME) * (0.6 + 0.8 * COLOR.b);
		float t = max(p.y, 0.0);
		vec2 off = s * t * (0.35 + t);
		p.xz += off;
		p.y -= dot(off, off) / max(2.0 * t, 0.05);
		p.y -= dot(slope, p.xz) * 0.25; // полёгшая ложится вдоль склона, а не уходит в него концом
		// Не тоньше пикселя
		float wide = max(abs(UV.x) * (1.8 + h1 * 0.7) * smoothstep(-0.2, 0.35, it[1].z), ear ? 0.00042 * d : 0.0015 * d * smoothstep(0.0, 0.003, abs(UV.x)));
		p += turn * TANGENT.xyz * sign(UV.x) * wide;
		VERTEX = (VIEW_MATRIX * vec4(root.x + p.x, base + p.y - 0.01, root.y + p.z, 1.0)).xyz;

		deep = clamp(UV.y, 0.0, 1.0);
		far = smoothstep(35.0, reach * 0.75, d);
		// Тон: сочная, оливковая, желтоватая — пятнами (те же пятна у земли, surface/land.gdshaderinc), и у каждой травинки свой
		vec3 straw = vec3(0.250, 0.205, 0.110);
		tone = mix(vec3(0.058, 0.096, 0.030), vec3(0.088, 0.118, 0.038), smoothstep(0.3, 0.7, it[2].z + (COLOR.g - 0.5) * 0.3));
		tone = mix(tone, vec3(0.158, 0.158, 0.056), smoothstep(0.38, 0.62, it[2].w + (COLOR.b - 0.5) * 0.2) * 0.6);
		tone *= mix(0.65, 1.25, COLOR.g);
		tone = mix(tone, straw, step(0.95, fract(COLOR.g * 13.0 + COLOR.b * 7.0 + h1)) * 0.8); // сухие травинки
		tone *= mix(1.0, 0.70, trees * (1.0 - 0.3 * rim)); // под деревьями темнее
		if (ear) {
			tone = mix(tone, straw * mix(1.0, 0.7, trees), 0.6) * 0.95;
		}
		glow = mix(0.6, 1.0, max(rim, bank)) * mix(1.0, 0.75, trees);
		vec3 side = normalize(turn * NORMAL);
		up = normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
		NORMAL = normalize((VIEW_MATRIX * vec4(normalize(normalize(vec3(slope.x, 4.0, slope.y)) + side * 0.45 * (1.0 - far)), 0.0)).xyz);
	}
}

varying vec3 dim; // рассеянный свет неба холодный и сильный: в тени трава темнее и теплее, прямой свет это не трогает

void fragment() {
	float shade = mix(mix(mix(0.30, 0.22, wetness), 1.0, smoothstep(0.0, 0.5, deep)), 0.58, far);
	dim = mix(vec3(0.95, 0.85, 0.62), vec3(1.0), far * 0.7);
	ALBEDO = tone * shade * dim;
	AO = mix(0.55, 1.0, shade);
	ROUGHNESS = 1.0;
	if (dot(NORMAL, up) < 0.0) {
		NORMAL = -NORMAL;
	}
}

void light() {
	// Стоячая травинка освещена со всех сторон, а против солнца светится насквозь
	float across = sqrt(max(0.0, 1.0 - dot(up, LIGHT) * dot(up, LIGHT)));
	float body = 0.45 * across + 0.55 * max(dot(NORMAL, LIGHT), 0.0);
	float through = pow(max(dot(VIEW, -LIGHT), 0.0), 5.0) * 1.3 * glow * deep * (1.0 - 0.5 * far);
	float lamp = LIGHT_IS_DIRECTIONAL ? 1.0 : 0.7; // в свете фар обочина не горит жёлтой каймой
	DIFFUSE_LIGHT += LIGHT_COLOR * ATTENUATION / PI * (body * 0.72 + through) * lamp / dim;
}
