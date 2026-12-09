# Vendored NPC talk core

Copied unmodified from the crown-chime-ai repository (same owner), branch `main`,
commit `2504979` (PR #14, CC-021 and its follow-up `4e9463b`). Against the first copy (`feature/npc-link-stable`
`29c6666`) only `npc_talk.gd` and `fallback_dialogue.json` changed; the other files are identical.
The save block (`export_state`) format and Contract v1 are unchanged. Do not edit these files here: change them in
crown-chime-ai and copy them again at a new commit.

| Here | There |
|---|---|
| `scripts/npc/crown_chime/npc_talk.gd` | `scripts/core/npc_talk.gd` |
| `scripts/npc/crown_chime/persona.gd` | `scripts/core/persona.gd` |
| `scripts/npc/crown_chime/relationship.gd` | `scripts/core/relationship.gd` |
| `scripts/npc/crown_chime/memory_store.gd` | `scripts/core/memory_store.gd` |
| `scripts/npc/crown_chime/inner_state.gd` | `scripts/core/inner_state.gd` |
| `data/canon/ui.json` | `data/canon/ui.json` |
| `data/persona/ui.json` | `data/persona/ui.json` |
| `data/world/fallback_dialogue.json` | `data/world/fallback_dialogue.json` |
| `data/world/localization.json` | `data/world/localization.json` |

The data files keep their original `res://data/...` paths because `NpcTalk.load_project_profile`
and `Persona.load_profile` read them there. These files reference no autoload of crown-chime-ai.
The model client (`scripts/autoload/llm_client.gd` there) is not copied: it needs that project's
SaveManager and server settings. Without it NpcTalk answers with its built-in lines.

`tests/fixtures/npc_talk_v1_cases.json` is the shared host fixture; it is identical at `82ffc1d`, `8a579b3` and `2504979`.
`tools/npc_contract_fixture_test.gd` runs it through this game's whole host path.

Contract: `docs/CONTRACT_NPC_TALK.md` in crown-chime-ai. Host side: `scripts/npc/npc_talk_adapter.gd`
and `scripts/npc/crown_chime_provider.gd`.
