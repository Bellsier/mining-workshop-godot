# 검증 현황 (QA)

갱신: 2026-12-09. "이전 보고"는 기존 문서 기록을 옮긴 것이고, "직접 확인"은 이 문서 작성자가 이번에 확인한 것이다.

| 대상 | 정적 검토 | 자동 테스트 | 실제 조작 | 미검증 | 증거 |
|---|---|---|---|---|---|
| main `4420cf5` | - | CI(World/Migration QA) — 이전 보고 | - | - | [VISUAL_QA](../VISUAL_QA.md) |
| 5~9차 후보 `integration/full-game-5-9` | 청사진 대조 — 직접 확인 | CI 전체 + 신규 4종 + 슬롯 1~3 + 장시간 + 강제 종료 6회 — 직접 확인 | OpenGL 창 네 해상도 촬영, 청크 측정 — 직접 확인 | 사람 입력, 가로 터치, 실제 NPC 모델, Web·WebKit, 모바일 | [full-game-5-9](../qa/full-game-5-9.md) |
| 4차 후보 `integration/full-game-4` | - | CI 전체 + 신규 2종 + 슬롯 1~3 통과 — 직접 확인 | OpenGL 창 엔딩·터널·이동(스크립트 입력) — 직접 확인 | 사람 입력, 실제 NPC 모델, Web·WebKit, 모바일 | [full-game-4](../qa/full-game-4.md) |
| 3차 통합 `integration/full-game-3` | - | CI 검사 26종 + 신규 4종 + 시범 4종 통과 — 직접 확인 | - | 실제 Windows 입력, 정식 Web 복원, WebKit, 모바일, 사람 엔딩 | [full-game-3](../qa/full-game-3.md) |
| 2차 통합 `2c30e1d` | - | world_logic 1,147·hud_action 422 검사 등 통과 — 이전 보고 | Windows 844×390 숙소 휴식, Web IndexedDB 저장 — 이전 보고 | 정식 Web 배포, 모바일 실기, 장시간 FPS, 사람의 연속 엔딩 | `integration/full-game-2`:`docs/qa/full-game-2.md` |
| 저장 보존 | 계약 문서 — 이전 보고 | save_* 테스트 — 이전 보고 | - | 저장 충돌 정책(DEC-007) | [SAVE_SAFETY](../SAVE_SAFETY.md) |
| WebKit | 원인 분석 — 이전 보고 | - | - | 대응 방침(DEC-008) | [webkit-wasm-crash](../qa/webkit-wasm-crash.md) |
| HUD 입력 | - | hud_input 테스트 — 이전 보고 | - | - | [hud-input](../qa/hud-input.md) |
| Windows 실행판 | - | 청크 벤치(OpenGL 창) 실행 — 직접 확인 | - | 사람 입력(Q-001) | [full-game-3](../qa/full-game-3.md) |
| 관리 문서 | 링크 대상 존재 — 직접 확인 | - | - | - | 이 브랜치 |
