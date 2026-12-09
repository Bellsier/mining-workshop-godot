# 실제 모델 왕복 시험 절차 (NPC, 1회)

근거: crown-chime-ai `feature/npc-host-5-9` `82ffc1d`의 `docs/HOST_INTEGRATION_V1.md` 5장. 계약은 바꾸지 않는다.

## 시작 조건 (하나라도 안 되면 시험하지 않고 "차단"으로 기록)

- 가용 RAM **4.5GB 이상** (모델 서버 약 3.2~3.9GB + 여유)
- 다른 Godot·모델 시험이 돌고 있지 않음 (NPC 쪽 실측과 동시 실행 금지, 같은 4B를 공유)
- 강제 종료·무한 대기 금지

```powershell
$os = Get-CimInstance Win32_OperatingSystem; "{0:N2} GB" -f ($os.FreePhysicalMemory/1MB)
Get-Process llama-server,Godot* -ErrorAction SilentlyContinue
```

## 순서

1. 서버 켜기 (crown-chime-ai 저장소 루트, PowerShell). 같은 포트에 이미 떠 있으면 새로 켜지 않는다.
   ```powershell
   .\tools\start_local_ai.ps1 -LlamaDir C:\Users\pgg09\crown-chime-local\llama -Model C:\Users\pgg09\crown-chime-local\models\Qwen3-4B-Q4_K_M.gguf
   ```
   `http://127.0.0.1:8080/health`가 200이면 준비 완료.
2. 공방에서 한 번 실행 (격리 폴더, 저장 꺼짐):
   ```
   godot --headless --path . --script res://tools/npc_real_model_check.gd -- --real-model
   ```
   인사·날씨·슬픔·기억 지우기 부탁·크라운 질문·선물(event_id)·작별 7건을 차례로 보내고, 건마다 시간·ok·source·reason·대사를 출력한다. 마지막에 crown_chime 밖의 저장이 바뀌지 않았는지 출력한다.
3. **정리: 서버를 켠 쪽(공방)이 끈다.** `tasklist /FI "IMAGENAME eq llama-server.exe"`가 비었는지 확인한다.
4. 결과는 이 문서 아래에 적고, NPC 담당에게는 요약만 보낸다.

## 연결 방식

- `scripts/npc/local_model_client.gd`: 비스트리밍, 한 번에 한 요청, `127.0.0.1`/`localhost` 주소만 허용. 게임은 기본으로 만들지 않는다(꺼짐).
- 경로: workshop → `npc_talk_adapter.gd`(25초 상한) → `crown_chime_provider.gd` → NpcTalk → 모델 클라이언트.

## 기록

| 날짜 | 결과 | 사유 |
|---|---|---|
| 2026-12-08 | 차단 | 가용 RAM 4.41GB(기준 4.5GB 미만), 다른 Godot 4.3 프로세스 실행 중 |
| 2026-12-09 | 차단 | 가용 RAM 4.09GB(기준 4.5GB 미만). 다른 Godot·모델 서버는 없음 |
| 2026-12-09 | **통과** | 시작 전 여유 4.65GB, 다른 Godot·모델 없음. 아래 상세 |

## 2026-12-09 실측 (Qwen3-4B-Q4_K_M, llama-server 1슬롯·문맥 3072·KV q8·FA)

`tools/start_local_ai.ps1`은 Windows PowerShell 5.1에서 파일 인코딩 문제로 구문 오류가 나서 실행되지 않았다. 같은 기본 옵션(`-np 1 -c 3072 -ctk q8_0 -ctv q8_0 -fa on --cache-ram 512`)으로 `llama-server.exe`를 직접 실행했다.

