extends Node
## Autoload "Game": changes scenes and remembers where the player should appear.
## A door (Area2D with door.gd) calls go(scene, spawn); the next scene puts the player at the Marker2D named spawn.

const SURFACE := "res://scenes/world/world_map.tscn"
const EXPEDITION := "res://scenes/expedition/expedition.tscn"
const HudLab := preload("res://scripts/lab/hud_lab.gd")

var expedition_region := ""
var spawn_name := "Start"
var _web_window = null
var _trace_path := ""
var _trace_at := 0
var workshop: Node
## Music, ambience and effects (scripts/audio/audio_director.gd).
var audio: Node
var _hud: CanvasLayer
var _world: Node2D
var _context := ""
var _restoring_position := true
var _transitioning := false

func go(scene_path: String, spawn: String) -> void:
	if _transitioning:
		return
	_transitioning = true
	spawn_name = spawn
	get_tree().call_deferred("change_scene_to_file", scene_path)

func enter_expedition(region: String) -> void:
	if _transitioning or workshop.input_frozen() or not is_instance_valid(workshop.player):
		return
	workshop._record_position()
	workshop.flush(true)
	workshop.player = null
	_context = ""
	_context_action = ""
	_hud.close_workshop()
	_hud.hide()
	expedition_region = region
	go(EXPEDITION, "Start")


func open_expedition_notebook() -> void:
	if expedition_region.is_empty() or workshop.input_frozen():
		return
	_hud.show()
	_hud.open_expedition_notebook(expedition_region)


func leave_expedition() -> void:
	workshop.flush(true)
	_restoring_position = true
	go(SURFACE, "Start")


func _ready() -> void:
	if get_node_or_null("/root/Game") == self:
		audio = preload("res://scripts/audio/audio_director.gd").new()
		audio.name = "Audio"
		add_child(audio)
		# GRAPHICS LAB ("--gfx-lab" / "?lab=1"): render settings and the art manifest; nothing without it.
		var lab := preload("res://scripts/lab/gfx_lab.gd")
		lab.apply(get_window())
		if lab.art_on():
			preload("res://scripts/lab/art_manifest.gd").load_manifest(lab.manifest_path())
			if lab.slice():
				preload("res://scripts/lab/art_manifest.gd").load_slice()
				if lab.astra():
					preload("res://scripts/lab/art_manifest.gd").load_astra()
		workshop = preload("res://scripts/workshop.gd").new()
		workshop.name = "WorkshopEconomy"
		workshop.world_replaced.connect(_reload_world)
		workshop.persistence_enabled = DisplayServer.get_name() != "headless" and "--route-test" not in OS.get_cmdline_user_args() \
			and not lab.active() and not HudLab.active()
		add_child(workshop)
		if (lab.active() or HudLab.active()) and not workshop.data.is_empty():
			# GRAPHICS / HUD LAB: its own world in memory (persistence is off, so it is never saved).
			workshop._restore({"world": lab.lab_world() if lab.active() else HudLab.lab_world()})
		if not workshop.data.is_empty():
			_hud = preload("res://scripts/workshop_hud.gd").new()
			_hud.name = "WorkshopHUD"
			add_child(_hud)
			_hud.setup(workshop)
			_hud.closed.connect(_on_hud_closed)
	if OS.has_feature("web"):
		_web_window = JavaScriptBridge.get_interface("window")
		if is_instance_valid(workshop):
			# The save state goes out the moment it changes, not with the next position report a frame later:
			# an autosave can start and reach the browser store within the same frame.
			workshop.save_status_changed.connect(_publish_save_status)
			_publish_save_status(workshop.save_status)
	if "--trace-position" in OS.get_cmdline_user_args():
		# Test aid: writes the current scene and position to position-trace.txt next to the executable.
		var dir := OS.get_executable_path().get_base_dir() if OS.has_feature("template") else ProjectSettings.globalize_path("res://")
		_trace_path = dir.path_join("position-trace.txt")
	if "--route-test" in OS.get_cmdline_user_args():
		get_tree().call_deferred("change_scene_to_file", "res://scenes/overworld.tscn")
		var t := Node.new()
		t.name = "RouteSelfTest"
		t.set_script(load("res://scripts/self_test.gd"))
		add_child(t)

func bind_level(level: Node2D, player: Node2D) -> void:
	_transitioning = false
	if _hud == null:
		return
	expedition_region = ""
	_hud.show()
	workshop.player = player
	_world = null
	_context = ""
	_hud.set_action("")
	_hud.set_context_hint("")
	_hud.close_workshop()
	var old_hint := level.get_node_or_null("UI/Hint") as Label
	if old_hint != null:
		old_hint.hide()
	_hud._update_hint() # the next-step card follows the place (it waits outside the house in the slice)
	_world = level.get_node_or_null("World")
	if level.name == "House" and preload("res://scripts/lab/gfx_lab.gd").slice():
		preload("res://scripts/lab/gfx_lab.gd").dress_player(player) # the same person inside the house
	_hud.set_torch(_world.torch_act if is_instance_valid(_world) and _world.has_method("torch_act") else Callable())
	var building := level.get_node_or_null("Workshop") as Node2D
	if building != null:
		_world = preload("res://scripts/workshop_world.gd").new()
		_world.name = "WorkshopInteractions"
		level.add_child(_world)
		_world.setup(workshop, building.position + Vector2(0, 24))
	if _restoring_position:
		var saved: Dictionary = workshop.state.position
		var saved_scene := str(saved.get("scene", ""))
		if level.scene_file_path != saved_scene and saved_scene in ["res://scenes/tunnel.tscn", "res://scenes/world/world_map.tscn"]:
			go(saved_scene, "FromOutside")
			return
		_restoring_position = false
		var x: Variant = saved.get("x")
		var y: Variant = saved.get("y")
		if saved_scene == level.scene_file_path and (x is float or x is int) and (y is float or y is int):
			player.position = Vector2(x, y)

