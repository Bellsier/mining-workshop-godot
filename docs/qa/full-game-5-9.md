# 5~9차 통합 후보 검증 (2026-12-08~09)

`integration/full-game-5-9`는 `integration/full-game-4` `99f47d6`에서 시작했다. 병합·배포하지 않은 후보다.

- 검증 환경: 이 노트북의 Godot 4.4.1(Windows). 실행마다 새 임시 APPDATA·XDG_DATA_HOME을 썼고, 실제 사용자 저장은 열지 않았다.
- 예외: 첫 화면 촬영 1회는 격리 없이 실행했다. 저장을 끈 상태였고, 사용자 폴더에는 로그와 셰이더 캐시만 쓰였다(저장 파일 변경 없음, 직접 확인).

## 단계별 결과

| 단계 | 커밋 | 상태 | 내용 |
|---|---|---|---|
| 5차 NPC 실제 공급자 | `baf71cc` | 완료 (실제 모델 2026-12-09 통과) | NpcTalk·규칙 4종·우이 데이터를 수정 없이 복사([SOURCE](../../scripts/npc/crown_chime/SOURCE.md)). 어댑터 → 공급자 → NpcTalk. 우이는 NpcTalk 내장 대사, 길잡이는 게임 대사, 미등록 NPC는 bad_request. 25초 상한을 양쪽에 맞춤. `state.crown_chime`은 확정 로드 때 읽고 state_dirty 뒤 저장 때만 씀 |
| 6차 청사진 반영 | `cc8a6a2` | 완료 | 합의 값 고정(`blueprint_guard_test`), 근거 없는 항목 목록 → [blueprint-v3-coverage](blueprint-v3-coverage.md) |
| 7차 NPC 문맥 | `7b0af10` | 완료 | 위치·게임 날짜·일수만 전달(날씨 없음). 생각 중 한 번 더 누르면 멈춤, 저장 불변. 행동 전달은 [제안서](npc-context-extension-proposal.md)만 |
| 8차 가독성·조작 | `a19a663` | 완료 / 터치 미검증 | 네 해상도 촬영, 생각 중 표시 유지, 568×320 잘림 해소 → [readability-8](readability-8.md) |
| 9차 전체 흐름 | `11e5480` | 완료 / 사람 조작 미검증 | 전체 흐름 한 번에, 강제 종료, 슬롯, 성능 → 아래 |

## 자동 검증 (모두 통과, 2026-12-09 마지막 커밋 기준)

- CI 검사와 이전 신규 검사 35종, `blueprint_guard_test`, `full_flow_9_test`: **37/37 통과**.
- `npc_contract_fixture_test`: NPC 담당 공용 fixture 18건(crown-chime-ai `82ffc1d`)을 게임 전체 경로로 확인. 건마다 다음을 함께 확인했다.
  - 저장 불변
  - 상태가 바뀐 경우에는 crown_chime 기록과 재로드
  - 슬롯 격리, 모델 클라이언트 규칙
- `full_flow_9_test`(20개 확인): 시작 → 채굴 → 제작 → 판매 → 연구 → 터널(절반에서 재시작) → 6시간 휴식 → NPC 두 명 대화 → 이야기 단서 → 네 지역 → 두 엔딩 → 귀환·후속·서리 고원 방문.
  - 단계마다 저장을 다시 불러와 비교했다. `ticket_elapsed`는 로드 때마다 일부러 초기화되므로 제외했다.
  - 골드·재고 음수 없음, 거절된 판매·제작·구매는 아무것도 가져가지 않음, 이중 결제·이중 지급 없음.
- 강제 종료(`tools/abnormal_exit_check.sh`): 저장을 계속하는 중에 2.5~6.1초 사이 여섯 시점에 강제 종료했다.
  - 다음 시작에서 6/6 모두 정상 로드됐고, 종료 직전 저장값과 정확히 같았다.
- 1,024 미리보기 슬롯 1·2·3(`large_world_disk_test`): 통과.
- 장시간(`world_long_run_bench --check`, 36,000프레임): 노드·객체·메모리 누적 없음.

## 성능 (OpenGL 창 1280×720, 같은 시드·경로, `chunk_route_bench`)

| 세계 | 방식 | 청크 갱신 중앙값 | 청크 갱신 최대 | 프레임 간격 중앙값 | 프레임 간격 최대 |
|---|---|---:|---:|---:|---:|
| 256 | 한 번에 | 2.2ms | 44.3ms | 17.3ms | 146ms |
| 1,024 | 한 번에 | 14.5ms | 41.7ms | 21.9ms | 61ms |
| 256 | 나눠서 | 2.3ms | 43.5ms | 16.6ms | 152ms |
| 1,024 | 나눠서 | 6.2ms | 17.3ms | 18.3ms | 31ms |

- 저장 크기는 약 3.3KB로 같았고, 최대 활성 청크는 16, 캐시는 36이었다.
- 1,024는 나눠서 처리할 때 끊김이 가장 적다.
- 256의 최대 간격(146~152ms)은 처음 몇 프레임의 준비 시간으로 보이며, 이번 변경과 무관하다.

## 실제 창·입력

- OpenGL 창에서 네 해상도 화면 촬영(스크립트 입력).
- 사람이 직접 하는 조작은 하지 않았다 → [사용자 수락 점검표](user-acceptance-5-9.md).

## 실제 4B 모델 왕복 (2026-12-09 통과)

- 게임 전체 경로로 7건을 보내 모두 25초 안에 답을 받았다. 6건은 모델(llm), 크라운 질문 1건은 규칙대로 내장 대사였다.
- 첫 요청은 12.4초(데우기 포함), 나머지 평균 6.6초. crown_chime 밖의 저장은 바뀌지 않았다.
- 상세: [npc-real-model](npc-real-model.md)

## 차단·미검증

| 항목 | 사유 |
|---|---|
| 가로 터치 | `--touch`로도 터치 화면으로 인식되지 않아 이 노트북에서 재현 불가 |
| Web·WebKit | 내보내기 템플릿·브라우저 없음(설치 금지) |
| 사람의 Windows 조작, 모바일 실기 | 점검표로 넘김 |
| GitHub CI | `integration/**` push는 워크플로 대상이 아님 |

## 실행 명령

```powershell
& "C:\Users\pgg09\crown-chime-local\godot441\Godot_v4.4.1-stable_win64.exe" --path "C:\Users\pgg09\Documents\ChatGPT\게임 제작\mining-workshop-integration-5-9" -- --world-1024 --preview-slot=3
```

- 단일 검사: `godot --headless --path . --fixed-fps 60 --script res://tools/full_flow_9_test.gd`
- 강제 종료: `GODOT=<godot 경로> tools/abnormal_exit_check.sh`
