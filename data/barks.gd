## Voice lines for the survivor you play, male and female, spoken during play
## (player.gd bark()). Recorded offline by tools/gen_voices.py (Windows voices)
## into assets/voice, like every other line; with no recording the bark is skipped.
const LINES := {
	"male": {
		"reload": [["SURVIVOR M", "Reloading!"], ["SURVIVOR M", "Changing mags - cover me!"], ["SURVIVOR M", "Swapping out!"]],
		"kill": [["SURVIVOR M", "Got one."], ["SURVIVOR M", "Stay down."], ["SURVIVOR M", "That's another."], ["SURVIVOR M", "Scratch one."]],
		"hurt": [["SURVIVOR M", "I'm hit! I'm hit bad!"], ["SURVIVOR M", "Need a medic over here!"], ["SURVIVOR M", "Argh - that hurt."]],
		"horde": [["SURVIVOR M", "Here they come!"], ["SURVIVOR M", "Big wave incoming - get ready!"], ["SURVIVOR M", "Oh no. Listen to that."]],
		"down": [["SURVIVOR M", "I'm down! Somebody help me up!"]],
		"start": [["SURVIVOR M", "Okay. Feet on the ground. Let's move."]],
	},
	"female": {
		"reload": [["SURVIVOR F", "Reloading!"], ["SURVIVOR F", "Cover me, I'm reloading!"], ["SURVIVOR F", "Mag out!"]],
		"kill": [["SURVIVOR F", "Got it."], ["SURVIVOR F", "One less."], ["SURVIVOR F", "Not today."], ["SURVIVOR F", "Clear."]],
		"hurt": [["SURVIVOR F", "I'm hurt! I need help!"], ["SURVIVOR F", "They got me!"], ["SURVIVOR F", "Ugh - I'm bleeding."]],
		"horde": [["SURVIVOR F", "Incoming! A lot of them!"], ["SURVIVOR F", "Here comes the horde!"], ["SURVIVOR F", "Brace yourselves!"]],
		"down": [["SURVIVOR F", "I'm down! Get me up!"]],
		"start": [["SURVIVOR F", "Pod's dead. I'm walking from here."]],
	},
}
