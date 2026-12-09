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
