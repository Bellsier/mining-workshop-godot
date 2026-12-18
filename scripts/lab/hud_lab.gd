extends RefCounted
## HUD LAB (branch claude/hud-compass-lab, docs/art/hud-compass-lab.md): a playable trial of the HUD agreed in
## docs/UI_DESIGN_GUIDE.md 2 and 9: no minimap, a mechanical compass at the top right, the bag and the map in slots
## at the bottom. Its colours, shapes and sizes are placeholders, not the final art.
## Opened with "--hud-lab" after "--" on desktop, or "?hud=lab" on the web. Without it nothing here changes the game.
##
## Options (desktop "--name=value" after "--", web "?name=value"):
##   world=small|1024   the trial world, made in memory (the main world, or the 1024 development world). Default small.
##   seed=<n>           its layout seed. Default 42.
##   slice=1            the start village slice (gfx_lab.gd) turns this HUD on too; hud=off shows the game's own there.
##   tunnel=open|closed whether the tunnel is already open (the land beyond can be walked to). Default open.
##
## The trial never saves: persistence is off, so saveVersion 1, slot:main and slot:preview-1024 are never touched.

const WorldState := preload("res://scripts/world/world_state.gd")

static var _options := {}
static var _parsed := false
## The one destination, kept across scene changes of one session: {id, name, at, reach} or {}. Never saved.
## (A 1024 region is the exception the game already has: it is also state.compass_goal, as the bag's picker sets it.)
static var goal := {}
static var goal_world: RefCounted


static func _parse() -> void:
	if _parsed:
		return
	_parsed = true
	var found := {}
	for arg in OS.get_cmdline_user_args():
		if arg == "--hud-lab":
			found["hud"] = "lab"
		elif arg.begins_with("--") and arg.contains("="):
			var pair := arg.trim_prefix("--").split("=", true, 1)
			found[pair[0]] = pair[1]
	if OS.has_feature("web"):
		for part in str(JavaScriptBridge.eval("location.search", true)).trim_prefix("?").split("&", false):
			var pair := part.split("=", true, 1)
			found[pair[0].uri_decode()] = pair[1].uri_decode() if pair.size() > 1 else ""
	if found.get("astra", "") == "1":
		found["slice"] = "1"
	if found.get("slice", "") == "1" and not found.has("hud"):
		found["hud"] = "lab" # the start village slice uses this HUD
	if found.get("hud", "") == "lab":
		_options = found


## Tests set the options directly (an empty dictionary turns the lab off).
static func configure(options: Dictionary) -> void:
	_parsed = true
	_options = options if options.get("hud", "") == "lab" else {}
	goal = {}
	goal_world = null


static func active() -> bool:
	_parse()
	return not _options.is_empty()


static func lab_world() -> Dictionary:
	var seed_text := str(_options.get("seed", "42"))
	var number := int(seed_text) if seed_text.is_valid_int() and int(seed_text) >= 0 else 42
	var large := str(_options.get("world", "")) == "1024"
	var world: RefCounted = WorldState.new_game(number, large, number)
	if large:
		world.seeded["size"] = WorldState.LARGE_SEEDED_SIZE
	if _options.get("tunnel", "") != "closed":
		world.unlock_tunnel()
	return world.to_dict()
