extends SceneTree
## LANDSCAPE LAB (docs/art/landscape-lab.md, scripts/lab/lab_grove.gd): plan B groves in the graphics lab only.
##   godot --headless --path . --script res://tools/landscape_lab_test.gd
## 1. Rules, for six seeds x the main and the 1024 world x three densities: the same world gives the same trees
##    twice; no tree in a protected zone; trunks SPACING apart, on meadow grass inside the legacy bounds; the reach
##    check passes (every door, vein, hut, survey cell, the plaza and the tunnel reachable, nothing cut off);
##    low < mid < high; the 1024 world's centre gets exactly the main world's trees.
## 2. A representative saved game (tests/fixtures/js_save_v1_full_world.json, read only): huts, torches and the
##    saved player's spot hold no tree; nothing is moved.
## 3. Changes while playing: huts built, torches set down, a survey: the new plan only takes trees away from the
##    old one (intersection), and the result still passes every rule.
## 4. The lab map: plan B adds trunk bodies of its own (the game's obstacle list is the same in A and B and outside
##    the lab), a trunk stops the player in B and not in A, F10 cycles A -> low -> mid -> high -> A, switching to B
##    leaves out a tree on the player, the blueprint workshop stands in the 64x58 frame on the same ground point,
##    and outside the lab there is no grove at all.
## Prints "LANDSCAPE LAB PASS" and exits 0, or lists the failures and exits 1.

const Lab := preload("res://scripts/lab/gfx_lab.gd")
const Manifest := preload("res://scripts/lab/art_manifest.gd")
const World := preload("res://scripts/world/world_state.gd")
const Grove := preload("res://scripts/lab/lab_grove.gd")
const Layout := preload("res://scripts/village_layout.gd")
const Terrain := preload("res://scripts/world/world_terrain.gd")
const CraftHuts := preload("res://scripts/craft_huts.gd")
const SEEDS := [42, 1, 7, 2026, 31337, 5]

var _failures: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failures.append(what)


func _world(seed_value: int, large: bool) -> RefCounted:
	var w: RefCounted = World.new_game(seed_value, large, seed_value)
	if large:
		w.seeded["size"] = World.LARGE_SEEDED_SIZE
	w.tunnel_unlocked = true
	return w


## Every rule a plan must keep.
func _rules(tag: String, w: RefCounted, v: Dictionary, p: Dictionary, player := Vector2(INF, INF)) -> void:
	var roads: Array = Layout.roads(w, v) if v.get("district") is Dictionary else []
	var bad: Array = []
	for i in p.trees.size():
		var t: Dictionary = p.trees[i]
		var why := Grove.protected_by(w, v, roads, t.x, t.y, player)
		if not why.is_empty():
			bad.append("%s@%.2f,%.2f" % [why, t.x, t.y])
		if absf(t.x) > Grove.BOUND or absf(t.y) > Grove.BOUND or Terrain.region_at(t.x, t.y) != "open" \
				or w.tile_type(int(floor(t.x * 4)), int(floor(t.y * 4))) != Terrain.Tile.GRASS:
			bad.append("ground@%.2f,%.2f" % [t.x, t.y])
		for k in range(i + 1, p.trees.size()):
			if Vector2(t.x, t.y).distance_to(Vector2(p.trees[k].x, p.trees[k].y)) < Grove.SPACING - 0.001:
				bad.append("spacing@%.2f,%.2f" % [t.x, t.y])
	_check(bad.is_empty(), "%s: rules (%s)" % [tag, bad.slice(0, 5)])
	var reach := Grove.reach_check(w, v, roads, p.trees)
	_check(reach.ok and p.status in ["ok", "trimmed"], "%s: reach (%s, %s)" % [tag, p.status, reach])


