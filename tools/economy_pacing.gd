extends SceneTree
## How long the economy takes, measured on the real game rules (no formulas of its own):
##   godot --headless --path . --script res://tools/economy_pacing.gd [-- --taps=2 --hours=6 --seeds=5 --tech]
## A simple player mines by hand `taps` times a second while few workers are there, keeps the workers on what the
## next goal lacks, and buys the goals below in order. Prints, per goal, the median active minutes over the seeds,
## and how long each "다음 할 일" line stayed up (the longest first). It is a measurement, not a pass/fail test:
## walking, reading and choosing take no time here, so a person is slower. Writes no files.

const Workshop = preload("res://scripts/workshop.gd")
const World = preload("res://scripts/world/world_state.gd")
const DECIDE := 2.0
const FIND := 60.0
const PLENTY := 300.0

var taps := 2.0
var hours := 6.0
var seeds := 5
var game: Node
## Products the goal asks for that are already there: not sold and not used up.
var _keep := {}


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--taps="): taps = float(arg.get_slice("=", 1))
		if arg.begins_with("--hours="): hours = float(arg.get_slice("=", 1))
		if arg.begins_with("--seeds="): seeds = int(arg.get_slice("=", 1))
	game = Workshop.new()
	game.persistence_enabled = false
	root.add_child(game)
	game.set_process(false)
	var reached := {}
	var hints := {}
	for number in range(1, seeds + 1):
		_play(number, reached, hints)
	print("goal | median min | min..max | seeds")
	for goal: Dictionary in _goals():
		var at: Array = reached.get(goal.name, [])
		at.sort()
		print("%s | %s | %s | %d/%d" % [goal.name, "%.1f" % at[at.size() / 2] if not at.is_empty() else "-",
			"%.1f..%.1f" % [at[0], at[-1]] if not at.is_empty() else "-", at.size(), seeds])
	var lines: Array = hints.keys()
	lines.sort_custom(func(a: String, b: String) -> bool: return hints[a] > hints[b])
	print("hint minutes per run")
	for line: String in lines.slice(0, 16):
		print("%.1f | %s" % [hints[line] / 60.0 / seeds, line])
	print("ECONOMY PACING DONE")
	quit()


func _goals() -> Array:
	var s: Dictionary = game.state
	var research := func(id: String) -> Dictionary:
		var row: Dictionary = game._tables.research[id]
		return {"name": "연구 " + row.name, "cost": game._research_cost(row), "done": func() -> bool: return s.completed_research.get(id, false), "buy": func() -> bool: return game.unlock(id)}
	var site := func(id: String) -> Dictionary:
		var row: Dictionary = game._tables.sites[id]
		return {"name": "지역 " + row.name, "cost": {"gold": row.unlockCost, "products": row.unlockProducts}, "done": func() -> bool: return s.unlocked_sites.get(id, false), "buy": game.expand_base}
	return [
		{"name": "첫 가챠권", "cost": {"gold": 50}, "done": func() -> bool: return s.first_ticket, "buy": func() -> bool: return false},
		{"name": "철·석탄 인부", "cost": {"gold": 50}, "done": func() -> bool: return _on("iron") and _on("coal"), "buy": func() -> bool: return game.hire("gold")},
		research.call("autoCraftDevice"), research.call("deliveryContract"), research.call("workshopBuild"),
		{"name": "제작소 1", "cost": {"gold": 500}, "done": func() -> bool: return game.world.workshops.size() >= 1, "buy": game.build_hut},
		site.call("manaVein"), research.call("tunnelWork"),
		{"name": "터널 의뢰", "cost": {"gold": game.data.balance.tunnel.COMMISSION_GOLD, "products": game.data.balance.tunnel.COMMISSION_PRODUCTS},
			"done": func() -> bool: return game.world.tunnel_unlocked or not game.world.tunnel_contract.is_empty(), "buy": game.order_tunnel},
		{"name": "터널 개통", "cost": {}, "done": func() -> bool: return game.world.tunnel_unlocked, "buy": func() -> bool: return false},
		site.call("ruins"), research.call("explorationGear"), research.call("geologicalSurvey"), site.call("spaceStation"),
		research.call("tradeExpansion"), research.call("workshopExpansion"), research.call("fastTrade"),
	]


func _on(resource: String) -> bool:
	return game.state.characters.any(func(c: Dictionary) -> bool: return c.resource == resource)


