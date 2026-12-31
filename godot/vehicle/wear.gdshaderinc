// Износ детали: ржавчина, царапины, пятна, шлифовка и шпаклёвка поверх обычного материала. Общее для wear_*.gdshader.
// Рисунок запечён (tools/wear.py): маска говорит, на каком уровне здесь что проступит, шейдер только сравнивает её с уровнем детали.
// WEAR_FULL — ultra: рельеф ржавчины. WEAR_MAPS — у материала свои картинки, а не ровный цвет.
// WEAR_PAINT — под износом эмаль кузова (paint.gdshaderinc), WEAR_SHINY — чёрный глянец, который отражает мир (как shiny.gdshader).
#ifdef WEAR_PAINT
#include "res://vehicle/paint.gdshaderinc"
#endif
#ifdef WEAR_SHINY
#include "res://vehicle/reflect.gdshaderinc"
#endif

uniform sampler2D wear_map : filter_linear_mipmap_anisotropic, repeat_disable;       // R ржавчина, G царапины, B пятна, A рыжие подтёки: 1 — проступит первым
uniform sampler2D rust_map : source_color, filter_linear_mipmap_anisotropic, repeat_enable; // цвет ржавчины, A — рельеф
uniform sampler2D tile_map : filter_linear_mipmap_anisotropic, repeat_enable;         // R риски шлифовки, G рваный край, B тонкие царапины, A зерно
uniform float tile = 14.0;      // сколько раз плитка ложится на развёртку
uniform bool own_uv = true;     // маска по второй развёртке; у ходовой и агрегатов — по первой

uniform vec4 base : source_color = vec4(1.0);
uniform vec4 primer : source_color = vec4(0.34, 0.335, 0.305, 1.0); // что под отставшей краской
uniform float rough = 0.5;
uniform float shine = 0.5;
uniform float metal = 0.0;
uniform float glow = 0.0;       // слабое свечение краски внутри (potato)
uniform bool paintable = false; // красится баллончиком
uniform float moss = 0.0;       // 1 — пятна это налёт, мох и лишайник (краска снаружи), 0 — масло и грязь
uniform float shade = 0.0;      // 1 — затенение углов в цвете вершин
#ifdef WEAR_MAPS
uniform sampler2D albedo_map : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
#ifdef WEAR_FULL
uniform sampler2D orm_map : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_map : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
#endif
#endif

// Уровни ржавчины, царапин и пятен 0…1 и prep по частям кузова; у обычной детали все пять одинаковы. Ставит PartLook
instance uniform vec4 look_front : instance_index(1);
instance uniform vec4 look_left : instance_index(2);
instance uniform vec4 look_right : instance_index(3);
instance uniform vec4 look_back : instance_index(4);
instance uniform vec4 look_roof : instance_index(5);
// Краска из баллончика по тем же частям, A = 0 — заводская
instance uniform vec4 tint_front : instance_index(6);
instance uniform vec4 tint_left : instance_index(7);
instance uniform vec4 tint_right : instance_index(8);
instance uniform vec4 tint_back : instance_index(9);
instance uniform vec4 tint_roof : instance_index(10);
instance uniform vec3 at : instance_index(0) = vec3(0.0); // начало координат детали в осях машины: у двери оно на петле. Ставит PartLook. Номера общие с paint и glass: они на том же меше

varying vec3 pos;
#ifdef WEAR_PAINT
varying vec3 face;
varying float outer;
#endif
varying vec2 wear_uv;

const float SPAN = 0.8; // размах маски, как в tools/wear.py

// В OpenGL (potato) цвета в шейдере лежат как в картинке, в Vulkan — линейные. Считаем везде в линейных
vec3 lin(vec3 c) {
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	return c * (c * (c * 0.305306011 + 0.682171111) + 0.012522878);
#else
	return c;
#endif
}

vec3 out_color(vec3 c) {
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	return max(1.055 * pow(max(c, vec3(0.0)), vec3(0.416666667)) - 0.055, vec3(0.0));
#else
	return c;
#endif
}

void vertex() {
	pos = VERTEX + at;
#ifdef WEAR_PAINT
	face = NORMAL;
	outer = is_outer(pos, NORMAL);
#endif
	wear_uv = own_uv ? UV2 : UV;
}

vec4 by_zone(vec4 z, vec4 front, vec4 left, vec4 right, vec4 back, vec4 roof) {
	return mix(mix(mix(mix(right, left, z.x), front, z.y), back, z.z), roof, z.w);
}

