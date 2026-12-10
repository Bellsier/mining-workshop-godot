# Vendored NPC talk core

Copied unmodified from the crown-chime-ai repository (same owner), branch `main`,
commit `12a5346abcd0101ded0f682b5b9acc914589f568` (PR #15, CC-023 Crown/Chime profiles, head `7cf8694`).
Every file below was checked byte for byte against that commit (git blob ids equal). Against the previous copy
(`2504979`, PR #14) `npc_talk.gd`, `fallback_dialogue.json`, `localization.json` and the fixture changed, and the
Crown/Chime canon and persona files are new; the other files are identical.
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
| `data/canon/crown.json` | `data/canon/crown.json` |
| `data/canon/chime.json` | `data/canon/chime.json` |
| `data/persona/ui.json` | `data/persona/ui.json` |
| `data/persona/crown.json` | `data/persona/crown.json` |
| `data/persona/chime.json` | `data/persona/chime.json` |
| `data/world/fallback_dialogue.json` | `data/world/fallback_dialogue.json` |
| `data/world/localization.json` | `data/world/localization.json` |

The data files keep their original `res://data/...` paths because `NpcTalk.load_project_profile`
and `Persona.load_profile` read them there. These files reference no autoload of crown-chime-ai.
The model client (`scripts/autoload/llm_client.gd` there) is not copied: it needs that project's
SaveManager and server settings. Without it NpcTalk answers with its built-in lines.

`tests/fixtures/npc_talk_v1_cases.json` is the shared host fixture: 24 cases at `12a5346` (18 up to `2504979`,
plus 6 for Crown and Chime). Crown and Chime are registered by `crown_chime_provider.gd` (`CAMEO_NPC_IDS`) because
their canon and persona files are now present; they are not placed on the map (cameo scope).
`tools/npc_contract_fixture_test.gd` runs it through this game's whole host path.

Contract: `docs/CONTRACT_NPC_TALK.md` in crown-chime-ai. Host side: `scripts/npc/npc_talk_adapter.gd`
and `scripts/npc/crown_chime_provider.gd`.
