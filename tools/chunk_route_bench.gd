extends SceneTree
## Compare the same route in a 256 and 1024 tile world with identical seed and camera.
const World := preload("res://scripts/world/world_state.gd")

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var game := root.get_node("Game")
	var extents := [256, 1024]
	var args := OS.get_cmdline_user_args()
	var budget := 1 if args.has("--bench-paced") else -1
	if args.has("--bench-256"):
		extents = [256]
	elif args.has("--bench-1024"):
		extents = [1024]
	for tiles: int in extents:
		var state := World.new_game(42, true, 12345)
		state.seeded["size"] = tiles
		game.workshop._restore({"world": state.to_dict()})
		change_scene_to_file("res://scenes/world/world_map.tscn")
		await process_frame
		await process_frame
		var map = current_scene.get_node("World")
		# Time every stream step here, including work deferred to later frames.
		map.set_physics_process(false)
		var times: Array[int] = []
		var frame_times_us: Array[int] = []
		var spent_per_stop: Array[int] = []
		var deferred_steps := 0
		var active_cache_peak := 0
		var maximum_chunks := 0
		var peak_static := 0
		for x: int in [0, 4, 8, 12, 16, 20, 24, 20, 16, 12, 8, 4, 0]:
			map.player.position = Vector2(x * 64, 0)
			var total_us := 0
			while true:
				var start := Time.get_ticks_usec()
				map._fill_seeded_near(Vector2(x, 0), budget if tiles == 1024 else -1)
				var spent := Time.get_ticks_usec() - start
				times.append(spent)
				total_us += spent
				maximum_chunks = maxi(maximum_chunks, map._filled_chunks.size())
				peak_static = maxi(peak_static, int(Performance.get_monitor(Performance.MEMORY_STATIC)))
				active_cache_peak = maxi(active_cache_peak, map.state._chunks.size())
				await process_frame
				frame_times_us.append(Time.get_ticks_usec() - start)
				if map._stream_complete:
					break
				deferred_steps += 1
			spent_per_stop.append(total_us)
		times.sort()
		frame_times_us.sort()
		spent_per_stop.sort()
		print(JSON.stringify({"extent": tiles, "seed": 12345, "display": DisplayServer.get_name(), "window": str(root.size),
			"interval_median_us": frame_times_us[frame_times_us.size() / 2], "interval_max_us": frame_times_us.back(),
			"stream_update_median_us": times[times.size() / 2], "stream_update_max_us": times.back(),
			"total_stream_median_us": spent_per_stop[spent_per_stop.size() / 2], "total_stream_max_us": spent_per_stop.back(),
			"deferred_steps": deferred_steps,
			"peak_visible_chunks": maximum_chunks, "peak_cached_chunks": active_cache_peak, "peak_engine_static_bytes": peak_static,
			"native_save_bytes": game.workshop.export_save().to_utf8_buffer().size()}))
	print("CHUNK ROUTE BENCH DONE")
	quit()
