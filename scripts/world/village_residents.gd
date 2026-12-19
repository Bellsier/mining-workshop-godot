extends RefCounted
## Village residents (23.9, B.4): who is in the village, where each one is in the day, and what they say.
## Pure functions of the save and the clock. Positions are never saved: a resident's place follows the game
## hour (one game day = 900 active seconds), so loading a game never moves anyone. Names, characters, bonds and
## lines are provisional data (data/residents.json). Talking changes only the bond count (state.residents).

const DATA_PATH := "res://data/residents.json"
const DAY_SECONDS := 900.0

static var _data: Dictionary = {}

static func data() -> Dictionary:
	if _data.is_empty():
		_data = JSON.parse_string(FileAccess.get_file_as_string(DATA_PATH))
	return _data

static func roster() -> Array:
	return data().residents

static func find(id: String) -> Dictionary:
	for r: Dictionary in roster():
		if r.id == id:
			return r
	return {}

## Game hour (0..24) of an active-seconds count.
## The village clock: a game day (900 active seconds) starts at day_starts_at o'clock, so a new game opens in
## the morning with people about.
static func hour_of(active_seconds: float) -> float:
	return fmod(fmod(active_seconds, DAY_SECONDS) / float(data().hour_seconds) + float(data().get("day_starts_at", 0)), 24.0)

static func day_of(active_seconds: float) -> int:
	return floori(active_seconds / DAY_SECONDS)

## Whether the resident lives in the village now. facts: {village: {id: true}, expedition: Dictionary,
## followup: bool}.
static func present(r: Dictionary, facts: Dictionary) -> bool:
	var rule: String = r.get("appear", "always")
	var kind := rule.get_slice(":", 0)
	var value := rule.get_slice(":", 1) if rule.contains(":") else ""
	match kind:
		"always": return true
		"village": return facts.get("village", {}).has(value)
		"expedition": return facts.get("expedition", {}).get(value, false) == true
		"followup": return facts.get("followup", false) == true
	return false

## The routine slot at an hour: [place, previous place, hours since the slot began].
static func slot(r: Dictionary, hour: float) -> Array:
	var routine: Array = r.routine
	var index := routine.size() - 1
	for i in routine.size():
		if hour >= float(routine[i][0]):
			index = i
	var prev: int = (index - 1 + routine.size()) % routine.size()
	var since := hour - float(routine[index][0])
	if since < 0.0:
		since += 24.0
	return [str(routine[index][1]), str(routine[prev][1]), since]

## Where a resident is (world units), or null when at home (indoors, not drawn). anchors: place name ->
## Vector2 (plaza, garden, workshop, museum, appraiser...). Between two places the resident walks for
## walk_hours; a place that does not exist yet counts as the plaza, then the workshop.
static func position(r: Dictionary, hour: float, anchors: Dictionary) -> Variant:
	var s := slot(r, hour)
	var here: Variant = _anchor(str(s[0]), anchors, r)
	var before: Variant = _anchor(str(s[1]), anchors, r)
	var walk := float(data().walk_hours)
	if here == null and before == null:
		return null
	if here == null:
		# Walking home: visible until the walk is over.
		return before if float(s[2]) < walk * 0.5 else null
	if before == null or float(s[2]) >= walk:
		return here
	return (before as Vector2).lerp(here, clampf(float(s[2]) / walk, 0.0, 1.0))

static func _anchor(place: String, anchors: Dictionary, r: Dictionary) -> Variant:
	if place == "home":
		return null
	var at: Variant = anchors.get(place, anchors.get("plaza", anchors.get("workshop")))
	if at == null:
		return null
	return (at as Vector2) + spot(str(r.id))

static var _spots: Dictionary = {}

## Each resident's own offset around a place (a 7 x 5 grid) so they never stand on one another. The cell comes
## from the id; when an earlier resident in the roster already has it, the next free cell is taken, so only the
## later of two colliding residents moves and everyone else keeps the spot they always had.
static func spot(id: String) -> Vector2:
	if _spots.is_empty():
		var used := {}
		var ids: Array = roster().map(func(r: Dictionary) -> String: return str(r.id))
		for rid: String in ids:
			var h := absi(hash(rid))
			var cell := (h % 7) + 7 * ((h / 7) % 5)
			while used.has(cell):
				cell = (cell + 1) % 35
			used[cell] = true
			_spots[rid] = Vector2(float(cell % 7 - 3) * 0.32, float(cell / 7 - 2) * 0.26)
	if _spots.has(id):
		return _spots[id]
	var h := absi(hash(id))
	return Vector2(float(h % 7 - 3) * 0.32, float((h / 7) % 5 - 2) * 0.26)

## Bond stage index for a number of days talked.
static func bond_stage(days: int) -> int:
	var stage := 0
	var marks: Array = data().bonds.days
	for i in marks.size():
		if days >= int(marks[i]):
			stage = i
	return stage

static func bond_name(stage: int) -> String:
	return str(data().bonds.names[clampi(stage, 0, data().bonds.names.size() - 1)])

## The line for a talk. Context lines (rumors and the two villages' reconciliation) take every other talk.
## story: the expedition record.
static func line(r: Dictionary, stage: int, talks: int, story: Dictionary) -> String:
	var context: Dictionary = r.get("context", {})
	var pick: Array = []
	for key: String in ["calibration", "accord", "rescued"]:
		if story.get(key, false) == true and context.has(key):
			pick = context[key]
			break
	if pick.is_empty() and story.get("rescued", false) != true and context.has("rumor"):
		pick = context.rumor
	if not pick.is_empty() and talks % 2 == 1:
		return str(pick[(talks / 2) % pick.size()])
	var lines: Array = r.lines.get(str(stage), r.lines["0"])
	return str(lines[talks % lines.size()])

## Cleans the saved bonds: {id: {"days": whole >= 0, "last": whole >= -1, "talks": whole >= 0}} for known ids.
static func clean(raw: Variant) -> Dictionary:
	var out := {}
	if not raw is Dictionary:
		return out
	for id: Variant in raw:
		if not id is String or find(id).is_empty() or not raw[id] is Dictionary:
			continue
		var b: Dictionary = raw[id]
		var entry := {}
		for key: String in ["days", "last", "talks"]:
			var v: Variant = b.get(key, 0 if key != "last" else -1)
			if (v is int or v is float) and is_finite(float(v)) and float(v) == floorf(float(v)) and float(v) >= (-1.0 if key == "last" else 0.0) and float(v) < 1e12:
				entry[key] = int(v)
		if entry.size() == 3:
			out[id] = entry
	return out
