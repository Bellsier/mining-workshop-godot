# 현재 상태 (STATUS)

갱신: 2026-12-08 · 작성: 채굴 공방 주 세션(Claude)

## 기준

| 항목 | 값 |
|---|---|
| 저장소 | Bellsier/mining-workshop-godot |
| 공식 기준 | `main` `4420cf5` (청사진 [BLUEPRINT_V3](../BLUEPRINT_V3.md) 부록 B 포함) |
| 1차 통합 | `integration/full-game-1` `655b2d0` — 원격 보존 |
| 2차 통합 | `integration/full-game-2` `2c30e1d` — 원격 보존 |
| **3차 통합(진행 중)** | `integration/full-game-3` — 2차에서 분기, I3-01~05 반영 |
| 디자인 | `design/foundation-hud-readability` `df3bddd` — 병합·삭제 보류 |
| 청크 시범 | `claude/chunk-stream-spike` `123de2a` |
| 관리 문서 원본 | `claude/management-docs` `f5800ae` |

## 현재 진행

- 3차 통합 Task 5개 구현·자동 검증 완료 → [3차 검증 기록](../qa/full-game-3.md), [TASKS](TASKS.md).

## 차단·대기

- 사용자 승인 필요: 원광 판매 가안(DEC-009), 터널 공사 시간원(DEC-005), 저장 충돌 방침 확정(DEC-007).
- 50종 제품 원본 표 없음 → 신규 레시피 보류(DEC-013).
- 실제 Windows 입력·정식 Web 저장 복원·WebKit·모바일·사람 엔딩 플레이 미검증.
- 루트 CLAUDE.md 추가는 다른 세션 요청만으로 하지 않음 — 사용자 확인 대기.
