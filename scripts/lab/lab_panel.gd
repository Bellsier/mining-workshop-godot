extends CanvasLayer
## GRAPHICS LAB info panel (top centre, small): settings, FPS and texture memory; F2 zoom, F3 filter, F4 light,
## F5 hide; and the browser QA hook window.__trial_lab(). Only created in the lab (gfx_lab.gd setup_world).

const GfxLabScript := preload("res://scripts/lab/gfx_lab.gd")
var map: Node2D
var _label: Label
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
	_label.offset_bottom = -2
	_label.modulate.a = 0.85
	_label.visible = str(GfxLabScript._options.get("panel", "on")) != "off"
	add_child(_label)
	_apply_light()
	if OS.has_feature("web"):
		_hook = JavaScriptBridge.create_callback(_qa_hook)
		JavaScriptBridge.get_interface("window").__trial_lab = _hook

func _process(delta: float) -> void:
	_at -= delta
	if _at > 0.0:
		return
	_at = 0.5
	var r: Dictionary = GfxLabScript.report(map)
	var art := "현재 그림(임시)"
	if r.manifest.get("loaded", false):
		art = "인계 에셋(실험·임시)" if str(r.manifest.path).contains("workshop-forest") else "manifest 그림"
	_label.text = "그래픽 실험판 · %s · 저장 안 함\n%s · 인물 %spx (그림 %d·카메라 ×%.2f) · %s · 조명 %s · FPS %d · 텍스처 %.1fMB" % [
		art, r.gfx, r.person_screen_px, r.size_px, r.camera_zoom, r.filter, "켬" if r.light else "끔", r.fps, r.texture_mb]

func _unhandled_key_input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	match event.physical_keycode:
		KEY_F2:
			GfxLabScript.zoom_px = GfxLabScript.ZOOMS[(GfxLabScript.ZOOMS.find(GfxLabScript.zoom_px) + 1) % GfxLabScript.ZOOMS.size()]
			GfxLabScript.apply_camera(map.player)
		KEY_F6:
			GfxLabScript.size_px = GfxLabScript.ZOOMS[(GfxLabScript.ZOOMS.find(GfxLabScript.size_px) + 1) % GfxLabScript.ZOOMS.size()]
			GfxLabScript.apply_size(map.player)
		KEY_F3:
			GfxLabScript.filter = "linear" if GfxLabScript.filter == "nearest" else "nearest"
			GfxLabScript.apply_filter(get_window())
		KEY_F4:
			GfxLabScript.light = not GfxLabScript.light
			_apply_light()
		KEY_F5:
			_label.visible = not _label.visible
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
func _qa_hook(_args: Array) -> void:
	JavaScriptBridge.get_interface("window").__trial_lab_out = JSON.stringify(GfxLabScript.report(map))