func _run() -> void:
	# 1. Rules.
	var counts := {}
	var total_ms := 0.0
	var plans := 0
	for s: int in SEEDS:
		for large: bool in [false, true]:
			var w := _world(s, large)
			var v := {}
			Layout.ensure_sites(w, v)
			var per: Array = []
			for d: String in Grove.DENSITIES:
				var p := Grove.plan(w, v, d)
				var again := Grove.plan(w, v, d)
				total_ms += float(p.ms)
				plans += 1
				var tag := "seed %d %s %s" % [s, "1024" if large else "main", d]
				_check(JSON.stringify(p.trees) == JSON.stringify(again.trees), tag + ": same trees twice")
				_rules(tag, w, v, p)
				per.append(p.trees.size())
				counts["%d:%s:%s" % [s, large, d]] = p.trees
			_check(per[0] < per[1] and per[1] < per[2] and per[0] > 0, "seed %d: low < mid < high (%s)" % [s, per])
		for d: String in Grove.DENSITIES:
			_check(JSON.stringify(counts["%d:false:%s" % [s, d]]) == JSON.stringify(counts["%d:true:%s" % [s, d]]),
				"seed %d %s: the 1024 centre gets the main world's trees" % [s, d])
	print("LANDSCAPE plans %d, mean %.0f ms" % [plans, total_ms / plans])
	for s: int in SEEDS:
		print("LANDSCAPE seed %d trees low/mid/high %d/%d/%d" % [s, counts["%d:false:low" % s].size(),
			counts["%d:false:mid" % s].size(), counts["%d:false:high" % s].size()])

	# 2. A representative saved game, read only.
	var raw := FileAccess.get_file_as_string("res://tests/fixtures/js_save_v1_full_world.json")
	var before_bytes := raw.sha256_text()
	var doc: Dictionary = JSON.parse_string(raw)
	var saved_world: Dictionary = doc.run.world
	var w2: RefCounted = World.from_dict(saved_world)
	var v2: Dictionary = (doc.run.village as Dictionary).duplicate(true)
	Layout.ensure_sites(w2, v2)
	var spot := Vector2(float(saved_world.player.x), float(saved_world.player.y))
	for d: String in Grove.DENSITIES:
		var p := Grove.plan(w2, v2, d, spot)
		_rules("saved game %s" % d, w2, v2, p, spot)
		var touching := false
		for t: Dictionary in p.trees:
			for hut: Dictionary in w2.workshops:
				touching = touching or Vector2(t.x, t.y).distance_to(Vector2(hut.x, hut.y)) < Grove.HUT_CLEAR
			for torch: Dictionary in w2.torches:
				touching = touching or Vector2(t.x, t.y).distance_to(Vector2(torch.x, torch.y)) < Grove.TORCH_CLEAR
			touching = touching or Vector2(t.x, t.y).distance_to(spot) < Grove.PLAYER_CLEAR
		_check(not touching, "saved game %s: no tree on a hut, a torch or the saved player" % d)
	_check(float(saved_world.player.x) == float(JSON.parse_string(raw).run.world.player.x) and FileAccess.get_file_as_string(
		"res://tests/fixtures/js_save_v1_full_world.json").sha256_text() == before_bytes, "the saved game is read, never changed")

	# 3. Changes while playing only take trees away.
	for s: int in [42, 1]:
		var w := _world(s, false)
		var v := {}
		Layout.ensure_sites(w, v)
		var old: Array = Grove.plan(w, v, "high").trees
		# Huts built where the game would put them, a torch on a planned tree, a survey.
		for i in 3:
			var at: Variant = CraftHuts.build_spot(w.base, w.mines, w.workshops, false, false, w, v)
			if at != null:
				w.workshops.append({"id": "workshop_t%d" % i, "x": at.x, "y": at.y, "level": 1})
		if not old.is_empty():
			w.torches.append({"x": old[0].x, "y": old[0].y})
		w.run_survey()
		var newer := Grove.plan(w, v, "high")
		var keep := {}
		for t: Dictionary in newer.trees:
			keep["%.2f,%.2f" % [t.x, t.y]] = true
		var still: Array = old.filter(func(t: Dictionary) -> bool: return keep.has("%.2f,%.2f" % [t.x, t.y]))
		_check(still.size() < old.size(), "seed %d: changes take trees away (%d -> %d)" % [s, old.size(), still.size()])
		_rules("seed %d after changes" % s, w, v, {"trees": still, "status": "ok"})

	# 4. The lab map.
	var facts_b := await _map_facts({"lab": "1", "gfx": "B", "zoom": "72", "land": "B", "grove": "mid"})
	var facts_a := await _map_facts({"lab": "1", "gfx": "B", "zoom": "72", "land": "A"})
	var facts_off := await _map_facts({})
	_check(facts_b.grove_bodies > 20 and facts_a.grove_bodies == 0 and facts_off.grove_bodies == -1,
		"grove bodies: B %d, A %d, outside the lab none (%d)" % [facts_b.grove_bodies, facts_a.grove_bodies, facts_off.grove_bodies])
	_check(facts_b.obstacles == facts_a.obstacles and facts_a.obstacles == facts_off.obstacles,
		"the game's own obstacles are the same in B, A and outside the lab (%d / %d / %d)" % [facts_b.obstacles.size(), facts_a.obstacles.size(), facts_off.obstacles.size()])
	_check(facts_b.trunk_blocks and not facts_a.trunk_blocks, "a grove trunk stops the player in B only (%s / %s)" % [facts_b.trunk_blocks, facts_a.trunk_blocks])
	_check(facts_b.cycle == ["B:low", "B:mid", "B:high", "A:high"] and facts_b.cycle_bodies[3] == 0 and facts_b.cycle_bodies[0] < facts_b.cycle_bodies[2],
		"F10 cycles A -> low -> mid -> high -> A (%s, %s)" % [facts_b.cycle, facts_b.cycle_bodies])
	_check(facts_b.removed_live == 0 and facts_b.fresh_equal, "no tree is laid where the village is about to stand (%d taken away after load)" % facts_b.removed_live)
	_check(facts_b.on_player_left_out, "switching to B leaves out the tree the player stands on")
	_check(facts_b.drawn_trees == facts_b.grove_bodies and facts_b.grove_canopies, "every grove trunk is drawn with its canopy (%d)" % facts_b.drawn_trees)
	_check(facts_b.blueprint[0] == Vector2(64, 58) and facts_b.blueprint[1] == facts_b.blueprint[2] and facts_b.blueprint_feet_same,
		"base=blueprint: 64x58 on the slot's ground point, same feet line (%s)" % [facts_b.blueprint])
	_check(not facts_b.saving and not facts_a.saving, "the lab does not save")

	Lab.configure({})
	if _failures.is_empty():
		print("LANDSCAPE LAB PASS")
		quit(0)
	else:
		for f in _failures:
			printerr("LANDSCAPE LAB FAIL " + f)
		quit(1)


