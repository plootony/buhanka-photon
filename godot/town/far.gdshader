shader_type spatial;
render_mode cull_disabled, shadows_disabled, specular_disabled;
// Городок издали: силуэт и несколько огней. Сетка подтянута к камере вдоль лучей: на экране стоит там же, а туман (mood/fog.glsl,
// по глубине) ложится лишь отчасти, иначе за полтора километра от него ничего не остаётся.
global uniform float mood_night;
global uniform float mood_day;
uniform float pull = 0.35; // куда подтянуть за километр; у границы с настоящим городком — на место
uniform bool lights = false; // точки-огни: INSTANCE_CUSTOM.r — сила
varying float power;
varying float tall;

void vertex() {
	vec3 eye = (inverse(MODEL_MATRIX) * vec4(CAMERA_POSITION_WORLD, 1.0)).xyz;
	vec3 mid = lights ? vec3(0.0) : VERTEX;
	float d = distance((MODEL_MATRIX * vec4(mid, 1.0)).xyz, CAMERA_POSITION_WORLD);
	float k = mix(1.0, pull, smoothstep(650.0, 1100.0, d));
	power = INSTANCE_CUSTOM.r;
	tall = VERTEX.y;
	if (lights) { // не меньше пары точек экрана
		vec4 c = MODELVIEW_MATRIX * vec4(0.0, 0.0, 0.0, 1.0);
		vec2 size = VERTEX.xy * max(0.8, d * 0.0025);
		VERTEX = (inverse(MODELVIEW_MATRIX) * vec4(c.xyz + vec3(size, 0.0), 1.0)).xyz;
	}
	VERTEX = eye + (VERTEX - eye) * k;
}

void fragment() {
	// Низ тает в тумане. Узор в зеркалах стоит, как в trees/tree.gdshaderinc
	float turn = (CAMERA_VISIBLE_LAYERS & 2u) != 0u ? floor(mod(TIME * 60.0, 64.0)) : 0.0;
	if (!lights && 0.88 * smoothstep(-3.0, 11.0, tall) < fract(52.9829189 * fract(dot(floor(FRAGCOORD.xy) + 5.588238 * turn, vec2(0.06711056, 0.00583715))))) {
		discard;
	}
	ALBEDO = lights ? vec3(0.0) : COLOR.rgb * 0.55;
	ROUGHNESS = 1.0;
	if (lights) {
		if (length(UV - 0.5) > 0.5) {
			discard;
		}
		float on = mix(step(0.85, power), 1.0, smoothstep(0.10, 0.25, mood_night)); // вечером один-два
		EMISSION = vec3(1.0, 0.55, 0.24) * power * on * mix(0.9, 1.1, mood_night) * (1.0 - smoothstep(0.0, 0.5, mood_day));
	}
}
