# 로그인 4단계: Keycloak realm 설정 공유

`FR-14_로그인_1_구현순서.md`의 **③ 단계**. 앞 단계(`FR-14_로그인_3_백엔드토큰검증.md`)가 끝나고 `me-test.ps1` 확인이 모두 통과한 상태에서 시작한다.
이 문서의 스크립트와 명령은 실제로 돌려 확인했다: 내 Keycloak에서 내보낸 파일을 빈 Keycloak(포트 8181)에 가져와 p0001 토큰 발급, aud `premis-api`, 역할 PM, n0001 역할 없음, 5회 실패 잠금·한국어 설정까지 들어오는 것을 봤다.

---

## 0. 이번 단계에서 하는 일

### 개념

- 지금까지 관리 콘솔에서 클릭으로 만든 설정(realm `premis`, 역할 4개, 클라이언트 2개, aud 매퍼, 5회 잠금, 한국어, 테스트 계정 6개)은 **내 PC의 Docker 컨테이너 안에만** 있다. 팀원 PC에는 없다.
- **내보내기(export)**: 설정을 JSON 파일 하나로 뽑는다.
- **가져오기(import)**: Keycloak을 처음 띄울 때 그 파일을 읽어 똑같은 realm을 만든다.
- 파일을 저장소 `infra/keycloak/realm-premis.json`에 올리면, 팀원은 명령 한 줄로 나와 **똑같은** Keycloak을 띄운다. 클릭 실수(TS-01의 "aud 칸이 비어 있었다" 같은 것)도 다시 안 생긴다.

```
내 PC Keycloak ──(1) realm-export.ps1──▶ infra/keycloak/realm-premis.json ──(2) PR──▶ develop
                                                                              │
팀원 PC ◀──(3) docker run ... --import-realm (README의 명령 한 줄)──────────────┘
```

### 왜 스크립트를 쓰나 (직접 해 보고 안 된 방법)

| 방법 | 결과 |
|---|---|
| `kc.sh export` 명령 (처음 `FR-14_로그인_1_구현순서.md`에 적었던 것) | Keycloak이 켜져 있으면 `Database may be already in use`로 실패한다. 끄면 컨테이너 안에서 명령을 돌릴 수 없다 |
| 관리 콘솔 Realm settings → Action → **Partial export** | 동작하지만 **테스트 계정이 빠진다** |
| `realm-export.ps1` (이 폴더) | Partial export와 같은 내용 + 테스트 계정(이름·이메일·역할·비밀번호)을 붙여 한 파일로 저장 |

### 세 방법이 어떻게 다른가 (기술 선택 근거)

**먼저: "내보내기"가 하는 일**

Keycloak은 콘솔에서 클릭한 설정(역할, 클라이언트, 계정 등)을 **자기 DB**에 저장한다. 지금 로컬에서는 그 DB가 컨테이너 안의 **H2 파일 하나**다.
내보내기는 이 DB 내용을 읽어 JSON 파일 하나로 옮겨 적는 일이다. 세 방법의 차이는 **누가 DB를 읽느냐**다.

**① `kc.sh export` 명령 — 실패**

- 이 명령은 Keycloak 서버와 **별개의 프로그램**을 하나 더 실행해서 H2 파일을 **직접** 연다.
- H2 파일은 **한 번에 한 프로그램만** 열 수 있다. 엑셀 파일을 누가 열고 있으면 "다른 사용자가 사용 중"이 뜨는 것과 같다.
- 이미 Keycloak 서버가 파일을 열고 있으니 두 번째 프로그램은 거절당한다 → `Database may be already in use`.
- 서버를 끄면 되지 않나? 이 컨테이너는 Keycloak 서버가 곧 컨테이너 자체라서, 서버를 끄면 컨테이너도 꺼지고 꺼진 컨테이너 안에서는 명령을 실행할 수 없다.
- 데이터를 꺼내 다른 컨테이너에서 돌리는 우회 방법도 있지만 단계가 많아 쓰지 않았다.

**② 관리 콘솔 Partial export — 되지만 계정이 빠짐**

