extends RefCounted
## The story campaign: an ordered list of chapters.
##
## Each chapter's map is a ROUTE: a list of street segments joined by
## intersections where the road turns left or right (see level_builder.gd).
## At an intersection the side you don't take can hold a dead-end alley ("side")
## with loot: "special" (a special weapon), "supplies", or "" (a wall).
##
## Events trigger when the furthest survivor has travelled `at` metres along
## the route:
##   "line"   - a subtitle/radio message
##   "scare"  - a jump scare: kind = "lights" | "window" | "drop"
##   "boss"   - a boss fight with an intro cutscene. "blockade" puts a wall of
##              Bloom growth further on that only dissolves when the boss dies.
##   "finale" - (last chapter) restart the ferry's pumps, then get aboard
##
## "cutscene" lines play over the camera fly-through at the start of a chapter.

const TITLE := "HARROW BAY"
const TAGLINE := "Tethys Colony. Day nine of the Bloom. Keep moving."

const CHAPTERS := [
	{
		"id": "lights_out",
		"subtitle": "Chapter 1",
		"title": "Lights Out",
		"cutscene": [
			["NARRATOR", "Nine days ago the research ship Saint Veyra fell out of orbit onto Harrow Bay, the biggest city on Tethys colony."],
			["NARRATOR", "Whatever it was carrying is alive. It grows in the dark and it glows. It got into people. We call them the Bloomed."],
			["COMMAND", "...all remaining personnel: the evac hydrofoil Marigold is holding at Pier Six. Quarantine fleet fires on the city at dawn."],
		],
		"objective": "Reach the shelter at the end of Kestrel Avenue",
		"seed": 1301,
		"route": [
			{"len": 60.0, "turn": "left", "side": ""},
			{"len": 55.0, "turn": "right", "side": "special", "special": "furnace"},
			{"len": 70.0},
		],
		"style": "residential",
		"rain": true,
		"fog_color": Color(0.05, 0.07, 0.08),
		"fog_density": 0.035,
		"cars": 9,
		"burning": 2,
		"lamp_spacing": 20.0,
		"rack": ["chainsword", "smg", "shotgun", "sniper", "rifle", "torch", "helion", "rocket"],
		"events": [
			{"type": "line", "at": 12.0, "speaker": "RADIO", "text": "Colony shelters are marked with a red beacon. Get your squad inside and light it so we can track you."},
			{"type": "scare", "at": 70.0, "kind": "lights"},
			{"type": "line", "at": 95.0, "speaker": "GRAFFITI", "text": "\"THE GLOWING ONES SPIT. DON'T STAND STILL. DON'T GO DOWN THE DRAINS.\""},
			{"type": "scare", "at": 118.0, "kind": "window"},
			{"type": "boss", "at": 150.0, "boss": "shrieker", "blockade": 200.0,
				"after": "Reach the shelter at the end of Kestrel Avenue"},
			{"type": "line", "at": 210.0, "speaker": "COMMAND", "text": "Good kill. Sensors show the side streets are blocked, but security left armoury crates behind. Worth the detour."},
		],
	},
	{
		"id": "main_street",
		"subtitle": "Chapter 2",
		"title": "The Nest",
		"cutscene": [
			["MARIGOLD", "This is the Marigold. Your route downtown is blocked. Something has grown across the street like a wall of flesh."],
			["COMMAND", "Saint Veyra's logs called it a 'matriarch node'. Kill the node and the growth it feeds dies with it."],
		],
		"objective": "Find a way through downtown",
		"seed": 2207,
		"route": [
			{"len": 55.0, "turn": "right", "side": "special", "special": "lance"},
			{"len": 85.0, "turn": "left", "side": "supplies"},
			{"len": 60.0},
		],
		"style": "downtown",
		"rain": false,
		"fog_color": Color(0.07, 0.08, 0.07),
		"fog_density": 0.03,
		"cars": 12,
		"burning": 4,
		"lamp_spacing": 22.0,
		"rack": ["shotgun", "rifle"],
		"events": [
			{"type": "scare", "at": 40.0, "kind": "drop"},
			{"type": "line", "at": 80.0, "speaker": "RADIO", "text": "Bio-readings are spiking ahead. That's her nest. Keep moving - don't let her pin you down."},
			{"type": "boss", "at": 98.0, "boss": "matriarch", "blockade": 148.0, "drop": "breaker",
				"after": "Reach the shelter past the nest"},
			{"type": "scare", "at": 185.0, "kind": "lights"},
		],
	},
	{
		"id": "overpass",
		"subtitle": "Chapter 3",
		"title": "The Overpass",
		"cutscene": [
			["NARRATOR", "Route 9 is the only road over the maglev yards. It is jammed with the cars of everyone who ran before you."],
			["COMMAND", "Thermal shows something huge moving between the wrecks. It used to be a transit driver. The Bloom kept feeding it."],
		],
		"objective": "Cross the Route 9 overpass",
		"seed": 3119,
		"route": [
			{"len": 80.0, "turn": "left", "side": ""},
			{"len": 90.0, "turn": "right", "side": "special", "special": "ripsaw"},
			{"len": 60.0},
		],
		"style": "highway",
		"rain": true,
		"fog_color": Color(0.05, 0.065, 0.07),
		"fog_density": 0.04,
		"cars": 26,
		"burning": 5,
		"lamp_spacing": 30.0,
		"rack": ["sniper", "auto_shotgun"],
		"events": [
			{"type": "line", "at": 20.0, "speaker": "RADIO", "text": "It charges in straight lines. Slide out of the way and let it hit a wall - then unload."},
			{"type": "scare", "at": 70.0, "kind": "drop"},
			{"type": "boss", "at": 125.0, "boss": "behemoth", "blockade": 182.0, "drop": "lance",
				"after": "Get off the overpass"},
			{"type": "line", "at": 240.0, "speaker": "RADIO", "text": "The harbor is past the off-ramp. Marigold has eyes on your beacon. Four hours to dawn."},
		],
	},
	{
		"id": "the_run",
		"subtitle": "Chapter 4",
		"title": "The Run",
		"cutscene": [
			["ROOK", "You the squad Marigold keeps yelling about? Name's Rook. Get in the back of the truck."],
			["ROOK", "I drive, you shoot. If they tear this thing apart, we all walk - and nobody walks out of here."],
			["ROOK", "Road's choked with wrecks. When I stop, you hop off and clear them. Fast."],
		],
		"objective": "Ride Rook's truck to the harbor - keep it alive",
		"seed": 5521,
		"route": [
			{"len": 110.0, "turn": "right", "side": "supplies"},
			{"len": 130.0, "turn": "left", "side": "special", "special": "ripsaw"},
			{"len": 110.0},
		],
		"style": "downtown",
		"rain": true,
		"fog_color": Color(0.05, 0.06, 0.07),
		"fog_density": 0.04,
		"cars": 10,
		"burning": 4,
		"lamp_spacing": 24.0,
		"vehicle": true, # keep the middle of the road clear for the truck
		"truck": {"start": 20.0, "speed": 6.0, "stops": [95.0, 228.0]},
		"rack": ["rocket", "torch", "rifle"],
		"events": [
			{"type": "line", "at": 40.0, "speaker": "ROOK", "text": "Keep them off the sides! Every claw on this armour is coming out of my paycheck!"},
			{"type": "line", "at": 150.0, "speaker": "ROOK", "text": "Hear that? Something big is following the engine noise."},
			{"type": "boss", "at": 262.0, "boss": "behemoth"},
			{"type": "line", "at": 340.0, "speaker": "ROOK", "text": "Harbor gate's ahead! Everybody off and into the shelter - I'll meet you at the pier!"},
		],
	},
	{
		"id": "last_light",
		"subtitle": "Finale",
		"title": "Pier Six",
		"cutscene": [
			["MARIGOLD", "Pier Six. We're tied up, but the Bloom got into the hull and the bilge pumps are dead. We're taking on water."],
			["MARIGOLD", "Restart all three pumps and we can run for the carrier. It will be loud. Everything in the city will come."],
		],
		"objective": "Get to the Marigold at the end of Pier Six",
		"seed": 4441,
		"route": [
			{"len": 55.0, "turn": "left", "side": "supplies"},
			{"len": 70.0},
		],
		"style": "harbor",
		"rain": true,
		"fog_color": Color(0.06, 0.08, 0.09),
		"fog_density": 0.045,
		"cars": 5,
		"burning": 3,
		"lamp_spacing": 24.0,
		"rack": ["rifle", "auto_shotgun"],
		"events": [
			{"type": "scare", "at": 35.0, "kind": "window"},
			{"type": "line", "at": 60.0, "speaker": "RADIO", "text": "Three pump stations on the pier. Hit them all. I'll spin up the engines when the last one's running."},
			{"type": "finale", "pumps": 3},
		],
	},
]

const ENDING_CUTSCENE := [
	["MARIGOLD", "Pumps holding. Cast off, cast off!"],
	["NARRATOR", "The Marigold tears out of Harrow Bay as the quarantine fleet's guns light up the clouds."],
	["NARRATOR", "Behind you the city glows teal in the fog, then white. Ahead: the carrier, and whatever is left of Tethys."],
]

const ENDING := "The Marigold tears out of Harrow Bay as the quarantine fleet opens fire.\nBehind you the city glows teal in the fog, then white. Ahead: the carrier, and whatever is left of Tethys.\n\nYou made it. This time."
