shader_type particles;
// Вода, которую колесо выдавливает из лужи: лист, что рвётся на клочья, и капли. Оси узла — машины: +Z вперёд, +X левый борт.
// Скорость и сила меняются на ходу, летящих частиц это не касается.

uniform float side = 1.0; // наружу от машины: +1 левый борт, -1 правый
uniform vec3 throw_to = vec3(2.0, 1.5, 1.0); // наружу, вверх, вперёд, м/с
uniform float back = 0.0; // протектор тащит воду назад и вверх, м/с
uniform float ride = 0.0; // путь машины между шагами, м: рождаем вдоль него, а не кучкой
uniform float size = 1.0;
uniform float faint = 1.0;

float rand(inout uint seed) {
	seed = seed * 747796405u + 2891336453u;
	uint w = ((seed >> ((seed >> 28u) + 4u)) ^ seed) * 277803737u;
	return float((w >> 22u) ^ w) / 4294967295.0;
}

mat4 shape(vec4 at, vec3 v, float width, float len) { // X — ширина, Y — вытянута по скорости; к камере поворачивает splash.gdshader
	return mat4(vec4(width, 0.0, 0.0, 0.0), vec4(v / max(length(v), 0.01) * len, 0.0), vec4(0.0, 0.0, width, 0.0), at);
}

void start() {
	uint seed = NUMBER * 1973u + RANDOM_SEED * 9277u + 1u;
	rand(seed);
	float a = rand(seed), b = rand(seed), c = rand(seed), d = rand(seed), e = rand(seed);
	float kind = rand(seed);
	float sheet = kind < 0.06 ? 1.0 : (kind < 0.30 ? 0.5 : 0.0); // водяная пыль, клочья листа, остальное — капли
	// Веер: чем выше летит, тем ближе к колесу; у земли — дальше и быстрее
	float rise = pow(b, 1.15);
	vec3 v = vec3(side * mix(1.1, 0.5, rise) * mix(0.55, 1.1, a), mix(0.12, 1.0, rise), mix(-0.25, 1.0, c)) * throw_to;
	if (d < 0.3) { // струя с протектора: назад и чуть наружу
		v = vec3(side * (0.15 + 0.35 * a) * back, 0.45 * rise * back, -mix(0.2, 0.8, c) * back);
	}
	vec3 from = vec3(side * mix(0.0, 0.1, a), 0.02 + 0.05 * e, mix(-0.12, 0.2, c) - ride * rand(seed));
	VELOCITY = mat3(EMISSION_TRANSFORM) * v;
	CUSTOM = vec4(rand(seed), 0.0, sheet, mix(0.55, 1.3, e * e) * size); // зерно, возраст, вид, размер
	COLOR = vec4(1.0, 1.0, 1.0, faint);
	TRANSFORM = shape(EMISSION_TRANSFORM * vec4(from, 1.0), VELOCITY, 0.01, 0.01);
}

void process() {
	CUSTOM.y += DELTA / LIFETIME;
	float speed = length(VELOCITY);
	VELOCITY.y -= 9.8 * DELTA;
	VELOCITY *= exp(-mix(0.7, 1.5, CUSTOM.z) * DELTA * (0.4 + 0.1 * speed)); // клочья легче и вязнут в воздухе
	float grow = smoothstep(0.0, 0.16, CUSTOM.y);
	float wide = (CUSTOM.z == 0.0 ? 0.0065 : mix(0.10, CUSTOM.z == 1.0 ? 0.55 : 0.34, sqrt(CUSTOM.y))) * CUSTOM.w * mix(0.35, 1.0, grow);
	float len = CUSTOM.z == 0.0 ? 0.012 + 0.011 * speed : wide * (1.1 + 0.09 * speed);
	TRANSFORM = shape(TRANSFORM[3], VELOCITY, wide, len);
	if (CUSTOM.y > 1.0) {
		ACTIVE = false;
	}
}
