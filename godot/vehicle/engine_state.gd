class_name EngineState
extends RefCounted
## Топливо, вода, масло, температура двигателя и исправность радиатора, износ мотора и ремня, заряд аккумулятора.
## Только расчёт: ни сцены, ни сети. Считает владелец машины, остальные получают всё числами pack, pack_wear, pack_extra.
##
## Тепло задано сразу в градусах: на сколько мотор нагрелся бы за секунду без охлаждения.
## Мотор здесь греется примерно вшестеро быстрее настоящего, чтобы прогрев и перегрев были заметны в игре.

const TANK := 56.0 ## Бак, л
const FUEL_START := 28.0
const FUEL_DENSITY := 0.75 ## кг/л
const FUEL_PER_KWH := 330.0 ## Расход по мощности, г/кВт·ч
const FUEL_IDLE := 1.5 ## Холостые, л/ч
const SYSTEM := 13.0 ## Вода в системе охлаждения, л
const FULL := 0.99 ## С этой доли бак и радиатор считаем полными: по сети доля идёт округлённой

const AIR := 20.0 ## Воздух, °C
const HEAT_BASE := 0.34 ## Нагрев работающего мотора, °C/с
const HEAT_IDLE := 0.20 ## и ещё трение, °C/с на холостых; растёт с оборотами
const HEAT_POWER := 0.028 ## °C/с на каждый кВт мощности
const SELF_COOLING := 0.0042 ## Мотор остывает сам: доля разницы с воздухом в секунду
const FAN_COOLING := 0.036 ## Радиатор с вентилятором на 4000 об/мин, в тех же единицах
const WIND_COOLING := 0.0004 ## и встречный ветер, на каждый м/с
const THERMOSTAT := Vector2(75.0, 85.0) ## Начинает открываться и открыт, °C
const WATER_WORKS := Vector2(0.1, 0.6) ## Доля воды, при которой радиатор не работает и работает в полную силу

const BOIL := 103.0 ## Выше вода выкипает, °C
const BOIL_RATE := 0.01 ## л/с на каждый градус выше
const LEAK_BELOW := 0.9 ## Радиатор с меньшей исправностью течёт
const LEAK_RATE := 6.0 ## У разбитого полностью, л/мин
const FUEL_LOW := 0.1 ## Предупреждение водителю, доля бака
const CHARGE_LOW := 0.2 ## и доля заряда
const HOT := 105.0 ## Предупреждение водителю, °C
const WEAK := Vector2(112.0, 125.0) ## Мотор начинает слабеть и осталась половина, °C
const STALL := 130.0 ## Глохнет, °C
const RESTART := 100.0 ## и заводится, только остыв до этого, °C

const REDLINE := 3900.0 ## Выше — перекрутка, об/мин
const REV_FREE := 10.0 ## Столько секунд перекрутки без последствий
const REV_SQUEAL := 10.0 ## и за столько следующих ремень начинает свистеть в полную силу; дальше счёт не растёт
const REV_BELT := 30.0 ## Новый ремень рвётся за столько секунд свиста
const REV_HEALTH := 0.5 / 150.0 ## Мотор теряет в секунду
const HEAT_WEAR_FROM := 120.0 ## Выше перегретый мотор теряет ресурс, °C
const HEAT_WEAR := 0.002 ## в секунду на каждый градус
const STALL_WEAR := 0.15 ## и один раз при остановке от перегрева
const SCALDING := 110 ## Горячее воду лить нельзя, °C
const QUENCH_WEAR := 0.1 ## Столько ресурса отнимает холодная вода

const SMOKES := 0.6 ## Ресурс, ниже которого мотор дымит и слабеет
const KNOCKS := 0.3 ## и ниже которого стучит и глохнет на холостых
const IDLE_RPM := 1100.0 ## Ниже без газа — холостые, об/мин
const IDLE_STALL := 6.0 ## Столько изношенный держится на холостых, с
const START_TIME := Vector2(0.5, 2.5) ## Сколько крутить стартером исправный и почти мёртвый мотор, с
const MEND_COLD := 60 ## Мотор латают, только когда он холоднее, °C
const MENDED := 0.5 ## и до такого ресурса

