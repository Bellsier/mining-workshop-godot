extends Node

signal world_replaced
signal changed
signal feedback(message: String)
signal save_status_changed(status: String)
## An import was applied: the imported save is the game now and is stored (on the web: its commit completed).
signal imported

const Guidance := preload("res://scripts/expedition/guidance.gd")
const NpcTalkAdapter := preload("res://scripts/npc/npc_talk_adapter.gd")
const CrownChimeProvider := preload("res://scripts/npc/crown_chime_provider.gd")
const LocalModelClient := preload("res://scripts/npc/local_model_client.gd")
const World = preload("res://scripts/world/world_state.gd")
const Save = preload("res://scripts/workshop_save.gd")
const Delivery = preload("res://scripts/workshop_delivery.gd")
const Village = preload("res://scripts/workshop_village.gd")
const CraftHuts = preload("res://scripts/craft_huts.gd")
const TechTree = preload("res://scripts/tech_tree.gd")
const Residents = preload("res://scripts/world/village_residents.gd")
const Relations = preload("res://scripts/world/village_relations.gd")
const VillageLayout = preload("res://scripts/village_layout.gd")
const Hud = preload("res://scripts/workshop_hud.gd")
const WorldTerrainScript = preload("res://scripts/world/world_terrain.gd")
const CATALOG := "res://data/web_catalog.json"
## Economy stage A: per-recipe permit cost and trade value, kept apart from the sell price (same numbers).
const ECONOMY_VALUES := "res://data/economy_values.json"
const TICK := 0.1
## web TICKS_PER_SECOND (1000 / TICK_MS): per-tick amounts are rate / this, bit for bit like the original.
const TICKS_PER_SECOND := 10.0
## Ten 0.1 s ticks sum to slightly less than 1 s in floating point; the boundary must not slip a tick.
const TICKET_EPSILON := 0.000001
const WEB_SAVE_SCRIPT := "res://scripts/workshop_web_save.js"
## Where an import keeps the save it replaced, and where a set-aside protected save is kept (web).
## Suffixes of the record keys that sit next to the active web slot ("slot:main" or "slot:preview-1024").
const WEB_IMPORT_BACKUP := ":before-import"
const WEB_PROTECTED_BACKUP := ":protected:"
const WEB_PREVIEW_SLOT := "slot:preview-1024"
## The web store's record key for this page; set when the store script loads.
var _web_slot := "slot:main"
const AUTOSAVE_INTERVAL := 2.0
## Walking alone is saved at most this often (and whenever the page is hidden or closed).
const BACKGROUND_SAVE_INTERVAL := 15.0
const LOAD_RETRY_DELAYS := [0.5, 1.5, 3.0]
const FAILURE_RETRY_DELAYS := [2.0, 4.0, 8.0, 16.0, 30.0]
const QUOTA_RETRY_DELAYS := [15.0, 30.0, 60.0]
const LOCK_WAIT_MS := 3000
## Workshop-only recipes (catalog workshopOnly) are made only in a craft hut, as in the web original's
## startCraft. Switched on together with the huts themselves: with it off they are made on the recipe cards.
const WORKSHOP_ONLY_IN_HUTS := true
## Statuses that need the player's decision before saving can go on.
const CHOICE_STATUSES := ["unavailable", "other_tab", "protected", "conflict"]

var data: Dictionary = {}
var state: Dictionary = {}
var world: RefCounted
var player: Node2D
var persistence_enabled := true
## loading | pending | saving | saved | saved_basic | importing | failed | quota |
## unavailable | other_tab | protected | conflict | idle
var save_status := "idle"
## Extra words for the status (load attempt, error name, protected reason).
var save_detail := ""
## "strict" when the browser promised the last write reached storage, "basic" otherwise, "" before a write.
var save_durability := ""
## Browser storage persistence: yes | no | unsupported | unknown | "" (not asked yet).
var storage_persisted := ""
var _tables: Dictionary = {}
var _calendar_fraction := 0.0
var _elapsed := 0.0
var _save_elapsed := 0.0
var _web_api: JavaScriptObject
var _web_callbacks: Dictionary = {}
var _web_revision := ""
## "" | claim | loading | autosave | import | set_aside
var _web_operation := ""
var _web_candidate: Dictionary = {}
var _migrated_from := ""
var _legacy_save: Dictionary = {}
var _legacy_present := false
var _load_attempt := 0
var _keep_session_if_missing := false
var _choice_pending := false
var _offline := false
var _protected_raw := ""
var _protected_reason := ""
var _protected_revision := ""
## Set once this tab's progress has been exported after a conflict; only then may it be replaced.
var _conflict_exported := false
var _protected_source := ""
var _protected_exported := false
var _dirty := false
var _dirty_gameplay := false
var _save_error := OK
var _save_blocked := false
var _retry_at := 0.0
var _retry_count := 0
var _last_commit_at := -INF
var _flush_after_operation := false
var _web_candidate_gameplay := false
## A change the save label should show as waiting ("pending"): a player action or a move. What the game
## produces by itself every tick (workers, huts, timers) is only written by the regular autosave, as in the
## web original, whose label keeps showing the last save between its periodic saves.
var _dirty_shown := false
var _web_candidate_shown := false
## Web world switch waiting for its last save: "" (none), "1024" or "main". While set, input and game time
## stop, so nothing new is changed after the final snapshot. It ends by reopening the page at the other world
## (that save succeeded) or by staying here (failed, conflict, quota, blocked, or too slow). Never retried.
var _world_transition := ""
var _world_transition_deadline := 0.0
const WORLD_TRANSITION_TIMEOUT := 20.0

func _ready() -> void:
	var catalog: Variant = JSON.parse_string(FileAccess.get_file_as_string(CATALOG))
	if not catalog is Dictionary:
		push_error("Could not load the web game catalog: " + CATALOG)
		set_process(false)
		return
	data = catalog
	var values: Variant = JSON.parse_string(FileAccess.get_file_as_string(ECONOMY_VALUES))
	data["economy_values"] = values.get("recipes", {}) if values is Dictionary and values.get("recipes") is Dictionary else {}
	for table in ["resources", "recipes", "research", "sites", "rarity"]:
		_tables[table] = {}
		for row: Dictionary in data[table]:
			_tables[table][row.key] = row
	var saved := Save.load_game() if persistence_enabled else {}
	var present := persistence_enabled and Save.has_file()
	if persistence_enabled and OS.has_feature("web"):
		# The first web build kept the save in Godot's user:// folder. It is only read, for migration.
		_legacy_save = saved
		_legacy_present = present
		_web_operation = "claim"
		_set_save_status("loading")
		_restore({})
		_start_web.call_deferred()
	else:
		_load_initial_state(saved, present)
		if not persistence_enabled:
			_set_save_status("idle")
	# The player's own opt-in from an earlier session; never in headless runs (tests, CI) or on the web.
	if persistence_enabled and DisplayServer.get_name() != "headless" and model_supported() and _read_model_setting():
		set_model_enabled(true, false)

## Desktop start (and the web's Godot-file fallback): a present file that cannot be read is protected.
func _load_initial_state(saved: Dictionary, present: bool) -> void:
	_clear_protected()
	_dirty = false
	_dirty_gameplay = false
	_dirty_shown = false
	if present and not _valid_save_state(saved):
		_protect(Save.read_raw(), "", ProjectSettings.globalize_path(Save.active_path()))
		_restore({})
		return
	_save_blocked = false
	_save_error = OK
	_restore(saved if present else _new_desktop_world())
	if not present:
		_dirty = persistence_enabled
		_dirty_gameplay = persistence_enabled
	_last_commit_at = _now() if present else -INF
	# Normalizing an older save can change it; it is then saved again on the next tick.
	_set_save_status("pending" if _dirty or not present else "saved")

## Opens the other world: the main save or the development 1024 world (its own save, fresh at first).
## Only from a fully saved state, so leaving never drops progress. The web build reloads the page at the
## other address; the desktop build swaps the save file in place. Neither save is overwritten.
func preview_world() -> bool:
	return Save.is_preview_1024()

func open_world(to_1024: bool) -> bool:
	if Save.is_preview_1024() == to_1024:
		return false
	if not persistence_enabled:
		return _reject("저장을 쓰지 않는 실행이라 월드를 바꿀 수 없어요.")
	if input_frozen() or is_protected() or _save_blocked or not is_instance_valid(player):
		return _reject("지금은 월드를 바꿀 수 없어요. 저장 상태를 먼저 확인해 주세요.")
	if OS.has_feature("web"):
		if _web_api == null:
			return _reject("지금은 월드를 바꿀 수 없어요. 저장 상태를 먼저 확인해 주세요.")
		# The browser saves asynchronously: wait for this one save, then switch (see _continue_world_transition).
		_world_transition = "1024" if to_1024 else "main"
		_world_transition_deadline = _now() + WORLD_TRANSITION_TIMEOUT
		feedback.emit("저장을 마치고 월드를 바꿔요.")
		# Always write the final snapshot, even if only the game's own ticks changed it.
		_dirty = true
		flush(true)
		_continue_world_transition()
		return world_transition_pending()
	flush(true)
	# "saved_basic" is a finished save too (the browser only keeps it without a durability promise).
	if _dirty or save_status not in ["saved", "saved_basic"]:
		return _reject("저장이 끝난 뒤에 다시 눌러 주세요. 지금 월드는 그대로예요.")
	Save.choose_world("1024" if to_1024 else "main")
	_load_initial_state(Save.load_game(), Save.has_file())
	world_replaced.emit()
	changed.emit()
	return true

func _new_desktop_world() -> Dictionary:
	if not Save.is_preview_1024():
		return {}
	var preview := World.new_game(-1, true)
	preview.seeded["size"] = World.LARGE_SEEDED_SIZE
	var history := "mirror" if preview.layout_seed % 2 == 0 else "pillar"
	return {"world": preview.to_dict(), "historic_event": history}

## Called after each web save finishes while a world switch waits: switches only after a successful save
## that holds everything (input and time are stopped meanwhile); any failure cancels and stays here.
func _continue_world_transition() -> void:
	if _world_transition.is_empty() or _world_transition == "leaving" or not _web_operation.is_empty():
		return
	if _save_blocked or _choice_pending or _dirty or save_status not in ["saved", "saved_basic"]:
		_cancel_world_transition("저장이 끝나지 않아 월드를 바꾸지 않았어요. 지금 월드는 그대로예요.")
		return
	var to_1024 := _world_transition == "1024"
	_world_transition = "leaving"
	# The page normally unloads right away; if the browser keeps it, input comes back after this pause.
	_world_transition_deadline = _now() + 10.0
	_web_api.openWorld(to_1024)

func _cancel_world_transition(message: String) -> void:
	if _world_transition.is_empty():
		return
	_world_transition = ""
	_world_transition_deadline = 0.0
	feedback.emit(message)
	changed.emit()

func world_transition_pending() -> bool:
	return not _world_transition.is_empty()

func input_frozen() -> bool:
	return not _world_transition.is_empty() or _web_operation in ["claim", "loading", "import", "set_aside"] or _choice_pending

func _set_save_status(status: String, detail := "") -> void:
	if status == save_status and detail == save_detail:
		return
	save_status = status
	save_detail = detail
	save_status_changed.emit(status)

func _mark_dirty(slow_cadence := false, background := false) -> void:
	_dirty = true
	if not slow_cadence:
		_dirty_gameplay = true
	if background:
		return
	_dirty_shown = true
	if save_status in ["idle", "saved", "saved_basic"] and persistence_enabled:
		_set_save_status("pending")

func _now() -> float:
	return Time.get_ticks_msec() / 1000.0

# --- web storage --------------------------------------------------------------------------------------

func _start_web() -> void:
	var source := FileAccess.get_file_as_string(WEB_SAVE_SCRIPT)
	if not source.is_empty():
		JavaScriptBridge.eval(source, true)
		_web_api = JavaScriptBridge.get_interface("miningWorkshopSave")
	if _web_api == null:
		_on_web_load(["error", "", "", "", "no-api"])
		return
	_web_slot = str(_web_api.slotName())
	if _web_slot == WEB_PREVIEW_SLOT:
		# Opened as "?world=1024": a separate slot that never migrates the first web build's save.
		Save.choose_world("1024")
		_legacy_present = false
		_legacy_save = {}
	_web_api.onHide(_web_callback(_on_page_hidden))
	_web_api.persist(false, _web_callback(_on_persist))
	_claim()

## One JavaScript callback per handler, created once and kept referenced while the browser may call it.
## (Only one storage request runs at a time, so a handler never has two answers in flight.)
func _web_callback(method: Callable) -> JavaScriptObject:
	var key := method.get_method()
	if not _web_callbacks.has(key):
		_web_callbacks[key] = JavaScriptBridge.create_callback(method)
	return _web_callbacks[key]

func _claim() -> void:
	_web_operation = "claim"
	_set_save_status("loading")
	_web_api.claim(LOCK_WAIT_MS, _web_callback(_on_claim))

func _on_claim(args: Array) -> void:
	if str(args[0]) == "busy":
		_web_operation = ""
		_save_blocked = true
		_enter_choice("other_tab")
		return
	_load_attempt = 0
	_web_load()

func _web_load() -> void:
	_web_operation = "loading"
	_load_attempt += 1
	_set_save_status("loading", "%d/%d" % [_load_attempt, LOAD_RETRY_DELAYS.size() + 1] if _load_attempt > 1 else "")
	_web_api.load(JSON.stringify([OS.get_user_data_dir()]), _web_callback(_on_web_load))

func _on_web_load(args: Array) -> void:
	var status := str(args[0])
	var text := str(args[1]) if args.size() > 1 else ""
	var revision := str(args[2]) if args.size() > 2 else ""
	var source := str(args[3]) if args.size() > 3 else ""
	var detail := str(args[4]) if args.size() > 4 else ""
	if status == "error":
		if _web_api != null and _load_attempt <= LOAD_RETRY_DELAYS.size():
			# Busy disks and slow devices often answer on a second try.
			get_tree().create_timer(LOAD_RETRY_DELAYS[_load_attempt - 1]).timeout.connect(_web_load)
			_set_save_status("loading", "%d/%d" % [_load_attempt + 1, LOAD_RETRY_DELAYS.size() + 1])
			return
		# The save could not be read. It is NOT treated as empty: nothing is written until it can be.
		_web_operation = ""
		_save_blocked = true
		_save_error = ERR_CANT_OPEN
		if not _offline:
			# Shown while the store is unreadable; the 1024 world shows a 1024 world, never the main one.
			_restore(_legacy_save if _valid_save_state(_legacy_save) else _new_desktop_world())
		_enter_choice("unavailable", detail)
		world_replaced.emit()
		changed.emit()
		return
	_web_operation = ""
	_clear_protected()
	_offline = false
	_save_blocked = false
	_save_error = OK
	_migrated_from = ""
	_dirty = false
	_dirty_gameplay = false
	_dirty_shown = false
	match status:
		"loaded", "migrate":
			var parsed := Save.parse_game(text)
			if not _valid_save_state(parsed):
				_web_revision = revision
				_protect(text, revision, source)
				_restore({})
			else:
				_web_revision = revision
				_restore(parsed)
				if status == "migrate":
					_migrated_from = source
					_mark_dirty()
				else:
					_set_save_status("saved")
		"invalid":
			_web_revision = revision
			_protect(text, revision, source)
			_restore({})
		_:
			_web_revision = ""
			if _legacy_present:
				if _valid_save_state(_legacy_save):
					_restore(_legacy_save)
					_migrated_from = "user://" + Save.SAVE_PATH.get_file()
					_mark_dirty()
				else:
					_protect(Save.read_raw(), "", "user://" + Save.SAVE_PATH.get_file())
					_restore({})
			elif _keep_session_if_missing:
				_mark_dirty()
			else:
				_restore(_new_desktop_world())
				_mark_dirty()
	_keep_session_if_missing = false
	# What is in memory now matches the store: walking alone waits a full interval before the next write.
	_last_commit_at = _now()
	if not is_protected():
		_choice_pending = false
		_set_save_status("pending" if _dirty else "saved")
	world_replaced.emit()
	changed.emit()

func _on_page_hidden(_args: Array) -> void:
	flush(true)

func _on_persist(args: Array) -> void:
	storage_persisted = str(args[0])
	changed.emit()
	save_status_changed.emit(save_status)

# --- protected saves and recovery choices ---------------------------------------------------------------

func _protect(raw: String, revision: String, source: String) -> void:
	_protected_raw = raw
	_protected_revision = revision
	_protected_source = source
	_protected_exported = false
	var parser := JSON.new()
	var envelope: Variant = parser.data if not raw.is_empty() and parser.parse(raw) == OK else null
	var version: Variant = envelope.get("version") if envelope is Dictionary else null
	_protected_reason = "future" if (version is int or version is float) and float(version) > Save.SAVE_VERSION else "corrupt"
	_save_blocked = true
	_save_error = ERR_FILE_CORRUPT
	_enter_choice("protected", _protected_reason)

func _clear_protected() -> void:
	_protected_raw = ""
	_protected_reason = ""
	_protected_revision = ""
	_protected_source = ""
	_protected_exported = false

func _enter_choice(status: String, detail := "") -> void:
	if status == "conflict" and save_status != "conflict":
		_conflict_exported = false
	_choice_pending = true
	_set_save_status(status, detail)
	changed.emit()

func is_protected() -> bool:
	return not _protected_source.is_empty()

## What the save UI should offer now: {status, title, message, modal, actions: [{id, label, enabled}]}.
func save_notice() -> Dictionary:
	var notice := {"status": save_status, "title": "", "message": "", "modal": _choice_pending, "actions": []}
	var actions: Array = notice.actions
	match save_status:
		"unavailable":
			notice.title = "저장을 불러오지 못했어요"
			notice.message = "브라우저 저장소가 응답하지 않아요(%s). 기존 저장은 그대로 두었고, 확인될 때까지 아무것도 덮어쓰지 않아요." % (save_detail if not save_detail.is_empty() else "원인 미상")
			if _offline:
				notice.message += " 지금 진행은 저장되지 않아요. 다시 시도해서 기존 저장을 찾으면 그 저장으로 바뀌니, 필요하면 먼저 내보내세요."
			actions.append({"id": "retry", "label": "다시 시도", "enabled": true})
			actions.append({"id": "export_current", "label": "현재 진행 내보내기", "enabled": true})
			actions.append({"id": "offline", "label": "저장 없이 계속", "enabled": _choice_pending})
		"other_tab":
			notice.title = "다른 탭에서 게임이 열려 있어요"
			notice.message = "저장이 섞이지 않도록 이 탭에서는 저장하지 않아요. 다른 탭을 닫은 뒤 다시 확인하세요. 둘러보기는 새 게임으로 열리고 저장되지 않아요."
			actions.append({"id": "retry", "label": "다시 확인", "enabled": true})
			actions.append({"id": "offline", "label": "저장 없이 둘러보기", "enabled": _choice_pending})
		"conflict":
			notice.title = "다른 곳에서 더 최근에 저장했어요"
			notice.message = "이 탭의 진행은 저장되지 않았고, 다른 곳의 저장도 덮어쓰지 않았어요. 두 진행을 모두 지키려면 이 탭 진행을 먼저 내보내세요. 내보낸 뒤에만 최신 저장을 불러올 수 있어요."
			actions.append({"id": "export_current", "label": "이 탭 진행 내보내기", "enabled": true})
			actions.append({"id": "retry", "label": "최신 저장 불러오기", "enabled": _conflict_exported})
			actions.append({"id": "offline", "label": "저장 없이 계속", "enabled": _choice_pending})
		"protected":
			notice.title = "이 저장은 열 수 없어서 보호 중이에요"
			notice.message = ("더 새로운 버전의 게임에서 만든 저장이에요." if _protected_reason == "future" else "저장 내용이 손상됐거나 형식이 달라요.") + \
				" 원본은 그대로 있어요. 원본을 내보낸 뒤에만 보관 처리하고 새로 시작하거나 다른 저장을 가져올 수 있어요."
			actions.append({"id": "export_raw", "label": "원본 저장 내보내기", "enabled": true})
			actions.append({"id": "set_aside", "label": "원본 보관 후 새로 시작", "enabled": _protected_exported})
			if OS.has_feature("web"):
				actions.append({"id": "retry", "label": "다시 확인", "enabled": true})
			actions.append({"id": "offline", "label": "저장 없이 둘러보기", "enabled": _choice_pending})
		"failed", "quota":
			notice.title = "저장 공간이 부족해요" if save_status == "quota" else "자동 저장에 실패했어요"
			notice.message = "마지막으로 저장된 내용은 그대로예요. 잠시 뒤 자동으로 다시 시도해요. JSON 백업을 권해요."
			actions.append({"id": "retry_save", "label": "지금 다시 저장", "enabled": true})
			actions.append({"id": "export_current", "label": "현재 진행 내보내기", "enabled": true})
	return notice

