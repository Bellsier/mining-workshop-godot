# Astra 57 redraw — review copy

Branch `claude/astra-p0-review`, cut from `claude/astra-art-wiring` at bbbab9c. The only art change is the PNGs in `art/lab/astra18/`.

## What changed
- The PNGs are graphics-1's package from `workshop-astra-art-production/assets`.
- The catalog is identical: same keys, files and texel scales, and `override: []`.
- Every picture keeps its pixel size.
- The package includes the later fixes to `ore-mana-secured`, `ore-rareMetal-secured` and `npc-smith`.
- Loader, slots, saves and collisions are unchanged.

## Checks
These local tests pass:
- astra_art_priority (126 checks)
- astra18
- village_slice
- art_slots
- gfx_lab
- main_integration (78 checks)

`tools/astra_review_capture.gd` takes the screens:
- It uses a real window and a temporary APPDATA.
- `--light_test=day|night` sets the lighting.
- `--world=1024` is needed for the frontier stops.

The results are in `screens-astra-p0/astra57-<size>-1|2.jpg`. Each sheet shows day and night side by side at 960x540 and 568x320. The scenes are:
- the workshop
- the plaza, with the residents and the board
- the garden
- the house, outside and inside
- the appraiser at stages 0, 1 and 2
- the museum at stages 0, 1 and 2
- the mana and rare-metal veins
- the six frontier stops (1024 world)

## Limits seen
None of these comes from the new pictures:
- Facility stages were set directly in memory for the shots. The real restore flow was not played.
- At 568x320 the camera keeps a restored appraiser or museum near the top edge, so the name can be cut off (designer note).
- At 568x320 the HUD covers parts of the scene (designer notes). These are HUD layout problems, not art problems:
  - In the house, the guide HUD covers the middle of the bed.
  - Near the garden, the Q next-decor hint overlaps the E garden prompt.
- The frontier ground falls outside the 57 slots:
  - The frost stop's ground is the plain painted green.
  - The starlight zone shows square steps in tone.
  - Graphics-1 has separate ground candidates for both zones. They are not applied here.
- Night (`light_test=night`, darkness 0.34) is only a mild tint.
- Interaction borders, designer check. The reference is seed 42 at 09:12, with the merchant at (6, -3.8). Both results match the earlier build:
  - At (-19, +10) logical px from the merchant, E picks `villager:merchant`.
  - At (+19, +10) logical px from the merchant, E picks `garden:8`.
