shader_type spatial;
render_mode cull_disabled;
// Покрышка спущенного или мокрого колеса: тот же рисунок, что у целой, плюс tire.gdshaderinc.
#include "res://vehicle/tire.gdshaderinc"
uniform sampler2D albedo_map : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_map : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float rough = 0.8;
uniform float shine = 0.5;
uniform bool full = false; // есть карта нормалей
varying float radius;
varying vec3 facing; // нормаль до сплющивания
varying vec3 at; // точка колеса до сплющивания: пятна воды крутятся вместе с ним

void vertex() {
	radius = length(VERTEX.yz);
	at = VERTEX;
	facing = NORMAL;
	VERTEX = squash(VERTEX);
}

void fragment() {
	if (radius > cut) discard;
	if (ground < TIRE_OUT) { // по точкам: сетка боковины редкая, складок на ней не видно
		vec3 n = normalize((VIEW_MATRIX * MODEL_MATRIX * vec4(squash_normal(at, normalize(facing)), 0.0)).xyz);
		NORMAL = FRONT_FACING ? n : -n;
		TANGENT = normalize(TANGENT - n * dot(TANGENT, n));
		BINORMAL = normalize(BINORMAL - n * dot(BINORMAL, n));
	}
	ALBEDO = texture(albedo_map, UV).rgb;
	ROUGHNESS = rough;
	SPECULAR = shine;
	if (wet > 0.0) {
		// Где вода держится: в канавках протектора и у обода дольше, с шашек и боковины сходит первой
		float groove = (1.0 - smoothstep(0.364, 0.373, radius)) * smoothstep(0.342, 0.352, radius);
		float rim = 1.0 - smoothstep(0.215, 0.315, radius);
		vec3 q = mat3(vec3(0.36, 0.48, -0.8), vec3(-0.8, 0.6, 0.0), vec3(0.48, 0.64, 0.6)) * at; // наискось: иначе видны клетки шума
		float patches = noise(q * 12.0) * 0.6 + noise(q * 43.0) * 0.4;
		float hold = clamp(0.55 * max(groove, rim) + 0.9 * (patches - 0.3), 0.0, 1.0);
		float film = smoothstep(0.0, 0.6, wet * 1.5 - (1.0 - hold) * 0.9); // вода поверх резины, без неё резина просто сырая
		ALBEDO = darker(ALBEDO, 1.0 - 0.7 * max(film, wet * (0.7 + 0.3 * hold)));
		float gloss = smoothstep(0.2, 0.85, patches) * (1.0 - groove); // блестит местами: сплошной блеск — это лак
		ROUGHNESS = mix(rough, 0.44 - 0.18 * gloss, film);
		SPECULAR = mix(shine, 0.3 + 0.15 * gloss, film);
	}
	if (full) NORMAL_MAP = texture(normal_map, UV).rgb;
}