## Runs a choice from save_notice(). Returns text to show for the export actions, "" otherwise.
func save_action(id: String) -> String:
	match id:
		"retry":
			if not OS.has_feature("web") or _web_api == null or not _web_operation.is_empty():
				return ""
			if save_status == "conflict" and not _conflict_exported:
				_reject("이 탭 진행을 먼저 내보내 주세요. 내보내지 않으면 사라져요.")
				return ""
			_keep_session_if_missing = _offline and _dirty_gameplay
			_choice_pending = false
			if save_status == "other_tab":
				_claim()
			else:
				_load_attempt = 0
				_web_load()
		"offline":
			_choice_pending = false
			_offline = true
			_save_blocked = true
			changed.emit()
			save_status_changed.emit(save_status)
		"export_current":
			var text := export_save()
			if save_status == "conflict" and not text.is_empty():
				_conflict_exported = true
				if OS.has_feature("web"):
					download_save()
				changed.emit()
				save_status_changed.emit(save_status)
			return text
		"export_raw":
			return export_protected()
		"set_aside":
			set_aside_protected({})
		"retry_save":
			_retry_at = 0.0
			flush(true)
		"persist":
			if _web_api != null:
				_web_api.persist(true, _web_callback(_on_persist))
	return ""

## The protected save exactly as stored. On the web it is also offered as a file download.
func export_protected() -> String:
	if not is_protected():
		return ""
	_protected_exported = true
	if OS.has_feature("web") and not _protected_raw.is_empty():
		var stamp := Time.get_datetime_string_from_system().replace(":", "-")
		JavaScriptBridge.download_buffer(_protected_raw.to_utf8_buffer(), "mining-workshop-protected-%s.json" % stamp, "application/json")
	changed.emit()
	save_status_changed.emit(save_status)
	return _protected_raw

## Offers the current progress as a file download (web).
func download_save() -> bool:
	var text := export_save()
	if text.is_empty() or not OS.has_feature("web"):
		return false
	var stamp := Time.get_datetime_string_from_system().replace(":", "-")
	JavaScriptBridge.download_buffer(text.to_utf8_buffer(), "mining-workshop-save-%s.json" % stamp, "application/json")
	return true

## Keeps the protected save (renamed on desktop, moved to a backup key on the web) and starts saving
## `replacement` ({} = a new game) in its place. Requires the original to have been exported first.
func set_aside_protected(replacement: Dictionary) -> bool:
	if not is_protected():
		return false
	if not _protected_exported:
		return _reject("먼저 원본 저장을 내보내 주세요. 원본은 그대로 보호하고 있어요.")
	if not _web_operation.is_empty():
		return _reject("저장 확인 중이에요. 잠시 후 다시 시도해 주세요.")
	var candidate := _prepare_replacement(_new_desktop_world() if replacement.is_empty() else replacement)
	if OS.has_feature("web") and persistence_enabled:
		var backup := _web_slot + WEB_PROTECTED_BACKUP + (_protected_revision if not _protected_revision.is_empty() else Crypto.new().generate_random_bytes(8).hex_encode())
		var expected := _protected_revision if _protected_source == _web_slot else ""
		_web_candidate = candidate
		if _start_web_commit("set_aside", candidate, expected, {"overwriteInvalid": true, "backupKey": backup}):
			return true
		_enter_choice("protected", _protected_reason)
		return false
	var kept := Save.set_aside_protected()
	if kept.is_empty():
		return _reject("원본 저장을 보관하지 못해서 아무것도 바꾸지 않았어요.")
	if persistence_enabled and Save.save_game(candidate) != OK:
		_report_save_failure("write")
		return _reject("원본은 %s 에 보관했지만 새 저장을 쓰지 못했어요." % kept[0].get_file())
	_clear_protected()
	_choice_pending = false
	_offline = false
	_save_blocked = false
	_apply_import(candidate, "원본 저장을 %s 로 보관했어요." % kept[0].get_file())
	return true

func _restore(source: Dictionary, mark_changes := true) -> void:
	npc_talk.begin_generation()
	_held_items = {}
	if mark_changes:
		# What is in hand in the garden belongs to the game that was running, not to the save read now.
		garden_ui.carry = -1
	state = {
		"gold": 0.0, "inventory": {}, "completed_research": {}, "unlocked_sites": {"abandonedMine": true},
		"characters": [], "automation": {"craft": {}, "sell_owned": {}, "sell": {}, "target": {}},
		"queue": {}, "tickets": 0, "ticket_elapsed": 0.0, "first_ticket": false,
		"hq_level": 0, "craft_facility": 1, "facility": {}, "workforce": {}, "stats": {},
		"position": {}, "tunnel_open": false, "tunnel_remaining": 0.0, "last_pull": {}, "auto_line_logged": false,
	}
	state.merge(source, true)
	state["active_seconds"] = _count(source.get("active_seconds"), 0)
	_calendar_fraction = 0.0
	# The original's ticket interval starts again at every page load; it is not carried in the save.
	state.ticket_elapsed = 0.0
	# An imported web save's parsed copy is rebuilt from its original bytes when it is not stored.
	if not state.get("legacy_web_save") is Dictionary:
		var original := Save.legacy_original(state)
		if original.status == "ok":
			state.legacy_web_save = original.payload.duplicate(true)
	var legacy: Dictionary = _dictionary(state.get("legacy_web_save"))
	var legacy_run := _dictionary(legacy.get("run"))
	var village_source: Variant = source.get("village", legacy_run.get("village"))
	# A Godot save from before the village layout was ported has no sites: those of the web save it was
	# imported from are taken from that save (the plaza, the garden and its decorations too).
	var legacy_village := _dictionary(legacy_run.get("village"))
	if village_source is Dictionary and not village_source.has("sites") and legacy_village.has("sites"):
		village_source = village_source.duplicate()
		for key in ["sites", "district", "decor"]:
			if legacy_village.has(key):
				village_source[key] = legacy_village[key]
	state["village"] = Village.load_progress(village_source)
	_village_try_key = ""
	if not legacy.is_empty() and not source.has("characters"):
		var run := legacy_run
		var permanent := _dictionary(legacy.get("permanent"))
		var records: Variant = run.get("characters", [])
		if records is Array:
			for record in records:
				if _valid_worker(record):
					state.characters.append(record.duplicate(true))
		state.unlocked_sites.merge(_dictionary(run.get("unlockedSites")), true)
		state.unlocked_sites.abandonedMine = true
		var sale_owned := _dictionary(run.get("autoSell"))
		var sale_switches := _dictionary(run.get("autoSellOn"))
		for id: String in sale_owned:
			var bought: bool = sale_owned[id] is bool and sale_owned[id]
			sale_owned[id] = bought
			if bought and _tables.recipes.has(id) and not sale_switches.get(id) is bool:
				# The original only added a switch after auto-sell was already purchasable.
				sale_switches[id] = true
		state.automation = {"craft": _dictionary(run.get("autoCraft")), "sell_owned": sale_owned,
			"sell": sale_switches, "target": _dictionary(run.get("craftTarget"))}
		state.queue = run.get("craftQueue", {})
		state.tickets = _count(permanent.get("tickets"), 0)
		state.first_ticket = bool(permanent.get("firstGachaGranted", false))
		state.hq_level = _count(run.get("hqLevel"), 0)
		state.craft_facility = maxi(1, _count(run.get("craftFacility"), 1))
		state.facility = _dictionary(run.get("facility"))
		state.workforce = _dictionary(run.get("workforce"))
		state.tunnel_open = bool(_dictionary(run.get("world")).get("tunnelUnlocked", false))
		state.last_pull = _dictionary(run.get("lastPull")) if _valid_worker(run.get("lastPull")) else {}
		state.auto_line_logged = run.get("autoLineLogged") == true

	state.queue = _restore_queue(state.queue)
	_clean_values()
	var legacy_world := _dictionary(legacy_run.get("world"))
	var world_data: Dictionary = source.get("world", legacy_world)
	if not source.has("world") and (legacy_world.has("base") or legacy_world.has("mines") or not World.seeded_context(legacy_world).is_empty()):
		world_data = _restore_legacy_mines(legacy_world)
	# A Godot save written before huts, torches and the tunnel job were ported has none of them in its world.
	# Those of the web save it was imported from are then taken from that save, so they are not lost.
	for key in ["workshops", "torches", "tunnelContract"]:
		if not world_data.has(key) and legacy_world.has(key):
			world_data = world_data.duplicate()
			world_data[key] = legacy_world[key]
	world = World.from_dict(world_data) if world_data.has("mines") else World.new_game()
	if not world_data.has("mines"):
		world.workshops = CraftHuts.sanitize(world_data.get("workshops", []), _hut_recipe_keys(), world.is_seeded(), int(world.seeded.get("size", World.SEEDED_SIZE)))
		world.torches = World.sanitize_torches(world_data.get("torches", []), world.is_seeded(), int(world.seeded.get("size", World.SEEDED_SIZE)))
		world.tunnel_contract = {} if world.tunnel_unlocked else World.sanitize_contract(world_data.get("tunnelContract"))
	# Builds before the wall-clock job counted the tunnel down in play time (tunnel_remaining): that job
	# goes on from where it stood.
	var remaining_before := float(state.get("tunnel_remaining", 0.0))
	if world.tunnel_contract.is_empty() and remaining_before > 0.0 and not world.tunnel_unlocked:
		var duration := float(data.balance.tunnel.DURATION_SEC)
		world.tunnel_contract = {"startedAt": now_ms() - (duration - minf(remaining_before, duration)) * 1000.0, "durationSec": duration,
			"workSec": duration - minf(remaining_before, duration)}
	_migrate_wall_clock_tunnel()
	World.set_current(world)
	# Like the web researchSyncFromState: huts or automation already in use count as researched.
	var in_use := CraftHuts.research_in_use(world.workshops, _dictionary(state.automation.get("craft")))
	if in_use.any(func(key: String) -> bool: return state.completed_research.get(key, false) != true):
		state.completed_research = _dictionary(state.completed_research)
		for key in in_use:
			state.completed_research[key] = true
	world.exploration_gear = bool(state.completed_research.get("explorationGear", false))
	if state.tunnel_open and not world.tunnel_unlocked:
		world.unlock_tunnel()
	state.tunnel_open = world.tunnel_unlocked
	world.discovered.connect(func(_mine): _mark_dirty())
	world.tunnel_opened.connect(func(_added): _mark_dirty())
	# A web save's player stands where it was (web sanitizePlayer: inside the world, on walkable ground; else the
	# base). 1 world unit is 64 px on the Godot map.
	if state.position.is_empty() and not legacy_world.is_empty() and not source.has("world"):
		var p := _dictionary(legacy_world.get("player"))
		var px: Variant = p.get("x")
		var py: Variant = p.get("y")
		if (px is float or px is int) and (py is float or py is int) and is_finite(float(px)) and is_finite(float(py)) \
				and WorldTerrainScript.is_point_walkable(float(px), float(py), world.tunnel_unlocked):
			state.position = {"scene": "res://scenes/world/world_map.tscn", "x": float(px) * 64.0, "y": float(py) * 64.0}
	# Trial-scene pixels are not coordinates on the unified world map.
	if str(state.position.get("scene", "")) in ["res://scenes/overworld.tscn", "res://scenes/tunnel.tscn"]:
		state.position = {}
	# The NPC block is read only once the load is confirmed; it is written back only after a state change.
	npc_talk.needs_export = false
	npc_provider.import_state(state.get("crown_chime"))
	_record_world(false, mark_changes)

func _record_world(background := false, mark_changes := true) -> void:
	_record_npc(background, mark_changes)
	if world == null:
		return
	var value: Dictionary = world.to_dict()
	if state.get("world", {}) != value:
		state["world"] = value
		if mark_changes:
			_mark_dirty(false, background)
	state.tunnel_open = world.tunnel_unlocked

func investigate_landmark(id: String) -> String:
	if not world.tunnel_unlocked or input_frozen():
		return ""
	var before: Dictionary = world.story.duplicate()
	var result: String = World.Story.investigate(world.story, id)
	if before != world.story:
		_record_world()
		changed.emit()
	return result

func expedition_action(region: String, id: String) -> String:
	if not world.tunnel_unlocked or input_frozen() or not World.Expeditions.allowed(region, world.story, world.expedition):
		return ""
	var before: Dictionary = world.expedition.duplicate(true)
	var result := World.Expeditions.act(region, id, world.expedition, state.completed_research.get("crystalSeparator", false) == true)
	if before != world.expedition:
		_record_world()
		changed.emit()
	return result


func record_temple(checkpoint: Dictionary, endings: Array[String]) -> void:
	if not world.tunnel_unlocked or input_frozen():
		return
	var new_ending := false
	for ending: String in endings:
		if not world.expedition.has(ending):
			world.expedition[ending] = true
			new_ending = true
	# 23.4.8: the real history (A 백미러 / B 돌기둥) is settled once per game when the temple story first
	# happens, kept in the save and never changed by replaying the temple. The large world settles it at
	# creation from its seed; the normal world, whose map is the same for everyone, settles it here.
	if new_ending and not str(state.get("historic_event", "")) in ["mirror", "pillar"]:
		state["historic_event"] = "mirror" if randi() % 2 == 0 else "pillar"
		_mark_dirty()
	if new_ending or world.expedition.get("temple") != checkpoint:
		world.expedition["temple"] = checkpoint
		_record_world()
		if new_ending:
			changed.emit()

# --- world veins (web factory.js secureMine / mineMine, interact.js) --------------------------------------

## What pressing E at a vein does: "secure" (unsecured, its area open), "mine" (secured), "locked" (its area
## is still closed) or "" (unknown or still hidden).
func vein_action(id: String) -> String:
	var vein: Dictionary = world.mine_by_id(id)
	if vein.is_empty() or not world.is_discovered(vein):
		return ""
	if vein.get("developmentState") == "secured":
		return "mine"
	return "secure" if World.Ores.is_new_ore(vein.resource) or is_resource_open(str(vein.resource)) else "locked"

## Secures a found vein whose area is open: from then on it yields miningPower * grade * MINE_RATE_PER_GRADE
## per second (times the multiplier) and can be mined by hand.
func secure_vein(id: String) -> bool:
	var vein: Dictionary = world.mine_by_id(id)
	if vein.is_empty() or vein.get("developmentState") != "unsecured" or not world.is_discovered(vein):
		return false
	if not World.Ores.is_new_ore(vein.resource) and not is_resource_open(str(vein.resource)):
		var site: Dictionary = _tables.sites.get(_tables.resources.get(vein.resource, {}).get("site", ""), {})
		return _reject("%s 해금이 필요해요." % site.get("name", "지역"))
	world.secure(id)
	_record_world()
	return _updated("광맥 확보 · %s (%d, %d)" % [_label(vein.resource), int(vein.x), int(vein.y)])

## Mines a secured vein by hand: miningPower times the multiplier. Now and then an unidentified relic turns up
## (more often in a relic vein and beyond the mountains).
func mine_vein(id: String) -> bool:
	var vein: Dictionary = world.mine_by_id(id)
	if vein.is_empty() or not world.is_discovered(vein) or vein.get("developmentState") != "secured":
		return false
	if (not _tables.resources.has(vein.resource) and not World.Ores.is_new_ore(vein.resource)) or not (float(vein.get("miningPower", 0)) > 0.0):
		return false
	var amount := float(vein.miningPower) * _multiplier()
	_add(vein.resource, amount)
	var beyond := WorldTerrainScript.region_at(float(vein.x), float(vein.y)) == "beyond"
	var relic_found := Village.mine(data, state.village, str(vein.resource), beyond)
	return _updated("%s +%s%s" % [_label(vein.resource), Hud.format_quantity(amount), " · 미감정 유물!" if relic_found else ""])

## Passive yield of one secured vein per second, before the multiplier (web mineBaseRate).
func vein_rate(vein: Dictionary) -> float:
	return float(vein.miningPower) * float(vein.grade) * float(data.balance.mining.MINE_RATE_PER_GRADE)

## Automatic income of a resource per second (web autoRate): workers, workforce and secured veins.
func auto_rate(id: String) -> float:
	var workers := 0.0
	for c: Dictionary in state.characters:
		if c.get("resource") == id:
			workers += float(c.mining) * float(c.carry) * float(c.move) / float(data.balance.worker.EFFECTIVE_DIVISOR)
	var workforce := float(state.workforce.get(id, 0)) * float(data.balance.mining.WORKFORCE_BONUS_MULTIPLIER)
	var veins := 0.0
	for m: Dictionary in world.mines:
		if m.get("resource") == id and m.get("developmentState") == "secured":
			veins += vein_rate(m)
	return (workers + workforce + veins) * _multiplier()

## Wall time in ms (web gameNowMs: Date.now). The tunnel job only stamps its order time with it and reads it
## once to move a job from an older build onto active play time. Tests set clock_override_ms.
var clock_override_ms := -1.0

func now_ms() -> float:
	return clock_override_ms if clock_override_ms >= 0.0 else Time.get_unix_time_from_system() * 1000.0

## Tunnel work counts active play time (3.1.1, B.3): it stops while the game is closed or paused, and a rest
## does not skip it. The job is {startedAt (ms, the order time), durationSec, workSec (active seconds done)}.

## Seconds of tunnel work left (web tunnelWorkRemainingSec), or -1 without a job.
func tunnel_remaining_sec() -> float:
	var job: Dictionary = world.tunnel_contract
	if job.is_empty():
		return -1.0
	return maxf(0.0, float(job.durationSec) - float(job.get("workSec", 0.0)))

## Adds active play seconds to the job (real seconds, never the accelerated time of a rest).
## Returns true when the tunnel just opened.
func advance_tunnel_work(seconds: float) -> bool:
	var job: Dictionary = world.tunnel_contract
	if job.is_empty() or not is_finite(seconds) or seconds <= 0.0:
		return false
	job["workSec"] = minf(float(job.durationSec), float(job.get("workSec", 0.0)) + seconds)
	return _tick_tunnel()

