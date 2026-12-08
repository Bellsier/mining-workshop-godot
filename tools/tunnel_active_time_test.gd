extends SceneTree
## Tunnel work on active play time, and moving older saves onto it (docs/qa/tunnel-active-time.md).
##   godot --headless --path . --script res://tools/tunnel_active_time_test.gd
## Prints "TUNNEL ACTIVE TIME PASS" and exits 0, or lists the failures and exits 1. Writes no files.

const Workshop = preload("res://scripts/workshop.gd")
const DAY_MS := 86400000.0

var _failures: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	_new_job_counts_active_time()
	_closed_game_adds_nothing()
	_rest_does_not_skip()
	_legacy_wall_clock_job()
	_legacy_clock_set_back()
	_legacy_finished_job()
	_opened_tunnel_stays_open()
	_legacy_play_time_field()
	_damaged_values()
	if _failures.is_empty():
		print("TUNNEL ACTIVE TIME PASS")
		quit(0)
	else:
		print("TUNNEL ACTIVE TIME FAIL %d" % _failures.size())
		quit(1)


func _game() -> Node:
	var game: Node = Workshop.new()
	game.persistence_enabled = false
	root.add_child(game)
	game.set_process(false)
	game.clock_override_ms = 1000000.0
	return game


func _ordered() -> Node:
	var game := _game()
	game.state.gold = 10000.0
	game.state.inventory["alloy"] = 5.0
	game.state.completed_research["tunnelWork"] = true
	_check(game.order_tunnel(), "the tunnel can be ordered")
	return game


## A save from an older build: the same job without workSec, as stored on disk.
func _legacy_save(game: Node, started_at: float) -> String:
	var parsed: Dictionary = JSON.parse_string(game.export_save())
	var world: Dictionary = parsed.state.world
	world.tunnelContract = {"startedAt": started_at, "durationSec": 600}
	return JSON.stringify(parsed)


func _reload(text: String, clock_ms: float) -> Node:
	var copy := _game()
	copy.clock_override_ms = clock_ms
	_check(copy.import_save(text), "the save imports")
	return copy


func _new_job_counts_active_time() -> void:
	var game := _ordered()
	var gold: float = game.state.gold
	_check(game.world.tunnel_contract.workSec == 0.0 and game.tunnel_remaining_sec() == 600.0, "new job: 600 s of work, none done")
	for i in 20:
		game._process(0.5)
	_check(is_equal_approx(game.tunnel_remaining_sec(), 590.0), "new job: ten active seconds count (left %s)" % game.tunnel_remaining_sec())
	game.clock_override_ms += DAY_MS
	game._process(0.5)
	_check(is_equal_approx(game.tunnel_remaining_sec(), 589.5), "new job: wall time alone adds nothing")
	_check(game.advance_tunnel_work(589.5) and game.world.tunnel_unlocked, "new job: opens when the work is done")
	_check(game.state.gold == gold and not game.order_tunnel(), "new job: paid once, no second order")
	game.queue_free()


func _closed_game_adds_nothing() -> void:
	var game := _ordered()
	game.advance_tunnel_work(123.0)
	var copy := _reload(game.export_save(), game.clock_override_ms + 7.0 * DAY_MS)
	copy._tick()
	_check(is_equal_approx(copy.tunnel_remaining_sec(), 477.0), "restart: a week away adds nothing (left %s)" % copy.tunnel_remaining_sec())
	_check(not copy.world.tunnel_unlocked and not copy.order_tunnel(), "restart: still building, no second order")
	game.queue_free()
	copy.queue_free()


func _rest_does_not_skip() -> void:
	var game := _ordered()
	_check(game.begin_rest("6"), "rest: starts")
	for i in 20:
		game._process(0.5)
	_check(is_equal_approx(game.tunnel_remaining_sec(), 590.0), "rest: ten real seconds count once, not eight times (left %s)" % game.tunnel_remaining_sec())
	game.queue_free()


func _legacy_wall_clock_job() -> void:
	var game := _ordered()
	var text := _legacy_save(game, 1000000.0)
	var copy := _reload(text, 1000000.0 + 200000.0)
	_check(is_equal_approx(float(copy.world.tunnel_contract.workSec), 200.0), "legacy: the 200 s of wall time already passed are credited once")
	var later := _reload(copy.export_save(), 1000000.0 + 30.0 * DAY_MS)
	_check(is_equal_approx(later.tunnel_remaining_sec(), 400.0), "legacy: after the move, time away adds nothing (left %s)" % later.tunnel_remaining_sec())
	for node: Node in [game, copy, later]:
		node.queue_free()


func _legacy_clock_set_back() -> void:
	var game := _ordered()
	var copy := _reload(_legacy_save(game, 5000000.0), 1000000.0)
	_check(copy.world.tunnel_contract.workSec == 0.0 and copy.tunnel_remaining_sec() == 600.0, "legacy: a start time in the future credits nothing")
	game.queue_free()
	copy.queue_free()


func _legacy_finished_job() -> void:
	var game := _ordered()
	var gold: float = game.state.gold
	var copy := _reload(_legacy_save(game, 1000000.0), 1000000.0 + 900000.0)
	copy._tick()
	_check(copy.world.tunnel_unlocked and copy.world.tunnel_contract.is_empty(), "legacy: a job the old rule had finished opens")
	_check(copy.state.gold == gold and not copy.order_tunnel(), "legacy: no refund, no second charge")
	game.queue_free()
	copy.queue_free()


func _opened_tunnel_stays_open() -> void:
	var game := _ordered()
	game.advance_tunnel_work(600.0)
	var parsed: Dictionary = JSON.parse_string(game.export_save())
	parsed.state.world.tunnelContract = {"startedAt": 999999999999.0, "durationSec": 600}
	var copy := _reload(JSON.stringify(parsed), 1000000.0)
	copy._tick()
	_check(copy.world.tunnel_unlocked and copy.world.tunnel_contract.is_empty(), "an opened tunnel is never closed by a stale job")
	game.queue_free()
	copy.queue_free()


func _legacy_play_time_field() -> void:
	var game := _game()
	game._restore({"gold": 10, "tunnel_remaining": 250.0, "completed_research": {"tunnelWork": true}})
	_check(is_equal_approx(game.tunnel_remaining_sec(), 250.0) and is_equal_approx(float(game.world.tunnel_contract.workSec), 350.0), "old play-time field: 250 s left becomes 350 s done")
	game.queue_free()


func _damaged_values() -> void:
	var game := _ordered()
	for bad: Variant in [-5, "100", 1e9]:
		var parsed: Dictionary = JSON.parse_string(game.export_save())
		parsed.state.world.tunnelContract = {"startedAt": 1000000.0, "durationSec": 600, "workSec": bad}
		var copy := _reload(JSON.stringify(parsed), 1000000.0)
		var done := float(copy.world.tunnel_contract.get("workSec", -1))
		_check(done >= 0.0 and done <= 600.0, "workSec %s is kept within 0..600 (got %s)" % [bad, done])
		copy.queue_free()
	game.queue_free()


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failures.append(what)
		printerr("TUNNEL ACTIVE TIME FAIL ", what)
