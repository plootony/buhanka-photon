class_name RoadPilot
extends RefCounted
## Едет по правой полосе дороги сам: для снимков, замеров и автотестов. Передачи переключает RobotDriver.

const LANE := 1.75 ## Середина правой полосы от оси дороги, м

var cruise := 50.0 / 3.6 ## С какой скоростью, м/с
var _robot := RobotDriver.new()


func drive(car: Bukhanka, delta: float) -> void:
	var at := car.frame()
	var s := Land.road_s(car.global_position)
	# Смотрим на 1,1 с вперёд: руль нужен такой, чтобы дуга прошла через эту точку
	var reach := 7.0 + maxf(car.speed, 0.0) * 1.1
	var to := at.affine_inverse() * (Land.road_at(minf(s + reach, Land.road_length)) * Vector3(LANE, 0, 0))
	var base: float = car._hub[UazBody.RL].z - car._hub[UazBody.FL].z
	var want := atan(2.0 * base * to.x / to.length_squared())
	var limit := atan(base * car._grip_now * car.steer_grip_share * UazBody.G / maxf(car.speed * car.speed, 1.0)) + 0.02
	var bend := absf((at.basis.inverse() * Land.road_at(minf(s + 45.0, Land.road_length)).basis.z).x)
	var v := cruise * lerpf(1.0, 0.62, smoothstep(0.35, 0.9, bend))
	_robot.drive(car, Vector3(clampf((v - car.speed) * 0.35, -0.5, 0.9), clampf(want / minf(limit, deg_to_rad(car.max_steer_deg)), -1.0, 1.0), 0.0), delta)


## Поставить на правую полосу в s метрах от начала дороги, сразу на ходу. Мотор работает, передача — по скорости.
static func put(car: Bukhanka, s: float, kmh := 0.0) -> void:
	var t := Land.road_at(s)
	t.origin = t * Vector3(LANE, 0.45, 0)
	car.place(t)
	var v := kmh / 3.6
	car.linear_velocity = -t.basis.z * v
	car.speed = v
	car.steer = 0.0
	for i in 4:
		car.omega[i] = v / car.wheel_radius
	car.gear = 1
	while car.gear < car.gears.size() and v / car.wheel_radius * car.total_ratio(car.gear) * UazBody.RAD_TO_RPM > 2600.0:
		car.gear += 1
	car.engine_rpm = maxf(v / car.wheel_radius * car.total_ratio(car.gear) * UazBody.RAD_TO_RPM, car.idle_rpm)
