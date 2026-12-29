extends RefCounted
## Rook's garage for The Run: the rides you can take out. Talk to Rook before
## the run to pick one (the host's pick goes for everyone).
##
## Handling numbers, all in metres and seconds:
##   top       top speed forward (m/s)          accel     m/s per second on full gas
##   brake     m/s per second on the brakes     reverse   top speed backwards
##   grip      how fast sideways slide dies away (bigger = sticks to the road)
##   hb_grip   grip with the handbrake on (low = the tail steps out)
##   turn      how fast she turns (rad/s at full lock at speed)
##   gears     upshift speeds (m/s); the gearbox is automatic
##   hp        armour; length / width the collision box
##   seats     passenger seats (vehicle-local, where you sit); the carrier has
##             its troop bay instead
##   eye       the driver's eye in the cab; wheel / dash for the cockpit
##   wheels    [x, [z, ...], radius, model]

const VEHICLES := {
	"carrier": {
		"name": "ROOK'S CARRIER", "kind": "Armoured troop carrier",
		"desc": "Slow and heavy. A walled bay for the whole squad and armour to spare.",
		"top": 15.5, "accel": 3.2, "brake": 7.0, "reverse": 4.0, "grip": 7.5, "hb_grip": 2.6, "turn": 0.7,
		"gears": [4.5, 8.5, 12.5], "hp": 500.0, "length": 7.2, "width": 2.7, "rpm_max": 4200.0,
		"eye": Vector3(-0.55, 2.05, -2.55), "seats": [],
		"paint": Color(0.02, 0.022, 0.025), "engine_pitch": 0.32,
	},
	"scorcher": {
		"name": "THE SCORCHER", "kind": "Blown muscle car",
		"desc": "A supercharged V8 with a ram bar. Fast, loud and loose: the tail loves to slide.",
		"top": 26.0, "accel": 6.5, "brake": 10.0, "reverse": 6.0, "grip": 5.2, "hb_grip": 1.2, "turn": 1.1,
		"gears": [7.0, 12.0, 17.0, 22.0], "hp": 280.0, "length": 4.9, "width": 2.0, "rpm_max": 7000.0,
		"eye": Vector3(-0.45, 1.24, 0.27), "seats": [Vector3(0.45, 0.25, 0.27), Vector3(-0.45, 0.32, 1.17), Vector3(0.45, 0.32, 1.17)],
		"model": "Scorcher_Body", "wheel": "Ride_Wheel", "wheel_scale": 1.1, "wheel_x": 0.86, "wheel_z": [-1.55, 1.5],
		"paint": Color(0.42, 0.12, 0.04), "engine_pitch": 0.55, "body_h": 0.95,
	},
	"vireo": {
		"name": "VIREO GT", "kind": "Sports coupe, 2+2",
		"desc": "The quickest thing in the garage, and it sticks to the road. Thin skin, though.",
		"top": 30.0, "accel": 8.0, "brake": 12.0, "reverse": 6.0, "grip": 8.5, "hb_grip": 1.8, "turn": 1.2,
		"gears": [8.0, 14.0, 19.0, 24.0, 27.5], "hp": 200.0, "length": 4.5, "width": 1.96, "rpm_max": 8500.0,
		"eye": Vector3(-0.42, 1.18, 0.32), "seats": [Vector3(0.42, 0.18, 0.32), Vector3(-0.42, 0.26, 1.17), Vector3(0.42, 0.26, 1.17)],
		"model": "Vireo_Body", "wheel": "Ride_Wheel", "wheel_scale": 1.0, "wheel_x": 0.84, "wheel_z": [-1.45, 1.4],
		"paint": Color(0.85, 0.87, 0.9), "engine_pitch": 0.7, "body_h": 0.85,
	},
	"mule": {
		"name": "THE MULE", "kind": "Open utility jeep",
		"desc": "Tough and simple. Everyone aboard can shoot over the sides.",
		"top": 20.0, "accel": 5.0, "brake": 9.0, "reverse": 5.0, "grip": 6.5, "hb_grip": 2.0, "turn": 1.0,
		"gears": [5.5, 10.0, 15.0], "hp": 360.0, "length": 4.2, "width": 1.9, "rpm_max": 5000.0,
		"eye": Vector3(-0.45, 1.42, -0.03), "seats": [Vector3(0.45, 0.42, -0.03), Vector3(-0.45, 0.47, 1.12), Vector3(0.45, 0.47, 1.12)],
		"model": "Mule_Body", "wheel": "Ride_Wheel_Big", "wheel_scale": 0.9, "wheel_x": 0.86, "wheel_z": [-1.35, 1.3],
		"paint": Color(0.22, 0.25, 0.15), "engine_pitch": 0.45, "body_h": 1.0,
	},
	"sandflea": {
		"name": "SANDFLEA", "kind": "Dune buggy",
		"desc": "Light, twitchy and happiest sideways. Hang on.",
		"top": 24.0, "accel": 7.0, "brake": 10.0, "reverse": 6.0, "grip": 4.6, "hb_grip": 1.0, "turn": 1.25,
		"gears": [7.0, 12.0, 18.0], "hp": 220.0, "length": 3.8, "width": 1.85, "rpm_max": 7500.0,
		"eye": Vector3(-0.38, 1.37, -0.03), "seats": [Vector3(0.38, 0.37, -0.03), Vector3(-0.38, 0.42, 0.77), Vector3(0.38, 0.42, 0.77)],
		"model": "Sandflea_Body", "wheel": "Ride_Wheel_Big", "wheel_scale": 1.0, "wheel_x": 0.85, "wheel_z": [-1.3, 1.25],
		"paint": Color(0.85, 0.55, 0.1), "engine_pitch": 0.6, "body_h": 0.75,
	},
}
const ORDER := ["carrier", "scorcher", "vireo", "mule", "sandflea"]


static func get_vehicle(id: String) -> Dictionary:
	return VEHICLES.get(id, VEHICLES["carrier"])


## The gear (1..n) a vehicle is in at `speed` m/s, -1 = reverse, 0 = neutral.
static func gear_at(v: Dictionary, speed: float, throttle: float) -> int:
	if speed < -0.3:
		return -1
	if absf(speed) < 0.3 and absf(throttle) < 0.1:
		return 0
	var g := 1
	for up in v["gears"]:
		if speed > float(up):
			g += 1
	return g


## Engine speed: climbs through each gear, drops on the upshift.
static func rpm_at(v: Dictionary, speed: float, throttle: float) -> float:
	var gears: Array = v["gears"]
	var g := gear_at(v, speed, throttle)
	var idle := 900.0
	var top := float(v["rpm_max"])
	if g <= 0:
		return idle + (top * 0.35 if g == 0 and throttle > 0.1 else 0.0) + absf(speed) * 300.0
	var lo := 0.0 if g == 1 else float(gears[g - 2])
	var hi := float(v["top"]) if g > gears.size() else float(gears[g - 1])
	var t := clampf((absf(speed) - lo) / maxf(hi - lo, 0.1), 0.0, 1.0)
	return lerpf(idle + top * 0.3 if g > 1 else idle, top * 0.95, t)
