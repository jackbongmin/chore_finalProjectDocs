# Keycloak realm 내보내기 스크립트 (로컬 개발용)
# 하는 일: 실행 중인 Keycloak에서 realm 설정(역할·클라이언트·스코프·잠금 규칙)을 받고,
#          테스트 계정(이름·이메일·역할)을 붙여서 한 파일로 저장한다.
# 왜 필요한가: kc.sh export는 Keycloak이 켜져 있으면 DB 잠금으로 실패하고,
#              관리 콘솔의 Partial export에는 사용자가 빠진다.
# 실행 예: powershell -ExecutionPolicy Bypass -File .\realm-export.ps1

param(
    [string]$KeycloakUrl = "http://localhost:8180",
    [string]$Realm = "premis",
    [string]$OutFile = "C:\Users\Jackbongmin\Documents\GitHub\PREMIS\infra\keycloak\realm-premis.json",
    [System.Security.SecureString]$TestPassword
)

$ErrorActionPreference = "Stop"

Write-Host ""
Write-Host "[1] Keycloak 관리자 토큰을 받습니다. (로컬 관리자 admin/admin)"
try {
    $admin = Invoke-RestMethod -Method Post -Uri "$KeycloakUrl/realms/master/protocol/openid-connect/token" `
        -Body @{ grant_type = "password"; client_id = "admin-cli"; username = "admin"; password = "admin" }
} catch {
    Write-Host "[실패] Keycloak에 연결할 수 없습니다: $KeycloakUrl (docker start premis-keycloak 후 30초 기다리기)" -ForegroundColor Red
    exit 1
}
$h = @{ Authorization = "Bearer $($admin.access_token)" }
$base = "$KeycloakUrl/admin/realms/$Realm"

Write-Host "[2] realm 설정을 받습니다. (역할·클라이언트 포함, 사용자 제외)"
$realmJson = Invoke-RestMethod -Method Post -Uri "$base/partial-export?exportClients=true&exportGroupsAndRoles=true" -Headers $h

Write-Host "[3] 테스트 계정을 읽습니다."
$users = @(Invoke-RestMethod -Uri "$base/users?max=500&briefRepresentation=false" -Headers $h) | ForEach-Object { $_ }
if ($users.Count -eq 0) {
    Write-Host "[실패] 사용자가 없습니다. 로그인_2 가이드 7단계를 먼저 하세요." -ForegroundColor Red
    exit 1
}

if (-not $TestPassword) {
    Write-Host ""
    Write-Host "    모든 테스트 계정에 넣을 비밀번호를 정합니다."
    Write-Host "    이 비밀번호는 저장소 파일에 그대로 들어갑니다. 다른 곳에서 쓰는 비밀번호는 넣지 마세요."
    $TestPassword = Read-Host "    테스트 비밀번호" -AsSecureString
}
$plain = [Runtime.InteropServices.Marshal]::PtrToStringAuto([Runtime.InteropServices.Marshal]::SecureStringToBSTR($TestPassword))
if ([string]::IsNullOrWhiteSpace($plain)) {
    Write-Host "[실패] 비밀번호가 비어 있습니다." -ForegroundColor Red
    exit 1
}

$exportUsers = foreach ($u in $users) {
    $roles = @(Invoke-RestMethod -Uri "$base/users/$($u.id)/role-mappings/realm" -Headers $h) | ForEach-Object { $_ } | ForEach-Object { $_.name }
    [ordered]@{
        # id = 토큰의 sub. 팀원 모두 같은 sub를 갖게 해서 공용 DB(user_account.keycloak_sub)에서 같은 사람으로 보이게 한다
        id            = $u.id
        username      = $u.username
        enabled       = $u.enabled
        emailVerified = $u.emailVerified
        firstName     = $u.firstName
        lastName      = $u.lastName
        email         = $u.email
        credentials   = @([ordered]@{ type = "password"; value = $plain; temporary = $false })
        realmRoles    = @($roles)
    }
}
$realmJson | Add-Member -NotePropertyName "users" -NotePropertyValue @($exportUsers) -Force

# PowerShell 5.1의 기본 들여쓰기는 공백이 너무 많아서, 한 줄로 만든 뒤 2칸 들여쓰기로 다시 정리한다
function Format-Json2([string]$compact) {
    $sb = New-Object System.Text.StringBuilder
    $level = 0; $inStr = $false; $esc = $false
    foreach ($ch in $compact.ToCharArray()) {
        if ($inStr) {
            [void]$sb.Append($ch)
            if ($esc) { $esc = $false } elseif ($ch -eq '\') { $esc = $true } elseif ($ch -eq '"') { $inStr = $false }
            continue
        }
        switch ($ch) {
            '"' { $inStr = $true; [void]$sb.Append($ch) }
            { $_ -eq '{' -or $_ -eq '[' } { $level++; [void]$sb.Append($ch).Append("`n").Append('  ' * $level) }
            { $_ -eq '}' -or $_ -eq ']' } { $level--; [void]$sb.Append("`n").Append('  ' * $level).Append($ch) }
            ',' { [void]$sb.Append(",`n").Append('  ' * $level) }
            ':' { [void]$sb.Append(': ') }
            default { [void]$sb.Append($ch) }
        }
    }
    # 빈 배열·객체 {} [] 를 한 줄로
    return ([regex]::Replace($sb.ToString(), '([\[{])\n\s*([\]}])', '$1$2')) + "`n"
}
$json = Format-Json2 ($realmJson | ConvertTo-Json -Depth 50 -Compress)
$folder = Split-Path $OutFile
if (-not (Test-Path $folder)) {
    Write-Host "[실패] 폴더가 없습니다: $folder" -ForegroundColor Red
    exit 1
}
[IO.File]::WriteAllText($OutFile, $json, (New-Object Text.UTF8Encoding($false)))

Write-Host ""
Write-Host "[4] 저장했습니다: $OutFile"
Write-Host "    realm       : $($realmJson.realm)"
Write-Host "    역할        : $((@($realmJson.roles.realm) | ForEach-Object { $_.name } | Where-Object { $_ -in 'EXECUTIVE','PM','ACCOUNTANT','ADMIN' }) -join ', ')"
Write-Host "    클라이언트  : $((@($realmJson.clients) | ForEach-Object { $_.clientId } | Where-Object { $_ -like 'premis*' }) -join ', ')"
Write-Host "    잠금 규칙   : $($realmJson.failureFactor)회 실패 시 잠금 (영구 잠금: $($realmJson.permanentLockout))"
Write-Host "    테스트 계정 : $($exportUsers.Count)개"
foreach ($u in $exportUsers) {
    $biz = @($u.realmRoles | Where-Object { $_ -in 'EXECUTIVE','PM','ACCOUNTANT','ADMIN' }) -join ','
    if (-not $biz) { $biz = "(업무 역할 없음)" }
    Write-Host ("      - {0,-8} {1}{2}  {3}" -f $u.username, $u.lastName, $u.firstName, $biz)
}
Write-Host ""
Write-Host "[통과] 저장 끝. 처음 공유하는 거면 로그인_4 가이드 3단계(가져오기 확인)로 갑니다." -ForegroundColor Green
