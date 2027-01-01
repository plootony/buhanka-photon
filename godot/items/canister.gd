class_name Canister
extends PickupItem
## Канистра на 20 л. Содержимое меняет только владелец, то есть тот, кто её держит:
## наливает из бочки (props/fluid_source.gd) или в машину (Bukhanka.request_pour).

enum Fluid { NONE, FUEL, WATER, OIL }

const CAPACITY := 20.0 ## л
const EMPTY_MASS := 3.0 ## кг
const NAMES: Array[String] = ["", "бензин", "вода", "масло"]
const WITH: Array[String] = ["", "бензином", "водой", "маслом"]
const DENSITY: Array[float] = [0.0, EngineState.FUEL_DENSITY, 1.0, EngineState.OIL_DENSITY]
const COLORS: Array[Color] = [Color(0.36, 0.38, 0.34), Color(0.7, 0.12, 0.08), Color(0.1, 0.3, 0.7), Color(0.8, 0.62, 0.06)]

var net_fluid := Fluid.NONE:
	set(v):
		if net_fluid == v:
			return
		net_fluid = v
		_refresh()
var net_amount := 0.0: ## л
	set(v):
		if net_amount == v:
			return
		net_amount = v
		_refresh()

var _paint := StandardMaterial3D.new()


func _ready() -> void:
	super()
	($Mesh as MeshInstance3D).material_override = _paint
	_refresh()


func _refresh() -> void:
	mass = EMPTY_MASS + net_amount * DENSITY[net_fluid]
	_paint.albedo_color = COLORS[net_fluid]
	var amount := String.num(net_amount, 1).trim_suffix(".0").replace(".", ",")
	display_name = "канистру с %s (%s л)" % [WITH[net_fluid], amount] if net_fluid != Fluid.NONE else "пустую канистру"


static func packed(fluid: Fluid, amount: float) -> PackedByteArray:
	var out := PackedByteArray([fluid, 0, 0, 0, 0])
	out.encode_float(1, amount)
	return out


func pack() -> PackedByteArray:
	return packed(net_fluid, net_amount)


func unpack(state: PackedByteArray) -> void:
	net_fluid = state[0] as Fluid
	net_amount = state.decode_float(1)


## Сколько налито, снаружи не видно.
func look_key(state: PackedByteArray) -> Variant:
	return state[0]


func fill(fluid: Fluid) -> void:
	net_fluid = fluid
	net_amount = CAPACITY


## Оставить столько литров.
func leave(amount: float) -> void:
	net_amount = amount if amount > 0.02 else 0.0
	if net_amount == 0.0:
		net_fluid = Fluid.NONE


## Державший вышел из игры, не убавив канистру. Владение только что получено, поэтому не сразу.
func leave_later(amount: float) -> void:
	await Net.settle_authority()
	if is_inside_tree() and sync.has_authority():
		leave(minf(net_amount, amount))