func _map_facts(options: Dictionary) -> Dictionary:
	Lab.configure(options)
	Manifest.clear()
	if Lab.art_on():
		Manifest.load_manifest(Lab.manifest_path())
	var game := root.get_node("Game")
	var economy: Node = game.workshop
	economy.persistence_enabled = false
	economy._restore({"world": Lab.lab_world() if Lab.active() else _plain_world()})
	change_scene_to_file(game.SURFACE)
	for frame in 6:
		await process_frame
	var map: Node = current_scene.get_node("World")
	for frame in 600:
		if map._stream_complete:
			break
		await process_frame
	for frame in 3:
		await process_frame
	var out := {"removed_live": 0, "fresh_equal": true, "grove_bodies": -1, "obstacles": [], "trunk_blocks": false, "cycle": [], "cycle_bodies": [],
		"on_player_left_out": false, "drawn_trees": 0, "grove_canopies": false, "blueprint": [], "blueprint_feet_same": false,
		"saving": economy.persistence_enabled}
	for body: Node in map._bodies.get_children():
		out.obstacles.append((body as Node2D).position)
	out.obstacles.sort()
	var grove: Node = map.get_node_or_null("LabGrove")
	if grove == null:
		return out
	# The village settles on the economy's first ticks: the first plan already left its zones, so nothing is
	# taken away afterwards.
	for frame in 90:
		await process_frame
	out["removed_live"] = int(grove.summary().removed_live)
	out["fresh_equal"] = grove.trees.size() == Grove.plan(map.state, grove._village(), grove.density, map.to_units(map.player.position)).trees.size() \
		or grove.mode == "A"
	out.grove_bodies = grove.get_node("GroveBodies").get_child_count()
	var player: CharacterBody2D = map.player
	var start := player.global_transform
	# Walk into a grove trunk (B), or into where the first mid tree would be (A).
	var target: Dictionary = grove.trees[0] if not grove.trees.is_empty() else Grove.plan(map.state, grove._village(), "mid").trees[0]
	var trunk: Vector2 = Vector2(target.x, target.y) * map.UNIT
	player.global_position = trunk + Vector2(-0.3 * map.UNIT, -2.5)
	out.trunk_blocks = player.test_move(player.global_transform, Vector2(0.4 * map.UNIT, 0))
	player.global_transform = start
	var ground: Node = current_scene.get_node_or_null("LabGround")
	if ground != null:
		out.drawn_trees = ground.summary().grove_trees
		var canopies := 0
		for t: Dictionary in grove.trees:
			for c: Array in ground.canopies:
				var r: Rect2 = c[1]
				var foot: Vector2 = Vector2(t.x, t.y) * map.UNIT
				if absf(r.get_center().x - foot.x) < 2.0 and absf(r.end.y - foot.y) < 24.0:
					canopies += 1
					break
		out.grove_canopies = canopies == grove.trees.size()
	if str(options.get("land", "")) == "B":
		# F10 from A: A -> low -> mid -> high -> A, with the player standing on a planned tree each time.
		Lab.land_mode = "A"
		grove.mode = "A"
		grove.relay(true)
		var planned: Array = Grove.plan(map.state, grove._village(), "low").trees
		var on: Vector2 = Vector2(planned[0].x, planned[0].y)
		player.global_position = on * map.UNIT
		for i in 4:
			Lab.cycle_land(map)
			out.cycle.append("%s:%s" % [Lab.land_mode, Lab.grove_density])
			out.cycle_bodies.append(grove.get_node("GroveBodies").get_child_count())
			if i == 0:
				out.on_player_left_out = grove.trees.all(func(t: Dictionary) -> bool: return Vector2(t.x, t.y).distance_to(on) > 0.05) \
					and grove.trees.size() > 0
		player.global_transform = start
		# The blueprint workshop.
		var before: Array = Lab._base_rect(map)
		Lab.base_mode = "blueprint"
		Lab.apply_base(map)
		var after: Array = Lab._base_rect(map)
		var pic: Dictionary = map.objects.lab_base
		out.blueprint = [pic.get("size", Vector2.ZERO), Vector2(before[0] + before[2] / 2.0, before[1] + before[3]),
			Vector2(after[0] + after[2] / 2.0, after[1] + after[3])]
		out.blueprint_feet_same = before[4] == after[4]
		Lab.base_mode = "slot"
		Lab.apply_base(map)
	return out


func _plain_world() -> Dictionary:
	var w: RefCounted = World.new_game(Lab.LAB_SEED)
	w.tunnel_unlocked = true
	return w.to_dict()
