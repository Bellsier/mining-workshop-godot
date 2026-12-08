# 결정 기록 (DECISIONS)

상태: 제안 / 승인대기 / 승인 / 보류 / 폐기. 최종 승인은 사용자만 한다.
이미 확정된 설계 결정은 [BLUEPRINT_V3](../BLUEPRINT_V3.md) 23장·24장·부록 B에 있으며 여기서 다시 적지 않는다.

| ID | 안건 | 상태 | 결정권자 | 날짜 | 근거·메모 |
|---|---|---|---|---|---|
| DEC-001 | 1년 길이·계절 일수 | 재검토 제안 | 사용자 | 2026-12-08 | 부록 B.3에 270일(68·67·68·67) 사용자 합의가 기록됨. 4로 나뉘지 않고 한 계절이 실제 약 17시간이라 재검토 제기. 변경 전까지 B.3 유지 |
| DEC-002 | 수면 중 생산 진행 | 승인대기(세부) | 사용자 | 2026-12-08 | B.3은 "수면 중 진행 방향". 처리 상한·이중 적용 방지 규칙 미결 |
| DEC-003 | 음식·휴식 회복 대상 | 승인대기 | 사용자 | 2026-12-08 | B.3은 HP·활력만 정의. 음식 효과 미정 |
| DEC-004 | 생활·시간 v0.1 범위 | 제안 | 사용자 | 2026-12-08 | 권장: 시간·달력·수면·계절 시각 변화만 |
| DEC-005 | 터널 공사 시간원 | 승인대기 | 사용자 | 2026-12-08 | `scripts/workshop.gd` tunnel job이 실제 시계 기준. "오프라인 진행 없음"과 충돌. 세이브 스키마 영향 |
| DEC-006 | 낮밤 주기 저장 | 제안 | 사용자 | 2026-12-08 | `scripts/world/world_light.gd` 실제 8분 주기, 저장 안 됨. 달력과 통합 권장 |
| DEC-007 | 저장 충돌 정책 | 승인대기 | 사용자 | 2026-12-08 | 현행 정책 [SAVE_SAFETY](../SAVE_SAFETY.md), [JS 보존 계약](../qa/js-save-preservation-contract.md) |
| DEC-008 | WebKit 로딩 오류 대응 | 승인대기 | 사용자 | 2026-12-08 | 근거 [webkit-wasm-crash](../qa/webkit-wasm-crash.md) |
| DEC-009 | 원광·제작 경제 대응표 | 승인대기 | 사용자 | 2026-12-08 | 29종 가치표는 도감만 사용. 미대응 4종(rareMetal·relic·cosmicShard·plasma), 50종 제품 표 필요 — 통합 브랜치 `docs/qa/blueprint-b-integration-baseline.md` |
| DEC-010 | chunk-spike 실험 파일 보관 | 승인 | 사용자 | 2026-12-08 | `claude/chunk-stream-spike` `123de2a`로 보관 |
| DEC-011 | integration-1 `.import` 4개 | 승인 | 사용자 | 2026-12-08 | 줄바꿈만 다른 변경, `git restore`로 되돌림 |
| DEC-012 | `claude/gracious-davinci-51yygw` 처리 | 제안 | 사용자 | 2026-12-08 | 기능 비교 보고서 1커밋. 보관 또는 폐기 |

부록 B.7의 디렉터 검토 안건(지도 경계, 전투, 회차 등)은 [BLUEPRINT_V3 B.7](../BLUEPRINT_V3.md)을 그대로 따른다.