const SUMP := 5.8 ## Картер, л
const OIL_DENSITY := 0.9 ## кг/л
const OIL_BURN := Vector2(1.0 / 1800.0, 1.0 / 300.0) ## Доля картера в секунду: у порога SMOKES и у почти мёртвого мотора
const OIL_REV := 0.01 ## При перекрутке, как только кончились REV_FREE секунд, доля в секунду
const OIL_HEAT := 0.001 ## Выше HEAT_WEAR_FROM, доля в секунду на каждый градус
const OIL_LOW := 0.4 ## Меньше — предупреждение водителю
const OIL_DRY := 0.25 ## Меньше — давления нет
const DRY_WEAR := Vector2(1.0 / 600.0, 1.0 / 60.0) ## Без давления мотор теряет ресурса в секунду: у порога OIL_DRY и совсем без масла
const DRY_HEAT := 0.6 ## и греется сильнее: совсем без масла, °C/с
const DRY_RPM := 2250.0 ## Оба числа — для этих оборотов, дальше пропорционально

const CRANK := 0.04 ## Заряд на один пуск
const CRANK_MIN := 0.1 ## С меньшим зарядом стартер не крутит
const CHARGE_TIME := 300.0 ## Полная зарядка на средних оборотах, с
const CHARGE_RPM := 2250.0 ## На меньших оборотах заряжает медленнее
const DRAIN_TIME := 360.0 ## Без генератора зажигание съедает полный заряд, с
const LAMP_TIME := 1800.0 ## Фары при заглушенном моторе съедают полный заряд, с
const CLUTCH_ENERGY := 140000.0 ## Трение, которое раскалит холодный диск сцепления докрасна, Дж
const CLUTCH_COOLING := 12.0 ## Диск остывает втрое за столько секунд, почти совсем — за 35
const CLUTCH_HOT := 0.5 ## С этого нагрева он горит: изнашивается и держит хуже
const CLUTCH_COOL := 0.3 ## а ниже этого про новый перегрев водителю скажут снова
const CLUTCH_BURN := 36.0 ## Новый диск, раскалённый докрасна, сгорает за столько секунд
const CLUTCH_WORN := 0.5 ## Исправность, до которой износ почти не заметен
## Доля момента, которую держит сгоревший, изношенный до CLUTCH_WORN и новый диск,
const CLUTCH_GRIP := Vector3(0.08, 0.45, 1.0)
const CLUTCH_FADE := Vector2(0.1, 0.6) ## и сколько от неё остаётся у раскалённого докрасна: сгоревшего и целого
const NEW_ENGINE := 0xFFFF ## Новый двигатель с полным картером, см. pack_engine
const RPM_STEP := 20.0 ## Точность оборотов в сети, об/мин

var fuel := FUEL_START ## л
var water := SYSTEM ## л
var temp := AIR ## °C
var radiator := 1.0 ## Исправность, 0..1
var overheated := false ## Заглох от перегрева и ещё не остыл
var health := 1.0 ## Ресурс мотора: 1 — новый, 0 — заклинил
var belt := 1.0 ## Исправность ремня, 0 — порвался
var charge := 1.0 ## Заряд аккумулятора, 0..1
var over_rev := 0.0 ## Накопленная перекрутка, с
var oil := 1.0 ## Масло, доля полного картера
var clutch := 1.0 ## Исправность сцепления, 0 — диск сгорел
var clutch_heat := 0.0 ## Нагрев сцепления, 0..1
var idle_time := 0.0 ## Сколько изношенный мотор уже тянет на холостых, с


## power — мощность мотора, Вт; speed — скорость машины, м/с; gas — педаль, 0..1.
func step(dt: float, running: bool, power: float, rpm: float, speed: float, has_radiator: bool, fuel_rate := 1.0,
		has_belt := true, gas := 0.0) -> void:
	var kw := power / 1000.0
	var heat := 0.0
	var cooling := SELF_COOLING
	if running:
		var per_hour := maxf(kw * FUEL_PER_KWH / 1000.0 / FUEL_DENSITY, FUEL_IDLE)
		fuel = maxf(fuel - per_hour / 3600.0 * fuel_rate * dt, 0.0)
		heat = HEAT_BASE + HEAT_IDLE * rpm / 800.0 + HEAT_POWER * kw + DRY_HEAT * dryness() * rpm / DRY_RPM
		if has_radiator and has_belt:  # помпу и вентилятор крутит ремень, пока мотор работает
			var open := clampf(inverse_lerp(THERMOSTAT.x, THERMOSTAT.y, temp), 0.0, 1.0) ** 2
			var wet := clampf(inverse_lerp(WATER_WORKS.x, WATER_WORKS.y, water_share()), 0.0, 1.0)
			cooling += (FAN_COOLING * (rpm / 4000.0) ** 0.8 + WIND_COOLING * absf(speed)) * open * wet * radiator
	temp += (heat - cooling * (temp - AIR)) * dt
	if has_radiator:
		var lost := BOIL_RATE * maxf(temp - BOIL, 0.0)
		if is_leaking():
			lost += LEAK_RATE / 60.0 * (1.0 - radiator)
		water = maxf(water - lost * dt, 0.0)
	else:
		water = 0.0
	_wear(dt, running, rpm, has_belt, gas)
	if temp >= STALL:
		if not overheated:
			_hurt(STALL_WEAR)
		overheated = true
	elif temp < RESTART:
		overheated = false


