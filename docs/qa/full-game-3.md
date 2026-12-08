# 3차 통합 검증 (2026-12-08)

`integration/full-game-3`은 원격 `integration/full-game-2` `2c30e1d`에서 시작했다. 관리 문서 `f5800ae`를 문서만 반영했다(`5d55eb1`). 검증은 이 노트북의 Windows용 Godot 4.4.1 콘솔판, 실행마다 새 임시 APPDATA·XDG_DATA_HOME으로 했다. 실제 플레이 저장에는 접근하지 않았다.

## 변경

| Task | 커밋 | 내용 |
|---|---|---|
| I3-01 | `9750e77` | Web 저장 충돌 시 이 탭 진행을 내보내기 전에는 "최신 저장 불러오기"를 막는다. 다른 곳 저장은 덮어쓰지 않으므로 두 진행이 모두 남는다. Web에서는 내보내기 때 파일도 내려받는다. |
| I3-02 | `bdff9c0` | 1024 시범에서 신규 원광을 B.2.1 승인 단가로 정수 단위 판매(배율 미적용, 디렉터 가안). 기존 8종 경로는 그대로. |
| I3-03 | `e637c33` | 기존 18 레시피 회귀 테스트(재료 부족, 중복 시작·지급, 재시작 중 제작). 50종 원본 표가 없어 신규 레시피·가격은 만들지 않았다. |
| I3-04 | `797c0f1` | crown-chime-ai `003f2c0` 계약 v1의 호스트 어댑터. 공급자 미연결(내장 대사), 25초 상한, 중복·busy·늦은 응답 차단, 게임 상태 변경 불가. NPC 저장소는 읽기만 했다. |
| I3-05 | 문서만 | 기존 달력·수면·활력이 B.3 합의 수치와 일치함을 코드에서 확인. 미결 항목은 DECISIONS에 기록. |

## 자동 검증 (직접 실행, 모두 통과)

- 새 테스트: `save_conflict_test`, `frontier_economy_test`(B.2.1 표를 문서에서 읽어 29종 대조), `craft_queue_test`, `npc_talk_adapter_test`. CI(`world-qa.yml`)에 추가했다.
- 기존 CI 검사: world_logic(1,147), hud_action(422), route, world_route, unified_world_route, world_scene, parity_fixes, save_integrity, save_parity_regression, save_recovery, region_story, expedition, expedition_polish, craft_hut, economy_parity, village_layout, world_objects, craft_tab_layout, hud_input, hud_reconcile, world_effects, save_performance, world_save_failure, save_migration, workshop_migration, world_integration.
- 시범 검사: large_world_disk(`--world-1024 --preview-slot=3`), large_world_walk, frontier_story_play(채굴→제작→판매→터널→두 엔딩, 지상 조사 지점은 테스트 위치), active_calendar.
- 장시간: `world_long_run_bench --check` 36,000프레임, 노드 128 고정, 객체 1,927→1,988, 정적 메모리 58.43→58.60 MiB.

## 1024 청크 적재 (직접 실행, 1회씩)

AMD Radeon 820M, Windows OpenGL, 1280×720, 시드 12345, 13지점. 단위 ms.

| 방식 | 갱신 1회 중앙값 | 갱신 1회 최대 | 위치당 합계 중앙값 | 프레임 간격 중앙값 |
|---|---:|---:|---:|---:|
| 동기 | 26.1 | 49.7 | 26.1 | 40.4 |
| 분산 | 7.4 | 17.1 | 27.9 | 22.4 |

2차 기록(25.4–25.8 / 7.2–7.3)과 같은 범위다. 표시 16·캐시 36 청크가 최대였다.

## 미검증

- 실제 Windows 창에서 사람 입력, 정식 Web 배포 파일의 저장 복원, WebKit 재현(설치 금지로 미실행), 모바일 실기, 사람의 연속 엔딩 플레이.
- 실제 NPC 모델 연결(유료·설치 금지, 공급자 미연결).
