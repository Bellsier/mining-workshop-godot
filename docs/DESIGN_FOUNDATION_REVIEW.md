# 채굴 공방 디자인 이행 검토

웹 `develop` `7484ccd`와 Godot `main` `b0b494b`를 대조했다. Godot 쪽 작업 기준은 기존 시범 Draft PR #10의 `e8cc976`이다. 이번 로컬 브랜치는 `design/foundation-hud-readability`다. 시범 디자인의 최종 선택은 디렉터의 실제 화면·플레이 검토 이후로 둔다.

## 방향과 구현 차이

G0와 Blueprint 23장을 따른다. 지상은 광부와 장인이 생활하는 따뜻한 미래 마을이고, 무광 금속·배관·작은 표시등으로 기술의 흔적을 절제한다. 지하 도시는 오래된 문명의 유적으로 다룬다. 최종 화면 방향은 탑다운 픽셀 아트다. 웹 v2는 개선 참고 기준이며 웹 기본 classic과 Godot의 현행 스케일은 승인 범위에 따라 유지한다.

| 영역 | 승인된 웹 기준과 결과 | Godot 현행 및 차이 |
| --- | --- | --- |
| 캐릭터 | G1은 16×22, 코발트 머리와 발 기준점을 유지하고 4방향 걷기에서 팔다리 분리를 강화했다. classic과 v2에 정식 적용됐다. | 16×24 Godot 시트와 발 기준 렌더링을 사용한다. 동일 위치·방향의 프레임 비교부터 하고, 스케일 일괄 변경이나 발·충돌 재설정 없이 실루엣 후보를 검토한다. |
| 공방 이외 건축 | G3 B가 정식 적용됐다. 84×73 집의 문·계단·기존 광원을 보존하고 현관 의자와 화분의 대비를 높였다. G2 B는 작업대·모루·선반을 시각 기준으로 제공한다. | 집은 외관 도형과 별도 실내가 있으며 입장·퇴장과 가구 동작은 이식됐다. 제작소·감정소·박물관·장식은 단순 도형 비중이 높다. 후속 외관 검토에서는 집의 열린 생활감과 감정소·박물관의 공공 기능을 구분하고, 문과 발 기준점을 유지한다. |
| UI | 밝은 기록물, 잉크 구분선과 얇은 금속, 가방·장부 통합을 지향한다. 지도 대체 기능이 완성될 때까지 미니맵을 유지한다. | 어두운 패널과 9개 탭, HUD 안내, 미니맵이 작동한다. 가로 화면은 480×270 기반이고 세로 화면 별도 배치는 부분 이식이다. 저장 상태나 상태 경고의 배경 분리부터 검증한 뒤 가방·장부와 지도 개편을 설계할 수 있다. |
| 지역 환경 | 푸른 초원·이끼숲·서리 고원·안개 늪지·별빛 수정 지대·붉은 바위 산맥·잿불 화산 지대의 연속 지상 월드와 별도의 지하 도시 B1~B4가 목표다. | 초원 시작 거점과 산맥 터널, 이끼숲·늪지·수정 지대·고대 사원·지하 마을의 탐사 흐름이 있다. 기존 탐사 구역을 보존하고 우선 구역별 재료·빛·랜드마크의 차이를 평가한다. 서리 고원·화산 등의 연속 지리와 지하 도시 층별 구조는 별도 월드 이행 과제다. |

