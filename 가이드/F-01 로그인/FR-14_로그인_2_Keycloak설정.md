# 로그인 2단계: Keycloak 설정

기준: Keycloak **26.4.7** 관리 콘솔 (`docker run ... keycloak:26.4 start-dev`로 띄운 상태). 메뉴 이름은 실제 화면의 영어 그대로 적었다.
이 문서를 끝내면 `FR-14_로그인_1_구현순서.md`의 ① 단계가 끝난다.

---

## 0. 먼저 단어 6개

| 단어 | 한 줄 뜻 | PREMIS에 대입하면 |
|---|---|---|
| **Realm (렐름)** | 사용자·역할·로그인 규칙을 담는 **독립된 상자**. 상자끼리는 서로 안 보인다 | `premis` 상자 하나를 만들어 MIS 직원 계정을 전부 여기에 넣는다 |
| **master realm** | Keycloak이 처음부터 갖고 있는 **관리자 전용 상자**. 지금 admin/admin으로 로그인한 곳 | 여기엔 아무것도 만들지 않는다. 관리자 로그인할 때만 쓴다 |
| **Client (클라이언트)** | "이 상자로 로그인해도 되는 **앱 등록증**" | React 화면(`premis-web`), 개발용 테스트 도구(`premis-dev-cli`). 나중에 Superset도 하나 |
| **Role (역할)** | 사용자에게 붙이는 **이름표** | `EXECUTIVE`, `PM`, `ACCOUNTANT`, `ADMIN` |
| **User (사용자)** | 로그인할 사람 계정 | 직원. Username = 사번 |
| **Token (토큰)** | 로그인에 성공하면 받는 **서명된 출입증**. 안에 사번·이름·역할이 적혀 있다 | React가 받아서 Spring API 호출할 때 내민다 |

비유: Keycloak = 건물 보안실, realm = 회사 하나(층), client = 출입이 허가된 문, role = 출입증 등급, token = 출입증.

**가장 흔한 실수**: master realm에 설정을 만드는 것. 작업 전에 **왼쪽 위에 `premis`가 보이는지** 매번 확인한다.

---

## 1. 전체 순서

| No | 할 일 | 메뉴 | 걸리는 시간 |
|---|---|---|---|
| 1 | realm `premis` 만들기 | Manage realms | 1분 |
| 2 | 역할 4개 만들기 | Realm roles | 3분 |
| 3 | 토큰에 "premis-api용" 표시 넣는 설정 만들기 | Client scopes | 5분 |
| 4 | 앱 등록증 2개 만들기 | Clients | 5분 |
| 5 | 5회 실패 잠금 켜기 | Realm settings → Security defenses | 1분 |
| 6 | 한국어 로그인 화면 켜기 | Realm settings → Localization | 2분 |
| 7 | 테스트 직원 계정 만들기 | Users | 10분 |
| 8 | 토큰 받아서 확인 | PowerShell | 3분 |

3번을 4번보다 **먼저** 해야 한다. 그래야 4번에서 만드는 클라이언트에 자동으로 붙는다.

---

## 2. 단계별 설정

### 단계 1. realm `premis` 만들기

1. 브라우저에서 `http://localhost:8180` → **Administration Console** → admin / admin 로그인
   (노란 띠 "temporary admin user" 경고는 로컬 개발용이라 무시해도 된다)
2. 왼쪽 메뉴 맨 위 **Manage realms** 클릭 (창이 좁으면 왼쪽 위 ☰ 버튼을 눌러야 메뉴가 보인다)
3. **Create realm** 버튼
4. 입력
   - Realm name: `premis` (소문자. 토큰 주소에 그대로 들어간다)
   - Enabled: On (기본값)
   - Resource file: 비워 둠
5. **Create**

✅ 확인: 화면 왼쪽 위 제목이 **premis**로 바뀐다. 이후 모든 단계는 이 상태에서 한다.

---

### 단계 2. 역할 4개 만들기

1. 왼쪽 **Realm roles** → **Create role**
2. Role name: `EXECUTIVE`, Description: `경영진` → **Save**
3. 다시 **Realm roles** 클릭해서 목록으로 돌아가 같은 방법으로 3개 더

| Role name | Description |
|---|---|
| `EXECUTIVE` | 경영진 |
| `PM` | PM |
| `ACCOUNTANT` | 회계 담당 |
| `ADMIN` | 시스템 관리자 |

- 대문자·철자를 정확히. DB `user_account.role`의 허용 값(D-07)과 **글자 하나까지 같아야** 한다.
- 목록에 원래 있는 `default-roles-premis`, `offline_access`, `uma_authorization`은 Keycloak 기본 역할이다. 지우지 않는다. (토큰에 같이 들어오는데, Spring에서 4개만 골라 쓰면 된다)

