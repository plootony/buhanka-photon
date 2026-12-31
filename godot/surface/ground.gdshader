shader_type spatial;
// Земля. Высота — из карты местности; UV2.x — юбка плитки (закрывает щели между уровнями подробности).
#include "land.gdshaderinc"
#include "mirror.gdshaderinc"

uniform vec4 lot_rect; // стоянка: угол и размер, land.gd: LOT

varying vec3 at;

void vertex() {
	at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	at.y = land(at.xz);
	VERTEX.y = at.y;
	if ((CAMERA_VISIBLE_LAYERS & 2u) != 0u) { // в зеркале, снизу, юбки не нужны
		VERTEX.y -= UV2.x;
	}
	NORMAL = land_normal(at.xz);
}

void fragment() {
	if ((CAMERA_VISIBLE_LAYERS & 2u) == 0u) { // в зеркале — только тон
		ALBEDO = mix(vec3(0.045, 0.034, 0.018), vec3(0.028, 0.016, 0.008), texture(mask_map, map_uv(at.xz)).r);
		ROUGHNESS = 1.0;
		SPECULAR = 0.0;
	} else {
		float dist = length(VERTEX);
		vec2 off = at.xz - clamp(at.xz, lot_rect.xy, lot_rect.xy + lot_rect.zw);
		float lot = length(off) < 3.0 ? 1.0 - smoothstep(0.0, 1.0, length(off) * 0.6 + texture(noise, at.xz / 9.0).g - 0.5) : 0.0;
		Soil s = soil(at.xz, dist, lot); // стоянка — утоптанная земля, как обочина
		ALBEDO = s.color;
		ROUGHNESS = s.rough;
		SPECULAR = 0.12 * (1.0 - s.pool);
		vec3 n = s.normal;
		if (s.pool > 0.01 && dist < 120.0) { // лужа — как на дороге
			vec3 eye = (INV_VIEW_MATRIX * vec4(-VIEW, 0.0)).xyz;
			n = normalize(mix(n, vec3(0.0, 1.0, 0.0), 0.97 * s.pool));
			float fresnel = water_fresnel(dot(-eye, n));
			vec3 ray = reflect(eye, n);
			vec4 seen = mirror(at, ray, 25.0, 0.0);
			EMISSION = seen.rgb * seen.a * fresnel * s.pool;
			SPECULAR = mix(0.12, 0.35 * sqrt((1.0 - seen.a) * open_sky(at.xz, ray)), s.pool);
		}
		NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
	}
}