출처: [G0](https://github.com/Bellsier/gacha-factory-development/blob/7484ccdca65e2e02c8a33f8160c5950562d35a5d/docs/design/graphics-g0-g1/G0_ART_DIRECTION.md), [G1](https://github.com/Bellsier/gacha-factory-development/blob/7484ccdca65e2e02c8a33f8160c5950562d35a5d/docs/design/graphics-g0-g1/G1_REPORT.md), [G2 정식 적용](https://github.com/Bellsier/gacha-factory-development/blob/7484ccdca65e2e02c8a33f8160c5950562d35a5d/docs/design/graphics-g2-workshop/final/README.md), [G3 정식 적용](https://github.com/Bellsier/gacha-factory-development/blob/7484ccdca65e2e02c8a33f8160c5950562d35a5d/docs/design/graphics-g3-house/final/README.md), [UI 가이드](https://github.com/Bellsier/gacha-factory-development/blob/7484ccdca65e2e02c8a33f8160c5950562d35a5d/docs/UI_DESIGN_GUIDE.md), [Blueprint 23장](https://github.com/Bellsier/gacha-factory-development/blob/7484ccdca65e2e02c8a33f8160c5950562d35a5d/docs/BLUEPRINT_V3.md#23-통합-최종-설계-기준-및-전환-기록), [Godot 이식 현황](FEATURE_PARITY.md), [Godot 저장 안전](SAVE_SAFETY.md).

## 미이식·부분 이식 우선순위

1. **검토 준비** — 기존 공방 시범 이미지를 디렉터가 검토하는 동안 HUD 가독성을 소규모로 확인한다. 이후 G1의 걷기 실루엣과 G3의 집, 감정소·박물관의 외관을 각각 같은 좌표와 시각에서 비교한다.
2. **다중 마을과 마을별 자동 저장·수동 슬롯 5개** — 웹에 있고 Godot에 미이식된 설계 과제다. 슬롯 키와 마을 식별자, v1 단일 슬롯 이행, 기존 저장 원본 보관·충돌·실패 처리, Web Locks 및 데스크톱 원자 저장의 계약을 먼저 정한다. 이번 변경에 포함하지 않는다.
3. **세로 UI·기능별 화면·탐험 지도** — 세로 레이아웃과 키보드·터치 동선을 먼저 검증하고, 가방·장부 통합과 지도·나침반 전환을 별개로 검토한다. 미니맵은 대체 기능에 의존한다.
4. **지역 월드와 탐사 이행** — 추가 지도·환경보다 현재 터널 공사, 광맥, 좌표, 퍼즐 및 체크포인트의 보존·이행 규칙을 먼저 정한다. 사원 양쪽 결말의 재입장 열람과 Blueprint의 회차별 고정 A/B 사건 및 구조·치료 후일담의 관계도 설계에서 정리한다. 연속 지리, 교통망, 전투와 계절 생활 콘텐츠는 범위와 우선순위에 대한 별도 결정이 필요하다.

## 한 묶음 로컬 시범

월드 오른쪽 위 저장 상태 글자에 글자 폭만큼 어두운 무광 배경과 얇은 테두리를 준다. 기존 실제 낮·해질녘·모바일 캡처에서 글자가 월드 타일 위에 직접 겹치는 문제를 대상으로 한다. 기존 글색과 알림색, 상태 문구, 메뉴 안 저장 상태, 저장·복구 동작을 유지한다. 배경은 입력을 받지 않으며 기존 우측 폭 안에서만 늘어난다. 변경 범위는 `scripts/workshop_hud.gd`의 월드 HUD 한 곳이다.

새 시범의 실화면 검증은 보류했다. 실행이 가능해지면 같은 저장·좌표·낮/해질녘·960×540/568×320 조건에서 저장 예정·완료 및 경고 상태를 비교한다. 상단 다음 할 일 카드, 하단 금화·가방 버튼과 겹침 여부 및 터치 입력을 확인한다.

## 보존한 기존 Godot 시범

- 기준: [Draft PR #10](https://github.com/Bellsier/mining-workshop-godot/pull/10) `e8cc976`, [성공한 클라우드 검증](https://github.com/Bellsier/mining-workshop-godot/actions/runs/46792610242).
- 동일 조건 실제 전후 PNG는 `%LOCALAPPDATA%\MiningWorkshopPreview\run-46792610242\comparison`의 `desktop-day-comparison.png`, `desktop-dusk-comparison.png`, `mobile-day-comparison.png`다. 왼쪽은 기존 화면이다.
- Web은 이 PC의 [개인용 프리뷰](http://127.0.0.1:8142/)에서 확인할 수 있다. 서버가 꺼져 있다면 PowerShell에서 `node "$env:LOCALAPPDATA\MiningWorkshopPreview\run-46792610242\web\serve-preview.cjs"`로 시작한다.
- Windows 실행 파일은 같은 실행 폴더의 `windows\MiningWorkshopPreview.exe`다. 이 산출물에는 이번 HUD 변경이 포함되어 있지 않다.
