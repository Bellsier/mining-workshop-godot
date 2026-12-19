extends SceneTree
## ?astra=1: earlier pictures (round 2 hand-off, start village slice) keep their slots; Astra candidates fill only
## empty slots unless the catalog's "override" names them; without the earlier picture the candidate is the fallback.
const Manifest := preload("res://scripts/lab/art_manifest.gd")
const Lab := preload("res://scripts/lab/gfx_lab.gd")
const TEMP := "user://astra-priority-test"
var _failures: Array[String] = []
var _checks := 0


func _check(ok: bool, what: String) -> void:
	_checks += 1
	if not ok:
		_failures.append(what)
		printerr("FAIL: ", what)


func _files() -> Dictionary:
	var out := {}
	for key: String in Manifest.summary().sprites:
		out["sprites." + key] = str(Manifest.sprite(key).get("file", ""))
	for id: String in Manifest.PLACES:
		if not Manifest.place(id).is_empty():
			out["places." + id] = str(Manifest.place(id).file)
	for key: String in Manifest.summary().layers:
		out["layers." + key] = str(Manifest.layer(key).get("file", ""))
	for key: String in Manifest.summary().ground:
		out["ground." + key] = str(Manifest._ground[key].get("file", ""))
	return out


## A small catalog with the two vein candidates and "override" set (or no field when null), next to copies of
## their pictures in a temporary folder (catalog files must sit inside the catalog's folder).
func _catalog_copy(override: Variant) -> String:
	DirAccess.make_dir_recursive_absolute(TEMP)
	# Test-only entries: the shipped catalog need not list these two (their PNGs stay in the folder).
	var catalog := {"sprites": {}}
	for key in ["ore:iron:discovered", "ore:coal:discovered"]:
		var spec := {"file": "ore-%s-discovered.png" % key.get_slice(":", 1), "texel_scale": 2}
		catalog.sprites[key] = spec
		var picture := (load(Manifest.ASTRA_PATH.get_base_dir().path_join(str(spec.file))) as Texture2D).get_image()
		picture.save_png(TEMP.path_join(str(spec.file)))
	if override != null:
		catalog["override"] = override
	var path := TEMP.path_join("catalog.json")
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify(catalog))
	f.close()
	return path


func _load(manifest: String, astra: String) -> Array:
	Manifest.load_manifest(manifest)
	var before := _files()
	Manifest.load_slice()
	var slice := _files()
	Manifest.load_astra(astra)
	return [before, slice, _files()]


func _init() -> void:
	Lab.configure(Lab.slice_defaults({"slice": "1", "astra": "1"}))
	var catalog: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(Manifest.ASTRA_PATH))
	var keys := 0
	for part in ["sprites", "places", "ground"]:
		keys += (catalog.get(part, {}) as Dictionary).size()
	_check(catalog.get("override", []) is Array, "override is a list when present")

	# 1. As shipped: nothing earlier is covered, iron and coal veins keep the round 2 samples.
	var run := _load(Lab.manifest_path(), Manifest.ASTRA_PATH)
	var slice: Dictionary = run[1]
	var now: Dictionary = run[2]
	_check(Manifest.summary().errors.is_empty(), "no load errors " + str(Manifest.summary().errors))
	for key: String in slice:
		_check(now.get(key) == slice[key], "earlier picture kept: %s (%s, now %s)" % [key, slice[key], now.get(key)])
	_check(now.get("sprites.ore:iron:discovered") == "props/iron-sample.png", "iron vein from round 2")
	_check(now.get("sprites.ore:coal:discovered") == "props/coal-sample.png", "coal vein from round 2")
	_check(now.get("sprites.base") == "workshop.png", "workshop from the slice")
	_check(now.get("sprites.house") == "house.png", "house from the slice")
	var kept := Manifest.astra_kept()
	for slot: String in kept:
		_check(slice.has(slot), "kept only where an earlier picture exists: " + slot)
	_check(Manifest.summary().slice.astra_kept == kept, "summary names the kept slots")
	var filled := 0
	for part in ["sprites", "places", "ground"]:
		for key: String in catalog.get(part, {}):
			if not kept.has(part + "." + key):
				filled += 1
				_check(now.get(part + "." + key) == str(catalog[part][key].file), "candidate fills empty slot " + key)
	_check(filled + kept.size() == keys, "every candidate is either drawn or kept out")

	for zone in ["frost", "starlight", "moss", "mist", "canyon", "volcano"]:
		var tile := Manifest.ground_image("ground__" + zone, 2)
		_check(tile != null and tile.get_size() == Manifest.GROUND * 2, "zone ground from the catalog: " + zone)
	_check(Manifest.ground_image("ground", 2) == null, "the main meadow keeps the painted ground")

	# 2. No "override" field at all reads as an empty list.
	run = _load(Lab.manifest_path(), _catalog_copy(null))
	_check((run[2] as Dictionary).get("sprites.ore:iron:discovered") == "props/iron-sample.png", "missing override = empty list")

	# 3. A slot named in "override" takes the candidate.
	run = _load(Lab.manifest_path(), _catalog_copy(["sprites.ore:iron:discovered"]))
	_check(str((run[2] as Dictionary).get("sprites.ore:iron:discovered")).ends_with("ore-iron-discovered.png"), "override takes the candidate")
	_check((run[2] as Dictionary).get("sprites.ore:coal:discovered") == "props/coal-sample.png", "override is per slot")

	_check(Manifest.astra_kept() == ["sprites.ore:coal:discovered"], "the other slot is listed as kept")

	# 4. Without the round 2 hand-off the candidates are the fallback.
	run = _load("res://art/lab/missing/manifest.json", _catalog_copy([]))
	_check(str((run[2] as Dictionary).get("sprites.ore:iron:discovered")).ends_with("ore-iron-discovered.png"), "fallback when round 2 is absent")
	_check(str((run[2] as Dictionary).get("sprites.ore:coal:discovered")).ends_with("ore-coal-discovered.png"), "coal fallback")

	# 5. Not in the slice: the Astra catalog is not read at all.
	Manifest.load_manifest(Lab.manifest_path())
	Manifest.load_astra()
	_check(Manifest.ground_image("ground__frost", 2) == null, "zone ground needs the slice too")
	_check(Manifest.sprite("npc:merchant").is_empty() and Manifest.sprite("ore:iron:discovered").get("file") == "props/iron-sample.png", "astra needs the slice")

	for file in DirAccess.get_files_at(TEMP):
		DirAccess.remove_absolute(TEMP.path_join(file))
	if _failures.is_empty():
		print("ASTRA ART PRIORITY PASS (%d checks)" % _checks)
	quit(0 if _failures.is_empty() else 1)
