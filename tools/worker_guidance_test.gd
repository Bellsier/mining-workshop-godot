extends SceneTree
## Guidance about workers never asks for what cannot be done:
## - with every place taken and nobody on iron (or coal), the next step says to move a worker, not to hire one;
## - the 채굴 tab says which of the two equally priced buttons also makes room for workers ("확장", not "탐사").
##   godot --headless --path . --script res://tools/worker_guidance_test.gd
## Prints "WORKER GUIDANCE PASS" and exits 0, or lists the failures and exits 1. Writes no files.

const Workshop = preload("res://scripts/workshop.gd")

var _failures := 0


func _initialize() -> void:
	call_deferred("_run")


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failures += 1
		printerr("WORKER GUIDANCE FAIL ", what)


func _texts(node: Node, out: PackedStringArray) -> void:
	if node is Label or node is Button:
		out.append(node.text)
	for child in node.get_children():
		_texts(child, out)


func _run() -> void:
	var game: Node = Workshop.new()
	game.persistence_enabled = false
	root.add_child(game)
	game.set_process(false)
	game._restore({"gold": 100000.0, "first_ticket": true})
	game.hire("gold")
	game.hire("gold")
	for worker: Dictionary in game.state.characters:
		game.assign_worker(worker.id, "iron")
	_check(game.next_hint().contains("한 명 더 뽑으면"), "with room left the hint says to hire: " + game.next_hint())
	while game.state.characters.size() < game.worker_cap():
		if not game.hire("gold"):
			break
	for worker: Dictionary in game.state.characters:
		game.assign_worker(worker.id, "iron")
	_check(game.state.characters.size() == game.worker_cap(), "every place is taken")
	_check(not game.next_hint().contains("뽑으면") and game.next_hint().contains("배치") and game.next_hint().contains("석탄"), "with no room the hint says to move one: " + game.next_hint())

	var hud: Node = preload("res://scripts/workshop_hud.gd").new()
	root.add_child(hud)
	await process_frame
	hud._render_mining(game._mining_snapshot(), "", game.state.inventory, 100000.0)
	var texts := PackedStringArray()
	_texts(hud, texts)
	var all := "\n".join(texts)
	_check(all.contains("확장하면 인부 정원 +4명"), "the base row says what expanding adds")
	_check(all.contains("정원은 그대로"), "an area opened by 탐사 says the room for workers stays")
	print("WORKER GUIDANCE PASS" if _failures == 0 else "WORKER GUIDANCE FAIL %d" % _failures)
	quit(0 if _failures == 0 else 1)