✅ 확인: Realm roles 목록에 4개가 보인다.

---

### 단계 3. 토큰에 "premis-api용" 표시 넣기 (Audience)

**왜 하나**: Keycloak 토큰은 기본적으로 "누구에게 쓰라고 준 토큰인지(aud)"에 우리 API 이름이 없다. Spring이 "이 토큰은 premis-api용이 맞다"를 확인하려면(D-08 IF-01) 토큰에 `premis-api`를 적어 넣어야 한다. 이 설정 묶음을 **client scope**라고 한다.

1. 왼쪽 **Client scopes** → **Create client scope**
2. 입력
   - Name: `premis-api-audience`
   - Type: **Default** ← 이걸 Default로 해야 앞으로 만드는 클라이언트에 자동으로 붙는다
   - Protocol: OpenID Connect (기본값)
   - 나머지(Display on consent screen, Include in token scope 등)는 기본값 그대로
3. **Save**
4. 저장된 화면 위쪽 탭에서 **Mappers** → **Configure a new mapper** (매퍼가 이미 있으면 **Add mapper** ▾ → **By configuration**) → 목록에서 **Audience** 선택
5. 입력
   - Name: `premis-api`
   - Included Client Audience: 비워 둠
   - Included Custom Audience: `premis-api`
   - Add to ID token: Off
   - Add to access token: **On**
6. **Save**

✅ 확인: Client scopes 목록에 `premis-api-audience`가 있고 Assigned type이 **Default**.
✅ 확인: Mappers 탭에서 `premis-api`를 다시 열었을 때 **Included Custom Audience 칸에 `premis-api`가 남아 있다**. 이 칸이 비어 있으면 매퍼는 있어도 토큰 aud에 `premis-api`가 안 들어간다(실제로 겪은 실수). 칸에 입력한 뒤 다른 곳을 누르지 않고 Save만 누르면 값이 빠질 수 있으니 저장 후 꼭 다시 열어 본다.

---

### 단계 4. 앱 등록증(Client) 2개 만들기

#### 4-1. `premis-web` — React 화면용 (실제로 쓸 것)

1. 왼쪽 **Clients** → **Create client**
2. **General settings** 화면
   - Client type: `OpenID Connect` (기본값)
   - Client ID: `premis-web`
   - Name: `PREMIS MIS 화면`
   - → **Next**
3. **Capability config** 화면

| 항목 | 값 | 이유 |
|---|---|---|
| Client authentication | **Off** (기본값) | 브라우저 앱은 비밀번호(secret)를 숨길 곳이 없어서 "공개(public) 클라이언트"로 만든다 |
| Authorization | Off | 쓰지 않음 |
| Standard flow | **체크** (기본값) | "Keycloak 화면 갔다가 돌아오는" 일반 로그인 방식 |
| Direct access grants | 체크 해제 (기본값) | 앱이 비밀번호를 직접 받는 방식. 화면용에선 금지 |
| 나머지 체크박스 | 전부 해제 | |
| PKCE Method | **S256** | 로그인 도중 코드를 가로채도 못 쓰게 하는 보호 장치 |

   → **Next**
4. **Login settings** 화면

| 항목 | 값 | 뜻 |
|---|---|---|
| Root URL | 비워 둠 | |
| Home URL | 비워 둠 | |
| Valid redirect URIs | `http://localhost:5173/*` | 로그인 끝나고 **돌아가도 되는 주소**. 여기 없는 주소로는 안 돌려보낸다 (5173 = React 개발 서버 기본 포트) |
| Valid post logout redirect URIs | `http://localhost:5173/*` | 로그아웃 후 돌아갈 주소 (F-02) |
| Web origins | `http://localhost:5173` | 이 주소의 화면이 Keycloak에 직접 요청해도 된다는 허용 (끝에 `/` 없이) |

   → **Save**

5. 저장 후 위쪽 탭 **Client scopes** 클릭 → 목록에 `premis-api-audience`가 **Default**로 붙어 있는지 확인
   - 없으면: **Add client scope** → `premis-api-audience` 체크 → **Add** ▾ → **Default**

#### 4-2. `premis-dev-cli` — 내 PC 테스트 전용

프론트가 아직 없어서, PowerShell에서 사번·비밀번호로 바로 토큰을 받아 백엔드를 테스트하기 위한 등록증이다. **운영 환경에는 만들지 않는다.**