## A job from a build that ran it on wall time has no workSec. Policy (recorded for review in
## docs/qa/tunnel-active-time.md): the wall time that already passed is credited once, capped at the job's
## duration, exactly as the old rule would have shown it at this load; from then on only active play counts.
## A start time in the future (the clock set back) credits nothing. An opened tunnel is never closed again.
func _migrate_wall_clock_tunnel() -> void:
	var job: Dictionary = world.tunnel_contract
	if job.is_empty() or job.has("workSec"):
		return
	var duration := float(job.durationSec)
	job["workSec"] = clampf((now_ms() - float(job.startedAt)) / 1000.0, 0.0, duration)

## Opens the tunnel when the work is done (web tickTunnelWork). Returns true when it just opened.
func _tick_tunnel() -> bool:
	var job: Dictionary = world.tunnel_contract
	if job.is_empty():
		state.tunnel_remaining = 0.0
		return false
	var left := tunnel_remaining_sec()
	state.tunnel_remaining = left
	if left > 0.0:
		return false
	world.tunnel_contract = {}
	state.tunnel_remaining = 0.0
	world.unlock_tunnel()
	_record_world()
	feedback.emit("터널이 열렸습니다. 산 너머로 갈 수 있어요.")
	return true

func order_tunnel(_id := "") -> bool:
	if world.tunnel_unlocked or not world.tunnel_contract.is_empty() or not state.completed_research.get("tunnelWork", false):
		return false
	var rules: Dictionary = data.balance.tunnel
	if not _pay({"gold": rules.COMMISSION_GOLD, "products": rules.COMMISSION_PRODUCTS}):
		return _reject("터널 공사 비용이 부족해요.")
	world.tunnel_contract = {"startedAt": now_ms(), "durationSec": float(rules.DURATION_SEC), "workSec": 0.0}
	state.tunnel_remaining = float(rules.DURATION_SEC)
	_record_world()
	return _updated("터널 공사를 시작했어요.")

# --- craft huts (제작소) ----------------------------------------------------------------------------------
# The web original's factory.js workshop rules; the pure parts are in scripts/craft_huts.gd.

func hut_by_id(id: String) -> Dictionary:
	for hut: Dictionary in world.workshops:
		if hut.id == id:
			return hut
	return {}

var _village_try_key := ""

## Gives the village its facility sites and plaza when it has none yet (web villageEnsureSites, run by
## tickStep): once per world shape, since a search that found nothing is not repeated until the world changes.
## Returns true when the village changed.
func _ensure_village() -> bool:
	var v: Dictionary = state.village
	if v.sites.get("appraiser") is Dictionary and v.sites.get("museum") is Dictionary and v.get("district") is Dictionary:
		return false
	var key := "%d,%d|%d|%d|%s|%d" % [world.base.x, world.base.y, world.mines.size(), world.workshops.size(), world.tunnel_unlocked, world.torches.size()]
	if key == _village_try_key:
		return false
	var before := JSON.stringify([v.sites, v.get("district")])
	var done := VillageLayout.ensure_sites(world, v)
	_village_try_key = "" if done and v.get("district") is Dictionary else key
	return JSON.stringify([v.sites, v.get("district")]) != before

## Why the next hut cannot be built ("" when it can): research, the limit, gold and parts, then a free cell.
func hut_build_block() -> String:
	if not state.completed_research.get("workshopBuild", false):
		return "research"
	if world.workshops.size() >= CraftHuts.max_count(data, state.completed_research):
		return "limit"
	var count: int = world.workshops.size()
	if float(state.gold) < CraftHuts.build_cost(data, count) or not _has(CraftHuts.build_products(data, count)):
		return "cost"
	if not _hut_spot_free():
		return "spot"
	return ""

var _spot_key := ""
var _spot_free := false

## Is there a free cell for the next hut? Worked out again only when what it depends on changed: the search
## lays the village roads out and measures every cell round the workshop against them.
func _hut_spot_free() -> bool:
	var key := "%s|%s|%s|%s" % [_village_key(), world.base, world.is_seeded(),
		JSON.stringify(world.mines.map(func(m: Dictionary) -> Array: return [m.x, m.y]))]
	if key != _spot_key:
		_spot_key = key
		_spot_free = CraftHuts.build_spot(world.base, world.mines, world.workshops, world.is_seeded(), true, world, state.village) != null
	return _spot_free

## Builds the next hut on the first free cell round the workshop (web buildWorkshop).
func plan_hut(_id := "") -> bool:
	if input_frozen() or not state.completed_research.get("workshopBuild", false):
		return false
	var spot: Variant = CraftHuts.build_spot(world.base, world.mines, world.workshops, world.is_seeded(), false, world, state.village)
	if spot == null:
		return false
	state["hut_plan"] = {"x": spot.x, "y": spot.y}
	return _updated("설계도에 부지를 표시했어요.")

func build_hut(mode := "") -> bool:
	if input_frozen():
		return false
	var block := hut_build_block()
	if not block.is_empty():
		return _reject({"research": "먼저 연구에서 \"제작소 건설\"을 마쳐 주세요.", "limit": "제작소를 더 지을 수 없어요.",
			"cost": "제작소를 지을 비용이 부족해요.", "spot": "공방 주변에 제작소를 지을 빈 자리가 없어요."}[block])
	var requested: Variant = null
	if mode == "plan":
		var plan: Variant = state.get("hut_plan")
		if not plan is Dictionary:
			return false
		requested = Vector2i(int(plan.x), int(plan.y))
	elif mode == "nearby":
		if not is_instance_valid(player) or get_tree().current_scene == null or get_tree().current_scene.scene_file_path != "res://scenes/world/world_map.tscn":
			return _reject("공방 근처의 빈 땅에서 위치를 선택하세요.")
		var facing: Vector2i = {"up": Vector2i.UP, "down": Vector2i.DOWN, "left": Vector2i.LEFT, "right": Vector2i.RIGHT}.get(player.get("facing"), Vector2i.DOWN)
		requested = Vector2i((player.position / 64.0).round()) + facing
	var spot: Variant = CraftHuts.build_spot(world.base, world.mines, world.workshops, world.is_seeded(), false, world, state.village, requested)
	if spot == null:
		return _reject("이 칸에는 지을 수 없어요. 시설·도로와 광맥을 피해 주세요.")
	var count: int = world.workshops.size()
	var taken := {}
	for hut: Dictionary in world.workshops:
		taken[hut.id] = true
	_pay({"gold": CraftHuts.build_cost(data, count), "products": CraftHuts.build_products(data, count)})
	world.workshops.append({"id": CraftHuts.new_id(taken), "x": spot.x, "y": spot.y, "level": 1,
		"recipeKey": null, "auto": false, "progress": null})
	_record_world()
	if state.has("hut_plan") and Vector2i(state.hut_plan.x, state.hut_plan.y) == spot:
		state.erase("hut_plan")
	return _updated("제작소 건설 · (%d, %d)" % [spot.x, spot.y])

## Raises one hut a level: gold, and for the top levels some high-tier parts (web upgradeWorkshop).
func upgrade_hut(id: String) -> bool:
	var hut := hut_by_id(id)
	var cost := CraftHuts.upgrade_cost(data, hut) if not hut.is_empty() else {}
	if cost.is_empty():
		return false
	if not _pay(cost):
		return _reject("제작소 업그레이드 비용이 부족해요.")
	hut.level = int(hut.level) + 1
	_record_world()
	return _updated("제작소 Lv.%d" % hut.level)

## Chooses what a hut makes ("" = nothing). Not while it is making something (web setWorkshopRecipe).
func set_hut_recipe(id: String, recipe_id: String) -> bool:
	var hut := hut_by_id(id)
	var key: Variant = null if recipe_id.is_empty() else recipe_id
	if hut.is_empty() or (key != null and _hut_recipe(key).is_empty()):
		return false
	if hut.progress != null:
		return _reject("제작 중에는 레시피를 바꿀 수 없어요.")
	if hut.recipeKey == key:
		return false
	hut.recipeKey = key
	_record_world()
	return _updated()

## Switches a hut's automatic crafting. Turning it on needs a recipe and 자동 제작 장치, and starts a craft
## at once when the inputs are there (the web hut card's checkbox).
func set_hut_auto(id: String, enabled: bool) -> bool:
	var hut := hut_by_id(id)
	if hut.is_empty():
		return false
	if enabled and hut.recipeKey == null:
		return _reject("먼저 레시피를 정해 주세요.")
	if enabled and not state.completed_research.get("autoCraftDevice", false):
		return _reject("자동 제작 장치 연구가 필요해요.")
	hut.auto = enabled
	if enabled:
		_start_hut(hut)
	_record_world()
	return _updated()

## Starts one craft in a hut by hand (web craftWorkshop).
func craft_hut(id: String) -> bool:
	var hut := hut_by_id(id)
	if hut.is_empty() or hut.recipeKey == null:
		return _reject("먼저 레시피를 정해 주세요.")
	if not _start_hut(hut):
		return _reject("재료가 부족하거나 제작 중이에요.")
	_record_world()
	return _updated("%s %s" % [_label(hut.recipeKey), "제작 시작" if hut.progress != null else "제작 완료"])

## What a hut set to `key` makes: a catalog recipe, or an alternative recipe from a finished study (the tree's
## variants), shaped like a recipe: key = the product it adds, need = its own inputs, the product's craft time.
## A variant whose study is not done gives {} (the hut stands idle until it is).
func _hut_recipe(key: Variant) -> Dictionary:
	if not key is String:
		return {}
	if _tables.recipes.has(key):
		return _tables.recipes[key]
	var v := TechTree.variant_of(key)
	if v.is_empty() or state.completed_research.get(TechTree.study_for_variant(key).get("id", ""), false) != true:
		return {}
	var base: Dictionary = _tables.recipes.get(str(v.product), {})
	return {"key": str(v.product), "need": v.need, "out": v.out, "craftTime": base.get("craftTime", 0)}

## Recipe keys a saved hut may hold: the catalog's and every alternative recipe (kept even before its study is
## done, so loading never drops a choice).
func _hut_recipe_keys() -> Dictionary:
	var keys: Dictionary = _tables.recipes.duplicate()
	for id: String in TechTree.tree().variants:
		keys[id] = true
	return keys

func _start_hut(hut: Dictionary) -> bool:
	if hut.progress != null:
		return false
	var recipe: Dictionary = _hut_recipe(hut.recipeKey)
	if recipe.is_empty() or not _has(recipe.need):
		return false
	_consume(recipe.need)
	var time := CraftHuts.craft_time(data, hut, recipe, Delivery.reputation_effect(data, state, "craftSpeed"))
	if time > 0.0:
		hut.progress = time
	else:
		_add(recipe.key, float(recipe.out))
	return true

## One tick of every hut (web tickWorkshops): crafts in progress count down by exactly 0.1 s and finish at 0
## or below; then idle automatic huts start again unless their craft target is reached.
func _tick_huts() -> bool:
	var mutated := false
	for hut: Dictionary in world.workshops:
		if hut.progress == null:
			continue
		mutated = true
		var recipe: Dictionary = _hut_recipe(hut.recipeKey)
		if recipe.is_empty():
			hut.progress = null
			continue
		hut.progress = float(hut.progress) - TICK
		if hut.progress <= 0.0:
			hut.progress = null
			_add(recipe.key, float(recipe.out))
	if state.completed_research.get("autoCraftDevice", false):
		for hut: Dictionary in world.workshops:
			if hut.auto != true or hut.progress != null:
				continue
			if hut.recipeKey is String and _at_craft_target(str(_hut_recipe(hut.recipeKey).get("key", hut.recipeKey))):
				continue
			mutated = _start_hut(hut) or mutated
	return mutated

func _at_craft_target(id: String) -> bool:
	var target := int(state.automation.target.get(id, 0))
	return target > 0 and float(state.inventory.get(id, 0)) >= target

func hut_status(hut: Dictionary) -> Dictionary:
	var recipe: Dictionary = _hut_recipe(hut.recipeKey)
	return CraftHuts.status(hut, recipe, state.inventory, state.completed_research.get("autoCraftDevice", false) == true,
		int(state.automation.target.get(str(_hut_recipe(hut.recipeKey).get("key", hut.recipeKey)), 0)))

func _huts_snapshot() -> Dictionary:
	var list: Array = []
	for index in world.workshops.size():
		var hut: Dictionary = world.workshops[index]
		var st := hut_status(hut)
		list.append({"id": hut.id, "number": index + 1, "x": hut.x, "y": hut.y, "level": hut.level,
			"recipe": hut.recipeKey if hut.recipeKey != null else "", "auto": hut.auto,
			"progress": hut.progress if hut.progress != null else 0.0, "status": st.state, "shortages": st.shortages,
			"upgrade": CraftHuts.upgrade_cost(data, hut)})
	var count: int = world.workshops.size()
	# web bottleneckReport: the huts standing idle and the items the stuck ones lack, most needed first.
	var idle: Array = []
	for item: Dictionary in list:
		if item.status != "working":
			idle.append({"number": item.number, "status": item.status, "recipe": item.recipe, "shortages": item.shortages})
	return {"list": list, "max": CraftHuts.max_count(data, state.completed_research), "block": hut_build_block(),
		"plan": state.get("hut_plan", {}), "idle": idle, "missing": bottleneck_items().slice(0, 3),
		"cost": {"gold": CraftHuts.build_cost(data, count), "products": CraftHuts.build_products(data, count)}}

func expedition_goals() -> Array:
	return Guidance.goals(world.tunnel_unlocked, not world.tunnel_contract.is_empty(), world.story, world.expedition)


const REST_RECOVERY := {0.5: 0, 1.0: 10, 3.0: 25, 6.0: 60}

## The prototype advances at eight times active speed during a chosen rest.
## Each normal production tick still runs; tunnel work only counts the real seconds of the rest.
func begin_rest(choice: String) -> bool:
	var hours := float(choice)
	if input_frozen() or not choice.is_valid_float() or not REST_RECOVERY.has(hours) or state.has("rest"):
		return false
	state["rest"] = {"hours": hours, "remaining": hours * 900.0 / 24.0}
	_mark_dirty()
	changed.emit()
	return true

## Prototype thresholds: a three-hour rest grants light vigor, six hours grants full vigor.
func vigor_level() -> int:
	var seconds := float(state.get("vigor_until", 0)) - float(state.get("active_seconds", 0))
	return 2 if seconds > 450.0 else (1 if seconds > 0.0 else 0)

func _rest_delta(delta: float) -> float:
	if not state.has("rest"):
		return delta
	var rest: Dictionary = state.rest
	var accelerated := minf(float(rest.remaining), delta * 8.0)
	rest.remaining = maxf(0.0, float(rest.remaining) - accelerated)
	if rest.remaining <= 0.0:
		var hours := float(rest.hours)
		var recovery := int(REST_RECOVERY.get(hours, 0))
		state["health_percent"] = mini(100, int(state.get("health_percent", 100)) + recovery)
		if hours >= 3.0:
			var active_at_wake := float(state.active_seconds) + _calendar_fraction + accelerated
			state["vigor_until"] = floori(active_at_wake) + (900 if hours >= 6.0 else 450)
		state.erase("rest")
	_mark_dirty(false, true)
	return accelerated + maxf(0.0, delta - accelerated / 8.0)

## Optional village activities. Their stock is separate from traded goods.
func village_activity(action: String) -> bool:
	if input_frozen():
		return false
	var life: Dictionary = state.get("village_life", {}).duplicate()
	match action:
		"freight":
			if not life.get("stops", {}).get("canyon", false) or life.get("meal", 0) < 1:
				return false
			life["meal"] -= 1
			life["freight"] = int(life.get("freight", 0)) + 1
		"generate":
			if not state.completed_research.get("previewDynamo", false):
				return false
			life["charge"] = int(life.get("charge", 0)) + 1
		"heat_cook":
			if not state.completed_research.get("previewHeatCooker", false) or life.get("charge", 0) < 1 or life.get("herbs", 0) < 1:
				return false
			life["charge"] -= 1
			life["herbs"] -= 1
			life["tea"] = int(life.get("tea", 0)) + 1
		"plant":
			if life.has("harvest_at"):
				return false
			life["harvest_at"] = int(state.active_seconds) + 900
		"harvest":
			if not life.has("harvest_at") or state.active_seconds < life.harvest_at:
				return false
			life.erase("harvest_at")
			life["herbs"] = int(life.get("herbs", 0)) + 1
		"fish":
			life["fish"] = int(life.get("fish", 0)) + 1
		"cook":
			if int(life.get("fish", 0)) < 1:
				return false
			life["fish"] -= 1
			life["meal"] = int(life.get("meal", 0)) + 1
		_:
			return false
	state["village_life"] = life
	_mark_dirty()
	changed.emit()
	return true

## Legacy saves start at spring day one. Only active scene time advances this clock.
func calendar_caption() -> String:
	var day := floori(float(state.active_seconds) / 900.0)
	var year := floori(float(day) / 270.0) + 1
	var within := day % 270
	var seasons := ["봄", "여름", "가을", "겨울"]
	var lengths := [68, 67, 68, 67]
	for i in seasons.size():
		if within < int(lengths[i]):
			return "%d년 %s %d일" % [year, seasons[i], within + 1]
		within -= int(lengths[i])
	return ""

## The classification is display-only; purchased legacy keys keep their original effects.
const STUDY_FIELDS := {
	"workshopBuild": "건축", "workshopExpansion": "건축", "autoCraftDevice": "제작",
	"explorationGear": "채굴", "geologicalSurvey": "채굴", "tunnelWork": "채굴",
	"deliveryContract": "운송", "tradeExpansion": "운송", "fastTrade": "운송",
	"previewDynamo": "동력", "previewHeatCooker": "생활", "previewArchiveLens": "고대",
}
# Isolated, reversible commissioning exercises in the large-world preview.
const PREVIEW_STUDIES := {
	"previewDynamo": {"name": "손발전기 조립", "requires": []},
	"previewHeatCooker": {"name": "융합 · 축열 조리", "requires": ["previewDynamo"]},
	"previewArchiveLens": {"name": "기록 렌즈 조립", "requires": ["previewDynamo"]},
}

## Dialogue goes through the contract adapter to the vendored NpcTalk provider. Without a model client
## NpcTalk answers Ui with its own built-in lines; the frontier guide is host-authored (guide_reply).
var npc_talk := NpcTalkAdapter.new(Callable())
var npc_provider := CrownChimeProvider.new()

func _init() -> void:
	npc_talk.fallback = guide_reply
	npc_talk.client = npc_provider

## People the 1024 preview map shows and the player can talk to. Talking changes nothing in the game:
## no stock, unlock, story or map change. "ui" is a development candidate (CC-023 host work): placed at the
## waterside rest stop of the mist marsh, the map's lake-side area; place and look are reversible and not
## final, and an old save needs nothing to show it. Crown and Chime are not placed (cameo scope, design only).
const NPC_RESIDENTS := {
	"guide": {"npc_id": "frontier_guide", "name": "길잡이"},
	"ui": {"npc_id": "ui", "name": "우이", "zone": "mist", "offset": Vector2(-1.3, 0.6), "candidate": true},
}

## A contract v1 request with only words the player can see: the place name, the calendar and the day.
## player_text is what the player typed in the dialog window (a "talk" event); it is never saved.
func npc_request(npc_id: String, request_id: String, event: String, place: String, player_text := "") -> Dictionary:
	var day := floori(float(state.active_seconds) / 900.0) + 1
	return {"request_id": request_id, "npc_id": npc_id, "event": event,
		"player_text": player_text, "player_name": "", "day": day,
		"scene": {"place": place, "time": calendar_caption(), "weather": ""}}

