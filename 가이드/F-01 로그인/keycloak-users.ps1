# 로컬 Keycloak realm premis의 계정을 사번 규칙(입사년도 2자리 + 그해 순번 4자리)에 맞게 정리한다.
#  1) 예전 테스트 계정(e0001, p0001, a0001, s0001, n0001, l0001)을 지운다
#  2) 아래 $users 16명을 만든다 (이미 있으면 덮어씀)
#     - 더미 10명의 id는 공용 DB user_account.keycloak_sub 값 그대로 → 로그인하면 더미 행과 연결됨
#  3) 만든 결과를 다시 읽어 id·역할을 확인한다
# 사용: powershell -ExecutionPolicy Bypass -File .\keycloak-users.ps1
param(
    [string]$KeycloakUrl = "http://localhost:8180",
    [string]$Realm = "premis",
    [Security.SecureString]$TestPassword
)

$ErrorActionPreference = "Stop"

# 사번, 성, 이름, 역할(없으면 ""), Keycloak id(= 토큰 sub)
$users = @(
    @("120001", "한", "도윤", "EXECUTIVE",  "a7e55b10-da58-5405-904a-960936ed8c65"),
    @("150001", "서", "지안", "EXECUTIVE",  "6eb2b095-6025-520b-a6c8-976d6d3dbdc9"),
    @("170001", "임", "시우", "PM",         "c730c810-f864-5660-9b63-eb8b5ca3e772"),
    @("180001", "윤", "서아", "ACCOUNTANT", "9a79ff23-f423-5571-9fe0-7ef259b3126a"),
    @("190001", "오", "하린", "PM",         "3fc4ab4a-79e9-5d26-bcae-bdd03a2576a6"),
    @("200001", "문", "태오", "ADMIN",      "25bcf32c-98a7-5d36-8243-91eb4cf4fb6b"),
    @("210001", "장", "하준", "ACCOUNTANT", "86c51359-f1fc-595f-b78e-604e3d1cbeaf"),
    @("210002", "신", "유찬", "PM",         "6a68f9f2-1eee-54d8-bb2b-b8b416c5299d"),
    @("230001", "배", "수민", "ADMIN",      "29c540b6-53d9-58d6-a528-3e87720ef54c"),
    @("240001", "권", "나은", "PM",         "b06ce089-86d3-512a-9cc2-9ec867543481"),
    @("260001", "김", "암",   "EXECUTIVE",  "aae1616d-5ebf-4c3d-8650-661e927d9254"),
    @("260002", "김", "주형", "PM",         "a0da2e5b-95b0-4f99-b0f0-ac8c1a021fd2"),
    @("260003", "이", "관용", "ACCOUNTANT", "cd8ae74e-9dd3-40b4-94f9-ca7dac713bea"),
    @("260004", "백", "종민", "ADMIN",      "79eeb9dd-8f00-4414-b6e4-2836ed9f60f1"),
    @("269001", "테스트", "무역할", "",     "ab986606-49c5-44e5-b8c8-235cf7ef0d48"),
    @("269002", "테스트", "잠금", "PM",     "6ae29401-a391-42ed-8a94-372b01f62764")
)
$oldUsers = @("e0001", "p0001", "a0001", "s0001", "n0001", "l0001")

if (-not $TestPassword) {
    $TestPassword = Read-Host "테스트 비밀번호 (realm 내보내기 때와 같은 값)" -AsSecureString
}
$plain = [Runtime.InteropServices.Marshal]::PtrToStringAuto(
    [Runtime.InteropServices.Marshal]::SecureStringToBSTR($TestPassword))
if ([string]::IsNullOrEmpty($plain)) {
    Write-Host "[실패] 비밀번호가 비어 있습니다." -ForegroundColor Red
    exit 1
}

