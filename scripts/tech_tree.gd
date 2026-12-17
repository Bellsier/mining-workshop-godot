extends RefCounted
## The technology tree trial (director request 2026-12-17): data/tech_tree.json links the existing research, the
## large-world studies and the existing progress (stock, areas, village, story, expedition) into seven fields and
## five stages, and adds three studies that unlock alternative recipes for existing products.
## Kinds:
##   research  an existing research or preview study: bought exactly as before, its own rules unchanged
##   study     a new research, bought from the tree; kept in completed_research like the others
##   practice  learned by doing (its "learn" conditions); costs nothing and grants nothing by itself
## A node is shown with its details once discovered: a condition in "discover" (any), or from the start when it
## has none. Every condition reads a lasting record; for stock, state.tech_items keeps the items that ran out,
## so selling the last steel never takes a learned node away. Personal proficiency (BLUEPRINT 23.5) is a separate system and is not built here.

const PATH := "res://data/tech_tree.json"

enum { HIDDEN, BLOCKED, OPEN, LEARNED }
const STATUS_TEXT := {HIDDEN: "미발견", BLOCKED: "조건 미충족", OPEN: "연구 가능", LEARNED: "습득"}

static var _tree: Dictionary = {}


static func tree() -> Dictionary:
	if _tree.is_empty():
		_tree = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	return _tree


static func node(id: String) -> Dictionary:
	for row: Dictionary in tree().nodes:
		if row.id == id:
			return row
	return {}


static func variant_of(id: String) -> Dictionary:
	return tree().variants.get(id, {})


## The study that unlocks a variant, or {}.
static func study_for_variant(variant: String) -> Dictionary:
	for row: Dictionary in tree().nodes:
		if row.get("variant", "") == variant:
			return row
	return {}


## One condition ("kind:value", or several joined by "|" of which any will do) against the facts.
static func met(condition: String, facts: Dictionary) -> bool:
	for part: String in condition.split("|"):
		var kind := part.get_slice(":", 0)
		var value := part.get_slice(":", 1) if part.contains(":") else ""
		var ok := false
		match kind:
			"item": ok = facts.items.has(value)
			"research": ok = facts.research.get(value, false) == true
			"node": ok = facts.learned.has(value)
			"site": ok = facts.sites.get(value, false) == true
			"story": ok = facts.story.has(value)
			"expedition": ok = facts.expedition.has(value)
			"village": ok = facts.village.has(value)
			"stop": ok = facts.stops.has(value)
			"lodge": ok = facts.lodge
			"tunnel": ok = facts.tunnel
			"vein": ok = facts.vein
			"large": ok = facts.large
			"life": ok = facts.get("life", {}).has(value)
		if ok:
			return true
	return false


## Every node with its state, in data order. facts: see Workshop.tech_facts(). seen: node ids known to be
## learned already (none so far: every condition reads a lasting record). A practice is learned when all its
## "learn" conditions hold; research and study nodes when completed_research says so.
static func evaluate(facts: Dictionary, seen: Dictionary) -> Array:
	var rows: Array = []
	var learned := {}
	facts["learned"] = learned
	# Practices may name other nodes: two passes settle any order in the data (checked to be acyclic).
	for pass_index in 2:
		for row: Dictionary in tree().nodes:
			if _learned(row, facts, seen):
				learned[row.id] = true
	for row: Dictionary in tree().nodes:
		var id: String = row.id
		var discovered: bool = learned.has(id) or row.get("discover", []).is_empty() \
			or row.discover.any(func(c: String) -> bool: return met(c, facts))
		var missing: Array = row.get("requires", []).filter(func(r: String) -> bool: return not learned.has(r))
		var status := LEARNED if learned.has(id) else (HIDDEN if not discovered else (BLOCKED if not missing.is_empty() else OPEN))
		rows.append({"id": id, "row": row, "status": status, "missing": missing})
	return rows


static func _learned(row: Dictionary, facts: Dictionary, seen: Dictionary) -> bool:
	match row.kind:
		"research", "study":
			return facts.research.get(row.id, false) == true
		_:
			return seen.has(row.id) or row.get("learn", []).all(func(c: String) -> bool: return met(c, facts))


