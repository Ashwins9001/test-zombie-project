extends RefCounted
## The story campaign: an ordered list of chapters. Each chapter is a straight,
## linear street level built from these settings (see level_builder.gd), plus
## story text and scripted events.
##
## Event types:
##   "line"   - a subtitle/radio message shown when any player passes z
##   "gate"   - crescendo: a locked gate at z; a panel opens it but starts a horde
##   "brute"  - spawns the Brute boss when a player passes z
##   "finale" - (last chapter) call the rescue boat, survive, then board it
##
## Players start at z = 0 and walk toward negative z. "length" is in metres.

const TITLE := "HARROW BAY"
const TAGLINE := "Four miles to the harbor. One boat. No second chances."

const CHAPTERS := [
	{
		"id": "lights_out",
		"subtitle": "Chapter 1",
		"title": "Lights Out",
		"intro": "Day nine. The power died three nights ago, and so did the last evacuation buses.\nThen the radio crackled: a boat leaves Harrow Bay harbor at dawn. Anyone who reaches the docks gets a seat.\nThe harbor is four miles south. Start walking.",
		"objective": "Reach the safe house at the end of Kestrel Avenue",
		"seed": 1301,
		"length": 200.0,
		"style": "residential",
		"rain": true,
		"fog_color": Color(0.05, 0.06, 0.08),
		"fog_density": 0.035,
		"cars": 9,
		"burning": 2,
		"lamp_spacing": 20.0,
		"events": [
			{"type": "line", "z": -15.0, "speaker": "RADIO", "text": "...this is Captain Reyes, harbor patrol. The Marigold departs at first light. Head south. Do not stop."},
			{"type": "line", "z": -90.0, "speaker": "GRAFFITI", "text": "\"THEY HEAR GUNSHOTS. KEEP MOVING.\""},
			{"type": "line", "z": -170.0, "speaker": "RADIO", "text": "Safe houses are marked with red lights. Rest, resupply, keep going."},
		],
	},
	{
		"id": "main_street",
		"subtitle": "Chapter 2",
		"title": "Main Street",
		"intro": "Downtown was the last place the army held. Their checkpoint still blocks Main Street, its gate sealed and running on a generator.\nStarting it will be loud. Everything in the city will hear it.",
		"objective": "Get through the military checkpoint",
		"seed": 2207,
		"length": 240.0,
		"style": "downtown",
		"rain": false,
		"fog_color": Color(0.07, 0.06, 0.06),
		"fog_density": 0.03,
		"cars": 12,
		"burning": 4,
		"lamp_spacing": 22.0,
		"events": [
			{"type": "line", "z": -20.0, "speaker": "RADIO", "text": "Checkpoint Delta is on emergency power. Start the generator and the gate opens... but it will draw every one of them for a mile."},
			{"type": "gate", "z": -130.0, "duration": 35.0, "objective_after": "Reach the safe house past the checkpoint"},
			{"type": "line", "z": -200.0, "speaker": "RADIO", "text": "If you made it past Delta, take the Route 9 overpass. It's the only way over the rail yards."},
		],
	},
	{
		"id": "overpass",
		"subtitle": "Chapter 3",
		"title": "The Overpass",
		"intro": "The Route 9 overpass is the only road over the rail yards. It is jammed with the cars of everyone who tried to leave before you.\nSomething big has been seen moving between them.",
		"objective": "Cross the Route 9 overpass",
		"seed": 3119,
		"length": 260.0,
		"style": "highway",
		"rain": true,
		"fog_color": Color(0.05, 0.055, 0.07),
		"fog_density": 0.04,
		"cars": 26,
		"burning": 5,
		"lamp_spacing": 30.0,
		"events": [
			{"type": "line", "z": -30.0, "speaker": "RADIO", "text": "Reyes here. We have reports of a large infected on Route 9. Do not engage. Run if you can."},
			{"type": "brute", "z": -130.0},
			{"type": "line", "z": -230.0, "speaker": "RADIO", "text": "The harbor gate is just past the off-ramp. Two hours to dawn."},
		],
	},
	{
		"id": "last_light",
		"subtitle": "Finale",
		"title": "Last Light",
		"intro": "The docks. Through the fog you can see the lights of the Marigold anchored offshore.\nReach the harbormaster's radio, call her in, and hold out until she reaches the pier.",
		"objective": "Find the harbormaster's radio at the end of the pier",
		"seed": 4441,
		"length": 160.0,
		"style": "harbor",
		"rain": true,
		"fog_color": Color(0.06, 0.07, 0.09),
		"fog_density": 0.045,
		"cars": 5,
		"burning": 3,
		"lamp_spacing": 24.0,
		"events": [
			{"type": "line", "z": -20.0, "speaker": "RADIO", "text": "This is the Marigold. We see your flares. Get to the harbormaster's radio on the pier and we'll come in."},
			{"type": "finale", "duration": 90.0},
		],
	},
]

const ENDING := "The Marigold pulls away from Harrow Bay as the sun comes up.\nBehind you the city burns quietly. Ahead: open water, and whatever is left of the world.\n\nYou made it. This time."
