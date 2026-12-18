# /api/me 확인 스크립트 (로컬 테스트 전용)
# 하는 일: Keycloak에서 토큰 받기 -> 토큰 내용 요약 -> /api/me 호출 -> 결과 판정
# 실행 예: powershell -ExecutionPolicy Bypass -File ".\me-test.ps1" -Username p0001
param(
    [string]$Username,
    [switch]$NoToken,
    [switch]$FakeToken,
    [string]$Api = 'http://localhost:8080/api/me',
    [string]$Realm = 'http://localhost:8180/realms/premis',
    [string]$ClientId = 'premis-dev-cli'
)

function Read-Body($err) {
    $resp = $err.Exception.Response
    if ($resp -and ($resp | Get-Member -Name GetResponseStream)) {
        $stream = $resp.GetResponseStream()
        if ($stream.CanSeek) { $stream.Position = 0 }
        $ms = New-Object System.IO.MemoryStream
        $stream.CopyTo($ms)
        $body = [Text.Encoding]::UTF8.GetString($ms.ToArray())
        if (-not $body) { $body = $err.ErrorDetails.Message }
        return @{ Code = [int]$resp.StatusCode; Body = $body }
    }
    if ($resp) { return @{ Code = [int]$resp.StatusCode; Body = $err.ErrorDetails.Message } }
    return $null
}

function Invoke-Me($headers) {
    try {
        $r = Invoke-WebRequest -Uri $Api -Headers $headers -UseBasicParsing
        return @{ Code = [int]$r.StatusCode; Body = [Text.Encoding]::UTF8.GetString($r.RawContentStream.ToArray()) }
    } catch {
        $res = Read-Body $_
        if ($res) { return $res }
        Write-Host "[실패] 백엔드에 연결할 수 없습니다: $Api" -ForegroundColor Red
        Write-Host "       IntelliJ에서 PremisApplication을 실행했는지 확인하세요." -ForegroundColor Red
        exit 1
    }
}

function Show-Result($res, $expect) {
    Write-Host ""
    Write-Host "[3] /api/me 결과"
    Write-Host "    상태 코드 : $($res.Code)"
    Write-Host "    응답 본문 : $($res.Body)"
    Write-Host ""
    if ($expect -and $res.Code -eq $expect) {
        Write-Host "[통과] 기대한 $expect 이 나왔습니다." -ForegroundColor Green
    } elseif ($expect) {
        Write-Host "[확인 필요] 기대값은 $expect 인데 $($res.Code) 가 나왔습니다." -ForegroundColor Yellow
    }
}

# 토큰 없이 / 가짜 토큰으로 호출
if ($NoToken) {
    Write-Host "[1] 토큰 없이 호출합니다."
    Show-Result (Invoke-Me @{}) 401
    exit 0
}
if ($FakeToken) {
    Write-Host "[1] 가짜 토큰(abc.def.ghi)으로 호출합니다."
    Show-Result (Invoke-Me @{ Authorization = 'Bearer abc.def.ghi' }) 401
    exit 0
}

if (-not $Username) { $Username = Read-Host "사번(예: p0001)" }
$secure = Read-Host "비밀번호" -AsSecureString
$password = [Runtime.InteropServices.Marshal]::PtrToStringAuto([Runtime.InteropServices.Marshal]::SecureStringToBSTR($secure))

# 1. 토큰 받기
Write-Host ""
Write-Host "[1] Keycloak에서 $Username 토큰을 받습니다."
try {
    $token = Invoke-RestMethod -Method Post -Uri "$Realm/protocol/openid-connect/token" -Body @{
        grant_type = 'password'; client_id = $ClientId; username = $Username; password = $password
    }
} catch {
    $res = Read-Body $_
    if ($res) {
        Write-Host "[실패] Keycloak이 거절했습니다 ($($res.Code)): $($res.Body)" -ForegroundColor Red
        Write-Host "       invalid_grant = 비밀번호 틀림 또는 Temporary 비밀번호 / unauthorized_client = premis-dev-cli의 Direct access grants 꺼짐" -ForegroundColor Red
    } else {
        Write-Host "[실패] Keycloak에 연결할 수 없습니다: $Realm (컨테이너가 꺼져 있으면 docker start premis-keycloak 실행 후 30초 기다리기)" -ForegroundColor Red
    }
    exit 1
}
Write-Host "    토큰 받음 (유효 시간 $($token.expires_in)초)"

# 2. 토큰 내용 요약
$p = $token.access_token.Split('.')[1].Replace('-', '+').Replace('_', '/')
$p += '=' * ((4 - $p.Length % 4) % 4)
$claims = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($p)) | ConvertFrom-Json
$roles = @($claims.realm_access.roles | Where-Object { $_ -in 'EXECUTIVE', 'PM', 'ACCOUNTANT', 'ADMIN' })
Write-Host ""
Write-Host "[2] 토큰 안의 내용"
Write-Host "    사번(preferred_username) : $($claims.preferred_username)"
Write-Host "    이름(family+given)       : $($claims.family_name)$($claims.given_name)"
Write-Host "    이메일                   : $($claims.email)"
Write-Host "    업무 역할                : $(if ($roles) { $roles -join ', ' } else { '(없음)' })"
Write-Host "    발급처(iss)              : $($claims.iss)"
Write-Host "    사용처(aud)              : $(@($claims.aud) -join ', ')"
if (@($claims.aud) -notcontains 'premis-api') {
    Write-Host "    [주의] aud에 premis-api가 없습니다. 로그인_2 가이드 3·4단계(Client scopes)를 확인하세요." -ForegroundColor Yellow
}

# 3. /api/me 호출
$expect = if ($roles) { 200 } else { 403 }
Show-Result (Invoke-Me @{ Authorization = "Bearer $($token.access_token)" }) $expect