func _process(_delta: float) -> void:
	if _hud != null:
		_hud.set_world_controls_hidden(dialog_is_open())
	if _hud == null or not is_instance_valid(workshop.player) or workshop.input_frozen():
		return
	# During a scene change the old world is still valid but no longer in the tree.
	var live := is_instance_valid(_world) and _world.is_inside_tree()
	var next: String = _world.context_at(workshop.player.position) if live else ""
	var action: String = _world.action_label(next) if live else ""
	var garden: String = _world.garden_mode() if live and _world.has_method("garden_mode") else ""
	var garden_text: String = _world.garden_label(garden) if not garden.is_empty() else ""
	if garden_text != _garden_text:
		_garden_text = garden_text
		_hud.set_garden(garden_text, func() -> void: if is_instance_valid(_world): _world.garden_key(_world.garden_mode() == "take"))
	if next != _context or action != _context_action:
		_context = next
		_context_action = action
		_hud.set_action(action, _interact)
		# A touch screen has the action button itself; the E hint is for keyboards only.
		_hud.set_context_hint("E  ·  " + action if not action.is_empty() and not DisplayServer.is_touchscreen_available() else "")

var _context_action := ""
var _garden_text := ""

func _unhandled_key_input(event: InputEvent) -> void:
	if not expedition_region.is_empty() or not (event is InputEventKey and event.pressed and not event.echo) or workshop_is_open() or dialog_is_open():
		return
	match event.physical_keycode:
		KEY_E, KEY_SPACE:
			if not _context.is_empty():
				_interact()
				get_viewport().set_input_as_handled()
		KEY_T:
			# web: T sets a torch down in front or picks the one at hand up
			if is_instance_valid(_world) and _world.has_method("torch_act"):
				_world.torch_act()
				get_viewport().set_input_as_handled()
		KEY_R, KEY_Q:
			# web: R takes a garden decoration back, Q chooses the next kind
			if is_instance_valid(_world) and _world.has_method("garden_key"):
				_world.garden_key(event.physical_keycode == KEY_R)
				get_viewport().set_input_as_handled()

func _interact() -> void:
	if workshop.input_frozen() or _context.is_empty() or workshop_is_open() or dialog_is_open() or map_is_open():
		return
	if _context == "workshop":
		_hud.open_workshop()
		return
	if is_instance_valid(_world) and _world.has_method("interact"):
		var tab: String = _world.interact(_context)
		if tab == "workshop":
			_hud.open_workshop()
		elif not tab.is_empty():
			_hud.open_tab(tab)
	elif is_instance_valid(_world) and _world.has_method("mine_near_vein"):
		_world.mine_near_vein()
	else:
		workshop.mine(_context)

func _on_hud_closed() -> void:
	if not expedition_region.is_empty():
		_hud.hide()


func workshop_is_open() -> bool:
	return _hud != null and _hud.is_workshop_open()

func dialog_is_open() -> bool:
	if is_instance_valid(_world) and _world.get("relation_menu") != null and is_instance_valid(_world.relation_menu) and _world.relation_menu.is_open():
		return true
	return is_instance_valid(_world) and _world.get("dialog") != null and is_instance_valid(_world.dialog) and _world.dialog.is_open()

## HUD LAB: its map window is modal like the menu. Always false outside the lab.
func map_is_open() -> bool:
	var lab := _world.get_node_or_null("HudLab") if is_instance_valid(_world) else null
	return lab != null and lab.map_is_open()

func world_input_blocked() -> bool:
	return workshop_is_open() or dialog_is_open() or map_is_open() or (is_instance_valid(workshop) and (workshop.input_frozen() or workshop.state.has("rest")))

func _notification(what: int) -> void:
	if is_instance_valid(workshop) and what in [NOTIFICATION_WM_CLOSE_REQUEST, NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED]:
		# Closing, losing focus or going to the background: save now, even if only the position changed.
		workshop.flush(true)

## Publishes the player state for tests: window.__trial_* on the web, position-trace.txt with --trace-position.
func report(scene_name: String, pos: Vector2, facing: String) -> void:
	if is_instance_valid(audio) and is_instance_valid(workshop) and workshop.world != null:
		var at := pos / 64.0
		var place: Dictionary = workshop.world.place_at(at) if scene_name == "WorldMap" else {}
		audio.enter(audio.region_for(scene_name, place, at))
	if _trace_path != "" and Time.get_ticks_msec() - _trace_at >= 200:
		_trace_at = Time.get_ticks_msec()
		var f := FileAccess.open(_trace_path, FileAccess.WRITE)
		if f:
			f.store_string("%s %d %d %s\n" % [scene_name, int(pos.x), int(pos.y), facing])
			f.close()
	if _web_window == null:
		return
	_web_window.__trial_scene = scene_name
	_web_window.__trial_x = pos.x
	_web_window.__trial_y = pos.y
	_web_window.__trial_facing = facing
	if is_instance_valid(workshop):
		_web_window.__trial_save_status = workshop.save_status

func _publish_save_status(status: String) -> void:
	if _web_window != null:
		_web_window.__trial_save_status = status

func _reload_world() -> void:
	workshop.player = null
	_restoring_position = true
	go("res://scenes/world/world_map.tscn", "Start")
