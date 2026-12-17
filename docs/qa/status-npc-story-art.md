# NPC·스토리·그래픽·음악 현황 점검 (읽기 전용)

2026-12-18 · 디렉터 요청(사용자 요청 전달). 새 콘텐츠 구현, 세계관 변경, 가격 조정, 병합, 배포 없음. 새 시험은 돌리지 않았다(아래 기존 결과 인용).

## 기준 ref

| 무엇 | ref | 비고 |
|---|---|---|
| 최신 통합 코드 | `claude/tech-tree-trial` **7b507f7** | `claude/workshop-hardening` e9cac6d → `integration/full-game-5-9` 6ba64be 위 |
| 설계 | `docs/BLUEPRINT_V3.md` 17장, 23.4~23.4.8, 23.9, B.4, B.5 | 같은 커밋 |
| 이전 점검 | `docs/qa/life-story-gap-list.md` (a1ddf44, 9492acb 기준) | 이번 결과와 겹치는 항목은 그대로 유효 |
| NPC 코어 | `scripts/npc/crown_chime/*` = crown-chime-ai `2a2893d` 복사본 (e19b58f) | 이 저장소에서 수정 금지 |
| 그래픽 시범 (통합 안 됨) | gfx-lab 622e8ac, env-lab a32850e, landscape-lab 2c72ecc, hud-lab c2071ab, village-slice d845485/a99ad03, `design/foundation-hud-readability` df3bddd (Codex, 12-04) | 모두 7b507f7의 조상이 아님 |

기존 시험 결과(7b507f7): 로컬 회귀 51/51 — expedition_test, expedition_polish_test, frontier_story_play_test, region_story_test, npc_scene_test, npc_talk_adapter_test, npc_contract_fixture_test 포함. CI World·Godot migration QA 통과(npc_dialog, npc_host_cc023, art_slots 등 world-qa 단계 포함). 격리 브라우저 pc-play 40/40.

표기: **구현** / **부분** / **미구현**.

## 1. NPC

| 항목 | 상태 | 근거 | 설계 대비 |
|---|---|---|---|
| 대화 계약·안전 | 구현 | `scripts/npc/npc_talk_adapter.gd` (요청당 콜백 1회, 25초 상한, 세대 교체 시 폐기), `workshop.gd` `npc_request()`, `guide_reply()` | 대화가 재고·진행·지도를 바꾸지 않음(B.4 "장면 상태는 결정적 규칙"과 일치) |
| 대화 창 | 부분 | `scripts/world/npc_dialog.gd`, `world_map.gd` `DIALOG_RESIDENTS := ["ui"]` | 우이만 창, 길잡이는 한 줄 알림 |
| 배치된 주민 | 부분 | `workshop.gd` `NPC_RESIDENTS`: 길잡이(`frontier_guide`), 우이(`candidate: true`, 안개 늪지 정류장) | **1024 미리보기에서만** 보임(`world_map.gd` `_draw`, `seeded.size == 1024`). 크라운·차임은 배치 안 함(카메오 설계만, `docs/qa/crown-chime-cameo-candidate.md`) |
| 일상(일과) | 부분 | `world_map.gd` `_resident_position()` → 길잡이만 `_guide_position()`으로 하루를 걷고, 우이는 정류장 고정. `set_guide_company()` 동행 선택 | B.4 "주민의 자율 일과·선택형 동행"의 시범 수준. 마을 주민 개별 일정 없음 |
| 관계 | 부분 | `crown_chime/relationship.gd` (stranger→trusted 자동, 연애·결혼은 제안형) | 코어에는 있으나 게임 화면에 관계 단계·호감 표시 없음. B.5 우이 연애 비활성: `data/world/localization.json` `romance_openness.ui = false`이고 게임 쪽에 제안 버튼·호출이 없음(grep 확인) → 유지됨 |
| 기억 | 구현(코어) | `crown_chime/memory_store.gd`, 저장 블록 `state.crown_chime` (`_record_npc()`, `npc_provider.import_state()`) | 저장·가져오기 왕복은 hardening에서 보강(c96a8f7). 모델 꺼짐이 기본이라 실제 기억 활용 대화는 내장 대사 수준 |
| 실제 모델 | 부분 | `local_model_client.gd`, `docs/qa/npc-real-model.md`, `tools/npc_real_model_check.gd` | 웹은 항상 내장 대사(build-info `npc_model: off`). 이번엔 실행 안 함 |
| 마을 주민(시작 마을) | 미구현 | 감정소·박물관 등은 시설로만 존재(`workshop_village.gd`), 사람 NPC 없음 | 23.9·B.4 방향(주민 교류, 두 집단 화해의 풍경 변화) 미구현 |

