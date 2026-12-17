extends SceneTree
const WS := preload("res://scripts/world/world_state.gd")
const VL := preload("res://scripts/village_layout.gd")
const WD := preload("res://scripts/world/world_data.gd")
func _init() -> void:
	var out := {"world": WD.world(), "vdata": VL.V(), "runs": []}
	for s in [42, 1, 7, 2026, 31337, 5]:
		var w: RefCounted = WS.new_game(s)
		var v := {}
		var ok := VL.ensure_sites(w, v)
		var run := {"seed": s, "ok": ok, "base": [w.base.x, w.base.y], "mines": [], "village": v,
			"parts": VL.district_parts(v.district) if v.has("district") else {}, "roads": VL.roads(w, v),
			"workshops": w.workshops, "torches": w.torches}
		for m: Dictionary in w.mines:
			run.mines.append({"id": m.id, "x": m.x, "y": m.y, "res": m.get("resource", m.get("type", "")), "hidden": m.id in w.hidden_ids})
		if s == 42:
			var rows := []
			for ty in range(-12 * 4, 12 * 4):
				var r := ""
				for tx in range(-14 * 4, 14 * 4):
					r += str(w.tile_type(tx, ty))
				rows.append(r)
			run["tiles"] = rows
		out.runs.append(run)
	print("PROBE ", JSON.stringify(out).length())
	var g := FileAccess.open(OS.get_environment("PROBE_OUT"), FileAccess.WRITE)
	g.store_string(JSON.stringify(out))
	g.close()
	print("PROBE DONE")
	quit()