func _play(number: int, reached: Dictionary, hints: Dictionary) -> void:
	seed(number)
	game._restore({"world": World.new_game(number).to_dict()})
	for id in ["mine_start_iron", "mine_start_coal"]:
		game.secure_vein(id)
	var goals := _goals()
	var at := 0
	var clock := 0.0
	while clock < hours * 3600.0 and at < goals.size():
		while at < goals.size() and goals[at].done.call():
			if not reached.has(goals[at].name):
				reached[goals[at].name] = []
			reached[goals[at].name].append(clock / 60.0)
			print("seed %d · %.1f min · %s · %d workers · %.0f G · x%.2f · %d huts" % [number, clock / 60.0, goals[at].name,
				game.state.characters.size(), game.state.gold, game._multiplier(), game.world.workshops.size()])
			at += 1
		if at >= goals.size():
			break
		var hint: String = game.next_hint()
		if hint.contains("가챠권까지"):
			hint = "첫 가챠권 전 안내"
		hints[hint] = hints.get(hint, 0.0) + DECIDE
		_decide(goals[at])
		# The ticks of 0.1 s, and the tunnel's own active seconds.
		for i in int(DECIDE / game.TICK):
			game._tick()
		game.advance_tunnel_work(DECIDE)
		clock += DECIDE
		# Walking about: one more vein is found every FIND seconds, the nearest first.
		if fmod(clock, FIND) < DECIDE:
			_find_one()
		if fmod(clock, 600.0) < DECIDE and "--status" in OS.get_cmdline_user_args():
			print("  %d min: %.0f G, %s" % [roundi(clock / 60.0), game.state.gold, JSON.stringify(game.state.inventory)])


## With --tech: buy a found study once its price is a small part of the purse, then make steel and bricks the
## alternative way while iron or coal is the short one.
func _use_tech(need: Dictionary) -> void:
	for entry: Dictionary in game.tech_rows():
		if entry.row.kind == "study" and entry.status == game.TechTree.OPEN:
			var cost: Dictionary = game._research_cost(entry.row)
			if float(game.state.gold) >= 3.0 * float(cost.gold):
				game.unlock(entry.id)
	for i in 200:
		var iron := float(game.state.inventory.get("iron", 0))
		var coal := float(game.state.inventory.get("coal", 0))
		var made := false
		if coal * 2.0 < iron:
			made = game.craft_variant("manaFluxSteel")
		elif iron < coal * 2.0:
			made = game.craft_variant("crystalBondSteel")
		if need.has("coalBrick") or float(game.state.inventory.get("coalBrick", 0)) < 4.0:
			made = game.craft_variant("manaBrick") or made
		if not made:
			break


## Everything the products are made from, all the way down.
func _parts(ids: Array) -> Dictionary:
	var found := {}
	while not ids.is_empty():
		var id: String = ids.pop_back()
		found[id] = true
		ids.append_array(game._tables.recipes.get(id, {}).get("need", {}).keys())
	return found


func _find_one() -> void:
	var nearest := {}
	var best := INF
	for vein: Dictionary in game.world.mines:
		var away := Vector2(vein.x, vein.y).distance_to(Vector2(game.world.base))
		if not game.world.is_discovered(vein) and away < best:
			nearest = vein
			best = away
	if not nearest.is_empty():
		game.world.discover(nearest.id)


## Raw materials and products the goal still lacks, followed down the recipes.
func _lacks(cost: Dictionary) -> Dictionary:
	var need := {}
	var stock: Dictionary = game.state.inventory.duplicate()
	var queue: Array = []
	for id: String in cost.get("products", {}):
		queue.append([id, float(cost.products[id])])
	while not queue.is_empty():
		var entry: Array = queue.pop_back()
		var id: String = entry[0]
		var use := minf(float(stock.get(id, 0)), entry[1])
		stock[id] = float(stock.get(id, 0)) - use
		var short: float = entry[1] - use
		if short <= 0.0:
			continue
		need[id] = need.get(id, 0.0) + short
		for part: String in game._tables.recipes.get(id, {}).get("need", {}):
			queue.append([part, short * float(game._tables.recipes[id].need[part])])
	return need