## 2. 스토리

| 항목 | 상태 | 근거 | 설계 대비 / 문제 |
|---|---|---|---|
| 탐험대장 흔적 3단계 | 구현 | `scripts/world/region_story.gd` NOTES `tracks`(입구 장화)→`ledger`(옛 공방 탁본)→`seal`/`last`(마지막 매듭) | 23.4.2 [방향] 세 단계와 일치. 생사 미확정 유지(`last` 문구) |
| 이끼숲·안개 늪지 현장 기록 | 구현 | `region_story.gd` 9곳 + `comparison` 대조 기록, `tools/region_story_test.gd` | |
| **결함 S1** 봉인 상자 제작자 | 불일치 | `region_story.gd` `ledger`: "봉인 상자를 만들었다는 **고대 장인**의 표식" | 23.4/23.4.2 [확정]: 상자는 아버지의 유물 반출 **이후의** 이끼숲 장인이 만들었고 고대 문명 시대 장인이 아님. 문구 수정 필요(세계관 변경 아님, 문구 정합) |
| **결함 S2** 연표 | 확인 필요 | `region_story.gd` `archive`: "후대 지하 문명의 선발대 … 사본 … 별지의 **장인 표식 탁본**", `comparison` | 지하 문명 선발대 기록에 훨씬 뒤 시대(이끼숲 장인) 표식이 함께 철해져 있다고 읽힘. "후대 조사자가 베껴 두었다"는 문장으로 보완돼 있으나 누가 언제 합철했는지 모호. 디렉터 판단 필요 |
| 과학자 구출 | 부분 | `scripts/expedition/regions.gd` `crystal`: `signal`→`crystal_open`→`alive`→`rescued`, `guidance.gd` 77·91행 | 23.4.3 [방향]: 초반 소문·기록 → 중반 발견하나 구출 불가 → 중후반 연구 → 후반 광물·장치·기록 복원으로 구출. 현재는 반사판 퍼즐 뒤 손잡이 두 번으로 구출 — **연구·제작과 연결 안 됨, 단계가 압축됨**. "주민들은 죽었다고 생각" 표현 없음 |
| 지역 갈등·화해 | 부분 | `regions.gd` `village`: `drainage`/`observatory`/`accord`/`research`/`calibration`, `region_story.gd` `incident` | 갈등 당사자가 **관측반·배수반**(지하 마을 두 반)으로 구현됨. 23.4/23.4.4의 **이끼숲 주민 vs 안개 늪지 주민**, 오해의 원인(연구실 근처 옷차림 목격, 대장 아내와의 언쟁)과 연결된 문구 없음. 화해는 "공동 회의" 한 번 + 시설 복구로, B.4/23.4.4의 점진적 화해(주민 교류·풍경 변화)는 미구현. **불일치(우선 확인)** |
| `incident` 문구 | 확인 필요 | `region_story.gd` `incident`: "관측반은 **침식 유물**의 수치를 더 재자고…" | 23.4/23.4.5 [확정]: 과학자 사고와 유물의 인과를 확정하지 않음. 문구가 원인을 단정하진 않지만 연구반이 유물을 측정 중이었다고 연결함 |
| 사원 | 구현(1인칭 미로) | `scripts/expedition/temple.gd` (회로 2개, 환각·항정신제, 체크포인트), `temple_view.gd`, `expedition.gd` `record_temple` → `workshop.gd` `record_temple()` | 진입 강제 없음(`regions.gd` `allowed` temple=true, 다른 진행이 사원을 요구하지 않음). B.5 "호러는 선택형"과 일치. 환각 수치가 화면에 계속 표시됨 — 힐링 톤과의 균형은 디렉터 판단 |
| 두 엔딩(A/B) | 부분 | 역사 고정: `workshop.gd` `_new_desktop_world()` `historic_event = layout_seed % 2`(mirror/pillar), 가져오기 검사 2685행. 회상: `temple.gd` `use()`에서 백미러·돌기둥 둘 다 볼 수 있음. 후속: `historic_followup()`, `complete_historic_followup()`, `_historic_notes()` | 23.4.8 [확정] "시드마다 A/B 고정, 회상으로 안 바뀜"과 일치(회상 엔딩과 `historic_event`가 분리됨). 단 **historic_event는 1024 미리보기 새 게임에서만 생성**되고 `_historic_notes()`는 1024 연구 `previewArchiveLens`가 필요 → 보통 세계에서는 A/B 역사·후속이 없음 |
| 엔딩 이후 생활 | 부분 | `historic_followup()` "생존자가 마을에서 회복 중이다" 문구 한 줄, `historic_followup_done` | 23.4.8 [방향] 생존자 후일담·박물관 기록: 문구만 있고 생존자 NPC·박물관 연동 없음. 엔딩 뒤에도 자유 플레이는 유지됨(진행 잠금 없음) |
| 침식 유물 선택 루트 | 미구현 | `침식`은 `region_story.gd` 한 곳뿐 | 23.4.7 선택형 루트(100번 불행·소원·재봉인·관여 안 함) 없음. 미확정 항목이 많아 정상 |
| 아버지·지하 도시 B1~B4 | 미구현 | 해당 코드 없음 | B.6 5단계 범위 |

