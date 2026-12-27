extends Node3D
## Контрольные лампы щитка: горящие накладки поверх погашенных значков, нарисованных на шкале (tools/make_cabin_face.py).
## Горят у всех игроков по тем же данным, что и приборы. Когда горит каждая — чистая функция ниже.
## Без тока (Bukhanka.has_power) не горит ни одна. Мотор завёлся — CHECK_TIME секунд горят все восемь, как в настоящей.
## «Тормоз !» и габариты горят только при этой проверке: больше их зажигать нечем.

const FUEL_LOW := 0.1 ## Доля бака
const TEMP_HIGH := EngineState.HOT ## °C
const CHARGE_LOW := 0.2 ## Доля заряда
const CHECK_TIME := 2.0 ## с

@onready var fuel: Node3D = $FuelLamp
@onready var temp: Node3D = $TempLamp
@onready var oil: Node3D = $OilLamp
@onready var battery: Node3D = $BatteryLamp
@onready var engine: Node3D = $EngineLamp
@onready var park: Node3D = $ParkLamp
@onready var brake: Node3D = $BrakeLamp
@onready var side: Node3D = $SideLamp

var _check := 0.0  # сколько ещё гореть всем
var _was_on := true  # машина, которую увидели уже заведённой, ламп не проверяет


func _process(delta: float) -> void:
	_check = maxf(_check - delta, 0.0)


static func fuel_lit(share: float) -> bool:
	return share < FUEL_LOW


static func temp_lit(degrees: float) -> bool:
	return degrees > TEMP_HIGH


## Мотор стоит, а водитель за рулём — как при включённом зажигании: давления ещё нет.
static func oil_lit(running: bool, driver: bool, pressure_low: bool) -> bool:
	return pressure_low if running else driver


## Нет зарядки или заряда мало.
static func battery_lit(running: bool, driver: bool, has_belt: bool, charge: float) -> bool:
	return charge < CHARGE_LOW or (not has_belt if running else driver)


## Мотор изношен до дыма; заклинивший — тоже: у него ресурс 0.
static func engine_lit(health: float) -> bool:
	return health < EngineState.SMOKES


func show_lamps(car: Bukhanka, fuel_share: float, degrees: float) -> void:
	var power := car.has_power()
	var driver := car.net_seats[0] != 0
	if car.engine_on and not _was_on:
		_check = CHECK_TIME
	_was_on = car.engine_on
	var all := car.engine_on and _check > 0.0
	fuel.visible = power and (all or fuel_lit(fuel_share))
	temp.visible = power and (all or temp_lit(degrees))
	oil.visible = power and (all or oil_lit(car.engine_on, driver, car.oil_pressure_low()))
	battery.visible = power and (all or battery_lit(car.engine_on, driver, car.has_part(Bukhanka.Part.BELT), car.motor.charge))
	engine.visible = power and (all or car.has_part(Bukhanka.Part.ENGINE) and engine_lit(car.engine_health()))
	park.visible = power and (all or car.is_parked())
	brake.visible = power and all
	side.visible = power and all
