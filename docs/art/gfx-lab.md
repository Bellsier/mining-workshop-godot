# 그래픽 실험판 (claude/graphics-play-lab)

실제 게임의 공방과 바로 옆 숲에서, 그래픽 담당의 인계 에셋으로 해상도·인물 크기·필터·조명을 비교하는 **실험 빌드**입니다.
기준은 `integration/full-game-5-9` 6ba64be입니다. 최종 그림이 아니며, 이 브랜치는 main이나 integration에 병합하지 않습니다.

## 여는 법

| 어디서 | 주소 / 인자 |
| --- | --- |
| 웹 | `/?lab=1` + 옵션 (`&gfx=B&zoom=72&size=48`) |
| 데스크톱 | `godot --path . -- --gfx-lab --gfx=B --zoom=72 --size=48` |

| 옵션 | 값 | 뜻 |
| --- | --- | --- |
| `gfx` | `A` `B` `C` (기본 B) | 렌더 해상도. A는 480×270으로 그린 뒤 확대합니다(현재 게임). B와 C는 창 해상도로 그리고, 칠한 바닥을 논리 1px당 2~3텍셀로 씁니다. |
| `zoom` | `48` `72` `96` (기본 48) | **카메라 확대**: 960×540에서 24px 인물이 48/72/96px로 보입니다(카메라 1, 1.5, 2배). 세계 전체가 커져서 보이는 범위가 줄어듭니다. |
| `size` | `48` `72` `96` (기본 48) | **그림 크기**: 카메라 1일 때 인계 장인의 그림 높이(논리 24/36/48px)입니다. 그림만 바뀌고 발점, 발 충돌 상자, 시야는 그대로입니다. |
| `filter` | `nearest` `linear` | 월드 텍스처 필터. 장인은 192px 그림을 2~8배 줄여 그리므로 항상 linear+mipmap입니다. |
| `light` | `on` `off` | 조명층(어둠, 등불, 빛). |
| `art` | `on` `off` | 인계 에셋 사용 여부. off이면 현재 그림으로 비교합니다. |

화면의 인물 높이는 `size × zoom / 48` px입니다. 예를 들어 `zoom=72 size=48`과 `zoom=48 size=72`는 둘 다 72px이지만, 앞의 것은 세계도 커지고 뒤의 것은 인물만 커집니다.

실험판 안의 단축키는 다음과 같습니다.

| 키 | 동작 |
| --- | --- |
| F2 | zoom 순환 |
| F6 | size 순환 |
| F3 | 필터 전환 |
| F4 | 조명 전환 |
| F5 | 정보 패널 숨김 |

웹 QA용으로 `window.__trial_lab()`을 부르면 결과가 `window.__trial_lab_out`에 JSON으로 들어갑니다.

## 바뀌지 않는 것 (자동 시험으로 확인)

다음 값은 실험판 밖과 같습니다.
- 월드의 논리 크기와 좌표
- 장애물 상자 수와 위치, 건물 그림 영역과 발선(가림 판정)
- 이동 속도, 발 충돌 상자 10×6
- 상호작용 지점, 건물 비율, 스프라이트 접지점(ANCHOR)

**저장하지 않습니다.**
- workshop의 `persistence_enabled`가 꺼져서 저장 파일, 브라우저 저장소(IndexedDB, localStorage), 모델 설정 중 어느 것도 읽거나 쓰지 않습니다.
- 실험판 세계는 메모리에서 만듭니다(시드 42, 굴 개통 상태). 이 상태여야 공방 옆 숲과 바위가 나옵니다.
- 실험판 세계는 저장되지 않습니다. saveVersion 1, slot:main, slot:preview-1024는 건드리지 않습니다.
- NPC 실모델은 꺼져 있습니다.

걸을 수 있는 구역은 기지에서 좌우 ±16칸, 위아래 ±10칸입니다. 그 밖으로는 실험판 전용 벽(LabWalls)이 막습니다.

## 인계 에셋 연결 (art/lab/workshop-forest)

