// Покрышка: сплющивание спущенной и срез до голого диска. Общее для колеса и слоя грязи на нём.
uniform vec3 down = vec3(0.0, -1.0, 0.0); // куда вниз в осях колеса (оно крутится)
uniform float ground = 1.0;               // от ступицы до земли, м
uniform float cut = 9.0;                  // всё, что дальше от оси, не рисуем

vec3 squash(vec3 v) {
	float over = max(dot(v, down) - ground, 0.0);
	float r = length(v.yz);
	// Бока выпирают у земли: сильнее всего посередине боковины
	float side = smoothstep(0.2, 0.3, r) * smoothstep(0.05, 0.3, dot(v, down)) * clamp(0.38 - ground, 0.0, 0.2);
	return v - down * over + vec3(sign(v.x) * side * 0.35, 0.0, 0.0);
}
