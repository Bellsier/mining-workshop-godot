# 인수인계 (HANDOFF)

새 세션은 이 문서 → [STATUS](STATUS.md) → [TASKS](TASKS.md) → [DECISIONS](DECISIONS.md) 순으로 읽는다.

## 핵심 문서

- 설계 기준: [BLUEPRINT_V3](../BLUEPRINT_V3.md) (부록 B가 현행 통합 청사진)
- UI·그래픽: [UI_DESIGN_GUIDE](../UI_DESIGN_GUIDE.md), 시각 QA: [VISUAL_QA](../VISUAL_QA.md)
- 저장: [SAVE_SAFETY](../SAVE_SAFETY.md), [JS 보존 계약](../qa/js-save-preservation-contract.md)
- 이관·대조: [WORLD_MIGRATION](../WORLD_MIGRATION.md), [FEATURE_PARITY](../FEATURE_PARITY.md)
- 3차 통합 검증: [full-game-3](../qa/full-game-3.md), 4차 후보: [full-game-4](../qa/full-game-4.md), 터널 정책: [tunnel-active-time](../qa/tunnel-active-time.md)
- 5~9차 후보: [full-game-5-9](../qa/full-game-5-9.md), 수락 점검표: [user-acceptance-5-9](../qa/user-acceptance-5-9.md), NPC 실제 모델: [npc-real-model](../qa/npc-real-model.md), 청사진 대조: [blueprint-v3-coverage](../qa/blueprint-v3-coverage.md)
- 통합 검증 기록: `integration/full-game-2` 브랜치의 `docs/qa/full-game-2.md`, `blueprint-b-first-playable.md`, `blueprint-b-integration-baseline.md`

## 작업 위치

| worktree 폴더 | 브랜치 |
|---|---|
| `mining-workshop-design` | `design/foundation-hud-readability` |
| `mining-workshop-chunk-spike` | `claude/chunk-stream-spike` |
| `mining-workshop-integration-1` | `integration/full-game-1` |
| `mining-workshop-integration-2` | `integration/full-game-2` |
| `mining-workshop-mgmt-docs` | `claude/management-docs` |
| `mining-workshop-integration-3` | `integration/full-game-3` |
| `mining-workshop-integration-4` | `integration/full-game-4` |
| `mining-workshop-integration-5-9` | `integration/full-game-5-9` |

로컬 fetch 설정이 main만 받을 수 있다. 비교 전 `git fetch origin "+refs/heads/*:refs/remotes/origin/*"`.

## 검증 명령

- CI: `.github/workflows/world-qa.yml`, `migration-qa.yml` (각 검사는 `tools/run_godot_qa.sh` 경유)
- 로컬 단일 검사 예: `godot --headless --path . --script res://tools/world_logic_test.gd`
- 1024 시범 실행: `blueprint-b-first-playable.md`의 PowerShell 예시(임시 APPDATA 사용, 실제 저장 보호)

## 규칙

- 작업은 `claude/` 브랜치, 끝나면 일반 push. main 직접 push·병합, 강제 push, rebase, `reset --hard`, 브랜치 삭제 금지.
- 삭제, main 반영, 세이브 스키마 변경은 사용자 승인 필요.
- Reason 메시지는 노트북 로컬 연결로 보낸다. 디렉터: `pgg090621/chatgpt`, 주 세션: `pgg090621/mining-workshop-design-claude`.
