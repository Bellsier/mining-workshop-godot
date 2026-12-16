# Start village: pictures still needed

For `?slice=1` only (branch `claude/village-slice`). Already in: workshop, house, hero (idle and walk), ground and
roads, trees, iron / coal / crystal veins, four props. Everything below still shows the game's plain shape and changes
as soon as its file is listed in `slice-manifest.json`; without a file nothing changes.

## Rules for every file

- PNG, RGBA, 2 px per logical px, the exact size below. One object per file, no cast shadow on a separate ground, no text.
- Bottom centre of the canvas is the ground point, unless the table says "area". Transparent margin is fine.
- Same light, outline and palette as the approved workshop and house (red roof workshop, green roof house).
- The person is about 48 px tall on this scale; a door reads at 30 px or more.
- Pictures only. Walls, doors, coordinates, what E does, economy and save stay the game's.
- Keep the untouched original, the tool or source, the prompt and the licence of each picture with the package
  (`originals/`, `prompts.md`); the game copy stays byte for byte with its SHA-256 in `SOURCE-SHA256SUMS`.

## A. Seen at once, nothing to unlock

| Manifest key | Size (px) | Notes |
| --- | --- | --- |
| `places.appraiser:0` | 96x96 | ruin; object at most 88 wide, the road passes on the right |
| `places.museum:0` | 128x112 | ruin; object at most 120 wide |
| `places.board` | 48x56 | notice board on the plaza, the person walks in front and behind |
| `places.garden` | 320x216, area | soft-edged lawn or beds, no standing fence (it has no wall); decorations go on a 4x3 grid |
| `places.room` | 616x532, area | floor and walls in one: side walls 20, back wall 96, bottom wall 20; door gap 78 wide, centred at the bottom |
| `places.rug` | 192x96, area | |
| `places.bed` `shelf` `table` | 104x176, 128x112, 96x64 | walls around them (px): 97x160, 123x49, 87x38 at the bottom |
| `places.stool` `stove` `chest` `plant` | 32x36, 72x104, 72x56, 40x60 | walls: 26x15, 61x38, 69x32, 26x15 |
| `places.torch` | 24x48 | set down with the 횃불 button; the game adds the light |
| `sprites.ore:undiscovered` | 48x40 | mossy rock, no ore colour; the game writes "?" over it |

## B. Within the first walk

| Manifest key | Size (px) | Notes |
| --- | --- | --- |
| `places.appraiser:1`, `:2` | 96x96 | cleared site with a frame (100 G), restored building (400 G and goods) |
| `sprites.prop:oldShaftEntrance` `prop:timberSupport` `prop:mineCart` | 60x52, 32x44, 40x32 | old mine |
| `sprites.prop:exposedVein` `prop:crystal` `prop:diggingMarks` `prop:clearing` | 32x24, 28x36, 32x20, 68x32 | the last two lie flat |
| `sprites.ore:mana:*`, `ore:rareMetal:*` | 48x40 | `discovered` and `secured`, the pair alike outside the flag |

Sizes of `prop:*` are today's drawing; up to 128x128 is accepted. `sprites` entries need `"texel_scale": 2`. Their
bottom edge is 2 logical px (props) or 6 (veins) below the ground point.

## C. Later

`places.museum:1`, `:2` (128x112). `places.decor:` flowerPot 32x40, bench 56x36, lantern 28x44, shrub 40x40,
oreStatue 36x56, crystalFountain 60x60, goldenPick 40x60. Hired workers and craft huts appear only after hiring or
building; they have no place for a picture yet.

## Before a picture goes in

1. Loader: `summary().errors` is empty; a wrong size is refused alone and the plain shape stays.
2. `tools/village_slice_test.gd`: walls and every answer to E are the same with and without pictures.
3. Screens at 960x540 and 568x320: in front, behind, at the door; name and buttons readable.
4. CI green, then the local preview. No merge and no public deploy.

Example: `"places": {"board": {"file": "board.png"}}`