func fuel_share() -> float:
	return fuel / TANK


func water_share() -> float:
	return water / SYSTEM


## Чего не хватает охлаждению: 0 — всё есть, 1 — мало воды, 2 — нет воды, 3 — нет радиатора. Считаем по байту: у всех ответ один.
func coolant_lack(has_radiator: bool) -> int:
	var share := share_byte(water_share()) / 255.0
	return 3 if not has_radiator else 2 if share < WATER_WORKS.x else 1 if share < WATER_WORKS.y else 0


func is_leaking() -> bool:
	return radiator < LEAK_BELOW


## Доля тяги, которая осталась у горячего и изношенного мотора.
func strength() -> float:
	var worn := lerpf(0.8, 1.0, clampf(inverse_lerp(KNOCKS, SMOKES, health), 0.0, 1.0)) if health > KNOCKS else lerpf(0.5, 0.8, health / KNOCKS)
	return worn * lerpf(1.0, 0.5, clampf(inverse_lerp(WEAK.x, WEAK.y, temp), 0.0, 1.0))


# ---------------------------------------------------------------- Износ

func _hurt(amount: float) -> void:
	health = maxf(health - amount, 0.0)


func _wear(dt: float, running: bool, rpm: float, has_belt: bool, gas: float) -> void:
	count_revs(dt, running, rpm)
	idle_time = idle_time + dt if running and health < KNOCKS and gas < 0.05 and rpm < IDLE_RPM else 0.0
	if not running:
		return
	if rpm > REDLINE and over_rev > REV_FREE:
		_hurt(REV_HEALTH * dt)
		if has_belt:
			belt = maxf(belt - dt / REV_BELT, 0.0)
	_hurt(HEAT_WEAR * maxf(temp - HEAT_WEAR_FROM, 0.0) * dt)
	_use_oil(dt, rpm)
	if has_belt:
		charge = minf(charge + minf(rpm / CHARGE_RPM, 1.0) / CHARGE_TIME * dt, 1.0)
	else:
		charge = maxf(charge - dt / DRAIN_TIME, 0.0)


## Исправный мотор масло не тратит. Без давления он изнашивается.
func _use_oil(dt: float, rpm: float) -> void:
	var lost := OIL_HEAT * maxf(temp - HEAT_WEAR_FROM, 0.0)
	if health < SMOKES:
		lost += lerpf(OIL_BURN.x, OIL_BURN.y, 1.0 - health / SMOKES)
	if rpm > REDLINE and over_rev > REV_FREE:
		lost += OIL_REV
	oil = maxf(oil - lost * dt, 0.0)
	if is_dry():
		_hurt(lerpf(DRY_WEAR.x, DRY_WEAR.y, dryness()) * rpm / DRY_RPM * dt)


## Масла мало, пора долить. Как и is_dry, считаем по байту: у владельца и остальных ответ один.
func is_oil_low() -> bool:
	return share_byte(oil) / 255.0 < OIL_LOW


## Масла так мало, что давления нет.
func is_dry() -> bool:
	return share_byte(oil) / 255.0 < OIL_DRY


## Насколько не хватает масла до порога давления: 0 — хватает, 1 — картер пуст.
func dryness() -> float:
	return clampf(1.0 - oil / OIL_DRY, 0.0, 1.0)


## Счёт перекрутки. Чужая копия машины ведёт его сама по пришедшим оборотам, поэтому свист слышат все.
func count_revs(dt: float, running: bool, rpm: float) -> void:
	over_rev = clampf(over_rev + (dt if running and rpm > REDLINE else -dt / 3.0), 0.0, REV_FREE + REV_SQUEAL)


## Как сильно свистит ремень, 0..1.
func squeal(rpm: float) -> float:
	return clampf((over_rev - REV_FREE) / REV_SQUEAL, 0.0, 1.0) if rpm > REDLINE else 0.0


## 0 — исправен, 1 — дымит, 2 — стучит, 3 — заклинил.
func wear_stage() -> int:
	return 3 if health <= 0.0 else 2 if health < KNOCKS else 1 if health < SMOKES else 0


## Сколько держать стартер, с. Десятые доли: у владельца и остальных должно выйти одно число.
func start_time() -> float:
	return snappedf(lerpf(START_TIME.x, START_TIME.y, clampf(1.0 - health / SMOKES, 0.0, 1.0)), 0.1)