## Read-only fallback for the locally authored village guide. Keep provider
## context to visible words, and never apply a dialogue response to game state.
func guide_request(request_id: String, event: String, place: String) -> Dictionary:
	return npc_request("frontier_guide", request_id, event, place)

# --- local model (opt-in) ---------------------------------------------------------------------------------
## Off by default. Only the player turns it on, only on Windows desktop builds, and the choice is kept in its
## own small file (not in the save). The game never downloads or starts a model: it talks to a model server the
## player started on this computer (127.0.0.1 only). Any failure answers with the built-in lines.
const MODEL_SETTING_PATH := "user://npc_model.cfg"
var model_setting_path := MODEL_SETTING_PATH
var _model_client: Node = null

func model_supported() -> bool:
	return not OS.has_feature("web") and OS.get_name() == "Windows"

func model_enabled() -> bool:
	return _model_client != null

## Turns the local model on or off. `remember` writes the choice for the next start (the HUD toggle does).
func set_model_enabled(on: bool, remember := true) -> bool:
	if on and not model_supported():
		return false
	if on and _model_client == null:
		_model_client = LocalModelClient.new()
		_model_client.name = "LocalModelClient"
		add_child(_model_client)
		npc_provider.set_model_client(_model_client)
	elif not on and _model_client != null:
		npc_provider.set_model_client(null)
		_model_client.queue_free()
		_model_client = null
	if remember and model_supported():
		var config := ConfigFile.new()
		config.set_value("npc", "local_model", on)
		config.save(model_setting_path)
	return true

func _read_model_setting() -> bool:
	var config := ConfigFile.new()
	return config.load(model_setting_path) == OK and config.get_value("npc", "local_model", false) == true

## One line for the HUD: whether a model is used and what happened last.
func model_status() -> String:
	if OS.has_feature("web"):
		return "웹판은 내장 대사만 써요."
	if not model_supported():
		return "이 기기에서는 내장 대사만 써요."
	if _model_client == null:
		return "로컬 모델 꺼짐 · 우이는 내장 대사로 답해요."
	var line := "로컬 모델 켜짐 · 이 컴퓨터의 모델 서버(127.0.0.1:8080)에 물어봐요. 서버는 직접 켜야 해요."
	var last := str(_model_client.get("last_error"))
	if last == "ok":
		return line + " 최근 응답 정상."
	if not last.is_empty():
		return line + " 최근 연결 실패(%s) · 내장 대사로 답했어요." % last
	return line + " 연결이 안 되면 내장 대사로 답해요."

func guide_reply(request: Dictionary) -> Dictionary:
	var text := "공방으로 돌아가는 길은 가방의 나침반에서 찾을 수 있어요."
	if request.get("event") == "greet":
		text = "날이 밝으면 광장을 걷고, 저녁에는 공방 앞에서 쉬어요."
	elif request.get("event") == "farewell":
		text = "천천히 둘러보세요. 마을에서 다시 만나요."
	return {"request_id": request.get("request_id", ""), "ok": true, "text": text, "source": "fallback",
		"state_dirty": false, "event_applied": false}

func set_guide_company(choice: String) -> bool:
	if input_frozen() or world.seeded.get("size") != World.LARGE_SEEDED_SIZE or choice not in ["join", "leave"]:
		return false
	state["guide_company"] = choice == "join"
	return _updated("길잡이가 함께 걸어요." if state.guide_company else "길잡이가 마을로 돌아갔어요.")

func observe_wildlife(zone: String) -> String:
	if input_frozen() or world.seeded.get("size") != World.LARGE_SEEDED_SIZE or not World.FRONTIER_WILDLIFE.has(zone):
		return ""
	var notes: Dictionary = state.get("wildlife_notes", {}).duplicate()
	var animal: Dictionary = World.FRONTIER_WILDLIFE[zone]
	if notes.has(zone):
		return animal.note
	notes[zone] = true
	state["wildlife_notes"] = notes
	_mark_dirty()
	changed.emit()
	return "%s · 도감에 기록했어요." % animal.name

func _wildlife_notes() -> Array:
	var entries: Array = []
	for zone: String in state.get("wildlife_notes", {}):
		var animal: Dictionary = World.FRONTIER_WILDLIFE.get(zone, {})
		if not animal.is_empty():
			entries.append({"id": "wildlife_" + zone, "title": animal.name, "text": animal.note})
	return entries

func visit_frontier(zone: String) -> String:
	if input_frozen() or world.seeded.get("size") != World.LARGE_SEEDED_SIZE or not World.FRONTIER_STOPS.has(zone):
		return ""
	var life: Dictionary = state.get("village_life", {}).duplicate(true)
	var stops: Dictionary = life.get("stops", {})
	var first_visit := not stops.has(zone)
	stops[zone] = true
	life["stops"] = stops
	var line: String = World.FRONTIER_STOPS[zone]
	match zone:
		"frost":
			if first_visit:
				line = "산장을 발견했다. 쓰러진 문짝을 세우면 다시 쉴 수 있다."
			elif not life.get("lodge_open", false):
				life["lodge_open"] = true
				line = "문짝을 세우고 눈을 털었다. 산장에서 쉴 수 있다."
			else:
				line = "산장 화로에 온기가 남아 있다."
		"mist":
			life["fish"] = int(life.get("fish", 0)) + 1
			line = "물가에서 물고기 한 마리를 낚았다."
		"moss":
			line = "오솔길에서 산토끼의 발자국을 발견했다."
			life["hare_seen"] = true
		"canyon":
			if life.get("freight", 0) > 0:
				life["meal"] = int(life.get("meal", 0)) + int(life.freight)
				life["freight"] = 0
				line = "운반소에 도착한 식량을 찾았다."
			else:
				line = "운반소가 비어 있다. 마을에서 식량을 보낼 수 있다."
		"volcano":
			line = "바위 틈에서 올라오는 열기가 오래된 제련 터를 데운다."
		"starlight":
			line = "관측대의 망원경에 수정빛이 비친다."
	state["village_life"] = life
	_mark_dirty()
	changed.emit()
	return line

## Provisional speeds (B.1/23.7 leave them open): horse x1.6 (large world stable), bicycle x1.35 on the
## surface once researched, mine cart x1.8 along the tunnel line once 광차 선로 is researched.
const TRAVEL_SPEED := {"walk": 1.0, "horse": 1.6, "bike": 1.35}
const RAIL_SPEED := 1.8

func travel_modes() -> Array:
	var modes := ["walk"]
	if world.seeded.get("size") == World.LARGE_SEEDED_SIZE:
		modes.append("horse")
	if state.completed_research.get("bicycle", false) == true:
		modes.append("bike")
	return modes

func change_travel(mode: String) -> bool:
	if input_frozen() or state.has("rest"):
		return false
	if mode not in travel_modes() or mode == state.get("travel_mode", "walk"):
		return false
	var before: String = state.get("travel_mode", "walk")
	state["travel_mode"] = mode
	var line: String = {"horse": "말을 탔어요.", "bike": "자전거를 탔어요."}.get(mode, "말에서 내렸어요." if before == "horse" else "자전거에서 내렸어요.")
	return _updated(line)

## How fast the player moves at (x, y) in world units on the surface map: the travel mode, or the mine cart
## inside the tunnel. A mode that is no longer allowed (a save from another world) counts as walking.
func travel_speed(x: float, y: float) -> float:
	if world.tunnel_unlocked and state.completed_research.get("railCart", false) == true \
			and WorldTerrainScript.region_at(x, y) == "tunnel":
		return RAIL_SPEED
	var mode: String = state.get("travel_mode", "walk")
	return float(TRAVEL_SPEED.get(mode, 1.0)) if mode in travel_modes() else 1.0

## Catalogue samples without spending ore or duplicating a museum award.
func record_ore_sample(ore: String) -> bool:
	if input_frozen() or world.seeded.get("size") != World.LARGE_SEEDED_SIZE or not World.Ores.VALUES.has(ore):
		return false
	var id := World.Ores.inventory_id(ore)
	if state.inventory.get(id, 0) < 1.0:
		return false
	var samples: Dictionary = state.get("frontier_samples", {}).duplicate()
	if samples.has(ore):
		return false
	samples[ore] = true
	state["frontier_samples"] = samples
	return _updated("표본 기록 · " + ore)

## Director's provisional rule (not yet user-approved): in the large-world preview a new frontier ore
## sells by whole units at its approved B.2.1 base value, without the HQ or reputation multiplier.
## The eight existing resources keep their own routes; fractions stay in stock.
func ore_sale_value(ore: String) -> int:
	if not World.Ores.VALUES.has(ore) or World.Ores.EXISTING.has(ore):
		return 0
	return int(World.Ores.VALUES[ore])

func sell_ore(ore: String) -> bool:
	if input_frozen() or world.seeded.get("size") != World.LARGE_SEEDED_SIZE or ore_sale_value(ore) <= 0:
		return false
	var id := World.Ores.inventory_id(ore)
	var units := floori(maxf(0.0, float(state.inventory.get(id, 0))))
	if units < 1:
		return _reject("판매할 %s이(가) 없어요." % ore)
	var earned := float(units * ore_sale_value(ore))
	state.inventory[id] = float(state.inventory[id]) - units
	state.gold += earned
	_check_first_ticket()
	return _updated("%s %d개 판매 +%d G" % [ore, units, int(earned)])

func set_compass_goal(zone: String) -> void:
	if zone.is_empty():
		state.erase("compass_goal")
	elif World.FRONTIER_NAMES.has(zone):
		state["compass_goal"] = zone
	else:
		return
	_mark_dirty()

func historic_followup() -> Dictionary:
	if _historic_notes().is_empty() or not world.expedition.get("rescued", false):
		return {}
	var mirror: bool = state.historic_event == "mirror"
	var title := "백미러 · 파편 분리" if mirror else "돌기둥 · 안전 구조"
	var detail := "과학자와 함께 생존자의 의식에 남은 파편을 분리해 보관한다." if mirror else "인지 차단 장치를 가동하고 봉인이 유지되는 동안 생존자를 데려온다."
	if state.get("historic_followup_done", false):
		detail = "생존자가 마을에서 회복 중이다. 공동 연구대에 구조와 회복 과정을 남겼다."
	return {"title": title, "detail": detail, "done": state.get("historic_followup_done", false)}

func complete_historic_followup(_id := "") -> bool:
	if input_frozen() or historic_followup().is_empty() or state.get("historic_followup_done", false):
		return false
	state["historic_followup_done"] = true
	return _updated("생존자의 회복을 도왔어요.")

func _historic_notes() -> Array:
	# The large world reads the record with its 기록 렌즈 (as before); the normal world, which has no lens, once the
	# scientist works at the joint research table (expedition "research").
	var readable: bool = state.completed_research.get("previewArchiveLens", false) == true if world.seeded.get("size") == World.LARGE_SEEDED_SIZE \
		else world.expedition.get("research", false) == true
	if not readable:
		return []
	if not world.expedition.get("mirror", false) and not world.expedition.get("pillar", false):
		return []
	match str(state.get("historic_event", "")):
		"mirror":
			return [{"id": "historic_mirror", "title": "역사 기록 · 백미러", "text": "탐사대원은 사원을 빠져나왔다. 백미러의 미소는 그의 의식에 붙은 파편의 흔적이다."}]
		"pillar":
			return [{"id": "historic_pillar", "title": "역사 기록 · 돌기둥", "text": "탈출은 환각이었다. 성소의 돌기둥에서 생존자의 의식 신호가 이어진다."}]
	return []

func snapshot() -> Dictionary:
	var recipes: Array = []
	var resources: Array = []
	var research: Array = []
	var sites: Array = []
	var workers: Array = []
	var assigned: Dictionary = {}
	for record: Dictionary in state.characters:
		var resource_id := str(record.get("resource", ""))
		assigned[resource_id] = int(assigned.get(resource_id, 0)) + 1
		var stats := {}
		for stat in ["mining", "carry", "move"]:
			stats[stat] = {"value": float(record.get(stat, 0)), "level": int(record.get(stat + "Lvl", 0)),
				"max": int(data.balance.worker.STAT_MAX_LEVEL), "cost": worker_upgrade_cost(record, stat),
				"label": str(data.stat_label.get(stat, stat))}
		workers.append({"id": record.id, "resource": resource_id, "rarity": record.rarity,
			"name": _label(resource_id), "rating": _tables.rarity.get(record.rarity, {}).get("label", record.rarity),
			"stats": stats, "effective": _worker_effective(record)})
	for row: Dictionary in data.resources:
		resources.append({"id": row.key, "name": row.name, "unlocked": is_resource_open(row.key)})
	for row: Dictionary in data.recipes:
		recipes.append({"id": row.key, "name": row.name, "inputs": row.need, "output": row.key,
			"count": row.out, "sell": row.sell, "time": row.craftTime, "remaining": state.queue.get(row.key, 0),
			"workshop_only": row.get("workshopOnly", false), "auto_sell_cost": _auto_sell_cost(row),
			"locked": Delivery._needs_locked_resource(data, state, row, []), "hut_only": _hut_only(row.key)})
	for row: Dictionary in data.research:
		research.append({"id": row.key, "name": row.name, "cost": _research_cost(row), "requires": row.requires, "description": row.desc})
	for study: Dictionary in research:
		study["field"] = STUDY_FIELDS.get(study.id, "제작")
	if world.seeded.get("size") == World.LARGE_SEEDED_SIZE:
		for id: String in PREVIEW_STUDIES:
			var prototype: Dictionary = PREVIEW_STUDIES[id]
			research.append({"id": id, "name": prototype.name, "field": STUDY_FIELDS[id], "cost": 0,
				"requires": prototype.requires, "description": "시범 설비"})
	for row: Dictionary in data.sites:
		sites.append({"id": row.key, "name": row.name, "cost": {"gold": row.unlockCost, "products": row.unlockProducts},
			"unlocked": state.unlocked_sites.get(row.key, false)})
	return {"expedition_goals": expedition_goals(), "expedition_stamps": Guidance.stamps(world.expedition),
		"historic_followup": historic_followup(),
		"story_journal": World.Story.journal(world.story) + World.Expeditions.journal(world.expedition) + _historic_notes() + _wildlife_notes(), "gold": state.gold, "inventory": state.inventory, "resources": resources, "recipes": recipes,
		"workers": [{"id": "ticket", "name": "인부 뽑기 (가챠권)", "cost": 0, "tickets": state.tickets},
			{"id": "gold", "name": "인부 뽑기 (골드)", "cost": data.balance.gacha.PULL_COST_GOLD}],
		"owned_workers": assigned, "worker_details": workers, "tickets": state.tickets, "research": research,
		"completed_research": state.completed_research, "stats": state.stats, "automation": state.automation,
		"tunnel": {"open": world.tunnel_unlocked, "remaining": ceili(maxf(0.0, tunnel_remaining_sec())), "building": not world.tunnel_contract.is_empty(), "cost": data.balance.tunnel},
		"sites": sites, "upgrades": _upgrade_options(), "huts": _huts_snapshot(), "mining": _mining_snapshot(),
		"hint": next_hint(), "worker_cap": worker_cap(), "last_pull": _last_pull_text(), "garden": _garden_snapshot(),
		"companies": Delivery.companies_view(data, state, float(data.balance.research.TRADE_INTERVAL_SEC) if state.completed_research.get("fastTrade", false)
			else float(data.balance.delivery.TRADE_INTERVAL_SEC)), "multiplier": _multiplier(), "deliveries": Delivery.offers(data, state),
		"reputation": Delivery.reputation(data, state), "village": Village.snapshot(data, state.village), "save_error": _save_error,
		"tech": tech_view(), "variants": variant_view()}

func _worker_effective(worker: Dictionary) -> float:
	return float(worker.get("mining", 0)) * float(worker.get("carry", 0)) * float(worker.get("move", 0)) \
		/ float(data.balance.worker.EFFECTIVE_DIVISOR)

func _last_pull_text() -> String:
	var c: Dictionary = state.get("last_pull", {})
	if c.is_empty() or not _tables.rarity.has(c.get("rarity")):
		return ""
	return "방금 뽑음: [%s] %s 담당 (종합 +%.2f/초)" % [_tables.rarity[c.rarity].label, _label(str(c.resource)), _worker_effective(c)]

## The 채굴 tab (web renderBaseInfo, buildMines, buildLines): the base, the found veins and the mining lines.
func _mining_snapshot() -> Dictionary:
	var next := next_expansion_site()
	var base := {"cap_step": int(data.balance.worker.CAP_PER_BASE_LEVEL), "level": world.base_level, "x": world.base.x, "y": world.base.y, "worker_cap": worker_cap(),
		"next": {} if next.is_empty() else {"id": next.key, "name": next.name, "cost": {"gold": next.unlockCost, "products": next.unlockProducts}}}
	var veins: Array = []
	var hidden := 0
	for m: Dictionary in world.mines:
		if not world.is_discovered(m):
			hidden += 1
			continue
		var site: Dictionary = _tables.sites.get(_tables.resources.get(m.resource, {}).get("site", ""), {})
		veins.append({"id": m.id, "resource": m.resource, "name": _label(m.resource), "x": m.x, "y": m.y, "grade": m.grade,
			"power": m.miningPower, "action": vein_action(m.id), "site_name": site.get("name", "지역"),
			"rate": vein_rate(m) * _multiplier(), "haul": float(m.miningPower) * _multiplier()})
	var lines: Array = []
	var rules: Dictionary = data.balance.mining
	for site: Dictionary in data.sites:
		var group := {"id": site.key, "name": site.name, "unlocked": state.unlocked_sites.get(site.key, false) == true,
			"cost": {"gold": site.unlockCost, "products": site.unlockProducts}, "resources": [], "recipes": []}
		for row: Dictionary in data.resources:
			if row.site != site.key:
				continue
			var facility := int(state.facility.get(row.key, 0))
			var workforce := int(state.workforce.get(row.key, 0))
			group.resources.append({"id": row.key, "name": row.name, "amount": float(state.inventory.get(row.key, 0)),
				"auto": auto_rate(row.key), "manual": (float(row.base) + facility) * _multiplier(),
				"facility": {"level": facility, "max": int(rules.FACILITY_MAX_LEVEL), "cost": _level_cost(rules.FACILITY_COST_BASE, rules.FACILITY_COST_GROWTH, facility)},
				"workforce": {"level": workforce, "max": int(rules.WORKFORCE_MAX_LEVEL), "cost": _level_cost(rules.WORKFORCE_COST_BASE, rules.WORKFORCE_COST_GROWTH, workforce)}})
		# web siteRelatedRecipeNames: recipes that use one of the site's raw resources directly.
		for recipe: Dictionary in data.recipes:
			for need: String in recipe.need:
				if _tables.resources.get(need, {}).get("site") == site.key:
					group.recipes.append(recipe.name)
					break
		lines.append(group)
	return {"base": base, "veins": veins, "hidden": hidden, "lines": lines}

