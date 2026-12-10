extends RefCounted
## Contract v1 provider backed by the vendored crown-chime-ai NpcTalk (scripts/npc/crown_chime/SOURCE.md).
## The adapter (npc_talk_adapter.gd) talks to this object through request(req, cb) and cancel(id).
##
## - NPCs NpcTalk knows (NPC_IDS) go to NpcTalk. With no model client it answers with its own
##   built-in lines (source "fallback", reason "offline"), without HTTP.
## - Any other NPC (the host-authored frontier guide) is answered at once as offline, so the adapter
##   uses the host's own lines for it.
## - state.crown_chime is read only after a confirmed load (import_state) and written only when a
##   reply reported state_dirty (export_state); NpcTalk keeps unknown NPCs and keys verbatim.
## No game state is reachable from here: replies are words only.

const NPC_IDS := ["ui"]
## Crown and Chime (CC-023, cameo scope): registered only once their profile data is vendored
## (data/canon/<id>.json). Until then a request for them is refused as bad_request like any unknown NPC,
## and an existing save block keeps their entries verbatim (NpcTalk passes unknown NPCs through).
const CAMEO_NPC_IDS := ["crown", "chime"]
## NPCs whose lines the host writes itself: answered as offline so the adapter uses the host's lines.
const HOST_NPC_IDS := ["frontier_guide"]

var talk: NpcTalk


## llm_client: an NpcTalk model client (is_available, chat, cancel_tag), or null for built-in lines only.
func _init(llm_client: Object = null) -> void:
	talk = NpcTalk.new(llm_client)
	for id: String in NPC_IDS:
		talk.add_npc(id, NpcTalk.load_project_profile(id))
	for id: String in CAMEO_NPC_IDS:
		if has_profile(id):
			talk.add_npc(id, NpcTalk.load_project_profile(id))


## Profile data for an NPC is present in this build (canon and persona files).
static func has_profile(npc_id: String) -> bool:
	return FileAccess.file_exists("res://data/canon/%s.json" % npc_id) and FileAccess.file_exists("res://data/persona/%s.json" % npc_id)


func handles(npc_id: String) -> bool:
	return talk.npcs.has(npc_id)


func set_model_client(llm_client: Object) -> void:
	talk.cancel_all()
	talk.client = llm_client


func set_timeout_ms(value: float) -> void:
	talk.timeout_sec = value / 1000.0


func request(req: Dictionary, cb: Callable) -> void:
	var npc := str(req.get("npc_id", ""))
	if not handles(npc):
		var reason := "offline" if npc in HOST_NPC_IDS else "bad_request"
		cb.call(NpcTalk.result(str(req.get("request_id", "")), false, "", "fallback", reason))
		return
	var forwarded := req.duplicate(true)
	forwarded.erase("stream")
	talk.request(forwarded, cb)


## NpcTalk's built-in line for an NPC it voices, or "" for any other.
func fallback_text(req: Dictionary) -> String:
	var npc := str(req.get("npc_id", ""))
	return talk.fallback_line(npc, req) if handles(npc) else ""


func cancel(request_id: String) -> void:
	talk.cancel(request_id)


func import_state(block: Variant) -> Dictionary:
	return talk.import_state(block)


func export_state() -> Variant:
	return talk.export_state()