- 콘솔 버튼은 **켜져 있는 서버에게 "설정을 달라"고 요청**한다. 파일을 여는 건 서버 자신이라 잠금 문제가 없다.
- 다만 Keycloak은 이 버튼으로 **사용자 계정을 일부러 내보내지 않는다.** 버튼 하나로 전 직원 계정이 파일로 새어 나가는 것을 막는 보안 설계다. 클라이언트 비밀값도 `**********`로 가려서 내보낸다.
- 그래서 역할·클라이언트·잠금 규칙은 들어오지만, 팀원이 받아서 띄우면 **로그인할 계정이 하나도 없다.**

**③ `realm-export.ps1` — 선택한 방법**

②와 같은 통로(서버에게 요청하는 관리 API)를 쓰고, 빠진 부분을 채운다.

| 순서 | 스크립트가 하는 일 | 왜 |
|---|---|---|
| 1 | 관리자(admin)로 서버에 로그인 | 관리 API를 쓰려면 관리자 토큰이 필요 |
| 2 | ②와 같은 Partial export 요청 | 역할·클라이언트·aud·잠금·한국어 설정 |
| 3 | 사용자 목록 요청 (아이디·이름·이메일·역할) | ②에서 빠진 계정 채우기 |
| 4 | 비밀번호는 **입력받은 테스트 비밀번호로** 새로 넣음 | 관리자도 기존 비밀번호는 볼 수 없다. Keycloak은 비밀번호를 되돌릴 수 없는 형태(해시)로만 저장한다 |
| 5 | 2칸 들여쓰기로 정리해 저장 | PowerShell 기본 출력은 공백이 너무 많아(221KB → 86KB), 저장소에서 바뀐 내용을 읽기 어렵다 |

**고른 기준**

| 기준 | ① kc.sh | ② 콘솔 | ③ 스크립트 |
|---|---|---|---|
| Keycloak을 켠 채로 된다 | ✗ | ○ | ○ |
| 팀원이 받자마자 로그인할 수 있다 (계정 포함) | ○ | ✗ | ○ |
| 설정을 바꾼 뒤 다시 내보내기 쉽다 | △ | △ (계정을 손으로 추가) | ○ (명령 한 줄) |
| 추가 설치가 없다 | ○ | ○ | ○ |

**감수한 것**: 테스트 비밀번호가 파일에 그대로 들어간다. 그래서 "다른 곳에서 쓰는 비밀번호는 넣지 않는다, 로컬 전용, 운영에는 이 파일을 쓰지 않는다"를 2단계에 적어 두었다.

### 브랜치

