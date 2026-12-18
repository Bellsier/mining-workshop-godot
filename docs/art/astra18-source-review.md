# 그래픽 출처와 화면 대조

비교 기준은 통합판 `cde4818`의 `?slice=1`, 수정 전 `2536b59`의 `?astra=1`, 기존 그림을 우선한 수정판이다. [로컬 비교 화면과 전체 대조표](http://127.0.0.1:8748/audit/)는 이 PC에서 검토 서버가 실행 중일 때 열 수 있다.

## 발견한 차이

초기 Astra 카탈로그가 이미 로드된 두 그림을 교체했다. 파일 보존 검사와 로더 오류 검사만으로는 드러나지 않았다. 발견과 확보를 별도로 확인했다.

| 상태 | 기존 slice | 이전 Astra | 수정 후 Astra |
| --- | --- | --- | --- |
| 철 발견 | R2의 `props/iron-sample.png` | `ore-iron-discovered.png` | R2의 철 원본 |
| 석탄 발견 | R2의 `props/coal-sample.png` | `ore-coal-discovered.png` | R2의 석탄 원본 |
| 철·석탄 확보 | `village-slice/ore-{iron,coal}-secured.png` | 동일 | 동일 |
| 수정 발견·확보 | `village-slice/ore-crystal-{discovered,secured}.png` | 동일 | 동일. 텍스처 검사까지만 수행 |

R2의 두 원본은 각각 48×40이며 확보 그림과 바위 윤곽이 이어진다. `workshop-playable-village-art/build-ore.py`의 기존 황동 표식이 확보를 나타낸다. Astra의 허용 목록은 비워 두었다. 기존 그림이 없는 장소 25개, 주민 8명, 거점 12개, 광석·광산 소품 12개를 합쳐 57개만 후보 그림을 선택한다. 같은 주제의 원화가 있어도 그림 속 부품이나 비교 캡처를 독립된 투명 게임 슬롯으로 세지 않았다.

## 파일과 승인 근거

로컬 기준 폴더는 `OneDrive/문서/ChatGPT/게임 제작`이다. 8개 작업 폴더 PNG 482개에는 미리보기와 참조 자료도 포함된다. 게임의 기존 실험용 PNG 172개는 모두 SHA-256이 일치하는 로컬 파일을 찾았다. 기본 게임의 `art/player.png`, `art/tiles.png`, `art/workshop.png`는 이 수에 포함하지 않았다.

| 원본 폴더 | 게임 경로 또는 용도 |
| --- | --- |
| workshop-art-comparison-2026-12-14, workshop-art-round-2, workshop-representative-art-review | 화풍·인물·구도 대안. 최종 슬롯으로 일괄 교환하지 않음 |
| workshop-blueprint-alignment | `art/lab/workshop-blueprint/` 1개. 설계 비교용 작업동 |
| workshop-forest-assets-spike | `art/lab/workshop-forest/` 28개. R1 또는 대체 인물용 |
| workshop-forest-environment-r2 | `art/lab/workshop-forest-r2/` 85개. 기본 지형과 수목·소품·광맥 공급 |
| workshop-approved-village-art | `references/g2-approval.png`, `g2-final.png`, `g2-pc.png`, 집과 G1 참조 검토. assets의 공방·집은 아래 전달본과 바이트 일치 |
| workshop-playable-village-art | `art/lab/village-slice/` 58개. 승인 외관, 보행·정지 시트, 46개 레이어, 마을 소품 4개와 광맥 상태 그림 |

시범 브랜치별 Git 객체를 비교했다. `claude/graphics-play-lab` 31개, `claude/graphics-env-lab` 116개, `claude/landscape-lab` 117개, `claude/village-slice` 175개의 art PNG는 각 경로에서 전부 `cde4818`과 일치했다. `claude/art-replacement-slots`, `claude/graphics-scale-spike`, `design/village-workshop-preview`의 기본 3개도 같다. `c1d6dda`의 UI 주민·설원 거점·설원 바닥은 QA 전용 자료로 표시되어 제외했다. 과거 승인 전신 그림 등 접근 가능한 로컬 자료에 없는 이미지의 원본 동일성은 단정할 수 없다.

## 렌더 검증 범위

- 시드 42에서 Godot의 그림 선택, 주인공의 실제 정지·보행 시트 연결, 광맥·공방 텍스처와 장면 배치를 따로 대조했다. 두 모드는 R2를 읽은 뒤 slice의 붉은 지붕 공방과 녹색 지붕 집, 기존 정지·걷기 시트를 사용한다. R2 시험 공방과 초기 장인 시트는 뒤에 남아 있다.
- 양쪽 모두 공방 작업대·광석 상자·목재를 각 1개 배치했다. 마을 추가 소품 4개 모두 배치했고 고사리 96개, 사초 158개, 이끼 바위 15개를 집계했다. 수관 6종과 지면 변형은 장면 데이터에서 확인했다. 이 숫자는 카메라 안에 동시에 보이는 개수가 아니다.
- 시작 지면에서 `path-ew` 두 칸과 공방 접근로·앞마당 여섯 칸을 확인했다. 마을 도로는 `yard-fill`을 사용하는 폴리곤이다. 나머지 길 연결용 마스크, 사각 마당용 그림은 다른 연결이나 설정을 위한 자료다.
- 960×540의 격리 Chromium에서 같은 시드로 시작해 철·석탄을 찾아 E로 확보하고 채굴했다. 세 설정에서 공방, 두 광맥의 발견·확보까지 각 다섯 화면을 남겼다. 이동 타이밍이 달라 화면상 위치는 다르다. 기본 플레이, 실사용 저장 및 외부 배포는 사용하지 않았다.
- 8명 전원의 등장 장면과 모든 시설 복구 단계, 여섯 거점의 양 상태를 이번 비교에서 전부 플레이하지는 않았다. 목록의 빈 슬롯 판정, 장면 배치, 화면에서 직접 확인한 범위를 구별했다.
