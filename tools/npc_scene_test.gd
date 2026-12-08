extends SceneTree
## The guide's dialogue through the real map interaction (1024 preview), with a fake provider.
##   godot --headless --path . --fixed-fps 60 --script res://tools/npc_scene_test.gd
## 1. With no provider the built-in greeting is shown at once.
## 2. With a slow provider the map shows "thinking", the player can still move, and nothing else changes.
## 3. Leaving the map cancels the request; a late reply shows nothing and the save is unchanged.
## Prints "NPC SCENE PASS" and exits 0, or lists the failures and exits 1. Writes no files.

const World := preload("res://scripts/world/world_state.gd")


class SlowClient:
	var requests: Array = []
	var cancelled: Array = []
	func request(req: Dictionary, cb: Callable) -> void:
		requests.append({"req": req, "cb": cb})
	func cancel(id: String) -> void:
		cancelled.append(id)


var _failures: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var game := root.get_node("Game")
	game.workshop.persistence_enabled = false
	var world := World.new_game(42, true, 12345)
	world.seeded["size"] = 1024
	game.workshop._restore({"world": world.to_dict()})
	change_scene_to_file(game.SURFACE)
	for frame in 4:
		await process_frame
	var map: Node = current_scene.get_node("World")
	var economy: Node = game.workshop
	var guide: Vector2 = map._guide_position(economy)
	var target := {"type": "resident", "id": "guide", "x": guide.x, "y": guide.y, "label": "길잡이와 대화"}
	map.player.position = map.to_px(guide + Vector2(0.5, 0.5))

	map._target = target
	map.interact(map.context_id(target))
	var greeting: String = economy.guide_reply({"event": "greet"}).text
	_check(map._toast.text == greeting, "offline: the built-in greeting is shown at once (%s)" % map._toast.text)

	var client := SlowClient.new()
	economy.npc_talk.client = client
	var before: String = economy.export_save()
	map._target = target
	map.interact(map.context_id(target))
	_check(client.requests.size() == 1 and map._toast.text.contains("생각"), "slow provider: the map shows the guide thinking")
	var start: Vector2 = map.player.position
	Input.action_press("move_right")
	for frame in 20:
		await physics_frame
	Input.action_release("move_right")
	_check(map.player.position.x > start.x, "slow provider: the player keeps walking while waiting")

	var id: String = client.requests[0].req.request_id
	_check(map._toast.text.contains("멈추기"), "slow provider: the toast tells how to stop the talk (%s)" % map._toast.text)
	map.show_toast("새 광맥 발견")
	await physics_frame
	_check(map._region_label.text.contains("길잡이 생각 중"), "slow provider: the thinking line stays after another toast (%s)" % map._region_label.text)
	var bottom: float = map._region_label.position.y + map._region_label.get_line_count() * map.FONT.get_height(10)
	_check(bottom <= 270.0 and map._toast.position.y + map.FONT.get_height(10) <= map._region_label.position.y + 1.0,
		"slow provider: every place line fits the 270 px screen and the toast sits above it (bottom %s)" % bottom)
	var req: Dictionary = client.requests[0].req
	_check(req.scene.place != "" and req.scene.time == economy.calendar_caption() and req.scene.weather == "" and req.day >= 1,
		"context: place, game time and day reach the provider; no weather exists yet (%s)" % req.scene)
	_check(req.player_text == "" and req.player_name == "" and req.get("item", "") == "" and not req.has("event_id"), "context: no player text, name, item or event is sent")

	# A second press while thinking stops the talk; the player keeps playing and the save is unchanged.
	before = economy.export_save()
	map._target = target
	map.interact(map.context_id(target))
	_check(client.cancelled.has(id) and not economy.npc_talk.is_busy() and map._toast.text.contains("멈췄"), "a second press stops the talk")
	_check(economy.export_save() == before, "stopping the talk changes nothing in the save")
	client.requests[0].cb.call({"request_id": id, "ok": true, "text": "멈춘 뒤 대답", "source": "llm"})
	_check(not map._toast.text.contains("멈춘 뒤"), "a reply after stopping is not shown")

	map._target = target
	map.interact(map.context_id(target))
	id = client.requests[1].req.request_id
	# Leave the map through a scene change (a reload of the surface frees this map).
	change_scene_to_file(game.SURFACE)
	for frame in 4:
		await process_frame
	_check(client.cancelled.has(id) and not economy.npc_talk.is_busy(), "leaving the map cancels the request")
	before = economy.export_save()
	client.requests[1].cb.call({"request_id": id, "ok": true, "text": "늦은 대답", "source": "llm", "state_dirty": true})
	_check(economy.export_save() == before, "a late reply after leaving changes nothing in the save")
	economy.npc_talk.client = null

	if _failures.is_empty():
		print("NPC SCENE PASS")
		quit(0)
	else:
		print("NPC SCENE FAIL %d" % _failures.size())
		quit(1)


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failures.append(what)
		printerr("NPC SCENE FAIL ", what)
