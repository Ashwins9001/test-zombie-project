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
##   "holdout" - survive `waves` scripted waves (build barricades with B); then
##              the steel shutter at "blockade" rolls up
##
## Look and feel keys: "style" (street type), "backdrop" (skyline landmarks,
## see backdrop.gd), "sky_energy", "moon_color", "moon_energy", "ambient_color",
## "ground" (texture), "lightning" (storm flashes), "specials" (which special
## enemies the director sends, with weights), "barricades" (kits per player).
## "truck" = escort chapter; "helicopter" = the chapter ends on a hospital roof.
##
## "cutscene" lines play over the camera fly-through at the start of a chapter.
## "outro" lines play in the shelter once the beacon is lit (level._play_outro):
## the radio, and the recovered research logs of Dr. Ilse Maren from the Saint
## Veyra, which tell what the Bloom is a piece at a time.

const TITLE := "DARK MATTER"
const TAGLINE := "Tethys Colony. Day nine of the Bloom. Keep moving."

## The prologue: the story so far, shown before Chapter 1 on a new campaign.
const PROLOGUE := [
	["NARRATOR", "Forty years ago, humanity settled Tethys: an ocean world of storms and black glass, six weeks from Earth by warp."],
	["NARRATOR", "The research ship Saint Veyra came home from a dig on Mars carrying a sample nobody understood. It was warm. It turned toward the light."],
	["NARRATOR", "Nine days ago the Saint Veyra fell out of orbit onto Harrow Bay. What it carried got out. It grows in the dark, it glows, and it gets into people."],
	["NARRATOR", "We call them the Bloomed. The quarantine fleet fires on the city at dawn. You are a drop trooper, and your ship is going down."],
]

