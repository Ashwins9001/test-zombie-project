extends RefCounted
## Build-specific version info, read from res://version.json.
##
## version.json is the single source of truth: tools/stamp_build.py bumps the
## build number and writes the git commit and date into it before an export,
## and copies it next to the .exe as BUILD_INFO.txt. The menu shows it, the
## log prints it at start-up, and tests/run_tests.gd checks it's well formed.
##
## version     semantic version (MAJOR.MINOR.PATCH) of the game
## build       increases on every stamped build, never reused
## channel     "dev" for editor runs, "release" for exported builds
## commit      short git hash the build was made from
## save_format bump when settings.cfg / loadout keys change incompatibly

const PATH := "res://version.json"
static var _cache: Dictionary = {}


static func info() -> Dictionary:
	if _cache.is_empty():
		var f := FileAccess.open(PATH, FileAccess.READ)
		if f:
			var parsed: Variant = JSON.parse_string(f.get_as_text())
			if parsed is Dictionary:
				_cache = parsed
		if _cache.is_empty():
			_cache = {"version": "0.0.0", "build": 0, "channel": "unknown", "commit": "", "date": "", "save_format": 0}
	return _cache


static func version() -> String:
	return String(info().get("version", "0.0.0"))


static func build() -> int:
	return int(info().get("build", 0))


## "v2.2.0 build 14 (a1b2c3d)" - shown in the menu corner and the log.
static func label() -> String:
	var i := info()
	var s := "v%s build %d" % [version(), build()]
	if String(i.get("commit", "")) != "":
		s += " (%s)" % String(i["commit"])
	if String(i.get("channel", "")) == "dev":
		s += " dev"
	return s