void fragment() {
	vec4 mask = texture(wear_map, wear_uv);
	vec4 grain = texture(tile_map, wear_uv * tile);
	vec4 crust = texture(rust_map, wear_uv * tile * 0.73);
	crust.rgb = lin(crust.rgb);
#ifdef WEAR_PAINT
	crust.rgb *= vec3(1.55, 1.12, 0.66); // бурее вишнёвой эмали, иначе ржавчину на ней не видно
#endif
	float ragged = grain.g - 0.5;

	// Части кузова сходятся по его швам: передний край двери, стык заднего угла, водосток, середина днища
	vec4 z = vec4(pos.x, pos.z - 1.745 + 0.373 * pow(clamp((pos.y - 0.741) / 1.095, 0.0, 1.0), 1.4), -1.790 - pos.z, pos.y - 1.826);
	vec4 level = by_zone(smoothstep(-0.035, 0.035, z + ragged * 0.03), look_front, look_left, look_right, look_back, look_roof);
	vec4 whole = step(0.0, z); // подготовка и краска кончаются ровно на шве, как по малярной ленте
	float prep = by_zone(whole, look_front, look_left, look_right, look_back, look_roof).w;
	vec4 tint = by_zone(whole, tint_front, tint_left, tint_right, tint_back, tint_roof);

	vec3 need = 1.0 - SPAN * level.xyz;
	vec3 over = mask.rgb - need; // больше нуля — проступило, и чем больше, тем глубже
	vec3 some = step(0.01, level.xyz);

	// Чистая поверхность — как у обычного материала
	vec3 paint = paintable ? mix(lin(base.rgb), tint.rgb, tint.a) : lin(base.rgb);
	float r = rough;
	float m = metal;
#ifdef WEAR_MAPS
	paint *= lin(texture(albedo_map, UV).rgb);
#ifdef WEAR_FULL
	vec3 orm = texture(orm_map, UV).rgb;
	r *= orm.g;
	m *= orm.b;
	NORMAL_MAP = texture(normal_map, UV).rgb;
#endif
#endif
	float skin = 1.0; // сколько осталось целой блестящей поверхности
	float spec = shine;

	// Краска выцветает и мелеет
	float old = smoothstep(0.05, 0.95, max(level.x, level.y)) * (0.75 + 0.35 * grain.a) * (0.3 + 0.7 * moss); // чёрная краска и железо — слабее
	float grey = dot(paint, vec3(0.3, 0.6, 0.1));
	paint = mix(paint, mix(paint, vec3(grey), 0.35) * 1.04, old * 0.85);
	r = mix(r, 0.78, old * 0.9);
	float dull = 1.0 - 0.6 * old; // старая краска отражает слабее

	// Краска отстала до грунта: пятна с чётким краем, царапины и стёртые рёбра
	float flake = over.y + ragged * 0.05;
	float peel = some.y * smoothstep(0.0, 0.018, flake);
	float lip = some.y * smoothstep(-0.030, 0.0, flake) * (1.0 - peel); // приподнятый край
	float hair = some.y * grain.b * smoothstep(0.1, 1.0, level.y) * 0.4;
	paint = mix(paint, paint * 1.35 + 0.03, max(hair, lip * 0.5));
	paint = mix(paint, lin(primer.rgb) * (0.80 + 0.35 * grain.a), peel * 0.92);
	r = mix(r, 0.85, max(peel, hair));
	skin *= 1.0 - max(peel, hair * 0.6);

	// Ржавчина, а после ремонта на тех же местах — металл или шпаклёвка
	float bite = over.x + ragged * 0.07;
	float crumbs = 1.0; // на голой ржавчине налёта меньше
	float relief = some.y * (0.00025 * lip - 0.00015 * peel);
	if (prep < 0.5) {
		float weep = some.x * smoothstep(0.0, 0.25, mask.a - need.x + ragged * 0.05);
		float halo = some.x * smoothstep(-0.060, 0.0, bite);
		float rust = some.x * smoothstep(0.0, 0.018, bite);
		float rim = 1.0 - smoothstep(0.01, 0.075, over.x + ragged * 0.05);
		paint = mix(paint, paint * vec3(0.72, 0.46, 0.28) + vec3(0.042, 0.017, 0.005), max(weep * 0.80, halo * 0.45)); // рыжее только тут
		paint = mix(paint, crust.rgb * mix(vec3(1.0), vec3(1.65, 1.25, 0.90), rim * mix(0.25, 0.75, moss)), rust);
		r = mix(r, 0.93, max(rust, halo * 0.3));
		m *= 1.0 - rust;
		spec = mix(spec, 0.25, rust);
		crumbs = 1.0 - 0.9 * rust;
		skin *= 1.0 - max(rust, max(halo, weep) * 0.6);
		relief += some.x * (0.0008 * smoothstep(-0.03, 0.01, bite) - 0.0010 * rust + 0.0004 * rust * crust.a); // краска вздулась по краю
	} else if (prep < 1.5) {
		float bare = some.x * smoothstep(-0.105, -0.075, over.x + ragged * 0.025);
		float ring = some.x * smoothstep(-0.150, -0.095, over.x + ragged * 0.02); // край сведён на нет: виден грунт
		float pits = smoothstep(0.10, 0.45, over.x) * smoothstep(0.80, 0.97, grain.g) * 0.55;
		paint = mix(paint, vec3(0.20, 0.17, 0.145), ring * 0.8);
		paint = mix(paint, mix(vec3(0.30, 0.297, 0.288) * (0.62 + 0.62 * grain.r), crust.rgb * 0.6, pits), bare);
		r = mix(r, 0.36 + 0.25 * (1.0 - grain.r) + 0.3 * pits, max(bare, ring * 0.7));
		m = mix(m * (1.0 - ring), 0.75 * (1.0 - pits), bare);
		skin *= 1.0 - ring;
		relief += bare * grain.r * 0.00012 - ring * 0.0002;
	} else {
		float fill = some.x * smoothstep(-0.150, -0.125, over.x + ragged * 0.03);
		float thin = 1.0 - smoothstep(-0.150, -0.06, over.x + ragged * 0.06);
		paint = mix(paint, mix(vec3(0.285, 0.262, 0.205), vec3(0.200, 0.186, 0.148), thin) * (0.86 + 0.20 * grain.a + 0.08 * grain.r), fill);
		r = mix(r, 0.96, fill);
		m *= 1.0 - fill;
		spec = mix(spec, 0.2, fill);
		skin *= 1.0 - fill;
		relief += fill * (0.0005 + 0.0002 * grain.a);
	}

	// Пятна. На краске — налёт мха и лишайника: крапинки сливаются в пятна; у самого низа и на прочих деталях — грязь и масло
	float low = 1.0 - moss * smoothstep(0.50, 0.66, pos.y + ragged * 0.12);
	float crumb = some.z * crumbs * smoothstep(0.0, 0.10, over.z + (grain.g - 0.55) * 0.38);
	float film = some.z * smoothstep(-0.10, 0.35, over.z) * 0.30;
	vec3 lichen = mix(vec3(0.058, 0.060, 0.042), vec3(0.128, 0.126, 0.092), smoothstep(0.25, 0.95, grain.a * 0.6 + crust.a * 0.4));
	float dirt = some.z * smoothstep(-0.04, 0.30, over.z + ragged * 0.12) * (0.62 + 0.38 * grain.a);
	paint = mix(paint, lichen, max(crumb * 0.82, film) * (1.0 - low));
	paint = mix(paint, vec3(0.030, 0.024, 0.017) + paint * 0.15, dirt * 0.75 * low);
	float spot = mix(max(crumb, film), dirt, low);
	r = mix(r, mix(0.95, 0.80, low), spot);
	spec = mix(spec, 0.25, spot);
	m *= 1.0 - spot * 0.8;
	skin *= 1.0 - spot;
	relief += crumb * (1.0 - low) * 0.0004;

#ifdef WEAR_FULL
#ifndef WEAR_MAPS
	// Рельеф по разнице высоты в соседних точках экрана: своя картинка нормалей не нужна
	vec3 dx = dFdx(VERTEX), dy = dFdy(VERTEX);
	vec3 u = cross(dy, NORMAL), v = cross(NORMAL, dx);
	float det = dot(dx, u);
	NORMAL = normalize(abs(det) * NORMAL - sign(det) * (dFdx(relief) * u + dFdy(relief) * v));
#endif
#endif
	METALLIC = m;
#ifdef WEAR_PAINT
	// Капли, пыль, подтёки и отблеск мира — те же, что у целой эмали: чистые места не отличить от новой детали
	float fine = length(fwidth(side_uv(pos, abs(face))));
	Enamel e = enamel(paint * COLOR.rgb, 1.0 - skin, pos, face, normalize(face) * (FRONT_FACING ? 1.0 : -1.0), outer, 1.0, length(VERTEX), fine);
	NORMAL = normalize(NORMAL + (VIEW_MATRIX * MODEL_MATRIX * vec4(e.bump, 0.0)).xyz);
	e.coat *= dull;
	enamel_shine(e, (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz, mat3(INV_VIEW_MATRIX) * reflect(-VIEW, NORMAL), dot(NORMAL, VIEW));
	ALBEDO = e.albedo;
	EMISSION = e.glow;
	SPECULAR = mix(spec, e.spec, skin);
	ROUGHNESS = mix(r, e.rough + 0.12 * old, skin);
#else
	paint = out_color(paint);
	ALBEDO = paint * mix(vec3(1.0), COLOR.rgb, shade);
	EMISSION = paint * glow;
	ROUGHNESS = r;
	SPECULAR = spec;
#ifdef WEAR_SHINY
	if (car_shine.w > 0.0) {
		RADIANCE = shiny_radiance((INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz, mat3(INV_VIEW_MATRIX) * reflect(-VIEW, NORMAL), r, skin * dull);
	}
#endif
#endif
}
