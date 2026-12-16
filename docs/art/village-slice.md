# Start village slice

Branch `claude/village-slice` = landscape lab `2c72ecc` + HUD trial `c2071ab` + the designer's approved-design
candidates (`art/lab/village-slice`). A playable candidate only: not merged, and nothing changes without the option.

Open: web `?slice=1`, desktop `-- --slice=1`. Defaults: render B, camera 72, plan B mid, person `hero`, HUD trial on.
Any option of the graphics lab given explicitly wins (`grove=low`, `char=artisan`, `hud=off`, `world=1024`, `panel=on`).

## Pictures

`slice-manifest.json` is read over the round 2 environment (`ArtManifest.load_slice`). Each entry is checked alone; a
wrong one is refused, listed in `summary().errors`, and what was there before is shown.

| Part | Rule | Without it |
| --- | --- | --- |
| `base`, `house` | 128x116, 144x116 px | round 2 workshop, the game's painted house |
| `ore:iron:secured`, `ore:coal:secured`, `ore:crystal:*` | 48x40 px | the game's painted vein |
| `hero.idle` | 192x896, feet at (96, 208) | first column of `hero.walk` |
| `hero.walk` | 960x896, idle + 4 steps, rows down / left / right / up | the temporary artisan walks, with a notice; a standing picture is never slid along |
| `layers` | a round 2 asset or ground id, same size | the round 2 picture |
| `props` | at most 128x128 px, bottom centre, no collision | left out near a vein, road, plaza or door (`props_skipped`) |

Roads and the plaza are the game's own (`VillageLayout.roads`), filled with the designer's yard dirt. The garden has no
picture yet: a thin tint and its edge. The appraiser and museum sites, the notice board and the inside of the
house still have the game's plain shapes; `places` in the manifest takes their pictures at exact sizes. What is
needed, in order: [village-slice-assets.md](village-slice-assets.md).

## Kept as it was

Coordinates, obstacles, interaction, economy and save format. The only collision added is plan B's trees, as in the
landscape lab, with the same reach check. The slice never saves.

## Checks

`tools/village_slice_test.gd`, `tests/web-save/village-slice.cjs` (Chromium, desktop and phone),
`tools/village_slice_capture.gd` (pictures).
