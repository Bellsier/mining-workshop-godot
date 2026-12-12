# 우이 대화창 (NPC dialog UI, Ui 시범)

2026-12-12 · 브랜치 `claude/npc-dialog-ui`(기준 `integration/full-game-5-9` `9492acb`) · 디렉터-4 지시 5번

## 무엇이 바뀌나

- 우이 옆에서 E(터치는 행동 버튼)를 누르면 화면 아래에 대화창이 열립니다. 길잡이는 지금처럼 한 줄 알림으로 말합니다.
- **창 구성:**
  - 이름
  - 대사
  - 입력칸: 최대 200자, Enter로 보내기
  - 버튼: 보내기, 인사, 닫기
- **조작:**
  - 키보드: Enter로 보내고 Esc로 닫습니다. 입력칸에서 Esc를 눌러도 닫힙니다.
  - 마우스와 터치: 버튼을 누릅니다. 터치 화면에서는 입력칸을 눌러야 화면 키보드가 뜹니다.
- **창이 열려 있는 동안:** 걷기, E, 지도 행동이 막힙니다. 닫으면 바로 돌아옵니다.

## 계약과 안전 (Contract v1 유지)

- 열 때는 `greet`, 입력하면 `talk` + `player_text`(200자 제한, 어댑터 규칙과 같음)를 보냅니다.
- 요청은 한 번에 하나입니다. 기다리는 동안에는 보내기와 인사 버튼이 꺼집니다.
- 닫기, Esc, 지도 떠나기는 기다리던 요청을 취소합니다. 그 뒤에 늦게 온 대답은 버립니다(request_id 대조).
- 대답은 글자만 보여 줍니다.
  - 골드, 재고, 이야기, 해금, 지도는 바뀌지 않습니다.
  - 입력한 말은 상태와 저장에 남지 않습니다.
- 모델은 계속 기본 꺼짐입니다. 꺼져 있거나 실패하면 내장 대사로 답합니다.
- 실모델 시험은 RAM 증설 후 따로 합니다.

## 시험 `tools/npc_dialog_test.gd` (CI World QA, `--fixed-fps 60`)

- 열기와 인사, 이동 차단, 다시 E를 눌러도 인사가 두 번 나오지 않음
- 빈칸은 보내지 않음, 말 보내기와 답, 200자 제한
- 대답하지 않는 시험용 클라이언트로 기다리는 요청을 만들어 확인:
  - 두 번째 요청이 막힘
  - Esc가 취소함, 입력칸에서 누른 Esc도 취소함
  - 늦은 대답을 버림
  - 닫기 버튼, 다시 열기
- 지도를 떠나면 취소되고, 사라진 창으로 대답이 들어가지 않음
- 게임 상태 변화 없음, 입력한 말이 남지 않음, 모델 설정 파일을 쓰지 않음

기존 `npc_host_cc023_test`는 우이 인사를 알림 대신 대화창에서 확인하도록 바꿨습니다.

## 시험 중 발견 (이번 PR에서 고치지 않음)

시간이 지나 새 광맥이 우이 쉼터 바로 옆에 생기면, E가 우이보다 광맥을 먼저 고릅니다. 시험은 우이를 직접 지정해서 이 영향을 받지 않게 했습니다. 실제 플레이에서 말을 걸기 어려워질 수 있어, 대상 우선순위 문제로 따로 기록합니다.

## 2026-12-13 수정: 대화창이 월드 HUD에 가려지던 문제

디렉터가 3171f0c를 960×540 실제 화면에서 확인했을 때, 우하단 '우이와 대화' 버튼과 E 안내가 대화창의 보내기·인사·닫기 버튼을 가렸고, 좌하단 안내도 일부 겹쳤습니다.

- 대화창은 HUD(층 12)보다 위인 자기 층(층 20)에 그려집니다. 그 뒤에는 화면 전체를 덮는 옅은 막이 깔려서, 창 밖을 눌러도 월드나 HUD에 전달되지 않습니다.
- 대화 중에는 월드 행동 버튼, E 안내, 정원과 횃불 버튼, 좌하단 장소 안내, 알림, 터치 조이스틱을 숨깁니다. 닫으면 원래대로 돌아옵니다.
- 이동 차단, Esc와 닫기, 늦은 응답 무시, 한 번에 요청 하나는 그대로입니다.
- 시험:
  - `tools/npc_dialog_test.gd`: 층 순서, 막, 숨김과 복귀 확인을 추가했습니다.
  - `tests/web-save/npc-dialog.cjs`: 실제 Web 빌드를 Chromium으로 엽니다(CI).
    - 960×540: E로 열고, 창 밖 클릭과 이동 키가 아무것도 하지 않는지 봅니다. 입력기처럼 한글을 넣고 Enter로 보내면 `talk` 요청과 응답이 표시됩니다. 보내기 클릭, 인사, 닫기, Esc를 확인하고, 닫은 뒤 HUD가 돌아오는지 봅니다.
    - 568×320 터치: 행동 버튼을 탭해 열고, 조이스틱이 숨는지, 인사와 닫기를 탭으로 확인합니다.
  - 관찰 값 `window.__trial_dialog()`는 Web에서만 켜지고 읽기만 합니다. 열림 여부, 표시된 응답, 버튼 위치, 마지막 요청 종류, 입력 글자 수, 조이스틱 표시를 알려 주며, 입력한 말과 저장 데이터는 담지 않습니다.
- 실모델은 꺼져 있어서, 응답은 내장 대사입니다. talk 요청이 실제로 나가는지는 요청 종류와 글자 수로 확인합니다.
- 모바일 소프트 키보드가 창을 가리는지는 실제 기기에서 확인해야 합니다(이번 범위 밖).

### Korean input stays on (web)

On the web, Godot takes Korean only from a hidden browser field (`div.ime`) that is open while the text box is
being edited. Two cases left a caret in the box while Korean went nowhere; both are fixed in `npc_dialog.gd`:

- Enter used to end the box's editing mode, which closed the field. The box now keeps editing after Enter
  (`keep_editing_on_text_submit`), and the next line can be typed straight away.
- A click beside the box, or the window losing focus, closes the field in the browser. The box now gives up its
  focus then, so the player clicks it again, which opens the field again.

`tests/web-save/npc-dialog.cjs` types through composition events on the focused field and checks both cases.