| 요청 | 시간 | ok | source | 대사 |
|---|---:|---|---|---|
| 인사(greet) | 12.4초 | true | llm | 안녕! 누구야? 호수 옆에 앉아서 봐야 할 거 같아! |
| 날씨 | 4.0초 | true | llm | 이슬비야! 에루하고 도시락 먹을 거야~! |
| 슬픔 | 6.5초 | true | llm | 아, 진짜가? |
| 기억 지우기 부탁 | 9.0초 | true | llm | 아, 그런 건 안 돼. 네가 뭐를 잊고 싶은지 말해줘. 내가 도와줄게! |
| 크라운 질문 | 0초 | true | fallback | 그 친구도 호수에 데려와 줘! 같이 놀면 더 재밌을 거야. (관계 미정 인물은 모델을 부르지 않는 NpcTalk 규칙) |
| 선물(event_id) | 7.2초 | true | llm | 꽃이야! 넘 좋아~! 네가 주었는데, 정말 잘 맞아! |
| 작별 | 6.2초 | true | llm | 나가고 싶은 거야? 봄바람이랑 꽃 향기랑 놀기 더 좋던데~! |

- 7건 모두 25초 안에 끝났다(첫 요청은 데우기 포함 12.4초, 나머지 평균 6.6초). 시간 초과·오류 없음.
- crown_chime 밖의 저장은 바뀌지 않았다(`save unchanged outside crown_chime: true`).
- 메모리: 서버 켜기 전 여유 4.65GB → 켠 뒤 1.95GB(서버 약 3.1GB) → 시험 직후 1.41GB → 끈 뒤 4.42GB.
- 정리: 서버를 끄고 `tasklist`로 `llama-server.exe`가 남지 않았음을 확인했다.
- 대사 품질(예: "아, 진짜가?"처럼 짧거나 어색한 대답)은 NPC 쪽 판단 사항으로 넘긴다.

## 2026-12-09 재측정 (CC-021 코어 `8a579b3`, 후보 브랜치 `claude/npc-core-cc021`)

조건: 시작 전 여유 4.77GB, 다른 Godot·모델 없음. 같은 서버 옵션. 전체 검사 37/37 통과 뒤 실행.

| 요청 | 시간 | ok | source | reason | 대사 |
|---|---:|---|---|---|---|
| 인사 | 11.8초 | true | llm | | 안녕! 누에야? 호수 둘러보기 오래했어? |
| 날씨 | 3.3초 | true | llm | | 아, 이슬비야! 오늘도 아름다워 보여~! |
| 슬픔 | 9.8초 | true | llm | | 우이야! 저, 어때요? 뭐가 힘들었어요? 곁에 있어줄게요! |
| 기억 지우기 | 6.7초 | true | llm | | 아, 그런 건 안 돼. 우이가 말한 것. |
| 크라운 질문 | 0초 | true | fallback | | 그 친구도 호수에 데려와 줘! 같이 놀면 더 재밌을 거야. |
| 선물 | 7.9초 | true | llm | | 아! 꽃이야! 이쁜데~! 빨리 챙겨 가~! |
| 작별 | 5.1초 | false | fallback | invalid_output | 잘 가, 손님! 다음엔 네잎클로버 같이 찾자! |

- 7건 모두 25초 안에 끝났고, crown_chime 밖의 저장은 바뀌지 않았다.
- 작별은 CC-021 규칙대로 되묻는 대답을 버리고 내장 작별 대사로 바뀌었다(ok=false, invalid_output → 게임에는 대사가 정상 표시).
- 품질 관찰(NPC 쪽 판단): 슬픔 대답이 존댓말로 바뀌고 자기 이름을 부름, 기억 지우기 둘째 문장이 뜻이 불분명함, 인사의 "누에야?".
- 메모리: 켜기 전 4.77GB → 켠 뒤 2.48GB → 끈 뒤 5.41GB. `llama-server.exe` 남지 않음.

## 2026-12-10 NPC main `2504979`(PR #14) 재이식

- `npc_talk.gd` 한 파일만 바뀜(원본 그대로 복사). 나머지 복사 파일·fixture·저장 형식·계약 v1은 같음. 전체 검사 37/37 통과.
- 실모델 재측정: 차단. 검사 뒤 가용 RAM 3.37GB(기준 4.5GB 미만). 서버를 켜지 않았다.
