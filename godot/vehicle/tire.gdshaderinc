// Покрышка: сплющивание спущенной и срез до голого диска. Общее для колеса и слоя грязи на нём.
uniform vec3 down = vec3(0.0, -1.0, 0.0); // куда вниз в осях колеса (оно крутится)
uniform float ground = 1.0;               // от ступицы до земли, м
uniform float cut = 9.0;                  // всё, что дальше от оси, не рисуем

const float TIRE_OUT = 0.3765; // радиус по шашкам
const float TIRE_IN = 0.219;   // ближе — диск, он не гнётся

vec3 squash(vec3 v) {
	float r = length(v.yz);
	float depth = dot(v, down);
	if (ground >= TIRE_OUT || r < TIRE_IN || depth <= 0.0) return v;
	// Столбик резины под точкой: от обода (или оси) до протектора. Он сжимается так, чтобы низ лёг на землю
	float across = max(r * r - depth * depth, 0.0);
	float low = sqrt(max(TIRE_IN * TIRE_IN - across, 0.0));
	float full_depth = sqrt(max(TIRE_OUT * TIRE_OUT - across, 0.0001));
	const float SOFT = 0.05; // край пятна скруглён, а не сломан углом
	float h = max(SOFT - abs(full_depth - ground), 0.0) / SOFT;
	float over = full_depth - (min(full_depth, ground) - h * h * SOFT * 0.25);
	// Мнётся боковина у обода, протектор сохраняет толщину
	float u = clamp((depth - low) / (full_depth - low), 0.0, 1.0);
	float bend = clamp(0.9 * (full_depth - low) / max(over, 0.001), 1.0, 2.0);
	float sink = over * (1.0 - pow(1.0 - u, bend));
	// Боковина выпирает у земли: сильнее всего посередине, у борта и под беговой дорожкой слабее
	float belly = smoothstep(TIRE_IN, 0.285, r) * (1.0 - 0.75 * smoothstep(0.31, 0.365, r));
	return v - down * sink + vec3(clamp(v.x * 10.0, -1.0, 1.0) * belly * over * 0.55, 0.0, 0.0);
}