## The line under the currencies (web updateNextHint / firstGoalHint / lateGameHint): what to do next.
func next_hint() -> String:
	var on := {}
	for c: Dictionary in state.characters:
		on[c.resource] = true
	var touch := DisplayServer.is_touchscreen_available()
	if not state.first_ticket:
		var progress := "%s/%dG" % [Hud.format_quantity(float(state.gold)), int(data.balance.gacha.FIRST_TICKET_GOLD_THRESHOLD)]
		var steel: Dictionary = _tables.recipes.steel
		var step := ""
		if float(state.inventory.get("steel", 0)) > 0.0 or _has(steel.need):
			step = "공방 앞에서 열기 버튼을 눌러 강철을 만들어 파세요." if touch else "공방 앞에서 E를 눌러 강철을 만들어 파세요."
		elif not world.mines.any(func(m: Dictionary) -> bool: return m.get("developmentState") == "secured" and m.resource in ["iron", "coal"]):
			# The first press on a vein secures it (web secureMine); only then does it give ore.
			step = "철광석·석탄 광맥 앞에서 행동 버튼으로 광맥을 확보한 뒤 캐세요." if touch else "철광석·석탄 광맥 앞에서 E를 눌러 광맥을 확보한 뒤 캐세요."
		else:
			step = "광맥 앞에서 행동 버튼으로 철광석과 석탄을 캐세요." if touch else "광맥 앞에서 E를 눌러 철광석과 석탄을 캐세요."
		return step + " 첫 가챠권까지 " + progress
	if state.characters.size() < int(data.balance.worker.MIN_REQUIRED):
		return "인부 탭에서 가챠권으로 일꾼을 뽑으세요. 자동 제작은 연구 탭의 장치로 열어요." if int(state.tickets) >= 1 \
			else "인부 탭에서 일꾼을 뽑으세요. 일꾼이 있으면 광석을 자동으로 캐 줘요."
	if on.has("iron") != on.has("coal"):
		var missing := _label("coal" if on.has("iron") else "iron")
		if state.characters.size() >= worker_cap():
			# No room for one more: hiring would be refused, moving one is what helps.
			return "%s은 아직 수동입니다. 인부 탭에서 일꾼 한 명의 배치를 %s으로 바꾸면 강철도 완전 자동화할 수 있어요." % [missing, missing]
		return "%s은 아직 수동입니다. 일꾼을 한 명 더 뽑으면 강철도 완전 자동화할 수 있어요." % missing
	var auto_on: bool = state.completed_research.get("autoCraftDevice", false) == true
	if on.has("iron") and on.has("coal") and state.automation.craft.get("steel", false) != true:
		return "철광석/석탄 자동화 완료! 자동 제작을 켜면 강철도 자동으로 만들어져요." if auto_on \
			else "철광석/석탄 자동화 완료! 연구 탭에서 자동 제작 장치를 연구하면 강철도 자동으로 만들 수 있어요."
	if state.completed_research.get("deliveryContract", false) != true:
		return "연구 탭에서 \"납품 계약\"을 연구하면 회사에 제품을 보내고 명성을 얻을 수 있어요."
	return _late_game_hint()

func _late_game_hint() -> String:
	var order_hint := "납품 탭의 수주를 완수하면 명성을 얻어요. 명성이 오르면 더 많은 회사와 거래할 수 있습니다."
	if Delivery.reputation(data, state) < 1:
		return order_hint
	if state.completed_research.get("workshopBuild", false) != true:
		return "연구 탭의 \"제작소 건설\"로 제작소를 지으면 상위 제품을 따로 만들 수 있어요."
	if world.workshops.is_empty():
		return "제작 탭에서 제작소를 지어 보세요. 레시피를 정해 두면 따로 물건을 만들어 줘요."
	if world.workshops.any(func(w: Dictionary) -> bool: return w.recipeKey == null):
		return "레시피를 정하지 않은 제작소가 있어요. 제작소에 만들 제품을 골라 주세요."
	var short := bottleneck_items()
	if not short.is_empty():
		return "제작소가 재료 때문에 멈춰 있어요. 가장 필요한 재료는 %s입니다. 채굴 탭이나 일꾼 배치를 살펴보세요." % short[0].name
	var site := next_expansion_site()
	if not site.is_empty() and float(state.gold) >= float(site.unlockCost) and _has(site.unlockProducts):
		return "채굴 탭에서 %s을(를) 열 수 있어요. 새 자원으로 더 높은 제품을 만들 수 있습니다." % site.name
	if not world.tunnel_contract.is_empty() and not world.tunnel_unlocked:
		return "터널 공사가 진행 중이에요. 끝나면 산 너머로 갈 수 있습니다. 그동안 다른 일을 해 두세요."
	if state.completed_research.get("tunnelWork", false) == true and not world.tunnel_unlocked:
		return "연구 탭에서 터널 공사를 의뢰할 수 있어요. 산 너머의 희귀한 광맥으로 가는 길이 열립니다."
	if not world.tunnel_unlocked and state.completed_research.get("tunnelWork", false) != true:
		return "연구 탭의 \"터널 굴착\"으로 전문 굴착 업체와 계약하면 산 너머로 가는 길을 뚫을 수 있어요."
	if world.tunnel_unlocked and world.discovered_count() < world.mines.size():
		return "아직 발견하지 못한 광맥이 있어요. 맵을 돌아다니며 찾아보세요."
	return order_hint

## Items the stuck huts lack, most-needed first (web bottleneckReport().items): {id, name, short, huts}.
func bottleneck_items() -> Array:
	var missing := {}
	for hut: Dictionary in world.workshops:
		var st := hut_status(hut)
		for s: Dictionary in st.shortages:
			var m: Dictionary = missing.get(s.id, {"id": s.id, "name": _label(s.id), "short": 0.0, "huts": 0})
			m.short += float(s.need) - float(s.have)
			m.huts += 1
			missing[s.id] = m
	var items: Array = missing.values()
	items.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.huts > b.huts or (a.huts == b.huts and a.short > b.short))
	return items

func is_resource_open(id: String) -> bool:
	var resource: Dictionary = _tables.resources.get(id, {})
	return not resource.is_empty() and bool(state.unlocked_sites.get(resource.site, false))

func mine(id: String) -> bool:
	if not is_resource_open(id):
		return _reject("먼저 채굴 지대를 해금하세요.")
	# The mining tab's button (web mineResource): no relic roll, that comes from mining a vein in the world.
	var amount := (float(_tables.resources[id].base) + float(state.facility.get(id, 0))) * _multiplier()
	_add(id, amount)
	return _updated("%s +%s" % [_label(id), Hud.format_quantity(amount)])

func craft(id: String) -> bool:
	if _hut_only(id):
		return _reject("제작소 전용 레시피예요. 제작소에서 만들어 주세요.")
	if not _start_craft(id):
		return _reject("재료가 부족하거나 제작 중이에요.")
	return _updated("%s %s" % [_label(id), "제작 시작" if state.queue.has(id) else "제작 완료"])

func _start_craft(id: String) -> bool:
	var recipe: Dictionary = _tables.recipes.get(id, {})
	if recipe.is_empty() or _hut_only(id) or state.queue.has(id) or not _has(recipe.need):
		return false
	_consume(recipe.need)
	if float(recipe.craftTime) > 0.0:
		state.queue[id] = float(recipe.craftTime)
	else:
		_add(id, float(recipe.out))
	return true

## Made only in a craft hut. A craft already running on the recipe card (an older save) still finishes.
func _hut_only(id: String) -> bool:
	return WORKSHOP_ONLY_IN_HUTS and _tables.recipes.get(id, {}).get("workshopOnly", false) == true

func sell(id: String) -> bool:
	var earned := _sell(id)
	if earned <= 0.0:
		return _reject("판매할 제품이 없어요.")
	return _updated("%s 판매 +%s G" % [_label(id), _quantity(earned)])

func _sell(id: String) -> float:
	var recipe: Dictionary = _tables.recipes.get(id, {})
	var qty := float(state.inventory.get(id, 0))
	if recipe.is_empty() or qty <= 0.0:
		return 0.0
	var earned := qty * float(recipe.sell) * _multiplier()
	state.inventory[id] = 0
	state.gold += earned
	_check_first_ticket()
	return earned

func hire(id: String) -> bool:
	var balance: Dictionary = data.balance.gacha
	if state.characters.size() >= worker_cap():
		return _reject("인부 정원이 가득 찼어요. 거점을 확장하면 늘어나요.")
	if id == "ticket" and int(state.tickets) >= int(balance.PULL_COST_TICKET):
		state.tickets -= int(balance.PULL_COST_TICKET)
	elif id == "gold" and float(state.gold) >= float(balance.PULL_COST_GOLD):
		state.gold -= float(balance.PULL_COST_GOLD)
	else:
		return _reject("골드나 가챠권이 부족해요.")
	var roll := randf() * 100.0
	var rarity: Dictionary = data.rarity[0]
	for row: Dictionary in data.rarity:
		roll -= float(row.chance)
		if roll <= 0.0:
			rarity = row
			break
	var available: Array = []
	for row: Dictionary in data.resources:
		if is_resource_open(row.key):
			available.append(row.key)
	var resource_id: String = available.pick_random()
	var taken := {}
	for c: Dictionary in state.characters:
		taken[c.id] = true
	var worker := {"id": _entity_id("w_", taken), "rarity": rarity.key, "resource": resource_id,
		"mining": rarity.mining, "carry": rarity.carry, "move": rarity.move, "miningLvl": 0, "carryLvl": 0, "moveLvl": 0}
	state.characters.append(worker)
	state["last_pull"] = worker.duplicate()
	_check_dual_automation()
	return _updated("%s 인부 고용 · %s 배치" % [rarity.label, _label(resource_id)])

## Workers the base holds: CAP_BASE + CAP_PER_BASE_LEVEL per base level above 1 (web workerCap).
func worker_cap() -> int:
	var rules: Dictionary = data.balance.worker
	# Director decision 2026-12-17 (plan C): every area opened after the first counts, whether "확장" or "탐사"
	# opened it; the base level still counts where it is higher. Worked out here and never stored, so a save that
	# opened areas with 탐사 gets the room it lacked and loading it again adds nothing.
	var opened := 0
	# The first area is open from the start and gives no room of its own.
	for key: String in data.balance.world.EXPANSION_SITE_ORDER.slice(1):
		if state.unlocked_sites.get(key, false) == true:
			opened += 1
	return int(rules.CAP_BASE) + int(rules.CAP_PER_BASE_LEVEL) * maxi(maxi(0, world.base_level - 1), opened)

## A worker stat upgrade: mining, carry or move +1 for gold, at most STAT_MAX_LEVEL times (web upgradeWorkerStat).
func worker_upgrade_cost(worker: Dictionary, stat: String) -> int:
	var rules: Dictionary = data.balance.worker
	return _level_cost(float(rules.STAT_COST_BASE[stat]), float(rules.STAT_COST_GROWTH), int(worker.get(stat + "Lvl", 0)))

func upgrade_worker(worker_id: String, stat: String) -> bool:
	if stat not in ["mining", "carry", "move"]:
		return false
	for index in state.characters.size():
		var worker: Dictionary = state.characters[index]
		if worker.id != worker_id:
			continue
		if int(worker.get(stat + "Lvl", 0)) >= int(data.balance.worker.STAT_MAX_LEVEL):
			return _reject("이미 최대로 강화했어요.")
		if not _pay({"gold": worker_upgrade_cost(worker, stat)}):
			return _reject("강화할 골드가 부족해요.")
		worker[stat] = float(worker[stat]) + float(data.balance.worker.STAT_INCREMENT_PER_UPGRADE)
		worker[stat + "Lvl"] = int(worker.get(stat + "Lvl", 0)) + 1
		var label: String = data.stat_label.get(stat, stat)
		return _updated("일꾼 강화 · #%d %s Lv.%d" % [index + 1, label, worker[stat + "Lvl"]])
	return false

## The first time iron and coal both have a worker (web checkDualAutomation): said once.
func _check_dual_automation() -> void:
	if state.get("auto_line_logged", false):
		return
	var on := {}
	for c: Dictionary in state.characters:
		on[c.resource] = true
	if on.has("iron") and on.has("coal"):
		state["auto_line_logged"] = true
		feedback.emit("철광석/석탄 자동화 완료! 연구 탭의 자동 제작 장치로 강철 생산도 자동화할 수 있어요.")

## web makeEntityId: prefix, the time in base 36 and six random base-36 characters.
func _entity_id(prefix: String, taken: Dictionary) -> String:
	return CraftHuts.new_id(taken, prefix)

func assign_worker(worker_id: String, resource_id: String) -> bool:
	if not is_resource_open(resource_id):
		return _reject("먼저 채굴 지대를 해금하세요.")
	for worker: Dictionary in state.characters:
		if worker.id == worker_id:
			worker.resource = resource_id
			return _updated("인부 배치 · " + _label(resource_id))
	return false

func unlock(id: String) -> bool:
	if PREVIEW_STUDIES.has(id):
		if input_frozen() or world.seeded.get("size") != World.LARGE_SEEDED_SIZE or state.completed_research.get(id, false):
			return false
		for required: String in PREVIEW_STUDIES[id].requires:
			if not state.completed_research.get(required, false):
				return false
		state.completed_research[id] = true
		return _updated("시범 설비 연구 · " + str(PREVIEW_STUDIES[id].name))
	var row: Dictionary = _tables.research.get(id, {})
	if row.is_empty() and TechTree.node(id).get("kind") == "study":
		return _learn_study(id)
	if row.is_empty() or state.completed_research.get(id, false):
		return false
	for required: String in row.requires:
		if not state.completed_research.get(required, false):
			return _reject("선행 연구가 필요해요.")
	if not _pay(_research_cost(row)):
		return _reject("연구 비용이 부족해요.")
	state.completed_research[id] = true
	if id == "explorationGear":
		world.exploration_gear = true
	elif id == "geologicalSurvey":
		world.run_survey()
	_record_world()
	return _updated("연구 완료 · " + row.name)

## A new study from the technology tree: found, its requirements learned, paid like a research (the village
## discount applies too). Kept in completed_research.
func _learn_study(id: String) -> bool:
	if input_frozen() or state.completed_research.get(id, false):
		return false
	var view: Dictionary = {}
	for entry: Dictionary in tech_rows():
		if entry.id == id:
			view = entry
	if view.is_empty() or view.status == TechTree.HIDDEN:
		return false
	if view.status == TechTree.BLOCKED:
		return _reject("먼저 익혀야 할 기술이 있어요.")
	if not _pay(_research_cost(view.row)):
		return _reject("연구 비용이 부족해요.")
	state.completed_research[id] = true
	_record_tech()
	return _updated("기술 습득 · " + str(view.row.name))

# --- village residents (23.9, B.4; provisional names and lines in data/residents.json) ---------------------

func _resident_facts() -> Dictionary:
	var village := {}
	for id: String in data.village.FACILITIES:
		if Village.is_open(data, state.village, id):
			village[id] = true
	return {"village": village, "expedition": world.expedition, "followup": state.get("historic_followup_done", false) == true}

## Places residents go, in world units: the plaza and garden of the village district, the workshop, and the
## doors of the restored facilities. A place not laid out yet is left out (residents use the plaza instead).
func resident_anchors() -> Dictionary:
	var out := {"workshop": Vector2(world.base) + Vector2(0.9, 0.95)}
	var village: Dictionary = state.get("village", {})
	if village.get("district") is Dictionary:
		var parts: Dictionary = VillageLayout.district_parts(village.district)
		out["plaza"] = Vector2(parts.plaza.x, parts.plaza.y) + Vector2(0.0, 0.5)
		out["garden"] = Vector2(parts.garden.x, parts.garden.y + parts.garden.hh + 0.35)
	var sites: Dictionary = village.get("sites", {}) if village.get("sites") is Dictionary else {}
	for id: String in sites:
		if sites[id] is Dictionary and Village.is_open(data, village, id):
			out[id] = Vector2(float(sites[id].x), float(sites[id].y) + 0.75)
	return out

## Residents in the village now: id, name, job, color, bond and where they stand (null = indoors).
func residents_view() -> Array:
	var out: Array = []
	var facts := _resident_facts()
	var anchors := resident_anchors()
	var hour := Residents.hour_of(float(state.active_seconds))
	var bonds: Dictionary = state.get("residents", {})
	for r: Dictionary in Residents.roster():
		if not Residents.present(r, facts):
			continue
		var days := int(bonds.get(r.id, {}).get("days", 0))
		out.append({"id": r.id, "name": r.name, "job": r.job, "color": r.color, "temp_name": r.get("temp_name", false),
			"at": Residents.position(r, hour, anchors), "bond": Residents.bond_name(Residents.bond_stage(days))})
	return out

## Talks to a resident who is in the village; counts the day for the bond (at most once a day) and returns
## the line, or "" when they are not here. Nothing else in the game changes.
func talk_resident(id: String) -> String:
	var r := Residents.find(id)
	if r.is_empty() or input_frozen() or not Residents.present(r, _resident_facts()):
		return ""
	var bonds: Dictionary = state.get("residents", {}).duplicate(true)
	var b: Dictionary = bonds.get(id, {"days": 0, "last": -1, "talks": 0})
	var today := Residents.day_of(float(state.active_seconds))
	var stage_before := Residents.bond_stage(int(b.days))
	if int(b.last) != today:
		b.days = int(b.days) + 1
		b.last = today
	var said := Residents.line(r, stage_before, int(b.talks), world.expedition)
	b.talks = int(b.talks) + 1
	bonds[id] = b
	state["residents"] = bonds
	_mark_dirty()
	changed.emit()
	var stage := Residents.bond_stage(int(b.days))
	var title: String = "%s(%s)" % [r.name, r.job]
	if stage > stage_before:
		return "%s · %s  [%s]" % [title, said, Residents.bond_name(stage)]
	return "%s · %s" % [title, said]

# --- life and relations (candidate, scripts/world/village_relations.gd) ----------------------------------

## The saved relationship block, cleaned (a save without one has none).
func relations() -> Dictionary:
	return Relations.clean(state.get("relations", {}), Residents.day_of(float(state.get("active_seconds", 0.0))))

func _relation_facts() -> Dictionary:
	var hour := Residents.hour_of(float(state.active_seconds))
	var stops: Variant = state.get("village_life", {}).get("stops", {})
	return {"garden": state.get("village", {}).get("district") is Dictionary, "night": hour >= 19.0 or hour < 5.0,
		"stops": (stops as Dictionary).keys() if stops is Dictionary else []}

## What can be chosen with a resident who is in the village now ([] when they are not here).
func relation_options(id: String) -> Array:
	var r := Residents.find(id)
	if r.is_empty() or not Residents.present(r, _resident_facts()):
		return []
	var days := int(state.get("residents", {}).get(id, {}).get("days", 0))
	return Relations.options(relations(), id, days, Residents.day_of(float(state.active_seconds)), _relation_facts())

## Does one relationship choice: {ok, line, event, card, why}. "talk" is the ordinary talk (talk_resident).
func relation_act(id: String, action: String) -> Dictionary:
	if input_frozen():
		return {"ok": false, "line": "", "event": "", "card": {}, "why": ""}
	if action == "talk":
		var said := talk_resident(id)
		return {"ok": not said.is_empty(), "line": said, "event": "", "card": {}, "why": ""}
	var r := Residents.find(id)
	if r.is_empty() or not Residents.present(r, _resident_facts()):
		return {"ok": false, "line": "", "event": "", "card": {}, "why": "지금은 마을에 없어요"}
	var days := int(state.get("residents", {}).get(id, {}).get("days", 0))
	var done := Relations.act(relations(), id, action, days, Residents.day_of(float(state.active_seconds)), _relation_facts())
	if not done.ok:
		return {"ok": false, "line": "", "event": "", "events": [], "card": {}, "cards": [], "why": done.why}
	state["relations"] = done.rel
	_mark_dirty()
	changed.emit()
	var cards: Array = []
	for event: String in done.events:
		cards.append(Relations.event_card(event, id))
	return {"ok": true, "line": "%s · %s" % [r.name, done.line], "event": done.event, "events": done.events,
		"card": cards[0] if not cards.is_empty() else {}, "cards": cards, "why": ""}