## Problems in the data: unknown fields, stages, regions, conditions or nodes, requires that loop, variants
## that make nothing known or that no study unlocks, a reward given by two nodes, a field with no node.
## Empty when the tree is sound. recipes / research / resources: catalogue rows by key; preview: PREVIEW_STUDIES.
static func problems(recipes: Dictionary, research: Dictionary, preview: Dictionary, resources: Dictionary) -> Array:
	var found: Array = []
	var ids := {}
	for row: Dictionary in tree().nodes:
		if ids.has(row.id):
			found.append("node twice: " + row.id)
		ids[row.id] = row
	var rewarded := {}
	for row: Dictionary in tree().nodes:
		var id: String = row.id
		if not tree().fields.has(row.get("field")) or not (row.get("stage") is float and row.stage >= 1 and row.stage <= tree().stages.size()):
			found.append("field or stage: " + id)
		if row.has("region") and not tree().regions.has(row.region):
			found.append("region: " + id)
		match row.get("kind"):
			"research":
				if not research.has(id) and not preview.has(id):
					found.append("not an existing research: " + id)
				# The tree shows the research's own rule and never adds one.
				var own: Array = research.get(id, preview.get(id, {})).get("requires", [])
				if own != row.get("requires", []):
					found.append("requires differ from the research's own: " + id)
			"study":
				if research.has(id) or preview.has(id) or not row.get("cost") is Dictionary:
					found.append("study clashes with a research or has no cost: " + id)
				# A study opens exactly one thing: an alternative recipe, or one effect named in "effects".
				var variant: String = row.get("variant", "")
				var effect: String = row.get("effect", "")
				if tree().variants.has(variant) == tree().get("effects", {}).has(effect):
					found.append("study must unlock exactly one variant or effect: " + id)
				var reward := variant if not variant.is_empty() else "effect:" + effect
				if rewarded.has(reward):
					found.append("reward given twice: " + reward)
				rewarded[reward] = true
				for item: String in row.cost.get("products", {}):
					if not recipes.has(item):
						found.append("cost item unknown: %s %s" % [id, item])
			"practice":
				if row.get("learn", []).is_empty():
					found.append("practice never learned: " + id)
			_:
				found.append("kind: " + id)
		for condition: String in row.get("discover", []) + row.get("learn", []):
			for part: String in condition.split("|"):
				var kind := part.get_slice(":", 0)
				var value := part.get_slice(":", 1) if part.contains(":") else ""
				if not tree().conditions.has(kind):
					found.append("condition kind %s in %s" % [kind, id])
				elif kind == "item" and not recipes.has(value) and not resources.has(value):
					found.append("item %s in %s" % [value, id])
				elif kind == "node" and not ids.has(value):
					found.append("node %s in %s" % [value, id])
				elif kind == "research" and not research.has(value):
					found.append("research %s in %s" % [value, id])
		for required: String in row.get("requires", []):
			if not ids.has(required):
				found.append("requires unknown %s in %s" % [required, id])
	for variant: String in tree().variants:
		var v: Dictionary = tree().variants[variant]
		if not recipes.has(v.get("product")) or not rewarded.has(variant):
			found.append("variant product unknown or never unlocked: " + variant)
		for item: String in v.get("need", {}):
			if not recipes.has(item) and not resources.has(item):
				found.append("variant input unknown: %s %s" % [variant, item])
	for field: String in tree().fields:
		if not tree().nodes.any(func(r: Dictionary) -> bool: return r.field == field):
			found.append("field without nodes: " + field)
	# Loops through requires or node conditions.
	for start: String in ids:
		var stack: Array = [[start, []]]
		while not stack.is_empty():
			var entry: Array = stack.pop_back()
			var at: String = entry[0]
			var path: Array = entry[1]
			if at in path:
				found.append("loop: " + " > ".join(path + [at]))
				break
			var row: Dictionary = ids.get(at, {})
			var next: Array = row.get("requires", []).duplicate()
			for condition: String in row.get("discover", []) + row.get("learn", []):
				for part: String in condition.split("|"):
					if part.begins_with("node:"):
						next.append(part.trim_prefix("node:"))
			for n: String in next:
				stack.append([n, path + [at]])
	return found