원본 폴더 `workshop-forest-assets-spike`는 읽기만 했습니다. 적용에 필요한 파일만 복사했습니다.
- 복사한 파일: manifest.json, handoff.md, props 10장, terrain 17장, artisan-atlas.png
- 복사 후 SHA256이 원본과 같은지 확인했습니다(`SOURCE-SHA256SUMS`).
- manifest는 고치지 않고 그대로 읽습니다(`art_manifest.gd` `_load_handoff`).

| 인계 id | 연결 | 규칙 |
| --- | --- | --- |
| `base` 128×116 | 기존 `base` 슬롯, 논리 64×58 | 피벗이 아래 가운데이고 ground offset (0,4)가 기존 ANCHOR.base 4와 같아야 받습니다. 충돌과 상호작용은 기존 그대로입니다. |
| `rock` 32×24 | `prop:rock` | 피벗과 offset (0,2)가 ANCHOR.prop와 같습니다. |
| `tree-trunk` 36×54 | `prop:bigTree`, `prop:sparseTree` | 발점 Y 정렬은 기존 나무 그대로이고, 충돌은 기존 나무 상자입니다. |
| `tree-canopy` 84×79 | 실험판 전용 덮개층 `LabCanopy` | 줄기와 같은 접지점에 피벗(42,104)으로 그립니다. 서 있는 모든 것 위에 그리고, 인물 그림과 겹치면 40%로 흐려집니다. |
| `shadow-wide/small/foot` | `LabGround`의 그림자층, 플레이어 `LabShadow` | 공방, 줄기, 바위, 장인의 접지점 아래에 놓습니다. |
| `grass` `dirt` `path-*` 128×128 | `LabGround`, 논리 64×64 월드 셀 | 칠한 16px 바닥 위에 그립니다(아래 참고). |
| 장인 atlas 960×896 | 플레이어 SpriteFrames | 열 0은 idle, 열 1~4는 walk 반복입니다. 행은 아래·왼쪽·오른쪽·위, 8fps, 피벗 (96,208)을 발에 맞춥니다. |
| `workbench` `ore-crate` `timber` | **배치 안 함** | 기존 슬롯이 없고, 새 충돌을 만들지 않기 위해서입니다. |

**바닥 셀**
- 실험 구역의 각 64×64 셀 가운데 16개 타일이 모두 풀이나 길인 셀만 바꿉니다.
- 기지에서 1.2칸 안과 마을 광장 안은 흙입니다.
- 길이 5타일 이상이거나 마을 길 위에 있는 셀은 풀 위에 길 겹침을 그립니다. 이름은 이웃 길·흙 방향으로 정합니다(예: `path-nesw`).
- 나머지 셀은 풀입니다.
- 바위, 가장자리, 굴, 산 너머 셀은 기존 칠한 바닥을 그대로 씁니다.
- 마을 길과 광장은 실험판에서 셀로 대체하므로, 칠한 선과 원은 그리지 않습니다(`world_objects.lab_ground`).
- 충돌은 아래의 기존 바닥 층에 있고 바뀌지 않습니다.

## 다른 manifest 형식 (향후 에셋용)

`res://art/lab/manifest.json`(또는 데스크톱 `--lab-manifest=<path>`)이 있으면 그 파일을 먼저 읽습니다. 형식은 `format: "mining-workshop-art-manifest", version 1`입니다.

| 항목 | 규칙 |
| --- | --- |
| `temporary` (bool) | 필수입니다. |
| `sprites."<slot>"` | `{file, texel_scale 1-4}` |
| 슬롯 키 | `base`(논리 64×58 정확히), `prop:*`(최대 64×64), `ore:*`(최대 32×32), `npc:*`(최대 32×32), `stop:*`(최대 48×48) |
| `ground."ground"` / `ground."ground__<zone>"` | 논리 64×96 |
| `characters.player` / `characters."npc:<id>"` | 4열 시트 |
| 파일 | manifest 옆의 .png만 받습니다. `..`나 절대 경로는 받지 않습니다. 크기는 texel_scale로 나누어떨어져야 합니다. |