## The spouse living in the house, or "" (their own job and routine go on; at home hours they are indoors).
func house_partner() -> String:
	return Relations.spouse(relations())

## Facts the technology tree reads; nothing here is stored by the tree itself.
func tech_facts() -> Dictionary:
	var items := {}
	for id: String in state.inventory:
		if float(state.inventory[id]) > 0.0:
			items[id] = true
	for id: String in state.get("tech_items", {}):
		items[id] = true
	var village := {}
	for id: String in data.village.FACILITIES:
		if Village.is_open(data, state.village, id):
			village[id] = true
	var life: Dictionary = state.get("village_life", {}) if state.get("village_life") is Dictionary else {}
	return {"items": items, "research": state.completed_research, "sites": state.unlocked_sites,
		"story": world.story, "expedition": world.expedition, "village": village,
		"stops": life.get("stops", {}) if life.get("stops") is Dictionary else {}, "lodge": life.get("lodge_open", false) == true,
		"tunnel": world.tunnel_unlocked, "vein": world.mines.any(func(m: Dictionary) -> bool: return m.get("developmentState") == "secured"),
		"large": world.seeded.get("size") == World.LARGE_SEEDED_SIZE, "life": _life_facts(life)}

## Village life done at least once: the activity's own counter exists (it stays at 0 once used), and "vigor"
## once a rest gave vigor (vigor_until stays in the save).
func _life_facts(life: Dictionary) -> Dictionary:
	var out := {}
	for key: String in ["herbs", "fish", "meal", "tea", "charge", "freight"]:
		if life.has(key):
			out[key] = true
	if state.has("vigor_until"):
		out["vigor"] = true
	return out

func tech_rows() -> Array:
	return TechTree.evaluate(tech_facts(), {})

## Items seen in stock while this game runs; not saved (what is in stock is in the save already).
var _held_items := {}

## Every other condition the tree reads is a lasting record (research, areas, story, village...). Stock is not:
## an item that runs out is written into state.tech_items then, and only then, so loading or saving a game
## never changes it. Returns true when something was written.
func _record_tech() -> bool:
	var items: Dictionary = state.get("tech_items", {})
	var added := false
	for id: String in state.inventory:
		if float(state.inventory[id]) > 0.0:
			_held_items[id] = true
		elif _held_items.has(id) and not items.has(id):
			items[id] = true
			added = true
	if added:
		state["tech_items"] = items
		_mark_dirty(true)
	return added

## The 연구 tab's tree: per node its field, stage, region, state, what it still needs, and its cost when bought.
## A node not found yet shows only its field and stage.
func tech_view() -> Array:
	var names := {}
	for row: Dictionary in TechTree.tree().nodes:
		names[row.id] = _tech_name(row)
	var out: Array = []
	for entry: Dictionary in tech_rows():
		var row: Dictionary = entry.row
		var item := {"id": entry.id, "kind": row.kind, "field": TechTree.tree().fields[row.field], "field_id": row.field,
			"stage": int(row.stage), "stage_name": TechTree.tree().stages[int(row.stage) - 1], "status": entry.status,
			"status_text": TechTree.STATUS_TEXT[entry.status]}
		if entry.status != TechTree.HIDDEN:
			item["name"] = names[entry.id]
			item["desc"] = _tech_desc(row)
			item["region"] = TechTree.tree().regions.get(row.get("region", ""), "")
			item["missing"] = entry.missing.map(func(r: String) -> String: return names.get(r, r))
			if row.kind != "practice":
				var research: Dictionary = _tables.research.get(entry.id, {})
				item["cost"] = {} if PREVIEW_STUDIES.has(entry.id) else _research_cost(research if not research.is_empty() else row)
		out.append(item)
	return out

func _tech_name(row: Dictionary) -> String:
	if row.kind == "research":
		return str(_tables.research.get(row.id, PREVIEW_STUDIES.get(row.id, {})).get("name", row.id))
	return str(row.name)

func _tech_desc(row: Dictionary) -> String:
	if row.kind == "research":
		return str(_tables.research.get(row.id, {}).get("desc", "시범 설비"))
	return str(row.desc)

## Alternative recipes the learned studies opened (hand crafting only).
func variant_view() -> Array:
	var out: Array = []
	for id: String in TechTree.tree().variants:
		var study := TechTree.study_for_variant(id)
		if state.completed_research.get(study.get("id", ""), false) == true:
			var v: Dictionary = TechTree.variant_of(id)
			out.append({"id": id, "name": v.name, "product": v.product, "need": v.need, "out": v.out})
	return out

func craft_variant(id: String) -> bool:
	var v := TechTree.variant_of(id)
	var study := TechTree.study_for_variant(id)
	if v.is_empty() or input_frozen() or state.completed_research.get(study.get("id", ""), false) != true:
		return false
	if not _has(v.need):
		return _reject("재료가 부족해요.")
	_consume(v.need)
	_add(str(v.product), float(v.out))
	return _updated("%s · %s 제작 완료" % [v.name, _label(str(v.product))])

func _research_cost(row: Dictionary) -> Dictionary:
	var cost: Dictionary = row.cost.duplicate()
	var discount := Village.research_discount(data, state.village)
	cost.gold = ceili(float(cost.get("gold", 0)) * (100 - discount) / 100.0)
	return cost

func restore_facility(id: String) -> bool:
	# web villageRestoreBlocker: a facility needs its site first (laid out now if it was not yet).
	if not state.village.sites.get(id) is Dictionary:
		_ensure_village()
		if not state.village.sites.get(id) is Dictionary:
			return _reject("자리를 찾는 중이에요.")
	var step := Village.next_stage(data, state.village, id)
	if step.is_empty():
		return _reject("선행 복구가 필요하거나 이미 운영 중이에요.")
	if not _pay(step.cost):
		return _reject("시설 복구 비용이 부족해요.")
	state.village.stage[id] = int(state.village.stage.get(id, 0)) + 1
	return _updated("%s · %s 완료" % [data.village.FACILITIES[id].name, step.name])

func appraise_relic(_id: String) -> bool:
	var relic := Village.appraise(data, state.village)
	if relic.is_empty():
		return _reject("감정소 복구 상태와 유물 수를 확인하세요.")
	return _updated("유물 감정 · " + relic.name)

func donate_relic(id: String) -> bool:
	var village: Dictionary = state.village
	if not Village.is_open(data, village, "museum") or id in village.donated or int(village.owned.get(id, 0)) <= 0:
		return _reject("기증할 새 유물이 없어요.")
	for relic: Dictionary in data.village_relics:
		if relic.key == id:
			village.owned[id] -= 1
			village.donated.append(id)
			return _updated("박물관 기증 · " + relic.name)
	return false

## Donates every relic the museum does not show yet (web villageDonateAll). Returns how many.
func donate_all_relics(_id := "") -> int:
	var count := 0
	for relic: Dictionary in data.village_relics:
		var village: Dictionary = state.village
		if Village.is_open(data, village, "museum") and relic.key not in village.donated and int(village.owned.get(relic.key, 0)) > 0:
			if donate_relic(relic.key):
				count += 1
	return count

# --- the village in the world (web villageTargetFor, garden, house) -------------------------------------------

## What walking up to a facility's door offers (web villageTargetFor): {action, label}.
func village_target(key: String) -> Dictionary:
	var facility: Dictionary = data.village.FACILITIES[key]
	var name: String = facility.name
	var village: Dictionary = state.village
	if not Village.is_open(data, village, key):
		var needs: Variant = facility.get("requires")
		if needs is String and not Village.is_open(data, village, needs):
			return {"action": "locked", "label": "%s · %s 먼저 복구" % [name, data.village.FACILITIES[needs].name]}
		var step := Village.next_stage(data, village, key)
		return {"action": "restore", "label": "%s %s · %s" % [name, step.name, _cost_label(step.cost)]}
	if key == "appraiser":
		var n := int(village.unidentified)
		return {"action": "appraise", "label": "%s · 유물 감정 (미감정 %d)" % [name, n]} if n > 0 else {"action": "open", "label": name + " · 감정할 유물 없음"}
	if key == "museum":
		var donatable := 0
		for relic: Dictionary in data.village_relics:
			if relic.key not in village.donated and int(village.owned.get(relic.key, 0)) > 0:
				donatable += 1
		if donatable > 0:
			return {"action": "donate", "label": "%s · 유물 기증 (%d점)" % [name, donatable]}
		return {"action": "open", "label": "%s · 전시 %d/%d · 광물·보석 %d/%d" % [name, village.donated.size(), data.village_relics.size(),
			Village.specimen_keys(village).size(), data.village_specimens.size()]}
	return {"action": "open", "label": name}

func _cost_label(cost: Dictionary) -> String:
	var parts := PackedStringArray(["%sG" % Hud.format_quantity(float(cost.get("gold", 0)))])
	var products: Dictionary = cost.get("products", {})
	for k: String in products:
		parts.append("%s %d개" % [_label(k), int(products[k])])
	return " + ".join(parts)

## Garden UI state, not saved (web VILLAGE_GARDEN_UI): the kind to set down and the cell being carried.
var garden_ui := {"selected": "flowerPot", "carry": -1}

func decor_unlocked(kind: String) -> bool:
	var d := VillageLayout.decor_def(kind)
	if d.is_empty():
		return false
	if not d.get("reward", false):
		return true
	var collected := int(state.village.donated.size()) + Village.specimen_keys(state.village).size()
	for r: Dictionary in data.village_museum_rewards:
		if r.get("decor") == kind and collected >= int(r.need):
			return true
	return false

func decor_selected() -> String:
	if not decor_unlocked(str(garden_ui.selected)):
		garden_ui.selected = data.village.DECOR[0].key
	return garden_ui.selected

## The unlocked decoration kind after the selected one (web villageDecorNext).
func decor_next() -> String:
	var keys: Array = []
	for d: Dictionary in data.village.DECOR:
		if decor_unlocked(d.key):
			keys.append(d.key)
	return keys[(keys.find(decor_selected()) + 1) % keys.size()]

## Selects the next unlocked decoration kind (web villageDecorCycle, Q).
func decor_cycle(_id := "") -> String:
	garden_ui.selected = decor_next()
	changed.emit()
	return garden_ui.selected

func decor_select(kind: String) -> bool:
	if not decor_unlocked(kind):
		return false
	garden_ui.selected = kind
	changed.emit()
	return true

func _decor_index(cell: int) -> int:
	var list: Array = state.village.decor
	for i in list.size():
		if int(list[i].cell) == cell:
			return i
	return -1

## Why a decoration of `kind` cannot stand on `cell` (web villageDecorPlaceProblem), or "". `from` is the cell it
## is moved from; `player` the player's feet (world units); `quick` skips the reach check.
func decor_problem(kind: String, cell: int, from := -1, player := Vector2(INF, INF), quick := false) -> String:
	var G: Dictionary = data.village.GARDEN
	var village: Dictionary = state.village
	var cells := VillageLayout.garden_cells(village)
	if cells.is_empty():
		return "정원 자리가 아직 없어요"
	if VillageLayout.decor_def(kind).is_empty():
		return "알 수 없는 장식"
	if not decor_unlocked(kind):
		return "아직 해금되지 않은 장식이에요"
	if cell < 0 or cell >= cells.size():
		return "정원 칸이 아니에요"
	if _decor_index(cell) >= 0 and cell != from:
		return "이미 장식이 있어요"
	var box := VillageLayout.decor_box(village, kind, cell)
	var here: Dictionary = cells[cell]
	if is_finite(player.x) and VillageLayout.foot_overlaps(box, player.x, player.y):
		return "서 있는 자리에는 놓을 수 없어요"
	var parts := VillageLayout.district_parts(village.district)
	var doors: Array = [{"x": float(world.base.x), "y": float(world.base.y)}, parts.house]
	for k: String in VillageLayout.ORDER:
		if village.sites.get(k) is Dictionary:
			doors.append(village.sites[k])
	for d: Dictionary in doors:
		if Vector2(d.x, d.y).distance_to(Vector2(here.x, here.y)) < G.DOOR_CLEAR:
			return "문 앞은 비워 둘게요"
	for road: Dictionary in village_roads():
		if VillageLayout.seg_poly_dist(road.points, here.x, here.y) < data.village.DISTRICT.ROAD_HALF + G.ROAD_CLEAR:
			return "길은 비워 둘게요"
	for t: Dictionary in world.torches:
		if VillageLayout.rect_dist(box, t.x, t.y) < 0.12:
			return "횃불이 있는 칸이에요"
	if quick:
		return ""
	var g: Dictionary = parts.garden
	var pz: Dictionary = parts.plaza
	var h: Dictionary = parts.house
	var m := 1.2
	var index := VillageLayout.Index.new(VillageLayout.obstacles(world, village, int(garden_ui.carry)))
	var reach := VillageLayout.reach_area(index, world.tunnel_unlocked,
		minf(minf(g.x - g.hw, pz.x - pz.r), h.x - 0.5) - m, minf(minf(g.y - g.hh, pz.y - pz.r), h.y - 0.5) - m,
		maxf(maxf(g.x + g.hw, pz.x + pz.r), h.x + 0.5) + m, maxf(maxf(g.y + g.hh, pz.y + pz.r), h.y + 0.5) + m, {"x": pz.x, "y": pz.y})
	if not reach.call([box], [{"x": h.x, "y": h.y + 0.1}]):
		return "길이 막히는 자리예요"
	return ""

func decor_place(kind: String, cell: int, player := Vector2(INF, INF)) -> bool:
	var why := decor_problem(kind, cell, -1, player)
	if not why.is_empty():
		return _reject(why)
	state.village.decor.append({"kind": kind, "cell": cell})
	return _updated(VillageLayout.decor_def(kind).name + " 놓기!")

func decor_move(from: int, to: int, player := Vector2(INF, INF)) -> bool:
	var i := _decor_index(from)
	if i < 0:
		return _reject("들고 있는 장식이 없어요")
	if from == to:
		return true
	var list: Array = state.village.decor
	var kind := str(list[i].kind)
	list.remove_at(i)
	var why := decor_problem(kind, to, from, player)
	list.insert(i, {"kind": kind, "cell": from if not why.is_empty() else to})
	if not why.is_empty():
		return _reject(why)
	return _updated("옮겼어요")

func decor_remove(cell: int) -> String:
	var i := _decor_index(cell)
	if i < 0:
		return ""
	var kind := str(state.village.decor[i].kind)
	state.village.decor.remove_at(i)
	if int(garden_ui.carry) == cell:
		garden_ui.carry = -1
	_updated(VillageLayout.decor_def(kind).name + " 회수")
	return kind

## The 마을 tab's garden and museum rewards (web villageGardenCard, villageRewardSection).
func _garden_snapshot() -> Dictionary:
	var kinds: Array = []
	for d: Dictionary in data.village.DECOR:
		kinds.append({"id": d.key, "name": d.name, "desc": d.desc, "unlocked": decor_unlocked(d.key), "selected": d.key == decor_selected()})
	var collected := int(state.village.donated.size()) + Village.specimen_keys(state.village).size()
	var rewards: Array = []
	for r: Dictionary in data.village_museum_rewards:
		rewards.append({"need": r.need, "name": r.name, "earned": collected >= int(r.need)})
	return {"has_garden": state.village.get("district") is Dictionary, "placed": state.village.decor.size(),
		"cells": int(data.village.GARDEN.COLS) * int(data.village.GARDEN.ROWS), "kinds": kinds, "collected": collected,
		"total": data.village_relics.size() + data.village_specimens.size(), "rewards": rewards}

var _roads_key := ""
var _roads: Array = []

## What the village roads depend on: the district, the facility sites, the veins, the huts and the tunnel.
func _village_key() -> String:
	var huts := PackedStringArray()
	for w: Dictionary in world.workshops:
		huts.append("%d,%d" % [int(w.x), int(w.y)])
	return "%s|%s|%d|%s|%s" % [JSON.stringify(state.village.get("district")), JSON.stringify(state.village.get("sites")),
		world.mines.size(), ";".join(huts), world.tunnel_unlocked]

## The village roads now, worked out again only when what they depend on changed (web villageRoads cache).
func village_roads() -> Array:
	var key := _village_key()
	if key != _roads_key:
		_roads_key = key
		_roads = VillageLayout.roads(world, state.village)
	return _roads

# --- torches (web player.js torchAct) --------------------------------------------------------------------------

## Picks up the torch at hand or sets one down in front of the player. `feet` in world units, `facing` up/down/
## left/right. Returns {ok, text}.
func torch_act(feet: Vector2, facing: String) -> Dictionary:
	# Vector2 holds 32-bit floats: the spot is worked out in doubles so it is saved like the web's (3.56, not 3.5599999).
	var T: Dictionary = data.torch
	var v: Array = {"up": [0.0, -1.0], "down": [0.0, 1.0], "left": [-1.0, 0.0], "right": [1.0, 0.0]}.get(facing, [0.0, 1.0])
	var fx := _js_hundredths(feet.x)
	var fy := _js_hundredths(feet.y)
	var sx := VillageLayout._round((fx + v[0] * float(T.AHEAD)) * 100.0) / 100.0
	var sy := VillageLayout._round((fy + v[1] * float(T.AHEAD)) * 100.0) / 100.0
	var near := _nearest_torch(sx, sy, float(T.PICK_AHEAD))
	if near < 0:
		near = _nearest_torch(fx, fy, float(T.PICK_UNDER))
	if near >= 0:
		world.torches.remove_at(near)
		_village_try_key = ""
		_record_world()
		_updated("횃불을 거뒀어요")
		return {"ok": true, "text": "횃불을 거뒀어요"}
	var why := torch_problem(sx, sy)
	if not why.is_empty():
		feedback.emit(why)
		return {"ok": false, "text": why}
	world.torches.append({"x": sx, "y": sy})
	_record_world()
	_updated("횃불을 놓았어요")
	return {"ok": true, "text": "횃불을 놓았어요"}

## A player position (a 32-bit Vector2 component) as the double nearest its value to 1e-6, so a position like
## 228 / 64 = 3.5625 stays exact and a 32-bit rounding error does not reach the torch spot.
func _js_hundredths(v: float) -> float:
	return VillageLayout._round(v * 1e6) / 1e6

func _nearest_torch(x: float, y: float, reach: float) -> int:
	var best := -1
	var best_d := reach
	for i in world.torches.size():
		var d := VillageLayout._hypot(float(world.torches[i].x) - x, float(world.torches[i].y) - y)
		if d <= best_d:
			best = i
			best_d = d
	return best

## Why a torch cannot go at `at` (web torchPlaceProblem), or "".
func torch_problem(x: float, y: float) -> String:
	var T: Dictionary = data.torch
	if world.torches.size() >= int(T.MAX):
		return "횃불은 %d개까지 놓을 수 있어요" % int(T.MAX)
	if not WorldTerrainScript.is_point_walkable(x, y, world.tunnel_unlocked):
		return "여기에는 놓을 수 없어요"
	for m: Dictionary in world.mines:
		if VillageLayout._hypot(float(m.x) - x, float(m.y) - y) < T.MINE_CLEAR:
			return "광맥과 너무 가까워요"
	var doors: Array = [[float(world.base.x), float(world.base.y)]]
	for w: Dictionary in world.workshops:
		doors.append([float(w.x), float(w.y)])
	for d: Array in doors:
		if VillageLayout._hypot(d[0] - x, d[1] - y) < T.DOOR_CLEAR:
			return "문 앞은 비워 둘게요"
	var r: float = T.ROOM
	for o: Dictionary in VillageLayout.obstacles(world, state.village, int(garden_ui.carry)):
		if x > o.minX - r and x < o.maxX + r and y > o.minY - r and y < o.maxY + r:
			return "건물이나 바위에 너무 가까워요"
	for t: Dictionary in world.torches:
		if VillageLayout._hypot(float(t.x) - x, float(t.y) - y) < T.GAP:
			return "횃불끼리 너무 가까워요"
	return ""

