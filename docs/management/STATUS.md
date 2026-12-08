# 현재 상태 (STATUS)

갱신: 2026-12-08 · 작성: 채굴 공방 주 세션(Claude)

## 기준

| 항목 | 값 |
|---|---|
| 저장소 | Bellsier/mining-workshop-godot |
| 공식 기준 | `main` `4420cf5` (청사진 [BLUEPRINT_V3](../BLUEPRINT_V3.md) 부록 B 포함) |
| 1차 통합 | `integration/full-game-1` `655b2d0` — 원격 보존 확인 |
| 2차 통합 | `integration/full-game-2` `2c30e1d` — 원격 보존 확인(2026-12-08 `git ls-remote`) |
| 디자인 | `design/foundation-hud-readability` `df3bddd` — main 대비 13커밋 앞, 6커밋 뒤 |
| 청크 시범 | `claude/chunk-stream-spike` `123de2a` — 실험 파일 8개 보관용 |
| 관리 문서 | `claude/management-docs` — 이 문서 묶음 |

## 현재 진행

- 관리 문서 체계 도입(이 브랜치). 문서만 변경.
- 통합-3 Task 5개(TASKS.md `I3-*`)는 **아직 새 세션에 착수 지시하지 않음**.

## 차단·대기

- 생활·시간 세부 규칙, 저장 충돌 정책, WebKit 대응 방침, 원광·제작 경제 대응표 미결 → [DECISIONS.md](DECISIONS.md).
- 디자인 브랜치는 main 반영 전 main 병합 필요(rebase 금지).
- `claude/gracious-davinci-51yygw`(기능 비교 보고서 1커밋) 보관/폐기 미결.