const CHAPTERS := [
	{
		"id": "lights_out",
		"subtitle": "Chapter 1",
		"title": "Lights Out",
		"pod_intro": true, # first-person dropship crash and ODST-style pod drop
		"office_floors": true, # ends in the five-storey Halvorsen field office
		"pod_pilot": ["PILOT", "We're hit! Losing the port engine - pods away, pods away! GO GO GO!"],
		"cutscene": [
			["NARRATOR", "Nine days ago the research ship Saint Veyra fell out of orbit onto Harrow Bay, the biggest city on Tethys colony."],
			["NARRATOR", "Whatever it was carrying is alive. It grows in the dark and it glows. It got into people. We call them the Bloomed."],
			["COMMAND", "...all remaining personnel: the evac hydrofoil Marigold is holding at Pier Six. Quarantine fleet fires on the city at dawn."],
		],
		"outro": [
			["COMMAND", "Beacon received. You're off the street. Catch your breath - you've got minutes, not hours."],
			["MAREN LOG", "\"Saint Veyra research log, Dr. Ilse Maren. The sample from the Tethys trench is warm to the touch. It turns towards the lab lamps like a flower.\""],
			["MARIGOLD", "Marigold here. Listen: Saint Veyra's survey team left a field cache in a cave on Mount Kell, right above the city. Prototype weapons. Combat serums."],
			["COMMAND", "Then you climb. There's a storm on the mountain. Climb anyway."],
		],
		"objective": "Reach the Halvorsen field office at the end of Kestrel Avenue",
		"seed": 1301,
		# The pod comes down on the Pier Six beachfront; you fight inland
		# through downtown to the office.
		"route": [
			{"len": 80.0, "turn": "right", "side": "", "style": "beach", "sea": -1.0},
			{"len": 60.0, "turn": "left", "side": ""},
			{"len": 55.0, "turn": "right", "side": "special", "special": "furnace"},
			{"len": 70.0},
		],
		"coast_start": true, # the sea is west of the first (beach) street
		"pier": true, # Pier Six juts out from the beach
		"ladder_chance": 0.85, # more ladders up the low blocks
		# Crash site: ash falling from the burning dropship, cold blue moonlight
		# against orange fires.
		"weather": "ash",
		"ambient_color": Color(0.26, 0.31, 0.42),
		"ambient_mult": 1.8,
		"exposure_mult": 1.3,
		"moon_color": Color(0.55, 0.7, 1.0),
		"shadow_tint": Vector3(0.72, 0.88, 1.18),
		"highlight_tint": Vector3(1.22, 0.95, 0.72),
		"smog_color": Color(0.3, 0.28, 0.27),
		"burning": 6,
		"style": "residential",
		"backdrop": ["skyline", "ship", "bridge", "searchlights", "aircraft", "cranes"],
		"specials": {"sporer": 2, "stalker": 1, "needler": 1, "phaser": 1, "hexer": 1, "skitter": 2, "shellback": 1},
		"smog": 0.4,
		"rain": false,
		"fog_color": Color(0.05, 0.09, 0.11),
		"fog_density": 0.022,
		"cars": 9,
		"lamp_spacing": 20.0,
		"rack": ["chainsword", "smg", "shotgun", "sniper", "rifle", "torch", "helion", "rocket", "akimbo_smg", "akimbo_revolver"],
		"events": [
			{"type": "line", "at": 40.0, "speaker": "MARIGOLD", "text": "That's Pier Six on your left. I couldn't hold it - they came up out of the surf. Get off the beach and head inland, downtown."},
			{"type": "swarm", "at": 62.0, "count": 12, "drops": 0, "speaker": "COMMAND", "text": "Movement on the sand! They're coming up off the beach - keep moving!"},
			{"type": "line", "at": 12.0, "speaker": "RADIO", "text": "Colony shelters are marked with a red beacon. Get your squad inside and light it so we can track you."},
			{"type": "scare", "at": 168.0, "kind": "lights"},
			{"type": "recorder", "at": 183.0, "speaker": "PILOT", "text": "Flight recorder, dropship Ashfall. Something hit us on approach - not a missile. It was alive. Whoever finds this: the infected are drawn to light. Keep yours low."},
			{"type": "line", "at": 193.0, "speaker": "GRAFFITI", "text": "\"THE GLOWING ONES SPIT. DON'T STAND STILL. DON'T GO DOWN THE DRAINS.\""},
			{"type": "scare", "at": 216.0, "kind": "window"},
			{"type": "boss", "at": 248.0, "boss": "shrieker", "blockade": 298.0,
				"after": "Fight up through the Halvorsen office and light the beacon on the top floor"},
			{"type": "line", "at": 308.0, "speaker": "COMMAND", "text": "Good kill. Sensors show the side streets are blocked, but security left armoury crates behind. Worth the detour."},
		],
	},
	{
		"id": "ascent",
		"subtitle": "Chapter 2",
		"title": "The Ascent",
		"cutscene": [
			["NARRATOR", "Mount Kell stands over Harrow Bay. Saint Veyra's survey team buried their best toys up there before the fall."],
			["MARIGOLD", "Follow the glacier trail to the summit. The snow will hide you - and it will hide them too."],
		],
		"outro": [
			["VESPER", "Mayday, mayday - gunship Corvid, down on the Calder Street Clinic roof. Took a needle through the shoulder. Is anyone on this channel?"],
			["COMMAND", "Vesper, Command. I have a squad coming down off Mount Kell. Hold tight - they're coming to you."],
			["MAREN LOG", "\"Day nine. The crew who went down to the trench came back... smiling. All of them asked to be taken to a hospital.\""],
		],
		"objective": "Climb Mount Kell to the Saint Veyra cache",
		"seed": 4421,
		# One long climb up the Kell glacier: the trail pitches uphill (about 6 degrees,
		# 25 m of height) all the way from base camp to the summit cave.
		"route": [
			{"len": 230.0},
		],
		"slope": 0.11,
		# A whiteout on the mountain: driving snow, white haze, howling wind
		# with gusts, spindrift streaming over the ground (level._tick_blizzard).
		"weather": "blizzard",
		"ambient_color": Color(0.5, 0.56, 0.68),
		"ambient_mult": 1.3,
		"exposure_mult": 1.15,
		"moon_color": Color(0.85, 0.92, 1.0),
		"shadow_tint": Vector3(0.85, 0.95, 1.2),
		"highlight_tint": Vector3(1.0, 1.02, 1.1),
		"style": "mountain",
		"backdrop": ["alpine", "windfarm", "aircraft", "pylons"],
		"specials": {"stalker": 3, "needler": 1, "wisp": 2, "berserker": 2, "screamer": 1, "hexer": 1, "skitter": 2, "shellback": 1},
		"smog": 0.0,
		"moon_energy": 0.3,
		"sky_energy": 0.5,
		"ground": "sand_01",
		"ground_tint": Color(0.9, 0.93, 1.0),
		"barricades": 2,
		"rain": false,
		"fog_color": Color(0.42, 0.47, 0.55),
		"fog_density": 0.016,
		"cars": 0,
		"burning": 0,
		"lamp_spacing": 30.0,
		"rack": ["rifle", "ak47", "auto_shotgun", "sniper"],
		"cave_rack": ["lance", "helion", "breaker", "furnace", "chainsword"],
		"deep_cave": true, # past the cache: Listener cavern and the survey control room (intel + beacon)
		"events": [
			{"type": "line", "at": 25.0, "speaker": "MARIGOLD", "text": "Follow the red flares. The survey team marked the trail before the storm took them."},
			{"type": "recorder", "at": 45.0, "speaker": "SURVEY LOG", "text": "Survey team K, day six. Storm's closing in. We've sealed the cache in the summit cave and frozen the door shut. If you're reading this, break the ice."},
			{"type": "line", "at": 80.0, "speaker": "MARIGOLD", "text": "There's a crevasse ahead. Hug the cliff on the ice ledge - or climb out if you fall in."},
			{"type": "avalanche", "at": 135.0},
			{"type": "line", "at": 100.0, "speaker": "MARIGOLD", "text": "Look down to your right - that's Harrow Bay's reservoir valley. Frozen solid. Keep climbing."},
			{"type": "line", "at": 150.0, "speaker": "RADIO", "text": "Cave's just above you. Whatever they sealed in there, it's yours now - and serums wear off, so time them."},
		],
	},
	{
		"id": "hospital",
		"subtitle": "Chapter 3",
		"title": "Mercy General",
		"cutscene": [
			["VESPER", "This is Vesper, gunship Corvid. I'm on the Calder Street Clinic roof with a needle through my shoulder. I can't hold the stick."],
			["VESPER", "There are people on the rooftops out there, flashing flares at me. I'm not leaving them. One of you flies - I'll talk you through it - the rest of you man the doors."],
			["COMMAND", "Pick them up, then put down on Mercy General. First quarantine ward. Whatever they carried in from the Saint Veyra never left - but it's the last shelter in the district."],
		],
		"outro": [
			["VESPER", "Mercy shelter, sealed. Five more souls breathing because of you. But the Corvid's out of fuel."],
			["MAREN LOG", "\"Day ten. The Bloom doesn't drown. It floats. It rides the tide up the coast, and nothing we have can stop the flood.\""],
			["ROOK", "...anybody on this channel? Rook, Harbour Freight. The city's gone. The last orbital lifter leaves from the Glass Flats survey station - three hundred klicks of open desert from here."],
			["ROOK", "I've got a war rig, half a tank and room in the back. Meet me at the south gate. Whoever's coming, come now."],
		],
		"objective": "Get into the Calder Street Clinic and climb to the gunship on the roof",
		"seed": 7717,
		"route": [
			{"len": 80.0, "turn": "left", "side": "special", "special": "lance"},
			{"len": 85.0},
		],
		"style": "hospital",
		"backdrop": ["skyline", "spire", "searchlights", "smoke", "aircraft", "cranes"],
		"specials": {"needler": 2, "stalker": 2, "wisp": 2, "sporer": 1, "phaser": 1, "berserker": 1, "hexer": 2, "skitter": 2, "shellback": 1},
		"smog": 0.42,
		"smog_color": Color(0.16, 0.22, 0.24),
		"ambient_color": Color(0.34, 0.39, 0.47),
		"ambient_mult": 1.5,
		"exposure_mult": 1.2,
		"helicopter": true,
		"rain": true,
		"lightning": true,
		"fog_color": Color(0.06, 0.07, 0.09),
		"fog_density": 0.024,
		"cars": 7,
		"burning": 2,
		"lamp_spacing": 20.0,
		"rack": ["helion", "rifle", "chainsword", "akimbo_smg", "akimbo_revolver"],
		"events": [
			{"type": "scare", "at": 30.0, "kind": "window"},
			{"type": "line", "at": 60.0, "speaker": "VESPER", "text": "I see your lights. The ambulance bay is crawling with them. Don't stop."},
			{"type": "scare", "at": 110.0, "kind": "lights"},
			{"type": "line", "at": 150.0, "speaker": "VESPER", "text": "Clinic stairwell is straight ahead. Four flights. Once you're up on the roof with me they lose interest - keep moving!"},
		],
	},
	{
		"id": "the_run",
		"subtitle": "Chapter 4",
		"title": "The Run",
		"cutscene": [
			["ROOK", "Welcome to the Glass Flats. The Saint Veyra's engines burned this whole desert into glass on the way down."],
			["ROOK", "The Bloomed out here are different. Faster. Hungrier. They hear the engine for miles and they will chase us all the way."],
			["ROOK", "Want the wheel? Climb into the cab and take it. Otherwise ride in the back and shoot anything that gets close. Lifter's waiting."],
		],
		"outro": [
			["COMMAND", "War rig in sight of the survey station. Lifter Halcyon is on the pad - engines hot. Get aboard, all of you."],
			["ROOK", "Not me. Somebody has to lead the horde away from that pad. Go. It was an honour driving you."],
			["MAREN LOG", "\"Day eight. The ship says we're falling. I've sealed the vault. If anyone finds this: it isn't a disease. It's a garden, and we are the soil.\""],
			["VESPER", "Halcyon's climbing. Look down - you can see Rook's dust trail heading into the dunes. Godspeed, Rook."],
		],
		"objective": "Cross the Glass Flats in Rook's war rig - keep it alive",
		"seed": 5521,
		"route": [
			{"len": 300.0, "turn": "right", "side": ""},
			{"len": 320.0, "turn": "left", "side": ""},
			{"len": 300.0},
		],
		"style": "wasteland",
		"ground": "sand_01",
		"ground_tint": Color(1.0, 0.9, 0.76),
		"backdrop": ["dunes", "carrier", "smoke", "windfarm", "aircraft", "pylons", "dustdevils"],
		"specials": {"runner": 4, "ravager": 2, "leaper": 3, "berserker": 1, "hexer": 2, "skitter": 2, "shellback": 1},
		"daylight": true,
		"sky": "desert_sky.hdr",
		"sky_energy": 3.2,
		"heat_haze": 0.8,
		"weather": "dust",
		"smog": 0.3,
		"smog_height": 3.0,
		"smog_color": Color(0.85, 0.68, 0.48),
		"ambient_color": Color(0.72, 0.6, 0.48),
		"rain": false,
		"fog_color": Color(0.86, 0.74, 0.58),
		"fog_density": 0.01,
		"cars": 0,
		"burning": 0,
		"lamp_spacing": 60.0,
		"vehicle": true, # keep the middle of the road clear for the rig
		"truck": {"start": 20.0, "speed": 11.0, "stops": [], "chase": true, "drivable": true},
		"rack": ["rocket", "torch", "rifle", "ak47", "akimbo_smg", "auto_shotgun"],
		"events": [
			{"type": "line", "at": 25.0, "speaker": "ROOK", "text": "Want to drive? The cab door's on the left - press E. Otherwise get in the back."},
			{"type": "line", "at": 40.0, "speaker": "ROOK", "text": "Here they come! Runners off the dunes - keep them off the sides!"},
			{"type": "line", "at": 200.0, "speaker": "ROOK", "text": "Ravagers! The big ones ram - shoot them before they hit the rig!"},
			{"type": "line", "at": 420.0, "speaker": "ROOK", "text": "Leapers in the glass! They jump the rig - watch the bed!"},
			{"type": "boss", "at": 600.0, "boss": "behemoth"},
			{"type": "line", "at": 860.0, "speaker": "ROOK", "text": "Survey station! I see the lifter! Hold on back there!"},
		],
	},
	{
		"id": "kestrel",
		"subtitle": "Chapter 5",
		"title": "Kestrel Station",
		"cutscene": [
			["NARRATOR", "The lifter Halcyon climbed out of the glass and into the dark. Four hours later it docked with Kestrel Station, two hundred kilometres over Tethys."],
			["NARRATOR", "Kestrel was supposed to be clean. Nobody aboard had touched the surface. But the station had taken in the first evacuation shuttles on day one, and nobody had checked the cargo."],
			["COMMAND", "Kestrel, this is Halcyon. You've got no lights in the core modules and something is banging on our docking hatch from the inside."],
			["VESPER", "There's a transfer ship on the far ring, the Long Night. Fuelled, pointed at Mars. Fight through the station and get aboard."],
		],
		"outro": [
			["VESPER", "Warp drive's hot. Course locked for Tharsis Deep. Hold onto something."],
			["COMMAND", "Long Night, you are clear. Punch it."],
			["VESPER", "Hatch sealed. Undocking. Whatever's still banging on that door can have the station."],
			["MAREN LOG", "\"The Saint Veyra wasn't a research ship. It was a sample return. It came from the Tharsis dig on Mars, and it brought the Bloom with it.\""],
			["COMMAND", "Long Night, your course is locked for Tharsis Deep. If the Bloom started there, maybe the answer is there too. Six weeks. Try to sleep."],
		],
		"objective": "Float through the station modules and reach the transfer ship on the far ring",
		"warp": true, # the ending is a warp jump from the command deck (level._play_warp)
		"seed": 9901,
		"route": [
			{"len": 70.0, "turn": "left", "side": "supplies"},
			{"len": 70.0, "turn": "right", "side": "special", "special": "breaker"},
			{"len": 80.0},
		],
		"style": "station",
		"space": true,
		"gravity": 0.22, # micro-gravity: long floating jumps, hold SPACE to thrust upward
		"ground": "concrete_wall_008",
		"ground_tint": Color(0.42, 0.45, 0.5), # dim gunmetal deck (white glossy was blinding)
		"ground_gloss": true,
		"backdrop": ["space", "galaxy", "debris", "aircraft", "ring"],
		"specials": {"wisp": 3, "phaser": 2, "stalker": 2, "screamer": 1, "hexer": 2, "skitter": 2, "shellback": 1},
		"floaters": 0.45, # share of the infected drifting weightless
		"zombie_kit": "astro", # the crew, still in their suits
		"daylight": false,
		"ambient_color": Color(0.3, 0.34, 0.4),
		"ambient_mult": 0.75,
		"exposure_mult": 0.78,
		"moon_color": Color(1.0, 0.97, 0.9),
		"moon_energy": 0.6,
		"rain": false,
		"fog_color": Color(0.35, 0.4, 0.48),
		"fog_density": 0.004,
		"cars": 0,
		"burning": 0,
		"lamp_spacing": 16.0,
		"rack": ["rifle", "akimbo_smg", "auto_shotgun", "helion", "chainsword", "akimbo_revolver"],
		"events": [
			{"type": "line", "at": 10.0, "speaker": "VESPER", "text": "Gravity's off in the core. Push off the walls, hold space for your suit thrusters, and watch the ceiling. They float too."},
			{"type": "scare", "at": 40.0, "kind": "drop"},
			{"type": "line", "at": 60.0, "speaker": "ROOK", "text": "Look out the window. That's home down there. That's what it looks like from up here."},
			{"type": "swarm", "at": 95.0, "count": 18, "drops": 6, "speaker": "COMMAND", "text": "Movement in the lab module! They're coming out of the racks!"},
			{"type": "line", "at": 130.0, "speaker": "GRAFFITI", "text": "\"IT GROWS IN THE AIR FILTERS. DON'T BREATHE.\""},
			{"type": "line", "at": 165.0, "speaker": "VESPER", "text": "Hull breach ahead. The pressure door won't open until the hull's sealed. There's an EVA harness by the door. Someone's going outside."},
			{"type": "eva", "at": 185.0, "blockade": 200.0},
			{"type": "swarm", "at": 210.0, "count": 20, "drops": 6},
			{"type": "line", "at": 225.0, "speaker": "VESPER", "text": "Airlock's green. Get in and light the docking beacon, I'll do the rest."},
		],
	},
	{
		"id": "tharsis",
		"subtitle": "Finale",
		"warp_intro": true, # the Long Night drops out of warp, lands, and you walk down the ramp
		"cracker_outro": true, # a warhead goes down the dig shaft and Mars breaks apart
		"title": "Red Silence",
		"cutscene": [
			["VESPER", "Dropping out of warp in three... two... one. Contact! Ground fire from the outpost - we're hit!"],
			["NARRATOR", "Six weeks after Kestrel, the Long Night came out of warp over Mars burning, and fell onto the Tharsis plateau beside the outpost called Tharsis Deep."],
			["VESPER", "Brace, brace, brace! Number two engine's gone - I can't hold her!"],
			["COMMAND", "You're down in one piece. Break open the weapons locker and take everything. The uplink mast is past the greenhouse domes - the dig is under it."],
		],
		"outro": [
			["COMMAND", "Uplink live. The dig logs are going out to every ship, every colony, every relay."],
			["VESPER", "Then let's finish it. The Long Night carries a Tharsis-class planet cracker. One warhead, down the dig shaft, into the core."],
			["COMMAND", "Authorised. God help us. Launch."],
			["MAREN LOG", "\"Final entry. The Bloom began here, under the ice of Mars, and it is spreading through every ship that leaves. If you can hear me: stop the flood at its source. Burn the garden. Don't let it reach another world.\""],
		],
		"objective": "Cross the outpost to the uplink mast and light the beacon",
		"seed": 7741,
		"route": [
			{"len": 75.0, "turn": "right", "side": "supplies"},
			{"len": 80.0, "turn": "left", "side": "special", "special": "furnace"},
			{"len": 85.0},
		],
		"style": "mars",
		"mars": true,
		"gravity": 0.38,
		"zombie_kit": "astro",
		"ground": "sand_01",
		"ground_tint": Color(0.82, 0.45, 0.28),
		"backdrop": ["mars", "domes", "aircraft", "dustdevils"],
		"specials": {"berserker": 2, "phaser": 2, "stalker": 2, "sporer": 2, "hexer": 2, "skitter": 2, "shellback": 1},
		"daylight": true,
		"sky": "desert_sky.hdr",
		"sky_energy": 2.0,
		"heat_haze": 0.0,
		"smog": 0.35,
		"smog_height": 4.0,
		"smog_color": Color(0.8, 0.5, 0.32),
		"ambient_color": Color(0.75, 0.52, 0.4),
		"moon_color": Color(1.0, 0.85, 0.7),
		"rain": false,
		"fog_color": Color(0.78, 0.5, 0.34),
		"fog_density": 0.014,
		"exposure_mult": 1.05,
		"cars": 3,
		"burning": 1,
		"lamp_spacing": 28.0,
		"rack": ["rifle", "ak47", "sniper", "akimbo_smg", "rocket", "chainsword", "akimbo_revolver"],
		"events": [
			{"type": "line", "at": 12.0, "speaker": "VESPER", "text": "Visibility's going. Stick to the lit path between the habs. And look up, you can see Phobos."},
			{"type": "scare", "at": 50.0, "kind": "drop"},
			{"type": "swarm", "at": 85.0, "count": 18, "drops": 6, "speaker": "ROOK", "text": "Suits! Dozens of them! Their visors are cracked and they're still breathing!"},
			{"type": "line", "at": 120.0, "speaker": "GRAFFITI", "text": "\"WE DUG TOO DEEP. IT WAS WAITING UNDER THE ICE.\""},
			{"type": "recorder", "at": 140.0, "speaker": "MAREN LOG", "text": "Tharsis dig, day two hundred. The thing under the ice is one organism, kilometres across. Every sample we ship out is a seed. God forgive us, we've been planting it."},
			{"type": "boss", "at": 165.0, "boss": "behemoth", "blockade": 215.0, "drop": "breaker", "eruption": true,
				"after": "Reach the uplink mast and light the beacon"},
			{"type": "swarm", "at": 225.0, "count": 22, "drops": 6},
			{"type": "line", "at": 245.0, "speaker": "COMMAND", "text": "Uplink mast dead ahead. Light it and we can finally tell everyone."},
		],
	},
]

const ENDING_CUTSCENE := [
	["MARIGOLD", "Pumps holding. Cast off, cast off!"],
	["NARRATOR", "The Marigold tears out of the harbour as the quarantine fleet's guns light up the clouds."],
]

const ENDING := "The Long Night climbs away from what is left of Mars.\nBehind you a planet comes apart in fire, and the garden that grew under its ice burns with it.\n\nTethys is lost. But the flood stops here.\n\nYou made it. This time."