func donate_specimen(id: String) -> bool:
	var village: Dictionary = state.village
	if not Village.is_open(data, village, "museum") or id in Village.specimen_keys(village):
		return false
	for specimen: Dictionary in data.village_specimens:
		if specimen.key == id and _pay({"products": {id: specimen.qty}}):
			village.specimens.append({"key": id, "at": int(Time.get_unix_time_from_system() * 1000)})
			return _updated("박물관 기증 · " + _label(id))
	return _reject("기증할 표본 수가 부족해요.")

func open_site(id: String) -> bool:
	var row: Dictionary = _tables.sites.get(id, {})
	if row.is_empty() or state.unlocked_sites.get(id, false):
		return false
	if not _pay({"gold": row.unlockCost, "products": row.unlockProducts}):
		return _reject("채굴 지대 해금 비용이 부족해요.")
	state.unlocked_sites[id] = true
	_seed_site_veins(id)
	return _updated("채굴 지대 해금 · " + row.name)

## The site's seed veins next to the base, where no vein stands yet (web seedWorldMinesForSite).
func _seed_site_veins(site: String) -> void:
	world.seed_site(site, data.world_mine_seeds.get(site, []))
	_record_world()

## The next area in EXPANSION_SITE_ORDER, or {} when every area is open.
func next_expansion_site() -> Dictionary:
	for key in data.balance.world.EXPANSION_SITE_ORDER:
		if not state.unlocked_sites.get(key, false):
			return _tables.sites.get(key, {})
	return {}

## Expands the base: opens the next area and raises the base level, which makes room for more workers
## (web expandBase).
func expand_base(_id := "") -> bool:
	var site := next_expansion_site()
	if site.is_empty():
		return false
	if not open_site(str(site.key)):
		return false
	world.base_level += 1
	_record_world()
	return _updated("거점 확장 Lv.%d" % world.base_level)

func upgrade(id: String) -> bool:
	var option := _upgrade_option(id)
	if option.is_empty() or option.level >= option.limit:
		return false
	if not _pay(option.cost):
		return _reject("강화 비용이 부족해요.")
	var field: String = option.field
	var resource: String = option.get("resource", "")
	if resource.is_empty():
		state[field] += 1
	else:
		state[field][resource] = int(state[field].get(resource, 0)) + 1
	return _updated("%s Lv.%d" % [option.name, int(option.level) + 1])

func _upgrade_options() -> Array:
	var options := [_upgrade_option("hq_level"), _upgrade_option("craft_facility")]
	for resource: Dictionary in data.resources:
		if is_resource_open(resource.key):
			options.append(_upgrade_option("facility:" + str(resource.key)))
			options.append(_upgrade_option("workforce:" + str(resource.key)))
	return options

func _upgrade_option(id: String) -> Dictionary:
	if id == "hq_level":
		var rules: Dictionary = data.balance.hq
		var level := int(state.hq_level)
		return {"id": id, "field": id, "name": "본사 투자", "level": level, "limit": int(rules.MAX_LEVEL),
			"cost": {"gold": _level_cost(rules.COST_BASE, rules.COST_GROWTH, level)}}
	if id == "craft_facility":
		var rules: Dictionary = data.balance.crafting
		var level := int(state.craft_facility)
		return {"id": id, "field": id, "name": "제작 시설 강화", "level": level, "limit": int(rules.FACILITY_MAX_LEVEL),
			"cost": {"gold": _level_cost(rules.FACILITY_COST_BASE, rules.FACILITY_COST_GROWTH, level - 1)}}
	var parts := id.split(":", false, 1)
	if parts.size() != 2 or parts[0] not in ["facility", "workforce"] or not is_resource_open(parts[1]):
		return {}
	var field := parts[0]
	var resource := parts[1]
	var prefix := field.to_upper()
	var level := int(state[field].get(resource, 0))
	var rules: Dictionary = data.balance.mining
	var name := _label(resource) + (" 도구 강화" if field == "facility" else " 인력 강화")
	return {"id": id, "field": field, "resource": resource, "name": name, "level": level, "limit": int(rules[prefix + "_MAX_LEVEL"]),
		"cost": {"products": {resource: _level_cost(rules[prefix + "_COST_BASE"], rules[prefix + "_COST_GROWTH"], level)}}}

func _level_cost(base: float, growth: float, level: int) -> int:
	return roundi(base * pow(growth, maxi(0, level)))

func set_auto_craft(id: String, enabled: bool) -> bool:
	if not _tables.recipes.has(id) or not state.completed_research.get("autoCraftDevice", false):
		return _reject("자동 제작 장치 연구가 필요해요.")
	if enabled and _hut_only(id):
		return _reject("제작소 전용 레시피는 제작소에서 자동 제작을 켜 주세요.")
	state.automation.craft[id] = enabled
	return _updated()

func set_craft_target(id: String, value: int) -> bool:
	if not _tables.recipes.has(id):
		return false
	state.automation.target[id] = clampi(value, 0, 999999)
	return _updated()

func buy_auto_sell(id: String) -> bool:
	var row: Dictionary = _tables.recipes.get(id, {})
	if row.is_empty() or row.get("workshopOnly", false) or state.automation.sell_owned.get(id, false):
		return false
	if not _pay({"gold": _auto_sell_cost(row)}):
		return _reject("자동 판매를 구매할 골드가 부족해요.")
	state.automation.sell_owned[id] = true
	state.automation.sell[id] = true
	return _updated("자동 판매 구매 · " + row.name)

func set_auto_sell(id: String, enabled: bool) -> bool:
	if not state.automation.sell_owned.get(id, false):
		return false
	state.automation.sell[id] = enabled
	return _updated()

## Free delivery of `qty` of a product to a company (web deliverProducts): pays shipping, adds score.
func ship_free(company_id: String, product: String, qty: int) -> bool:
	var result := Delivery.ship(data, state, company_id, product, qty)
	if not result.get("ok", false):
		return _reject(result.get("message", "납품할 수 없어요."))
	_check_first_ticket()
	return _updated(result.get("message", "납품 완료"))

func delivery_preview(company_id: String, product: String, qty: int) -> Dictionary:
	return Delivery.preview(data, state, company_id, product, qty)

func deliver(id: String) -> bool:
	var result := Delivery.complete(data, state, id)
	if not result.get("ok", false):
		return _reject(result.get("message", "납품할 수 없어요."))
	_check_first_ticket()
	return _updated(result.get("message", "납품 완료"))

## Pasted text. A web save's original is kept as the pasted text's UTF-8 bytes: copying through the
## clipboard or a text field can already have changed it (CRLF line endings, for one). A file import
## (import_save_bytes) keeps the file's exact bytes.
func import_save(json_text: String) -> bool:
	return _import(json_text, PackedByteArray(), "paste")

## A save file's exact bytes (desktop file dialog, or the browser's file picker).
func import_save_bytes(bytes: PackedByteArray) -> bool:
	var text := Save.utf8_text(bytes)
	if text.is_empty():
		return _reject("저장 파일이 UTF-8 텍스트가 아니에요.")
	return _import(text, bytes, "file")

## Opens the browser's file picker; the chosen file's bytes are imported unchanged.
func request_import_file() -> bool:
	if not OS.has_feature("web") or _web_api == null:
		return false
	_web_api.pickFile(_web_callback(_on_import_file))
	return true

func _on_import_file(args: Array) -> void:
	var encoded := str(args[0]) if args.size() > 0 else ""
	if encoded.is_empty():
		_reject("파일을 가져오지 않았어요.")
		return
	import_save_bytes(Marshalls.base64_to_raw(encoded))

## The imported web save's original bytes, exactly as imported, or empty if there is none or it is damaged.
func legacy_original_bytes() -> PackedByteArray:
	var original := Save.legacy_original(state)
	return original.bytes if original.status == "ok" else PackedByteArray()

## "none" | "ok" | "corrupt" | "conflict" | "copy_only" (see Save.legacy_status), with its origin.
func legacy_original_info() -> Dictionary:
	var original := Save.legacy_original(state)
	return {"status": Save.legacy_status(state), "origin": original.origin,
		"sha256": str(state.get(Save.LEGACY_SHA256, "")), "size": original.bytes.size()}

## Web: downloads the original web save file unchanged.
func download_legacy_original() -> bool:
	var bytes := legacy_original_bytes()
	if bytes.is_empty() or not OS.has_feature("web"):
		return false
	JavaScriptBridge.download_buffer(bytes, "mining-workshop-js-original-%s.json" % str(state.get(Save.LEGACY_SHA256, "")).left(12), "application/json")
	return true

func _import(json_text: String, bytes: PackedByteArray, origin: String) -> bool:
	if not _web_operation.is_empty():
		# the save protection: one write at a time. The draft and the stale-draft confirmation stay (workshop_hud).
		return _reject("지금 저장하는 중이라 가져오지 않았어요. 잠시 뒤 가져오기를 한 번 더 눌러 주세요.")
	var imported := Save.import_text(json_text, bytes, origin)
	if imported.is_empty() or not _valid_save_state(imported):
		return _reject("저장 JSON 형식이나 버전을 확인해 주세요.")
	if is_protected():
		# Replacing a protected save is only allowed after its original was exported, and keeps it.
		if not _protected_exported:
			return _reject("기존 저장을 보호하는 중이에요. 먼저 원본 저장을 내보내 주세요.")
		return set_aside_protected(imported)
	if _save_blocked and persistence_enabled:
		return _reject("지금은 저장할 수 없어서 가져오기를 적용하지 않았어요. 저장 상태를 먼저 확인해 주세요.")
	var candidate := _prepare_replacement(imported)
	if persistence_enabled and OS.has_feature("web"):
		_web_candidate = candidate
		# The replaced save is kept under <slot>:before-import in the same transaction.
		return _start_web_commit("import", candidate, _web_revision, {"backupKey": _web_slot + WEB_IMPORT_BACKUP})
	if persistence_enabled and Save.save_game(candidate) != OK:
		_report_save_failure("write")
		return _reject("가져온 데이터를 저장하지 못해서 적용하지 않았어요. 기존 저장은 그대로예요.")
	_apply_import(candidate)
	return true

func _prepare_replacement(source: Dictionary) -> Dictionary:
	# A reply not yet written to the save goes into it first: reading the candidate replaces the residents' memory.
	_record_npc(true)
	var old_fraction := _calendar_fraction
	var old_state := state
	var old_world := world
	var old_village_key := _village_try_key
	# Normalize a candidate without marking the live save dirty before the write succeeds.
	_restore(source, false)
	var candidate := state
	state = old_state
	_calendar_fraction = old_fraction
	world = old_world
	_village_try_key = old_village_key
	World.set_current(world)
	# If the write fails the old game goes on, with its own residents' memory.
	npc_provider.import_state(state.get("crown_chime"))
	return candidate

func _apply_import(candidate: Dictionary, message := "저장 불러오기 완료") -> void:
	_restore(candidate)
	_dirty = false
	_dirty_gameplay = false
	_dirty_shown = false
	if persistence_enabled:
		_set_save_status(_saved_status())
	imported.emit()
	world_replaced.emit()
	changed.emit()
	feedback.emit(message)

func export_save() -> String:
	_record_world()
	_record_position()
	return Save.export_game(state)

func _saved_status() -> String:
	return "saved_basic" if save_durability == "basic" else "saved"

func _start_web_commit(operation: String, payload: Dictionary, expected: String, options := {}) -> bool:
	var text := Save.export_game(payload)
	if text.is_empty() or _web_api == null:
		_web_candidate = {}
		_report_save_failure("export" if text.is_empty() else "no-api")
		return false
	_web_operation = operation
	if operation in ["import", "set_aside"]:
		_set_save_status("importing")
	elif save_status not in ["failed", "quota"]:
		_set_save_status("saving")
	if not _migrated_from.is_empty():
		options["migratedFrom"] = _migrated_from
	var revision := Crypto.new().generate_random_bytes(16).hex_encode()
	_web_api.commit(expected, revision, text, JSON.stringify(options), _web_callback(_on_web_commit))
	return true

func _on_web_commit(args: Array) -> void:
	var operation := _web_operation
	if operation not in ["autosave", "import", "set_aside"]:
		return
	_web_operation = ""
	var status := str(args[0])
	var candidate := _web_candidate
	_web_candidate = {}
	if status == "saved":
		_web_revision = str(args[1])
		save_durability = "strict" if str(args[2]) == "strict" else "basic"
		_save_error = OK
		_retry_count = 0
		_retry_at = 0.0
		_last_commit_at = _now()
		_migrated_from = ""
		if operation == "import":
			_apply_import(candidate)
		elif operation == "set_aside":
			_clear_protected()
			_choice_pending = false
			_offline = false
			_save_blocked = false
			_apply_import(candidate, "원본 저장은 브라우저에 따로 보관했어요. 새 저장을 시작했어요.")
		else:
			_record_position()
			# Saved unless a player action or move came after this snapshot; what the game produced by
			# itself since then goes out with the next regular autosave.
			_set_save_status("pending" if _dirty_shown else _saved_status())
	else:
		if operation == "autosave":
			_dirty = true
			_dirty_gameplay = _dirty_gameplay or bool(_web_candidate_gameplay)
			_dirty_shown = _dirty_shown or _web_candidate_shown
		match status:
			"conflict":
				_save_blocked = true
				_save_error = ERR_BUSY
				_enter_choice("conflict")
				if operation == "set_aside":
					# Something else changed the slot: keep protecting what we saw.
					_set_save_status("conflict")
			"quota":
				_report_save_failure("quota", str(args[3]) if args.size() > 3 else "")
			_:
				_report_save_failure("write", str(args[3]) if args.size() > 3 else "")
		if operation in ["import", "set_aside"]:
			feedback.emit("가져온 데이터가 저장되지 않아 적용하지 않았어요. 기존 저장은 그대로예요.")
			if operation == "set_aside" and status != "conflict":
				_enter_choice("protected", _protected_reason)
	_web_candidate_gameplay = false
	_web_candidate_shown = false
	if _flush_after_operation:
		_flush_after_operation = false
		flush(true)
	_continue_world_transition()


## Failed writes are retried later with a growing pause; the last saved record stays as it was.
func _report_save_failure(kind: String, detail := "") -> void:
	if _save_error == OK:
		feedback.emit("저장 공간이 부족해요. 저장 탭에서 JSON을 백업해 주세요." if kind == "quota" else "자동 저장에 실패했어요. 저장 탭에서 JSON을 백업할 수 있어요.")
	_save_error = ERR_OUT_OF_MEMORY if kind == "quota" else ERR_FILE_CANT_WRITE
	var delays: Array = QUOTA_RETRY_DELAYS if kind == "quota" else FAILURE_RETRY_DELAYS
	_retry_at = _now() + float(delays[mini(_retry_count, delays.size() - 1)])
	_retry_count += 1
	_set_save_status("quota" if kind == "quota" else "failed", detail)

## Position and routine calendar updates save on the slower cadence.
## `force` (page hidden, window closing, the retry button) saves now.
func flush(force := false) -> void:
	if not persistence_enabled or data.is_empty() or _save_blocked or _choice_pending:
		return
	if not _web_operation.is_empty():
		if force:
			_flush_after_operation = true
		return
	_record_world(true)
	_record_position()
	if not _dirty:
		return
	var now := _now()
	if not force and now < _retry_at:
		return
	if not force and not _dirty_gameplay and now - _last_commit_at < BACKGROUND_SAVE_INTERVAL:
		return
	if OS.has_feature("web"):
		# Changes made while this transaction runs get their own snapshot.
		_web_candidate_gameplay = _dirty_gameplay
		_web_candidate_shown = _dirty_shown
		_dirty = false
		_dirty_gameplay = false
		_dirty_shown = false
		if not _start_web_commit("autosave", state, _web_revision):
			_dirty = true
			_dirty_gameplay = _web_candidate_gameplay
			_dirty_shown = _web_candidate_shown
		return
	var result := Save.save_game(state)
	if result == OK:
		_save_error = OK
		_retry_count = 0
		_retry_at = 0.0
		_dirty = false
		_dirty_gameplay = false
		_dirty_shown = false
		_last_commit_at = now
		_set_save_status("saved")
	else:
		_report_save_failure("write", error_string(result))

func _process(delta: float) -> void:
	npc_talk.poll()
	if not _world_transition.is_empty() and _now() >= _world_transition_deadline:
		# Never wait forever: the save or the page change did not finish in time. Both saves are as they were.
		_cancel_world_transition("월드를 바꾸지 못했어요. 지금 월드는 그대로예요. 다시 눌러 주세요.")
	if input_frozen():
		return
	_record_position()
	var resting := state.has("rest")
	var previous_vigor := vigor_level()
	var calendar_changed := false
	var simulated_delta := _rest_delta(minf(delta, 0.5)) if resting else delta
	_calendar_fraction += simulated_delta
	if _calendar_fraction >= 1.0:
		var seconds := floori(_calendar_fraction)
		_calendar_fraction -= seconds
		var previous_day := floori(float(state.active_seconds) / 900.0)
		var harvest_at: float = state.get("village_life", {}).get("harvest_at", INF)
		var crop_ripened: bool = state.active_seconds < harvest_at and state.active_seconds + seconds >= harvest_at
		state.active_seconds += seconds
		calendar_changed = crop_ripened or floori(float(state.active_seconds) / 900.0) != previous_day
		var time_event := calendar_changed or previous_vigor != vigor_level()
		_mark_dirty(not resting and not time_event, true)
	_elapsed += simulated_delta if resting else minf(delta, 0.5)
	# Active play time only: real seconds, also during a rest, never the rest's accelerated time.
	if advance_tunnel_work(minf(delta, 0.5)):
		changed.emit()
	_save_elapsed += delta
	var mutated := false
	while _elapsed >= TICK:
		_elapsed -= TICK
		mutated = _tick() or mutated
	if mutated:
		# Produced by the game itself: written by the regular autosave, not shown as waiting.
		_mark_dirty(false, true)
	if mutated or calendar_changed or previous_vigor != vigor_level() or (resting and not state.has("rest")):
		changed.emit()
	if _save_elapsed >= AUTOSAVE_INTERVAL:
		_save_elapsed = 0.0
		flush()

