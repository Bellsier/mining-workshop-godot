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
- HUD notes from the designer, all fixed in 3714eb0 (see below):
  - At 568x320 a restored appraiser or museum sits near the top edge and its name was cut off.
  - In the house, the next-step card covered the middle of the bed.
  - Near the garden, the Q next-decor button covered the E garden prompt.
- Frost and starlight ground: fixed in a07a1dc (see below).
- Night (`light_test=night`, darkness 0.34) is only a mild tint.
- Interaction borders, designer check. The reference is seed 42 at 09:12, with the merchant at (6, -3.8). Both results match the earlier build:
  - At (-19, +10) logical px from the merchant, E picks `villager:merchant`.
  - At (+19, +10) logical px from the merchant, E picks `garden:8`.

## Follow-up: ground and HUD (a07a1dc, 3714eb0)
Ground (a07a1dc):
- The reviewed `ground__frost` / `ground__starlight` (128x192, 2 texels per logical px) are in the Astra catalog's new
  `ground` section. They follow the same rule as its sprites and places: they fill a slot only where no earlier
  picture exists, unless `override` lists them.
- Outside the slice nothing changes, and the other zones stay painted.
- Before and after: `screens-astra-p0/ground-frost-starlight-before-after.jpg`.

HUD (3714eb0):
- The garden button now sits above the E key hint line (-90..-60, was -74..-44), and the cost line moves above it.
  `hud_action_test` checks the two never overlap at 568x320, 740x360 and 960x540, and fails on the old layout.
- In the slice, the next-step card waits outside the house. The room fills the 480x270 view at both window sizes,
  so the card covered the bed at 960x540 too. It refreshes on every scene change. `village_slice_test` checks that
  the card is hidden inside and back outside.
- In the Astra view, a building name the top edge would cut is left out whole.

Restore flow: `tools/astra_restore_flow.gd` runs in a real window at 960x540 and 568x320.
- It walks to the appraiser and to the museum with the arrow keys and presses E twice at each, clear then rebuild.
  16 checks pass.
- The cost of each step is put in the stock first. Earning it is not played.
- Screens: `screens-astra-p0/restore-flow-568.jpg`.

Merchant border: no change. It is the earlier behaviour, and no mismatch between the selection and the dialogue
was seen.

## Checks on 3714eb0
- Local full regression: 56/56, save_performance included.
- Save performance re-measured three times in isolated folders: 651, 441 and 434 ms against the 500 ms budget.
  The first, cold run went over.
- CI: World migration QA and Godot migration QA both pass.
- Web build 3714eb0 (SHA256SUMS and build-info checked), at http://127.0.0.1:8741/:
  - Runs: `?astra=1` day and night, and `&world=1024`, at 960x540 (keyboard) and 568x320 (touch phone emulation).
  - No page errors.
  - Frame rate: 54.0-60.3 fps. The 1024 world measured about 54 fps.
  - Keyboard: D walked the person from the workshop door to the iron vein.
  - Touch: a tap on the action button opened the workshop.

## Four more zones (moss, mist, canyon, volcano)
- `ground__moss`, `ground__mist`, `ground__canyon` and `ground__volcano` (128x192 @2) are now in the catalog's
  `ground` section. They come from `workshop-main-art-review/ground`, which graphics-1 made and the designer
  reviewed in 48 render pairs. All six frontier zones now have a ground picture, and the main meadow stays painted.
- Before and after: `screens-astra-p0/ground-four-zones-before-after.jpg`.
- `astra_art_priority_test` checks all six zones: 140 checks pass.
- Left for later, as the designer advised: the diagonal repeat in the moss ground, the horizontal bands in the mist
  ground, and the angular ore in the volcano and starlight zones.
