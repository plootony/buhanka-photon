shader_type spatial;
// Зелёный экран щитка: столбики топлива и температуры, пробег и суточный пробег сегментами. Всё рисуется по миллиметрам экрана 48 × 34.
render_mode specular_disabled;

uniform bool power = true;
uniform float light = 1.0;
uniform float fuel : hint_range(0.0, 1.0) = 0.5;
uniform float temp : hint_range(0.0, 1.0) = 0.5;  // доля шкалы
uniform int odometer = 835;                       // км
uniform int trip = 0;                             // км

const vec2 SIZE = vec2(48.0, 34.0);

float box(vec2 p, vec2 a, vec2 b) {
	vec2 w = max(fwidth(p), vec2(0.0001));
	vec2 q = clamp((p - a) / w + 0.5, 0.0, 1.0) * clamp((b - p) / w + 0.5, 0.0, 1.0);
	return q.x * q.y;
}

float stroke(vec2 p, vec2 a, vec2 b, float r) {
	vec2 d = b - a;
	float q = length(p - a - d * clamp(dot(p - a, d) / dot(d, d), 0.0, 1.0));
	return clamp((r - q) / max(fwidth(p.x), 0.0001) + 0.5, 0.0, 1.0);
}

// Цифра в клетке 1 × 2 (начало внизу слева), чуть наклонная, как на настоящем
float digit(vec2 p, int n) {
	p.x -= (p.y - 1.0) * 0.1;
	int m = int[](119, 36, 93, 109, 46, 107, 123, 37, 127, 111)[n];  // биты: верх, лево верх, право верх, середина, лево низ, право низ, низ
	float r = 0.095, s = 0.0;
	if ((m & 1) != 0) s = max(s, stroke(p, vec2(0.16, 2.0), vec2(0.84, 2.0), r));
	if ((m & 2) != 0) s = max(s, stroke(p, vec2(0.0, 1.14), vec2(0.0, 1.86), r));
	if ((m & 4) != 0) s = max(s, stroke(p, vec2(1.0, 1.14), vec2(1.0, 1.86), r));
	if ((m & 8) != 0) s = max(s, stroke(p, vec2(0.16, 1.0), vec2(0.84, 1.0), r));
	if ((m & 16) != 0) s = max(s, stroke(p, vec2(0.0, 0.14), vec2(0.0, 0.86), r));
	if ((m & 32) != 0) s = max(s, stroke(p, vec2(1.0, 0.14), vec2(1.0, 0.86), r));
	if ((m & 64) != 0) s = max(s, stroke(p, vec2(0.16, 0.0), vec2(0.84, 0.0), r));
	return s;
}

// Число: right — правый нижний угол последней цифры, h — высота, least — сколько цифр показывать всегда
float number(vec2 p, vec2 right, float h, int value, int least) {
	float s = 0.0;
	for (int k = 0; k < 6; k++) {
		if (k < least || value > 0) {
			s = max(s, digit((p - right + vec2(h * (0.5 + 0.74 * float(k)), 0.0)) / (h * 0.5), value % 10));
		}
		value /= 10;
	}
	return s;
}

// Столбик: риски снаружи, тонкая рамка на всю шкалу, внутри десять делений; side — с какой стороны риски
float column(vec2 p, float x, float side, float share) {
	float s = 0.0;
	for (int k = 0; k <= 4; k++) {
		float y = 9.0 + 5.4 * float(k);
		float w = k % 2 == 0 ? 0.75 : 0.45;
		s = max(s, box(p, vec2(x + side * 5.3 - w, y - 0.2), vec2(x + side * 5.3 + w, y + 0.2)));
	}
	vec2 a = vec2(x - 3.5, 9.0), b = vec2(x + 3.5, 30.6);
	s = max(s, 0.6 * box(p, a - 0.75, b + 0.75) * (1.0 - box(p, a - 0.4, b + 0.4)));
	float cell = (p.y - 9.0) / 2.16;
	float lit = box(p, a, b) * step(floor(cell) + (cell < 1.0 ? 0.2 : 0.5), share * 10.0);  // нижнее деление гаснет последним
	return max(s, lit * smoothstep(0.0, 0.12, fract(cell)));
}

float pump(vec2 p) {
	float s = box(p, vec2(-1.7, -2.4), vec2(0.7, 2.4)) * (1.0 - box(p, vec2(-1.1, 0.5), vec2(0.1, 1.7)));
	s = max(s, stroke(p, vec2(0.8, -0.2), vec2(1.7, -1.6), 0.25));
	return max(s, max(stroke(p, vec2(1.7, -1.6), vec2(2.1, 0.8), 0.25), stroke(p, vec2(2.1, 0.8), vec2(1.1, 2.0), 0.25)));
}

float thermometer(vec2 p) {
	float s = max(stroke(p, vec2(0.0, 2.2), vec2(0.0, -1.0), 0.42), stroke(p, vec2(0.0, -1.2), vec2(0.0, -1.3), 1.0));
	for (int k = 0; k < 3; k++) {
		s = max(s, stroke(p, vec2(0.5, 2.0 - float(k)), vec2(1.5, 2.0 - float(k)), 0.22));
	}
	return max(s, stroke(p, vec2(-2.4, -2.3), vec2(2.4, -2.3), 0.22));
}

// Буквы F, k, m
float letters(vec2 p) {
	vec2 q = p - vec2(5.2, 31.9);
	float s = max(stroke(q, vec2(0.0), vec2(0.0, 1.7), 0.22), max(stroke(q, vec2(0.0, 1.7), vec2(1.1, 1.7), 0.22), stroke(q, vec2(0.0, 0.9), vec2(0.8, 0.9), 0.22)));
	q = p - vec2(32.0, 9.0);
	s = max(s, max(stroke(q, vec2(0.0), vec2(0.0, 3.0), 0.24), max(stroke(q, vec2(0.0, 0.9), vec2(1.2, 2.0), 0.24), stroke(q, vec2(0.4, 1.2), vec2(1.3, 0.0), 0.24))));
	for (int k = 0; k < 3; k++) {
		s = max(s, stroke(q, vec2(2.2 + 1.1 * float(k), 0.0), vec2(2.2 + 1.1 * float(k), 1.8), 0.24));
	}
	return max(s, stroke(q, vec2(2.2, 1.9), vec2(4.3, 1.9), 0.24));
}

void fragment() {
	vec2 p = vec2(UV.x, 1.0 - UV.y) * SIZE;
	float ink = max(column(p, 6.4, -1.0, fuel), column(p, 41.6, 1.0, temp));
	ink = max(ink, max(pump(p - vec2(6.4, 4.2)), thermometer(p - vec2(41.6, 4.2))));
	ink = max(ink, max(number(p, vec2(35.6, 19.0), 8.2, odometer, 4), number(p, vec2(30.4, 9.0), 6.0, trip, 1)));
	ink = max(ink, letters(p));
	vec2 e = abs(UV - 0.5) * 2.0;
	vec3 back = vec3(0.190, 0.300, 0.062) * (1.0 - 0.22 * dot(e, e));
	vec3 lit = mix(back, vec3(0.004, 0.030, 0.006), ink * 0.94);
	ALBEDO = power ? lit * 0.25 : vec3(0.020, 0.028, 0.020);
	EMISSION = power ? lit * light : vec3(0.0);
	ROUGHNESS = 0.3;
}
