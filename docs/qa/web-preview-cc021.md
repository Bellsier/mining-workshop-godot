# Web 미리보기 빌드 (claude/web-preview-cc021)

처음 기준은 `claude/npc-core-cc021` `117078f`(NPC 코어 CC-021 `8a579b3`)였다. 이후 `f196ca9`(NPC 코어 `2504979`)를 병합해 최종 빌드 `1af5efd`의 `build-info.json`은 `npc_core` `2504979`를 적는다(Actions 실행 48352499461, 아티팩트 16307009202, zip sha256 `89dda71a…44ad`). 게임·NPC·경제·저장 코드는 바꾸지 않았고, 워크플로 한 개와 저장 시험(`active_seconds` 비교)만 수정했다. 공개 배포는 하지 않는다.

## 바꾼 것

`.github/workflows/migration-qa.yml`:

1. push 대상 브랜치에 `claude/web-preview-cc021`를 추가했다(기존 방식과 같음). 새 워크플로는 만들지 않았다.
   - `world-qa.yml`은 원래 `claude/**`에서 돌므로, 같은 push에서 둘 다 실행된다.
   - Web 빌드는 `migration-qa`에만 있어 빌드가 겹치지 않는다.
2. 기존 "Build private Web preview" 단계 끝에서 아래 두 파일을 함께 남긴다.
   - `build-info.json`: 커밋, 브랜치, 실행 주소, Godot 버전, NPC 코어 SHA, 모델 꺼짐 표시
   - `SHA256SUMS`: index.html, index.js, index.wasm, index.pck

## 실행 순서와 통과 조건 (기존 그대로)

1. `godot` 작업이 먼저 돈다.
   - 가져오기·스크립트 확인, 이관·저장·지역·원정·터널·저장 동등성 검사를 한다.
   - 모두 통과해야 Web으로 내보내고 산출물 `mining-workshop-godot-web`(7일 보관)을 올린다.
   - 검사 하나라도 실패하면 Web 빌드는 만들어지지 않는다.
2. `web-save` 작업은 같은 빌드를 Chromium·Firefox·WebKit에서 시험한다.
   - IndexedDB 저장, 지연·거절·중단·이관·보호 저장
   - WebKit 12회 재시작
   - 메뉴 입력(960×540, 568×320, 마우스·키보드·터치)
   - 지역 이야기와 원정 새로고침
3. `visual` 작업은 Chromium 화면 촬영 결과를 남긴다.

수동 실행(workflow_dispatch)은 없다. GitHub는 이 버튼을 기본 브랜치(main)에 있는 워크플로에만 보여 주며, main 수정은 금지다. 그래서 이 브랜치에 push할 때 실행되는 방식을 쓴다. 다시 실행하려면 Actions 화면의 "Re-run jobs"를 쓰면 된다.

## 받아서 브라우저로 여는 법 (디렉터 담당)

1. Actions의 해당 실행에서 `mining-workshop-godot-web` ZIP을 받는다. 로그인이 필요하고, 7일 뒤 지워진다.
2. 압축을 풀고 `build-info.json`의 `commit`이 실행 커밋과 같은지 확인한다. `SHA256SUMS`로 파일을 대조할 수 있다.
3. 같은 폴더에서 정적 서버를 띄운다. `file://`로는 열리지 않는다.
   ```powershell
   python -m http.server 8060 --bind 127.0.0.1
   ```
   그다음 `http://127.0.0.1:8060/`을 연다. 스레드를 쓰지 않는 빌드라 COOP/COEP 헤더가 필요 없다.
4. 저장 범위
   - 주소가 다르면 저장도 다르다. 저장은 브라우저의 IndexedDB `mining-workshop-godot` → `slot:main`에 들어가고, 이 저장소는 열린 주소(origin)마다 따로 있다.
   - `127.0.0.1:8060`의 저장은 다른 사이트나 실사용 저장과 섞이지 않는다.
   - 시험이 끝나면 브라우저의 사이트 데이터 삭제로 이 주소의 저장만 지울 수 있다.
   - 처음부터 다시 하려면 포트를 바꾸거나 시크릿 창을 쓴다.

## NPC는 Web에서 이렇게 동작한다

- Web 빌드에서는 모델을 쓰지 않는다. 로컬 모델 클라이언트는 게임에서 기본으로 꺼져 있고 켜는 설정도 없다.
- 그래서 우이는 NpcTalk 내장 대사, 길잡이는 게임 대사로 답한다.
- 실제 모델 연동은 Windows에서 공방이 테스트 도구로만 확인한다([npc-real-model](npc-real-model.md)). 이번 Web 빌드에서는 확인하지 않는다.
- 우이는 아직 월드에 배치되지 않았다. 브라우저에서 대화할 수 있는 NPC는 길잡이뿐이다.

## GitHub Pages 설계 (만들지 않음, 켜지 않음)

공개 배포는 별도 명시 승인 전이라 워크플로 파일도 만들지 않았다. 승인되면 아래처럼 한다.

- 새 워크플로 `web-preview-pages.yml`을 만든다.
  - 트리거: `workflow_dispatch`만(입력: 대상 run id). main에 있어야 버튼이 나오므로 main 반영 승인이 함께 필요하다.
  - 작업 순서
    1. 대상 run의 `godot`·`web-save` 결과가 모두 success가 아니면 멈춘다.
    2. 그 run의 `mining-workshop-godot-web`을 받는다.
    3. `build-info.json`의 commit이 run의 head SHA와 같은지 확인한다.
    4. `actions/upload-pages-artifact` → `actions/deploy-pages`(environment `github-pages`, 필수 승인자 지정)로 배포한다.
  - 권한: `pages: write`, `id-token: write`만.
- 공개 범위: Pages는 저장소가 공개든 비공개든 주소를 아는 누구나 볼 수 있다. 접근 제한 Pages는 Enterprise Cloud 기능이다. 따라서 Pages 배포는 공개 배포와 같다.
- 저장 격리 위험: 모든 프로젝트 Pages는 `bellsier.github.io` 한 origin을 같이 쓴다.
  - 기존 JS 사이트나 정식 Godot 빌드가 같은 origin에 있으면, 미리보기가 같은 `mining-workshop-godot` / `slot:main`을 읽고 쓴다. 즉 실사용 저장을 덮을 수 있다.
  - 대안 1 (권장): 미리보기는 공개 배포 없이 위 로컬 방식으로만 연다.
  - 대안 2: 미리보기 전용 별도 저장소나 도메인을 쓴다. 저장소 생성은 승인이 필요하다.
  - 대안 3: 미리보기 빌드만 DB 이름을 바꾼다(예: `mining-workshop-godot-preview`). 저장 로직 변경이라 승인이 필요하며 이번에는 하지 않았다.
