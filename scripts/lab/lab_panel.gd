extends CanvasLayer
## GRAPHICS LAB info panel (bottom centre, small): settings, FPS and texture memory; F2 zoom, F3 filter, F4 light,
## F5 hide, F6 person size, F7 person (artisan / protagonist sheet), F8 workshop picture, F9 yard; and the browser QA hook window.__trial_lab(). Only created in the lab (gfx_lab.gd setup_world).

const GfxLabScript := preload("res://scripts/lab/gfx_lab.gd")
var map: Node2D
var _label: Label
## The slice's one-line notice: a candidate, nothing saved, and whose walk is shown.
var _note: Label
var _at := 0.0
var _hook: JavaScriptObject

func _ready() -> void:
	layer = 30
	_label = Label.new()
	_label.add_theme_font_override("font", preload("res://fonts/Galmuri9.ttf"))
	_label.add_theme_font_size_override("font_size", 8)
	_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	_label.add_theme_constant_override("outline_size", 3)
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Bottom centre, between the place line (left) and the action button (right); "?panel=off" hides it.
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_label.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_label.offset_bottom = -44 if preload("res://scripts/lab/hud_lab.gd").active() else -2
	_label.modulate.a = 0.85
	_label.visible = str(GfxLabScript._options.get("panel", "on")) != "off"
	add_child(_label)
	if GfxLabScript.slice():
		_note = _label.duplicate()
		_note.visible = true
		_note.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
		_note.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		_note.grow_horizontal = Control.GROW_DIRECTION_END
		_note.grow_vertical = Control.GROW_DIRECTION_BEGIN
		_note.offset_left = 6 if not DisplayServer.is_touchscreen_available() else 104
		_note.offset_bottom = -2
		add_child(_note)
	_apply_light()
	if OS.has_feature("web"):
		_hook = JavaScriptBridge.create_callback(_qa_hook)
		JavaScriptBridge.get_interface("window").__trial_lab = _hook

func _process(delta: float) -> void:
	_at -= delta
	if _at > 0.0:
		return
	_at = 0.5
	if _note != null:
		var walk: String = preload("res://scripts/lab/art_manifest.gd").hero_walk()
		_note.text = "시작 마을 후보 · 저장 안 함" + ("\n걷는 그림: 임시 장인(새 걷기 준비 중)" if GfxLabScript.char_mode == "hero" and walk != "hero" else "")
	if not _label.visible:
		return
	var r: Dictionary = GfxLabScript.report(map)
	var art := "현재 그림(임시)"
	if r.manifest.get("loaded", false):
		var path := str(r.manifest.path)
		art = "환경 에셋 2차(실험·임시)" if path.contains("workshop-forest-r2") else "인계 에셋 1차(실험·임시)" if path.contains("workshop-forest") else "manifest 그림"
	var person: String = {"artisan": "임시 장인(비교용·주인공 아님)", "hero": "주인공 시안", "player": "기존 주인공 시트"}.get(r.char, "")
	var g: Dictionary = r.grove
	var land := "조경 A(풀밭 충돌 없음)" if r.land == "A" else "조경 B %s · 나무 %d그루%s" % [
		{"low": "낮음", "mid": "중간", "high": "높음"}.get(r.grove_density, ""), int(g.get("trees", 0)),
		"" if g.get("status", "") in ["ok", "A"] else " · " + {"trimmed": "도달 위해 일부 제외", "off": "도달 실패로 꺼짐"}.get(str(g.get("status", "")), "")]
	var bases := {"slot": "128×116", "large": "152×138 후보", "blueprint": "새 공방 시안(비교)"}
	_label.text = "조경 실험판 · %s · 저장 안 함 · 시드 %d %s\n%s · %s %spx (그림 %d·카메라 ×%.2f) · 공방 %s · 마당 %s · %s · 조명 %s\nF10 %s · FPS %d · 텍스처 %.1fMB · draw %d" % [
		art, r.seed, "1024 월드 중심" if r.world == "1024" else "기본 월드", r.gfx, person, r.person_screen_px, r.size_px,
		r.camera_zoom, bases.get(r.base, r.base), "둥근" if r.yard == "round" else "사각", r.filter, "켬" if r.light else "끔",
		land, r.fps, r.texture_mb, int(r.draw_calls)]

func _unhandled_key_input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	match event.physical_keycode:
		KEY_F2:
			GfxLabScript.zoom_px = GfxLabScript.ZOOMS[(GfxLabScript.ZOOMS.find(GfxLabScript.zoom_px) + 1) % GfxLabScript.ZOOMS.size()]
			GfxLabScript.apply_camera(map.player)
		KEY_F6:
			GfxLabScript.size_px = GfxLabScript.SIZES[(GfxLabScript.SIZES.find(GfxLabScript.size_px) + 1) % GfxLabScript.SIZES.size()]
			GfxLabScript.apply_size(map.player)
		KEY_F3:
			GfxLabScript.filter = "linear" if GfxLabScript.filter == "nearest" else "nearest"
			GfxLabScript.apply_filter(get_window())
		KEY_F4:
			GfxLabScript.light = not GfxLabScript.light
			_apply_light()
		KEY_F5:
			_label.visible = not _label.visible
		KEY_F7:
			var people: Array = ["artisan", "player"]
			if preload("res://scripts/lab/art_manifest.gd").has_hero():
				people.append("hero")
			GfxLabScript.char_mode = people[(people.find(GfxLabScript.char_mode) + 1) % people.size()]
			GfxLabScript.dress_player(map.player)
		KEY_F8:
			var bases: Array = GfxLabScript.BASES
			GfxLabScript.base_mode = bases[(bases.find(GfxLabScript.base_mode) + 1) % bases.size()]
			GfxLabScript.apply_base(map)
		KEY_F9:
			GfxLabScript.yard_mode = "square" if GfxLabScript.yard_mode == "round" else "round"
			GfxLabScript.rebuild_art(map)
		KEY_F10:
			GfxLabScript.cycle_land(map)
		_:
			return
	_at = 0.0
	get_viewport().set_input_as_handled()

func _apply_light() -> void:
	for node in map.get_tree().current_scene.find_children("*", "", true, false):
		var script: Script = node.get_script()
		if script != null and script.resource_path.ends_with("world_light.gd"):
			(node as CanvasItem).visible = GfxLabScript.light

## Browser QA aid: window.__trial_lab() answers in window.__trial_lab_out (JSON). It only reports.
func _qa_hook(args: Array) -> void:
	# window.__trial_lab("land") cycles the landscape (as F10) before reporting.
	if args.size() > 0 and str(args[0]) == "land":
		GfxLabScript.cycle_land(map)
	JavaScriptBridge.get_interface("window").__trial_lab_out = JSON.stringify(GfxLabScript.report(map))