1. **Clients** → **Create client**
2. Client ID: `premis-dev-cli`, Name: `로컬 테스트 전용` → **Next**
3. Capability config: Client authentication **Off**, Standard flow 체크 **해제**, **Direct access grants 체크** → **Next**
4. Login settings: 전부 비워 둠 → **Save**
5. 탭 **Client scopes**에서 `premis-api-audience`가 Default로 붙어 있는지 확인

✅ 확인: Clients 목록에 `premis-web`, `premis-dev-cli`가 보인다. (원래 있던 `account`, `admin-cli` 등은 기본 클라이언트이니 그대로 둔다)

---

### 단계 5. 5회 실패 시 잠금 (F-01)

1. 왼쪽 **Realm settings** → 위쪽 탭 **Security defenses** → 그 안의 탭 **Brute force detection**
2. Brute Force Mode: **Lockout permanently**
   - "permanently" = 시간이 지나도 안 풀리고 **관리자가 풀어야** 한다. D-03 F-01 "해제는 시스템 관리자가 Keycloak에서"와 맞다.
   - "Lockout temporarily"는 몇 분 뒤 자동으로 풀리는 방식이다. 팀에서 바꾸자고 하면 이걸 고른다.
3. Max login failures: `5`
4. 나머지 2칸(Quick login check milliseconds, Minimum quick login wait)은 기본값 그대로
5. **Save**

✅ 확인: 다른 탭에 갔다 와도 Lockout permanently / 5가 남아 있다.
잠긴 계정 푸는 법(나중에 필요): **Users** → 해당 사용자 → 상단에 잠김 표시와 함께 풀기 스위치가 보인다.

---

### 단계 6. 한국어 로그인 화면

1. **Realm settings** → 탭 **Localization** → 안쪽 탭 **Locales**
2. Internationalization: **On**
3. Supported locales: 목록에서 **한국어**(Korean) 추가 (English는 남겨 둠)
4. Default locale: **한국어**
5. **Save**

✅ 확인: 나중에 로그인 화면에서 틀린 비밀번호를 넣으면 한국어로 "아이디 또는 비밀번호가 올바르지 않습니다" 비슷한 문구가 나온다. 문구를 D-03과 정확히 맞추고 싶으면 같은 화면 **Realm overrides** 탭에서 바꿀 수 있다 (지금은 안 해도 됨).

---

### 단계 7. 테스트 직원 계정 만들기

아래 6개를 만든다. 사번 형식은 예시이니 팀에서 정한 형식이 있으면 그걸 쓴다. **실제 사람 이름·이메일은 쓰지 않는다** (NFR-06 합성 데이터).

| No | Username (사번) | Last name (성) | First name (이름) | Email | 역할 | 용도 |
|---|---|---|---|---|---|---|
| 1 | `E0001` | 테 | 경영 | `e0001@premis.test` | EXECUTIVE | 경영진 |
| 2 | `P0001` | 테 | 피엠 | `p0001@premis.test` | PM | PM |
| 3 | `A0001` | 테 | 회계 | `a0001@premis.test` | ACCOUNTANT | 회계 |
| 4 | `S0001` | 테 | 관리 | `s0001@premis.test` | ADMIN | 시스템 관리자 |
| 5 | `N0001` | 테 | 무역할 | `n0001@premis.test` | **없음** | 403 테스트 |
| 6 | `L0001` | 테 | 잠금 | `l0001@premis.test` | PM | 5회 잠금 테스트 |

**한 명 만드는 순서 (6번 반복)**

1. 왼쪽 **Users** → **Create new user** (사용자가 있으면 **Add user**)
2. 입력
   - Required user actions: 비워 둠
   - Email verified: **On** (이메일 확인 메일을 보내지 않게)
   - Username: `P0001`
   - Email / First name / Last name: 위 표대로
3. **Create**
4. 비밀번호 설정: 위쪽 탭 **Credentials** → **Set password**
   - Password / Password confirmation: 테스트용 비밀번호 (팀이 같이 쓸 거면 팀에서 하나로 정함)
   - Temporary: **Off** ← On이면 첫 로그인 때 비밀번호를 바꾸라고 막는다
   - **Save** → 확인 창 **Save password**
5. 역할 붙이기: 위쪽 탭 **Role mapping** → 파란 **Assign role** 버튼의 **▾ 화살표** 클릭 → **Realm roles** 선택
   - 열린 창에서 `PM` 체크 → **Assign**
   - 목록에 원래 있는 `default-roles-premis`는 모든 사용자에게 자동으로 붙는 기본 역할이다. 그대로 둔다
   - 완료 후 목록에 `default-roles-premis`와 `PM` 두 줄이 보이면 된다
   - 5번 `N0001`은 이 단계를 건너뛴다