func _tick() -> bool:
	var mutated := _ensure_village()
	_tech_ticks += 1
	if _tech_ticks >= TICKS_PER_SECOND:
		_tech_ticks = 0
		_record_tech()
	# web tickStep runs the tunnel job last; it only reads the clock, so its place does not matter.
	if not world.tunnel_contract.is_empty():
		mutated = _tick_tunnel() or mutated
	# The original runs ticketTrickle on a fixed 45 s interval from page start and grants nothing until
	# the first-ticket milestone (firstGachaGranted). The clock keeps running before the milestone.
	state.ticket_elapsed += TICK
	var ticket_interval := float(data.balance.gacha.TICKET_TRICKLE_MS) / 1000.0
	if state.ticket_elapsed >= ticket_interval - TICKET_EPSILON:
		state.ticket_elapsed = maxf(0.0, float(state.ticket_elapsed) - ticket_interval)
		if state.first_ticket:
			state.tickets += 1
			mutated = true
	# web tickMining: every resource's autoRate (workers, workforce, secured veins, times the multiplier),
	# added as rate / TICKS_PER_SECOND.
	for row: Dictionary in data.resources:
		var rate := auto_rate(str(row.key))
		if rate > 0.0:
			_add(str(row.key), rate / TICKS_PER_SECOND)
			mutated = true
	var speed := (1.0 + maxf(0.0, float(state.craft_facility) - 1.0) * float(data.balance.crafting.FACILITY_SPEED_PER_LEVEL)) \
		* (1.0 + Delivery.reputation_effect(data, state, "craftSpeed"))
	if world.seeded.get("size") == World.LARGE_SEEDED_SIZE:
		for mine_record: Dictionary in world.mines:
			if mine_record.developmentState == "secured" and World.Ores.is_new_ore(mine_record.resource):
				_add(mine_record.resource, vein_rate(mine_record) * _multiplier() * TICK)
				mutated = true
	# web tickCrafting, recipe by recipe: a running craft counts down by speed / TICKS_PER_SECOND and finishes
	# at 0 or below; otherwise its automation may start one (not in the tick a craft finished).
	var auto_unlocked: bool = state.completed_research.get("autoCraftDevice", false) == true
	for row: Dictionary in data.recipes:
		var id := str(row.key)
		if state.queue.has(id):
			state.queue[id] = float(state.queue[id]) - speed / TICKS_PER_SECOND
			if state.queue[id] <= 0.0:
				state.queue.erase(id)
				_add(id, float(row.out))
			mutated = true
		elif state.automation.craft.get(id, false) == true and auto_unlocked and not row.get("workshopOnly", false) \
				and not _at_craft_target(id):
			mutated = _start_craft(id) or mutated
	# The web tickStep order: recipe cards, the huts, regular trade, orders, then auto-sell.
	mutated = _tick_huts() or mutated
	var delivery := Delivery.tick(data, state, TICK, _multiplier())
	if delivery.timers_changed:
		_mark_dirty(false, true)
	for message: String in delivery.get("messages", []):
		feedback.emit(message)
	for row: Dictionary in data.recipes:
		var id := str(row.key)
		# Original canAutoSell: only recipes marked workshopOnly are excluded; the flag defaults to false.
		if not row.get("workshopOnly", false) and state.automation.sell_owned.get(id, false) and state.automation.sell.get(id, false):
			mutated = (_sell(id) > 0.0) or mutated
	return bool(delivery.get("changed", false)) or mutated

func _valid_save_state(imported: Dictionary) -> bool:
	for key in [Save.LEGACY_BYTES, Save.LEGACY_SHA256, Save.LEGACY_ORIGIN, Save.LEGACY_TEXT]:
		if imported.has(key) and not imported[key] is String:
			return false
	# NaN and infinity never enter the game (the JSON reader already refuses them in text).
	if not _finite_numbers(imported, 0):
		return false
	if imported.has("wildlife_notes"):
		var notes: Variant = imported.wildlife_notes
		if not notes is Dictionary:
			return false
		for zone: Variant in notes:
			if not World.FRONTIER_WILDLIFE.has(zone) or not is_same(notes[zone], true):
				return false
	if imported.has("frontier_samples"):
		var samples: Variant = imported.frontier_samples
		if not samples is Dictionary:
			return false
		for ore: Variant in samples:
			if not World.Ores.VALUES.has(ore) or not is_same(samples[ore], true):
				return false
	if imported.has("guide_company") and not imported.guide_company is bool:
		return false
	if imported.has("travel_mode") and imported.travel_mode not in ["walk", "horse", "bike"]:
		return false
	if imported.has("hut_plan"):
		var plan: Variant = imported.hut_plan
		if not plan is Dictionary or not CraftHuts.is_valid_cell(plan.get("x"), "x", true, World.LARGE_SEEDED_SIZE) or not CraftHuts.is_valid_cell(plan.get("y"), "y", true, World.LARGE_SEEDED_SIZE):
			return false
	if imported.has("historic_followup_done") and not imported.historic_followup_done is bool:
		return false
	if imported.has("historic_event") and imported.historic_event not in ["mirror", "pillar"]:
		return false
	if imported.has("rest"):
		var rest: Variant = imported.rest
		if not rest is Dictionary or not _is_nonnegative_number(rest.get("hours")) or not _is_nonnegative_number(rest.get("remaining")):
			return false
		var hours := float(rest.hours)
		if not REST_RECOVERY.has(hours) or rest.remaining > hours * 37.5:
			return false
	if imported.has("health_percent") and (not _is_count(imported.health_percent) or imported.health_percent > 100):
		return false
	var life: Variant = imported.get("village_life", {})
	if not life is Dictionary or not _is_count(life.get("fish", 0)) or not _is_count(life.get("meal", 0)) or not _is_count(life.get("harvest_at", 0)) or not _is_count(life.get("herbs", 0)):
		return false
	if not life.get("stops", {}) is Dictionary or not life.get("lodge_open", false) is bool or not life.get("hare_seen", false) is bool:
		return false
	for key in ["charge", "tea", "freight"]:
		if not _is_count(life.get(key, 0)):
			return false
	for key in ["tickets", "hq_level", "craft_facility", "active_seconds", "vigor_until"]:
		if imported.has(key) and not _is_count(imported[key]):
			return false
	var legacy: Dictionary = _dictionary(imported.get("legacy_web_save"))
	var legacy_run: Dictionary = _dictionary(legacy.get("run"))
	if not imported.has("world") and legacy_run.has("world"):
		if not _valid_legacy_world(legacy_run.world):
			return false
	if imported.has("world") and not _valid_world(imported.world):
		return false
	# A Godot save always writes its huts as a list; anything else is not ours (a web save's are cleaned).
	if imported.has("world") and not imported.world.get("workshops", []) is Array:
		return false
	var remaining: Variant = imported.get("tunnel_remaining", 0.0)
	if not (remaining is int or remaining is float) or not is_finite(float(remaining)) or float(remaining) < 0.0:
		return false
	if not (imported.get("gold") is int or imported.get("gold") is float) or float(imported.gold) < 0.0:
		return false
	for key in ["inventory", "completed_research", "unlocked_sites", "automation", "facility", "workforce", "stats", "position", "legacy_web_save", "delivery", "last_pull"]:
		if imported.has(key) and not imported[key] is Dictionary:
			return false
	if not imported.get("inventory") is Dictionary:
		return false
	for id in imported.inventory:
		var qty: Variant = imported.inventory[id]
		if not (qty is int or qty is float) or float(qty) < 0.0:
			return false
	if not imported.get("characters", []) is Array:
		return false
	for worker in imported.get("characters", []):
		if not _valid_worker(worker):
			return false
	for key in ["craft", "sell_owned", "sell", "target"]:
		if imported.has("automation") and not imported.automation.get(key) is Dictionary:
			return false
	return true

## A whole number 0..2^53 that converts to an int unchanged (int() of 1e300, INF or NaN is INT64_MIN).
func _is_count(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value)) and float(value) >= 0.0 \
		and float(value) <= 9007199254740992.0 and floorf(float(value)) == float(value)

func _count(value: Variant, fallback: int) -> int:
	return int(value) if _is_count(value) else fallback

func _finite_numbers(value: Variant, depth: int) -> bool:
	if value is float:
		return is_finite(value)
	if depth > 256:
		return false
	if value is Dictionary:
		for key in value:
			if not _finite_numbers(value[key], depth + 1):
				return false
	elif value is Array:
		for item in value:
			if not _finite_numbers(item, depth + 1):
				return false
	return true

func _valid_worker(worker: Variant) -> bool:
	if not worker is Dictionary:
		return false
	for key in ["id", "rarity", "resource"]:
		if not worker.get(key) is String:
			return false
	for key in ["mining", "carry", "move"]:
		if not (worker.get(key) is int or worker.get(key) is float):
			return false
	return true

func _dictionary(value: Variant) -> Dictionary:
	return value.duplicate(true) if value is Dictionary else {}

## Scenes whose positions are not saved: inside the house the saved position stays on its door step (web).
const UNSAVED_POSITION_SCENES := ["res://scenes/world/house.tscn"]

## state.crown_chime is written only after a reply reported state_dirty; otherwise the stored block is
## kept byte for byte (contract v1 §7).
func _record_npc(background := false, mark_changes := true) -> void:
	if not npc_talk.needs_export or npc_talk.client != npc_provider:
		return
	npc_talk.needs_export = false
	var block: Variant = npc_provider.export_state()
	if state.get("crown_chime") != block:
		state["crown_chime"] = block
		if mark_changes:
			_mark_dirty(false, background)

func _record_position() -> void:
	if not is_instance_valid(player) or get_tree().current_scene == null:
		return
	if get_tree().current_scene.scene_file_path in UNSAVED_POSITION_SCENES:
		return
	var value := {"scene": get_tree().current_scene.scene_file_path, "x": player.position.x, "y": player.position.y}
	if state.position != value:
		state.position = value
		_mark_dirty(true)

func _pay(cost: Dictionary) -> bool:
	var gold := float(cost.get("gold", 0))
	var inputs: Dictionary = cost.get("products", {})
	if state.gold < gold or not _has(inputs):
		return false
	state.gold -= gold
	_consume(inputs)
	return true

func _has(inputs: Dictionary) -> bool:
	for id: String in inputs:
		if float(state.inventory.get(id, 0)) < float(inputs[id]):
			return false
	return true

func _consume(inputs: Dictionary) -> void:
	for id: String in inputs:
		_add(id, -float(inputs[id]))

func _add(id: String, amount: float) -> void:
	state.inventory[id] = float(state.inventory.get(id, 0)) + amount

func _multiplier() -> float:
	return (1.0 + float(state.hq_level) * float(data.balance.hq.MULTIPLIER_PER_LEVEL)) * Delivery.reputation_multiplier(data, state)

func _check_first_ticket() -> void:
	if not state.first_ticket and state.gold >= data.balance.gacha.FIRST_TICKET_GOLD_THRESHOLD:
		state.first_ticket = true
		state.tickets += 1

func _auto_sell_cost(row: Dictionary) -> int:
	return Delivery.permit_cost(data, row)

func _label(id: String) -> String:
	if TechTree.tree().variants.has(id):
		return "%s(대체)" % TechTree.variant_of(id).name
	return id.trim_prefix("ore:") if World.Ores.is_new_ore(id) else str(_tables.resources.get(id, _tables.recipes.get(id, {})).get("name", id))

func _quantity(value: float) -> String:
	return str(snappedf(value, 0.01))

var _tech_ticks := 0

func _updated(message := "") -> bool:
	_record_tech()
	_mark_dirty()
	changed.emit()
	if not message.is_empty():
		feedback.emit(message)
	return true

func _reject(message: String) -> bool:
	feedback.emit(message)
	return false

## Values inside the save's maps and lists that have the wrong type are dropped one by one (they count as not
## set), like the queue's. Left in, a single one stopped every tick half way: no crafts, trade or auto-sell.
## Valid values are kept exactly as they are.
func _clean_values() -> void:
	# Village residents' bonds (optional key): unknown residents and bad counts are dropped.
	if state.has("residents"):
		state["residents"] = Residents.clean(state.residents)
	# Life and relations (optional key): anything impossible becomes no relationship, valid memories stay.
	if state.has("relations"):
		state["relations"] = Relations.clean(state.relations, Residents.day_of(float(state.get("active_seconds", 0.0))) if _is_count(state.get("active_seconds")) else -1)
	for key in ["completed_research", "unlocked_sites"]:
		state[key] = _only(state[key], func(v: Variant) -> bool: return v is bool)
	# The first area is never locked: without it there is nothing to mine and nobody to hire.
	state.unlocked_sites["abandonedMine"] = true
	for key in ["facility", "workforce"]:
		state[key] = _only(state[key], _is_count)
	for key in ["craft", "sell_owned", "sell"]:
		state.automation[key] = _only(state.automation.get(key), func(v: Variant) -> bool: return v is bool)
	state.automation["target"] = _only(state.automation.get("target"), _is_count)
	for key in ["first_ticket", "tunnel_open", "auto_line_logged"]:
		state[key] = is_same(state[key], true)
	for worker: Dictionary in state.characters + [state.last_pull]:
		for stat in ["miningLvl", "carryLvl", "moveLvl"]:
			if worker.has(stat) and not _is_count(worker[stat]):
				worker[stat] = 0
	# Items that ran out after being held (the technology tree's memory); anything but true is dropped.
	if state.has("tech_items"):
		state["tech_items"] = _only(state.get("tech_items"), func(v: Variant) -> bool: return is_same(v, true))
	if not _valid_worker(state.last_pull):
		state.last_pull = {}
	Delivery.clean(data, state)

func _only(value: Variant, good: Callable) -> Dictionary:
	var kept := {}
	if value is Dictionary:
		for key: Variant in value:
			if good.call(value[key]):
				kept[key] = value[key]
	return kept

## Zero means a paid craft waiting for its completion tick. Invalid entries are discarded individually.
func _restore_queue(raw: Variant) -> Dictionary:
	var queue := {}
	if raw is Dictionary:
		for id in raw:
			var seconds: Variant = raw[id]
			if _tables.recipes.has(id) and _is_nonnegative_number(seconds):
				queue[id] = float(seconds)
	return queue

func _is_nonnegative_number(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value)) and value >= 0

func _valid_world_header(value: Variant) -> bool:
	if not value is Dictionary or not value.get("base", {}) is Dictionary or not value.get("chunkEdits", {}) is Dictionary:
		return false
	for axis in ["x", "y", "level"]:
		var v: Variant = value.get("base", {}).get(axis, 0)
		if not (v is int or v is float) or not is_finite(float(v)) or floor(float(v)) != float(v) or absf(float(v)) > 9007199254740992.0:
			return false
	var layout_seed: Variant = value.get("layoutSeed", 0)
	if not (layout_seed is int or layout_seed is float) or absf(float(layout_seed)) > 9007199254740992.0:
		return false
	var size: Variant = value.get("size")
	if size != null and not (size is int or size is float):
		return false
	if (size == World.SEEDED_SIZE or size == World.LARGE_SEEDED_SIZE) and World.seeded_context(value).is_empty():
		return false
	if size == World.LARGE_SEEDED_SIZE and not _valid_large_chunk_edits(value):
		return false
	return value.get("tunnelUnlocked", false) is bool

func _valid_large_chunk_edits(value: Dictionary) -> bool:
	var side := World.LARGE_SEEDED_SIZE / World.ChunkGen.CHUNK_TILES
	var bounds := Rect2i(-side / 2, -side / 2, side, side)
	var edits: Dictionary = value.get("chunkEdits", {})
	var version: Variant = value.get("chunkEditsVersion", 1)
	if not (version is int or version is float) or version != 1 or edits.size() > bounds.get_area():
		return false
	var context := World.seeded_context(value)
	context["size"] = World.LARGE_SEEDED_SIZE
	for key: Variant in edits:
		var coords: Variant = World.decode_chunk_key(key, bounds)
		var patch: Variant = edits[key]
		if coords == null or not patch is Dictionary or not patch.get("mines") is Dictionary or patch.mines.size() > 16:
			return false
		# A generated vein ID must identify a real candidate in this chunk.
		var candidates := {}
		for y in range(coords.y * 4, coords.y * 4 + 4):
			for x in range(coords.x * 4, coords.x * 4 + 4):
				var mine := World.ChunkGen.mine_candidate(context, x, y)
				if not mine.is_empty():
					candidates[mine.id] = true
		for id: Variant in patch.mines:
			var edit: Variant = patch.mines[id]
			if not candidates.has(id) or not edit is Dictionary or not edit.get("discovered") is bool:
				return false
			if edit.get("developmentState") not in ["unsecured", "secured"] or (edit.developmentState == "secured" and not edit.discovered):
				return false
	return true

func _valid_legacy_world(value: Variant) -> bool:
	if not _valid_world_header(value):
		return false
	var base: Dictionary = value.get("base", {})
	var seeded: bool = not World.seeded_context(value).is_empty()
	for axis in ["x", "y"]:
		if base.has(axis) and not CraftHuts.is_valid_cell(base[axis], axis, seeded, int(value["size"]) if seeded else World.SEEDED_SIZE):
			return false
	if base.get("level", 1) < 1:
		return false
	# A malformed list with no usable base is ambiguous. A missing list is valid in older saves.
	return not value.has("mines") or value.mines is Array or not base.is_empty()

func _valid_mine_shape(mine: Variant) -> bool:
	if not mine is Dictionary or not mine.get("id") is String or not _tables.resources.has(mine.get("resource")):
		return false
	var power: Variant = mine.get("miningPower", 1)
	return _is_count(mine.get("grade", 1)) and _is_nonnegative_number(power) and power <= 9007199254740992.0

func _restore_legacy_mines(raw: Dictionary) -> Dictionary:
	var restored := raw.duplicate()
	var seeded: bool = not World.seeded_context(raw).is_empty()
	restored.mines = []
	var mines: Variant = raw.get("mines")
	if mines is Array:
		for record: Variant in mines:
			if not record is Dictionary:
				continue
			var id: Variant = record.get("id")
			if not id is String or id.is_empty() or id.begins_with("gen:v"):
				continue
			if not CraftHuts.is_valid_cell(record.get("x"), "x", seeded, int(raw["size"]) if seeded else World.SEEDED_SIZE) or not CraftHuts.is_valid_cell(record.get("y"), "y", seeded, int(raw["size"]) if seeded else World.SEEDED_SIZE):
				continue
			var mine: Dictionary = record.duplicate()
			var grade: Variant = mine.get("grade")
			var power: Variant = mine.get("miningPower")
			var resource: Variant = mine.get("resource")
			mine["grade"] = grade if _is_count(grade) and grade >= 1 else 1
			mine["miningPower"] = power if _is_nonnegative_number(power) and power > 0 and power <= 9007199254740992.0 else 1
			var valid_resource: bool = resource is String and _tables.resources.has(resource)
			var secured: bool = valid_resource and mine.get("developmentState") is String and mine.developmentState == "secured"
			mine["resource"] = resource if valid_resource else data.resources[0].key
			# A replaced resource must be secured again before it can yield passive income.
			mine["developmentState"] = "secured" if secured else "unsecured"
			restored.mines.append(mine)
	var hidden: Variant = raw.get("hiddenMineIds")
	restored.hiddenMineIds = hidden.filter(func(id: Variant) -> bool: return id is String) if hidden is Array else []
	return restored

func _valid_world(value: Variant) -> bool:
	if not _valid_world_header(value) or not value.get("mines") is Array or not value.get("hiddenMineIds", []) is Array:
		return false
	var ids := {}
	for m in value.mines:
		if not _valid_mine_shape(m) or ids.has(m.id):
			return false
		for axis in ["x", "y"]:
			var v: Variant = m.get(axis)
			if not (v is int or v is float) or not is_finite(float(v)) or floor(float(v)) != float(v) or absf(float(v)) > (128 if value.get("size") == World.LARGE_SEEDED_SIZE else 32):
				return false
		ids[m.id] = true
	for id in value.get("hiddenMineIds", []):
		if not id is String or not ids.has(id):
			return false
	return true