잘못된 항목은 빼고 `summary().errors`에 적습니다. 지도는 깨지지 않습니다.

## #19 슬롯과 B 렌더러 호환성

**통합본 기준 문제**
- #19 슬롯 그림은 그림 픽셀 크기 그대로 그려졌습니다. 그래서 B용 2배 그림을 넣으면 두 배로 커졌습니다.
- 바닥 슬롯은 정확히 64×96만 받았습니다.

**실험판에서 고친 것**
- `world_sprites.gd`: `Sprites.draw`와 `logical_size`가 그림 크기를 texel_scale로 나눈 논리 크기로 그립니다. `@2x/@3x/@4x` 파일 이름이나 manifest의 texel_scale을 씁니다.
- `world_tiles.gd`: 바닥 슬롯은 64×96과 density 배수 크기를 받습니다.
- 실험판 밖(density 1, 배율 1)의 그림 결과는 같습니다. 전체 회귀 시험이 이를 확인합니다.

## 바뀐 파일

| 파일 | 이유 |
| --- | --- |
| `scripts/lab/gfx_lab.gd` (새 파일) | 옵션, 렌더 모드, 카메라와 그림 크기, 벽, 층 연결, 보고 |
| `scripts/lab/lab_panel.gd` (새 파일) | 정보 패널, F키, 웹 QA hook |
| `scripts/lab/art_manifest.gd` (새 파일) | manifest 두 형식 읽기와 검사 |
| `scripts/lab/lab_ground.gd` (새 파일) | 64px 셀 바닥, 길 겹침, 그림자 |
| `scripts/lab/lab_canopy.gd` (새 파일) | 수관 덮개층과 흐림 |
| `scripts/game.gd` | 실험판에서 창 설정, manifest 읽기, 저장 끄기, 실험판 세계 |
| `scripts/world/world_map.gd` | 바닥 density, 실험판 연결, Sprites.draw 사용 |
| `scripts/world/world_sprites.gd` | texel_scale 인식(B 호환) |
| `scripts/world/world_tiles.gd` | density 인식 바닥 타일셋 |
| `scripts/world/world_objects.gd` | `Sprites.draw` 사용, `lab_ground` 시 마을 길·광장을 칠하지 않음 |
| `scripts/world/world_sway.gd` | `Sprites.draw` 사용 |
| `export_presets.cfg` | 인계 manifest.json을 내보내기에 포함 |
| `art/lab/workshop-forest/**` | 인계 에셋 사본(읽기 전용 원본에서 복사) |
| `tools/gfx_lab_test.gd` | 헤드리스 자동 시험(GFX LAB PASS) |
| `tools/gfx_lab_capture.gd` | 실제 창 캡처와 FPS/메모리 측정 |
| `tests/web-save/gfx-lab.cjs` | Chromium 실험판 시험(GFX LAB WEB PASS) |
| `.github/workflows/*.yml` | 위 두 시험 추가, 이 브랜치 실행 |

## 알려진 한계

**미술 결함**: 인계서에 적힌 것이며 차단 사유가 아닙니다.
- 문 위치가 오른쪽으로 치우쳐 있습니다.
- 길이 격자처럼 반복되어 보입니다.
- 옆 걷기에서 무릎이 과장되어 있습니다.
- 반전 프레임은 조명 방향도 함께 반전됩니다.

**엔진 쪽 한계**
- 칠한 16px 길은 가는 선이라서 64px 셀로 바꾸면 길이 넓고 각지게 보입니다.
- 실험 구역의 가장자리와 산·굴 셀은 기존 칠한 바닥이라 경계가 보입니다.
- 풀 덤불, 광산 소품, 감정소 폐허, 마을 건물과 NPC는 기존(임시) 그림입니다.
- sparseTree도 같은 줄기와 수관을 씁니다(별도 그림이 없습니다).
- 건물 가림 판정과 이름 흐림은 기존 16×24 인물 상자를 씁니다. 인물이 더 큰 size 72/96에서는 머리 쪽 가림이 덜 정확할 수 있습니다.