function Send-Json([string]$Method, [string]$Uri, $Body, [string]$Token) {
    $json = $Body | ConvertTo-Json -Depth 10 -Compress
    $bytes = [Text.Encoding]::UTF8.GetBytes($json)
    Invoke-RestMethod -Method $Method -Uri $Uri -Body $bytes `
        -ContentType "application/json; charset=utf-8" -Headers @{ Authorization = "Bearer $Token" }
}

# [1] 관리자 토큰
Write-Host "[1] Keycloak 관리자 로그인 ($KeycloakUrl)"
try {
    $token = (Invoke-RestMethod -Method Post -Uri "$KeycloakUrl/realms/master/protocol/openid-connect/token" -Body @{
        grant_type = "password"; client_id = "admin-cli"; username = "admin"; password = "admin"
    }).access_token
} catch {
    Write-Host "[실패] Keycloak에 연결할 수 없습니다. docker start premis-keycloak 후 30초 기다리세요." -ForegroundColor Red
    exit 1
}
$auth = @{ Authorization = "Bearer $token" }
$base = "$KeycloakUrl/admin/realms/$Realm"

# [2] 예전 테스트 계정 지우기
Write-Host "[2] 예전 테스트 계정 지우기"
foreach ($name in $oldUsers) {
    $found = @(Invoke-RestMethod -Uri "$base/users?username=$name&exact=true" -Headers $auth | ForEach-Object { $_ })
    if ($found.Count -gt 0) {
        Invoke-RestMethod -Method Delete -Uri "$base/users/$($found[0].id)" -Headers $auth | Out-Null
        Write-Host "    지움: $name"
    }
}

# [3] 새 계정 만들기 (partialImport: id를 지정해서 만들 수 있는 방법)
Write-Host "[3] 계정 $($users.Count)개 만들기"
$reps = foreach ($u in $users) {
    $roles = @("default-roles-$Realm")
    if ($u[3] -ne "") { $roles += $u[3] }
    [ordered]@{
        id            = $u[4]
        username      = $u[0]
        enabled       = $true
        emailVerified = $true
        firstName     = $u[2]
        lastName      = $u[1]
        email         = "$($u[0])@premis.example"
        credentials   = @(@{ type = "password"; value = $plain; temporary = $false })
        realmRoles    = $roles
    }
}
$result = Send-Json "Post" "$base/partialImport" @{ ifResourceExists = "OVERWRITE"; users = @($reps) } $token
Write-Host "    추가 $($result.added) / 덮어씀 $($result.overwritten) / 건너뜀 $($result.skipped)"

# [4] 다시 읽어 확인
Write-Host "[4] 확인"
$bad = 0
foreach ($u in $users) {
    $found = @(Invoke-RestMethod -Uri "$base/users?username=$($u[0])&exact=true" -Headers $auth | ForEach-Object { $_ })
    if ($found.Count -eq 0) { Write-Host "    [없음] $($u[0])" -ForegroundColor Red; $bad++; continue }
    $roles = @(Invoke-RestMethod -Uri "$base/users/$($found[0].id)/role-mappings/realm" -Headers $auth |
        ForEach-Object { $_ } | Where-Object { $_.name -in @("EXECUTIVE", "PM", "ACCOUNTANT", "ADMIN") } |
        ForEach-Object { $_.name })
    $roleText = if ($roles.Count -gt 0) { $roles -join "," } else { "(업무 역할 없음)" }
    $idOk = ($found[0].id -eq $u[4])
    $roleOk = (($roles -join ",") -eq $u[3])
    $mark = if ($idOk -and $roleOk) { "  " } else { $bad++; "X " }
    Write-Host ("    {0}{1}  {2}{3}  {4,-11} {5}" -f $mark, $u[0], $u[1], $u[2], $roleText, $found[0].email)
}
$left = @($oldUsers | Where-Object { @(Invoke-RestMethod -Uri "$base/users?username=$_&exact=true" -Headers $auth | ForEach-Object { $_ }).Count -gt 0 })
if ($left.Count -gt 0) { Write-Host "    [남아 있음] $($left -join ', ')" -ForegroundColor Red; $bad++ }

Write-Host ""
if ($bad -eq 0) {
    Write-Host "[통과] 계정 $($users.Count)개가 사번 규칙대로 만들어졌고, id가 공용 DB keycloak_sub와 같습니다." -ForegroundColor Green
} else {
    Write-Host "[확인 필요] X 표시 또는 빨간 줄을 확인하세요." -ForegroundColor Yellow
    exit 1
}
