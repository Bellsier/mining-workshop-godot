# 4차 통합 후보 검증 (2026-12-08)

`integration/full-game-4`는 `integration/full-game-3` `1592df9`에서 시작했다. 병합·배포하지 않은 후보다. 검증은 이 노트북의 Godot 4.4.1(Windows), 실행마다 새 임시 APPDATA·XDG_DATA_HOME으로 했다. 실제 사용자 저장·프로필은 열지 않았다.

## 변경

| 항목 | 커밋 | 내용 |
|---|---|---|
| 터널 활성 시간 | `33b9add` | 공사를 활성 플레이 초(`workSec`)로 센다. 종료·일시정지 중 정지, 휴식은 실제 초만. 구형 벽시계 계약은 한 번 이관. 정책: [tunnel-active-time](tunnel-active-time.md) |
| NPC 제한·취소 | `4fbeb87`, `d9c96f3` | 제한은 계약 v1의 25초(5~120초 범위에서 설정 가능, 무한 대기 없음). 대기 중 이동 가능, "생각하는 중" 표시, 지도를 떠나면 취소, 늦은 응답은 무시. 장면 문구 40자, event_id 64자 제한 |

45초 가안은 30.7초 사례를 근거로 했지만, NPC 담당이 그 수치가 NpcTalk가 아닌 다른 스트리밍 경로였다고 정정했다(NpcTalk 실측 최대 11.6초). 그래서 기본값을 계약대로 25초로 되돌렸다(`d9c96f3`).

## 직접 검증 (모두 통과)

- 신규: `tunnel_active_time_test`(구형 계약·시계 되돌림·완료·개통 유지·플레이 시간 필드·손상 값·재시작 7/30일·휴식), `npc_scene_test`(실제 지도 상호작용: 내장 인사, 느린 공급자 중 이동, 지도 이탈 시 취소, 늦은 응답 후 저장 불변).
- 갱신: active_calendar, world_integration, unified_world_route, frontier_story_play, save_parity_regression(벽시계 대신 활성 시간).
- CI 전체 검사와 3차 신규 테스트, 1024 시범 슬롯 1·2·3(`large_world_disk`).
- 실제 Windows OpenGL 창: frontier_story_play(1280×720, 채굴→제작→판매→터널→탐험→두 엔딩), unified_world_route(844×390, 터널 통과), large_world_walk(1280×720). 입력은 스크립트가 만든 입력 이벤트다.

## 미검증

- 사람이 직접 하는 Windows 조작.
- 실제 4B 모델 왕복: 가용 RAM 약 3.4GB로 서버(3.3~3.9GB) 실행이 어렵고, NPC 쪽 실측과 동시 추론 금지 요청이 있어 실행하지 않았다. NPC 파일도 아직 옮기지 않았다. 지금까지의 NPC 검증은 모두 가짜 공급자다.
- Web: Godot Web 내보내기 템플릿과 Playwright 브라우저가 이 노트북에 없어(설치 금지) 별도 출처 저장 복원과 WebKit 재현을 하지 못했다. `tests/web-save` Node 테스트도 npm 패키지가 없어 실행하지 않았다.
- 모바일 실기, 사람의 연속 엔딩 플레이.
- GitHub CI: `integration/**` push는 워크플로 트리거 대상이 아니어서 실행되지 않았다.
