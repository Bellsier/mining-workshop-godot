# Vendored NPC talk core

Copied unmodified from the crown-chime-ai repository (same owner), branch `main`,
commit `2a2893d077047b9e0466f2048d8db95576a45e6b` (after PR #17 merge `9c0c99b`, CC-024 avoid-list marking,
head `406013b`; PR #18 after it changed docs only). Every file below was checked byte for byte against that
commit (git blob ids equal). Against the previous copy (`12a5346`, PR #15) only `npc_talk.gd` changed; the other
files and the fixture are identical. Crown/Chime canon and persona files came in at `12a5346`.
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

`tests/fixtures/npc_talk_v1_cases.json` is the shared host fixture: 24 cases since `12a5346`, unchanged at `2a2893d` (18 up to `2504979`,
plus 6 for Crown and Chime). Crown and Chime are registered by `crown_chime_provider.gd` (`CAMEO_NPC_IDS`) because
their canon and persona files are now present; they are not placed on the map (cameo scope).
`tools/npc_contract_fixture_test.gd` runs it through this game's whole host path.

Contract: `docs/CONTRACT_NPC_TALK.md` in crown-chime-ai. Host side: `scripts/npc/npc_talk_adapter.gd`
and `scripts/npc/crown_chime_provider.gd`.