## Хватает ли заряда на стартер. Считаем по байту, чтобы у владельца и остальных ответ был один.
func can_crank() -> bool:
	return share_byte(charge) / 255.0 >= CRANK_MIN


func crank() -> void:
	charge = maxf(charge - CRANK, 0.0)


## Свет при заглушенном моторе. share — сколько тока берут лампы, доля от фар (CarLights.load_share).
func use_lamps(dt: float, running: bool, share: float) -> void:
	if not running:
		charge = maxf(charge - share * dt / LAMP_TIME, 0.0)


## Мотор раскалён: холодная вода ему навредит.
func is_scalding() -> bool:
	return roundi(temp) > SCALDING


func quench() -> void:
	_hurt(QUENCH_WEAR)


## power — мощность трения диска сцепления, Вт.
func heat_clutch(dt: float, power: float) -> void:
	clutch_heat = clampf(clutch_heat + (power / CLUTCH_ENERGY - clutch_heat / CLUTCH_COOLING) * dt, 0.0, 1.0)
	clutch = maxf(clutch - _clutch_glow() / CLUTCH_BURN * dt, 0.0)


## Насколько раскалён горящий диск: 0 — только начал гореть, 1 — докрасна.
func _clutch_glow() -> float:
	return clampf(inverse_lerp(CLUTCH_HOT, 1.0, clutch_heat), 0.0, 1.0)


## Какую долю момента держит диск, изношенный и горячий.
func clutch_grip() -> float:
	var worn := minf(clutch / CLUTCH_WORN, 1.0)
	var cold := lerpf(CLUTCH_GRIP.x, CLUTCH_GRIP.y, worn) if worn < 1.0 else remap(clutch, CLUTCH_WORN, 1.0, CLUTCH_GRIP.y, CLUTCH_GRIP.z)
	return cold * lerpf(1.0, lerpf(CLUTCH_FADE.x, CLUTCH_FADE.y, worn), _clutch_glow())


## Снятый двигатель: младший байт — ресурс, следующий — масло.
func pack_engine() -> int:
	return share_byte(health) | share_byte(oil) << 8


## Поставили другой двигатель (bits из pack_engine): он холодный.
func new_engine(bits: int) -> void:
	health = (bits & 255) / 255.0
	oil = (bits >> 8 & 255) / 255.0
	temp = AIR
	overheated = false
	over_rev = 0.0
	idle_time = 0.0


## Удар передком: на сколько он изменил скорость машины, м/с. До 2 радиатор цел, 8 разбивают новый насовсем.
static func crash_damage(change: float) -> float:
	return clampf(inverse_lerp(2.0, 8.0, change), 0.0, 1.0)


## По байту: топливо, вода, температура (7 бит от 20 °C, старший бит — заглох от перегрева), радиатор.
func pack() -> int:
	return share_byte(fuel_share()) | share_byte(water_share()) << 8 \
			| (clampi(roundi(temp - AIR), 0, 127) | int(overheated) << 7) << 16 | share_byte(radiator) << 24


func unpack(bits: int) -> void:
	fuel = (bits & 255) / 255.0 * TANK
	water = (bits >> 8 & 255) / 255.0 * SYSTEM
	temp = AIR + (bits >> 16 & 127)
	overheated = bits >> 23 & 1 == 1
	radiator = (bits >> 24 & 255) / 255.0


## По байту: ресурс мотора, ремень, заряд и обороты.
func pack_wear(rpm: float) -> int:
	return share_byte(health) | share_byte(belt) << 8 | share_byte(charge) << 16 | clampi(roundi(rpm / RPM_STEP), 0, 255) << 24


func unpack_wear(bits: int) -> void:
	health = (bits & 255) / 255.0
	belt = (bits >> 8 & 255) / 255.0
	charge = (bits >> 16 & 255) / 255.0


## По байту: масло, сцепление и его нагрев.
func pack_extra() -> int:
	return share_byte(oil) | share_byte(clutch) << 8 | share_byte(clutch_heat) << 16


func unpack_extra(bits: int) -> void:
	oil = (bits & 255) / 255.0
	clutch = (bits >> 8 & 255) / 255.0
	clutch_heat = (bits >> 16 & 255) / 255.0


static func packed_rpm(bits: int) -> float:
	return (bits >> 24 & 255) * RPM_STEP


## Доля в процентах для игрока. Ноль — только у мёртвого.
static func percent(share: float) -> int:
	return maxi(roundi(share * 100.0), int(share > 0.0))


## Вверх, чтобы ноль значил ровно «пусто». Упакованное второй раз не меняется.
static func share_byte(share: float) -> int:
	return clampi(ceili(share * 255.0 - 0.0001), 0, 255)
