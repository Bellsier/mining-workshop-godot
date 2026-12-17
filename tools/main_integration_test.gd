extends SceneTree
## The main integration (claude/main-integration) in one isolated run, normal world unless stated:
## 1. the technology tree uses the seven B.2 fields and keeps every existing research;
## 2. bicycle and mine cart: refused before their study, then faster on the surface and in the tunnel;
##    the horse stays a large-world option;
## 3. an alternative recipe can be chosen in a craft hut, crafts there, and survives a save round trip;
## 4. the scientist cannot be freed before 결정 분리 장치, then can; a save already past the rescue stays;
## 5. the temple's real history is settled once in the normal world, never changed by replaying; its record
##    opens with the joint research table;
## 6. village residents: who is there from the start and after the two villages meet, where they stand in the
##    day, bonds that rise once a day by talking, bad saved bonds dropped, a save without them unchanged;
## 7. story texts follow the agreed canon (S1, S3);
## 8. sound: buses, volumes clamped, every region has music and ambience, a region change crossfades once.
##   godot --headless --path . --script res://tools/main_integration_test.gd
## Prints "MAIN INTEGRATION PASS (<checks> checks)" and exits 0, or lists failures and exits 1. Writes no save.

const Workshop = preload("res://scripts/workshop.gd")
const TechTree = preload("res://scripts/tech_tree.gd")
const World = preload("res://scripts/world/world_state.gd")
const Residents = preload("res://scripts/world/village_residents.gd")
const Audio = preload("res://scripts/audio/audio_director.gd")
const Regions = preload("res://scripts/expedition/regions.gd")
const Story = preload("res://scripts/world/region_story.gd")

var _failures := 0
var _checks := 0
var game: Node


func _initialize() -> void:
	call_deferred("_run")


