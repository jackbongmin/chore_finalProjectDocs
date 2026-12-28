# 신규 계약 등록 API 확인 스크립트 (로컬 테스트 전용)
# 하는 일: Keycloak에서 토큰 받기 -> 신규 계약 등록(API-33) 또는 재상신(API-63) 호출 -> 결과 출력
# 실행 예: powershell -ExecutionPolicy Bypass -File ".\contract-create-test.ps1" -Username 170001 -UnitId 12 -TenantId 3 -Start 2027-01-01 -End 2027-12-31 -Rent 1000000 -Items "1=100000" -AssigneeId 2
# 재상신은 -UnitId, -TenantId 대신 반려된 결재 번호를 넣는다: -ResubmitId 15
# 맥: pwsh ./contract-create-test.ps1 -Username 170001 ... (뒤는 같음)
param(
    [Parameter(Mandatory = $true)][string]$Username,
    [long]$UnitId,
    [long]$TenantId,
    [long]$ResubmitId,
    [Parameter(Mandatory = $true)][string]$Start,
    [Parameter(Mandatory = $true)][string]$End,
    [Parameter(Mandatory = $true)][long]$Rent,
    [Parameter(Mandatory = $true)][long]$AssigneeId,
    [long]$Deposit = 0,
    [string]$Items = '',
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

$isNew = $UnitId -and $TenantId -and -not $ResubmitId
$isResubmit = $ResubmitId -and -not $UnitId -and -not $TenantId
if (-not $isNew -and -not $isResubmit) {
    Write-Host "[실패] 처음 등록할 때는 -UnitId와 -TenantId, 다시 올릴 때는 -ResubmitId만 넣으세요." -ForegroundColor Red
    exit 1
}
$path = if ($isResubmit) { "/api/approvals/$ResubmitId/resubmit" } else { "/api/contracts" }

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

# "1=200000,2=50000" -> 관리비 항목 1번 20만 원, 2번 5만 원. 비우면 관리비 없이 올린다
$mgmtItems = @($Items -split ',' | Where-Object { $_.Trim() } | ForEach-Object {
    $pair = $_ -split '='
    @{ itemId = [long]$pair[0]; amount = [long]$pair[1] }
})
$body = @{
    deposit = $Deposit; startDate = $Start; endDate = $End; rent = $Rent
    mgmtItems = $mgmtItems; assigneeId = $AssigneeId
}
if ($isNew) { $body.unitId = $UnitId; $body.tenantId = $TenantId }
if ($FreeStart) { $body.rentFreeStart = $FreeStart }
if ($FreeEnd) { $body.rentFreeEnd = $FreeEnd }

$request = @{
    Uri = "$Server$path"
    Method = 'Post'
    Headers = @{ Authorization = "Bearer $($token.access_token)" }
    Body = [Text.Encoding]::UTF8.GetBytes(($body | ConvertTo-Json -Depth 4))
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
