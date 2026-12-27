class_name RobotDriver
extends RefCounted
## Водитель для бота и автотестов: сам переключает передачи. Машина о нём не знает.
## input — как override_input, но «назад» при движении вперёд тормозит, а после остановки включает заднюю.

var on := true ## false — передачи не трогает, педали передаёт как есть
var _gear := 0 ## Передача тик назад
var _lock := 0.0 ## Сколько ещё не переключать самому после смены передачи, с


## Звать каждый тик перед физикой машины.
func drive(car: UazBody, input: Vector3, dt: float) -> void:
	if on:
		if input.x < -0.05 and car.speed < 0.6 and car.gear > 0:
			_go_to(car, -1)
		elif input.x > 0.05 and car.speed > -0.6 and car.gear < 1:
			_go_to(car, 1)
		if car.gear != _gear:
			_lock = 1.1
		_gear = car.gear
		_lock = maxf(_lock - dt, 0.0)
		if car.gear > 0 and _lock <= 0.0:
			_pick(car)
		if car.gear == -1:
			input.x = -input.x
	car.override_input = input


func _go_to(car: UazBody, gear: int) -> void:
	while car.gear != gear and car.shift(signi(gear - car.gear)) == "":
		pass


func _pick(car: UazBody) -> void:
	# Решаем по скорости машины, а не колёс: иначе при буксовании коробка уйдёт вверх.
	var wheel_rpm := absf(car.speed) / car.wheel_radius * UazBody.RAD_TO_RPM
	var rpm := wheel_rpm * car.total_ratio(car.gear)
	var up_at := lerpf(2300.0, 3500.0, car.throttle)
	if rpm > up_at and car.gear < car.gears.size():
		car.shift(1)
	elif car.gear > 1:
		if rpm < lerpf(1100.0, 1700.0, car.throttle) and wheel_rpm * car.total_ratio(car.gear - 1) < up_at * 0.9:
			car.shift(-1)