func _check(ok: bool, what: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		printerr("MAIN INTEGRATION FAIL ", what)


func _fresh(source: Dictionary = {}) -> void:
	if is_instance_valid(game):
		game.queue_free()
	game = Workshop.new()
	game.persistence_enabled = false
	root.add_child(game)
	game.set_process(false)
	game._restore(source)


func _round_trip() -> Dictionary:
	var saved: Dictionary = JSON.parse_string(game.export_save())
	_fresh(saved.state)
	return saved.state


func _run() -> void:
	_fresh()
	# 1. fields
	var fields: Dictionary = TechTree.tree().fields
	_check(fields.values() == ["채굴", "제작", "운송", "고대", "동력", "건축", "생활"], "the seven B.2 fields: %s" % [fields.values()])
	_check(TechTree.problems(game._tables.recipes, game._tables.research, game.PREVIEW_STUDIES, game._tables.resources).is_empty(), "tree data sound")
	for id: String in game._tables.research:
		_check(TechTree.node(id).get("kind") == "research", "existing research %s is a research node" % id)

	# 2. travel
	_check(not game.change_travel("bike"), "no bicycle before its study")
	_check(not game.change_travel("horse"), "no horse in the normal world")
	_check(is_equal_approx(game.travel_speed(1.0, 1.0), 1.0), "walking speed 1.0")
	game.state.completed_research["bicycle"] = true
	_check(game.change_travel("bike"), "bicycle after its study")
	_check(is_equal_approx(game.travel_speed(1.0, 1.0), 1.35), "bicycle speed")
	var tunnel: Dictionary = game.WorldTerrainScript.tunnel(true)
	var inside := Vector2(float(tunnel.gate_x) + 0.5, float(tunnel.y))
	game.world.tunnel_unlocked = true
	_check(game.WorldTerrainScript.region_at(inside.x, inside.y) == "tunnel", "test point is in the tunnel")
	_check(game.travel_speed(inside.x, inside.y) < 1.4, "no mine cart before 광차 선로")
	game.state.completed_research["railCart"] = true
	_check(is_equal_approx(game.travel_speed(inside.x, inside.y), 1.8), "mine cart speed in the tunnel")
	var travel_state := _round_trip()
	_check(travel_state.travel_mode == "bike" and game.state.travel_mode == "bike", "bicycle kept by a save round trip")

	# 3. alternative recipe in a hut
	game.state.completed_research["manaFluxSmelting"] = true
	game.world.workshops.append({"id": "workshop_test", "x": 3, "y": 3, "level": 1, "recipeKey": null, "auto": false, "progress": null})
	game.state.inventory["iron"] = 10.0
	game.state.inventory["mana"] = 10.0
	game.state.inventory["coal"] = 0.0
	var steel_before := float(game.state.inventory.get("steel", 0))
	_check(game.set_hut_recipe("workshop_test", "manaFluxSteel"), "hut takes the alternative recipe")
	_check(game.craft_hut("workshop_test"), "hut starts the alternative recipe without coal")
	for i in 400:
		game._tick_huts()
	_check(float(game.state.inventory.steel) == steel_before + 1.0 and float(game.state.inventory.mana) == 8.0, "hut made steel from iron and mana")
	_round_trip()
	_check(game.hut_by_id("workshop_test").get("recipeKey") == "manaFluxSteel", "hut keeps the alternative recipe after a round trip")
	game.state.completed_research.erase("manaFluxSmelting")
	_check(not game.craft_hut("workshop_test"), "without the study the hut stands idle")

	# 4. scientist
	_fresh()
	game.world.tunnel_unlocked = true
	for key in ["forest_path", "signal", "crystal_open"]:
		game.world.expedition[key] = true
	_check(game.expedition_action("crystal", "shutter") != "" and game.world.expedition.has("alive"), "first look at the shutter finds the scientist alive")
	var refused: String = game.expedition_action("crystal", "shutter")
	_check(not game.world.expedition.has("rescued") and refused.contains("결정 분리 장치"), "cannot free before the separator: " + refused)
	game.state.completed_research["crystalSeparator"] = true
	game.expedition_action("crystal", "shutter")
	_check(game.world.expedition.has("rescued"), "freed with the separator")
	var old := {}
	for key in ["forest_path", "signal", "crystal_open", "alive", "rescued"]:
		old[key] = true
	_check(Regions.act("crystal", "shutter", old, false).begins_with("이미") and old.has("rescued"), "an old save past the rescue stays rescued")

	# 5. temple history in the normal world
	_fresh()
	game.world.tunnel_unlocked = true
	_check(not game.state.has("historic_event"), "a new normal game has no history yet")
	var first: Array[String] = ["pillar"]
	game.record_temple({}, first)
	var settled := str(game.state.get("historic_event", ""))
	_check(settled in ["mirror", "pillar"], "history settled at the first temple ending")
	var both: Array[String] = ["pillar", "mirror"]
	game.record_temple({}, both)
	_check(game.state.historic_event == settled, "replaying the temple never changes the history")
	_check(game._historic_notes().is_empty(), "the record waits for the joint research table")
	game.world.expedition["research"] = true
	game.world.expedition["rescued"] = true
	_check(not game._historic_notes().is_empty() and not game.historic_followup().is_empty(), "record and follow-up open in the normal world")
	_check(_round_trip().historic_event == settled, "history kept by a save round trip")

	# 6. residents
	_fresh()
	game._ensure_village()
	var here: Array = game.residents_view().map(func(r: Dictionary) -> String: return r.id)
	_check("merchant" in here and "gardener" in here and "smith" in here, "three villagers from the start: %s" % [here])
	_check(not "moss_crafter" in here and not "scientist" in here and not "survivor" in here, "the others come later")
	_check(is_equal_approx(Residents.hour_of(0.0), 6.0) and is_equal_approx(Residents.hour_of(900.0 * 2), 6.0), "each game day starts at 6 o'clock")
	_check(game.residents_view().any(func(r: Dictionary) -> bool: return r.at != null), "a new game has someone out and about")
	var merchant := Residents.find("merchant")
	var anchors: Dictionary = game.resident_anchors()
	_check(Residents.position(merchant, 3.0, anchors) == null, "at night the merchant is home")
	_check(Residents.position(merchant, 10.0, anchors) is Vector2, "by day the merchant is out")
	_check(Residents.position(merchant, 10.0, anchors) != Residents.position(merchant, 12.6, anchors), "the merchant moves in the day")
	game.state.active_seconds = 900 * 3 + 400
	var said: String = game.talk_resident("merchant")
	_check(said.begins_with("하람"), "talking gives a line: " + said)
	game.talk_resident("merchant")
	_check(int(game.state.residents.merchant.days) == 1 and int(game.state.residents.merchant.talks) == 2, "one bond day per day")
	game.state.active_seconds = 900 * 4 + 10
	game.talk_resident("merchant")
	game.state.active_seconds = 900 * 5 + 10
	said = game.talk_resident("merchant")
	_check(int(game.state.residents.merchant.days) == 3 and Residents.bond_stage(3) == 1, "bond grows over days")
	_check(game.talk_resident("scientist") == "", "a resident not here cannot be talked to")
	game.world.expedition["accord"] = true
	here = game.residents_view().map(func(r: Dictionary) -> String: return r.id)
	_check("moss_crafter" in here and "mist_engineer" in here, "the two villages visit after the meeting")
	var kept := _round_trip()
	_check(kept.residents.merchant.days == 3 and game.state.residents.merchant.days == 3, "bonds kept by a save round trip")
	var bad := kept.duplicate(true)
	bad["residents"] = {"merchant": {"days": -2, "last": 1, "talks": 1}, "nobody": {"days": 1, "last": 1, "talks": 1}, "smith": "x"}
	_fresh(bad)
	_check(game.state.residents.is_empty(), "bad bonds are dropped")
	_fresh()
	var plain: Dictionary = JSON.parse_string(game.export_save()).state
	_check(not plain.has("residents") and not plain.has("historic_event"), "a game that met nobody saves no new keys")

	# 7. canon texts
	_check(not str(Story.NOTES.ledger[1]).contains("고대 장인") and str(Story.NOTES.ledger[1]).contains("이끼숲 장인"), "S1 box makers are the moss artisans")
	_check(not str(Story.NOTES.incident[1]).contains("침식 유물"), "S3 the incident note blames no relic")
	var village_text := JSON.stringify(Regions.NOTES) + JSON.stringify(Regions.ROOMS)
	_check(not village_text.contains("관측반") and not village_text.contains("배수반"), "S3 the parties are the two villages")
	_check(village_text.contains("이끼숲") and village_text.contains("늪지"), "S3 both villages are named")

	# 8. sound
	Audio.ensure_buses()
	for bus: String in Audio.BUSES:
		_check(AudioServer.get_bus_index(bus) != -1, "bus " + bus)
	var audio: Node = Audio.new()
	audio.settings_path = "" # volumes in memory only: the test writes no file
	root.add_child(audio)
	audio.set_volume("Music", 3.0)
	_check(audio.volume("Music") == 1.0, "volume clamps to 1")
	audio.set_volume("Music", -1.0)
	_check(audio.volume("Music") == 0.0 and AudioServer.is_bus_mute(AudioServer.get_bus_index("Music")), "volume 0 mutes")
	audio.set_volume("Music", 0.6)
	for region: String in Audio.REGIONS:
		var pair: Array = Audio.REGIONS[region]
		_check(Audio.THEMES.has(pair[0]), "theme for " + region)
	var wave: AudioStreamWAV = Audio.music_wave("frost")
	_check(wave.data.size() > 1000 and wave.loop_mode == AudioStreamWAV.LOOP_FORWARD, "music loops")
	_check(Audio.ambient_wave("water").data.size() > 1000 and Audio.sfx_wave("mine") != null, "ambience and effects")
	_check(Audio.region_for("WorldMap", {"region": "open"}) == "village", "village region")
	_check(Audio.region_for("WorldMap", {"region": "beyond"}, Vector2(-20, -3)) == "moss", "moss region")
	_check(Audio.region_for("WorldMap", {"region": "frontier", "zone": "frost"}) == "frost", "frost region")
	_check(Audio.region_for("Expedition/temple", {}) == "temple" and Audio.region_for("House", {}) == "house", "temple and house")
	audio.enter("village")
	audio.enter("village")
	audio.enter("frost")
	_check(audio.history.size() == 2 and audio.region() == "frost", "music changes once per region change")

	if _failures == 0:
		print("MAIN INTEGRATION PASS (%d checks)" % _checks)
	else:
		printerr("MAIN INTEGRATION FAIL ", _failures)
	quit(0 if _failures == 0 else 1)