이름 참고: 토큰의 `name`은 "First name Last name" 순서(예: `피엠 테`)로 만들어진다. 한국식 "테피엠"이 필요하면 Spring에서 `family_name` + `given_name`으로 합친다. ④ 동기화 단계에서 정하면 된다.

✅ 확인: **Users** 목록에 6명. 각 사용자 **Role mapping** 탭에 역할이 하나씩(N0001은 기본 역할만).

---

### 단계 8. 토큰 받아서 눈으로 확인

PowerShell을 열고 아래를 실행한다. `테스트비밀번호`만 단계 7에서 정한 값으로 바꾼다.

```powershell
$t = (Invoke-RestMethod -Method Post -Uri http://localhost:8180/realms/premis/protocol/openid-connect/token -Body @{grant_type='password'; client_id='premis-dev-cli'; username='P0001'; password='테스트비밀번호'}).access_token; $p = $t.Split('.')[1].Replace('-','+').Replace('_','/'); $p += '=' * ((4 - $p.Length % 4) % 4); [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($p))
```

한 줄이 어려우면 아래 세 줄을 하나씩 실행해도 같다.

```powershell
$res = Invoke-RestMethod -Method Post -Uri http://localhost:8180/realms/premis/protocol/openid-connect/token -Body @{grant_type='password'; client_id='premis-dev-cli'; username='p0001'; password='테스트비밀번호'}
```

```powershell
$res
```

```powershell
$p = $res.access_token.Split('.')[1].Replace('-','+').Replace('_','/'); $p += '=' * ((4 - $p.Length % 4) % 4); [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($p))
```

**이 명령이 하는 일**: ① `premis-dev-cli` 등록증으로 P0001의 토큰을 받고 ② 토큰 가운데 부분(내용)을 풀어서 보여준다. 토큰은 `머리.내용.서명` 세 덩어리이고, 내용은 암호화가 아니라 인코딩만 돼 있어서 이렇게 볼 수 있다. (그래서 토큰에 비밀 정보를 넣지 않는다)

출력(한 줄로 길게 나옴)에서 아래를 찾는다.

| 찾을 글자 | 기대값 | 없으면 |
|---|---|---|
| `"iss"` | `http://localhost:8180/realms/premis` | realm 이름 확인 |
| `"aud"` | `premis-api`가 포함 | 단계 3, 4의 Client scopes 탭 확인 |
| `"sub"` | 긴 무작위 문자열 | (항상 있음) DB `keycloak_sub`에 들어갈 값 |
| `"preferred_username"` | `p0001` | ⚠ 아래 참고 |
| `"name"`, `"email"` | 단계 7 입력값 | 사용자 정보 확인 |
| `"realm_access":{"roles":[...]}` | `PM` 포함 | 단계 7-5 Role mapping 확인 |

⚠ **사번이 소문자로 바뀐다**: Keycloak은 username을 항상 소문자로 저장한다. `P0001`로 만들어도 토큰에는 `p0001`이 온다. DB에 사번을 저장할 때 대문자로 바꿀지(`toUpperCase`), 사번 규칙을 처음부터 소문자로 할지 팀에서 정한다.

**자주 나는 오류**

| 화면에 나온 것 | 원인 |
|---|---|
| `invalid_grant` / `Invalid user credentials` | 비밀번호 틀림, 또는 Credentials에서 Temporary를 On으로 둠 |
| `unauthorized_client` / `Client not allowed for direct access grants` | `premis-dev-cli`에 Direct access grants 체크 안 함 |
| `Realm does not exist` | 주소의 realm 이름 오타 |
| `Account is not fully set up` | Required user actions에 뭔가 들어 있음, 또는 Temporary On |
| 연결 자체가 안 됨 | `docker ps`로 컨테이너가 떠 있는지 확인 |

역할 없는 계정도 확인: `username='N0001'`로 바꿔 실행 → `realm_access.roles`에 `PM` 같은 업무 역할이 **없어야** 정상.

---

## 3. 끝나면

- 표 8개 단계가 모두 ✅면 Keycloak 준비 끝. `FR-14_로그인_1_구현순서.md`의 ② 백엔드 단계로 넘어간다.
- 지금 설정은 컨테이너 안에만 있다. `docker rm`으로 컨테이너를 지우면 **전부 사라진다**. (`docker stop` / `docker start`는 괜찮다)
  → `FR-14_로그인_4_realm공유.md`의 realm 내보내기를 해 두면 언제든 복구되고 팀원도 같은 설정을 쓴다.