func _decide(goal: Dictionary) -> void:
	goal.buy.call() if game._has(goal.cost.get("products", {})) and float(game.state.gold) >= float(goal.cost.get("gold", 0)) else false
	var need := _lacks(goal.cost)
	var keep: Dictionary = goal.cost.get("products", {}).duplicate()
	_keep = goal.cost.get("products", {})
	# Workers: free tickets always; gold pulls while they are a small part of the purse.
	while int(game.state.tickets) > 0 and game.state.characters.size() < game.worker_cap():
		game.hire("ticket")
	while float(game.state.gold) >= 50.0 and game.state.characters.size() < game.worker_cap() and (game.state.characters.size() < 4 or float(game.state.gold) > 500.0):
		game.hire("gold")
	_assign(need)
	for id in ["iron", "coal", "mana", "crystal", "rareMetal", "relic"]:
		if not need.has(id) and game.is_resource_open(id):
			for kind in ["facility:", "workforce:"]:
				var option: Dictionary = game._upgrade_option(kind + id)
				if int(option.level) < 8 and float(game.state.inventory.get(id, 0)) > 3.0 * float(option.cost.products[id]):
					game.upgrade(kind + id)
	for id in ["hq_level", "craft_facility"]:
		var option: Dictionary = game._upgrade_option(id)
		if int(option.level) < int(option.limit) and float(option.cost.gold) < 0.2 * float(game.state.gold):
			game.upgrade(id)
	for company: Dictionary in game.Delivery.offers(game.data, game.state):
		if company.can_complete:
			game.deliver(company.id)
	for vein: Dictionary in game.world.mines:
		if vein.developmentState == "unsecured" and game.is_resource_open(vein.resource):
			game.secure_vein(vein.id)
	# By hand: what is short, else iron and coal for steel.
	for i in int(taps * DECIDE):
		var want := ""
		for id: String in need:
			if game._tables.resources.has(id) and game.is_resource_open(id):
				want = id
		if want.is_empty():
			want = "iron" if float(game.state.inventory.get("iron", 0)) <= 2.0 * float(game.state.inventory.get("coal", 0)) else "coal"
		game.mine(want)
	if "--tech" in OS.get_cmdline_user_args():
		_use_tech(need)
	_make(need)
	# Orders ask for products: keep a delivery's worth, sell the rest.
	for company: Dictionary in game.Delivery.offers(game.data, game.state):
		keep[company.product] = maxf(float(keep.get(company.product, 0)), float(company.qty))
	var parts := _parts(goal.cost.get("products", {}).keys()) if not need.is_empty() else {}
	for row: Dictionary in game.data.recipes:
		if keep.has(row.key) or need.has(row.key) or parts.has(row.key):
			continue
		game.sell(row.key) if float(game.state.inventory.get(row.key, 0)) > 0.0 else false
	for id: String in keep:
		if need.has(id):
			continue
		var over := floorf(float(game.state.inventory.get(id, 0)) - float(keep[id]) * 2.0)
		if over > 0.0 and game._tables.recipes.has(id):
			# The sell button sells all: set the kept part aside for the press.
			var kept := float(game.state.inventory[id]) - over
			game.state.inventory[id] = over
			game.sell(id)
			game.state.inventory[id] = kept


func _make(need: Dictionary) -> void:
	for hut: Dictionary in game.world.workshops:
		if hut.progress == null:
			var best := _best(true, need)
			if not best.is_empty():
				game.set_hut_recipe(hut.id, best)
				game.craft_hut(hut.id)
	while game.world.workshops.size() > 0 and game.world.workshops.size() < 4 and float(game.state.gold) > 6.0 * game.CraftHuts.build_cost(game.data, game.world.workshops.size()):
		if not game.build_hut():
			break
	for i in 400:
		var best := _best(false, need)
		if best.is_empty() or not game.craft(best):
			break


## A product the goal needs first, else the open recipe that earns most per unit of raw material.
func _best(hut: bool, need: Dictionary) -> String:
	var best := ""
	var score := 0.0
	var rows: Array = game.data.recipes.duplicate()
	# The furthest product of the chain first: otherwise every press goes into more steel.
	rows.reverse()
	for row: Dictionary in rows:
		if (row.get("workshopOnly", false) and not hut) or not game._has(row.need) or (not hut and game.state.queue.has(row.key)):
			continue
		if need.has(row.key):
			return row.key
		# Never eat what the goal is short of.
		if row.need.keys().any(func(id: String) -> bool: return need.has(id) or float(game.state.inventory.get(id, 0)) - float(row.need[id]) < float(_keep.get(id, 0))):
			continue
		var value := float(row.sell)
		for id: String in row.need:
			value -= float(row.need[id]) * float(game._tables.recipes.get(id, {}).get("sell", 0.4))
		if value > score:
			score = value
			best = row.key
	return best


## Iron and coal 2:1 for steel, then one worker on everything the goal lacks, then the other open resources.
func _assign(need: Dictionary) -> void:
	var order: Array = ["iron", "coal"]
	for id: String in need:
		if game._tables.resources.has(id) and game.is_resource_open(id) and id not in order:
			order.append(id)
	for id in ["iron", "mana", "crystal", "rareMetal", "relic", "cosmicShard", "plasma", "coal", "iron", "mana", "crystal", "rareMetal", "relic"]:
		if game.is_resource_open(id) and float(game.state.inventory.get(id, 0)) < PLENTY:
			order.append(id)
	# Enough of the rest: more hands for steel, on whichever of the two is short (it takes 2 iron, 1 coal).
	while order.size() < game.state.characters.size():
		order.append("iron" if float(game.state.inventory.get("iron", 0)) <= 2.0 * float(game.state.inventory.get("coal", 0)) else "coal")
	for i in game.state.characters.size():
		var want: String = order[i % order.size()]
		if game.state.characters[i].resource != want:
			game.assign_worker(game.state.characters[i].id, want)