지금 브랜치 `feature/FR-14/login`에서 그대로 한다. 이미 올린 `fix: 테스트 중 403 에러 수정` 커밋과 이번 커밋이 **다음 PR 하나**로 develop에 들어간다.
develop에는 아직 `Role_` 오타가 있는 코드가 들어가 있다(PR #7). 이 PR이 병합되기 전까지 develop을 받은 팀원은 실제 토큰으로 403을 볼 수 있으니, 이 단계를 오래 끌지 않는다.

### 표시 규칙

| 표시 | 뜻 |
|---|---|
| `[새 파일]` | 없던 파일을 새로 만들었다. 블록 첫 줄에 전체 경로 |
| `[전체 교체]` | 기존 내용을 모두 바꿨다 |

표시 주석(`<!-- [새 파일] ... -->`)은 이 기록에만 있고 저장소 파일에는 없다.

### 바꿀 파일

경로는 모두 저장소 폴더 `C:\Users\Jackbongmin\Documents\GitHub\PREMIS\` 기준이다.

| No | 파일 전체 경로 | 역할 | 표시 |
|---|---|---|---|
| 1 | `infra/keycloak/realm-premis.json` | realm 설정 (지금은 `{}`만 있음) | 전체 교체 (스크립트가 씀, 손으로 고치지 않음) |
| 2 | `infra/keycloak/README.md` | 팀원용 실행 방법 | 새 파일 |

```
PREMIS/                         ← C:\Users\Jackbongmin\Documents\GitHub\PREMIS
├─ backend/                     ← IntelliJ에서 여는 폴더 (이번엔 안 건드림)
└─ infra/
   └─ keycloak/
      ├─ realm-premis.json      ✏️ 1
      └─ README.md              🆕 2
```

`infra`는 `backend` 바깥이라 IntelliJ에서 `backend`만 열었다면 **보이지 않는다**. 이 단계는 파일 탐색기와 PowerShell로 한다.

---

## 1. 시작 전 확인

```powershell
cd C:\Users\Jackbongmin\Documents\GitHub\PREMIS
```

```powershell
git branch --show-current
```

✅ `feature/FR-14/login`

```powershell
git status --short
```

✅ 아무것도 안 나온다. (`application-local.yml`은 Git 제외 파일이라 안 보이는 게 정상) 무언가 나오면 멈추고 무엇인지 먼저 확인한다.

**팀원이 develop에 새로 올린 게 있는지** 확인한다 (팀 규칙: 작업 전 최신 develop 확인).

```powershell
git fetch origin
```

```powershell
git log --oneline HEAD..origin/develop
```

✅ `Merge pull request #7 ...` 한 줄만 나오면 새로 들어온 것이 없다 (#7은 내 브랜치를 합친 기록이라 내용이 같다). 다른 커밋이 보이면 아래로 먼저 합친다.

```powershell
git merge origin/develop
```

Keycloak이 켜져 있는지 확인한다.

```powershell
docker ps --filter name=premis-keycloak
```

✅ `premis-keycloak` 줄에 `Up`. 없으면 `docker start premis-keycloak` 후 30초 기다린다.

---

## 2. 내보내기

```powershell
cd "C:\Users\Jackbongmin\Documents\GitHub\chore_finalProjectDocs\가이드\F-01 로그인"
```

```powershell
powershell -ExecutionPolicy Bypass -File .\realm-export.ps1
```

`테스트 비밀번호:`를 물으면 **모든 테스트 계정이 함께 쓸 비밀번호**를 하나 정해 입력한다 (화면에는 `****`로 보인다).

- 이 값은 저장소 파일에 **그대로** 들어가 팀원 모두가 본다. 다른 곳에서 쓰는 비밀번호는 절대 넣지 않는다.
- 합성 테스트 계정이고 로컬 전용이라 괜찮다 (NFR-06). 운영 Keycloak에는 이 파일을 쓰지 않는다.
- 내 PC Keycloak의 기존 비밀번호는 바뀌지 않는다. 파일에만 들어간다. (내 PC에서 `me-test.ps1`을 쓸 때는 원래 비밀번호 그대로)

✅ 확인: 아래처럼 나오면 성공. 파일은 `C:\Users\Jackbongmin\Documents\GitHub\PREMIS\infra\keycloak\realm-premis.json`에 저장된다 (기존 `{}`를 덮어씀).

```
[4] 저장했습니다: C:\Users\Jackbongmin\Documents\GitHub\PREMIS\infra\keycloak\realm-premis.json
    realm       : premis
    역할        : EXECUTIVE, ADMIN, PM, ACCOUNTANT
    클라이언트  : premis-dev-cli, premis-web
    잠금 규칙   : 5회 실패 시 잠금 (영구 잠금: True)
    테스트 계정 : 6개
      - a0001    테스트회계  ACCOUNTANT
      - e0001    테스트경영  EXECUTIVE
      - l0001    테스트잠금  PM
      - n0001    테스트무역할  (업무 역할 없음)
      - p0001    테스트피엠  PM
      - s0001    테스트관리  ADMIN

[통과] 저장 끝. 처음 공유하는 거면 로그인_4 가이드 3단계(가져오기 확인)로 갑니다.
```

이름은 내 Keycloak에 들어 있는 값 그대로 나온다. 위와 달라도 괜찮다. **역할 칸이 위 표와 같은지**만 본다.

---

## 3. 가져오기 확인 (팀원 PC와 같은 상황 만들기)

**개념**: 파일이 제대로인지는 "빈 Keycloak에 가져와서 토큰이 나오는가"로 확인한다. 내 기존 컨테이너(8180)는 건드리지 않고, **확인용 컨테이너를 8181로 잠깐** 띄웠다가 지운다.

### 3-1. 확인용 Keycloak 띄우기

반드시 저장소 폴더에서 실행한다 (`${PWD}`가 지금 폴더 주소로 바뀐다).

```powershell
cd C:\Users\Jackbongmin\Documents\GitHub\PREMIS
```

```powershell
docker run -d --name premis-keycloak-check -p 8181:8080 -e KC_BOOTSTRAP_ADMIN_USERNAME=admin -e KC_BOOTSTRAP_ADMIN_PASSWORD=admin -v "${PWD}\infra\keycloak:/opt/keycloak/data/import" quay.io/keycloak/keycloak:26.4 start-dev --import-realm
```

30초쯤 기다린 뒤 가져오기가 됐는지 로그로 본다.

```powershell
docker logs premis-keycloak-check | Select-String "imported"
```

✅ `Realm 'premis' imported`가 보인다.

### 3-2. 토큰 받아 보기

```powershell
cd "C:\Users\Jackbongmin\Documents\GitHub\chore_finalProjectDocs\가이드\F-01 로그인"
```

```powershell
powershell -ExecutionPolicy Bypass -File .\me-test.ps1 -Username p0001 -Realm http://localhost:8181/realms/premis
```

비밀번호는 **2단계에서 정한 테스트 비밀번호**.

✅ 확인 (**[1]·[2]만 본다**)
- `[1]` 토큰 받음
- `[2]` 업무 역할 `PM`, 사용처(aud)에 `premis-api`
- `[3]`은 401(또는 "백엔드에 연결할 수 없습니다")이 나와도 정상이다. 내 서버는 8180 Keycloak이 발급한 토큰만 믿도록 설정돼 있어서 8181 토큰은 거절한다. 발급처(iss) 검사가 잘 되고 있다는 뜻이다.

`-Username n0001`로도 한 번 해서 `업무 역할 : (없음)`이 나오는지 본다.

### 3-3. 확인용 컨테이너 지우기

```powershell
docker rm -f premis-keycloak-check
```

✅ `premis-keycloak-check`가 출력되면 삭제 완료.

```powershell
docker ps --filter name=premis-keycloak
```

✅ 내 `premis-keycloak`은 `Up`으로 그대로 있다.

---

## 4. 팀원용 실행 방법 (README)

📁 `infra/keycloak/README.md`

1. 파일 탐색기 주소창에 `C:\Users\Jackbongmin\Documents\GitHub\PREMIS\infra\keycloak` 입력 → Enter
2. 빈 곳 우클릭 → **새로 만들기 → 텍스트 문서** → 이름을 `README.md`로 (확장자 `.txt`가 남지 않게. 안 보이면 탐색기 **보기 → 표시 → 파일 확장명** 체크)
3. 메모장으로 열어 아래 내용으로 작성 (첫 줄 표시 주석은 파일에 넣지 않음)
4. 저장 (Windows 11 메모장은 UTF-8이 기본. 아래쪽 상태 표시줄에 `UTF-8`인지 확인)

`<테스트 비밀번호>`처럼 비밀번호를 README에 적지 않는다. 팀 단톡으로 알린다.

````markdown
<!-- [새 파일] infra/keycloak/README.md -->
# 로컬 Keycloak 실행

`realm-premis.json`에 로컬 개발용 realm `premis`가 들어 있다.
역할(EXECUTIVE·PM·ACCOUNTANT·ADMIN), 클라이언트(premis-web, premis-dev-cli), 토큰 aud(premis-api), 5회 실패 잠금, 테스트 계정 6개.
운영 환경에서는 쓰지 않는다. premis-dev-cli와 테스트 계정은 로컬 전용이다.

## 처음 실행

Docker Desktop을 켜고, 저장소 루트(PREMIS 폴더)에서 PowerShell로 실행한다.

```powershell
docker run -d --name premis-keycloak -p 8180:8080 -e KC_BOOTSTRAP_ADMIN_USERNAME=admin -e KC_BOOTSTRAP_ADMIN_PASSWORD=admin -v "${PWD}\infra\keycloak:/opt/keycloak/data/import" quay.io/keycloak/keycloak:26.4 start-dev --import-realm
```

- 30초쯤 뒤 http://localhost:8180/realms/premis 가 열리면 준비 완료
- 관리 콘솔: http://localhost:8180 (admin / admin, 로컬 전용)

## 다음부터

PC를 다시 켜면 컨테이너가 꺼져 있다.

```powershell
docker start premis-keycloak
```

## 테스트 계정

| 아이디 | 역할 | 용도 |
|---|---|---|
| e0001 | EXECUTIVE | 경영진 |
| p0001 | PM | PM |
| a0001 | ACCOUNTANT | 회계 |
| s0001 | ADMIN | 시스템 관리자 |
| n0001 | 없음 | 역할 없는 계정 (403 확인용) |
| l0001 | PM | 5회 실패 잠금 확인용 |

비밀번호는 모두 같고, 팀 단톡에 공지한 값을 쓴다.

## 백엔드와 같이 쓰기

`backend/src/main/resources/application.yml`의 기본 발급처가 `http://localhost:8180/realms/premis`다. 포트를 바꾸면 백엔드 실행 설정에 환경 변수 `KEYCLOAK_ISSUER`도 같이 바꾼다.

## realm 설정을 바꿨다면

콘솔에서 바꾼 설정은 내 컨테이너에만 남는다. 팀과 맞추려면 `realm-premis.json`을 다시 내보내 PR로 올린다.
이미 만든 컨테이너는 파일이 바뀌어도 다시 읽지 않는다. 새 파일을 반영하려면 `docker rm -f premis-keycloak`으로 지우고 처음 실행부터 다시 한다.
````

테스트 계정 표가 2단계 출력의 역할과 같은지 한 번 본다.

---

## 5. 커밋·push·PR

```powershell
cd C:\Users\Jackbongmin\Documents\GitHub\PREMIS
```

```powershell
git status --short
```

✅ 두 줄: ` M infra/keycloak/realm-premis.json`, `?? infra/keycloak/README.md`

`git add`에는 파일을 하나씩 적는다 (`git add .`은 다른 파일까지 들어갈 수 있어 비추).

```powershell
git add infra/keycloak/realm-premis.json
```

```powershell
git commit -m "chore: Keycloak realm 설정 파일 추가"
```

```powershell
git add infra/keycloak/README.md
```

```powershell
git commit -m "docs: 로컬 Keycloak 실행 방법 추가"
```

올리기 전에 Git 제외 파일 목록을 한 번 본다.

```powershell
git status --short --ignored
```

✅ `!!`로 보이는 건 `application-local.yml`, `build/`, `.gradle/`, `.idea/` 같은 원래 제외 대상뿐이다.

```powershell
git push
```

✅ 마지막 줄에 `feature/FR-14/login -> feature/FR-14/login`.

### PR 만들기 (GitHub 웹)

PR #7은 이미 병합돼 닫혔으므로 **새 PR**을 만든다. 같은 브랜치에서 새 PR을 여는 것은 문제없다.

1. GitHub 저장소 → **Pull requests → New pull request**
2. **base: `develop`** ← compare: `feature/FR-14/login`
3. ✅ 커밋 3개가 보인다: `fix: 테스트 중 403 에러 수정`, `chore: Keycloak realm 설정 파일 추가`, `docs: 로컬 Keycloak 실행 방법 추가`. 바뀐 파일 3개.
4. 제목: `chore: Keycloak realm 설정 파일 추가`
5. 본문 (팀 규칙: 작업 내용·테스트 방법·관련 WBS)

```
## 작업 내용
- 로컬 개발용 Keycloak realm(premis) 설정을 infra/keycloak/realm-premis.json으로 추가
  - 역할 4개, 클라이언트 premis-web(PKCE)·premis-dev-cli(로컬 테스트용), 토큰 aud premis-api, 5회 실패 영구 잠금, 한국어, 테스트 계정 6개
- infra/keycloak/README.md에 실행 방법 추가 (docker run 한 줄)
- KeycloakRoleConverter 권한 이름 수정 (Role_PM → ROLE_PM). #7 병합 후 실제 토큰으로 호출하면 역할이 있어도 403이 나던 문제

## 테스트 방법
- 빈 Keycloak(포트 8181)에 --import-realm으로 가져온 뒤 p0001 토큰 발급, aud에 premis-api·역할 PM 확인, n0001은 업무 역할 없음 확인
- 로컬 Keycloak 토큰으로 GET /api/me: PM 200, 역할 없음 403, 토큰 없음·위조 토큰 401

## 참고
- 테스트 계정 비밀번호는 단톡 공지
- 운영 Keycloak에는 쓰지 않음 (운영 방식은 D-05 인프라 안건에서 결정)

## 관련
- WBS: FR-14 SSO 로그인 / F-01
```

6. 오른쪽 **Reviewers**에 팀원 1명 이상 → **Create pull request**
7. 팀 단톡: PR 링크 + "develop에서 실제 토큰 쓰면 403 나는 문제도 같이 고쳤습니다" + 테스트 비밀번호

✅ 확인: `realm-premis.json`은 약 2,800줄이 추가된 것으로 보인다. 내보낸 설정 전체라 정상이다.

---

## 6. 안 될 때

| 화면에 나온 것 | 원인과 해결 |
|---|---|
| `git log HEAD..origin/develop`에 #7 말고 다른 커밋 | 팀원이 develop에 새로 올렸다. `git merge origin/develop` 후 진행. 충돌이 나면 멈추고 물어본다 |
| `realm-export.ps1`에서 `[실패] Keycloak에 연결할 수 없습니다` | `docker start premis-keycloak` → 30초 뒤 다시 |
| `realm-export.ps1`에서 빨간 오류 `401` | 로컬 관리자 계정이 admin/admin이 아니다. 컨테이너를 처음 만들 때 넣은 값 확인 |
| `realm-export.ps1`에서 `[실패] 폴더가 없습니다` | 저장소 위치가 다르다. `-OutFile "실제경로\infra\keycloak\realm-premis.json"`을 붙여 실행 |
| 확인용 컨테이너에서 `port is already allocated` | 8181을 다른 프로그램이 쓴다. `-p 8182:8080`으로 바꾸고 me-test의 `-Realm` 주소도 8182로 |
| `docker logs`에 `imported`가 없음, `/realms/premis`가 404 | `-v` 경로가 틀렸다. `C:\Users\Jackbongmin\Documents\GitHub\PREMIS`에서 실행했는지 확인. 지우고(`docker rm -f premis-keycloak-check`) 다시 |
| 확인용 Keycloak에서 `invalid_grant` | 2단계에서 정한 테스트 비밀번호가 아니라 원래 비밀번호를 넣었다 |
| `git push`에서 `rejected` | 원격 브랜치에 내가 모르는 커밋이 있다. `git pull`로 받은 뒤 다시 push |
| GitHub에 커밋이 3개보다 많이 보임 | base가 `main`으로 돼 있다. `develop`으로 바꾼다 |

---

## 7. 이 단계가 끝나면 (F-01 남은 일)

| 순서 | 할 일 | 상태 | 막힌 이유 |
|---|---|---|---|
| ③ | 이 문서 (realm 공유 PR) | 진행 | 없음 |
| ④ | 로그인 사용자 DB 저장 (`user_account` 동기화, D-08 IF-02) → `FR-14_로그인_5_사용자동기화.md` | 다음 | 없음. 공용 DB에 표가 이미 있음 (12/17 확인) |
| ⑤ | 프론트 로그인 화면 (keycloak-js) | 대기 | develop에 `frontend/src/auth/keycloak.js`, `AuthProvider.jsx`, `routes/ProtectedRoute.jsx` 등 **빈 파일 뼈대만** 있고 `package.json`이 없다. 확장자가 `.jsx`라 React(JavaScript)로 보이지만, Vite 프로젝트를 누가 만들지 정해야 한다 |
| ⑥ | F-02 로그아웃, F-03 토큰 재발급 | 대기 | ⑤ 다음 |
| ⑦ | Superset SSO | 대기 | MIS 안 임베드만 할지, Superset 직접 로그인까지 할지 결정 필요 |
