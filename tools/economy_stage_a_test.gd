extends SceneTree
## Economy stage A keeps every number: the permit price and the delivery value now come from
## data/economy_values.json instead of the sell price, and must equal the old formulas exactly.
##   godot --headless --path . --script res://tools/economy_stage_a_test.gd
## Checks all 18 recipes' permit price and trade value, then runs the same delivery game (orders, completions,
## shipments, regular trade, repeat orders) with the table and with the old sell-price formula side by side and
## compares the whole state at every step. A changed table value must change the result (the table is read).
## Prints "ECONOMY STAGE A PASS" and exits 0, or lists the failures and exits 1. Writes no files.

const Workshop = preload("res://scripts/workshop.gd")
const Delivery = preload("res://scripts/workshop_delivery.gd")

var _failures: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func _check(ok: bool, what: String) -> void:
	if not ok:
		_failures.append(what)
		printerr("ECONOMY STAGE A FAIL ", what)

func _run() -> void:
	var game: Node = Workshop.new()
	game.persistence_enabled = false
	root.add_child(game)
	game.set_process(false)
	var data: Dictionary = game.data
	var table: Dictionary = data.get("economy_values", {})
	var mult := int(data.balance.selling.AUTO_SELL_COST_MULTIPLIER)
	_check(table.size() == 18 and data.recipes.size() == 18, "the table covers the 18 recipes and no more")
	for row: Dictionary in data.recipes:
		var key := str(row.key)
		_check(table.has(key), "%s is in the table" % key)
		_check(game._auto_sell_cost(row) == int(row.sell) * mult, "%s permit price is sell x %d" % [key, mult])
		_check(Delivery.permit_cost(data, row) == int(row.sell) * mult, "%s permit (delivery helper) unchanged" % key)
		_check(Delivery.trade_value(data, row) == float(row.sell), "%s trade value equals its sell price" % key)

	# The same game with the table (a) and with the old formula (b: no table, every lookup falls back).
	var old := data.duplicate()
	old["economy_values"] = {}
	var a: Dictionary = _start_state(data)
	var b: Dictionary = a.duplicate(true)
	var products: Array = []
	for row: Dictionary in data.recipes:
		products.append(str(row.key))
	var steps := 0
	var done := {"completed": 0, "shipped": 0, "trade": 0}
	for step in 480:
		# Repeat orders pick a product at random: both sides draw from the same seed.
		seed(step * 10 + 1)
		var ta := Delivery.tick(data, a, 15.0, 1.0)
		seed(step * 10 + 1)
		_check(JSON.stringify(ta) == JSON.stringify(Delivery.tick(old, b, 15.0, 1.0)), "step %d: the same tick" % step)
		for message: String in ta.messages:
			done.trade += 1 if not message.contains("수주") else 0
		var offers_a: Array = Delivery.offers(data, a)
		var offers_b: Array = Delivery.offers(old, b)
		_check(JSON.stringify(offers_a) == JSON.stringify(offers_b), "step %d: the same orders, costs and rewards" % step)
		if not offers_a.is_empty():
			var id: String = offers_a[step % offers_a.size()].id
			seed(step * 10 + 2)
			var ca := Delivery.complete(data, a, id)
			seed(step * 10 + 2)
			_check(JSON.stringify(ca) == JSON.stringify(Delivery.complete(old, b, id)), "step %d: completing %s gives the same result" % [step, id])
			done.completed += 1 if ca.get("ok", false) else 0
		for company: Dictionary in data.companies:
			var product: String = products[(step + int(str(company.key).length())) % products.size()]
			var qty := 1 + step % 4
			var pa := Delivery.preview(data, a, str(company.key), product, qty)
			_check(JSON.stringify(pa) == JSON.stringify(Delivery.preview(old, b, str(company.key), product, qty)), "step %d: shipping preview %s/%s" % [step, company.key, product])
			if step % 3 == 0:
				seed(step * 10 + 3)
				var sa := Delivery.ship(data, a, str(company.key), product, qty)
				seed(step * 10 + 3)
				_check(JSON.stringify(sa) == JSON.stringify(Delivery.ship(old, b, str(company.key), product, qty)), "step %d: the same shipment" % step)
				done.shipped += 1 if sa.get("ok", false) else 0
		_check(JSON.stringify(a) == JSON.stringify(b), "step %d: the whole state matches" % step)
		steps += 1
		if not _failures.is_empty():
			break
	_check(steps == 480, "all 480 steps ran")
	print("STAGE A RUN completed=%d shipped=%d trade=%d gold=%s" % [done.completed, done.shipped, done.trade, a.gold])
	_check(done.completed >= 5 and done.shipped >= 100 and done.trade >= 30 and float(a.gold) != 9.0e6, "the run completed orders, shipped and traded")

	# A different table value must show up, or the table is not what the game reads.
	var changed := data.duplicate(true)
	changed.economy_values["steel"] = {"permitCost": 12345, "tradeValue": 999}
	var steel: Dictionary = {}
	for row: Dictionary in data.recipes:
		if row.key == "steel":
			steel = row
	_check(Delivery.permit_cost(changed, steel) == 12345 and Delivery.trade_value(changed, steel) == 999.0, "the table value is the one used")

	game.queue_free()
	if _failures.is_empty():
		print("ECONOMY STAGE A PASS")
		quit(0)
	else:
		print("ECONOMY STAGE A FAIL %d" % _failures.size())
		quit(1)

## Every company open, plenty of gold and products, so orders, repeats and trade all happen.
func _start_state(data: Dictionary) -> Dictionary:
	var inventory := {}
	for row: Dictionary in data.recipes:
		inventory[str(row.key)] = 5000.0
	for row: Dictionary in data.resources:
		inventory[str(row.key)] = 5000.0
	var sites := {}
	for row: Dictionary in data.sites:
		sites[str(row.key)] = true
	return {"gold": 9.0e6, "inventory": inventory, "delivery": {"reputation": 0, "companies": {}},
		"completed_research": {"deliveryContract": true}, "unlocked_sites": sites, "tunnel_open": true,
		"automation": {"craft": {}, "sell_owned": {}, "sell": {}, "target": {}}, "hq_level": 3, "stats": {}}
