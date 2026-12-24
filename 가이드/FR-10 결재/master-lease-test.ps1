# 마스터리스 등록·재상신 API 확인 스크립트 (로컬 테스트 전용)
# 하는 일: Keycloak에서 토큰 받기 -> 마스터리스 등록(API-95) 또는 재상신(API-63) 호출 -> 결과 출력
# 실행 예: .\master-lease-test.ps1 -Username 170001 -BuildingId 3 -Start 2027-01-01 -End 2031-12-31 -Payment 20000000 -Deposit 100000000 -AssigneeId 3
# 재상신은 -BuildingId 대신 반려된 결재 번호를 넣는다: -ResubmitId 45
param(
    [Parameter(Mandatory = $true)][string]$Username,
    [long]$BuildingId,
    [long]$ResubmitId,
    [Parameter(Mandatory = $true)][string]$Start,
    [Parameter(Mandatory = $true)][string]$End,
    [Parameter(Mandatory = $true)][long]$Payment,
    [Parameter(Mandatory = $true)][long]$AssigneeId,
    [long]$Deposit = 0,
    [string]$FreeStart,
    [string]$FreeEnd,
    [string]$Server = 'http://localhost:8080',
    [string]$Realm = 'http://localhost:8180/realms/premis',
    [string]$ClientId = 'premis-dev-cli'
)

function Read-Failure($err) {
    $resp = $err.Exception.Response
    if (-not $resp) { return $null }
    $body = $err.ErrorDetails.Message
    if (-not $body) {
        $stream = $resp.GetResponseStream()
        if ($stream.CanSeek) { $stream.Position = 0 }
        $body = (New-Object System.IO.StreamReader($stream, [Text.Encoding]::UTF8)).ReadToEnd()
    }
    return @{ Code = [int]$resp.StatusCode; Body = $body }
}

if ([bool]$BuildingId -eq [bool]$ResubmitId) {
    Write-Host "[실패] 처음 등록할 때는 -BuildingId, 다시 올릴 때는 -ResubmitId 중 하나만 넣으세요." -ForegroundColor Red
    exit 1
}
$path = if ($ResubmitId) { "/api/approvals/$ResubmitId/resubmit" } else { "/api/buildings/$BuildingId/master-leases" }

$secure = Read-Host "$Username 비밀번호" -AsSecureString
$password = (New-Object System.Net.NetworkCredential('', $secure)).Password

try {
    $token = Invoke-RestMethod -Method Post -Uri "$Realm/protocol/openid-connect/token" -Body @{
        grant_type = 'password'; client_id = $ClientId; username = $Username; password = $password
    }
} catch {
    Write-Host "[실패] 토큰을 받지 못했습니다. 비밀번호와 premis-keycloak 컨테이너를 확인하세요. $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}

$body = @{
    startDate = $Start; endDate = $End; monthlyPayment = $Payment; deposit = $Deposit; assigneeId = $AssigneeId
}
if ($FreeStart) { $body.rentFreeStart = $FreeStart }
if ($FreeEnd) { $body.rentFreeEnd = $FreeEnd }

$request = @{
    Uri = "$Server$path"
    Method = 'Post'
    Headers = @{ Authorization = "Bearer $($token.access_token)" }
    Body = [Text.Encoding]::UTF8.GetBytes(($body | ConvertTo-Json))
    ContentType = 'application/json; charset=utf-8'
    UseBasicParsing = $true
}

try {
    $r = Invoke-WebRequest @request
    $result = @{ Code = [int]$r.StatusCode; Body = [Text.Encoding]::UTF8.GetString($r.RawContentStream.ToArray()) }
} catch {
    $result = Read-Failure $_
    if (-not $result) {
        Write-Host "[실패] 백엔드에 연결할 수 없습니다: $Server (IntelliJ에서 PremisApplication 실행 확인)" -ForegroundColor Red
        exit 1
    }
}

Write-Host ""
Write-Host "$($request.Method.ToUpper()) $($request.Uri)"
Write-Host "상태 코드 : $($result.Code)"
Write-Host "응답 본문 : $($result.Body)"