## 3. 그래픽·음악

| 항목 | 상태 | 근거 | 설계 대비 |
|---|---|---|---|
| 그림 교체 칸 | 구현 | `docs/art/art-slots.md`, `scripts/world/world_sprites.gd`, `tools/art_slots_test.gd` | `ground__<지역>`, `stop:<지역>`, `npc:guide/ui`, `base`, `ore:*`, `prop:*`. `art/sprites`, `art/tiles`는 README뿐 → **지역별 최종 그림 0개**. 제작 순서 표(art-slots 4절)는 그래픽 담당 응답 대기 |
| 지역 구분 | 부분 | 1024 지역 색 + 정류장 표지판 | 서리 고원 눈 지면·산장 등 지역 특색 그림 없음(이전 점검 3절과 동일) |
| 그래픽 시범 | 통합 안 됨 | 위 기준 ref 표의 실험 브랜치, df3bddd(집 재질·지형 깊이·그림자) | 최신 코드에 들어가지 않음. 어느 것을 통합할지 결정 필요 |
| 조명 | 구현(공통) | `scripts/world/world_light.gd`: 8분 낮밤 주기(`CYCLE_MS`), 불빛, 반딧불, 구름 그림자, 품질 자동 조절 | 지역별 조명 차이 없음, 실내외 차이 약함 |
| 캐릭터 | 부분 | `art/player.png`(16×24 시트)만, NPC·인부는 도형 | 걷기 시트 규격 결정 대기 |
| 효과음 | 부분(1개) | `scripts/expedition/expedition.gd` `_setup_audio()` — 사원 메아리 합성음 하나 | 채굴·제작·UI 효과음 없음 |
| 환경음 | 미구현 | 오디오 파일 0개(.ogg/.wav/.mp3 없음) | |
| BGM 재생·전환 | 미구현 | `AudioStreamPlayer`는 위 1곳뿐, 버스·볼륨 설정 없음 | 설계 문서에 음악 항목 자체가 없음(23.2.1 "소리 듣기" 휴식만). **기획 공백** |

## 4. 우선순위 제안 (구현 승인 아님)

1. **S1 문구 정합**(봉인 상자 "고대 장인") — 확정 설정과 어긋남, 한 줄 수정 범위.
2. **두 집단 갈등의 당사자**(관측반·배수반 vs 이끼숲·안개 늪지 주민) — 설계 의도인지 디렉터 확인.
3. **A/B 역사와 후속이 1024에서만 동작** — 보통 세계에서도 둘지 결정.
4. **과학자 구출 단계 압축** — 23.4.3의 연구·제작 연결을 기술 트리(공동 연구대 노드)와 이을지 결정.
5. **음악·환경음 기획 공백** — 범위(BGM 유무, 지역별 전환, 음량 설정)를 먼저 정해야 구현 가능.
6. 그래픽 시범 브랜치 통합 여부와 지역 그림 제작(그래픽 담당 대기).
7. 마을 주민 NPC·개별 일과(B.4 방향, 미결 항목 많음).
