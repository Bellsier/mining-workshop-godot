# Astra 후보판 · 기존 그림 우선 연결

브랜치 `claude/astra-art-wiring`. 기준은 `codex/astra18-art` 2536b59와 디자이너의 데이터 확정 d65124c예요.

## 원인
`?astra=1`은 R2 숲 그림 → 시작 마을 시범판 → Astra 카탈로그 순서로 그림을 읽어요. Astra 카탈로그가 마지막에 읽히면서 같은 슬롯을 덮었어요.
- 덮인 슬롯은 두 개예요. `ore:iron:discovered`(R2 `props/iron-sample.png`)와 `ore:coal:discovered`(R2 `props/coal-sample.png`)가 Canvas 도형 그림으로 바뀌어 있었어요.
- 나머지 R2 그림과 시범판 그림은 로딩과 배치 모두 살아 있었어요. 마을 배치를 세어 보니 나무 533, 고사리 96, 풀 158, 작업대·광석 상자·목재 각 1, 시범판 소품 4였어요.

## 고친 것 (abd007e)
- `art_manifest.gd`: Astra 그림은 비어 있는 슬롯만 채워요. 이미 그림이 있는 슬롯은 카탈로그 `"override"` 목록에 있을 때만 덮어요. 목록이 없으면 빈 목록으로 처리해요.
- 그대로 둔 슬롯은 `summary().slice.astra_kept`에 기록돼요.
- 디자이너 카탈로그 d65124c는 57개이고 `override: []`예요. 두 광맥 항목은 카탈로그에서 뺐고, PNG 파일은 보존했어요.
- `tools/astra_art_priority_test.gd`는 126개 항목을 확인해요(world-qa에 추가).
  - 기존 그림 유지
  - override가 없을 때와 한 슬롯만 있을 때의 동작
  - R2가 없을 때의 대체
  - slice가 아닌 모드에서는 카탈로그를 읽지 않음

## 검증 (b8570ec)
- CI: Godot migration QA, World migration QA 모두 통과했어요.
- 로컬 회귀: 56개 중 55개 통과했어요. 저장 성능 1건(1000틱 560~614ms, 예산 500ms)이 넘었는데, 같은 PC에서 수정 전 cde4818도 554ms로 넘어서 PC 부하 때문으로 봤어요.
- 웹 빌드: 기본, `?slice=1`, `?astra=1` 각각 960x540과 568x320에서 페이지 오류 0건이었어요.
  - fps는 대부분 60이었어요. 예외는 slice 568x320 한 번 측정의 49.7이에요.
  - 철광맥은 R2 그림으로 보여요(`screens-astra-wiring/`).

## 한계
- 사람이 직접 플레이하지 않았어요.
- 모바일 실기는 확인하지 않았어요.
- 주민·거점 등 나머지 57개 후보 그림은 아직 승인 전 후보 원화예요.
- 저장 형식은 바뀌지 않았어요. Astra 모드는 메모리에만 저장해요.
