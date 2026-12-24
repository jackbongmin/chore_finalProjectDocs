# 결재 API 확인 스크립트 (로컬 테스트 전용)
# 하는 일: Keycloak에서 토큰 받기 -> 결재 상세 조회 또는 승인·반려·기각 호출 -> 결과 출력
# 실행 예: powershell -ExecutionPolicy Bypass -File ".\approval-test.ps1" -Username 120001 -Id 15 -Action reject -Text "임대료 확인"
param(
    [Parameter(Mandatory = $true)][string]$Username,
    [Parameter(Mandatory = $true)][long]$Id,
    [ValidateSet('detail', 'approve', 'reject', 'dismiss')][string]$Action = 'detail',
    [string]$Text,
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

$request = @{
    Uri = "$Server/api/approvals/$Id"
    Method = 'Get'
    Headers = @{ Authorization = "Bearer $($token.access_token)" }
    UseBasicParsing = $true
}
if ($Action -ne 'detail') {
    $request.Uri += "/$Action"
    $request.Method = 'Post'
    # 승인은 의견(comment), 반려·기각은 사유(reason)로 보낸다. 한글이 깨지지 않게 UTF-8로 바꿔 보낸다
    $key = if ($Action -eq 'approve') { 'comment' } else { 'reason' }
    $request.Body = [Text.Encoding]::UTF8.GetBytes((@{ $key = $Text } | ConvertTo-Json))
    $request.ContentType = 'application/json; charset=utf-8'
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
