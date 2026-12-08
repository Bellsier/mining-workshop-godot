# 현재 상태 (STATUS)

갱신: 2026-12-08 · 작성: 채굴 공방 주 세션(Claude)

## 기준

| 항목 | 값 |
|---|---|
| 저장소 | Bellsier/mining-workshop-godot |
| 공식 기준 | `main` `4420cf5` (청사진 [BLUEPRINT_V3](../BLUEPRINT_V3.md) 부록 B 포함) |
| 1차 통합 | `integration/full-game-1` `655b2d0` — 원격 보존 |
| 2차 통합 | `integration/full-game-2` `2c30e1d` — 원격 보존 |
| 3차 통합 | `integration/full-game-3` `1592df9` — 원격 보존 |
| **4차 통합 후보(진행 중)** | `integration/full-game-4` — 3차에서 분기, 터널 활성 시간·NPC 제한 |
| 디자인 | `design/foundation-hud-readability` `df3bddd` — 병합·삭제 보류 |
| 청크 시범 | `claude/chunk-stream-spike` `123de2a` |
| 관리 문서 원본 | `claude/management-docs` `f5800ae` |

## 현재 진행

- 4차 후보: 터널 활성 시간 전환(총괄 검토 대기), NPC 25초 제한·취소 → [4차 검증 기록](../qa/full-game-4.md).
- 3차: [3차 검증 기록](../qa/full-game-3.md).

## 차단·대기

- 사용자 승인 필요: 터널 활성 시간과 구형 저장 이관 정책(DEC-005), 원광 판매 가안(DEC-009), 저장 충돌 방침(DEC-007).
- 실제 NPC 모델 왕복: RAM 부족·NPC 쪽 실측과 동시 실행 금지로 보류.
- Web 내보내기 템플릿·브라우저 없음(설치 금지) → Web·WebKit 검증 보류.
- 50종 제품 원본 표 없음 → 신규 레시피 보류(DEC-013).
- 실제 Windows 입력·정식 Web 저장 복원·WebKit·모바일·사람 엔딩 플레이 미검증.
- 루트 CLAUDE.md 변경은 총괄 지시로 보류(사용자 직접 승인 필요).
